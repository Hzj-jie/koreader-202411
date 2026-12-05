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
end)
