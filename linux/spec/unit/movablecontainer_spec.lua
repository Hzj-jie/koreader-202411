describe("MovableContainer widget", function()
  local MovableContainer, Geom, Widget

  setup(function()
    require("commonrequire")
    MovableContainer = require("ui/widget/container/movablecontainer")
    Geom = require("ui/geometry")
    Widget = require("ui/widget/widget")
  end)

  it("should initialize with default parameters", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
    })

    assert.is_table(container)
    local offset = container:getMovedOffset()
    assert.are.equal(0, offset.x)
    assert.are.equal(0, offset.y)
    assert.is_nil(container.alpha)
  end)

  it("should handle setting and resetting moved offset", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
    })

    container:setMovedOffset(Geom:new({ x = 20, y = 30 }))
    local offset = container:getMovedOffset()
    assert.are.equal(20, offset.x)
    assert.are.equal(30, offset.y)

    container:setMovedOffset(Geom:new({ x = 0, y = 0 }))
    offset = container:getMovedOffset()
    assert.are.equal(0, offset.x)
    assert.are.equal(0, offset.y)
  end)

  it("should toggle alpha on hold gesture when unmoved", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
      dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }),
    })

    container:onMovableHold(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    container:onMovableHoldRelease(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    assert.are.equal(0.6, container.alpha)

    container:onMovableHold(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    container:onMovableHoldRelease(nil, { pos = Geom:new({ x = 15, y = 15 }) })
    assert.is_nil(container.alpha)
  end)

  it("should handle swipe gestures to move offset within bounds", function()
    local inner_widget =
      Widget:new({ dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }) })
    local container = MovableContainer:new({
      [1] = inner_widget,
      dimen = Geom:new({ x = 10, y = 10, w = 100, h = 50 }),
    })

    local handled = container:onMovableSwipe(nil, {
      pos = Geom:new({ x = 15, y = 15 }),
      direction = "east",
      distance = 30,
    })
    assert.is_true(handled)
    local offset = container:getMovedOffset()
    assert.is_true(offset.x > 0)
  end)

  describe("moved dimen and ButtonDialog tap-outside", function()
    local Blitbuffer, ButtonDialog, Screen, UIManager

    setup(function()
      require("document/canvascontext"):init(require("device"))
      Blitbuffer = require("ffi/blitbuffer")
      ButtonDialog = require("ui/widget/buttondialog")
      Screen = require("device").screen
      UIManager = require("ui/uimanager")
    end)

    it(
      "returns nil from getMovedDimen before paint and moved bounds after move",
      function()
        local container = MovableContainer:new({
          [1] = Widget:new({
            dimen = Geom:new({ x = 0, y = 0, w = 100, h = 50 }),
          }),
        })
        assert.is_nil(container:getMovedDimen())

        container.dimen = Geom:new({ x = 200, y = 300, w = 100, h = 50 })
        container:setMovedOffset(Geom:new({ x = -50, y = -150 }))
        local moved = container:getMovedDimen()
        assert.are.same(Geom:new({ x = 150, y = 150, w = 100, h = 50 }), moved)

        -- Own gesture handlers hit the moved rect and miss the old unmoved rect.
        local old_pos = {
          pos = Geom:new({ x = 250, y = 325, w = 1, h = 1 }),
          relative = { x = 5, y = 5 },
        }
        local new_pos = {
          pos = Geom:new({ x = 175, y = 175, w = 1, h = 1 }),
          relative = { x = 5, y = 5 },
        }
        container:onMovableTouch(nil, old_pos)
        assert.is_false(container._touch_pre_pan_was_inside)
        assert.is_false(container:onMovableHold(nil, old_pos))
        assert.is_false(container:onMovableHoldPan(nil, old_pos))
        assert.is_false(container:onMovablePan(nil, old_pos))

        container:onMovableTouch(nil, new_pos)
        assert.is_true(container._touch_pre_pan_was_inside)
        container:resetEventState()
        assert.is_true(container:onMovableHold(nil, new_pos))
        container:resetEventState()
        assert.is_true(container:onMovableHoldPan(nil, new_pos))
        container:resetEventState()
        assert.is_true(container:onMovablePan(nil, new_pos))
      end
    )

    it(
      "dismisses anchored ButtonDialog when tapping unmoved center and keeps it open on moved border",
      function()
        local bb =
          Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        local closed = false
        local tap_closed = false
        local orig_close = UIManager.close
        UIManager.close = function(_, w)
          closed = true
        end
        finally(function()
          UIManager.close = orig_close
          bb:free()
        end)

        local dialog = ButtonDialog:new({
          buttons = {
            { { text = "A", callback = function() end } },
            { { text = "B", callback = function() end } },
          },
          anchor = Geom:new({ x = 30, y = 10, w = 200, h = 20 }),
          tap_close_callback = function()
            tap_closed = true
          end,
        })
        dialog:paintTo(bb, 0, 0)

        local unmoved = dialog.movable.dimen
        local moved = dialog.movable:getMovedDimen()
        assert.is_not_nil(unmoved)
        assert.is_not_nil(moved)
        assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

        -- Tap on the moved dialog's own border (outside unmoved center) keeps it open.
        local moved_border = {
          pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
        }
        assert.is_true(moved_border.pos:notIntersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, moved_border))
        assert.is_false(closed)
        assert.is_false(tap_closed)

        -- Tap in the phantom unmoved center (outside moved dialog) closes it.
        local old_center_band = {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + unmoved.h - 5,
            w = 1,
            h = 1,
          }),
        }
        assert.is_true(old_center_band.pos:notIntersectWith(moved))
        assert.is_true(old_center_band.pos:intersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, old_center_band))
        assert.is_true(closed)
        assert.is_true(tap_closed)
      end
    )

    it(
      "dismisses swiped ButtonDialog when tapping old position and keeps it open on moved border",
      function()
        local bb =
          Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        local closed = false
        local orig_close = UIManager.close
        UIManager.close = function()
          closed = true
        end
        finally(function()
          UIManager.close = orig_close
          bb:free()
        end)

        local dialog = ButtonDialog:new({
          buttons = {
            { { text = "A", callback = function() end } },
            { { text = "B", callback = function() end } },
          },
        })
        dialog:paintTo(bb, 0, 0)

        local unmoved = dialog.movable.dimen
        assert.is_true(dialog.movable:onMovableSwipe(nil, {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + 10,
            w = 1,
            h = 1,
          }),
          direction = "north",
          distance = 250,
        }))
        dialog:paintTo(bb, 0, 0)

        local moved = dialog.movable:getMovedDimen()
        assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

        -- Tap on moved border stays open.
        local moved_border = {
          pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
        }
        assert.is_true(moved_border.pos:notIntersectWith(unmoved))
        assert.is_true(dialog:onTapClose(nil, moved_border))
        assert.is_false(closed)

        -- Tap in old unmoved area closes dialog.
        local old_area = {
          pos = Geom:new({
            x = unmoved.x + 10,
            y = unmoved.y + unmoved.h - 5,
            w = 1,
            h = 1,
          }),
        }
        assert.is_true(old_area.pos:notIntersectWith(moved))
        assert.is_true(dialog:onTapClose(nil, old_area))
        assert.is_true(closed)
      end
    )

    it("dismisses ButtonDialog on tap before first paint without error", function()
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.close = orig_close
      end)

      local dialog = ButtonDialog:new({
        buttons = { { { text = "A", callback = function() end } } },
      })
      assert.is_nil(dialog.movable.dimen)
      assert.is_true(dialog:onTapClose(nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      }))
      assert.is_true(closed)
    end)

    local function assertMovedDialogTapOutside(
      create_widget,
      get_movable,
      tap_method
    )
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.close = orig_close
        bb:free()
      end)

      -- Pre-paint tap closes without crashing.
      local pre_paint = create_widget()
      assert.is_nil(get_movable(pre_paint).dimen)
      pre_paint[tap_method](pre_paint, nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      })
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, phantom unmoved center closes.
      closed = false
      local widget = create_widget()
      widget:paintTo(bb, 0, 0)
      local movable = get_movable(widget)
      local unmoved = movable.dimen
      assert.is_true(movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      widget:paintTo(bb, 0, 0)

      local moved = movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      widget[tap_method](widget, nil, moved_border)
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      widget[tap_method](widget, nil, old_area)
      assert.is_true(closed)
    end

    it("uses moved bounds for ConfirmBox onTapClose", function()
      local ConfirmBox = require("ui/widget/confirmbox")
      assertMovedDialogTapOutside(function()
        return ConfirmBox:new({ text = "Confirm?" })
      end, function(w)
        return w.movable
      end, "onTapClose")
    end)

    it("uses moved bounds for MultiConfirmBox onTapClose", function()
      local MultiConfirmBox = require("ui/widget/multiconfirmbox")
      assertMovedDialogTapOutside(function()
        return MultiConfirmBox:new({ text = "Choose?" })
      end, function(w)
        return w[1][1]
      end, "onTapClose")
    end)

    it("uses moved bounds for TweakInfoWidget onTap", function()
      local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)

      local best_item
      local function findTweakItem(menu_table)
        for _, item in ipairs(menu_table) do
          if item.tweak_id and item.hold_callback then
            if not best_item or item.tweak_id < best_item.tweak_id then
              best_item = item
            end
          elseif item.sub_item_table then
            findTweakItem(item.sub_item_table)
          end
        end
      end
      findTweakItem(tweak.tweaks_table)
      local tweak_item = assert(best_item)

      local orig_show = UIManager.show
      local shown
      UIManager.show = function(_, w)
        shown = w
      end
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local closed = false
      local orig_close = UIManager.close
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.show = orig_show
        UIManager.close = orig_close
        bb:free()
      end)

      local function createInfoWidget()
        shown = nil
        tweak_item.hold_callback({})
        return assert(shown)
      end

      -- Pre-paint tap outside css_frame closes without crashing.
      local pre_paint = createInfoWidget()
      assert.is_nil(pre_paint.movable.dimen)
      local pre_paint_pos = Geom:new({ x = 590, y = 790, w = 1, h = 1 })
      assert.is_true(pre_paint_pos:notIntersectWith(pre_paint.css_frame.dimen))
      assert.is_true(pre_paint:onTap(nil, { pos = pre_paint_pos }))
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, unmoved center closes.
      closed = false
      local info = createInfoWidget()
      info:paintTo(bb, 0, 0)
      local unmoved = info.movable.dimen
      assert.is_true(info.movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      info:paintTo(bb, 0, 0)

      local moved = info.movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      assert.is_true(moved_border.pos:notIntersectWith(info.css_frame.dimen))
      assert.is_false(info:onTap(nil, moved_border))
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      assert.is_true(info:onTap(nil, old_area))
      assert.is_true(closed)
    end)

    it("uses moved bounds for VocabBuilder WordInfoDialog onTap", function()
      local DataStorage = require("datastorage")
      local db_location = DataStorage:getSettingsDir()
        .. "/vocabulary_builder.sqlite3"
      local DB = require("plugins/vocabbuilder.koplugin/db")
      local VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      local bb =
        Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
      local shown
      local closed = false
      UIManager.show = function(_, w)
        shown = w
      end
      UIManager.close = function()
        closed = true
      end
      finally(function()
        UIManager.show = orig_show
        UIManager.close = orig_close
        bb:free()
        os.remove(db_location)
      end)

      os.remove(db_location)
      DB:init()
      DB:insertOrUpdate({
        word = "testword",
        book_title = "Test Book",
        time = os.time() - 100,
        due_time = os.time() - 100,
        prev_context = "prefix ",
        next_context = " suffix",
        highlight = "testword",
      })
      local builder = VocabBuilder:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      builder:onShowVocabBuilder()
      local item_widget
      for _, entry in ipairs(builder.widget.main_content) do
        if entry.showMore then
          item_widget = entry
          break
        end
      end
      assert.is_not_nil(item_widget)

      local function createWordInfo()
        shown = nil
        item_widget:showMore()
        return assert(shown)
      end

      -- Pre-paint tap closes without crashing.
      local pre_paint = createWordInfo()
      assert.is_nil(pre_paint[1][1].dimen)
      assert.is_true(pre_paint:onTap(nil, {
        pos = Geom:new({ x = 10, y = 10, w = 1, h = 1 }),
      }))
      assert.is_true(closed)

      -- Painted + moved dialog: border stays open, unmoved center closes.
      closed = false
      local word_info = createWordInfo()
      word_info:paintTo(bb, 0, 0)
      local movable = word_info[1][1]
      local unmoved = movable.dimen
      assert.is_true(movable:onMovableSwipe(nil, {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + 10,
          w = 1,
          h = 1,
        }),
        direction = "north",
        distance = 250,
      }))
      word_info:paintTo(bb, 0, 0)

      local moved = movable:getMovedDimen()
      assert.is_true(moved.y + moved.h < unmoved.y + unmoved.h)

      local moved_border = {
        pos = Geom:new({ x = moved.x + 1, y = moved.y + 1, w = 1, h = 1 }),
      }
      assert.is_true(moved_border.pos:notIntersectWith(unmoved))
      word_info:onTap(nil, moved_border)
      assert.is_false(closed)

      local old_area = {
        pos = Geom:new({
          x = unmoved.x + 10,
          y = unmoved.y + unmoved.h - 5,
          w = 1,
          h = 1,
        }),
      }
      assert.is_true(old_area.pos:notIntersectWith(moved))
      assert.is_true(old_area.pos:intersectWith(unmoved))
      assert.is_true(word_info:onTap(nil, old_area))
      assert.is_true(closed)
    end)
  end)

  describe("moved refresh regions", function()
    local UIManager

    setup(function()
      require("document/canvascontext"):init(require("device"))
      UIManager = require("ui/uimanager")
    end)

    local function assertShowCloseMovedRefresh(create_widget, get_movable)
      local scheduled = {}
      local orig_schedule = UIManager.scheduleRefresh
      local orig_show = UIManager.show
      local widget
      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, { mode = mode, region = region })
        return orig_schedule(self_uim, mode, region, dither)
      end
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        UIManager.show = orig_show
        if widget then
          UIManager:close(widget)
        end
        UIManager:clearRenderStack()
      end)

      UIManager:clearRenderStack()
      widget = create_widget()
      local movable = get_movable(widget)
      movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))

      UIManager:show(widget)
      UIManager:_repaintDirtyWidgets()
      scheduled = {}
      UIManager:_refreshScreen()

      local moved = movable:getMovedDimen()
      assert.is_not_nil(moved)
      assert.are_not.same(movable.dimen, moved)
      local found_show = false
      for _, call in ipairs(scheduled) do
        if
          call.region
          and call.region.x == moved.x
          and call.region.y == moved.y
          and call.region.w == moved.w
          and call.region.h == moved.h
        then
          found_show = true
        end
        assert.are_not.same(movable.dimen, call.region)
      end
      assert.is_true(found_show)

      -- Move again before close and assert onClose refreshes the new moved rect.
      movable:setMovedOffset(Geom:new({ x = 0, y = -180 }))
      UIManager:clearRenderStack()
      scheduled = {}
      UIManager:close(widget)
      widget = nil
      UIManager:_refreshScreen()

      local moved_close = movable:getMovedDimen()
      assert.are_not.same(movable.dimen, moved_close)
      local found_close = false
      for _, call in ipairs(scheduled) do
        if
          call.region
          and call.region.x == moved_close.x
          and call.region.y == moved_close.y
          and call.region.w == moved_close.w
          and call.region.h == moved_close.h
        then
          found_close = true
        end
        assert.are_not.same(movable.dimen, call.region)
      end
      assert.is_true(found_close)
    end

    it("refreshes moved region for ConfirmBox onShow and onClose", function()
      local ConfirmBox = require("ui/widget/confirmbox")
      assertShowCloseMovedRefresh(function()
        return ConfirmBox:new({ text = "Confirm refresh?" })
      end, function(w)
        return w.movable
      end)
    end)

    it(
      "refreshes moved region for MultiConfirmBox onShow and onClose",
      function()
        local MultiConfirmBox = require("ui/widget/multiconfirmbox")
        assertShowCloseMovedRefresh(function()
          return MultiConfirmBox:new({ text = "Choose refresh?" })
        end, function(w)
          return w[1][1]
        end)
      end
    )

    it(
      "refreshes moved region for TweakInfoWidget onShow and onClose",
      function()
        local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = {
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          },
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        local best_item
        local function findTweakItem(menu_table)
          for _, item in ipairs(menu_table) do
            if item.tweak_id and item.hold_callback then
              if not best_item or item.tweak_id < best_item.tweak_id then
                best_item = item
              end
            elseif item.sub_item_table then
              findTweakItem(item.sub_item_table)
            end
          end
        end
        findTweakItem(tweak.tweaks_table)
        local tweak_item = assert(best_item)

        assertShowCloseMovedRefresh(function()
          local orig_show = UIManager.show
          local shown
          UIManager.show = function(_, w)
            shown = w
          end
          tweak_item.hold_callback({})
          UIManager.show = orig_show
          return assert(shown)
        end, function(w)
          return w.movable
        end)
      end
    )

    it(
      "refreshes moved region for VocabBuilder WordInfoDialog onShow and onClose",
      function()
        local DataStorage = require("datastorage")
        local db_location = DataStorage:getSettingsDir()
          .. "/vocabulary_builder.sqlite3"
        local DB = require("plugins/vocabbuilder.koplugin/db")
        local VocabBuilder = require("plugins/vocabbuilder.koplugin/main")
        local orig_schedule = UIManager.scheduleRefresh
        local orig_show = UIManager.show
        local widget
        local builder
        local scheduled = {}
        finally(function()
          UIManager.scheduleRefresh = orig_schedule
          UIManager.show = orig_show
          if widget then
            UIManager:close(widget)
          end
          if
            builder
            and builder.widget
            and UIManager:isWindowWidget(builder.widget)
          then
            UIManager:close(builder.widget)
          end
          UIManager:clearRenderStack()
          os.remove(db_location)
        end)

        os.remove(db_location)
        DB:init()
        DB:insertOrUpdate({
          word = "refreshword",
          book_title = "Test Book",
          time = os.time() - 100,
          due_time = os.time() - 100,
          prev_context = "prefix ",
          next_context = " suffix",
          highlight = "refreshword",
        })
        builder = VocabBuilder:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        local shown
        UIManager.show = function(_, w)
          shown = w
        end
        builder:onShowVocabBuilder()
        local item_widget
        for _, entry in ipairs(builder.widget.main_content) do
          if entry.showMore then
            item_widget = entry
            break
          end
        end
        assert.is_not_nil(item_widget)
        shown = nil
        item_widget:showMore()
        UIManager.show = orig_show
        widget = assert(shown)

        UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
          table.insert(scheduled, { mode = mode, region = region })
          return orig_schedule(self_uim, mode, region, dither)
        end

        UIManager:clearRenderStack()
        local movable = widget[1][1]
        movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
        UIManager:show(widget)
        UIManager:_repaintDirtyWidgets()
        scheduled = {}
        UIManager:_refreshScreen()

        local moved = movable:getMovedDimen()
        local found_show = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_show = true
          end
          assert.are_not.same(movable.dimen, call.region)
        end
        assert.is_true(found_show)

        movable:setMovedOffset(Geom:new({ x = 0, y = -180 }))
        UIManager:clearRenderStack()
        scheduled = {}
        UIManager:close(widget)
        widget = nil
        UIManager:_refreshScreen()

        local moved_close = movable:getMovedDimen()
        local found_close = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved_close then
            found_close = true
          end
          assert.are_not.same(movable.dimen, call.region)
        end
        assert.is_true(found_close)
      end
    )

    it("refreshes moved region for KeyboardLayoutDialog onClose", function()
      local KeyboardLayoutDialog = require("ui/widget/keyboardlayoutdialog")
      local orig_layouts = G_reader_settings:read("keyboard_layouts")
      local orig_schedule = UIManager.scheduleRefresh
      local scheduled = {}
      local dialog
      finally(function()
        UIManager.scheduleRefresh = orig_schedule
        if dialog then
          UIManager:close(dialog)
        end
        UIManager:clearRenderStack()
        if orig_layouts ~= nil then
          G_reader_settings:save("keyboard_layouts", orig_layouts)
        else
          G_reader_settings:delete("keyboard_layouts")
        end
      end)

      G_reader_settings:save("keyboard_layouts", { "en_US" })
      dialog = KeyboardLayoutDialog:new({
        parent = {
          keyboard = {
            lang_to_keyboard_layout = { en_US = {} },
            getKeyboardLayout = function()
              return "en_US"
            end,
          },
        },
        keyboard_state = {},
      })
      dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
      UIManager:show(dialog)
      UIManager:_repaintDirtyWidgets()
      UIManager:clearRenderStack()

      UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
        table.insert(scheduled, { mode = mode, region = region })
        return orig_schedule(self_uim, mode, region, dither)
      end
      UIManager:close(dialog)
      local movable = dialog.movable
      dialog = nil
      UIManager:_refreshScreen()

      local moved = movable:getMovedDimen()
      local found = false
      for _, call in ipairs(scheduled) do
        if call.region and call.region == moved then
          found = true
        end
        assert.are_not.same(movable.dimen, call.region)
      end
      assert.is_true(found)
    end)

    it(
      "refreshes moved region for ScrollHtmlWidget alpha reset on scrollToRatio and scrollText",
      function()
        local CenterContainer = require("ui/widget/container/centercontainer")
        local Screen = require("device").screen
        local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
        local WidgetContainer = require("ui/widget/container/widgetcontainer")
        local orig_schedule = UIManager.scheduleRefresh
        local scheduled = {}
        local dialog
        finally(function()
          UIManager.scheduleRefresh = orig_schedule
          if dialog then
            UIManager:close(dialog)
          end
          UIManager:clearRenderStack()
        end)

        dialog = WidgetContainer:new({ dimen = Screen:getSize() })
        local scroll = ScrollHtmlWidget:new({
          html_body = string.rep("<p>Paragraph line for scrolling.</p>", 80),
          width = 300,
          height = 120,
          dialog = dialog,
        })
        assert.is_true(scroll.htmlbox_widget.page_count >= 3)
        dialog.movable = MovableContainer:new({
          alpha = 0.7,
          scroll,
        })
        dialog[1] = CenterContainer:new({
          dimen = Screen:getSize(),
          dialog.movable,
        })
        dialog.movable:setMovedOffset(Geom:new({ x = 0, y = -120 }))
        UIManager:show(dialog)
        UIManager:_repaintDirtyWidgets()
        UIManager:clearRenderStack()

        UIManager.scheduleRefresh = function(self_uim, mode, region, dither)
          table.insert(scheduled, { mode = mode, region = region })
          return orig_schedule(self_uim, mode, region, dither)
        end

        local moved = dialog.movable:getMovedDimen()
        assert.are_not.same(dialog.movable.dimen, moved)

        -- scrollToRatio alpha reset
        dialog.movable.alpha = 0.7
        scheduled = {}
        scroll:scrollToRatio(0.5)
        UIManager:_refreshScreen()
        local found_ratio = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_ratio = true
          end
          assert.are_not.same(dialog.movable.dimen, call.region)
        end
        assert.is_true(found_ratio)

        -- scrollText alpha reset
        dialog.movable.alpha = 0.7
        UIManager:clearRenderStack()
        scheduled = {}
        scroll:scrollText(1)
        UIManager:_refreshScreen()
        local found_text = false
        for _, call in ipairs(scheduled) do
          if call.region and call.region == moved then
            found_text = true
          end
          assert.are_not.same(dialog.movable.dimen, call.region)
        end
        assert.is_true(found_text)
      end
    )

    it(
      "refreshes moved region for CalculatorSettingsDialog onClose",
      function()
        local Calculator = require("plugins/calculator.koplugin/main")
        local CalculatorSettingsDialog =
          require("plugins/calculator.koplugin/calculatorsettingsdialog")
        local calc = Calculator:new({
          ui = { menu = { registerToMainMenu = function() end } },
        })
        assertShowCloseMovedRefresh(function()
          return CalculatorSettingsDialog:new({ parent = calc })
        end, function(w)
          return w.movable
        end)
      end
    )

    it("refreshes moved region for CalculatorUnitsDialog onClose", function()
      local Calculator = require("plugins/calculator.koplugin/main")
      local CalculatorUnitsDialog =
        require("plugins/calculator.koplugin/calculatorunitsdialog")
      local calc = Calculator:new({
        ui = { menu = { registerToMainMenu = function() end } },
      })
      assertShowCloseMovedRefresh(function()
        return CalculatorUnitsDialog:new({
          parent = calc,
          units = { { "cm", 0.01 }, { "inch", 254 } },
        })
      end, function(w)
        return w.movable
      end)
    end)

    it(
      "refreshes moved region for Trapper:info fast_refresh",
      function()
        local MockTime = require("mock_time")
        local Screen = require("device").screen
        local Trapper = require("ui/trapper")
        local orig_refreshUI = Screen.refreshUI
        MockTime:install()
        finally(function()
          Screen.refreshUI = orig_refreshUI
          MockTime:uninstall()
          if
            Trapper.current_widget
            and UIManager:isWindowWidget(Trapper.current_widget)
          then
            UIManager:close(Trapper.current_widget)
          end
          Trapper.current_widget = nil
          UIManager:clearRenderStack()
        end)

        local refreshed_rect
        local done = false
        local unmoved
        Screen.refreshUI = function(self_scr, x, y, w, h)
          refreshed_rect = Geom:new({ x = x, y = y, w = w, h = h })
          return orig_refreshUI(self_scr, x, y, w, h)
        end

        assert.is_true(Trapper:wrap(function()
          assert.is_true(Trapper:info("First status message"))
          assert.is_not_nil(Trapper.current_widget)
          Trapper.current_widget.movable:setMovedOffset(
            Geom:new({ x = 0, y = -120 })
          )
          UIManager:_repaintDirtyWidgets()
          unmoved = Trapper.current_widget.movable.dimen:copy()
          assert.is_true(Trapper:info("Second status message", true))
          done = true
        end))

        MockTime:increase(0.2)
        UIManager:handleInput()

        assert.is_true(done)
        local moved = Trapper.current_widget.movable:getMovedDimen()
        assert.are_not.same(unmoved, moved)
        assert.are.same(moved, refreshed_rect)
        assert.are_not.same(unmoved, refreshed_rect)
      end
    )
  end)
end)
