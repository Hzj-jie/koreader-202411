describe("LuaDefaults", function()
  local LuaDefaults
  local DataStorage
  local TEST_FILE

  setup(function()
    require("commonrequire")
    LuaDefaults = require("luadefaults")
    DataStorage = require("datastorage")
    TEST_FILE = DataStorage:getDataDir() .. "/defaults.spec_test.lua"
  end)

  before_each(function()
    os.remove(TEST_FILE)
  end)

  after_each(function()
    os.remove(TEST_FILE)
  end)

  describe("initialization and defaults", function()
    it(
      "should correctly open defaults file and load defaults.lua as read-only",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        assert.is_truthy(defaults)
        assert.are.same(TEST_FILE, defaults.file)

        local ro, rw = defaults:getDataTables()
        assert.is_truthy(ro)
        assert.is_truthy(rw)
        -- rw is a dictionary loaded from file; since file is deleted/absent, it should be empty
        assert.are.same(nil, next(rw))

        assert.are.same(1, ro.DHINTCOUNT)
        assert.is_false(ro.DSHOWOVERLAP)

        assert.are.same(1, defaults:readDefaultSetting("DHINTCOUNT"))
        assert.is_false(defaults:readDefaultSetting("DSHOWOVERLAP"))
      end
    )
  end)

  describe("reading settings", function()
    it("should read from ro defaults when no customization is set", function()
      local defaults = LuaDefaults:open(TEST_FILE)
      assert.are.same(1, defaults:read("DHINTCOUNT"))
      assert.is_false(defaults:read("DSHOWOVERLAP"))
    end)

    it(
      "should write parameter default to rw table if not customized and return it",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        assert.is_false(defaults:has("DNEW_KEY"))
        assert.is_false(defaults:hasBeenCustomized("DNEW_KEY"))

        local val = defaults:read("DNEW_KEY", "my_default_val")
        assert.are.same("my_default_val", val)
        assert.is_true(defaults:hasBeenCustomized("DNEW_KEY"))
        assert.are.same("my_default_val", defaults:read("DNEW_KEY"))
      end
    )

    it("should return custom rw value if key has been customized", function()
      local defaults = LuaDefaults:open(TEST_FILE)
      assert.are.same(1, defaults:read("DHINTCOUNT"))

      defaults.rw.DHINTCOUNT = 5
      assert.is_true(defaults:hasBeenCustomized("DHINTCOUNT"))
      assert.are.same(5, defaults:read("DHINTCOUNT"))
    end)
  end)

  describe("saving and deleting", function()
    it("should save customized key to rw table", function()
      local defaults = LuaDefaults:open(TEST_FILE)
      defaults:save("DHINTCOUNT", 10)
      assert.is_true(defaults:hasBeenCustomized("DHINTCOUNT"))
      assert.are.same(10, defaults:read("DHINTCOUNT"))
    end)

    it(
      "should optimize out customization if it matches the default ro value",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        defaults:save("DHINTCOUNT", 10)
        assert.is_true(defaults:hasBeenCustomized("DHINTCOUNT"))

        defaults:save("DHINTCOUNT", 1)
        assert.is_false(defaults:hasBeenCustomized("DHINTCOUNT"))
        assert.are.same(1, defaults:read("DHINTCOUNT"))
      end
    )

    it(
      "should delete key from rw table and return back to ro default",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        defaults:save("DHINTCOUNT", 10)
        assert.is_true(defaults:hasBeenCustomized("DHINTCOUNT"))

        defaults:delete("DHINTCOUNT")
        assert.is_false(defaults:hasBeenCustomized("DHINTCOUNT"))
        assert.are.same(1, defaults:read("DHINTCOUNT"))
      end
    )

    it("should correctly report customized status via helpers", function()
      local defaults = LuaDefaults:open(TEST_FILE)
      assert.is_true(defaults:hasNotBeenCustomized("DHINTCOUNT"))
      assert.is_false(defaults:hasBeenCustomized("DHINTCOUNT"))

      defaults:save("DHINTCOUNT", 10)
      assert.is_false(defaults:hasNotBeenCustomized("DHINTCOUNT"))
      assert.is_true(defaults:hasBeenCustomized("DHINTCOUNT"))
    end)
  end)

  describe("boolean helpers", function()
    it(
      "should check true/false correctly with customization fallback",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        assert.is_false(defaults:isTrue("DSHOWOVERLAP"))
        assert.is_true(defaults:isFalse("DSHOWOVERLAP"))

        defaults:save("DSHOWOVERLAP", true)
        assert.is_true(defaults:isTrue("DSHOWOVERLAP"))
        assert.is_false(defaults:isFalse("DSHOWOVERLAP"))
      end
    )
  end)

  describe("disk flushing", function()
    it(
      "should write customizations to file on flush and load them back",
      function()
        local defaults = LuaDefaults:open(TEST_FILE)
        defaults:save("DHINTCOUNT", 5)
        defaults:save("DSHOWOVERLAP", true)
        defaults:flush()

        local defaults2 = LuaDefaults:open(TEST_FILE)
        assert.is_true(defaults2:hasBeenCustomized("DHINTCOUNT"))
        assert.are.same(5, defaults2:read("DHINTCOUNT"))
        assert.is_true(defaults2:isTrue("DSHOWOVERLAP"))
      end
    )
  end)

  describe("typed read helpers", function()
    it(
      "enforces types across ro/rw layers and falls back to ro when rw is corrupted",
      function()
        local logger = require("logger")
        local warn_stub = stub(logger, "warn")
        finally(function()
          warn_stub:revert()
        end)

        local defaults = LuaDefaults:open(TEST_FILE)
        assert.are.equal(1, defaults:readInt("DHINTCOUNT", 99))
        assert.are.equal(1, select("#", defaults:readInt("DHINTCOUNT", 99)))
        assert.are.equal(
          0.4,
          defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9)
        )
        assert.are.equal(
          1,
          select("#", defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9))
        )
        assert.are.equal("page", defaults:readStr("DCREREADER_VIEW_MODE", "scroll"))
        assert.are.equal(
          1,
          select("#", defaults:readStr("DCREREADER_VIEW_MODE", "scroll"))
        )
        assert.stub(warn_stub).was_not_called()

        -- Valid rw customization overrides ro.
        defaults:save("DHINTCOUNT", 5)
        defaults:save("DGLOBAL_CACHE_FREE_PROPORTION", 1)
        defaults:save("DCREREADER_VIEW_MODE", "scroll")
        defaults.rw.CUSTOM_INT = 7
        assert.are.equal(5, defaults:readInt("DHINTCOUNT", 99))
        assert.are.equal(1, select("#", defaults:readInt("DHINTCOUNT", 99)))
        assert.are.equal(1, defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9))
        assert.are.equal(
          1,
          select("#", defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9))
        )
        assert.are.equal("scroll", defaults:readStr("DCREREADER_VIEW_MODE", "page"))
        assert.are.equal(
          1,
          select("#", defaults:readStr("DCREREADER_VIEW_MODE", "page"))
        )
        assert.are.equal(7, defaults:readInt("CUSTOM_INT", 99))
        assert.stub(warn_stub).was_not_called()

        -- Missing key in both rw and ro silently returns default without mutating rw.
        assert.are.equal(11, defaults:readInt("DUNKNOWN_KEY", 11))
        assert.are.equal(1, select("#", defaults:readInt("DUNKNOWN_KEY", 11)))
        assert.is_nil(defaults:readStr("DUNKNOWN_KEY"))
        assert.are.equal(1, select("#", defaults:readStr("DUNKNOWN_KEY")))
        assert.is_false(defaults:hasBeenCustomized("DUNKNOWN_KEY"))
        assert.stub(warn_stub).was_not_called()

        -- Invalid default still asserts.
        assert.has.errors(function()
          defaults:readInt("DHINTCOUNT", 1.5)
        end)

        -- Corrupted rw value logs a warning and falls back to valid ro default.
        defaults.rw.DHINTCOUNT = "bad"
        defaults.rw.DGLOBAL_CACHE_FREE_PROPORTION = 0 / 0
        defaults.rw.DCREREADER_VIEW_MODE = 123
        defaults.rw.CUSTOM_INT = 1.5
        assert.are.equal(1, defaults:readInt("DHINTCOUNT", 99))
        assert.are.equal(1, select("#", defaults:readInt("DHINTCOUNT", 99)))
        assert.are.equal(
          0.4,
          defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9)
        )
        assert.are.equal(
          1,
          select("#", defaults:readFloat("DGLOBAL_CACHE_FREE_PROPORTION", 0.9))
        )
        assert.are.equal("page", defaults:readStr("DCREREADER_VIEW_MODE", "fallback"))
        assert.are.equal(
          1,
          select("#", defaults:readStr("DCREREADER_VIEW_MODE", "fallback"))
        )
        assert.are.equal(99, defaults:readInt("CUSTOM_INT", 99))
        assert.stub(warn_stub).was_called(7)
        assert.are.equal("bad", defaults.rw.DHINTCOUNT)

        warn_stub:clear()
        defaults.rw.DHINTCOUNT = false
        assert.are.equal(1, defaults:readInt("DHINTCOUNT", 99))
        assert.stub(warn_stub).was_called(1)

        -- readTable validates table values across rw, ro, and optional defaults.
        local function readSingle(...)
          assert.are.equal(1, select("#", ...))
          return ...
        end
        warn_stub:clear()
        defaults.rw.DTAP_ZONE_MENU = nil
        assert.are.same(
          { x = 0, y = 0, w = 1, h = 1 / 8 },
          readSingle(defaults:readTable("DTAP_ZONE_MENU"))
        )
        assert.are.same(
          { a = 1 },
          readSingle(defaults:readTable("DUNKNOWN_TBL", { a = 1 }))
        )
        assert.is_nil(readSingle(defaults:readTable("DUNKNOWN_TBL")))
        assert.is_false(defaults:hasBeenCustomized("DUNKNOWN_TBL"))
        assert.has.errors(function()
          defaults:readTable("DTAP_ZONE_MENU", 123)
        end)

        defaults:save("DTAP_ZONE_MENU", { x = 0, y = 0, w = 0.5, h = 0.5 })
        assert.are.same(
          { x = 0, y = 0, w = 0.5, h = 0.5 },
          readSingle(defaults:readTable("DTAP_ZONE_MENU"))
        )
        assert.stub(warn_stub).was_not_called()

        defaults.rw.DTAP_ZONE_MENU = "bad"
        assert.are.same(
          { x = 0, y = 0, w = 1, h = 1 / 8 },
          readSingle(defaults:readTable("DTAP_ZONE_MENU"))
        )
        assert.stub(warn_stub).was_called(1)
        assert.are.equal("bad", defaults.rw.DTAP_ZONE_MENU)
      end
    )
  end)
end)
