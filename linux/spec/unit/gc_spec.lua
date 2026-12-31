describe("ffi/__gc module", function()
  local smt

  setup(function()
    require("commonrequire")
    smt = require("ffi/__gc")
  end)

  if _VERSION ~= "Lua 5.1" then
    it("returns native setmetatable and runs __gc without proxy", function()
      assert.are.equal(setmetatable, smt)
      local calls = 0
      do
        local t = smt({}, {
          __gc = function()
            calls = calls + 1
          end,
        })
        assert.is_nil(rawget(t, "__gc_proxy"))
      end
      collectgarbage()
      collectgarbage()
      assert.are.equal(1, calls)
    end)
  else
    it("emulates __gc via __gc_proxy on Lua 5.1", function()
      assert.are_not.equal(setmetatable, smt)

      local plain = smt({}, nil)
      assert.is_nil(rawget(plain, "__gc_proxy"))
      smt(plain, {})
      assert.is_nil(rawget(plain, "__gc_proxy"))

      local first_calls = 0
      local second_calls = 0
      local proxy_in_gc = "unset"
      do
        local t = smt({}, {
          __gc = function()
            first_calls = first_calls + 1
          end,
        })
        local first_proxy = rawget(t, "__gc_proxy")
        assert.is_not_nil(first_proxy)
        smt(t, {
          __gc = function(self)
            proxy_in_gc = rawget(self, "__gc_proxy")
            second_calls = second_calls + 1
          end,
        })
        assert.are.equal(first_proxy, rawget(t, "__gc_proxy"))
        assert.are.equal(0, first_calls)
        assert.are.equal(0, second_calls)
      end
      collectgarbage()
      collectgarbage()
      assert.are.equal(0, first_calls)
      assert.are.equal(1, second_calls)
      assert.is_nil(proxy_in_gc)
    end)
  end
end)
