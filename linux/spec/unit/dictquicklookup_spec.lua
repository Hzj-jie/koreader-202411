describe("DictQuickLookup", function()
  local DictQuickLookup
  local Blitbuffer
  local UIManager
  local Event
  local Geom
  local Size
  local util
  local Device
  local Screen

  local orig_setDirty
  local orig_show
  local orig_close
  local orig_broadcastEvent
  local orig_scheduleIn
  local orig_scheduleRefresh

  local dummy_ui = {
    wikipedia = {
      getWikiLanguages = function()
        return { "en", "es" }, true
      end,
    },
  }

  setup(function()
    require("commonrequire")
    DictQuickLookup = require("ui/widget/dictquicklookup")
    Blitbuffer = require("ffi/blitbuffer")
    UIManager = require("ui/uimanager")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    Size = require("ui/size")
    util = require("util")
    Device = require("device")
    Screen = Device.screen

    orig_setDirty = UIManager.setDirty
    orig_show = UIManager.show
    orig_close = UIManager.close
    orig_broadcastEvent = UIManager.broadcastEvent
    orig_scheduleIn = UIManager.scheduleIn
    orig_scheduleRefresh = UIManager.scheduleRefresh
  end)

  before_each(function()
    DictQuickLookup.window_list = {}
    DictQuickLookup.rotated_update_wiki_languages_on_close = nil

    -- Safe default stubs for UI management during unit tests
    UIManager.setDirty = function() end
    UIManager.show = function() end
    UIManager.close = function() end
    UIManager.broadcastEvent = function() end
    UIManager.scheduleIn = function(_, delay_or_fn, fn, ...)
      local callback = type(delay_or_fn) == "function" and delay_or_fn or fn
      if callback then
        callback(...)
      end
    end
    UIManager.scheduleRefresh = function() end
  end)

  after_each(function()
    UIManager.setDirty = orig_setDirty
    UIManager.show = orig_show
    UIManager.close = orig_close
    UIManager.broadcastEvent = orig_broadcastEvent
    UIManager.scheduleIn = orig_scheduleIn
    UIManager.scheduleRefresh = orig_scheduleRefresh
  end)

  local function createDummyResults()
    return {
      {
        dict = "Dict 1",
        word = "word1",
        definition = "def 1",
        is_html = false,
        lang = "en",
        ifo_lang = { lang_in = "en", lang_out = "en" },
      },
      {
        dict = "Dict 2",
        word = "word2",
        definition = "def 2",
        is_html = true,
        lang = "en",
        ifo_lang = { lang_in = "en", lang_out = "en" },
      },
    }
  end

  describe("getWikiSaveEpubDefaultDir", function()
    it("should handle home_dir with and without trailing slash", function()
      local old_home = G_named_settings.home_dir
      G_named_settings.home_dir = function()
        return "/home/user/"
      end
      assert.are.equal(
        "/home/user/Wikipedia",
        DictQuickLookup.getWikiSaveEpubDefaultDir()
      )

      G_named_settings.home_dir = function()
        return "/home/user"
      end
      assert.are.equal(
        "/home/user/Wikipedia",
        DictQuickLookup.getWikiSaveEpubDefaultDir()
      )

      G_named_settings.home_dir = old_home
    end)
  end)

  describe("isDocless and canSearch", function()
    it("should check isDocless", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      assert.is_true(lookup:isDocless())

      lookup.ui = { highlight = {} }
      assert.is_false(lookup:isDocless())
    end)

    it("should check canSearch for non-wiki variant", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        is_wiki = false,
      })
      -- docless -> false
      assert.is_false(lookup:canSearch())

      lookup.ui = { highlight = {} }
      lookup.highlight = nil
      assert.is_false(lookup:canSearch())

      lookup.highlight = {}
      assert.is_true(lookup:canSearch())
    end)

    it("should check canSearch for wiki variant", function()
      local single_lang_ui = {
        wikipedia = {
          getWikiLanguages = function()
            return { "en" }, false
          end,
        },
      }
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        is_wiki = true,
        ui = single_lang_ui,
      })
      assert.is_false(lookup:canSearch())

      lookup.wiki_languages = { "en", "es" }
      assert.is_true(lookup:canSearch())
    end)
  end)

  describe("Dictionary navigation", function()
    it("should accurately report prev and next dict availability", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      assert.are.equal(1, lookup.dict_index)
      assert.is_false(lookup:isPrevDictAvaiable())
      assert.is_true(lookup:isNextDictAvaiable())

      lookup:onChangeToNextDict()
      assert.are.equal(2, lookup.dict_index)
      assert.is_true(lookup:isPrevDictAvaiable())
      assert.is_false(lookup:isNextDictAvaiable())

      -- Wrap around next
      lookup:onChangeToNextDict()
      assert.are.equal(1, lookup.dict_index)

      -- Wrap around prev
      lookup:onChangeToPrevDict()
      assert.are.equal(2, lookup.dict_index)

      -- Jump to first / last
      lookup:changeToFirstDict()
      assert.are.equal(1, lookup.dict_index)

      lookup:changeToLastDict()
      assert.are.equal(2, lookup.dict_index)
    end)

    it("should handle single result navigation", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = { createDummyResults()[1] },
      })
      assert.is_false(lookup:isPrevDictAvaiable())
      assert.is_false(lookup:isNextDictAvaiable())

      lookup:onChangeToNextDict()
      assert.are.equal(1, lookup.dict_index)

      lookup:onChangeToPrevDict()
      assert.are.equal(1, lookup.dict_index)
    end)
  end)

  describe("changeDictionary and display properties", function()
    it("should format displaydictname with preferred dictionaries", function()
      local results = createDummyResults()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = results,
        preferred_dictionaries = { "Dict 2", "Dict 1" },
      })

      -- Index 1 (Dict 1) is preferred dict #2 -> ❷ symbol
      assert.truthy(lookup.displaydictname:find("Dict 1"))

      -- Change to Dict 2 (preferred dict #1 -> ❶ symbol)
      lookup:changeDictionary(2)
      assert.truthy(lookup.displaydictname:find("Dict 2"))
    end)

    it("should add query suffix for 1st result", function()
      local results = createDummyResults()
      local lookup = DictQuickLookup:new({
        word = "queried_word",
        results = results,
      })

      -- Text result 1 should contain query suffix
      assert.truthy(lookup.definition:find("queried_word"))

      -- Switch to HTML result 2
      lookup:changeDictionary(2)
      assert.are.equal("def 2", lookup.definition)
    end)
  end)

  describe("HTML CSS generation", function()
    it("should generate html dictionary css", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        css = "p { color: red; }",
      })

      local css = lookup:getHtmlDictionaryCss()
      assert.is_string(css)
      assert.is_true(#css > 0)
    end)
  end)

  describe("ReadPrev / ReadNext / MenuKeyPress result handlers", function()
    it("should handle onReadNextResult and onReadPrevResult", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      assert.is_true(lookup:onReadNextResult())
      assert.are.equal(2, lookup.dict_index)

      assert.is_true(lookup:onReadPrevResult())
      assert.are.equal(1, lookup.dict_index)
    end)

    it("should handle onMenuKeyPress", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      local called = false
      lookup.dict_title.left_icon_tap_callback = function()
        called = true
        return true
      end

      assert.is_true(lookup:onMenuKeyPress())
      assert.is_true(called)
    end)
  end)

  describe("Lifecycle events (onShow, onClose, onExit, onHoldClose)", function()
    it("should set dirty on onShow and onClose without manual dict_frame closures", function()
      local dirty_calls = {}
      UIManager.setDirty = function(_, widget, mode, region)
        table.insert(dirty_calls, { widget = widget, mode = mode, region = region })
      end

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      finally(function()
        UIManager._window_stack = {}
      end)

      table.insert(UIManager._window_stack, { x = 0, y = 0, widget = lookup })
      assert.is_true(lookup:onShow())
      assert.are.equal(1, #dirty_calls)
      assert.are.equal(lookup, dirty_calls[1].widget)
      assert.are.equal("function", type(dirty_calls[1].mode))
      local show_mode, show_region = dirty_calls[1].mode()
      assert.are.equal("flashui", show_mode)
      assert.is_nil(show_region)
      assert.is_nil(dirty_calls[1].region)

      lookup:changeDictionary(2)
      assert.are.equal(3, #dirty_calls)
      assert.are.equal(lookup.dict_title, dirty_calls[2].widget)
      assert.are.equal("ui", dirty_calls[2].mode)
      assert.is_nil(dirty_calls[2].region)
      assert.are.equal(lookup, dirty_calls[3].widget)
      assert.are.equal("partial", dirty_calls[3].mode)
      assert.is_nil(dirty_calls[3].region)

      UIManager._window_stack = {}
      lookup:onClose()
      assert.are.equal(0, #DictQuickLookup.window_list)
      assert.are.equal(4, #dirty_calls)
      assert.is_nil(dirty_calls[4].widget)
      assert.are.equal("flashui", dirty_calls[4].mode)
      assert.is_nil(dirty_calls[4].region)
    end)

    it("should cleanup image blitbuffers on onClose", function()
      local free_called = false
      local dummy_bb = setmetatable({
        free = function()
          free_called = true
        end,
        getType = function()
          return "bb"
        end,
        getWidth = function()
          return 10
        end,
        getHeight = function()
          return 10
        end,
        getInverse = function(s)
          return s
        end,
      }, {
        __index = function()
          return function() end
        end,
      })
      local results = createDummyResults()
      results[1].images = { { bb = dummy_bb, width = 10, height = 10 } }

      local lookup = DictQuickLookup:new({
        word = "test",
        results = results,
      })

      lookup:onClose()
      assert.is_true(free_called)
    end)

    it("should close window and broadcast wiki languages on onExit", function()
      local close_called = false
      local broadcast_called = false
      UIManager.close = function(_, widget)
        close_called = true
        if widget and widget.onClose then
          widget:onClose()
        end
      end
      UIManager.broadcastEvent = function()
        broadcast_called = true
      end

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        is_wiki = true,
        ui = dummy_ui,
        update_wiki_languages_on_close = true,
        wiki_languages = { "en", "fr" },
      })

      lookup:onExit()
      assert.is_true(close_called)
      assert.is_true(broadcast_called)
    end)

    it("should handle save_highlight and highlight clear on onExit", function()
      local save_called = false
      local clear_called = false
      local mock_highlight = {
        saveHighlight = function()
          save_called = true
        end,
        clear = function()
          clear_called = true
        end,
        getClearId = function()
          return 1
        end,
      }

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        highlight = mock_highlight,
        save_highlight = true,
      })

      lookup:onExit()
      assert.is_true(save_called)
      assert.is_true(clear_called)
    end)

    it("should close all windows on onHoldClose", function()
      local closed_count = 0
      UIManager.close = function(_, widget)
        closed_count = closed_count + 1
        if widget and widget.onClose then
          widget:onClose()
        end
      end

      local _lookup1 = DictQuickLookup:new({
        word = "test1",
        results = createDummyResults(),
      })
      local lookup2 = DictQuickLookup:new({
        word = "test2",
        results = createDummyResults(),
      })

      assert.are.equal(2, #DictQuickLookup.window_list)

      lookup2:onHoldClose()
      assert.are.equal(0, #DictQuickLookup.window_list)
      assert.are.equal(2, closed_count)
    end)
  end)

  describe("lookupWikipedia", function()
    it("should broadcast LookupWikipedia event with parameters", function()
      local broadcast_called = false
      UIManager.broadcastEvent = function(_, ev)
        if ev and ev.handler == "onLookupWikipedia" then
          broadcast_called = true
        end
      end

      local lookup = DictQuickLookup:new({
        word = "original_word",
        results = createDummyResults(),
        is_wiki = true,
        ui = dummy_ui,
        lang = "en",
      })

      lookup:lookupWikipedia(false)
      assert.is_true(broadcast_called)
    end)
  end)

  describe("onLookupInputWord", function()
    it("should create input dialog and invoke callbacks", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      lookup:onLookupInputWord("hint_word")
      assert.truthy(lookup.input_dialog)
    end)
  end)

  describe("Button actions", function()
    it("should handle highlight button toggle", function()
      local mock_highlight = {
        saveHighlight = function() end,
        clear = function() end,
        getClearId = function()
          return 1
        end,
      }

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        highlight = mock_highlight,
        ui = { highlight = mock_highlight },
      })

      local hl_btn = lookup.button_table:getButtonById("highlight")
      assert.truthy(hl_btn)
      assert.is_false(lookup.save_highlight or false)

      hl_btn:callback()
      assert.is_true(lookup.save_highlight)
    end)

    it(
      "should build wiki fullpage layout with Save and Close buttons",
      function()
        local results = createDummyResults()
        results[1].is_wiki_fullpage = true

        local lookup = DictQuickLookup:new({
          word = "test",
          results = results,
          is_wiki = true,
          ui = dummy_ui,
          is_wiki_fullpage = true,
        })

        local save_btn = lookup.button_table:getButtonById("save")
        assert.truthy(save_btn)

        local close_btn = lookup.button_table:getButtonById("close")
        assert.truthy(close_btn)
      end
    )

    it("should build link button when selected_link is present", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        selected_link = { link = "http://example.com" },
      })

      local link_btn = lookup.button_table:getButtonById("link")
      assert.truthy(link_btn)
    end)
  end)

  describe("Menus", function()
    it("should open results menu on onShowResultsMenu", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      assert.is_true(lookup:onShowResultsMenu())
      assert.are.equal(1, util.tableSize(lookup.menu_opened))
    end)

    it("should open alternative results menu on showResultsAltMenu", function()
      local results = createDummyResults()
      table.insert(results, {
        dict = "Dict 1",
        word = "word1_alt",
        definition = "def 1 alt",
        is_html = false,
      })

      local lookup = DictQuickLookup:new({
        word = "test",
        results = results,
      })

      lookup:showResultsAltMenu()
      assert.are.equal(1, util.tableSize(lookup.menu_opened))
    end)

    it(
      "closes alt results menu before opening multi-result word submenu",
      function()
        local Blitbuffer = require("ffi/blitbuffer")
        local Screen = require("device").screen
        local logger = require("logger")

        UIManager.show = orig_show
        UIManager.close = orig_close
        UIManager.setDirty = orig_setDirty

        local results = createDummyResults()
        table.insert(results, {
          dict = "Dict 1",
          word = "word1_alt",
          definition = "def 1 alt",
          is_html = false,
          lang = "en",
          ifo_lang = { lang_in = "en", lang_out = "en" },
        })

        local lookup = DictQuickLookup:new({
          word = "test",
          results = results,
        })
        local warn_spy = spy.on(logger, "warn")
        local alt_menu, sub_menu
        finally(function()
          if sub_menu then
            UIManager:closeIfShown(sub_menu)
          end
          if alt_menu then
            UIManager:closeIfShown(alt_menu)
          end
          UIManager:closeIfShown(lookup)
          warn_spy:revert()
        end)

        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        UIManager:show(lookup)
        lookup:paintTo(bb, 0, 0)

        lookup:showResultsAltMenu()
        alt_menu = UIManager:getTopmostVisibleWidget()
        assert.is_table(alt_menu)
        assert.are_not.equal(lookup, alt_menu)
        assert.is_true(lookup.menu_opened[alt_menu])
        alt_menu:paintTo(bb, 0, 0)

        local right_btn = alt_menu:getButtonById("button1")
        assert.is_table(right_btn)
        right_btn.callback()

        assert.is_false(UIManager:isWindowWidget(alt_menu))
        assert.is_nil(lookup.menu_opened[alt_menu])
        sub_menu = UIManager:getTopmostVisibleWidget()
        assert.is_table(sub_menu)
        assert.are_not.equal(alt_menu, sub_menu)
        assert.are_not.equal(lookup, sub_menu)
        assert.is_true(lookup.menu_opened[sub_menu])
        sub_menu:paintTo(bb, 0, 0)

        sub_menu.buttons[2][1].callback()
        assert.is_false(UIManager:isWindowWidget(sub_menu))
        assert.is_nil(lookup.menu_opened[sub_menu])
        assert.are.equal(3, lookup.dict_index)

        for _, call in ipairs(warn_spy.calls) do
          for _, arg in ipairs(call.vals) do
            if type(arg) == "string" then
              assert.is_nil(arg:find("has been closed already", 1, true))
            end
          end
        end
      end
    )

    it("should open wiki results menu on showWikiResultsMenu", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        is_wiki = true,
        ui = dummy_ui,
      })

      lookup:showWikiResultsMenu()
      assert.are.equal(1, util.tableSize(lookup.menu_opened))
      assert.are.same({ 10, 5 }, next(lookup.menu_opened).rows_per_page)
    end)
  end)

  describe("Gesture handlers", function()
    it("should handle onTap outside, title, and definition", function()
      local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      finally(function()
        bb:free()
      end)

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      lookup:paintTo(bb, 0, 0)
      assert.are.same(lookup[1]:getSize(), lookup:getSize())
      assert.are.same(lookup.movable:getMovedDimen(), lookup:dirtyRegion())

      -- Tap outside window frame
      local outside_ev = { pos = Geom:new({ x = -10, y = -10, w = 1, h = 1 }) }
      assert.is_true(lookup:onTap(nil, outside_ev))

      -- Tap inside title
      local title_ev = { pos = lookup.dict_title.dimen:copy() }
      assert.is_true(lookup:onTap(nil, title_ev))

      -- Tap inside definition widget
      local def_ev = { pos = lookup.definition_widget.dimen:copy() }
      assert.is_true(lookup:onTap(nil, def_ev))
    end)

    it("should handle onSwipe in definition widget", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      local def_dimen = lookup.definition_widget.dimen

      -- Swipe west -> next dict
      local swipe_west = { pos = def_dimen:copy(), direction = "west" }
      assert.is_true(lookup:onSwipe(nil, swipe_west))
      assert.are.equal(2, lookup.dict_index)

      -- Swipe east -> prev dict
      local swipe_east = { pos = def_dimen:copy(), direction = "east" }
      assert.is_true(lookup:onSwipe(nil, swipe_east))
      assert.are.equal(1, lookup.dict_index)

      -- Swipe north -> broadcast FullRefresh
      local broadcasted = {}
      UIManager.broadcastEvent = function(_self, ev)
        table.insert(broadcasted, ev)
      end
      assert.is_nil(lookup.refresh_callback)
      local swipe_north = { pos = def_dimen:copy(), direction = "north" }
      assert.is_false(lookup:onSwipe(nil, swipe_north))
      assert.are.same({ "FullRefresh" }, broadcasted)
    end)

    it(
      "should handle forwarding text hold, touch, and mousewheel events",
      function()
        local lookup = DictQuickLookup:new({
          word = "test",
          results = createDummyResults(),
        })

        local ev = { pos = Geom:new({ x = 0, y = 0, w = 1, h = 1 }) }
        lookup:onHoldStartText(nil, ev)
        lookup:onHoldPanText(nil, ev)
        lookup:onHoldReleaseText(nil, ev)
        lookup:onForwardingTouch(nil, ev)
        lookup:onForwardingPan(nil, ev)

        -- Mousewheel scrolling forward / backward
        local mw_down = { from_mousewheel = true, relative = { y = -1 } }
        assert.is_true(lookup:onForwardingPanRelease(nil, mw_down))

        local mw_up = { from_mousewheel = true, relative = { y = 1 } }
        assert.is_true(lookup:onForwardingPanRelease(nil, mw_up))
      end
    )

    it("should adjust window position based on word_boxes", function()
      local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
      local margin_top = Size.margin.default
      local pad = Size.padding.small
      local bb = Blitbuffer.new(screen_w, screen_h)
      finally(function()
        bb:free()
      end)

      -- Centered (no word_boxes): offset stays 0 and still hold toggles alpha
      local centered = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      centered:paintTo(bb, 0, 0)
      local centered_h = centered.dict_frame:getSize().h
      local avail_h = screen_h - 2 * margin_top
      assert.are.equal(
        margin_top + math.floor((avail_h - centered_h) / 2),
        centered.dict_frame.dimen.y
      )
      assert.are.equal(0, centered.movable._moved_offset_y)
      centered.movable:_moveBy()
      assert.are.equal(0.6, centered.movable.alpha)
      assert.are.equal(0, centered.movable._moved_offset_y)

      -- Large window (is_wiki_fullpage) starts at margin_top with offset 0
      local footer_h = 50
      local ui_with_footer = {
        wikipedia = dummy_ui.wikipedia,
        view = {
          footer_visible = true,
          footer = {
            getHeight = function()
              return footer_h
            end,
          },
        },
      }
      local large_results = createDummyResults()
      large_results[1].is_wiki_fullpage = true
      local large = DictQuickLookup:new({
        word = "test",
        results = large_results,
        is_wiki = true,
        is_wiki_fullpage = true,
        word_boxes = { Geom:new({ x = 20, y = 200, w = 80, h = 25 }) },
        ui = ui_with_footer,
      })
      large:paintTo(bb, 0, 0)
      assert.is_nil(large.movable.anchor)
      assert.are.equal(
        math.floor((screen_h - footer_h - large.dict_frame:getSize().h) / 2),
        large.dict_frame.dimen.y
      )
      assert.are.equal(0, large.movable._moved_offset_y)

      -- Word near top: always moves right below word (not centered) and keeps parent x
      local top_box = Geom:new({ x = 20, y = 40, w = 80, h = 25 })
      local below = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        word_boxes = { top_box },
      })
      below:paintTo(bb, 0, 0)
      assert.are.equal(
        math.floor((screen_w - below.dict_frame:getSize().w) / 2),
        below.dict_frame.dimen.x
      )
      assert.are.equal(top_box.y + top_box.h + pad, below.dict_frame.dimen.y)

      -- Word near bottom with visible footer: flips above word (not over footer)
      local bottom_box =
        Geom:new({ x = 20, y = screen_h - footer_h - 120, w = 80, h = 25 })
      local above = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        word_boxes = { bottom_box },
        ui = ui_with_footer,
      })
      above:paintTo(bb, 0, 0)
      assert.are.equal(
        bottom_box.y - pad - above.dict_frame:getSize().h,
        above.dict_frame.dimen.y
      )

      -- Tall selection fitting neither above nor below: picks side with more room inside bounds
      local fallback_bottom = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        word_boxes = {
          Geom:new({
            x = 20,
            y = margin_top + 10,
            w = 80,
            h = screen_h - margin_top - 140,
          }),
        },
      })
      fallback_bottom:paintTo(bb, 0, 0)
      assert.are.equal(
        screen_h - margin_top - fallback_bottom.dict_frame:getSize().h,
        fallback_bottom.dict_frame.dimen.y
      )

      local fallback_top = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        word_boxes = {
          Geom:new({
            x = 20,
            y = 140,
            w = 80,
            h = screen_h - margin_top - 150,
          }),
        },
      })
      fallback_top:paintTo(bb, 0, 0)
      assert.are.equal(margin_top, fallback_top.dict_frame.dimen.y)
    end)

    it("should be modal by default", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })
      assert.is_true(lookup.modal)
    end)

    it(
      "should be placed above modal widgets in the UIManager window stack",
      function()
        local Widget = require("ui/widget/widget")
        local mock_modal = Widget:new({
          modal = true,
          dimen = Geom:new({ w = 100, h = 100 }),
        })
        local lookup = DictQuickLookup:new({
          word = "test",
          results = createDummyResults(),
        })

        -- Restore orig_show and orig_close temporarily for stack test
        UIManager.show = orig_show
        UIManager.close = orig_close

        UIManager:show(mock_modal)
        UIManager:show(lookup)

        local modal_idx, lookup_idx
        for idx, win in ipairs(UIManager._window_stack) do
          if win.widget == mock_modal then
            modal_idx = idx
          elseif win.widget == lookup then
            lookup_idx = idx
          end
        end

        UIManager:close(lookup)
        UIManager:close(mock_modal)

        assert.is_not_nil(modal_idx, "mock_modal should be in the window stack")
        assert.is_not_nil(
          lookup_idx,
          "DictQuickLookup should be in the window stack"
        )
        assert.is_true(
          lookup_idx > modal_idx,
          "DictQuickLookup should be above mock_modal in the stack"
        )
      end
    )

    it(
      "handles saveWikipediaArticle and save button callback workflows",
      function()
        local results = {
          {
            dict = "Wikipedia",
            word = "WikiTopic",
            definition = "Wiki content",
            is_html = true,
            is_wiki_fullpage = true,
            lang = "en",
          },
        }
        local mock_ui = {
          wikipedia = {
            getWikiLanguages = function()
              return { "en", "es" }, true
            end,
          },
          highlight = {
            highlight_dialog = {},
            onExit = function() end,
          },
          onExit = function() end,
        }

        local Wikipedia = require("ui/wikipedia")
        local ReaderUI = require("apps/reader/readerui")
        local orig_createEpub = Wikipedia.createEpubWithUI
        local orig_showReader = ReaderUI.showReader
        local orig_show = UIManager.show
        local old_save_in_book =
          G_reader_settings:read("wikipedia_save_in_book_dir")
        local old_last_file = G_reader_settings:read("lastfile")
        local tmp_base = os.tmpname()
        os.remove(tmp_base)
        local tmp_books_dir = tmp_base .. "_books"
        finally(function()
          Wikipedia.createEpubWithUI = orig_createEpub
          ReaderUI.showReader = orig_showReader
          UIManager.show = orig_show
          if old_save_in_book == nil then
            G_reader_settings:delete("wikipedia_save_in_book_dir")
          else
            G_reader_settings:save(
              "wikipedia_save_in_book_dir",
              old_save_in_book
            )
          end
          if old_last_file == nil then
            G_reader_settings:delete("lastfile")
          else
            G_reader_settings:save("lastfile", old_last_file)
          end
          require("ffi/util").purgeDir(tmp_books_dir)
        end)

        G_reader_settings:save("wikipedia_save_in_book_dir", true)
        G_reader_settings:save("lastfile", tmp_books_dir .. "/test_book.epub")

        local lookup = DictQuickLookup:new({
          word = "WikiTopic",
          lookupword = "WikiTopic",
          results = results,
          is_wiki = true,
          is_wiki_fullpage = true,
          ui = mock_ui,
          lang = "en",
        })

        local save_btn = lookup.button_table:getButtonById("save")
        assert.truthy(save_btn)

        local epub_created_path = nil
        local epub_shown_path = nil
        local shown_confirm = nil

        UIManager.show = function(_, w)
          shown_confirm = w
        end

        Wikipedia.createEpubWithUI = function(_, path, word, lang, callback)
          epub_created_path = path
          -- Test success branch
          callback(true)
        end

        ReaderUI.showReader = function(_, path)
          epub_shown_path = path
        end

        -- Trigger save button callback (shows initial ConfirmBox)
        save_btn:callback()
        assert.truthy(shown_confirm)
        assert.truthy(shown_confirm.ok_callback)

        -- Confirm saving -> triggers Wikipedia:createEpubWithUI
        shown_confirm.ok_callback()
        assert.are.equal(
          tmp_books_dir .. "/WikiTopic.EN.epub",
          epub_created_path
        )
        assert.truthy(shown_confirm.ok_callback)
        shown_confirm.ok_callback()
        assert.are.equal(epub_created_path, epub_shown_path)

        -- Test failed branch of createEpubWithUI
        Wikipedia.createEpubWithUI = function(_, path, word, lang, callback)
          callback(false)
        end
        save_btn:callback()
        shown_confirm.ok_callback()
      end
    )

    it(
      "handles search and rotate buttons in wiki and non-wiki modes",
      function()
        local results = createDummyResults()
        local wiki_lookup = DictQuickLookup:new({
          word = "test",
          results = results,
          is_wiki = true,
          ui = dummy_ui,
          wiki_languages = { "en", "es" },
          update_wiki_languages_on_close = true,
        })

        local search_btn = wiki_lookup.button_table:getButtonById("search")
        assert.truthy(search_btn)
        assert.is_true(search_btn.enabled)

        -- Wiki mode search callback rotates languages
        search_btn:callback()
        assert.is_true(DictQuickLookup.rotated_update_wiki_languages_on_close)

        -- Non-wiki mode search callback broadcasts HighlightSearch
        local highlight_searched = false
        UIManager.broadcastEvent = function(_, ev)
          if ev and ev.handler == "onHighlightSearch" then
            highlight_searched = true
          end
        end

        local dict_lookup = DictQuickLookup:new({
          word = "test",
          results = results,
          is_wiki = false,
          ui = { highlight = {} },
          highlight = {},
        })

        local dict_search_btn = dict_lookup.button_table:getButtonById("search")
        assert.truthy(dict_search_btn)
        dict_search_btn:callback()
        assert.is_true(highlight_searched)
      end
    )

    it("handles HTML dictionary link tap callbacks", function()
      local link_tapped_dict = nil
      local link_tapped_url = nil
      local results = {
        {
          dict = "HtmlDict",
          word = "link_word",
          definition = "<a href='dict://lookup'>link</a>",
          is_html = true,
        },
      }

      local lookup = DictQuickLookup:new({
        word = "link_word",
        results = results,
        is_html = true,
        html_dictionary_link_tapped_callback = function(dict, link)
          link_tapped_dict = dict
          link_tapped_url = link
        end,
      })

      assert.truthy(lookup.shw_widget)
      if lookup.shw_widget.html_link_tapped_callback then
        lookup.shw_widget.html_link_tapped_callback("dict://lookup")
        assert.are.equal("HtmlDict", link_tapped_dict)
        assert.are.equal("dict://lookup", link_tapped_url)
      end
    end)

    it(
      "handles switching definition widgets between Text and HTML and alpha reset",
      function()
        local results = {
          {
            dict = "TextDict",
            word = "word1",
            definition = "Plain text def",
            is_html = false,
          },
          {
            dict = "HtmlDict",
            word = "word2",
            definition = "<p>HTML def</p>",
            is_html = true,
          },
        }

        local lookup = DictQuickLookup:new({
          word = "word1",
          results = results,
        })

        assert.truthy(lookup.stw_widget)
        assert.is_nil(lookup.shw_widget)

        -- Set alpha to simulate translucency
        lookup.movable.alpha = 0.5

        -- Switch to HTML (index 2)
        lookup:changeDictionary(2)
        assert.truthy(lookup.shw_widget)
        assert.is_nil(lookup.stw_widget)
        assert.is_nil(lookup.movable.alpha)

        -- Switch back to Text (index 1)
        lookup:changeDictionary(1)
        assert.truthy(lookup.stw_widget)
        assert.is_nil(lookup.shw_widget)
      end
    )

    it(
      "handles menu item click and hold callbacks across all menu variants",
      function()
        local results = {
          {
            dict = "Dict 1",
            word = "apple",
            definition = "A fruit",
            is_html = false,
          },
          {
            dict = "Dict 1",
            word = "apricot",
            definition = "Another fruit",
            is_html = false,
          },
          {
            dict = "Dict 2",
            word = "banana",
            definition = "Yellow fruit",
            is_html = false,
          },
        }

        local lookup = DictQuickLookup:new({
          word = "fruit",
          results = results,
        })

        -- 1. onShowResultsMenu
        lookup:onShowResultsMenu()
        local menu1 = next(lookup.menu_opened)
        assert.truthy(menu1)
        assert.truthy(menu1.buttons)
        local hold_broadcast = nil
        UIManager.broadcastEvent = function(_, ev)
          hold_broadcast = ev
        end
        menu1.buttons[1][1].hold_callback()
        assert.truthy(hold_broadcast)
        -- Execute word callback (closes menu1)
        menu1.buttons[1][1].callback()
        assert.are.equal(1, lookup.dict_index)

        -- Re-open menu1 for dict callback
        lookup:onShowResultsMenu()
        menu1 = next(lookup.menu_opened)
        menu1.buttons[2][2].callback()
        assert.are.equal(2, lookup.dict_index)

        -- 2. showResultsAltMenu
        lookup:showResultsAltMenu()
        local alt_menu = next(lookup.menu_opened)
        assert.truthy(alt_menu)
        -- Dict 1 has 2 results, Dict 2 has 1 result
        alt_menu.buttons[1][1].callback() -- Dict 1 label (closes alt_menu)
        assert.are.equal(1, lookup.dict_index)

        -- Re-open for right button of Dict 1 (multi-result -> opens subdialog)
        lookup:showResultsAltMenu()
        alt_menu = next(lookup.menu_opened)
        alt_menu.buttons[1][2].callback()
        local sub_menu = nil
        for m in pairs(lookup.menu_opened) do
          if m ~= alt_menu then
            sub_menu = m
            break
          end
        end
        assert.truthy(sub_menu)
        -- Submenu callbacks (closes sub_menu)
        sub_menu.buttons[2][1].callback()
        assert.are.equal(2, lookup.dict_index)

        -- Close any leftover alt_menu if still open
        for m in pairs(lookup.menu_opened) do
          lookup.menu_opened[m] = nil
          UIManager:close(m)
        end

        -- Re-open for right button of Dict 2 (single result -> direct switch if not truncated)
        lookup:showResultsAltMenu()
        alt_menu = next(lookup.menu_opened)
        alt_menu.buttons[2][2].callback()
        assert.are.equal(3, lookup.dict_index)

        -- 3. showWikiResultsMenu
        local wiki_lookup = DictQuickLookup:new({
          word = "wiki_word",
          results = results,
          is_wiki = true,
          ui = dummy_ui,
        })
        wiki_lookup:showWikiResultsMenu()
        local wiki_menu = next(wiki_lookup.menu_opened)
        assert.truthy(wiki_menu)
        wiki_menu.buttons[1][1].hold_callback()
        wiki_menu.buttons[1][1].callback()
        assert.are.equal(1, wiki_lookup.dict_index)
      end
    )

    it("handles onLookupInputWord and dialog actions", function()
      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      -- Mock translation and broadcast
      local Translator = require("ui/translator")
      local orig_showTranslation = Translator.showTranslation
      local trans_text = nil
      Translator.showTranslation = function(_, text)
        trans_text = text
      end

      local broadcast_ev = nil
      UIManager.broadcastEvent = function(_, ev)
        broadcast_ev = ev
      end

      -- Translate button (row 1, button 1)
      lookup:onLookupInputWord("hint")
      assert.truthy(lookup.input_dialog)
      lookup.input_dialog.getInputText = function()
        return "searched_text"
      end
      local btn_translate = lookup.input_dialog.buttons[1][1]
      btn_translate.callback()
      assert.are.equal("searched_text", trans_text)

      -- Search Wikipedia button (row 1, button 2)
      lookup:onLookupInputWord("hint")
      lookup.input_dialog.getInputText = function()
        return "searched_text"
      end
      local btn_wiki = lookup.input_dialog.buttons[1][2]
      btn_wiki.callback()
      assert.truthy(broadcast_ev)

      -- Search dictionary button (row 2, button 2)
      broadcast_ev = nil
      lookup:onLookupInputWord("hint")
      lookup.input_dialog.getInputText = function()
        return "searched_text"
      end
      local btn_dict = lookup.input_dialog.buttons[2][2]
      btn_dict.callback()
      assert.truthy(broadcast_ev)

      -- Cancel button (row 2, button 1)
      lookup:onLookupInputWord("hint")
      local btn_cancel = lookup.input_dialog.buttons[2][1]
      btn_cancel.callback()

      Translator.showTranslation = orig_showTranslation
    end)

    it("handles HoldReleaseText gesture callback logic", function()
      local broadcast_ev = nil
      UIManager.broadcastEvent = function(_, ev)
        broadcast_ev = ev
      end

      local time = require("ui/time")
      local lookup = DictQuickLookup:new({
        word = "text_to_hold",
        results = createDummyResults(),
        is_wiki = false,
      })

      local hold_release_args = lookup.ges_events.HoldReleaseText.args

      -- Short hold in dict mode -> LookupWord
      hold_release_args("selected_word", time.s(1))
      assert.truthy(broadcast_ev)
      assert.are.equal("onLookupWord", broadcast_ev.handler)

      -- Long hold (>= 3s) in dict mode -> switches domain to Wikipedia
      broadcast_ev = nil
      hold_release_args("selected_word", time.s(3))
      assert.truthy(broadcast_ev)
      assert.are.equal("onLookupWikipedia", broadcast_ev.handler)
    end)

    it("handles preferred dictionaries with index > 20", function()
      local preferred = {}
      for i = 1, 25 do
        table.insert(preferred, "Dict " .. i)
      end

      local results = {
        {
          dict = "Dict 22",
          word = "word22",
          definition = "def 22",
          is_html = false,
        },
      }

      local lookup = DictQuickLookup:new({
        word = "word22",
        results = results,
        preferred_dictionaries = preferred,
      })

      assert.truthy(lookup.displaydictname:find("Dict 22"))
    end)

    it("handles DPad device button layout integration", function()
      local orig_hasDPad = Device.hasDPad
      Device.hasDPad = function()
        return true
      end

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      assert.truthy(lookup.button_table.layout)
      Device.hasDPad = orig_hasDPad
    end)

    it("handles mirrored UI layout button strings and swipes", function()
      local BD = require("ui/bidi")
      local orig_mirrored = BD.mirroredUILayout
      BD.mirroredUILayout = function()
        return true
      end

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
      })

      assert.truthy(lookup.button_table)
      BD.mirroredUILayout = orig_mirrored
    end)

    it("handles selected_link with string target", function()
      local navigated_link = nil
      local mock_ui = {
        link = {
          onGotoLink = function(_, link)
            navigated_link = link
          end,
        },
      }

      local lookup = DictQuickLookup:new({
        word = "test",
        results = createDummyResults(),
        selected_link = "http://koreader.rocks",
        ui = mock_ui,
      })

      local link_btn = lookup.button_table:getButtonById("link")
      assert.truthy(link_btn)
      link_btn:callback()
      assert.are.equal("http://koreader.rocks", navigated_link)
    end)

    it(
      "omits Wikipedia and Translate buttons when Device:hasNetwork() is false",
      function()
        local gettext = require("gettext")
        local orig_has_network = Device.hasNetwork
        local orig_broadcast = UIManager.broadcastEvent
        finally(function()
          Device.hasNetwork = orig_has_network
          UIManager.broadcastEvent = orig_broadcast
        end)

        Device.hasNetwork = function()
          return false
        end

        local lookup = DictQuickLookup:new({
          word = "test",
          results = createDummyResults(),
          highlight = {
            saveHighlight = function() end,
            clear = function() end,
            getClearId = function()
              return 1
            end,
          },
          ui = { highlight = {} },
        })

        assert.is_nil(lookup.button_table:getButtonById("wikipedia"))
        assert.is_not_nil(lookup.button_table:getButtonById("search"))
        assert.is_not_nil(lookup.button_table:getButtonById("close"))
        assert.are.equal(2, #lookup.button_table.buttons)
        assert.are.equal(2, #lookup.button_table.buttons[2])
        assert.are.equal("search", lookup.button_table.buttons[2][1].id)
        assert.are.equal("close", lookup.button_table.buttons[2][2].id)

        local broadcast_ev
        UIManager.broadcastEvent = function(_, ev)
          broadcast_ev = ev
        end

        lookup:onLookupInputWord("hint")
        assert.truthy(lookup.input_dialog)
        assert.are.equal(1, #lookup.input_dialog.buttons)
        assert.are.equal(2, #lookup.input_dialog.buttons[1])
        assert.are.equal(
          gettext("Cancel"),
          lookup.input_dialog.buttons[1][1].text
        )
        assert.are.equal(
          gettext("Search dictionary"),
          lookup.input_dialog.buttons[1][2].text
        )

        lookup.input_dialog.getInputText = function()
          return "offline_word"
        end
        lookup.input_dialog.buttons[1][2].callback()
        assert.truthy(broadcast_ev)
        assert.are.equal("onLookupWord", broadcast_ev.handler)
      end
    )
  end)
end)
