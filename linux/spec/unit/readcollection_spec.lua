describe("ReadCollection module", function()
  local ReadCollection
  local FFIUtil, lfs
  local orig_realpath, orig_attributes
  local collection_file

  setup(function()
    require("commonrequire")
    local DataStorage = require("datastorage")
    collection_file = DataStorage:getSettingsDir() .. "/collection.lua"

    FFIUtil = require("ffi/util")
    lfs = require("libs/libkoreader-lfs")

    orig_realpath = FFIUtil.realpath
    orig_attributes = lfs.attributes

    -- Mock FFIUtil.realpath to support mock files
    FFIUtil.realpath = function(path)
      local path_str = tostring(path)
      local found = string.find(path_str, "mock", 1, true)
      if found then
        return "/mock/path/" .. path_str
      end
      return orig_realpath(path)
    end

    -- Mock lfs.attributes to support mock files and mock modification time
    lfs.attributes = function(path, request)
      local path_str = tostring(path)
      local found = string.find(path_str, "mock", 1, true)
      if found then
        if request == "modification" then
          return 123456
        end
        return { mode = "file", size = 100 }
      end
      return orig_attributes(path, request)
    end
  end)

  teardown(function()
    FFIUtil.realpath = orig_realpath
    lfs.attributes = orig_attributes
  end)

  before_each(function()
    -- Clean up collection file before each test to ensure isolation
    os.remove(collection_file)
    package.loaded["readcollection"] = nil -- force reload to re-initialize
    ReadCollection = require("readcollection")
  end)

  after_each(function()
    os.remove(collection_file)
  end)

  it("should initialize with default favorites collection", function()
    assert.truthy(ReadCollection.coll)
    assert.truthy(ReadCollection.coll["favorites"])
    assert.are.same({}, ReadCollection.coll["favorites"])
  end)

  describe("Collection Management", function()
    it("should add a new collection", function()
      ReadCollection:addCollection("my_books")
      assert.truthy(ReadCollection.coll["my_books"])
      assert.are.same({}, ReadCollection.coll["my_books"])
      assert.truthy(ReadCollection.coll_order["my_books"])
    end)

    it("should rename a collection", function()
      ReadCollection:addCollection("my_books")
      ReadCollection:renameCollection("my_books", "read_later")
      assert.falsy(ReadCollection.coll["my_books"])
      assert.truthy(ReadCollection.coll["read_later"])
      assert.are.same({}, ReadCollection.coll["read_later"])
    end)

    it("should preserve collection on same-name or missing rename", function()
      ReadCollection:addCollection("my_books")
      ReadCollection:addItem("mock-same.epub", "my_books")
      local orig_order = ReadCollection.coll_order["my_books"]

      ReadCollection:renameCollection("my_books", "my_books")
      assert.truthy(ReadCollection.coll["my_books"])
      assert.are.equal(orig_order, ReadCollection.coll_order["my_books"])
      assert.is_true(
        ReadCollection:isFileInCollection("mock-same.epub", "my_books")
      )

      ReadCollection:renameCollection("nonexistent_coll", "other_coll")
      assert.is_nil(ReadCollection.coll["other_coll"])
      assert.is_nil(ReadCollection.coll_order["other_coll"])
    end)

    it("should remove a collection", function()
      ReadCollection:addCollection("my_books")
      ReadCollection:removeCollection("my_books")
      assert.falsy(ReadCollection.coll["my_books"])
      assert.falsy(ReadCollection.coll_order["my_books"])
    end)
  end)

  describe("Item Management", function()
    before_each(function()
      ReadCollection:addCollection("my_books")
    end)

    it("should add an item to a collection", function()
      local mock_file = "mock-file-1.epub"
      ReadCollection:addItem(mock_file, "my_books")

      local expected_path = "/mock/path/" .. mock_file
      assert.is_true(ReadCollection:isFileInCollection(mock_file, "my_books"))
      assert.is_true(ReadCollection:isFileInCollections(mock_file))

      local collections = ReadCollection:getCollectionsWithFile(mock_file)
      assert.truthy(collections["my_books"])

      local item = ReadCollection.coll["my_books"][expected_path]
      assert.truthy(item)
      assert.are.equal(expected_path, item.file)
      assert.are.equal("mock-file-1.epub", item.text)
      assert.are.equal(1, item.order)
    end)

    it("should remove an item from a collection", function()
      local mock_file = "mock-file-1.epub"
      ReadCollection:addItem(mock_file, "my_books")
      assert.is_true(ReadCollection:isFileInCollection(mock_file, "my_books"))

      ReadCollection:removeItem(mock_file, "my_books")
      assert.is_false(ReadCollection:isFileInCollection(mock_file, "my_books"))
    end)

    it("should update item path when renamed", function()
      local mock_file = "mock-file-1.epub"
      ReadCollection:addItem(mock_file, "my_books")

      local new_mock_file = "mock-file-1-renamed.epub"
      ReadCollection:updateItem(mock_file, new_mock_file)

      assert.is_false(ReadCollection:isFileInCollection(mock_file, "my_books"))
      assert.is_true(
        ReadCollection:isFileInCollection(new_mock_file, "my_books")
      )
    end)
  end)

  describe("Ordering", function()
    it("should return ordered collection", function()
      ReadCollection:addCollection("ordered_coll")
      ReadCollection:addItem("mock-file-b.epub", "ordered_coll") -- order 1
      ReadCollection:addItem("mock-file-a.epub", "ordered_coll") -- order 2

      local ordered = ReadCollection:getOrderedCollection("ordered_coll")
      assert.are.equal(2, #ordered)
      assert.are.equal("/mock/path/mock-file-b.epub", ordered[1].file)
      assert.are.equal("/mock/path/mock-file-a.epub", ordered[2].file)

      -- Update order manually (swap them in the array)
      local temp = ordered[1]
      ordered[1] = ordered[2]
      ordered[2] = temp

      ReadCollection:updateCollectionOrder("ordered_coll", ordered)

      local new_ordered = ReadCollection:getOrderedCollection("ordered_coll")
      assert.are.equal("/mock/path/mock-file-a.epub", new_ordered[1].file)
      assert.are.equal("/mock/path/mock-file-b.epub", new_ordered[2].file)
    end)

    it("should update collection list order", function()
      ReadCollection:addCollection("coll_x")
      ReadCollection:addCollection("coll_y")
      local list = { { name = "coll_y" }, { name = "coll_x" } }
      ReadCollection:updateCollectionListOrder(list)
      assert.are.equal(1, ReadCollection.coll_order["coll_y"])
      assert.are.equal(2, ReadCollection.coll_order["coll_x"])
    end)
  end)

  describe("Batch Operations", function()
    before_each(function()
      ReadCollection:addCollection("batch_coll1")
      ReadCollection:addCollection("batch_coll2")
    end)

    it("should addRemoveItemMultiple and addItemsMultiple", function()
      local mock_file = "mock-batch-1.epub"
      ReadCollection:addRemoveItemMultiple(
        mock_file,
        { batch_coll1 = true, batch_coll2 = true }
      )
      assert.is_true(
        ReadCollection:isFileInCollection(mock_file, "batch_coll1")
      )
      assert.is_true(
        ReadCollection:isFileInCollection(mock_file, "batch_coll2")
      )

      -- Remove from batch_coll2 by omitting it from table
      ReadCollection:addRemoveItemMultiple(mock_file, { batch_coll1 = true })
      assert.is_true(
        ReadCollection:isFileInCollection(mock_file, "batch_coll1")
      )
      assert.is_false(
        ReadCollection:isFileInCollection(mock_file, "batch_coll2")
      )

      -- addItemsMultiple
      local files =
        { ["mock-batch-2.epub"] = true, ["mock-batch-3.epub"] = true }
      ReadCollection:addItemsMultiple(files, { batch_coll2 = true })
      assert.is_true(
        ReadCollection:isFileInCollection("mock-batch-2.epub", "batch_coll2")
      )
      assert.is_true(
        ReadCollection:isFileInCollection("mock-batch-3.epub", "batch_coll2")
      )
    end)

    it("should removeItems and removeItemsByPath", function()
      ReadCollection:addItem("mock-del-1.epub", "batch_coll1")
      ReadCollection:addItem("mock-del-2.epub", "batch_coll1")

      local files = { ["mock-del-1.epub"] = true }
      ReadCollection:removeItems(files)
      assert.is_false(
        ReadCollection:isFileInCollection("mock-del-1.epub", "batch_coll1")
      )
      assert.is_true(
        ReadCollection:isFileInCollection("mock-del-2.epub", "batch_coll1")
      )

      ReadCollection:removeItemsByPath("/mock/path")
      assert.is_false(
        ReadCollection:isFileInCollection("mock-del-2.epub", "batch_coll1")
      )
    end)

    it("should updateItems and updateItemsByPath", function()
      ReadCollection:addItem("mock-mv-1.epub", "batch_coll1")
      local files = { ["mock-mv-1.epub"] = true }
      ReadCollection:updateItems(files, "/mock/new_path")
      assert.is_false(
        ReadCollection:isFileInCollection("mock-mv-1.epub", "batch_coll1")
      )
      assert.is_true(
        ReadCollection:isFileInCollection(
          "/mock/new_path/mock-mv-1.epub",
          "batch_coll1"
        )
      )

      ReadCollection:addItem("mock-mv-2.epub", "batch_coll1")
      ReadCollection:addItem("mock-mv-3.epub", "batch_coll1")
      ReadCollection:addItem("mock-mv-4.epub", "batch_coll1")
      ReadCollection:updateItemsByPath("/mock/path", "/mock/folder_path")

      assert.is_false(
        ReadCollection:isFileInCollection("mock-mv-2.epub", "batch_coll1")
      )
      assert.is_false(
        ReadCollection:isFileInCollection("mock-mv-3.epub", "batch_coll1")
      )
      assert.is_false(
        ReadCollection:isFileInCollection("mock-mv-4.epub", "batch_coll1")
      )
      assert.is_true(
        ReadCollection:isFileInCollection(
          "/mock/folder_path/mock-mv-2.epub",
          "batch_coll1"
        )
      )
      assert.is_true(
        ReadCollection:isFileInCollection(
          "/mock/folder_path/mock-mv-3.epub",
          "batch_coll1"
        )
      )
      assert.is_true(
        ReadCollection:isFileInCollection(
          "/mock/folder_path/mock-mv-4.epub",
          "batch_coll1"
        )
      )
    end)
  end)

  describe("Prefix Boundaries", function()
    it("does not collide with sibling folders or crash on missing targets in updateItemsByPath and removeItemsByPath", function()
      local DataStorage = require("datastorage")
      local util = require("util")
      local base = DataStorage:getSettingsDir() .. "/prefix_coll_test"
      local sci_dir = base .. "/sci"
      local sci_sub = sci_dir .. "/sub"
      local scifi_dir = base .. "/scifi"
      local short_dir = base .. "/short"
      local shortly_dir = base .. "/shortly"
      local sci_book = sci_dir .. "/a.epub"
      local sci_sub_book = sci_sub .. "/b.epub"
      local scifi_book = scifi_dir .. "/c.epub"
      local shortly_book = shortly_dir .. "/d.epub"

      FFIUtil.purgeDir(base)
      assert.is_true(util.makePath(sci_sub))
      assert.is_true(util.makePath(scifi_dir))
      assert.is_true(util.makePath(shortly_dir))
      for _, path in ipairs({ sci_book, sci_sub_book, scifi_book, shortly_book }) do
        local f = assert(io.open(path, "w"))
        f:write("book")
        f:close()
      end

      finally(function()
        FFIUtil.purgeDir(base)
      end)

      local sci_real = assert(orig_realpath(sci_dir))
      local scifi_book_real = assert(orig_realpath(scifi_book))
      local shortly_book_real = assert(orig_realpath(shortly_book))

      ReadCollection:addItem(sci_book, "favorites")
      ReadCollection:addItem(sci_sub_book, "favorites")
      ReadCollection:addItem(scifi_book, "favorites")
      ReadCollection:addItem(shortly_book, "favorites")

      -- Rename sci -> short (no trailing slash); scifi/c.epub must stay untouched.
      assert.is_true(os.rename(sci_real, short_dir))
      local short_real = assert(orig_realpath(short_dir))
      ReadCollection:updateItemsByPath(sci_real, short_real)

      assert.is_true(
        ReadCollection:isFileInCollection(short_real .. "/a.epub", "favorites")
      )
      assert.is_true(
        ReadCollection:isFileInCollection(
          short_real .. "/sub/b.epub",
          "favorites"
        )
      )
      assert.is_true(
        ReadCollection:isFileInCollection(scifi_book_real, "favorites")
      )
      assert.is_nil(ReadCollection.coll["favorites"][base .. "/shortfi/c.epub"])

      -- removeItemsByPath after folder purge must handle missing directory on disk
      -- and leave sibling shortly/d.epub untouched.
      FFIUtil.purgeDir(short_real)
      ReadCollection:removeItemsByPath(short_real)
      assert.is_false(
        ReadCollection:isFileInCollection(short_real .. "/a.epub", "favorites")
      )
      assert.is_false(
        ReadCollection:isFileInCollection(
          short_real .. "/sub/b.epub",
          "favorites"
        )
      )
      assert.is_true(
        ReadCollection:isFileInCollection(shortly_book_real, "favorites")
      )

      -- Trailing slash normalization in removeItemsByPath and nil buildEntry guard in _updateItem.
      assert.is_true(util.makePath(sci_dir))
      local f2 = assert(io.open(sci_book, "w"))
      f2:write("book2")
      f2:close()
      ReadCollection:addItem(sci_book, "favorites")
      ReadCollection:removeItemsByPath(sci_real .. "/")
      assert.is_false(
        ReadCollection:isFileInCollection(sci_book, "favorites")
      )
      assert.is_true(
        ReadCollection:isFileInCollection(scifi_book_real, "favorites")
      )

      local f3 = assert(io.open(sci_book, "w"))
      f3:write("book3")
      f3:close()
      ReadCollection:addItem(sci_book, "favorites")
      ReadCollection:updateItemsByPath(sci_real, base .. "/does_not_exist")
      assert.is_false(
        ReadCollection:isFileInCollection(sci_book, "favorites")
      )
    end)
  end)

  describe("Corrupted Persistence", function()
    it("recovers from corrupted collection.lua entries and settings on reload", function()
      local DataStorage = require("datastorage")
      local util = require("util")
      local base = DataStorage:getSettingsDir() .. "/corrupt_coll_test"
      local valid_book = base .. "/valid.epub"
      FFIUtil.purgeDir(base)
      assert.is_true(util.makePath(base))
      local bf = assert(io.open(valid_book, "w"))
      bf:write("book")
      bf:close()
      local valid_real = assert(orig_realpath(valid_book))

      finally(function()
        FFIUtil.purgeDir(base)
      end)

      local function reload_with(content)
        local cf = assert(io.open(collection_file, "w"))
        cf:write(content)
        cf:close()
        package.loaded["readcollection"] = nil
        ReadCollection = require("readcollection")
        return ReadCollection
      end

      -- Syntax error in collection.lua still initializes default favorites collection.
      local rc_syntax = reload_with("not valid lua @@")
      assert.are.same({}, rc_syntax.coll["favorites"])
      assert.are.equal(1, rc_syntax.coll_order["favorites"])

      -- Corrupted non-table favorites entry must not leave ReadCollection.coll.favorites nil.
      local rc_bad_fav = reload_with('return { favorites = "bad", [123] = "bad_key" }')
      assert.are.same({}, rc_bad_fav.coll["favorites"])
      assert.are.equal(1, rc_bad_fav.coll_order["favorites"])
      assert.is_false(rc_bad_fav:isFileInCollection(valid_real, "favorites"))
      rc_bad_fav:addItem(valid_real, "favorites")
      assert.is_true(rc_bad_fav:isFileInCollection(valid_real, "favorites"))

      -- Mixed valid/malformed entries and corrupted settings.order recover cleanly.
      local rc_mixed = reload_with(
        "return {\n"
          .. "  favorites = { settings = 'bad' },\n"
          .. "  bad_coll = \"not-a-table\",\n"
          .. "  nan_coll = { settings = { order = 0 / 0 } },\n"
          .. "  inf_coll = { settings = { order = 1 / 0 } },\n"
          .. "  ninf_coll = { settings = { order = -1 / 0 } },\n"
          .. "  [42] = { { file = "
          .. string.format("%q", valid_real)
          .. ", order = 1 } },\n"
          .. "  good_coll = {\n"
          .. '    settings = { order = "bad" },\n'
          .. '    "bad_row",\n'
          .. "    {},\n"
          .. string.format("    { file = %q },\n", valid_real)
          .. '    { file = "", order = 1 },\n'
          .. "    { file = 999, order = 1 },\n"
          .. string.format('    { file = %q, order = "bad" },\n', valid_real)
          .. string.format("    { file = %q, order = 2 },\n", valid_real)
          .. "  },\n"
          .. "}\n"
      )
      assert.is_nil(rc_mixed.coll["bad_coll"])
      assert.is_nil(rc_mixed.coll[42])
      assert.are.equal(1, rc_mixed.coll_order["favorites"])
      assert.are.equal(1, rc_mixed.coll_order["nan_coll"])
      assert.are.equal(1, rc_mixed.coll_order["inf_coll"])
      assert.are.equal(1, rc_mixed.coll_order["ninf_coll"])
      assert.are.equal(1, rc_mixed.coll_order["good_coll"])
      assert.are.equal(2, rc_mixed:getCollectionMaxOrder("good_coll"))
      local ordered = rc_mixed:getOrderedCollection("good_coll")
      assert.are.equal(1, #ordered)
      assert.are.equal(valid_real, ordered[1].file)
      assert.are.equal(2, ordered[1].order)
    end)
  end)

  describe("Disk Persistence Round Trip", function()
    local DataStorage, util

    local function touch_book(path)
      util.makePath((util.splitFilePathName(path)))
      local h = assert(io.open(path, "w"))
      h:write("book")
      h:close()
      return assert(FFIUtil.realpath(path))
    end

    local function reload_rc()
      package.loaded["readcollection"] = nil
      ReadCollection = require("readcollection")
      return ReadCollection
    end

    local function snapshot(rc)
      local s = { order = {}, coll = {} }
      for name, order in pairs(rc.coll_order) do
        s.order[name] = order
      end
      for name, coll in pairs(rc.coll) do
        local items = {}
        for file, item in pairs(coll) do
          table.insert(items, file .. "|" .. tostring(item.order))
        end
        table.sort(items)
        s.coll[name] = items
      end
      return s
    end

    local function assert_roundtrip()
      local before = snapshot(ReadCollection)
      local reloaded = reload_rc()
      assert.are.same(before, snapshot(reloaded))
      return reloaded
    end

    setup(function()
      DataStorage = require("datastorage")
      util = require("util")
    end)

    it("persists collection management mutators across reload", function()
      local base = DataStorage:getDataDir() .. "/coll_mgmt_rt"
      FFIUtil.purgeDir(base)
      finally(function()
        os.remove(collection_file)
        FFIUtil.purgeDir(base)
        package.loaded["readcollection"] = nil
      end)

      local a = touch_book(base .. "/a.epub")
      ReadCollection:addCollection("alpha")
      ReadCollection:addCollection("beta")
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.alpha and ReadCollection.coll.beta)

      ReadCollection:addItem(a, "alpha")
      ReadCollection:updateCollectionListOrder({
        { name = "beta" },
        { name = "alpha" },
        { name = "favorites" },
      })
      assert_roundtrip()
      assert.are.equal(1, ReadCollection.coll_order.beta)
      assert.are.equal(2, ReadCollection.coll_order.alpha)

      ReadCollection:renameCollection("alpha", "alpha2")
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.alpha)
      assert.truthy(ReadCollection.coll.alpha2[a])

      ReadCollection:removeCollection("beta")
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.beta)
      assert.is_nil(ReadCollection.coll_order.beta)
    end)

    it("persists item add, replace, reorder, and remove mutators across reload", function()
      local base = DataStorage:getDataDir() .. "/coll_items_rt"
      FFIUtil.purgeDir(base)
      finally(function()
        os.remove(collection_file)
        FFIUtil.purgeDir(base)
        package.loaded["readcollection"] = nil
      end)

      local a = touch_book(base .. "/a.epub")
      local b = touch_book(base .. "/b.epub")
      local c = touch_book(base .. "/c.epub")
      local d = touch_book(base .. "/d.epub")

      ReadCollection:addCollection("c1")
      ReadCollection:addCollection("c2")
      ReadCollection:addItem(a, "favorites")
      ReadCollection:addItem(b, "c1")
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.favorites[a] and ReadCollection.coll.c1[b])

      ReadCollection:addItemsMultiple({ [c] = true, [d] = true }, { c1 = true, c2 = true })
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.c1[c] and ReadCollection.coll.c2[d])

      ReadCollection:addRemoveItemMultiple(a, { c2 = true })
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.c2[a])
      assert.is_nil(ReadCollection.coll.favorites[a])

      local ordered = ReadCollection:getOrderedCollection("c1")
      local reversed = {}
      for i = #ordered, 1, -1 do
        table.insert(reversed, ordered[i])
      end
      ReadCollection:updateCollectionOrder("c1", reversed)
      assert_roundtrip()
      assert.are.equal(reversed[1].file, ReadCollection:getOrderedCollection("c1")[1].file)

      ReadCollection:removeItem(d, "c2")
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.c2[d])
      assert.truthy(ReadCollection.coll.c1[d])

      ReadCollection:addItem(d, "favorites")
      ReadCollection:removeItem(d)
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.favorites[d])
      assert.is_nil(ReadCollection.coll.c1[d])
      assert.is_true(ReadCollection:isFileInCollections(b))
      assert.is_false(ReadCollection:isFileInCollections(d))

      ReadCollection:removeItems({ [a] = true, [c] = true })
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.c2[a])
      assert.is_nil(ReadCollection.coll.c1[c])
      assert.is_nil(ReadCollection.coll.c2[c])
    end)

    it("persists path moves and drops deleted books on reload", function()
      local base = DataStorage:getDataDir() .. "/coll_paths_rt"
      FFIUtil.purgeDir(base)
      finally(function()
        os.remove(collection_file)
        FFIUtil.purgeDir(base)
        package.loaded["readcollection"] = nil
      end)

      local a = touch_book(base .. "/a.epub")
      local b = touch_book(base .. "/b.epub")
      local d = touch_book(base .. "/d.epub")
      assert.is_true(util.makePath(base .. "/sub"))

      ReadCollection:addCollection("c1")
      ReadCollection:addItem(a, "c1")
      ReadCollection:addItem(b, "c1")
      ReadCollection:addItem(d, "favorites")
      assert_roundtrip()

      local a2 = base .. "/a2.epub"
      assert.is_true(os.rename(a, a2))
      ReadCollection:updateItem(a, a2)
      a = assert(FFIUtil.realpath(a2))
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.c1[a])

      local sub = assert(FFIUtil.realpath(base .. "/sub"))
      assert.is_true(os.rename(b, sub .. "/b.epub"))
      ReadCollection:updateItems({ [b] = true }, sub)
      b = sub .. "/b.epub"
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.c1[b])

      local sub2 = base .. "/sub2"
      assert.is_true(os.rename(sub, sub2))
      sub2 = assert(FFIUtil.realpath(sub2))
      ReadCollection:updateItemsByPath(sub, sub2)
      b = sub2 .. "/b.epub"
      assert_roundtrip()
      assert.truthy(ReadCollection.coll.c1[b])

      FFIUtil.purgeDir(sub2)
      ReadCollection:removeItemsByPath(sub2)
      assert_roundtrip()
      assert.is_nil(ReadCollection.coll.c1[b])

      assert.is_true(os.remove(d))
      assert.has_no.errors(function()
        reload_rc()
      end)
      assert.is_nil(ReadCollection.coll.favorites[d])
    end)
  end)
end)
