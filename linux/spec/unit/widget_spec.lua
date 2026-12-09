local Widget = require("ui/widget/widget")
local spy = require("luassert.spy")

describe("Widget lifecycle and auto-cleanup", function()
  local parent
  local mock_uimanager
  local original_uimanager

  before_each(function()
    parent = Widget:new()
    original_uimanager = package.loaded["ui/uimanager"]
    mock_uimanager = {
      show = spy.new(function() end),
      closeIfShown = spy.new(function() end),
    }
    package.loaded["ui/uimanager"] = mock_uimanager
  end)

  after_each(function()
    package.loaded["ui/uimanager"] = original_uimanager
  end)

  describe("showWidget", function()
    it("registers the child and shows it via UIManager", function()
      local child = Widget:new()
      parent:showWidget(child, "arg1", "arg2")

      assert.is_true(parent._shown_widgets[child])
      assert
        .spy(mock_uimanager.show)
        .was_called_with(mock_uimanager, child, "arg1", "arg2")
    end)

    it("asserts when called on a widget class instead of an instance", function()
      local child = Widget:new()
      local UnusedSubclass = Widget:extend({})
      local UsedSubclass = Widget:extend({})
      local instance = UsedSubclass:new()

      assert.error_matches(function()
        Widget:showWidget(child)
      end, "widget instance")
      assert.error_matches(function()
        UnusedSubclass:showWidget(child)
      end, "widget instance")
      assert.error_matches(function()
        UsedSubclass:showWidget(child)
      end, "widget instance")

      assert.has_no.errors(function()
        instance:showWidget(child)
      end)
      assert.is_true(rawget(instance, "_shown_widgets")[child])
      assert.is_nil(rawget(UsedSubclass, "_shown_widgets"))
    end)

    it("does not inherit a class's _shown_widgets table on instances", function()
      local match = require("luassert.match")
      local Subclass = Widget:extend({})
      local stale = Widget:new({ id = "stale" })
      Subclass._shown_widgets = { [stale] = true }

      local instance = Subclass:new()
      local child = Widget:new({ id = "child" })
      instance:showWidget(child)

      assert.is_not_nil(rawget(instance, "_shown_widgets"))
      assert.are_not.equal(
        rawget(Subclass, "_shown_widgets"),
        rawget(instance, "_shown_widgets")
      )

      instance:uimanagedCleanUp()
      assert
        .spy(mock_uimanager.closeIfShown)
        .was_called_with(mock_uimanager, match.ref(child))
      assert
        .spy(mock_uimanager.closeIfShown)
        .was_not_called_with(mock_uimanager, match.ref(stale))
      assert.is_true(rawget(Subclass, "_shown_widgets")[stale])
    end)

    it("releases self-closed children via weak keys on garbage collection", function()
      -- Avoid Luassert spy history pinning the child widget reference.
      mock_uimanager.show = function() end
      do
        local transient = Widget:new()
        parent:showWidget(transient)
        assert.is_true(parent._shown_widgets[transient])
      end
      collectgarbage("collect")
      collectgarbage("collect")
      assert.is_nil(next(parent._shown_widgets))
    end)
  end)

  describe("uimanagedCleanUp", function()
    it(
      "closes all shown children and nils their named fields in parent",
      function()
        local child1 = Widget:new()
        local child2 = Widget:new()
        local child3 = Widget:new() -- anonymous

        parent.child1 = child1
        parent.child2 = child2
        -- child3 is not stored in a field

        parent:showWidget(child1)
        parent:showWidget(child2)
        parent:showWidget(child3)

        parent:uimanagedCleanUp()

        -- All children should be closed
        assert
          .spy(mock_uimanager.closeIfShown)
          .was_called_with(mock_uimanager, child1)
        assert
          .spy(mock_uimanager.closeIfShown)
          .was_called_with(mock_uimanager, child2)
        assert
          .spy(mock_uimanager.closeIfShown)
          .was_called_with(mock_uimanager, child3)

        -- Named fields should be nilled
        assert.is_nil(parent.child1)
        assert.is_nil(parent.child2)

        -- _shown_widgets should be cleared
        assert.is_nil(parent._shown_widgets)
      end
    )

    it("does not nil the array portion (numeric keys) of the parent", function()
      local child = Widget:new()
      parent[1] = child -- stored numerically (like layout children)

      parent:showWidget(child)
      parent:uimanagedCleanUp()

      -- Should be closed
      assert
        .spy(mock_uimanager.closeIfShown)
        .was_called_with(mock_uimanager, child)

      -- BUT it must NOT be nilled in the array portion
      assert.equal(child, parent[1])
    end)

    it("safely does nothing if no children were shown", function()
      assert.has_no.errors(function()
        parent:uimanagedCleanUp()
      end)
    end)

    it("recursively cleans up child widgets in array portion", function()
      local child = Widget:new()
      local grandchild = Widget:new()
      parent[1] = child

      child:showWidget(grandchild)
      assert.is_true(child._shown_widgets[grandchild])

      assert.is_nil(parent._shown_widgets)

      parent:uimanagedCleanUp()

      assert
        .spy(mock_uimanager.closeIfShown)
        .was_called_with(mock_uimanager, grandchild)
      assert.is_nil(child._shown_widgets)
    end)
  end)

  describe("unpainted", function()
    it("treats missing dimen or missing raw x/y as unpainted", function()
      local Geom = require("ui/geometry")
      local WidgetContainer = require("ui/widget/container/widgetcontainer")

      assert.is_true(Widget:new():unpainted())

      local with_size_only = Widget:new({
        dimen = Geom:new({ w = 50, h = 30 }),
      })
      assert.are.equal(0, with_size_only.dimen.x)
      assert.are.equal(0, with_size_only.dimen.y)
      assert.is_true(with_size_only:unpainted())

      local x_only = Widget:new({
        dimen = Geom:new({ x = 10, w = 50, h = 30 }),
      })
      assert.is_true(x_only:unpainted())

      local y_only = Widget:new({
        dimen = Geom:new({ y = 20, w = 50, h = 30 }),
      })
      assert.is_true(y_only:unpainted())

      with_size_only:mergePosition(0, 0)
      assert.is_false(with_size_only:unpainted())

      local empty_container = WidgetContainer:new()
      assert.is_true(empty_container:unpainted())
      assert.is_nil(empty_container.dimen)

      local child = Widget:new({
        dimen = Geom:new({ w = 40, h = 20 }),
      })
      local non_empty_container = WidgetContainer:new({ child })
      assert.is_true(non_empty_container:unpainted())
      assert.is_nil(non_empty_container.dimen)

      local widget_with_unused_field = Widget:new({
        dimen = Geom:new({ x = 1, y = 2, w = 50, h = 60 }),
        dirty_dimen = Geom:new({ x = 9, y = 9, w = 5, h = 5 }),
      })
      assert.are.same(
        Geom:new({ x = 1, y = 2, w = 50, h = 60 }),
        widget_with_unused_field:dirtyRegion()
      )
    end)
  end)
end)

describe("Widget:window", function()
  setup(function()
    require("commonrequire")
  end)

  it("logs full mismatched window via self:_window() in DEV_MODE", function()
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")
    local logger = require("logger")
    local cache_idx, orig_cache
    for i = 1, 20 do
      local name, val = debug.getupvalue(Widget.window, i)
      assert(name, "CACHE_WINDOW_REF upvalue not found")
      if name == "CACHE_WINDOW_REF" then
        cache_idx, orig_cache = i, val
        break
      end
    end

    local orig_dev_mode = G_defaults:isTrue("DEV_MODE")
    local w = WidgetContainer:new({ dimen = Geom:new({ w = 10, h = 10 }) })
    local container1 =
      WidgetContainer:new({ dimen = Geom:new({ w = 10, h = 10 }), w })
    local container2 =
      WidgetContainer:new({ dimen = Geom:new({ w = 10, h = 10 }) })
    local warn_spy, window_spy
    finally(function()
      if warn_spy then
        warn_spy:revert()
      end
      if window_spy then
        window_spy:revert()
      end
      UIManager:closeIfShown(container2)
      UIManager:closeIfShown(container1)
      debug.setupvalue(Widget.window, cache_idx, orig_cache)
      G_defaults:save("DEV_MODE", orig_dev_mode)
    end)

    debug.setupvalue(Widget.window, cache_idx, true)
    G_defaults:save("DEV_MODE", true)

    UIManager:show(container1)
    local win1 = w:window()
    assert.is_not_nil(win1)

    container1[1] = nil
    container2[1] = w
    UIManager:show(container2)
    local win2 = w:_window()
    assert.is_not_nil(win2)
    assert.are_not.equal(win1, win2)

    local match = require("luassert.match")
    warn_spy = spy.on(logger, "warn")
    window_spy = spy.on(w, "_window")
    assert.equal(win1, w:window())

    assert.spy(warn_spy).was_called(1)
    assert.matches(
      "^FixMe: self._window_ref ~= self:_window%(%), "
        .. tostring(win1):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
        .. " vs "
        .. tostring(win2):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"),
      warn_spy.calls[1].vals[1]
    )
    assert.spy(window_spy).was_called(3)
    assert.spy(window_spy).was_called_with(match.ref(w))
    assert.spy(window_spy).was_not_called_with(nil)
  end)
end)
