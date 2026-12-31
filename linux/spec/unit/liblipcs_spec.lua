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
      LibLipcs = require("liblipcs")
    end)

    it("hash_accessor returns nil silently and accessor asserts missing CLI binaries", function()
      local logger = require("logger")
      local warn_spy = spy.on(logger, "warn")
      finally(function()
        warn_spy:revert()
      end)

      assert.is_nil(LibLipcs:hash_accessor())
      assert.has.errors(function()
        LibLipcs:accessor()
      end)
      assert.spy(warn_spy).was_not_called()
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

    it(
      "accessor should return wrapped mock handle and safely read properties",
      function()
        local accessor = LibLipcs:accessor()
        assert.truthy(accessor)
        assert.is_function(accessor.read_hash_property)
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
      assert.is_function(accessor.read_hash_property)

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
      "falls back to CLI accessor or asserts when lipc.init returns nil while hash_accessor returns nil",
      function()
        local ffiUtil = require("ffi/util")
        local lfs = require("libs/libkoreader-lfs")
        local tmp_dir = "/tmp/test_liblipcs_init_" .. ffiUtil.getpid()
        local get_bin = tmp_dir .. "/lipc-get-prop"
        local set_bin = tmp_dir .. "/lipc-set-prop"
        lfs.mkdir(tmp_dir)
        finally(function()
          os.remove(get_bin)
          os.remove(set_bin)
          lfs.rmdir(tmp_dir)
        end)

        package.loaded["liblipclua"].init = function()
          return nil
        end
        package.loaded["libopenlipclua"].open_no_name = function()
          return nil
        end
        package.loaded["liblipcs"] = nil
        LibLipcs = require("liblipcs")

        assert.has.errors(function()
          LibLipcs:accessor()
        end)
        assert.is_nil(LibLipcs:hash_accessor())

        for _, p in ipairs({ get_bin, set_bin }) do
          local f = assert(io.open(p, "w"))
          f:write("#!/bin/sh\nexit 0\n")
          f:close()
        end
        LibLipcs:resetLipcs()
        LibLipcs.lipc_get_prop = get_bin
        LibLipcs.lipc_set_prop = set_bin

        local acc = LibLipcs:accessor()
        assert.is_function(acc.get_string_property)
        assert.is_nil(acc.read_hash_property)
        assert.is_nil(LibLipcs:hash_accessor())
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

  describe("With CLI Fallback (No liblipclua)", function()
    local ffiUtil = require("ffi/util")
    local lfs = require("libs/libkoreader-lfs")
    local LibLipcs
    local tmp_dir, get_bin, set_bin, val_file, meta_file, raw_file, fail_flag

    local function writeScript(path, content)
      local f = assert(io.open(path, "w"))
      f:write(content)
      f:close()
      assert.are.equal(0, os.execute(string.format("chmod +x %q", path)))
    end

    before_each(function()
      tmp_dir = "/tmp/test_liblipcs_cli_" .. ffiUtil.getpid()
      get_bin = tmp_dir .. "/lipc-get-prop"
      set_bin = tmp_dir .. "/lipc-set-prop"
      val_file = tmp_dir .. "/value"
      meta_file = tmp_dir .. "/meta"
      raw_file = tmp_dir .. "/raw"
      fail_flag = tmp_dir .. "/fail"
      lfs.mkdir(tmp_dir)

      writeScript(
        set_bin,
        string.format(
          [[#!/bin/sh
printf '%%s|%%s|%%s\n' "$1" "$2" "$3" > %q
printf '%%s\n' "$4" > %q
]],
          meta_file,
          val_file
        )
      )
      writeScript(
        get_bin,
        string.format(
          [[#!/bin/sh
printf '%%s|%%s|%%s\n' "$1" "$2" "$3" > %q
if [ -f %q ]; then
  printf 'noisy failure output\n'
  exit 1
fi
if [ -f %q ]; then
  cat %q
  exit 0
fi
cat %q
]],
          meta_file,
          fail_flag,
          raw_file,
          raw_file,
          val_file
        )
      )

      LibLipcs = require("liblipcs")
      LibLipcs.lipc_get_prop = get_bin
      LibLipcs.lipc_set_prop = set_bin
    end)

    after_each(function()
      os.remove(get_bin)
      os.remove(set_bin)
      os.remove(val_file)
      os.remove(meta_file)
      os.remove(raw_file)
      os.remove(fail_flag)
      lfs.rmdir(tmp_dir)
    end)

    it(
      "returns scalar CLI accessor only when both binaries exist while keeping hash_accessor nil",
      function()
        local acc = LibLipcs:accessor()
        assert.truthy(acc)
        assert.is_function(acc.get_string_property)
        assert.is_function(acc.set_string_property)
        assert.is_function(acc.get_int_property)
        assert.is_function(acc.set_int_property)
        assert.is_nil(LibLipcs:hash_accessor())
        assert.is_nil(acc.access_hash_property)
        assert.is_nil(acc.new_hasharray)
        assert.is_nil(acc.read_hash_property)
        assert.is_nil(acc.register_int_property)
        assert.is_nil(acc.close)

        LibLipcs.lipc_get_prop = tmp_dir .. "/missing_get"
        LibLipcs:resetLipcs()
        assert.has.errors(function()
          LibLipcs:accessor()
        end)

        LibLipcs.lipc_get_prop = get_bin
        os.remove(set_bin)
        LibLipcs:resetLipcs()
        assert.has.errors(function()
          LibLipcs:accessor()
        end)
      end
    )

    it(
      "round-trips escaped strings, quotes, JSON, empty strings, and multiline values via CLI",
      function()
        local acc = LibLipcs:accessor()
        local payloads = {
          '{"activityIndicator":{"action":"start"}}',
          "Bob's $(echo pwn) `id` Wi-Fi \"Guest\"",
          "line1\nline2",
          "",
        }
        for _, payload in ipairs(payloads) do
          acc:set_string_property("com.lab126.wifid", "test'Prop", payload)
          local f = assert(io.open(meta_file, "r"))
          assert.are.equal("-s|com.lab126.wifid|test'Prop", f:read("*l"))
          f:close()

          assert.are.equal(
            payload,
            acc:get_string_property("com.lab126.wifid", "test'Prop")
          )
          local gm = assert(io.open(meta_file, "r"))
          assert.are.equal("-s|com.lab126.wifid|test'Prop", gm:read("*l"))
          gm:close()
        end
      end
    )

    it(
      "round-trips zero, positive, negative, and integral division ints via CLI",
      function()
        local acc = LibLipcs:accessor()
        for _, num in ipairs({ 0, 18, -7, 10 / 2, -2147483648, 2147483647 }) do
          acc:set_int_property("com.lab126.powerd", "flIntensity", num)
          local mf = assert(io.open(meta_file, "r"))
          assert.are.equal("-i|com.lab126.powerd|flIntensity", mf:read("*l"))
          mf:close()

          assert.are.equal(
            num,
            acc:get_int_property("com.lab126.powerd", "flIntensity")
          )
          local gm = assert(io.open(meta_file, "r"))
          assert.are.equal("-i|com.lab126.powerd|flIntensity", gm:read("*l"))
          gm:close()
        end
      end
    )

    it(
      "returns nil on non-zero exit or malformed int output and asserts invalid types",
      function()
        local acc = LibLipcs:accessor()
        local ff = assert(io.open(fail_flag, "w"))
        ff:write("1")
        ff:close()

        assert.is_nil(acc:get_string_property("com.lab126.wifid", "cmState"))
        assert.is_nil(acc:get_int_property("com.lab126.powerd", "flIntensity"))
        os.remove(fail_flag)

        for _, bad_raw in ipairs({ "12abc\n", "1.5\n", "\n" }) do
          local rf = assert(io.open(raw_file, "w"))
          rf:write(bad_raw)
          rf:close()
          assert.is_nil(acc:get_int_property("com.lab126.powerd", "flIntensity"))
        end

        assert.has.errors(function()
          acc:set_string_property("pub", "prop", 123)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", "123")
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", 5.5)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", 2147483648)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", -2147483649)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", 1e30)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", 0 / 0)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", math.huge)
        end)
        assert.has.errors(function()
          acc:set_int_property("pub", "prop", -math.huge)
        end)
        assert.has.errors(function()
          acc:get_string_property(nil, "prop")
        end)
        assert.has.errors(function()
          acc:get_int_property("pub", 42)
        end)
      end
    )
  end)
end)
