describe("Calibre Metadata plugin module", function()
  local CalibreMetadata, rapidjson

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    rapidjson = require("rapidjson")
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

    meta:removeBook("books/test.epub")
    assert.are.equal(0, #meta.books)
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
end)
