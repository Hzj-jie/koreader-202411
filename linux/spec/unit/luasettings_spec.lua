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
    local lfs = require("libs/libkoreader-lfs")
    local test_file = "test_flush_empty.lua"

    os.remove(test_file)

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

    os.remove(test_file)
  end)

  it("should show notification when flush fails to write", function()
    local LuaSettings = require("frontend/luasettings")
    local util = require("util")
    local Notification = require("ui/widget/notification")
    local test_file = "test_flush_fail.lua"

    local orig_writeToFile = util.writeToFile
    util.writeToFile = function()
      return false, "simulated write failure"
    end

    local notify_spy = spy.on(Notification, "notify")

    local settings = LuaSettings:open(test_file)
    settings:save("test_key", "test_val")
    settings:flush()

    assert.spy(notify_spy).was_called(1)

    util.writeToFile = orig_writeToFile
    Notification.notify:revert()
    os.remove(test_file)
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
end)
