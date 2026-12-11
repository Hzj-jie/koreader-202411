local CreUtil
local Device

describe("creutil", function()
  setup(function()
    require("commonrequire")
    CreUtil = require("creutil")
    Device = require("device")
  end)

  it("defines CRE_HEADER_DEFAULT_SIZE constant as 20", function()
    assert.are.equal(20, CreUtil.CRE_HEADER_DEFAULT_SIZE)
  end)

  describe("font_size", function()
    it("scales font size via Device.screen:scaleByDPI", function()
      local orig_scale = Device.screen.scaleByDPI
      local called_arg = nil
      Device.screen.scaleByDPI = function(self_s, dp)
        called_arg = dp
        return dp * 2
      end
      finally(function()
        Device.screen.scaleByDPI = orig_scale
      end)

      assert.are.equal(32, CreUtil.font_size(16))
      assert.are.equal(16, called_arg)

      assert.are.equal(24, CreUtil.font_size(12))
      assert.are.equal(12, called_arg)
    end)

    it(
      "falls back to CRE_HEADER_DEFAULT_SIZE when value is omitted or nil",
      function()
        local orig_scale = Device.screen.scaleByDPI
        local called_arg = nil
        Device.screen.scaleByDPI = function(self_s, dp)
          called_arg = dp
          return dp + 5
        end
        finally(function()
          Device.screen.scaleByDPI = orig_scale
        end)

        assert.are.equal(25, CreUtil.font_size(nil))
        assert.are.equal(20, called_arg)

        assert.are.equal(25, CreUtil.font_size())
        assert.are.equal(20, called_arg)
      end
    )

    it("scales using DPI rather than screen dimensions", function()
      -- On a 1072x1448 screen with 300 DPI:
      -- scaleByDPI(20) = ceil(20 * 300 / 160) = 38
      local orig_screen = Device.screen
      local fake_screen = {
        getWidth = function()
          return 1072
        end,
        getHeight = function()
          return 1448
        end,
        getDPI = function()
          return 300
        end,
        scaleByDPI = function(self_s, dp)
          return math.ceil(dp * self_s:getDPI() / 160)
        end,
      }
      Device.screen = fake_screen
      finally(function()
        Device.screen = orig_screen
      end)

      assert.are.equal(38, CreUtil.font_size(20))
      assert.are.equal(38, CreUtil.font_size())
    end)
  end)
end)
