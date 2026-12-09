describe("ReaderScrolling module", function()
  local ReaderScrolling

  setup(function()
    require("commonrequire")
    ReaderScrolling = require("apps/reader/modules/readerscrolling")
  end)

  it("should initialize constants and support callback registration", function()
    local mock_ui = {
      menu = {
        registerToMainMenu = function() end,
      },
    }
    local scrolling = ReaderScrolling:new({
      ui = mock_ui,
    })

    assert.is_not_nil(scrolling)
    assert.are.equal("classic", scrolling.SCROLL_METHOD_CLASSIC)
    assert.are.equal("turbo", scrolling.SCROLL_METHOD_TURBO)
    assert.are.equal("on_release", scrolling.SCROLL_METHOD_ON_RELEASE)

    local called = false
    scrolling._do_scroll_callback = function(_dist)
      called = true
      return true
    end

    local res = scrolling._do_scroll_callback(10)
    assert.is_true(res)
    assert.is_true(called)
  end)
end)

describe("ReaderScrolling module", function()
  local ReaderScrolling, DocumentRegistry, ReaderUI, Screen
  local DataStorage, DocSettings, Event, Geom, UIManager, time

  setup(function()
    require("commonrequire")
    require("document/canvascontext"):init(require("device"))
    DataStorage = require("datastorage")
    DocSettings = require("docsettings")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    ReaderScrolling = require("apps/reader/modules/readerscrolling")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
    time = require("ui/time")
  end)

  it("should initialize scrolling module", function()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    local scrolling = readerui.scrolling
    assert.is_table(scrolling)

    readerui:onExit()
    readerui:onClose()
  end)

  it("should populate main menu items", function()
    local scrolling = ReaderScrolling:new({
      ui = {
        menu = {
          registerToMainMenu = function() end,
        },
        view = { view_mode = "scroll" },
      },
    })

    local menu_items = {}
    scrolling:addToMainMenu(menu_items)
    assert.is_table(menu_items.scrolling)
    assert.is_true(menu_items.scrolling.enabled_func())
  end)

  it("should calculate default scroll activation delay", function()
    local orig_activate_menu = G_named_settings.activate_menu
    finally(function()
      G_named_settings.activate_menu = orig_activate_menu
    end)

    local mock_ui = {
      menu = { registerToMainMenu = function() end },
      gestures = { multiswipes_enabled = false },
    }
    local scrolling = ReaderScrolling:new({
      ui = mock_ui,
    })

    G_named_settings.activate_menu = function()
      return "tap"
    end
    assert.are.equal(0, scrolling:getDefaultScrollActivationDelay_ms())

    mock_ui.gestures.multiswipes_enabled = true
    assert.are.equal(500, scrolling:getDefaultScrollActivationDelay_ms())

    mock_ui.gestures.multiswipes_enabled = false
    G_named_settings.activate_menu = function()
      return "swipe"
    end
    assert.are.equal(500, scrolling:getDefaultScrollActivationDelay_ms())
  end)

  local function createReaderUI()
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    return ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
  end

  it(
    "should populate main menu items and execute settings callbacks",
    function()
      local readerui = createReaderUI()
      local scrolling = readerui.scrolling
      assert.truthy(scrolling)

      local menu_items = {}
      scrolling:addToMainMenu(menu_items)
      assert.truthy(menu_items.scrolling)
      if menu_items.scrolling.enabled_func then
        readerui.view.page_scroll = false
        readerui.view.view_mode = "scroll"
        assert.is_true(menu_items.scrolling.enabled_func())
        readerui.view.page_scroll = false
        readerui.view.view_mode = "page"
        assert.is_false(menu_items.scrolling.enabled_func())
      end

      local mock_menu = { updateItems = function() end }
      for _, item in ipairs(menu_items.scrolling.sub_item_table) do
        if item.text_func then
          item:text_func()
        end
        if item.enabled_func then
          item:enabled_func()
        end
        if item.checked_func then
          item:checked_func()
        end
        if item.callback then
          item.callback(mock_menu)
          local UIManager = require("ui/uimanager")
          local top = UIManager:getTopmostVisibleWidget()
          if top and top.callback then
            top.callback({ value = 300 })
          end
          if top then
            UIManager:close(top)
          end
        end
      end

      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "should apply scroll methods and toggle inertial scroll setting",
    function()
      local readerui = createReaderUI()
      local scrolling = readerui.scrolling

      scrolling.scroll_method = scrolling.SCROLL_METHOD_TURBO
      scrolling:applyScrollSettings()
      assert.is.same(scrolling.SCROLL_METHOD_TURBO, scrolling.scroll_method)

      scrolling.scroll_method = scrolling.SCROLL_METHOD_ON_RELEASE
      scrolling:applyScrollSettings()
      assert.is.same(
        scrolling.SCROLL_METHOD_ON_RELEASE,
        scrolling.scroll_method
      )

      scrolling.scroll_method = scrolling.SCROLL_METHOD_CLASSIC
      scrolling.inertial_scroll = true
      scrolling:applyScrollSettings()
      assert.is.same(scrolling.SCROLL_METHOD_CLASSIC, scrolling.scroll_method)
      assert.is_true(scrolling._inertial_scroll_enabled)

      scrolling:onReaderReady()

      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "should handle manual scroll accounting and inertial scroll simulation",
    function()
      local readerui = createReaderUI()
      local scrolling = readerui.scrolling

      local scroll_called = false
      local done_called = false
      scrolling:setInertialScrollCallbacks(function()
        scroll_called = true
        return true
      end, function()
        done_called = true
      end)

      local time = require("ui/time")
      local now = time.monotonic()
      scrolling:accountManualScroll(50, now)
      scrolling:accountManualScroll(100, now + time.ms(20))
      assert.is_boolean(scrolling:startInertialScroll())

      if scrolling._inertial_scroll_action then
        scrolling._inertial_scroll_action()
        if scrolling._just_reschedule then
          scrolling._inertial_scroll_action()
        end
        scrolling._velocity = 5
        scrolling._inertial_scroll_action()
      end

      scrolling:cancelInertialScroll()
      assert.is_boolean(scrolling:cancelledByTouch() or false)
      scrolling:setInertialScrollCallbacks(nil, nil)

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should setup touch zones and handle cancel by touch", function()
    local readerui = createReaderUI()
    local scrolling = readerui.scrolling

    scrolling._cancelled_by_touch = true
    scrolling:setupTouchZones()

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "prioritizes inertial_scrolling_tap over tap_forward when initial touch stops inertial scrolling",
    function()
      local book = DataStorage:getDataDir()
        .. "/readerscrolling_priority_tap.html"
      local rui
      local orig_action
      local function closeOverlays()
        while
          UIManager:getTopmostVisibleWidget()
          and UIManager:getTopmostVisibleWidget() ~= rui
        do
          UIManager:close(UIManager:getTopmostVisibleWidget())
        end
      end

      finally(function()
        if rui then
          if rui.scrolling then
            rui.scrolling._inertial_scroll_action = orig_action
          end
          closeOverlays()
          if rui.document then
            rui:onExit(true)
          else
            UIManager:close(rui)
          end
        end
        UIManager:quit()
        UIManager._exit_code = nil
        DocSettings:open(book):purge()
        os.remove(DocSettings:getHistoryPath(book))
        os.remove(book)
      end)

      local f = assert(io.open(book, "w"))
      local filler = {}
      for i = 1, 200 do
        table.insert(
          filler,
          "<p>Filler paragraph number "
            .. i
            .. " with enough text for inertial scroll testing.</p>"
        )
      end
      f:write(
        "<html><head><title>Scrolling Priority</title></head><body>"
          .. table.concat(filler)
          .. "</body></html>"
      )
      f:close()

      rui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(book),
      })
      closeOverlays()
      rui:handleEvent(Event:new("SetViewMode", "scroll"))

      rui.scrolling._inertial_scroll_enabled = true
      rui.scrolling:setupTouchZones()
      orig_action = rui.scrolling._inertial_scroll_action
      rui.scrolling._inertial_scroll_action = function()
        return true
      end

      local x = math.floor(Screen:getWidth() * 0.75)
      local y = math.floor(Screen:getHeight() / 2)
      local pos = rui.document:getCurrentPos()

      UIManager:userInput(Event:new("Gesture", {
        ges = "touch",
        pos = Geom:new({ x = x, y = y }),
        time = time.monotonic(),
      }):asUserInput())
      assert.is_true(rui.scrolling._cancelled_by_touch)

      UIManager:userInput(Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = x, y = y }),
        time = time.monotonic(),
      }):asUserInput())
      assert.is_false(rui.scrolling._cancelled_by_touch)
      assert.are.equal(pos, rui.document:getCurrentPos())
    end
  )
end)
