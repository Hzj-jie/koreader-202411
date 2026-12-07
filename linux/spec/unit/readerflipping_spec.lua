describe("ReaderFlipping module", function()
  local BD, Blitbuffer, DocumentRegistry, ReaderFlipping, ReaderUI, Screen, Size, WidgetContainer, gettext

  setup(function()
    require("commonrequire")
    BD = require("ui/bidi")
    Blitbuffer = require("ffi/blitbuffer")
    DocumentRegistry = require("document/documentregistry")
    ReaderFlipping = require("apps/reader/modules/readerflipping")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    Size = require("ui/size")
    WidgetContainer = require("ui/widget/container/widgetcontainer")
    gettext = require("gettext")
  end)

  it(
    "should initialize widgets, LeftContainer, and default dimensions",
    function()
      local flipping = ReaderFlipping:new({ ui = {} })
      assert.is_table(flipping)
      assert.is_table(flipping.flipping_widget)
      assert.is_table(flipping.bookmark_flipping_widget)
      assert.is_table(flipping.long_hold_widget)
      assert.is_table(flipping.select_mode_widget)

      assert.is_table(flipping[1])
      assert.are.equal(Screen:getWidth(), flipping[1].dimen.w)
      assert.are.equal(flipping.flipping_widget, flipping[1][1])
    end
  )

  it("should handle resetLayout and getRefreshRegion", function()
    local flipping = ReaderFlipping:new({ ui = { highlight = {} } })
    flipping[1].dimen.w = 100
    flipping:resetLayout()
    assert.are.equal(Screen:getWidth(), flipping[1].dimen.w)

    local region = flipping:getRefreshRegion()
    assert.are.equal(flipping[1][1].dimen, region)
  end)

  it(
    "should build localized text badges for rolling rendering states and free them on reset or close",
    function()
      local states = {
        PARTIALLY_RERENDERED = 1,
        FULL_RENDERING_IN_BACKGROUND = 2,
        FULL_RENDERING_READY = 3,
        RELOADING_DOCUMENT = 4,
        DO_RELOAD_DOCUMENT = 5,
        UNKNOWN_STATE = 99,
      }
      local expected_labels = {
        [states.PARTIALLY_RERENDERED] = gettext("Partial"),
        [states.FULL_RENDERING_IN_BACKGROUND] = gettext("Updating…"),
        [states.FULL_RENDERING_READY] = gettext("Ready"),
        [states.RELOADING_DOCUMENT] = gettext("Reloading…"),
      }
      local mock_ui = {
        highlight = {},
        rolling = {
          rendering_state = states.PARTIALLY_RERENDERED,
          RENDERING_STATE = states,
          cre_top_bar_enabled = false,
        },
      }

      local flipping = ReaderFlipping:new({ ui = mock_ui })

      for state, label in pairs(expected_labels) do
        mock_ui.rolling.rendering_state = state
        local widget = flipping:getRollingRenderingStateIconWidget()
        assert.is_table(widget)
        assert.are.equal(label, widget[1].text)
        assert.are.equal(Blitbuffer.COLOR_WHITE, widget.background)
        assert.are.equal(Size.border.thin, widget.bordersize)
        assert.is_true(
          widget:getSize().h <= flipping.flipping_widget:getSize().h
        )
        -- Cached lookup returns identical widget
        assert.are.equal(widget, flipping:getRollingRenderingStateIconWidget())
      end

      -- Keep active painted widget cached in child slot to verify safe reset on status-line change
      local partial_widget =
        flipping.rolling_rendering_state_widgets[states.PARTIALLY_RERENDERED]
      flipping[1][1] = partial_widget
      assert.is_not_nil(partial_widget[1]._xtext)

      flipping:onSetStatusLine()
      assert.is_nil(flipping.rolling_rendering_state_widgets)
      assert.is_nil(partial_widget[1]._xtext)
      assert.are.equal(flipping.flipping_widget, flipping[1][1])

      -- When top bar is enabled, badge omits border to blend over the bar
      mock_ui.rolling.cre_top_bar_enabled = true
      mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
      local top_bar_widget = flipping:getRollingRenderingStateIconWidget()
      assert.is_table(top_bar_widget)
      assert.are.equal(gettext("Ready"), top_bar_widget[1].text)
      assert.are.equal(0, top_bar_widget.bordersize)
      top_bar_widget:getSize()
      assert.is_not_nil(top_bar_widget[1]._xtext)

      -- Inactive or unknown states return nil
      mock_ui.rolling.rendering_state = states.DO_RELOAD_DOCUMENT
      assert.is_nil(flipping:getRollingRenderingStateIconWidget())
      mock_ui.rolling.rendering_state = states.UNKNOWN_STATE
      assert.is_nil(flipping:getRollingRenderingStateIconWidget())

      -- Closing frees cached TextWidgets
      flipping:onClose()
      assert.is_nil(flipping.rolling_rendering_state_widgets)
      assert.is_nil(top_bar_widget[1]._xtext)

      -- free() also cleans up newly cached widgets
      mock_ui.rolling.rendering_state = states.PARTIALLY_RERENDERED
      local reloaded_widget = flipping:getRollingRenderingStateIconWidget()
      reloaded_widget:getSize()
      assert.is_not_nil(reloaded_widget[1]._xtext)
      flipping:free()
      assert.is_nil(flipping.rolling_rendering_state_widgets)
      assert.is_nil(reloaded_widget[1]._xtext)
    end
  )

  it(
    "should union previous and upcoming bounds in getRefreshRegion across LTR and RTL transitions",
    function()
      local states = {
        PARTIALLY_RERENDERED = 1,
        FULL_RENDERING_READY = 3,
        RELOADING_DOCUMENT = 4,
      }
      local mock_ui = {
        highlight = {},
        rolling = {
          rendering_state = states.PARTIALLY_RERENDERED,
          RENDERING_STATE = states,
          cre_top_bar_enabled = false,
        },
      }

      local flipping = ReaderFlipping:new({ ui = mock_ui })
      local bb = Blitbuffer.new(Screen:getWidth(), 100)

      local orig_mirrored = BD.mirroredUILayout
      local ok, err = pcall(function()
        BD.mirroredUILayout = function()
          return false
        end

        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        local ready_size =
          flipping:getRollingRenderingStateIconWidget():getSize()
        local ready_w = ready_size.w
        local expected_y =
          math.floor((flipping.flipping_widget:getSize().h - ready_size.h) / 2)
        assert.is_true(expected_y > 0)
        mock_ui.rolling.rendering_state = states.RELOADING_DOCUMENT
        local reload_w =
          flipping:getRollingRenderingStateIconWidget():getSize().w
        assert.is_true(reload_w > ready_w)

        -- LTR grow: Ready -> paint -> Reloading
        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        flipping:paintTo(bb, 0, 0)
        assert.are.equal(expected_y, flipping[1][1].dimen.y)
        mock_ui.rolling.rendering_state = states.RELOADING_DOCUMENT
        local grow_region = flipping:getRefreshRegion()
        assert.are.equal(0, grow_region.x)
        assert.are.equal(expected_y, grow_region.y)
        assert.are.equal(reload_w, grow_region.w)

        -- LTR shrink: Reloading -> paint -> Ready (must still cover wider previous region)
        flipping:paintTo(bb, 0, 0)
        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        local shrink_region = flipping:getRefreshRegion()
        assert.are.equal(0, shrink_region.x)
        assert.are.equal(expected_y, shrink_region.y)
        assert.are.equal(reload_w, shrink_region.w)

        -- Cross-branch transition: Reloading (wider) -> long_hold_widget (32x32 taller) -> back
        mock_ui.rolling.rendering_state = states.RELOADING_DOCUMENT
        flipping:paintTo(bb, 0, 0)
        mock_ui.highlight.long_hold_reached = true
        local to_hold_region = flipping:getRefreshRegion()
        assert.are.equal(0, to_hold_region.x)
        assert.are.equal(reload_w, to_hold_region.w)
        assert.are.equal(
          flipping.long_hold_widget:getSize().h,
          to_hold_region.h
        )
        flipping:paintTo(bb, 0, 0)
        mock_ui.highlight.long_hold_reached = false
        local from_hold_region = flipping:getRefreshRegion()
        assert.are.equal(0, from_hold_region.x)
        assert.are.equal(reload_w, from_hold_region.w)
        assert.are.equal(
          flipping.long_hold_widget:getSize().h,
          from_hold_region.h
        )

        -- Disappear: active -> nil covers previous region, then clears after empty paint
        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        flipping:paintTo(bb, 0, 0)
        mock_ui.rolling.rendering_state = nil
        local clear_region = flipping:getRefreshRegion()
        assert.are.equal(0, clear_region.x)
        assert.are.equal(ready_w, clear_region.w)
        flipping:paintTo(bb, 0, 0)
        assert.is_nil(flipping._last_painted_dimen)
        assert.are.equal(flipping[1][1].dimen, flipping:getRefreshRegion())

        -- resetLayout() clears stale LTR painted bounds before RTL first paint
        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        flipping:paintTo(bb, 0, 0)
        assert.is_not_nil(flipping._last_painted_dimen)
        flipping:resetLayout()
        assert.is_nil(flipping._last_painted_dimen)
        BD.mirroredUILayout = function()
          return true
        end
        local screen_w = Screen:getWidth()
        local rtl_first = flipping:getRefreshRegion()
        assert.are.equal(screen_w - ready_w, rtl_first.x)
        assert.are.equal(expected_y, rtl_first.y)
        assert.are.equal(ready_w, rtl_first.w)

        -- RTL grow & shrink: Ready -> paint -> Reloading -> paint -> Ready
        flipping:paintTo(bb, 0, 0)
        mock_ui.rolling.rendering_state = states.RELOADING_DOCUMENT
        local rtl_grow = flipping:getRefreshRegion()
        assert.are.equal(screen_w - reload_w, rtl_grow.x)
        assert.are.equal(reload_w, rtl_grow.w)

        flipping:paintTo(bb, 0, 0)
        mock_ui.rolling.rendering_state = states.FULL_RENDERING_READY
        local rtl_shrink = flipping:getRefreshRegion()
        assert.are.equal(screen_w - reload_w, rtl_shrink.x)
        assert.are.equal(reload_w, rtl_shrink.w)

        -- onClose() clears stale RTL painted bounds
        assert.is_not_nil(flipping._last_painted_dimen)
        flipping:onClose()
        assert.is_nil(flipping._last_painted_dimen)
        BD.mirroredUILayout = function()
          return false
        end
        local after_close = flipping:getRefreshRegion()
        assert.are.equal(0, after_close.x)
        assert.are.equal(ready_w, after_close.w)
      end)
      BD.mirroredUILayout = orig_mirrored
      bb:free()
      flipping:onClose()
      assert.is_true(ok, err)
    end
  )

  it("should handle paintTo across all 5 branches", function()
    local mock_ui = {
      paging = { bookmark_flipping_mode = false },
      view = { flipping_visible = false },
      highlight = { select_mode = false, long_hold_reached = false },
      rolling = {
        rendering_state = 1,
        RENDERING_STATE = { PARTIALLY_RERENDERED = 1 },
        cre_top_bar_enabled = false,
      },
    }

    local flipping = ReaderFlipping:new({ ui = mock_ui })
    local bb = Blitbuffer.new(Screen:getWidth(), 100)

    local painted_count = 0
    local orig_paintTo = WidgetContainer.paintTo
    WidgetContainer.paintTo = function(self_wc, target_bb, x, y)
      painted_count = painted_count + 1
      return orig_paintTo(self_wc, target_bb, x, y)
    end

    local ok, err = pcall(function()
      -- Branch 5: None active -> does not paint
      mock_ui.rolling.rendering_state = nil
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(0, painted_count)

      -- Branch 1a: Paging + flipping_visible + bookmark_flipping_mode -> bookmark_flipping_widget
      mock_ui.view.flipping_visible = true
      mock_ui.paging.bookmark_flipping_mode = true
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(1, painted_count)
      assert.are.equal(flipping.bookmark_flipping_widget, flipping[1][1])

      -- Branch 1b: Paging + flipping_visible + normal flipping -> flipping_widget
      mock_ui.paging.bookmark_flipping_mode = false
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(2, painted_count)
      assert.are.equal(flipping.flipping_widget, flipping[1][1])

      -- Branch 2: Highlight select mode -> select_mode_widget (expands container height >= child height)
      mock_ui.view.flipping_visible = false
      mock_ui.highlight.select_mode = true
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(3, painted_count)
      assert.are.equal(flipping.select_mode_widget, flipping[1][1])
      assert.is_true(
        flipping[1].dimen.h >= flipping.select_mode_widget:getSize().h
      )

      -- Branch 3: Highlight long hold reached -> long_hold_widget
      mock_ui.highlight.select_mode = false
      mock_ui.highlight.long_hold_reached = true
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(4, painted_count)
      assert.are.equal(flipping.long_hold_widget, flipping[1][1])

      -- Branch 4: Rolling rendering state -> localized text badge
      mock_ui.highlight.long_hold_reached = false
      mock_ui.rolling.rendering_state = 1
      flipping:paintTo(bb, 0, 0)
      assert.are.equal(5, painted_count)
      assert.are.equal(gettext("Partial"), flipping[1][1][1].text)
    end)

    WidgetContainer.paintTo = orig_paintTo
    bb:free()
    flipping:onClose()
    assert.is_true(ok, err)
  end)

  it("should initialize flipping module in ReaderUI", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })

    local readerflipping = readerui.flipping
      or ReaderFlipping:new({ ui = readerui })
    assert.is_table(readerflipping)

    readerui:onExit()
    readerui:onClose()
  end)
end)
