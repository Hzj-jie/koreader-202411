describe("ClockWidget plugin module", function()
  local ClockWidget, Blitbuffer, UIManager

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Blitbuffer = require("ffi/blitbuffer")
    UIManager = require("ui/uimanager")
    ClockWidget = require("plugins/clock.koplugin/clockwidget")
  end)

  local function freeWidgetResources(widget)
    if widget.face then
      widget.face:free()
    end
    if widget._hours_hand_bb then
      widget._hours_hand_bb:free()
      widget._hours_hand_bb = nil
    end
    if widget._minutes_hand_bb then
      widget._minutes_hand_bb:free()
      widget._minutes_hand_bb = nil
    end
  end

  local function hasNonWhitePixel(bb, x0, y0, w, h)
    for x = x0, x0 + w - 1, 2 do
      for y = y0, y0 + h - 1, 2 do
        if bb:getPixel(x, y) ~= Blitbuffer.COLOR_WHITE then
          return true
        end
      end
    end
    return false
  end

  after_each(function()
    for k, entry in pairs(ClockWidget._hands) do
      if entry.hours then
        entry.hours:free()
      end
      if entry.minutes then
        entry.minutes:free()
      end
      ClockWidget._hands[k] = nil
    end
    while #UIManager._task_queue > 0 do
      table.remove(UIManager._task_queue, 1)
    end
  end)

  it("should initialize clock widget and blitbuffers", function()
    local widget = ClockWidget:new()
    finally(function()
      freeWidgetResources(widget)
    end)

    assert.is_table(widget)
    assert.is_table(widget._hands)
    assert.is_table(widget.face)
    assert.is_not_nil(widget._hours_hand_bb)
    assert.is_not_nil(widget._minutes_hand_bb)
    assert.is_true(widget._hours_hand_bb:getWidth() > 20)
    assert.is_true(widget._minutes_hand_bb:getWidth() > 20)
  end)

  it("should prepare hand rotations for specified time", function()
    local widget = ClockWidget:new()
    finally(function()
      freeWidgetResources(widget)
    end)

    widget._hours_hand_bb:free()
    widget._minutes_hand_bb:free()
    widget._hours_hand_bb = Blitbuffer.new(20, 20)
    widget._minutes_hand_bb = Blitbuffer.new(20, 20)

    local hands = widget:_prepareHands(10, 15)
    assert.is_table(hands)
    assert.is_table(hands.hours)
    assert.is_table(hands.minutes)
    assert.are.equal(hands, ClockWidget._hands[10 * 60 + 15])
    assert.are.equal(20, hands.hours[1].image:getWidth())
    assert.are.equal(20, hands.minutes[1].image:getWidth())
  end)

  it("should paint clock hands onto blitbuffer target", function()
    local widget = ClockWidget:new()
    local canvas = Blitbuffer.new(300, 300)
    finally(function()
      canvas:free()
      freeWidgetResources(widget)
    end)

    widget._hours_hand_bb:free()
    widget._minutes_hand_bb:free()
    widget._hours_hand_bb = Blitbuffer.new(20, 20)
    widget._minutes_hand_bb = Blitbuffer.new(20, 20)
    widget._hours_hand_bb:fill(Blitbuffer.COLOR_BLACK)
    widget._minutes_hand_bb:fill(Blitbuffer.COLOR_BLACK)

    canvas:fill(Blitbuffer.COLOR_WHITE)
    widget:paintTo(canvas, 10, 10)
    assert.is_true(
      hasNonWhitePixel(canvas, 10, 10, widget.width, widget.height)
    )
  end)

  it("should manage lifecycle events for auto-refresh timers", function()
    local widget = ClockWidget:new()
    local sched_spy = spy.on(UIManager, "scheduleIn")
    local unsched_spy = spy.on(UIManager, "unschedule")
    finally(function()
      sched_spy:revert()
      unsched_spy:revert()
      UIManager:unschedule(widget.autoRefreshTime)
      freeWidgetResources(widget)
    end)

    widget:onShow()
    assert
      .spy(sched_spy)
      .was_called_with(match.ref(UIManager), match.is_number(), widget.autoRefreshTime)

    widget:onSuspend()
    assert
      .spy(unsched_spy)
      .was_called_with(match.ref(UIManager), widget.autoRefreshTime)

    widget:onResume()
    assert.spy(sched_spy).was_called(2)

    widget:onClose()
    assert.spy(unsched_spy).was_called(2)
  end)

  it("should load real hand images and paint clock without error", function()
    local widget = ClockWidget:new()
    local canvas = Blitbuffer.new(300, 300)
    finally(function()
      canvas:free()
      freeWidgetResources(widget)
    end)

    -- Verify that PLUGIN_ROOT successfully resolved and images loaded
    assert.is_not_nil(widget._hours_hand_bb)
    assert.is_not_nil(widget._minutes_hand_bb)
    local hours_w = widget._hours_hand_bb:getWidth()
    local minutes_w = widget._minutes_hand_bb:getWidth()
    assert.is_true(hours_w > 20)
    assert.is_true(minutes_w > 20)

    -- Verify preparing hands and rotation uses real loaded buffers
    assert.is_nil(ClockWidget._hands[10 * 60 + 15])
    local hands = widget:_prepareHands(10, 15)
    assert.is_table(hands)
    assert.is_table(hands.hours)
    assert.is_table(hands.minutes)
    assert.are.equal(hours_w, hands.hours[1].image:getWidth())
    assert.are.equal(minutes_w, hands.minutes[1].image:getWidth())

    -- Verify paintTo renders face and hands onto destination canvas
    canvas:fill(Blitbuffer.COLOR_WHITE)
    widget:paintTo(canvas, 10, 10)
    assert.is_true(
      hasNonWhitePixel(canvas, 10, 10, widget.width, widget.height)
    )
  end)
end)
