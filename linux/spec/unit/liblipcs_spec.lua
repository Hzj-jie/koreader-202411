describe("LibLipcs module", function()
  setup(function()
    require("commonrequire")
  end)

  before_each(function()
    -- Ensure we start with a clean state and unload liblipcs
    package.loaded["liblipcs"] = nil
    package.loaded["liblipclua"] = nil
    package.loaded["libopenlipclua"] = nil
  end)

  after_each(function()
    package.loaded["liblipclua"] = nil
    package.loaded["libopenlipclua"] = nil
    package.loaded["liblipcs"] = nil
  end)

  describe("Without Lipc Support (Default Linux)", function()
    local LibLipcs
    before_each(function()
      -- liblipclua is not available, so require("liblipcs") will load in fake mode
      LibLipcs = require("liblipcs")
    end)

    it("should not be supported", function()
      assert.is_false(LibLipcs:supported())
    end)

    it("accessor should return Fake", function()
      local accessor = LibLipcs:accessor()
      assert.truthy(accessor)
      assert.is_true(LibLipcs:isFake(accessor))
    end)

    it("hash_accessor should return Fake", function()
      local accessor = LibLipcs:hash_accessor()
      assert.truthy(accessor)
      assert.is_true(LibLipcs:isFake(accessor))
    end)

    it("Fake string and int property methods should return nil", function()
      local Fake = LibLipcs:accessor()
      assert.is_nil(Fake:get_string_property())
      assert.is_nil(Fake:set_string_property())
      assert.is_nil(Fake:get_int_property())
      assert.is_nil(Fake:set_int_property())
    end)

    it("Fake hash and hasharray property methods should return nil", function()
      local Fake = LibLipcs:accessor()
      assert.is_nil(Fake:access_hash_property())
      assert.is_nil(Fake:new_hasharray())
      assert.is_nil(Fake:read_hash_property())
    end)

    it("Fake register and lifecycle methods should return nil", function()
      local Fake = LibLipcs:accessor()
      assert.is_nil(Fake:register_int_property())
      assert.is_nil(Fake:close())
    end)
  end)

  describe("With Lipc Support (Mocked)", function()
    local LibLipcs
    local mock_lipc_handle
    local mock_openlipc_handle
    local mock_hasharray_input
    local mock_hasharray_result
    local input_destroyed = false
    local result_destroyed = false
    local access_hash_property_called = false
    local last_lipc_init_name = nil

    before_each(function()
      input_destroyed = false
      result_destroyed = false
      access_hash_property_called = false
      last_lipc_init_name = nil

      -- Setup mock hasharrays
      mock_hasharray_input = {
        destroy = function()
          input_destroyed = true
        end,
      }
      mock_hasharray_result = {
        to_table = function()
          return { key = "value" }
        end,
        destroy = function()
          result_destroyed = true
        end,
      }

      -- Setup mock handles
      mock_lipc_handle = {
        get_string_property = function(self, prop)
          if prop == "valid_prop" then
            return "hello"
          elseif prop == "error_prop" then
            error("lipc error")
          end
        end,
        set_string_property = function(self, prop, _)
          if prop == "error_prop" then
            error("lipc error")
          end
        end,
        new_hasharray = function()
          return mock_hasharray_input
        end,
        access_hash_property = function(self, _, _, input)
          access_hash_property_called = true
          assert.are.equal(mock_hasharray_input, input)
          return mock_hasharray_result
        end,
      }

      mock_openlipc_handle = {
        get_int_property = function(self, _)
          return 42
        end,
      }

      -- Pre-populate package.loaded to simulate library availability
      package.loaded["liblipclua"] = {
        init = function(name)
          last_lipc_init_name = name
          assert.is_not_nil(name:match("^com%.github%.koreader"))
          return mock_lipc_handle
        end,
      }
      package.loaded["libopenlipclua"] = {
        open_no_name = function()
          return mock_openlipc_handle
        end,
      }

      LibLipcs = require("liblipcs")
    end)

    it("should be supported", function()
      assert.is_true(LibLipcs:supported())
    end)

    it(
      "accessor should return wrapped mock handle and safely read properties",
      function()
        local accessor = LibLipcs:accessor()
        assert.truthy(accessor)
        assert.is_false(LibLipcs:isFake(accessor))
        assert.are.equal("hello", accessor:get_string_property("valid_prop"))
        assert.is_nil(accessor:get_string_property("error_prop"))
      end
    )

    it(
      "accessor should safely handle valid and error string property writes",
      function()
        local accessor = LibLipcs:accessor()
        assert.truthy(accessor)
        -- Test set (should not crash even if it errors internally due to pcall wrapper)
        accessor:set_string_property("valid_prop", "world")
        accessor:set_string_property("error_prop", "world")
      end
    )

    it("hash_accessor should return wrapped mock handle", function()
      local accessor = LibLipcs:hash_accessor()
      assert.truthy(accessor)
      assert.is_false(LibLipcs:isFake(accessor))

      assert.are.equal(42, accessor:get_int_property("some_prop"))
    end)

    it("should support read_hash_property with correct lifecycle", function()
      local accessor = LibLipcs:accessor()
      local t = accessor:read_hash_property("pub", "prop")

      assert.is_true(access_hash_property_called)
      assert.are.same({ key = "value" }, t)
      assert.is_true(input_destroyed)
      assert.is_true(result_destroyed)
    end)

    it("should clear cached handles on resetLipcs", function()
      local accessor1 = LibLipcs:accessor()
      local hash_accessor1 = LibLipcs:hash_accessor()
      assert.is_not_nil(accessor1)
      assert.is_not_nil(hash_accessor1)

      LibLipcs:resetLipcs()
      assert.is_nil(LibLipcs._ins)
      assert.is_nil(LibLipcs._no_name)

      local accessor2 = LibLipcs:accessor()
      local hash_accessor2 = LibLipcs:hash_accessor()
      assert.is_not_nil(accessor2)
      assert.is_not_nil(hash_accessor2)
    end)

    it(
      "should construct LIPC instance name with current process PID",
      function()
        LibLipcs:resetLipcs()
        LibLipcs:accessor()

        local current_pid = require("ffi/util").getpid()
        assert.are.equal(
          "com.github.koreader-" .. tostring(current_pid),
          last_lipc_init_name
        )
      end
    )

    it(
      "pins inherited handles across resetLipcs so GC does not finalize them",
      function()
        local gc_smt = require("ffi/__gc")
        local lipc_mod = package.loaded["liblipclua"]
        local openlipc_mod = package.loaded["libopenlipclua"]
        local orig_init = lipc_mod.init
        local orig_open = openlipc_mod.open_no_name
        local gc_calls = 0
        local init_calls = 0
        local open_calls = 0
        finally(function()
          lipc_mod.init = orig_init
          openlipc_mod.open_no_name = orig_open
        end)

        lipc_mod.init = function()
          init_calls = init_calls + 1
          return gc_smt({}, {
            __gc = function()
              gc_calls = gc_calls + 1
            end,
          })
        end
        openlipc_mod.open_no_name = function()
          open_calls = open_calls + 1
          return gc_smt({}, {
            __gc = function()
              gc_calls = gc_calls + 1
            end,
          })
        end

        LibLipcs:accessor()
        LibLipcs:hash_accessor()
        assert.are.equal(1, init_calls)
        assert.are.equal(1, open_calls)

        LibLipcs:resetLipcs()
        assert.is_nil(LibLipcs._ins)
        assert.is_nil(LibLipcs._no_name)

        collectgarbage()
        collectgarbage()
        assert.are.equal(0, gc_calls)

        LibLipcs:accessor()
        LibLipcs:hash_accessor()
        assert.are.equal(2, init_calls)
        assert.are.equal(2, open_calls)
      end
    )
  end)
end)
