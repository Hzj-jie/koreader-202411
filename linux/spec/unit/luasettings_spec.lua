describe("luasettings module", function()
  local Settings
  setup(function()
    require("commonrequire")
    Settings = require("frontend/luasettings"):open("this-is-not-a-valid-file")
  end)

  it("should handle undefined keys", function()
    Settings:delete("abc")

    assert.True(Settings:hasNot("abc"))
    assert.True(Settings:nilOrTrue("abc"))
    assert.False(Settings:isTrue("abc"))
    Settings:save("abc", true)
    assert.True(Settings:has("abc"))
    assert.True(Settings:nilOrTrue("abc"))
    assert.True(Settings:isTrue("abc"))
  end)

  it("should flip bool values", function()
    Settings:delete("abc")

    assert.True(Settings:hasNot("abc"))
    Settings:flipNilOrTrue("abc")
    assert.False(Settings:nilOrTrue("abc"))
    assert.True(Settings:has("abc"))
    assert.False(Settings:isTrue("abc"))
    Settings:flipNilOrTrue("abc")
    assert.True(Settings:nilOrTrue("abc"))
    assert.True(Settings:hasNot("abc"))
    assert.False(Settings:isTrue("abc"))

    Settings:flipNilOrFalse("abc")
    assert.True(Settings:has("abc"))
    assert.True(Settings:isTrue("abc"))
    assert.True(Settings:nilOrTrue("abc"))
    Settings:flipNilOrFalse("abc")
    assert.False(Settings:has("abc"))
    assert.False(Settings:isTrue("abc"))
    assert.True(Settings:nilOrTrue("abc"))
  end)

  it("should handle child table settings", function()
    Settings:delete("key")

    Settings:save("key", {
      a = "b",
      c = "True",
      d = false,
    })

    local child = Settings:readTableRef("key")

    assert.is_not_nil(child)
    assert.are.equal(child.a, "b")
    assert.are.equal(child.c, "True")
    assert.are.equal(child.d, false)
    assert.is_nil(child.e)
    child.e = true
    Settings:save("key", child)

    child = Settings:readTableRef("key")
    assert.True(child.e == true)
  end)

  it("should prune keys when saved with default value", function()
    Settings:delete("test_prune")
    assert.True(Settings:hasNot("test_prune"))

    -- Save non-default value
    Settings:save("test_prune", "value", "default")
    assert.True(Settings:has("test_prune"))
    assert.are.equal(Settings:read("test_prune"), "value")

    -- Save default value
    Settings:save("test_prune", "default", "default")
    assert.True(Settings:hasNot("test_prune"))
    assert.is_nil(Settings:read("test_prune"))
  end)

  it("keeps same-size differing tables and drops equal or empty default tables on save", function()
    local LuaSettings = require("frontend/luasettings")
    local DataStorage = require("datastorage")
    local test_file = DataStorage:getSettingsDir() .. "/test_table_default_save.lua"
    os.remove(test_file)
    finally(function()
      os.remove(test_file)
    end)

    local s = LuaSettings:open(test_file)
    s:save("margins", { 1, 2, 3, 4 }, { 0, 0, 0, 0 })
    assert.are.same({ 1, 2, 3, 4 }, s.data.margins)
    s:save("map", { a = 1 }, { b = 1 })
    assert.are.same({ a = 1 }, s.data.map)

    s:save("margins", { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
    assert.is_nil(s.data.margins)
    s:save("map", { b = 1 }, { b = 1 })
    assert.is_nil(s.data.map)
    s:save("empty", {}, {})
    assert.is_nil(s.data.empty)
  end)

  it("returns stored booleans or falls back to default in isTrueOr", function()
    finally(function()
      Settings:delete("bool_true_or")
    end)

    Settings:save("bool_true_or", true)
    assert.is_true(Settings:isTrueOr("bool_true_or", false))
    assert.is_true(Settings:isTrueOr("bool_true_or", true))

    Settings:save("bool_true_or", false)
    assert.is_false(Settings:isTrueOr("bool_true_or", true))
    assert.is_false(Settings:isTrueOr("bool_true_or", false))

    Settings:save("bool_true_or", "yes")
    assert.is_false(Settings:isTrueOr("bool_true_or", true))

    Settings:delete("bool_true_or")
    assert.is_true(Settings:isTrueOr("bool_true_or", true))
    assert.is_false(Settings:isTrueOr("bool_true_or", false))
    assert.is_nil(Settings:isTrueOr("bool_true_or", nil))
  end)

  describe("table wrapper", function()
    setup(function()
      Settings:delete("key")
    end)

    it("should add item to table", function()
      local t = Settings:readTableRef("key")
      table.insert(t, 1)
      table.insert(t, 2)
      table.insert(t, 3)

      assert.are.equal(1, Settings:read("key")[1])
      assert.are.equal(2, Settings:read("key")[2])
      assert.are.equal(3, Settings:read("key")[3])
    end)

    it("should remove item from table", function()
      local t = Settings:readTableRef("key")
      table.remove(t, 1)

      assert.are.equal(2, Settings:read("key")[1])
      assert.are.equal(3, Settings:read("key")[2])
    end)
  end)

  it("should clear file on flush when all keys are deleted", function()
    local LuaSettings = require("frontend/luasettings")
    local DataStorage = require("datastorage")
    local lfs = require("libs/libkoreader-lfs")
    local test_file = DataStorage:getSettingsDir() .. "/test_flush_empty.lua"

    os.remove(test_file)
    finally(function()
      os.remove(test_file)
    end)

    local settings = LuaSettings:open(test_file)
    settings:save("key", "value")
    settings:flush()

    assert.is_true(lfs.attributes(test_file, "mode") == "file")
    local content = dofile(test_file)
    assert.are.equal("value", content.key)

    settings:delete("key")
    settings:flush()

    -- If the bug is present, the file will still exist and contain the old value.
    -- We expect the file to either be deleted or contain an empty table.
    -- If we implement it by deleting the file:
    assert.is_nil(lfs.attributes(test_file, "mode"))
  end)

  it("should show notification when flush fails to write", function()
    local LuaSettings = require("frontend/luasettings")
    local DataStorage = require("datastorage")
    local gettext = require("gettext")
    local util = require("util")
    local Notification = require("ui/widget/notification")
    local test_file = DataStorage:getSettingsDir() .. "/test_flush_fail.lua"

    local orig_writeToFile = util.writeToFile
    util.writeToFile = function()
      return false, "simulated write failure"
    end

    local notify_stub = stub(Notification, "notify")
    finally(function()
      util.writeToFile = orig_writeToFile
      notify_stub:revert()
      os.remove(test_file)
    end)

    local settings = LuaSettings:open(test_file)
    settings:save("test_key", "test_val")
    settings:flush()

    assert.stub(notify_stub).was_called(1)
    assert
      .stub(notify_stub)
      .was_called_with(Notification, gettext("Failed to write settings to local storage."))
  end)

  it("should fall back to an empty table when settings file is corrupted or non-table", function()
    local LuaSettings = require("frontend/luasettings")
    local DataStorage = require("datastorage")
    local test_file = DataStorage:getSettingsDir() .. "/corrupt_luasettings_test.lua"

    finally(function()
      os.remove(test_file)
    end)

    local function write_raw(content)
      local f = assert(io.open(test_file, "w"))
      f:write(content)
      f:close()
    end

    for _, payload in ipairs({
      "not valid lua @@",
      "return 123",
      'return "corrupted"',
      "return true",
      "return nil",
    }) do
      write_raw(payload)
      local data, loaded = LuaSettings:load(test_file)
      assert.are.same({}, data)
      assert.is_false(loaded)

      local s = LuaSettings:open(test_file)
      assert.is_nil(s:read("k"))
      s:save("k", "v")
      s:flush()
      assert.are.equal("v", LuaSettings:open(test_file):read("k"))
    end

    write_raw("return { a = 1 }")
    local data, loaded = LuaSettings:load(test_file)
    assert.are.same({ a = 1 }, data)
    assert.is_true(loaded)
  end)

  it("handles readTableRef non-table override, save nil deletion, and table default pruning", function()
    finally(function()
      Settings:delete("bad_ref")
      Settings:delete("del_via_nil")
      Settings:delete("tbl_prune")
    end)

    Settings:save("bad_ref", "not-a-table")
    local ref = Settings:readTableRef("bad_ref", { a = 1 })
    assert.are.same({ a = 1 }, ref)
    assert.are.same({ a = 1 }, Settings:read("bad_ref"))

    Settings:save("del_via_nil", "value")
    assert.is_true(Settings:has("del_via_nil"))
    Settings:save("del_via_nil", nil)
    assert.is_true(Settings:hasNot("del_via_nil"))

    Settings:save("tbl_prune", { a = 2 }, { a = 1, b = 2 })
    assert.are.same({ a = 2 }, Settings:read("tbl_prune"))
    Settings:save("tbl_prune", { b = 2, a = 1 }, { a = 1, b = 2 })
    assert.is_true(Settings:hasNot("tbl_prune"))
    Settings:save("tbl_prune", { 1 }, {})
    assert.are.same({ 1 }, Settings:read("tbl_prune"))
    Settings:save("tbl_prune", {}, {})
    assert.is_true(Settings:hasNot("tbl_prune"))
  end)
end)
