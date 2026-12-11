describe("ProgressWidget widget", function()
  local ProgressWidget, Screen
  setup(function()
    require("commonrequire")
    ProgressWidget = require("ui/widget/progresswidget")
    Screen = require("device").screen
  end)

  it("should not crash with nil self.last", function()
    local progress = ProgressWidget:new({
      width = Screen:scaleByDPI(100),
      height = Screen:scaleByDPI(50),
      percentage = 5 / 100,
      ticks = { 1 },
    })
    progress:paintTo(Screen.bb, 0, 0)
  end)

  it("should handle updating percentage dynamically", function()
    local progress = ProgressWidget:new({
      width = Screen:scaleByDPI(100),
      height = Screen:scaleByDPI(50),
      percentage = 0.1,
    })
    progress:setPercentage(0.5)
    progress:paintTo(Screen.bb, 0, 0)
    assert.are.equal(0.5, progress.percentage)
  end)
end)
