describe("Configurable", function()
  local Configurable, LuaSettings, logger
  setup(function()
    require("commonrequire")
    Configurable = require("configurable")
    LuaSettings = require("luasettings")
    logger = require("logger")
  end)

  describe("new", function()
    it("should create a new Configurable instance", function()
      local conf = Configurable:new()
      assert.is_truthy(conf)
      assert.are.equal(Configurable, getmetatable(conf).__index)
    end)

    it("should inherit properties passed to new", function()
      local conf = Configurable:new({ key = "value" })
      assert.are.equal("value", conf.key)
    end)
  end)

  describe("hash", function()
    it("should insert only string and number values in sorted order", function()
      local conf = Configurable:new({
        c_num = 42,
        a_str = "hello",
        b_bool = true,
        d_tbl = { 1, 2 },
        e_func = function() end,
      })
      local list = {}
      conf:hash(list)

      -- sorted keys: a_str, b_bool, c_num, d_tbl, e_func
      -- only a_str (string) and c_num (number) should be inserted
      assert.are.same({ "hello", 42 }, list)
    end)
  end)

  describe("loadDefaults", function()
    local config_options

    before_each(function()
      config_options = {
        prefix = "test_pref",
        {
          options = {
            { name = "opt1", default_value = "default1" },
            { name = "opt2", default_value = 2 },
            { name = "opt3", default_value = { val = 3 } },
            { name = "opt_nil", default_value = nil }, -- should be ignored
          },
        },
      }
    end)

    it(
      "should load defaults from config_options when G_reader_settings does not have them",
      function()
        local original_has = G_reader_settings.has
        G_reader_settings.has = function()
          return false
        end

        local conf = Configurable:new()
        conf:loadDefaults(config_options)

        G_reader_settings.has = original_has

        assert.are.equal("default1", conf.opt1)
        assert.are.equal(2, conf.opt2)
        assert.are.same({ val = 3 }, conf.opt3)
        assert.is_nil(conf.opt_nil)

        -- Verify self.defaults is a deep copy
        assert.is_truthy(conf.defaults)
        assert.are.equal("default1", conf.defaults.opt1)
        assert.are.equal(2, conf.defaults.opt2)
        assert.are.same({ val = 3 }, conf.defaults.opt3)
        -- check deep copy
        conf.opt3.val = 99
        assert.are.equal(3, conf.defaults.opt3.val)
      end
    )

    it("should load values from G_reader_settings when they exist", function()
      local orig_settings = _G.G_reader_settings
      _G.G_reader_settings = LuaSettings:extend({
        data = {
          test_pref_opt1 = "saved1",
          test_pref_opt2 = 20,
          test_pref_opt3 = { val = 30 },
        },
      })
      finally(function()
        _G.G_reader_settings = orig_settings
      end)

      local conf = Configurable:new()
      conf:loadDefaults(config_options)

      assert.are.equal("saved1", conf.opt1)
      assert.are.equal(20, conf.opt2)
      assert.are.same({ val = 30 }, conf.opt3)

      -- Verify self.defaults matches what was loaded (which includes the saved values)
      assert.are.equal("saved1", conf.defaults.opt1)
      assert.are.equal(20, conf.defaults.opt2)
      assert.are.same({ val = 30 }, conf.defaults.opt3)
    end)

    it(
      "falls back to default_value in loadDefaults when stored scalar type is corrupted",
      function()
        local warn_stub = stub(logger, "warn")
        local orig_settings = _G.G_reader_settings
        _G.G_reader_settings = LuaSettings:extend({
          data = {
            test_pref_opt1 = 999,
            test_pref_opt2 = "not-a-number",
            test_pref_opt3 = { val = 30 },
          },
        })
        finally(function()
          _G.G_reader_settings = orig_settings
          warn_stub:revert()
        end)

        local conf = Configurable:new()
        conf:loadDefaults(config_options)

        assert.are.equal("default1", conf.opt1)
        assert.are.equal(2, conf.opt2)
        assert.are.same({ val = 30 }, conf.opt3)
        assert.stub(warn_stub).was_called(2)
      end
    )

    it(
      "sanitizes corrupted or non-finite table options and preserves default_value in loadDefaults",
      function()
        config_options[1].options[4] = {
          name = "margins",
          default_value = { 10, 10 },
        }
        config_options[1].options[5] = {
          name = "nested",
          default_value = { inner = { x = 1 } },
        }
        local orig_settings = _G.G_reader_settings
        local warn_stub = stub(logger, "warn")
        _G.G_reader_settings = LuaSettings:extend({
          data = {
            test_pref_opt1 = "saved1",
            test_pref_opt2 = 20,
            test_pref_opt3 = { val = "bad" },
            test_pref_margins = { 20, "bad" },
            test_pref_nested = { inner = "bad" },
          },
        })
        finally(function()
          _G.G_reader_settings = orig_settings
          warn_stub:revert()
        end)

        local conf = Configurable:new()
        conf:loadDefaults(config_options)

        assert.are.same({ val = 3 }, conf.opt3)
        assert.are.same({ 20, 10 }, conf.margins)
        assert.are.same({ inner = { x = 1 } }, conf.nested)
        assert.are.same({ val = 3 }, conf.defaults.opt3)
        assert.are.same({ 20, 10 }, conf.defaults.margins)
        assert.are.same({ inner = { x = 1 } }, conf.defaults.nested)
        assert.stub(warn_stub).was_called(3)

        -- String/non-table, NaN, inf, and truncated array cases
        _G.G_reader_settings = LuaSettings:extend({
          data = {
            test_pref_opt3 = "corrupted",
            test_pref_margins = { 0 / 0, math.huge },
          },
        })
        local conf_scalar = Configurable:new()
        conf_scalar:loadDefaults(config_options)
        assert.are.same({ val = 3 }, conf_scalar.opt3)
        assert.are.same({ 10, 10 }, conf_scalar.margins)
        assert.are.same({ inner = { x = 1 } }, conf_scalar.nested)

        -- Truncated table repairs missing slot and missing setting deep-copies defaults
        _G.G_reader_settings = LuaSettings:extend({
          data = {
            test_pref_margins = { 15 },
          },
        })
        local conf_trunc = Configurable:new()
        conf_trunc:loadDefaults(config_options)
        assert.are.same({ 15, 10 }, conf_trunc.margins)
        conf_trunc.nested.inner.x = 99
        assert.are.equal(1, config_options[1].options[5].default_value.inner.x)
      end
    )
  end)

  describe("load", function()
    it(
      "should load settings from provided settings object with prefix",
      function()
        local mock_settings = LuaSettings:extend({
          data = {
            pref_opt1 = "loaded1",
            pref_opt2 = 200,
            pref_opt3 = { val = 300 },
          },
        })

        local conf = Configurable:new({
          opt1 = "default1",
          opt2 = 2,
          opt3 = { val = 3 },
        })

        conf:load(mock_settings, "pref_")

        assert.are.equal("loaded1", conf.opt1)
        assert.are.equal(200, conf.opt2)
        assert.are.same({ val = 300 }, conf.opt3)
      end
    )

    it(
      "falls back to current value in load when stored scalar type is corrupted",
      function()
        local warn_stub = stub(logger, "warn")
        local mock_settings = LuaSettings:extend({
          data = {
            pref_opt1 = true,
            pref_opt2 = "bad",
          },
        })
        finally(function()
          warn_stub:revert()
        end)

        local conf = Configurable:new({
          opt1 = "default1",
          opt2 = 1.5,
        })
        conf:load(mock_settings, "pref_")

        assert.are.equal("default1", conf.opt1)
        assert.are.equal(1.5, conf.opt2)
        assert.stub(warn_stub).was_called(2)
      end
    )

    it(
      "should not overwrite defaults field when pref_defaults exists in settings",
      function()
        local LuaSettings = require("luasettings")
        local orig_defaults = { opt1 = "d1" }
        local mock_settings = LuaSettings:extend({
          data = {
            pref_defaults = { opt1 = "overwritten" },
            pref_opt1 = "loaded1",
          },
        })
        local conf = Configurable:new({
          opt1 = "d1",
          defaults = orig_defaults,
        })

        conf:load(mock_settings, "pref_")
        assert.are.equal(orig_defaults, conf.defaults)
        assert.are.equal("loaded1", conf.opt1)
      end
    )

    it("should assert if loaded value is nil", function()
      local mock_settings = {
        has = function()
          return true
        end,
        readStr = function()
          return nil
        end,
      }

      local conf = Configurable:new({
        opt1 = "default1",
      })

      assert.has_error(function()
        conf:load(mock_settings, "pref_")
      end)
    end)

    it(
      "sanitizes corrupted or non-finite table options in load",
      function()
        local warn_stub = stub(logger, "warn")
        finally(function()
          warn_stub:revert()
        end)

        local mock_settings = LuaSettings:extend({
          data = {
            pref_opt3 = { val = "bad" },
            pref_margins = { 25, "bad" },
            pref_word_spacing = { 0 / 0, math.huge },
            pref_truncated = { 12 },
            pref_scalar = "corrupted",
          },
        })

        local default_opt3 = { val = 3 }
        local conf = Configurable:new({
          opt3 = default_opt3,
          margins = { 10, 10 },
          word_spacing = { 50, 5 },
          truncated = { 10, 20 },
          scalar = { 7, 8 },
        })

        conf:load(mock_settings, "pref_")

        assert.are.same({ val = 3 }, conf.opt3)
        assert.are.same({ 25, 10 }, conf.margins)
        assert.are.same({ 50, 5 }, conf.word_spacing)
        assert.are.same({ 12, 20 }, conf.truncated)
        assert.are.same({ 7, 8 }, conf.scalar)
        assert.are.same({ val = 3 }, default_opt3)
        assert.stub(warn_stub).was_called(5)
      end
    )
  end)

  describe("save", function()
    it(
      "should save settings to provided settings object with prefix and defaults",
      function()
        local saved_data = {}
        local mock_settings = {
          save = function(self, key, value, default)
            saved_data[key] = { value = value, default = default }
          end,
        }

        local conf = Configurable:new({
          opt1 = "val1",
          opt2 = 22,
          opt3 = { val = 33 },
          defaults = {
            opt1 = "default1",
            opt2 = 2,
            opt3 = { val = 3 },
          },
        })

        conf:save(mock_settings, "pref_")

        assert.are.same({
          pref_opt1 = { value = "val1", default = "default1" },
          pref_opt2 = { value = 22, default = 2 },
          pref_opt3 = { value = { val = 33 }, default = { val = 3 } },
        }, saved_data)
      end
    )

    it("should ignore keys that are not string, number, or table", function()
      local saved_data = {}
      local mock_settings = {
        save = function(self, key, value, default)
          saved_data[key] = { value = value, default = default }
        end,
      }

      local conf = Configurable:new({
        opt1 = "val1",
        opt_bool = true, -- should assert/error in save if it tries to save it
        defaults = {
          opt1 = "default1",
          opt_bool = false,
        },
      })

      -- configurable.lua:83 has assert(false) for non-string/number/table
      assert.has_error(function()
        conf:save(mock_settings, "pref_")
      end)
      assert.is_not_nil(saved_data)
    end)
  end)
end)
