local ltn12

describe("ltn12.sink.file", function()
  setup(function()
    require("commonrequire")
    ltn12 = require("ltn12")
  end)

  it(
    "writes chunks, closes handle on EOF, and rejects calls after close",
    function()
      local written = {}
      local closed = 0
      local handle = {
        write = function(self, chunk)
          table.insert(written, chunk)
          return self
        end,
        close = function()
          closed = closed + 1
          return true
        end,
      }

      local snk = ltn12.sink.file(handle)
      assert.truthy(snk("hello "))
      assert.truthy(snk("world"))
      assert.are.equal(1, snk(nil))
      assert.are.same({ "hello ", "world" }, written)
      assert.are.equal(1, closed)

      local ok, err = snk(nil)
      assert.is_nil(ok)
      assert.are.equal("closed", err)
      assert.are.equal(1, closed)
    end
  )

  it(
    "closes handle immediately on write error without double-closing",
    function()
      local closed = 0
      local handle = {
        write = function()
          return nil, "No space left on device"
        end,
        close = function()
          closed = closed + 1
          return true
        end,
      }

      local snk = ltn12.sink.file(handle)
      local ok, err = snk("chunk")
      assert.is_nil(ok)
      assert.are.equal("No space left on device", err)
      assert.are.equal(1, closed)

      local ok2, err2 = snk(nil)
      assert.is_nil(ok2)
      assert.are.equal("closed", err2)
      assert.are.equal(1, closed)
    end
  )

  it("propagates handle:close() error on EOF instead of returning 1", function()
    local handle = {
      write = function(self)
        return self
      end,
      close = function()
        return nil, "No space left on device"
      end,
    }

    local snk = ltn12.sink.file(handle)
    assert.truthy(snk("buffered"))
    local ok, err = snk(nil)
    assert.is_nil(ok)
    assert.are.equal("No space left on device", err)
  end)

  it("returns io_err when handle is nil", function()
    local snk = ltn12.sink.file(nil, "Permission denied")
    local ok, err = snk("chunk")
    assert.is_nil(ok)
    assert.are.equal("Permission denied", err)
  end)
end)
