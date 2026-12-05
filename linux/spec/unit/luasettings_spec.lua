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

  describe("typed read helpers", function()
    local LuaSettings, DataStorage, logger
    local test_file

    setup(function()
      LuaSettings = require("frontend/luasettings")
      DataStorage = require("datastorage")
      logger = require("logger")
      test_file = DataStorage:getSettingsDir() .. "/typed_read_spec.lua"
    end)

    it("enforces integer validation and boundaries in readInt", function()
      local warn_stub = stub(logger, "warn")
      local info_stub = stub(logger, "info")
      local s = LuaSettings:open(test_file)
      finally(function()
        warn_stub:revert()
        info_stub:revert()
        os.remove(test_file)
      end)

      -- Missing keys silently return nil or validated default without mutating.
      assert.is_nil(s:readInt("missing"))
      assert.are.equal(1, select("#", s:readInt("missing")))
      assert.are.equal(42, s:readInt("missing", 42))
      assert.are.equal(1, select("#", s:readInt("missing", 42)))
      assert.are.equal(0, s:readInt("missing", -0.0))
      assert.is_true(s:hasNot("missing"))
      assert.stub(warn_stub).was_not_called()

      -- Invalid defaults assert even when the stored value is valid.
      s:save("ok_int", 10)
      for _, bad_default in ipairs({
        0.5,
        "10",
        true,
        {},
        0 / 0,
        math.huge,
        -math.huge,
        -9223372036854777856.0,
        -1e20,
      }) do
        assert.has.errors(function()
          s:readInt("ok_int", bad_default)
        end)
      end

      local math_type = rawget(math, "type")
      local valid_cases = {
        { raw = 0, expected = 0 },
        { raw = -0.0, expected = 0 },
        { raw = 1, expected = 1 },
        { raw = 2 / 2, expected = 1 },
        { raw = -7, expected = -7 },
        { raw = -9223372036854775808.0, expected = -9223372036854775808.0 },
      }
      local min_int = rawget(math, "mininteger")
      local max_int = rawget(math, "maxinteger")
      if min_int ~= nil then
        table.insert(valid_cases, { raw = min_int, expected = min_int })
      end
      if max_int ~= nil then
        table.insert(valid_cases, { raw = max_int, expected = max_int })
      end
      -- Valid integers and integer-valued floats (normalized across LuaJIT / Lua 5.5).
      for _, case in ipairs(valid_cases) do
        s:save("v", case.raw)
        local got = s:readInt("v", 99)
        assert.are.equal(1, select("#", s:readInt("v", 99)))
        assert.are.equal(case.expected, got)
        if math_type then
          assert.are.equal("integer", math_type(got))
        end
      end
      if math_type then
        assert.are.equal("integer", math_type(s:readInt("missing", 4 / 2)))
      end
      assert.stub(warn_stub).was_not_called()

      -- Negative zero is normalized to positive 0.
      s:save("v", -0.0)
      assert.are.equal("0", tostring(s:readInt("v")):gsub("%.0$", ""))
      -- Persist & reload round-trip of integer-valued float via dump.lua.
      s:save("v", 5 / 1)
      s:flush()
      local reloaded = LuaSettings:open(test_file)
      assert.are.equal(5, reloaded:readInt("v"))

      -- Non-integers, strings, tables, NaN, infinities, and out-of-range floats fail safely.
      local invalid_values = {
        1.5,
        -0.25,
        "123",
        "",
        true,
        false,
        { 1 },
        0 / 0,
        math.huge,
        -math.huge,
        9223372036854775808.0,
        1e20,
        -9223372036854777856.0,
        -1e20,
      }
      for i, bad in ipairs(invalid_values) do
        local key = "bad_int_" .. i
        s:save(key, bad)
        warn_stub:clear()
        info_stub:clear()
        assert.is_nil(s:readInt(key))
        assert.are.equal(1, select("#", s:readInt(key)))
        assert.are.equal(77, s:readInt(key, 77))
        assert.are.equal(1, select("#", s:readInt(key, 77)))
        assert.stub(warn_stub).was_called(4)
        -- Must not double-log LuaSettings:read's FixMe table warning.
        assert.stub(info_stub).was_not_called()
        -- Stored data remains untouched on failed read.
        assert.is_true(s:has(key))
      end
    end)

    it("enforces finite numbers in readFloat", function()
      local warn_stub = stub(logger, "warn")
      local info_stub = stub(logger, "info")
      local s = LuaSettings:open(test_file)
      finally(function()
        warn_stub:revert()
        info_stub:revert()
        os.remove(test_file)
      end)

      assert.is_nil(s:readFloat("missing"))
      assert.are.equal(1, select("#", s:readFloat("missing")))
      assert.are.equal(1.5, s:readFloat("missing", 1.5))
      assert.are.equal(1, select("#", s:readFloat("missing", 1.5)))
      assert.are.equal(2, s:readFloat("missing", 2))
      assert.is_true(s:hasNot("missing"))
      assert.stub(warn_stub).was_not_called()

      s:save("ok_float", 0.5)
      for _, bad_default in ipairs({ "0.5", true, {}, 0 / 0, math.huge, -math.huge }) do
        assert.has.errors(function()
          s:readFloat("ok_float", bad_default)
        end)
      end

      -- Accepts integers (due to dump.lua stripping .0) and floats alike.
      for _, valid in ipairs({ 0, 1, -3, 1.5, -0.25, 1e20 }) do
        s:save("f", valid)
        assert.are.equal(valid, s:readFloat("f", 9.5))
        assert.are.equal(1, select("#", s:readFloat("f", 9.5)))
      end
      assert.stub(warn_stub).was_not_called()

      -- Persist & reload round-trip of 1.0 -> reloads cleanly as finite number.
      s:save("f", 1.0)
      s:flush()
      assert.are.equal(1, LuaSettings:open(test_file):readFloat("f"))

      for i, bad in ipairs({ "1.5", "", true, false, { 1 }, 0 / 0, math.huge, -math.huge }) do
        local key = "bad_float_" .. i
        s:save(key, bad)
        warn_stub:clear()
        info_stub:clear()
        assert.is_nil(s:readFloat(key))
        assert.are.equal(1, select("#", s:readFloat(key)))
        assert.are.equal(3.25, s:readFloat(key, 3.25))
        assert.are.equal(1, select("#", s:readFloat(key, 3.25)))
        assert.stub(warn_stub).was_called(4)
        assert.stub(info_stub).was_not_called()
        assert.is_true(s:has(key))
      end
    end)

    it("enforces string types in readStr", function()
      local warn_stub = stub(logger, "warn")
      local info_stub = stub(logger, "info")
      local s = LuaSettings:open(test_file)
      finally(function()
        warn_stub:revert()
        info_stub:revert()
        os.remove(test_file)
      end)

      assert.is_nil(s:readStr("missing"))
      assert.are.equal(1, select("#", s:readStr("missing")))
      assert.are.equal("fallback", s:readStr("missing", "fallback"))
      assert.are.equal(1, select("#", s:readStr("missing", "fallback")))
      assert.are.equal("", s:readStr("missing", ""))
      assert.is_true(s:hasNot("missing"))
      assert.stub(warn_stub).was_not_called()

      s:save("ok_str", "hello")
      for _, bad_default in ipairs({ 123, 1.5, true, false, {} }) do
        assert.has.errors(function()
          s:readStr("ok_str", bad_default)
        end)
      end

      s:save("s", "")
      assert.are.equal("", s:readStr("s", "fallback"))
      s:save("s", "abc")
      assert.are.equal("abc", s:readStr("s", "fallback"))
      assert.are.equal(1, select("#", s:readStr("s", "fallback")))
      assert.stub(warn_stub).was_not_called()

      for i, bad in ipairs({ 0, 123, 1.5, true, false, { "a" } }) do
        local key = "bad_str_" .. i
        s:save(key, bad)
        warn_stub:clear()
        info_stub:clear()
        assert.is_nil(s:readStr(key))
        assert.are.equal(1, select("#", s:readStr(key)))
        assert.are.equal("def", s:readStr(key, "def"))
        assert.are.equal(1, select("#", s:readStr(key, "def")))
        assert.stub(warn_stub).was_called(4)
        assert.stub(info_stub).was_not_called()
        assert.is_true(s:has(key))
      end
    end)
  end)
end)
