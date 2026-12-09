describe("Readerview module", function()
  local DocumentRegistry, Blitbuffer, ReaderUI, UIManager, Event, Screen, DocSettings

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    DocumentRegistry = require("document/documentregistry")
    Blitbuffer = require("ffi/blitbuffer")
    ReaderUI = require("apps/reader/readerui")
    UIManager = require("ui/uimanager")
    Event = require("ui/event")
    Screen = require("device").screen
    DocSettings = require("docsettings")
  end)

  before_each(function()
    DocSettings:open("spec/front/unit/data/leaves.epub"):purge()
    DocSettings:open("spec/front/unit/data/2col.pdf"):purge()
  end)

  after_each(function()
    if ReaderUI.instance then
      ReaderUI.instance:onClose()
    end
  end)

  it("should stop hinting on document close event", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local bb = Blitbuffer.new(1000, 1000)
    finally(function()
      bb:free()
      if readerui.document then
        readerui:onExit()
      end
    end)

    for i = #UIManager._task_queue, 1, -1 do
      local task = UIManager._task_queue[i]
      if task.action == readerui.view.emitHintPageEvent then
        error("UIManager's task queue should be empty.")
      end
    end

    readerui.view:drawSinglePage(bb, 0, 0)

    local found = false
    for i = #UIManager._task_queue, 1, -1 do
      local task = UIManager._task_queue[i]
      if task.action == readerui.view.emitHintPageEvent then
        found = true
      end
    end
    assert.is.truthy(found)

    readerui:broadcastEvent(Event:new("Close"))

    for i = #UIManager._task_queue, 1, -1 do
      local task = UIManager._task_queue[i]
      if task.action == readerui.view.emitHintPageEvent then
        error("UIManager's task queue should be empty.")
      end
    end
  end)

  it("should return and restore view context in page mode", function()
    -- we don't want a footer for this test
    G_reader_settings:save("reader_footer_mode", 0)
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    readerui:handleEvent(Event:new("SetScrollMode", false))
    readerui.zooming:setZoomMode("page")
    local view = readerui.view
    local ctx = view:getViewContext()
    local zoom = ctx[1].zoom
    ctx[1].zoom = nil
    local saved_ctx = {
      {
        page = 1,
        pos = 0,
        gamma = 1,
        offset = {
          x = 17,
          y = 0,
          h = 0,
          w = 0,
        },
        rotation = 0,
      },
      -- visible_area
      {
        x = 0,
        y = 0,
        h = 800,
        w = 566,
      },
      -- page_area
      {
        x = 0,
        y = 0,
        h = 800,
        w = 566,
      },
    }
    assert.are.same(saved_ctx, ctx)
    assert.is.near(0.95024316487116200491, zoom, 0.0001)

    assert.is.same(view.state.page, 1)
    assert.is.same(view.visible_area.x, 0)
    assert.is.same(view.visible_area.y, 0)
    saved_ctx[1].page = 2
    saved_ctx[1].zoom = zoom
    saved_ctx[2].y = 10
    view:restoreViewContext(saved_ctx)
    assert.is.same(view.state.page, 2)
    assert.is.same(view.visible_area.x, 0)
    assert.is.same(view.visible_area.y, 10)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()
  end)

  it("should return and restore view context in scroll mode", function()
    -- we don't want a footer for this test
    G_reader_settings:save("reader_footer_mode", 0)
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    readerui:handleEvent(Event:new("SetScrollMode", true))
    readerui:handleEvent(Event:new("SetZoomMode", "page"))
    readerui.zooming:setZoomMode("page")
    local view = readerui.view
    local ctx = view:getViewContext()
    local zoom = ctx[1].zoom
    ctx[1].zoom = nil
    local saved_ctx = {
      {
        gamma = 1,
        offset = { x = 17, y = 0 },
        page = 1,
        page_area = {
          h = 800,
          w = 566,
          x = 0,
          y = 0,
        },
        rotation = 0,
        visible_area = {
          h = 800,
          w = 566,
          x = 0,
          y = 0,
        },
      },
    }

    assert.are.same(saved_ctx, ctx)
    assert.is.near(0.95024316487116200491, zoom, 0.0001)

    assert.is.same(view.state.page, 1)
    assert.is.same(view.visible_area.x, 0)
    assert.is.same(view.visible_area.y, 0)
    saved_ctx[1].page = 2
    saved_ctx[1].zoom = zoom
    saved_ctx[1].visible_area.y = 10
    view:restoreViewContext(saved_ctx)
    assert.is.same(#view.page_states, 1)
    assert.is.same(view.page_states[1].page, 2)
    assert.is.same(view.page_states[1].visible_area.x, 0)
    assert.is.same(view.page_states[1].visible_area.y, 10)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()
  end)

  describe("ReaderView Panning, Coordinates & Events", function()
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    local readerui, view, Geom

    before_each(function()
      Geom = require("ui/geometry")
      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      view = readerui.view
    end)

    after_each(function()
      if readerui then
        readerui:onExit()
        readerui:onClose()
      end
    end)

    it("should handle Panning operations and zoom center", function()
      view:PanningStart(100, 100)
      assert.is_not_nil(view.panning_visible_area)

      view:PanningUpdate(15, -25)
      view:PanningStop()
      assert.is_nil(view.panning_visible_area)

      view:SetZoomCenter(200, 300)
      assert.is_not_nil(view.visible_area)
    end)

    it("should transform coordinates between screen and page", function()
      local screen_pos = Geom:new({ x = 100, y = 100 })
      local page_pos = view:screenToPageTransform(screen_pos)
      assert.is_not_nil(page_pos)

      local page_rect = Geom:new({ x = 10, y = 10, w = 100, h = 50 })
      local screen_rect = view:pageToScreenTransform(1, page_rect)
      assert.is_not_nil(screen_rect)

      local page_area = view:getScreenPageArea(1)
      assert.is_not_nil(page_area)
      assert.is_number(page_area.w)
      assert.is_number(page_area.h)

      local computed_area = view:getPageArea(1, 1.0, 0)
      assert.is_not_nil(computed_area)
    end)

    it("should handle updates and view state events", function()
      view:onPageUpdate(2)
      assert.are.equal(2, view.state.page)

      view:onPosUpdate(50)
      view:onZoomUpdate(1.1)
      assert.is_near(1.1, view.state.zoom, 0.001)

      view:onRotationUpdate(90)
      assert.are.equal(90, view.state.rotation)

      local orig_swipe = G_reader_settings:isTrue("swipe_animations")
      view:onTogglePageChangeAnimation()
      assert.are_not.equal(
        orig_swipe,
        G_reader_settings:isTrue("swipe_animations")
      )
      view:onTogglePageChangeAnimation()

      view:onSetFullScreen(true)
      assert.is_false(view.footer_visible)
      view:onSetFullScreen(false)
      assert.is_true(view.footer_visible)

      view:onReaderFooterVisibilityChange()
      view:onSetDimensions(Screen:getSize())
    end)

    it("should draw view and page components without error", function()
      local bb = Blitbuffer.new(800, 600)
      finally(function()
        bb:free()
      end)

      bb:fill(Blitbuffer.COLOR_BLACK)
      view:paintTo(bb, 0, 0)
      view:drawPageBackground(bb, 0, 0)
      view:drawPageSurround(bb, 0, 0)
      assert.are_not.equal(Blitbuffer.COLOR_BLACK, bb:getPixel(300, 300))

      local center_page =
        assert(view:screenToPageTransform(Geom:new({ x = 300, y = 300 })))
      view.highlight = {
        indicator = Geom:new({ x = 50, y = 50, w = 20, h = 20 }),
        temp = {
          [center_page.page] = {
            Geom:new({ x = center_page.x, y = center_page.y, w = 40, h = 20 }),
          },
        },
        lighten_factor = 0.5,
        note_mark = "sidemark",
        temp_drawer = "lighten",
      }
      bb:fill(Blitbuffer.COLOR_WHITE)
      view:drawHighlightIndicator(bb, 0, 0)
      assert.are.equal(Blitbuffer.COLOR_BLACK, bb:getPixel(60, 60))

      bb:fill(Blitbuffer.COLOR_WHITE)
      local screen_rect = view:pageToScreenTransform(
        center_page.page,
        view.highlight.temp[center_page.page][1]
      )
      assert.is_not_nil(screen_rect)
      view:drawTempHighlight(bb, 0, 0)
      assert.are_not.equal(
        Blitbuffer.COLOR_WHITE,
        bb:getPixel(
          screen_rect.x + math.floor(screen_rect.w / 2),
          screen_rect.y + math.floor(screen_rect.h / 2)
        )
      )
      assert.is_nil(view:drawSavedHighlight(bb, 0, 0))
    end)

    it(
      "should draw lighten highlight rects with default and custom colors",
      function()
        local bb = Blitbuffer.new(800, 600)
        finally(function()
          bb:free()
        end)

        local rect = Geom:new({ x = 20, y = 20, w = 100, h = 30 })
        view.highlight = {
          lighten_factor = 0.5,
          note_mark = "underline",
        }

        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(bb, 0, 0, rect, "lighten", nil, false)
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, 30))

        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "lighten",
          Blitbuffer.colorFromName("yellow"),
          false
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, 30))
      end
    )

    it(
      "should draw underscore highlight rects in color8, color32, and nightmode",
      function()
        local bb = Blitbuffer.new(800, 600)
        finally(function()
          bb:free()
        end)

        local rect = Geom:new({ x = 20, y = 20, w = 100, h = 30 })
        view.highlight = {
          lighten_factor = 0.5,
          note_mark = "underline",
        }

        local line_y = rect.y + rect.h - 1
        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(bb, 0, 0, rect, "underscore", nil, true)
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, line_y))

        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "underscore",
          Blitbuffer.COLOR_GRAY_4,
          false
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, line_y))

        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "underscore",
          Blitbuffer.colorFromName("red"),
          false
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, line_y))
      end
    )

    it("should draw strikeout and invert highlight rects", function()
      local bb = Blitbuffer.new(800, 600)
      finally(function()
        bb:free()
      end)

      local rect = Geom:new({ x = 20, y = 20, w = 100, h = 30 })
      view.highlight = {
        lighten_factor = 0.5,
        note_mark = "underline",
      }

      local strike_y = rect.y + math.floor(rect.h / 2) + 3
      bb:fill(Blitbuffer.COLOR_WHITE)
      view:drawHighlightRect(bb, 0, 0, rect, "strikeout", nil, false)
      assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, strike_y))

      bb:fill(Blitbuffer.COLOR_WHITE)
      view:drawHighlightRect(
        bb,
        0,
        0,
        rect,
        "strikeout",
        Blitbuffer.COLOR_BLACK,
        false
      )
      assert.are.equal(Blitbuffer.COLOR_BLACK, bb:getPixel(30, strike_y))

      bb:fill(Blitbuffer.COLOR_WHITE)
      view:drawHighlightRect(
        bb,
        0,
        0,
        rect,
        "strikeout",
        Blitbuffer.colorFromName("blue"),
        false
      )
      assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, strike_y))

      bb:fill(Blitbuffer.COLOR_WHITE)
      view:drawHighlightRect(bb, 0, 0, rect, "invert", nil, false)
      assert.are.equal(Blitbuffer.COLOR_BLACK, bb:getPixel(30, 30))
    end)

    it(
      "should draw highlight rects with sideline and sidemark note marks",
      function()
        local bb = Blitbuffer.new(800, 600)
        finally(function()
          bb:free()
        end)

        local rect = Geom:new({ x = 20, y = 20, w = 100, h = 30 })
        view.highlight = {
          lighten_factor = 0.5,
          note_mark = "sideline",
        }
        view:setupNoteMarkPosition()
        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "lighten",
          Blitbuffer.COLOR_BLACK,
          true
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, 30))

        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "lighten",
          Blitbuffer.colorFromName("green"),
          true
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, 30))

        view.highlight.note_mark = "sidemark"
        view:setupNoteMarkPosition()
        bb:fill(Blitbuffer.COLOR_WHITE)
        view:drawHighlightRect(
          bb,
          0,
          0,
          rect,
          "lighten",
          Blitbuffer.COLOR_BLACK,
          true
        )
        assert.are_not.equal(Blitbuffer.COLOR_WHITE, bb:getPixel(30, 30))
      end
    )

    it("should exercise overlap styles during paintTo", function()
      local bb = Blitbuffer.new(800, 600)
      finally(function()
        bb:free()
      end)

      view.dim_area = Geom:new({ x = 0, y = 0, w = 400, h = 50 })
      view.page_overlap_enable = true
      view.isOverlapAllowed = function()
        return true
      end

      for _, style in ipairs({ "dim", "arrow" }) do
        view.page_overlap_style = style
        view:paintTo(bb, 0, 0)
        assert.are.equal(style, view.page_overlap_style)
      end

      view.page_overlap_style = "line"
      view:paintTo(bb, 0, 0)
      assert.are.equal(Blitbuffer.COLOR_DARK_GRAY, bb:getPixel(10, 50))

      view.page_overlap_style = "dashed_line"
      view:paintTo(bb, 0, 0)
      assert.are.equal(Blitbuffer.COLOR_DARK_GRAY, bb:getPixel(5, 50))
      assert.are_not.equal(Blitbuffer.COLOR_DARK_GRAY, bb:getPixel(16, 50))
    end)

    it("should exercise rotation modes and settings reads", function()
      local old_rot = Screen:getRotationMode()
      local orig_invert_mirror =
        G_reader_settings:read("invert_ui_layout_mirroring")
      finally(function()
        Screen:setRotationMode(old_rot)
        if orig_invert_mirror == nil then
          G_reader_settings:delete("invert_ui_layout_mirroring")
        else
          G_reader_settings:save(
            "invert_ui_layout_mirroring",
            orig_invert_mirror
          )
        end
      end)

      for _, mode in ipairs({
        Screen.DEVICE_ROTATED_CW,
        Screen.DEVICE_ROTATED_180,
        Screen.DEVICE_ROTATED_CCW,
        Screen.DEVICE_ROTATED_UPRIGHT,
      }) do
        view:onSetRotationMode(mode)
        assert.are.equal(mode, Screen:getRotationMode())
      end

      view:onBBoxUpdate(Geom:new({ x = 0, y = 0, w = 100, h = 100 }))
      view:onRestoreDimensions(Screen:getSize())
      assert.are.same(Screen:getSize(), view.dimen)

      local saved = {}
      local deleted = {}
      local conf = require("luasettings"):extend({
        data = {
          gamma = 1.5,
          tile_cache_validity_ts = 123456,
          render_mode = 2,
          kopt_full_screen = 0,
          kopt_page_scroll = 1,
          page_overlap_style = "line",
          kopt_page_gap_height = 10,
          inverse_reading_order = true,
          show_overlap_enable = true,
        },
        save = function(_, key, val)
          saved[key] = val
        end,
        delete = function(_, key)
          deleted[key] = true
        end,
      })
      view:onReadSettings(conf)
      assert.are.equal(1.5, saved["kopt_contrast"])
      assert.is_true(deleted["gamma"])
      assert.are.equal(2, view.render_mode)
      assert.is_false(view.footer_visible)
      assert.is_true(view.page_scroll)
      assert.are.equal("line", view.page_overlap_style)
      assert.is_true(view.inverse_reading_order)
      assert.is_true(view.page_overlap_enable)
      assert.are.equal(Screen:scaleBySize(10), view.page_gap.height)
      assert.is_false(view:shouldInvertBiDiLayoutMirroring())

      G_reader_settings:save("invert_ui_layout_mirroring", true)
      assert.is_true(view:shouldInvertBiDiLayoutMirroring())
    end)

    it("counts Latin runs and CJK characters in rolling page word counts", function()
      local orig_rolling = view.ui.rolling
      local orig_doc = view.document
      finally(function()
        view.ui.rolling = orig_rolling
        view.document = orig_doc
      end)
      view.ui.rolling = true
      view.document = {
        getTextFromPositions = function()
          return { text = "BBC纪录片", pos0 = 0, pos1 = 1 }
        end,
        getScreenBoxesFromPositions = function()
          return { { x = 0 } }
        end,
      }
      local lines_nb, words_nb = view:getCurrentPageLineWordCounts()
      assert.are.equal(1, lines_nb)
      assert.are.equal(4, words_nb)
    end)

    it("supports fractional kopt_page_gap_height settings", function()
      local LuaSettings = require("luasettings")
      local orig_gap = G_reader_settings:read("kopt_page_gap_height")
      finally(function()
        G_reader_settings:save("kopt_page_gap_height", orig_gap)
      end)

      view:onReadSettings(LuaSettings:extend({
        data = { kopt_page_gap_height = 6.5 },
      }))
      assert.are.equal(Screen:scaleBySize(6.5), view.page_gap.height)

      G_reader_settings:save("kopt_page_gap_height", 7.5)
      view:onReadSettings(LuaSettings:extend({ data = {} }))
      assert.are.equal(Screen:scaleBySize(7.5), view.page_gap.height)
    end)

    it(
      "preserves kopt_contrast when legacy gamma is corrupted on migration",
      function()
        local LuaSettings = require("luasettings")
        local conf = LuaSettings:extend({
          data = {
            gamma = "bad",
            kopt_contrast = 1.4,
          },
          flush = function() end,
        })
        view:onReadSettings(conf)
        assert.are.equal(1.4, conf:readFloat("kopt_contrast"))
        assert.is_nil(conf.data["gamma"])
      end
    )
  end)
end)
