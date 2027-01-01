describe("ReadHistory module", function()
  local DocSettings
  local DataStorage
  local joinPath
  local mkdir
  local realpath
  local reload
  local lfs
  local Util
  local now = 61

  local function file(name)
    return joinPath(DataStorage:getDataDir(), name)
  end

  local function test_data_dir()
    return joinPath(DataStorage:getDataDir(), "testdata")
  end

  local function test_file(name)
    return joinPath(test_data_dir(), name)
  end

  local function legacy_history_file(name)
    return DocSettings:getHistoryPath(realpath(test_file(name)))
  end

  local function rm(filename)
    os.remove(filename)
  end

  local function mv(source, target)
    os.rename(source, target)
  end

  local function touch(filename)
    -- Create file if need be
    local f = io.open(filename, "w")
    f:close()
    -- Increment by 61s every time we're called
    now = now + 61
    lfs.touch(filename, now, now)
  end

  local function assert_item_is(h, i, name, fileRemoved)
    assert.is.same(name, h.hist[i].text)
    assert.is.same(joinPath(realpath(test_data_dir()), name), h.hist[i].file)
    if fileRemoved then
      assert.is_nil(realpath(test_file(name)))
    else
      assert.is.same(realpath(test_file(name)), h.hist[i].file)
    end
  end

  setup(function()
    require("commonrequire")
    DocSettings = require("docsettings")
    DataStorage = require("datastorage")
    joinPath = require("ffi/util").joinPath
    mkdir = require("libs/libkoreader-lfs").mkdir
    realpath = require("ffi/util").realpath
    reload = function()
      return package.reload("readhistory")
    end
    lfs = require("libs/libkoreader-lfs")
    Util = require("util")

    mkdir(joinPath(DataStorage:getDataDir(), "testdata"))
  end)

  it("should read empty history.lua", function()
    rm(file("history.lua"))
    local h = reload()
    assert.is.same(#h.hist, 0)
    touch(file("history.lua"))
    h = reload()
    assert.is.same(#h.hist, 0)
  end)

  it("should read non-empty history.lua", function()
    rm(file("history.lua"))
    local h = reload()
    touch(test_file("a"))
    now = now + 61
    h:addItem(test_file("a"), now)
    h = reload()
    assert.is.same(1, #h.hist)
    assert_item_is(h, 1, "a")
    rm(test_file("a"))
  end)

  it("should order legacy and history.lua", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    mkdir(DataStorage:getHistoryDir())
    touch(legacy_history_file("b"))
    h = reload()
    assert.is.same(2, #h.hist)
    assert_item_is(h, 1, "b")
    assert_item_is(h, 2, "a")
    rm(legacy_history_file("b"))
    rm(test_file("a"))
    rm(test_file("b"))
  end)

  it("should read legacy history folder", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    touch(test_file("d"))
    touch(test_file("e"))
    touch(test_file("f"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("f"), now)
    mkdir(DataStorage:getHistoryDir())
    touch(legacy_history_file("c"))
    touch(legacy_history_file("b"))
    now = now + 61
    h:addItem(test_file("d"), now)
    touch(legacy_history_file("a"))
    now = now + 61
    h:addItem(test_file("e"), now)
    h = reload()
    assert.is.same(6, #h.hist)
    assert_item_is(h, 1, "e")
    assert_item_is(h, 2, "a")
    assert_item_is(h, 3, "d")
    assert_item_is(h, 4, "b")
    assert_item_is(h, 5, "c")
    assert_item_is(h, 6, "f")

    rm(legacy_history_file("c"))
    rm(legacy_history_file("b"))
    rm(legacy_history_file("a"))
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
    rm(test_file("d"))
    rm(test_file("e"))
    rm(test_file("f"))
  end)

  it("should skip unreadable legacy history directory", function()
    local orig_lfs_dir = lfs.dir
    lfs.dir = function(path)
      if path == DataStorage:getHistoryDir() then
        return nil, nil, "permission denied"
      end
      return orig_lfs_dir(path)
    end
    finally(function()
      lfs.dir = orig_lfs_dir
    end)
    local h = reload()
    assert.is_not_nil(h)
  end)

  it("should add item", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    assert.is.same(1, #h.hist)
    assert_item_is(h, 1, "a")
    rm(test_file("a"))
  end)

  it("should be able to remove the first item", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    local h = reload()
    -- NOTE: Identical timestamps to neuter sorting by mtime, instead alphabetical order kicks in (c.f., ReadHistory:_sort)
    --       This goes for basically the rest of the tests.
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    h:addItem(test_file("c"), now)
    h:removeItem(h.hist[1])
    assert_item_is(h, 1, "b")
    assert_item_is(h, 2, "c")
    h:removeItem(h.hist[1])
    assert_item_is(h, 1, "c")
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
  end)

  it("should be able to remove an item in the middle", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    h:addItem(test_file("c"), now)
    h:removeItem(h.hist[2])
    assert_item_is(h, 1, "a")
    assert_item_is(h, 2, "c")
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
  end)

  it("should be able to remove the last item", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    h:addItem(test_file("c"), now)
    h:removeItem(h.hist[3])
    assert_item_is(h, 1, "a")
    assert_item_is(h, 2, "b")
    h:removeItem(h.hist[2])
    assert_item_is(h, 1, "a")
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
  end)

  it("should be able to remove two items", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    touch(test_file("d"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    h:addItem(test_file("c"), now)
    h:addItem(test_file("d"), now)
    h:removeItem(h.hist[3]) -- remove c
    h:removeItem(h.hist[2]) -- remove b
    assert_item_is(h, 1, "a")
    assert_item_is(h, 2, "d")
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
    rm(test_file("d"))
  end)

  it("should be able to remove three items", function()
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    touch(test_file("c"))
    touch(test_file("d"))
    touch(test_file("e"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    h:addItem(test_file("c"), now)
    h:addItem(test_file("d"), now)
    h:addItem(test_file("e"), now)
    h:removeItem(h.hist[2]) -- remove b
    h:removeItem(h.hist[2]) -- remove c
    h:removeItem(h.hist[3]) -- remove e
    assert_item_is(h, 1, "a")
    assert_item_is(h, 2, "d")
    rm(test_file("a"))
    rm(test_file("b"))
    rm(test_file("c"))
    rm(test_file("d"))
    rm(test_file("e"))
  end)

  local function testReduceTotalCount(no_flush)
    G_reader_settings:save("history_size", 500)
    local function to_file(i)
      return test_file(string.format("%04d", i))
    end
    rm(file("history.lua"))
    local h = reload()
    for i = 1000, 1, -1 do
      touch(to_file(i))
      h:addItem(to_file(i), nil, no_flush)
    end
    if no_flush then
      h:_reduce()
      h:flush()
    end

    assert.is.same(500, #h.hist)
    for i = 1, 500 do -- at most 500 items are stored
      assert_item_is(h, i, string.format("%04d", i))
    end

    for i = 1, 1000 do
      rm(to_file(i))
    end
    rm(file("history.lua"))
    G_reader_settings:delete("history_size")
  end

  it("should reduce the total count", function()
    if Util.isLuaCov() then
      return
    end
    testReduceTotalCount(false)
  end)

  it("should reduce the total count (optimized for luacov)", function()
    testReduceTotalCount(true)
  end)

  it("ignores corrupted non-integer history_size without crashing", function()
    local logger = require("logger")
    local warn_stub = stub(logger, "warn")
    finally(function()
      warn_stub:revert()
      G_reader_settings:delete("history_size")
      rm(file("history.lua"))
      rm(test_file("corrupt_hist"))
    end)

    rm(file("history.lua"))
    local h = reload()
    touch(test_file("corrupt_hist"))
    h:addItem(test_file("corrupt_hist"), nil, true)

    G_reader_settings:save("history_size", "not-a-number")
    assert.has_no.errors(function()
      h:_reduce()
    end)
    assert.are.equal(1, #h.hist)
    assert.stub(warn_stub).was_called(1)
  end)

  it("should reload the history file if it updated", function()
    -- Prepare a history.lua file with two items a and b.
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)
    mv(file("history.lua"), file("history.backup"))

    h = reload()
    assert.is.same(0, #h.hist)
    mv(file("history.backup"), file("history.lua"))
    h:reload()

    assert.is.same(2, #h.hist)
    assert_item_is(h, 1, "a")
    assert_item_is(h, 2, "b")

    rm(test_file("a"))
    rm(test_file("b"))
  end)

  local function testAutoRemoveDeletedItems()
    -- Prepare a history.lua file with two items a and b.
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)

    rm(test_file("a"))

    h:reload()
    assert.is.same(1, #h.hist)
    assert_item_is(h, 1, "b")

    rm(test_file("b"))
  end

  local function testDoNotAutoRemoveDeletedItems()
    -- Prepare a history.lua file with two items a and b.
    rm(file("history.lua"))
    touch(test_file("a"))
    touch(test_file("b"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("a"), now)
    h:addItem(test_file("b"), now)

    rm(test_file("a"))

    h:reload()
    assert.is.same(2, #h.hist)
    assert_item_is(h, 1, "a", true)
    assert_item_is(h, 2, "b")

    rm(test_file("b"))
  end

  it(
    "should automatically remove deleted items from history if setting has been set",
    function()
      G_reader_settings:save("autoremove_deleted_items_from_history", true)
      testAutoRemoveDeletedItems()
      G_reader_settings:delete("autoremove_deleted_items_from_history")
    end
  )

  it(
    "should not automatically remove deleted items from history if setting has not been set",
    function()
      G_reader_settings:delete("autoremove_deleted_items_from_history")
      testDoNotAutoRemoveDeletedItems()
    end
  )

  it(
    "should not automatically remove deleted items from history if setting has been set to false",
    function()
      G_reader_settings:save("autoremove_deleted_items_from_history", false)
      testDoNotAutoRemoveDeletedItems()
      G_reader_settings:delete("autoremove_deleted_items_from_history")
    end
  )

  it("handles getPreviousFile and getFileByDirectory", function()
    rm(file("history.lua"))
    local h = reload()
    touch(test_file("book1.epub"))
    touch(test_file("book2.epub"))
    h:addItem(test_file("book1.epub"), now)
    now = now + 61
    h:addItem(test_file("book2.epub"), now)

    -- getPreviousFile
    local prev = h:getPreviousFile(realpath(test_file("book2.epub")))
    assert.is_truthy(prev)
    assert.are.equal(realpath(test_file("book1.epub")), prev)

    -- getFileByDirectory
    local found = h:getFileByDirectory(realpath(test_data_dir()), false)
    assert.is_truthy(found)

    rm(test_file("book1.epub"))
    rm(test_file("book2.epub"))
  end)

  it("handles updateItem, updateItems, and updateItemsByPath", function()
    rm(file("history.lua"))
    local h = reload()
    touch(test_file("orig1.epub"))
    touch(test_file("orig2.epub"))
    h:addItem(test_file("orig1.epub"), now)
    h:addItem(test_file("orig2.epub"), now)

    -- updateItem
    local renamed1_path = joinPath(realpath(test_data_dir()), "renamed1.epub")
    h:updateItem(realpath(test_file("orig1.epub")), renamed1_path)
    assert.are.equal(1, h:getIndexByFile(renamed1_path) or 2)

    -- updateItems
    local file_map = {}
    file_map[realpath(test_file("orig2.epub"))] = true
    h:updateItems(file_map, realpath(test_data_dir()))

    -- updateItemsByPath
    h:updateItemsByPath(realpath(test_data_dir()), realpath(test_data_dir()))

    rm(test_file("orig1.epub"))
    rm(test_file("orig2.epub"))
  end)

  it(
    "handles fileDeleted, folderDeleted, removeItems, fileSettingsPurged, clearMissing",
    function()
      rm(file("history.lua"))
      local h = reload()
      touch(test_file("del1.epub"))
      touch(test_file("del2.epub"))
      h:addItem(test_file("del1.epub"), now)
      h:addItem(test_file("del2.epub"), now)

      -- fileSettingsPurged
      h:fileSettingsPurged(realpath(test_file("del1.epub")))

      -- removeItems
      local to_del = {}
      to_del[realpath(test_file("del2.epub"))] = true
      h:removeItems(to_del)

      -- folderDeleted
      touch(test_file("folder_doc.epub"))
      h:addItem(test_file("folder_doc.epub"), now)
      h:folderDeleted(realpath(test_data_dir()))

      -- clearMissing
      h:clearMissing()

      rm(test_file("del1.epub"))
      rm(test_file("del2.epub"))
      rm(test_file("folder_doc.epub"))
    end
  )

  it(
    "handles ignoreItem, updateLastBookTime, and updateDateTimeString",
    function()
      rm(file("history.lua"))
      local h = reload()
      touch(test_file("ignore_me.epub"))
      h:addItem(test_file("ignore_me.epub"), now)
      assert.are.equal(1, #h.hist)

      assert.is_true(h:ignoreItem(nil))
      assert.is_true(h:ignoreItem("crash.log"))
      assert.is_true(h:ignoreItem("quickstart-guide.html"))
      assert.is_true(h:ignoreItem("/books/.DS_Store"))
      assert.is_true(h:ignoreItem("/books/.Trash/regular_book.epub"))
      assert.is_true(h:ignoreItem("/books/foo.sdr/regular_book.epub"))
      assert.is_false(h:ignoreItem("regular_book.epub"))
      assert.is_true(h:ignoreItem(test_file("missing_legacy.epub"), now))
      assert.is_false(h:ignoreItem(test_file("ignore_me.epub"), now))

      h:updateLastBookTime(true)
      h:updateDateTimeString()

      rm(test_file("ignore_me.epub"))
    end
  )

  it("flush returns true and persists entries on write success", function()
    rm(file("history.lua"))
    touch(test_file("flush_a"))
    touch(test_file("flush_b"))
    finally(function()
      rm(file("history.lua"))
      rm(test_file("flush_a"))
      rm(test_file("flush_b"))
    end)

    local h = reload()
    now = now + 61
    h:addItem(test_file("flush_a"), now, true)
    now = now + 61
    h:addItem(test_file("flush_b"), now, true)
    assert.is_nil(lfs.attributes(file("history.lua"), "mode"))

    assert.is_true(h:flush())

    local reloaded = reload()
    assert.is.same(2, #reloaded.hist)
    assert_item_is(reloaded, 1, "flush_b")
    assert_item_is(reloaded, 2, "flush_a")
  end)

  it("flush returns false and notifies on write failure", function()
    rm(file("history.lua"))
    touch(test_file("flush_fail"))
    local h = reload()
    now = now + 61
    h:addItem(test_file("flush_fail"), now, true)

    local Notification = require("ui/widget/notification")
    local gettext = require("gettext")
    local write_stub = stub(Util, "writeToFile", function()
      return false
    end)
    local notify_stub = stub(Notification, "notify")
    finally(function()
      write_stub:revert()
      notify_stub:revert()
      rm(file("history.lua"))
      rm(test_file("flush_fail"))
    end)

    assert.is_false(h:flush())
    assert.stub(notify_stub).was_called(1)
    assert.stub(notify_stub).was_called_with(
      Notification,
      gettext("Failed to write settings to local storage.")
    )
  end)

  it("does not collide with sibling folders in folderDeleted, updateItemsByPath, and getFileByDirectory", function()
    local ffiutil = require("ffi/util")
    local base = joinPath(test_data_dir(), "prefix_collision")
    local sci_dir = joinPath(base, "sci")
    local sci_sub = joinPath(sci_dir, "sub")
    local scifi_dir = joinPath(base, "scifi")
    local short_dir = joinPath(base, "short")
    local shortly_dir = joinPath(base, "shortly")
    local sci_book = joinPath(sci_dir, "a.epub")
    local sci_sub_book = joinPath(sci_sub, "b.epub")
    local scifi_book = joinPath(scifi_dir, "c.epub")
    local shortly_book = joinPath(shortly_dir, "d.epub")
    local deleted_ghost = joinPath(base, "gone/ghost.epub")

    ffiutil.purgeDir(base)
    mkdir(base)
    mkdir(sci_dir)
    mkdir(sci_sub)
    mkdir(scifi_dir)
    mkdir(shortly_dir)
    touch(sci_book)
    touch(sci_sub_book)
    touch(scifi_book)
    touch(shortly_book)

    local sci_real = realpath(sci_dir)
    local sci_book_real = realpath(sci_book)
    local sci_sub_book_real = realpath(sci_sub_book)
    local scifi_book_real = realpath(scifi_book)
    local shortly_book_real = realpath(shortly_book)

    local shortly_ds = DocSettings:open(shortly_book_real)
    shortly_ds:save("percent_finished", 0.5)
    shortly_ds:flush()
    assert.is_truthy(DocSettings:hasSidecarFile(shortly_book_real))

    finally(function()
      G_reader_settings:delete("autoremove_deleted_items_from_history")
      DocSettings:open(shortly_book_real):purge()
      ffiutil.purgeDir(base)
      rm(file("history.lua"))
    end)

    rm(file("history.lua"))
    local h = reload()
    h:addItem(scifi_book_real, now)
    now = now + 61
    h:addItem(shortly_book_real, now)
    now = now + 61

    -- Recursive getFileByDirectory on sci must not match scifi/c.epub,
    -- and nonexistent directory / deleted history entry must return nil safely.
    assert.is_nil(h:getFileByDirectory(sci_real, true))
    assert.is_nil(h:getFileByDirectory(joinPath(base, "missing_dir"), false))
    assert.is_nil(h:getFileByDirectory(joinPath(base, "missing_dir"), true))

    -- Even with a deleted entry (ipath == nil) in history, nonexistent lookup returns nil
    -- and recursive lookup does not crash.
    table.insert(h.hist, {
      time = now,
      file = deleted_ghost,
      text = "ghost.epub",
      dim = true,
      select_enabled = false,
    })
    assert.is_nil(h:getFileByDirectory(joinPath(base, "missing_dir"), false))
    assert.is_nil(h:getFileByDirectory(sci_real, true))

    h:addItem(sci_book_real, now)
    now = now + 61
    h:addItem(sci_sub_book_real, now)
    now = now + 61
    assert.are.equal(sci_sub_book_real, h:getFileByDirectory(sci_real, true))

    -- Rename sci -> short (no trailing slash) must leave scifi intact.
    assert.is_true(os.rename(sci_real, short_dir))
    local short_real = realpath(short_dir)
    h:updateItemsByPath(sci_real, short_real)
    assert.is_truthy(h:getIndexByFile(joinPath(short_real, "a.epub")))
    assert.is_truthy(h:getIndexByFile(joinPath(short_real, "sub/b.epub")))
    assert.is_truthy(h:getIndexByFile(scifi_book_real))
    assert.is_nil(h:getIndexByFile(joinPath(base, "shortfi/c.epub")))

    -- folderDeleted(short) must not dim or purge sidecar of sibling shortly book.
    G_reader_settings:save("autoremove_deleted_items_from_history", false)
    ffiutil.purgeDir(short_real)
    h:folderDeleted(short_real)
    local a_entry = h.hist[h:getIndexByFile(joinPath(short_real, "a.epub"))]
    local b_entry = h.hist[h:getIndexByFile(joinPath(short_real, "sub/b.epub"))]
    local d_entry = h.hist[h:getIndexByFile(shortly_book_real)]
    assert.is_true(a_entry.dim)
    assert.is_true(b_entry.dim)
    assert.is_false(d_entry.dim)
    assert.is_true(d_entry.select_enabled)
    assert.is_truthy(DocSettings:hasSidecarFile(shortly_book_real))

    -- Trailing slash normalization in folderDeleted with autoremove = true.
    G_reader_settings:save("autoremove_deleted_items_from_history", true)
    mkdir(sci_dir)
    local sci_again = joinPath(sci_dir, "again.epub")
    touch(sci_again)
    local sci_again_real = realpath(sci_again)
    h:addItem(sci_again_real, now)
    now = now + 61
    ffiutil.purgeDir(sci_real)
    h:folderDeleted(sci_real .. "/")
    assert.is_nil(h:getIndexByFile(sci_again_real))
    assert.is_truthy(h:getIndexByFile(scifi_book_real))
  end)

  it("ignores corrupted history.lua files and malformed entries on reload", function()
    local history_path = file("history.lua")
    local valid_book = test_file("corrupt_ok.epub")
    touch(valid_book)
    local valid_real = realpath(valid_book)

    finally(function()
      rm(history_path)
      rm(valid_book)
    end)

    local function write_history(content)
      local f = assert(io.open(history_path, "w"))
      f:write(content)
      f:close()
    end

    write_history("not valid lua @@")
    local h_syntax = reload()
    assert.are.same({}, h_syntax.hist)

    write_history("return 123")
    local h_num = reload()
    assert.are.same({}, h_num.hist)

    write_history("return nil")
    local h_nil = reload()
    assert.are.same({}, h_nil.hist)

    write_history(
      "return {\n"
        .. '  "bad_entry",\n'
        .. "  { time = 100 },\n"
        .. '  { file = "/tmp/missing_time.epub" },\n'
        .. '  { time = 100, file = "" },\n'
        .. string.format('  { time = "bad", file = %q },\n', valid_real)
        .. string.format("  { time = 200, file = %q },\n", valid_real)
        .. "}\n"
    )
    local h_mixed = reload()
    assert.are.equal(1, #h_mixed.hist)
    assert.are.equal(valid_real, h_mixed.hist[1].file)
  end)

  describe("disk persistence round trip", function()
    local ffiutil

    local function touch_book(path)
      Util.makePath((Util.splitFilePathName(path)))
      local f = assert(io.open(path, "w"))
      f:write("book")
      f:close()
      return assert(realpath(path))
    end

    local function snapshot(rh)
      local s = {}
      for i, v in ipairs(rh.hist) do
        s[i] = v.file .. "|" .. tostring(v.time)
      end
      return s
    end

    local function assert_roundtrip(rh)
      local before = snapshot(rh)
      local reloaded = reload()
      assert.are.same(before, snapshot(reloaded))
      return reloaded
    end

    local function first_selectable(rh)
      for _, v in ipairs(rh.hist) do
        if v.select_enabled then
          return v.file
        end
      end
    end

    setup(function()
      ffiutil = require("ffi/util")
    end)

    it("persists addItem order, deduplication on reopen, and updateLastBookTime across reload", function()
      local history_path = file("history.lua")
      local base = joinPath(test_data_dir(), "rh_rt_add")
      local orig_time = os.time
      local orig_autoremove = G_reader_settings:read("autoremove_deleted_items_from_history")
      local orig_lastfile = G_reader_settings:read("lastfile")
      ffiutil.purgeDir(base)
      rm(history_path)
      finally(function()
        os.time = orig_time
        if orig_autoremove ~= nil then
          G_reader_settings:save("autoremove_deleted_items_from_history", orig_autoremove)
        else
          G_reader_settings:delete("autoremove_deleted_items_from_history")
        end
        if orig_lastfile ~= nil then
          G_reader_settings:save("lastfile", orig_lastfile)
        else
          G_reader_settings:delete("lastfile")
        end
        rm(history_path)
        ffiutil.purgeDir(base)
        package.loaded["readhistory"] = nil
      end)

      local a = touch_book(joinPath(base, "a.epub"))
      local b = touch_book(joinPath(base, "b.epub"))
      local c = touch_book(joinPath(base, "c.epub"))
      local rh = reload()

      rh:addItem(a, 1000)
      rh:addItem(b, 2000)
      rh:addItem(c, 3000)
      rh = assert_roundtrip(rh)
      assert.are.same({ c .. "|3000", b .. "|2000", a .. "|1000" }, snapshot(rh))

      local fake_now = 5555
      os.time = function(t)
        if t then
          return orig_time(t)
        end
        return fake_now
      end
      rh:addItem(a)
      assert.are.equal(3, #rh.hist)
      assert.are.equal(a, rh.hist[1].file)
      rh = assert_roundtrip(rh)
      assert.are.equal(3, #rh.hist)
      assert.are.equal(a, rh.hist[1].file)
      assert.are.equal(a, G_reader_settings:read("lastfile"))

      fake_now = 7777
      rh:updateLastBookTime()
      os.time = orig_time
      assert.are.equal(7777, rh.hist[1].time)
      rh = assert_roundtrip(rh)
      assert.are.equal(7777, rh.hist[1].time)
    end)

    it("persists update, remove, folderDeleted, and clearMissing mutators across reload", function()
      local history_path = file("history.lua")
      local base = joinPath(test_data_dir(), "rh_rt_mut")
      local orig_autoremove = G_reader_settings:read("autoremove_deleted_items_from_history")
      local orig_lastfile = G_reader_settings:read("lastfile")
      ffiutil.purgeDir(base)
      rm(history_path)
      finally(function()
        if orig_autoremove ~= nil then
          G_reader_settings:save("autoremove_deleted_items_from_history", orig_autoremove)
        else
          G_reader_settings:delete("autoremove_deleted_items_from_history")
        end
        if orig_lastfile ~= nil then
          G_reader_settings:save("lastfile", orig_lastfile)
        else
          G_reader_settings:delete("lastfile")
        end
        rm(history_path)
        ffiutil.purgeDir(base)
        package.loaded["readhistory"] = nil
      end)

      G_reader_settings:makeTrue("autoremove_deleted_items_from_history")
      local a = touch_book(joinPath(base, "a.epub"))
      local b = touch_book(joinPath(base, "b.epub"))
      local c = touch_book(joinPath(base, "c.epub"))
      local d = touch_book(joinPath(base, "d.epub"))
      assert.is_true(Util.makePath(joinPath(base, "sub")))

      local rh = reload()
      rh:addItem(a, 1000)
      rh:addItem(b, 2000)
      rh:addItem(c, 3000)
      rh:addItem(d, 4000)

      local b2 = joinPath(base, "b2.epub")
      assert.is_true(os.rename(b, b2))
      b2 = assert(realpath(b2))
      rh:updateItem(b, b2)
      rh = assert_roundtrip(rh)
      assert.is_nil(rh:getIndexByFile(b))
      assert.truthy(rh:getIndexByFile(b2))

      local sub = assert(realpath(joinPath(base, "sub")))
      assert.is_true(os.rename(c, joinPath(sub, "c.epub")))
      rh:updateItems({ [c] = true }, sub)
      c = joinPath(sub, "c.epub")
      rh = assert_roundtrip(rh)
      assert.truthy(rh:getIndexByFile(c))

      local sub2_path = joinPath(base, "sub2")
      assert.is_true(os.rename(sub, sub2_path))
      local sub2 = assert(realpath(sub2_path))
      rh:updateItemsByPath(sub, sub2)
      c = joinPath(sub2, "c.epub")
      rh = assert_roundtrip(rh)
      assert.truthy(rh:getIndexByFile(c))

      rh:removeItemByPath(b2)
      rh = assert_roundtrip(rh)
      assert.is_nil(rh:getIndexByFile(b2))

      rh:removeItems({ [a] = true })
      rh = assert_roundtrip(rh)
      assert.is_nil(rh:getIndexByFile(a))
      assert.are.equal(first_selectable(rh), G_reader_settings:read("lastfile"))

      ffiutil.purgeDir(sub2)
      rh:folderDeleted(sub2)
      rh = assert_roundtrip(rh)
      assert.is_nil(rh:getIndexByFile(c))

      assert.is_true(os.remove(d))
      rh:clearMissing()
      rh = assert_roundtrip(rh)
      assert.is_nil(rh:getIndexByFile(d))
    end)

    it("sorts unsorted history.lua on read and updates access time without clobbering mtime", function()
      local history_path = file("history.lua")
      local base = joinPath(test_data_dir(), "rh_rt_sort")
      local orig_lastfile = G_reader_settings:read("lastfile")
      ffiutil.purgeDir(base)
      rm(history_path)
      finally(function()
        if orig_lastfile ~= nil then
          G_reader_settings:save("lastfile", orig_lastfile)
        else
          G_reader_settings:delete("lastfile")
        end
        rm(history_path)
        ffiutil.purgeDir(base)
        package.loaded["readhistory"] = nil
      end)

      local x = touch_book(joinPath(base, "x.epub"))
      local y = touch_book(joinPath(base, "y.epub"))
      local z = touch_book(joinPath(base, "z.epub"))
      local w = touch_book(joinPath(base, "w.epub"))
      local fh = assert(io.open(history_path, "w"))
      fh:write(
        string.format(
          "return { { time = 1, file = %q }, { time = 3, file = %q }, { time = 2, file = %q }, { time = 3, file = %q } }",
          x,
          y,
          z,
          w
        )
      )
      fh:close()

      local rh = reload()
      assert.are.same({ w .. "|3", y .. "|3", z .. "|2", x .. "|1" }, snapshot(rh))

      local e = touch_book(joinPath(base, "e.epub"))
      lfs.touch(e, 1000, 1000)
      local before = os.time()
      rh:addItem(e)
      assert.is_true(lfs.attributes(e, "access") >= before)
      assert.are.equal(1000, lfs.attributes(e, "modification"))
    end)

    it("tracks dim and lastfile without autoremove and purges external dir sidecars on folderDeleted", function()
      local history_path = file("history.lua")
      local base = joinPath(test_data_dir(), "rh_rt_nonauto")
      local orig_autoremove = G_reader_settings:read("autoremove_deleted_items_from_history")
      local orig_lastfile = G_reader_settings:read("lastfile")
      local orig_meta = G_reader_settings:read("document_metadata_folder")
      local sdr_dir
      ffiutil.purgeDir(base)
      rm(history_path)
      finally(function()
        if orig_autoremove ~= nil then
          G_reader_settings:save("autoremove_deleted_items_from_history", orig_autoremove)
        else
          G_reader_settings:delete("autoremove_deleted_items_from_history")
        end
        if orig_lastfile ~= nil then
          G_reader_settings:save("lastfile", orig_lastfile)
        else
          G_reader_settings:delete("lastfile")
        end
        if orig_meta ~= nil then
          G_reader_settings:save("document_metadata_folder", orig_meta)
        else
          G_reader_settings:delete("document_metadata_folder")
        end
        if sdr_dir and Util.directoryExists(sdr_dir) then
          ffiutil.purgeDir(sdr_dir)
        end
        rm(history_path)
        ffiutil.purgeDir(base)
        package.loaded["readhistory"] = nil
      end)

      G_reader_settings:delete("autoremove_deleted_items_from_history")
      local keep = touch_book(joinPath(base, "keep.epub"))
      local single = touch_book(joinPath(base, "single.epub"))
      local batch = touch_book(joinPath(base, "batch.epub"))
      local in_dir = touch_book(joinPath(base, "withsdr/s.epub"))
      local folder_dir = assert(realpath(joinPath(base, "withsdr")))

      local rh = reload()
      rh:addItem(keep, 1000)
      rh:addItem(single, 2000)
      assert.are.equal(single, G_reader_settings:read("lastfile"))
      assert.is_true(os.remove(single))
      rh:fileDeleted(single)
      local single_entry = rh.hist[rh:getIndexByFile(single)]
      assert.is_true(single_entry.dim)
      assert.is_false(single_entry.select_enabled)
      assert.are.equal(first_selectable(rh), G_reader_settings:read("lastfile"))
      assert.are.equal(keep, G_reader_settings:read("lastfile"))

      rh:addItem(batch, 3000)
      assert.are.equal(batch, G_reader_settings:read("lastfile"))
      assert.is_true(os.remove(batch))
      rh:removeItems({ [batch] = true })
      local batch_entry = rh.hist[rh:getIndexByFile(batch)]
      assert.is_true(batch_entry.dim)
      assert.is_false(batch_entry.select_enabled)
      assert.are.equal(keep, G_reader_settings:read("lastfile"))

      G_reader_settings:save("document_metadata_folder", "dir")
      local ds = DocSettings:open(in_dir)
      ds:save("page", 3)
      sdr_dir = assert(ds:flush())
      assert.is_false(Util.stringStartsWith(sdr_dir, folder_dir))
      rh:addItem(in_dir, 4000)
      assert.are.equal(in_dir, G_reader_settings:read("lastfile"))

      ffiutil.purgeDir(folder_dir)
      rh:folderDeleted(folder_dir)
      local dir_entry = rh.hist[rh:getIndexByFile(in_dir)]
      assert.is_true(dir_entry.dim)
      assert.is_false(dir_entry.select_enabled)
      assert.are.equal(keep, G_reader_settings:read("lastfile"))
      assert.is_false(Util.directoryExists(sdr_dir))
    end)
  end)

  describe("findByFile", function()
    it(
      "matches exact entries, symlinks, and missing paths, returning nil when absent",
      function()
        local ffiutil = require("ffi/util")
        local base = joinPath(test_data_dir(), "find_by_file")
        local real_book = joinPath(base, "book.epub")
        local link_book = joinPath(base, "book_link.epub")
        local missing_book = joinPath(base, "missing.epub")
        local history_path = file("history.lua")

        finally(function()
          rm(history_path)
          ffiutil.purgeDir(base)
          package.loaded["readhistory"] = nil
        end)

        rm(history_path)
        assert.is_true(mkdir(base))
        touch(real_book)
        assert.is_true(lfs.link(real_book, link_book, true))

        local rh = reload()
        rh.hist = {
          { file = realpath(real_book), time = 1000 },
          { file = missing_book, time = 900 },
        }

        -- Exact match returns the entry table itself.
        assert.are.equal(rh.hist[1], rh:findByFile(realpath(real_book)))

        -- Symlink resolves via realpath to match the stored realpath entry.
        assert.are.equal(rh.hist[1], rh:findByFile(link_book))

        -- Non-existent path falls back to exact string match (post-rename lookup).
        assert.is_nil(realpath(missing_book))
        assert.are.equal(rh.hist[2], rh:findByFile(missing_book))

        -- Absent path returns nil.
        assert.is_nil(rh:findByFile(joinPath(base, "absent.epub")))
      end
    )
  end)
end)
