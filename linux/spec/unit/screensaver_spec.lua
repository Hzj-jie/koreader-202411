local stub = require("luassert.stub")

describe("Screensaver module", function()
  local Screensaver, Device, Screen, UIManager, DocSettings, DocumentRegistry

  setup(function()
    require("commonrequire")
    package.unloadAll()
    local dev = require("device")
    require("document/canvascontext"):init(dev)

    Screensaver = require("ui/screensaver")
    Device = require("device")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    DocSettings = require("docsettings")
    DocumentRegistry = require("document/documentregistry")
  end)

  it("should calculate average time for pages", function()
    local old_getAvg = Screensaver.getAvgTimePerPage
    Screensaver.getAvgTimePerPage = function()
      return 60
    end

    local sec = Screensaver:_calcAverageTimeForPages(5)
    assert.is_not_nil(sec)
    assert.is_string(sec)

    Screensaver.getAvgTimePerPage = function()
      return nil
    end
    assert.are_equal("N/A", Screensaver:_calcAverageTimeForPages(5))

    Screensaver.getAvgTimePerPage = old_getAvg
  end)

  it(
    "should expand special tokens with ReaderUI instance and hidden flows",
    function()
      local ReaderUI = require("apps/reader/readerui")
      local mock_doc = {
        hasHiddenFlows = function()
          return true
        end,
        getPageNumberInFlow = function()
          return 10
        end,
        getTotalPagesInFlow = function()
          return 50
        end,
        getPageFlow = function()
          return 1
        end,
      }
      local mock_ui = {
        document = mock_doc,
        view = { state = { page = 10 } },
        toc = {
          getChapterPagesLeft = function()
            return 5
          end,
        },
        doc_props = {
          display_title = "My Test Book",
          authors = "Test Author",
          series = "Test Series",
          series_index = 2,
        },
      }

      ReaderUI.instance = mock_ui
      G_reader_settings:save("lastfile", "/fake/book.epub")

      local template =
        "%T by %A (%S) page %c of %t (%p%%), ch_left: %h, doc_left: %H"
      local res = Screensaver:expandSpecial(template, "fallback")
      assert.is_true(res:find("My Test Book") ~= nil)
      assert.is_true(res:find("Test Series #2") ~= nil)

      -- Test non-hidden flows
      mock_doc.hasHiddenFlows = function()
        return false
      end
      mock_doc.getPageCount = function()
        return 100
      end
      mock_doc.getTotalPagesLeft = function()
        return 20
      end
      local res2 = Screensaver:expandSpecial(template, "fallback")
      assert.is_true(res2:find("My Test Book") ~= nil)

      ReaderUI.instance = nil
      G_reader_settings:save("lastfile", nil)
    end
  )

  it(
    "should handle setup with document_cover, bookstatus, and cover exclusions",
    function()
      local ReaderUI = require("apps/reader/readerui")
      local mock_ui = {
        doc_settings = {
          isTrue = function(_, key)
            return key == "exclude_screensaver"
          end,
          nilOrFalse = function(_, key)
            return false
          end,
        },
      }
      ReaderUI.instance = mock_ui

      -- Cover excluded -> falls back to random_image
      G_reader_settings:save("screensaver_type", "cover")
      G_reader_settings:save("lastfile", "/fake/book.epub")
      Screensaver:setup()
      assert.are_equal("random_image", Screensaver.screensaver_type)

      -- Bookstatus excluded -> falls back to random_image
      G_reader_settings:save("screensaver_type", "bookstatus")
      Screensaver:setup()
      assert.are_equal("random_image", Screensaver.screensaver_type)

      -- Disable excluded -> falls back to random_image
      G_reader_settings:save("screensaver_type", "disable")
      Screensaver:setup()
      assert.are_equal("random_image", Screensaver.screensaver_type)

      -- Document cover
      G_reader_settings:save("screensaver_type", "document_cover")
      G_reader_settings:save("screensaver_document_cover", "/fake/cover.jpg")
      mock_ui.doc_settings.isTrue = function()
        return false
      end
      Screensaver:setup()
      assert.are_equal("random_image", Screensaver.screensaver_type)

      ReaderUI.instance = nil
      G_reader_settings:save("screensaver_type", nil)
      G_reader_settings:save("lastfile", nil)
      G_reader_settings:save("screensaver_document_cover", nil)
    end
  )

  it(
    "should prefer book cover over random image folder and fall back when cover is nil",
    function()
      local DataStorage = require("datastorage")
      local FileManagerBookInfo =
        require("apps/filemanager/filemanagerbookinfo")
      local Blitbuffer = require("ffi/blitbuffer")
      local ffiUtil = require("ffi/util")
      local lfs = require("libs/libkoreader-lfs")
      local ReaderUI = require("apps/reader/readerui")

      local orig_instance = ReaderUI.instance
      local orig_getCoverImage = FileManagerBookInfo.getCoverImage
      local orig_type = G_reader_settings:read("screensaver_type")
      local orig_lastfile = G_reader_settings:read("lastfile")
      local orig_doc_cover =
        G_reader_settings:read("screensaver_document_cover")
      local orig_dir = G_reader_settings:read("screensaver_dir")

      local test_dir = DataStorage:getDataDir() .. "/test_screensaver_fallback"
      local sample_img = test_dir .. "/sample.png"
      lfs.mkdir(test_dir)
      ffiUtil.copyFile("resources/koreader.png", sample_img)

      finally(function()
        Screensaver:cleanup()
        ReaderUI.instance = orig_instance
        FileManagerBookInfo.getCoverImage = orig_getCoverImage
        G_reader_settings:save("screensaver_type", orig_type)
        G_reader_settings:save("lastfile", orig_lastfile)
        G_reader_settings:save("screensaver_document_cover", orig_doc_cover)
        G_reader_settings:save("screensaver_dir", orig_dir)
        os.remove(sample_img)
        lfs.rmdir(test_dir)
      end)

      ReaderUI.instance = nil
      G_reader_settings:save("lastfile", "spec/front/unit/data/leaves.epub")

      -- Non-nil book cover takes precedence over random image folder
      Screensaver:cleanup()
      local fake_cover = Blitbuffer.new(10, 10)
      FileManagerBookInfo.getCoverImage = function()
        return fake_cover
      end
      G_reader_settings:save("screensaver_type", "cover")
      G_reader_settings:save("screensaver_dir", test_dir)
      Screensaver:setup()
      assert.are.equal("cover", Screensaver.screensaver_type)
      assert.are.equal(fake_cover, Screensaver.image)
      assert.is_nil(Screensaver.image_file)

      -- Coverless book falls back to custom image when configured
      Screensaver:cleanup()
      FileManagerBookInfo.getCoverImage = function()
        return nil
      end
      G_reader_settings:save("screensaver_document_cover", sample_img)
      Screensaver:setup()
      assert.are.equal("cover", Screensaver.screensaver_type)
      assert.is_nil(Screensaver.image)
      assert.are.equal(sample_img, Screensaver.image_file)
      Screensaver:cleanup()

      -- Coverless book with no custom image falls back to random image folder
      G_reader_settings:save("screensaver_document_cover", nil)
      Screensaver:setup()
      assert.are.equal("random_image", Screensaver.screensaver_type)
      assert.is_nil(Screensaver.image)
      assert.are.equal(sample_img, Screensaver.image_file)
      Screensaver:cleanup()

      -- Coverless book with no random image folder falls back to default koreader.png
      G_reader_settings:save("screensaver_dir", nil)
      Screensaver:setup()
      assert.are.equal("random_image", Screensaver.screensaver_type)
      assert.is_nil(Screensaver.image)
      assert.are.equal("resources/koreader.png", Screensaver.image_file)
    end
  )

  it(
    "follows linear fallback chain document_cover -> random_image -> koreader.png and ignores open book in document_cover",
    function()
      local DataStorage = require("datastorage")
      local FileManagerBookInfo =
        require("apps/filemanager/filemanagerbookinfo")
      local Blitbuffer = require("ffi/blitbuffer")
      local ffiUtil = require("ffi/util")
      local lfs = require("libs/libkoreader-lfs")
      local ReaderUI = require("apps/reader/readerui")

      local orig_instance = ReaderUI.instance
      local orig_getCoverImage = FileManagerBookInfo.getCoverImage
      local orig_getReaderProgress = Screensaver.getReaderProgress
      local orig_type = G_reader_settings:read("screensaver_type")
      local orig_lastfile = G_reader_settings:read("lastfile")
      local orig_doc_cover =
        G_reader_settings:read("screensaver_document_cover")
      local orig_dir = G_reader_settings:read("screensaver_dir")

      local test_dir = DataStorage:getDataDir() .. "/test_screensaver_chain"
      local folder_dir = test_dir .. "/folder"
      local custom_img = test_dir .. "/custom.png"
      local open_book = test_dir .. "/open_book.epub"
      local custom_book = test_dir .. "/custom_book.epub"
      local folder_img = folder_dir .. "/folder.png"
      lfs.mkdir(test_dir)
      lfs.mkdir(folder_dir)
      ffiUtil.copyFile("resources/koreader.png", custom_img)
      ffiUtil.copyFile("resources/koreader.png", folder_img)
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", open_book)
      ffiUtil.copyFile("spec/front/unit/data/leaves.epub", custom_book)

      finally(function()
        Screensaver:cleanup()
        ReaderUI.instance = orig_instance
        FileManagerBookInfo.getCoverImage = orig_getCoverImage
        Screensaver.getReaderProgress = orig_getReaderProgress
        G_reader_settings:save("screensaver_type", orig_type)
        G_reader_settings:save("lastfile", orig_lastfile)
        G_reader_settings:save("screensaver_document_cover", orig_doc_cover)
        G_reader_settings:save("screensaver_dir", orig_dir)
        os.remove(custom_img)
        os.remove(open_book)
        os.remove(custom_book)
        os.remove(folder_img)
        lfs.rmdir(folder_dir)
        lfs.rmdir(test_dir)
      end)

      ReaderUI.instance = {
        document = { is_open_doc = true },
        doc_settings = {
          isTrue = function(_, key)
            return key == "exclude_screensaver"
          end,
          nilOrFalse = function()
            return false
          end,
        },
      }
      G_reader_settings:save("lastfile", open_book)
      G_reader_settings:save("screensaver_dir", folder_dir)
      G_reader_settings:save("screensaver_document_cover", custom_img)

      -- Excluded open book in cover / bookstatus / disable falls back to document_cover (NOT blocked by open book's exclude_screensaver)
      for _, mode in ipairs({ "cover", "bookstatus", "disable" }) do
        Screensaver:cleanup()
        G_reader_settings:save("screensaver_type", mode)
        Screensaver:setup()
        assert.are.equal("cover", Screensaver.screensaver_type, mode)
        assert.are.equal(custom_img, Screensaver.image_file, mode)
      end

      -- readingprogress without plugin support also falls back to document_cover
      Screensaver:cleanup()
      Screensaver.getReaderProgress = nil
      G_reader_settings:save("screensaver_type", "readingprogress")
      Screensaver:setup()
      assert.are.equal("cover", Screensaver.screensaver_type)
      assert.are.equal(custom_img, Screensaver.image_file)

      -- document_cover pointing to an ebook calls getCoverImage(nil, custom_book) even when ui.document exists
      local custom_bb = Blitbuffer.new(12, 12)
      local seen_doc, seen_file
      FileManagerBookInfo.getCoverImage = function(_, doc, file)
        seen_doc = doc
        seen_file = file
        return custom_bb
      end
      G_reader_settings:save("screensaver_document_cover", custom_book)
      for _, mode in ipairs({ "document_cover", "cover" }) do
        Screensaver:cleanup()
        seen_doc, seen_file = "unset", "unset"
        G_reader_settings:save("screensaver_type", mode)
        Screensaver:setup()
        assert.is_nil(seen_doc, mode)
        assert.are.equal(custom_book, seen_file, mode)
        assert.are.equal("cover", Screensaver.screensaver_type, mode)
        assert.are.equal(custom_bb, Screensaver.image, mode)
      end

      -- document_cover ebook without a cover falls back to random_image folder, then koreader.png
      FileManagerBookInfo.getCoverImage = function()
        return nil
      end
      Screensaver:cleanup()
      G_reader_settings:save("screensaver_type", "cover")
      Screensaver:setup()
      assert.are.equal("random_image", Screensaver.screensaver_type)
      assert.are.equal(folder_img, Screensaver.image_file)

      Screensaver:cleanup()
      G_reader_settings:save("screensaver_dir", nil)
      Screensaver:setup()
      assert.are.equal("random_image", Screensaver.screensaver_type)
      assert.are.equal("resources/koreader.png", Screensaver.image_file)

      -- cover mode with missing lastfile falls back to document_cover before random_image
      Screensaver:cleanup()
      ReaderUI.instance = nil
      G_reader_settings:save("lastfile", test_dir .. "/missing.epub")
      G_reader_settings:save("screensaver_dir", folder_dir)
      G_reader_settings:save("screensaver_document_cover", custom_img)
      G_reader_settings:save("screensaver_type", "cover")
      Screensaver:setup()
      assert.are.equal("cover", Screensaver.screensaver_type)
      assert.are.equal(custom_img, Screensaver.image_file)
    end
  )

  it(
    "should handle show with gesture lock, landscape rotation switch, and overlay messages",
    function()
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local shown_widgets = {}
      UIManager.show = function(_, w)
        table.insert(shown_widgets, w)
      end
      UIManager.close = function(_, w) end

      -- Set touch device and gesture delay
      local orig_isTouch = Device.isTouchDevice
      local orig_hasEink = Device.hasEinkScreen
      Device.isTouchDevice = function()
        return true
      end
      Device.hasEinkScreen = function()
        return true
      end

      G_reader_settings:save("screensaver_delay", "gesture")
      G_reader_settings:save("screensaver_type", "random_image")
      G_reader_settings:save("screensaver_img_background", "black")
      G_reader_settings:makeTrue("screensaver_show_message")

      -- Landscape orientation switch to upright
      Screen:setRotationMode(Screen.DEVICE_ROTATED_CLOCKWISE) -- 1 (odd -> landscape)
      Screensaver:setup("reboot", "System Rebooting...")
      Screensaver:show()

      assert.is_not_nil(Screensaver.screensaver_widget)
      assert.is_not_nil(Screensaver.screensaver_lock_widget)
      assert.are_equal(Screen.DEVICE_ROTATED_UPRIGHT, Screen:getRotationMode())

      -- Close in gesture mode
      Screensaver:close()

      Screensaver:cleanup()
      assert.is_nil(Screensaver.screensaver_widget)

      Device.isTouchDevice = orig_isTouch
      Device.hasEinkScreen = orig_hasEink
      G_reader_settings:save("screensaver_delay", nil)
      G_reader_settings:save("screensaver_type", nil)
      UIManager.show = orig_show
      UIManager.close = orig_close
    end
  )

  it("should handle SVG and image auto-rotation in screensaver", function()
    local orig_show = UIManager.show
    UIManager.show = function(_, w) end

    G_reader_settings:save("screensaver_type", "random_image")
    G_reader_settings:makeTrue("screensaver_rotate_auto_for_best_fit")
    Screensaver:setup()

    -- Test with SVG file path
    Screensaver.image_file = "spec/front/unit/data/sample.svg"
    Screensaver:show()
    assert.is_not_nil(Screensaver.screensaver_widget)
    Screensaver:cleanup()

    G_reader_settings:save("screensaver_type", nil)
    G_reader_settings:save("screensaver_rotate_auto_for_best_fit", nil)
    UIManager.show = orig_show
  end)

  it("should test isExcluded and dialog setters", function()
    local gettext = require("gettext")
    local orig_show = UIManager.show
    local orig_close = UIManager.close
    local orig_doc_cover = G_reader_settings:read("screensaver_document_cover")
    local orig_dir = G_reader_settings:read("screensaver_dir")
    finally(function()
      UIManager.show = orig_show
      UIManager.close = orig_close
      G_reader_settings:save("screensaver_document_cover", orig_doc_cover)
      G_reader_settings:save("screensaver_dir", orig_dir)
    end)

    local shown, closed = nil, nil
    UIManager.show = function(_, w)
      shown = w
    end
    UIManager.close = function(_, w)
      closed = w
    end

    G_reader_settings:save("screensaver_document_cover", "/tmp/custom.png")
    Screensaver:chooseFile()
    assert.is_not_nil(shown)
    assert.is_truthy(
      shown.title:find(gettext("Current custom image:"), 1, true)
    )
    assert.are.equal(gettext("Clear"), shown.buttons[2][1].text)
    assert.is_true(shown.buttons[2][1].enabled)
    shown.buttons[2][1].callback()
    assert.are.equal(shown, closed)
    assert.is_nil(G_reader_settings:readStr("screensaver_document_cover"))

    closed = nil
    G_reader_settings:save("screensaver_dir", "/tmp/custom_dir")
    Screensaver:chooseFolder()
    assert.is_not_nil(shown)
    assert.are.equal(gettext("Clear"), shown.buttons[2][1].text)
    assert.is_true(shown.buttons[2][1].enabled)
    shown.buttons[2][1].callback()
    assert.are.equal(shown, closed)
    assert.is_nil(G_reader_settings:readStr("screensaver_dir"))

    Screensaver:setMessage()
    assert.is_not_nil(shown)

    assert.is_boolean(Screensaver:isExcluded())
  end)

  it(
    "should fallback to disable when screensaver_type or screensaver_delay is unset",
    function()
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      finally(function()
        Screensaver:cleanup()
        UIManager.show = orig_show
        UIManager.close = orig_close
      end)
      local closed_widget = nil
      UIManager.show = function(_, w) end
      UIManager.close = function(_, w)
        closed_widget = w
      end

      -- When screensaver_type is unset, setup() defaults to "disable" and show() returns nil
      G_reader_settings:delete("screensaver_type")
      G_reader_settings:makeFalse("screensaver_show_message")
      Screensaver:setup()
      assert.are_equal("disable", Screensaver.screensaver_type)
      local ret = Screensaver:show()
      assert.is_nil(ret)
      assert.is_nil(Screensaver.screensaver_widget)

      -- When screensaver_delay is unset and screensaver_widget is set, close() falls back to "disable" and closes immediately
      G_reader_settings:delete("screensaver_delay")
      Screensaver.prefix = "screensaver_"
      local mock_widget = { id = "mock_widget" }
      Screensaver.screensaver_widget = mock_widget
      Screensaver:close()
      assert.are_equal(mock_widget, closed_widget)
    end
  )

  describe("Defect verifications", function()
    it(
      "should ensure addOverlayMessage does not swap w/h or create a hole at [1] when widget is nil",
      function()
        local orig_show = UIManager.show
        finally(function()
          Screensaver:cleanup()
          UIManager.show = orig_show
          G_reader_settings:delete("screensaver_type")
          G_reader_settings:delete("screensaver_show_message")
          Screensaver.overlay_message = nil
        end)
        UIManager.show = function() end

        G_reader_settings:save("screensaver_type", "disable")
        G_reader_settings:makeFalse("screensaver_show_message")
        Screensaver:setup()
        Screensaver.overlay_message = "Low battery warning"
        Screensaver:show()

        assert.is_not_nil(Screensaver.screensaver_widget)
        local root_widget = Screensaver.screensaver_widget.widget
        assert.is_not_nil(root_widget)
        assert.are.equal(Screen:getWidth(), root_widget.dimen.w)
        assert.are.equal(Screen:getHeight(), root_widget.dimen.h)
        assert.is_not_nil(root_widget[1])
      end
    )

    it(
      "should ensure expandSpecial reports 100% on page 1 of 1-page document",
      function()
        local ReaderUI = require("apps/reader/readerui")
        local orig_instance = ReaderUI.instance
        finally(function()
          ReaderUI.instance = orig_instance
          G_reader_settings:save("lastfile", nil)
        end)
        G_reader_settings:save("lastfile", "/fake/onepage.epub")

        ReaderUI.instance = {
          document = {
            hasHiddenFlows = function()
              return false
            end,
            getPageCount = function()
              return 1
            end,
            getTotalPagesLeft = function()
              return 0
            end,
          },
          view = { state = { page = 1 } },
          toc = {
            getChapterPagesLeft = function()
              return 0
            end,
          },
        }

        local res = Screensaver:expandSpecial("%p", "fallback")
        assert.are.equal("100", res)
      end
    )

    it(
      "handles corrupted non-string screensaver and lastfile settings safely",
      function()
        local orig_show = UIManager.show
        finally(function()
          Screensaver:cleanup()
          UIManager.show = orig_show
          G_reader_settings:delete("lastfile")
          G_reader_settings:delete("screensaver_type")
          G_reader_settings:delete("screensaver_show_message")
          G_reader_settings:delete("poweroff_screensaver_type")
          G_reader_settings:delete("poweroff_screensaver_message")
          G_reader_settings:delete("poweroff_screensaver_message_position")
        end)
        UIManager.show = function() end

        G_reader_settings:save("lastfile", { "bad" })
        assert.are.equal("fallback", Screensaver:expandSpecial("%T", "fallback"))
        assert.is_false(Screensaver:isExcluded())

        G_reader_settings:save("screensaver_type", "disable")
        G_reader_settings:save("screensaver_show_message", true)
        G_reader_settings:save("poweroff_screensaver_type", 99)
        G_reader_settings:save("poweroff_screensaver_message", { bad = true })
        G_reader_settings:save("poweroff_screensaver_message_position", 42)
        Screensaver:setup("poweroff", "Powering off")
        assert.are.equal("disable", Screensaver.screensaver_type)
        assert.has_no.errors(function()
          Screensaver:show()
        end)
        assert.is_not_nil(Screensaver.screensaver_widget)
      end
    )

    it("skips duplicate prefixed reads when event is nil", function()
      local orig_show = UIManager.show
      local orig_readStr = G_reader_settings.readStr
      finally(function()
        Screensaver:cleanup()
        UIManager.show = orig_show
        G_reader_settings.readStr = orig_readStr
        G_reader_settings:delete("screensaver_type")
        G_reader_settings:delete("screensaver_show_message")
        G_reader_settings:delete("screensaver_dir")
        G_reader_settings:delete("screensaver_message")
        G_reader_settings:delete("screensaver_message_position")
      end)
      UIManager.show = function() end

      G_reader_settings:save("screensaver_type", "random_image")
      G_reader_settings:save("screensaver_show_message", true)
      G_reader_settings:save("screensaver_dir", 123)
      G_reader_settings:save("screensaver_message", { bad = true })
      G_reader_settings:save("screensaver_message_position", 42)

      local calls = {}
      G_reader_settings.readStr = function(s, key, ...)
        calls[key] = (calls[key] or 0) + 1
        return orig_readStr(s, key, ...)
      end

      Screensaver:setup(nil)
      assert.has_no.errors(function()
        Screensaver:show()
      end)
      assert.are.equal(1, calls.screensaver_dir)
      assert.are.equal(1, calls.screensaver_message)
      assert.are.equal(1, calls.screensaver_message_position)
    end)
  end)
end)
