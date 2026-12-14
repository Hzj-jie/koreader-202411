describe("AnnotationSync plugin unit tests", function()
  local utils, annotations, ReaderAnnotation

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    utils = require("plugins/AnnotationSync.koplugin/utils")
    annotations = require("plugins/AnnotationSync.koplugin/annotations")
    ReaderAnnotation = require("apps/reader/modules/readerannotation")
  end)

  describe("Utils Module Functions", function()
    it("should correctly identify potential JSON strings", function()
      assert.is_true(utils.isPossiblyJson('{"key": "value"}'))
      assert.is_true(utils.isPossiblyJson("[1, 2, 3]"))
      assert.is_false(utils.isPossiblyJson("<html>404 Not Found</html>"))
      assert.is_false(utils.isPossiblyJson("plain text string"))
    end)

    it("should safely fetch nested values from tables", function()
      local data = {
        settings = {
          sync = {
            enabled = true,
            interval = 60,
          },
        },
      }

      assert.are.equal(
        true,
        utils.get_nested_value(data, "settings.sync.enabled")
      )
      assert.are.equal(
        60,
        utils.get_nested_value(data, "settings.sync.interval")
      )
      assert.is_nil(utils.get_nested_value(data, "settings.sync.nonexistent"))
      assert.is_nil(utils.get_nested_value(data, "invalid.path.key"))
      assert.is_nil(utils.get_nested_value(nil, "any.path"))
    end)

    it("should return nil when reading non-existent JSON file", function()
      local missing_data =
        utils.read_json("/tmp/non_existent_file_annotationsync.json")
      assert.is_nil(missing_data)
    end)

    it("should parse valid JSON file contents", function()
      local tmp_file = os.tmpname()
      local f = io.open(tmp_file, "w")
      f:write('{"anno1": {"page": 1, "text": "hello"}}')
      f:close()

      local data = utils.read_json(tmp_file)
      assert.is_table(data)
      assert.is_table(data.anno1)
      assert.are.equal("hello", data.anno1.text)

      os.remove(tmp_file)
    end)

    it("should return nil when reading HTML or malformed JSON without loading json", function()
      assert.is_nil(package.loaded["json"])
      local tmp_file = os.tmpname()
      finally(function()
        os.remove(tmp_file)
      end)

      for _, payload in ipairs({ "<html>500 Internal Error</html>", "{corrupted json", "null", "123" }) do
        local f = assert(io.open(tmp_file, "w"))
        f:write(payload)
        f:close()
        assert.is_nil(utils.read_json(tmp_file))
      end
    end)
  end)

  describe("Annotations Schema Validation", function()
    it("should expose sync_callback function", function()
      assert.is_function(annotations.sync_callback)
    end)

    it("should correctly validate bookmarks", function()
      assert.is_true(ReaderAnnotation.isValidItem({ page = 1 }))
      assert.is_true(ReaderAnnotation.isValidItem({ page = "chapter1" }))
      -- Invalid bookmarks
      assert.is_false(ReaderAnnotation.isValidItem(nil))
      assert.is_false(ReaderAnnotation.isValidItem(1))
      assert.is_false(
        ReaderAnnotation.isValidItem({ text = "note without page" })
      )
      assert.is_false(ReaderAnnotation.isValidItem({ page = "" }))
      -- Cannot have highlight positions without drawer
      assert.is_false(
        ReaderAnnotation.isValidItem({ page = 1, pos0 = { x = 10, y = 20 } })
      )
    end)

    it("should correctly validate highlights", function()
      -- Valid paging highlight
      assert.is_true(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = 1,
        pos0 = { x = 10, y = 20 },
        pos1 = { x = 30, y = 40 },
      }))
      -- Valid rolling highlight
      assert.is_true(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = "p1",
        pos0 = "p1",
        pos1 = "p2",
      }))
      -- Invalid: missing drawer
      assert.is_false(ReaderAnnotation.isValidItem({
        page = 1,
        pos0 = { x = 10, y = 20 },
        pos1 = { x = 30, y = 40 },
      }))
      -- Invalid: missing page
      assert.is_false(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        pos0 = { x = 10, y = 20 },
        pos1 = { x = 30, y = 40 },
      }))
      -- Invalid: missing pos1
      assert.is_false(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = 1,
        pos0 = { x = 10, y = 20 },
      }))
      -- Invalid: pos0 is empty table without coords
      assert.is_false(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = 1,
        pos0 = {},
        pos1 = {},
      }))
      -- Invalid: non-numeric coordinates
      assert.is_false(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = 1,
        pos0 = { x = "bad", y = 20 },
        pos1 = { x = 30, y = 40 },
      }))
      -- Invalid: empty string xpointers
      assert.is_false(ReaderAnnotation.isValidItem({
        drawer = "lighten",
        page = "p1",
        pos0 = "",
        pos1 = "p2",
      }))
    end)

    it(
      "should compare timestamps cleanly without crashing on missing datetime",
      function()
        local t1 = { datetime = "2026-01-01 12:00:00" }
        local t2 = { datetime = "2026-01-01 12:00:01" }
        local no_time = { page = 1 }

        assert.is_true(annotations.is_before(t1, t2))
        assert.is_false(annotations.is_before(t2, t1))
        assert.is_true(annotations.is_before(t1, t1))

        -- Missing datetime fallback to empty string
        assert.is_true(annotations.is_before(no_time, t1))
        assert.is_false(annotations.is_before(t1, no_time))
        assert.is_true(annotations.is_before(no_time, no_time))
      end
    )

    it(
      "should drop invalid entries and retain valid ones during sync_callback",
      function()
        local json = require("rapidjson")
        local util = require("util")
        local local_path = os.tmpname()
        local last_path = os.tmpname()
        local income_path = os.tmpname()

        local local_data = {
          valid_bm = { page = 1, text = "Valid Bookmark" },
          valid_hl = {
            drawer = "lighten",
            page = 2,
            pos0 = { x = 10, y = 20 },
            pos1 = { x = 50, y = 20 },
            text = "Valid Highlight",
          },
          bad_no_page = { text = "Corrupt no page" },
          bad_empty_pos = { page = 3, pos0 = {}, pos1 = {} },
          bad_non_table = "corrupted string",
        }

        util.writeToFile(json.encode(local_data), local_path)
        util.writeToFile("{}", last_path)
        util.writeToFile("{}", income_path)

        local success, active =
          annotations.sync_callback(local_path, last_path, income_path)

        assert.is_true(success)
        assert.are.equal(2, #active)
        assert.are.equal(1, active[1].page)
        assert.are.equal(2, active[2].page)

        os.remove(local_path)
        os.remove(last_path)
        os.remove(income_path)
      end
    )
  end)

  describe("Position Comparison and Sorting", function()
    it(
      "should sort annotations correctly across pages, coordinates, and types",
      function()
        -- Page bookmarks
        local b1 = { page = 1 }
        local b2 = { page = 2 }
        local sorted_b = annotations.sort({ b2, b1 })
        assert.are.equal(1, sorted_b[1].page)
        assert.are.equal(2, sorted_b[2].page)

        -- Strings (XPointers with natural sort)
        local xp1 = { page = "/body/DocFragment[1]" }
        local xp2 = { page = "/body/DocFragment[2]" }
        local xp10 = { page = "/body/DocFragment[10]" }
        local xp_text72 = {
          page = "/body/DocFragment[3]/text().72",
          pos0 = "/body/DocFragment[3]/text().72",
        }
        local xp_text210 = {
          page = "/body/DocFragment[3]/text().210",
          pos0 = "/body/DocFragment[3]/text().210",
        }

        local sorted_xp = annotations.sort({ xp10, xp2, xp1 })
        assert.are.equal("/body/DocFragment[1]", sorted_xp[1].page)
        assert.are.equal("/body/DocFragment[2]", sorted_xp[2].page)
        assert.are.equal("/body/DocFragment[10]", sorted_xp[3].page)

        local sorted_text = annotations.sort({ xp_text210, xp_text72 })
        assert.are.equal("/body/DocFragment[3]/text().72", sorted_text[1].pos0)
        assert.are.equal("/body/DocFragment[3]/text().210", sorted_text[2].pos0)

        -- Tables on different pages
        local t_p1 = { page = 1, pos0 = { x = 10, y = 20 } }
        local t_p2 = { page = 2, pos0 = { x = 10, y = 20 } }
        local sorted_p = annotations.sort({ t_p2, t_p1 })
        assert.are.equal(1, sorted_p[1].page)
        assert.are.equal(2, sorted_p[2].page)

        -- Tables on same page with coordinates (top-to-bottom)
        local t_top = { page = 1, pos0 = { x = 10, y = 20 } }
        local t_bottom = { page = 1, pos0 = { x = 10, y = 80 } }
        local sorted_tb = annotations.sort({ t_bottom, t_top })
        assert.are.equal(20, sorted_tb[1].pos0.y)
        assert.are.equal(80, sorted_tb[2].pos0.y)

        -- Tables on same page, same y, different x (left-to-right)
        local t_left = { page = 1, pos0 = { x = 10, y = 20 } }
        local t_right = { page = 1, pos0 = { x = 50, y = 20 } }
        local sorted_lr = annotations.sort({ t_right, t_left })
        assert.are.equal(10, sorted_lr[1].pos0.x)
        assert.are.equal(50, sorted_lr[2].pos0.x)

        -- Bookmark vs highlight on different pages
        local sorted_bp = annotations.sort({ t_p2, b1 })
        assert.are.equal(1, sorted_bp[1].page)
        assert.are.equal(2, sorted_bp[2].page)

        -- Bookmark vs highlight on same page (bookmark is ordered before highlight)
        local sorted_same = annotations.sort({ t_p1, b1 })
        assert.are.same(b1, sorted_same[1])
        assert.are.same(t_p1, sorted_same[2])

        -- Assertions: non-table arguments must error
        assert.has_error(function()
          annotations.sort(1)
        end)
        assert.has_error(function()
          annotations.sort(nil)
        end)
        assert.has_error(function()
          annotations.sort("foo")
        end)
        assert.has_error(function()
          annotations.sort({ 1, 2 })
        end)
      end
    )

    it(
      "should not mark annotations as deleted on no-op sync with mixed PDF bookmarks and highlights",
      function()
        local json = require("rapidjson")
        local util = require("util")
        local local_path = os.tmpname()
        local last_path = os.tmpname()
        local income_path = os.tmpname()

        local data = {
          b1 = { page = 1 },
          h1 = {
            drawer = "lighten",
            page = 1,
            pos0 = { page = 1, x = 10, y = 20 },
            pos1 = { page = 1, x = 50, y = 20 },
            datetime = "2026-01-01 10:00:00",
          },
          b2 = { page = 2 },
          h2 = {
            drawer = "lighten",
            page = 2,
            pos0 = { page = 2, x = 10, y = 20 },
            pos1 = { page = 2, x = 50, y = 20 },
            datetime = "2026-01-01 10:00:00",
          },
        }

        util.writeToFile(json.encode(data), local_path)
        util.writeToFile(json.encode(data), last_path)
        util.writeToFile(json.encode(data), income_path)

        local success, active =
          annotations.sync_callback(local_path, last_path, income_path)

        assert.is_true(success)
        assert.are.equal(4, #active)

        local written = utils.read_json(local_path)
        for _, ann in pairs(written) do
          assert.is_nil(ann.deleted)
        end

        os.remove(local_path)
        os.remove(last_path)
        os.remove(income_path)
      end
    )

    it("returns disabled table when Device:hasNetwork() is false", function()
      local Device = require("device")
      local orig_has_network = Device.hasNetwork
      local orig_loaded = package.loaded["plugins/AnnotationSync.koplugin/main"]
      finally(function()
        Device.hasNetwork = orig_has_network
        package.loaded["plugins/AnnotationSync.koplugin/main"] = orig_loaded
      end)

      Device.hasNetwork = function()
        return false
      end
      package.loaded["plugins/AnnotationSync.koplugin/main"] = nil
      local mod = require("plugins/AnnotationSync.koplugin/main")
      assert.are.same({ disabled = true }, mod)
    end)
  end)
end)
