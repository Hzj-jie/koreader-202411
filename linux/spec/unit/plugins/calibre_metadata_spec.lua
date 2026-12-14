describe("Calibre Metadata plugin module", function()
  local CalibreMetadata, rapidjson, util

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    rapidjson = require("rapidjson")
    util = require("util")
    CalibreMetadata = require("plugins/calibre.koplugin/metadata")
  end)

  it("should add, retrieve, and remove books in metadata instance", function()
    local meta = setmetatable({
      books = rapidjson.array({}),
    }, { __index = CalibreMetadata })

    local book = {
      uuid = "uuid-12345",
      lpath = "books/test.epub",
      title = "Test Book",
      authors = { "Author Name" },
      size = 1024,
    }

    meta:addBook(book)
    assert.are.equal(1, #meta.books)

    local uuid, index = meta:getBookUuid("books/test.epub")
    assert.are.equal("uuid-12345", uuid)
    assert.are.equal(1, index)

    local book_data = meta:getBookMetadata(1)
    assert.is_table(book_data)
    assert.are.equal("Test Book", book_data.title)

    local book_id = meta:getBookId(1)
    assert.are.equal(1, book_id.priKey)
    assert.are.equal("uuid-12345", book_id.uuid)
    assert.are.equal("books/test.epub", book_id.lpath)

    -- Updating existing book replaces at same index
    local updated_book = {
      uuid = "uuid-12345",
      lpath = "books/test.epub",
      title = "Updated Title",
      authors = { "Author Name" },
      size = 2048,
    }
    meta:addBook(updated_book)
    assert.are.equal(1, #meta.books)
    assert.are.equal("Updated Title", meta:getBookMetadata(1).title)

    meta:removeBook("books/test.epub")
    assert.are.equal(0, #meta.books)
    assert.are.equal("none", meta:getBookUuid("books/test.epub"))
  end)

  it("should load and save device info JSON", function()
    local tmp_file = os.tmpname()
    local meta = setmetatable({
      drive = rapidjson.array({}),
      driveinfo = tmp_file,
    }, { __index = CalibreMetadata })

    meta:saveDeviceInfo({ device_name = "KOReader-Test", drive_id = "123" })

    local loaded = meta:loadDeviceInfo(tmp_file)
    assert.is_table(loaded)
    assert.are.equal("KOReader-Test", loaded.device_name)

    os.remove(tmp_file)
  end)

  it("should load and save book list JSON file", function()
    local tmp_file = os.tmpname()
    local meta = setmetatable({
      books = rapidjson.array({
        { uuid = "abc", lpath = "a.epub", title = "A" },
      }),
      metadata = tmp_file,
    }, { __index = CalibreMetadata })

    meta:saveBookList()

    local loaded_books = meta:loadBookList()
    assert.is_table(loaded_books)

    os.remove(tmp_file)
  end)

  it("should clean unused fields and reset temporary state", function()
    local tmp_file = os.tmpname()
    local meta = setmetatable({
      books = rapidjson.array({
        {
          uuid = "uuid-1",
          lpath = "a.epub",
          title = "Book A",
          extra_garbage = "unused_field",
        },
      }),
      metadata = tmp_file,
      path = "/calibre",
      driveinfo = "/calibre/driveinfo.calibre",
    }, { __index = CalibreMetadata })

    -- Normal cleanUnused dumps to file
    meta:cleanUnused(false)
    assert.is_nil(meta.books[1].extra_garbage)
    assert.are.equal("Book A", meta.books[1].title)

    -- Search cleanUnused does not dump
    meta:cleanUnused(true)
    assert.is_nil(meta.books[1].uuid) -- uuid excluded from search_used_metadata

    -- Reset state
    meta:clean()
    assert.are.equal(0, #meta.books)
    assert.is_nil(meta.path)
    assert.is_nil(meta.driveinfo)
    assert.is_nil(meta.metadata)

    os.remove(tmp_file)
  end)

  it(
    "strips rapidjson.null and normalizes missing lists only in search mode",
    function()
      local tmp_file = os.tmpname()
      finally(function()
        os.remove(tmp_file)
      end)

      local raw_book = {
        uuid = "uuid-search",
        lpath = "b.epub",
        size = 2048,
        title = rapidjson.null,
        series = rapidjson.null,
        series_index = rapidjson.null,
        authors = rapidjson.null,
        tags = { "Sci-Fi" },
      }

      local meta_search = setmetatable({
        books = rapidjson.array({ raw_book }),
        metadata = tmp_file,
      }, { __index = CalibreMetadata })
      meta_search:cleanUnused(true)

      local slim_search = meta_search.books[1]
      assert.is_nil(getmetatable(slim_search))
      assert.is_nil(slim_search.title)
      assert.is_nil(slim_search.series)
      assert.is_nil(slim_search.series_index)
      assert.are.same({}, slim_search.authors)
      assert.is_nil(getmetatable(slim_search.authors))
      assert.are.same({ "Sci-Fi" }, slim_search.tags)

      local meta_disk = setmetatable({
        books = rapidjson.array({
          {
            uuid = "uuid-disk",
            lpath = "c.epub",
            title = "Disk Book",
            size = 512,
          },
        }),
        metadata = tmp_file,
      }, { __index = CalibreMetadata })
      meta_disk:cleanUnused(false)

      local f = assert(io.open(tmp_file, "rb"))
      local dumped = f:read("*a")
      f:close()
      assert.is_truthy(dumped:find('"series": null', 1, true) or dumped:find('"series":null', 1, true))
      assert.is_truthy(dumped:find('"authors": []', 1, true) or dumped:find('"authors":[]', 1, true))
    end
  )

  it(
    "should prune all deleted books when consecutive books are missing",
    function()
      local old_exists = util.fileExists
      local saved = false

      local meta = setmetatable({
        path = "/fake/calibre",
        metadata = "/fake/calibre/metadata.calibre",
        books = rapidjson.array({
          { uuid = "uuid-1", lpath = "missing1.epub", title = "Missing 1" },
          { uuid = "uuid-2", lpath = "missing2.epub", title = "Missing 2" },
          { uuid = "uuid-3", lpath = "present3.epub", title = "Present 3" },
        }),
        saveBookList = function()
          saved = true
        end,
      }, { __index = CalibreMetadata })

      util.fileExists = function(filepath)
        if filepath:find("missing1.epub", 1, true) then
          return false
        elseif filepath:find("missing2.epub", 1, true) then
          return false
        end
        return true
      end

      local pruned_count = meta:prune()
      assert.are.equal(2, pruned_count)
      assert.are.equal(1, #meta.books)
      assert.are.equal("uuid-3", meta.books[1].uuid)
      assert.are.equal("none", meta:getBookUuid("missing2.epub"))
      assert.is_true(saved)

      util.fileExists = old_exists
    end
  )

  it(
    "loadBookList projects used_metadata fields, handles null/empty fields, and rejects invalid payloads",
    function()
      local tmp_file = os.tmpname()
      finally(function()
        os.remove(tmp_file)
      end)

      local fh = assert(io.open(tmp_file, "wb"))
      fh:write(
        '[{"uuid":"u1","lpath":"a.epub","last_modified":"2026-01-01","size":42,"title":"Book","authors":["A1"],"tags":["T1"],"series":null,"series_index":1.5,"comments":"heavy","user_metadata":{"extra":true}},{"uuid":"u2","lpath":"b.epub","title":"Malformed Authors","authors":{},"tags":["T2"]}]'
      )
      fh:close()

      local meta = setmetatable({
        metadata = tmp_file,
      }, { __index = CalibreMetadata })

      local books = meta:loadBookList()
      assert.are.same({
        {
          uuid = "u1",
          lpath = "a.epub",
          last_modified = "2026-01-01",
          size = 42,
          title = "Book",
          authors = { "A1" },
          tags = { "T1" },
          series_index = 1.5,
        },
        {
          uuid = "u2",
          lpath = "b.epub",
          title = "Malformed Authors",
          tags = { "T2" },
        },
      }, books)

      local bad_fh = assert(io.open(tmp_file, "wb"))
      bad_fh:write('{"not":"an array"}')
      bad_fh:close()
      assert.are.same({}, meta:loadBookList())
    end
  )
end)
