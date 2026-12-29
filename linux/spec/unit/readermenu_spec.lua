describe("ReaderMenu integration", function()
  local DataStorage, DocumentRegistry, ReaderUI, DocSettings, Event, Geom, UIManager, Screen, purgeDir, time

  setup(function()
    require("commonrequire")
    package.unloadAll()
    local Device = require("device")
    Device.powerd.isChargingHW = function()
      return false
    end
    Device.powerd.getCapacityHW = function()
      return 0
    end
    require("document/canvascontext"):init(Device)
    DataStorage = require("datastorage")
    DocumentRegistry = require("document/documentregistry")
    DocSettings = require("docsettings")
    Event = require("ui/event")
    Geom = require("ui/geometry")
    ReaderUI = require("apps/reader/readerui")
    UIManager = require("ui/uimanager")
    Screen = require("device").screen
    purgeDir = require("ffi/util").purgeDir
    time = require("ui/time")
  end)

  before_each(function()
    UIManager._window_stack = {}
  end)

  after_each(function()
    if ReaderUI and ReaderUI.instance then
      ReaderUI.instance:onClose()
    end
    UIManager._window_stack = {}
  end)

  it(
    "should trigger TouchMenu when tapping the top part of the screen",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      -- Close any initial loading info/notifications
      while #UIManager._window_stack > 1 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end

      assert.is.same(1, #UIManager._window_stack)
      assert.is.same(readerui, UIManager._window_stack[1].widget)

      print(
        "UIManager._input_gestures_disabled:",
        UIManager._input_gestures_disabled
      )
      print("readerui touch zones count:", #readerui._ordered_touch_zones)

      -- Simulate tapping at the top of the screen (e.g. x = width / 2, y = 10)
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
      }):asUserInput()

      UIManager:userInput(tap_event)

      assert.is.same(3, #UIManager._window_stack)

      local menu_container = UIManager._window_stack[3].widget
      local touch_menu = menu_container[1]
      assert.is_not_nil(touch_menu)

      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "should trigger TouchMenu when swiping down from the top part of the screen",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      -- Close any initial loading info/notifications
      while #UIManager._window_stack > 1 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end

      assert.is.same(1, #UIManager._window_stack)

      -- Simulate swiping down (direction = south) starting near the top of the screen
      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local swipe_event = Event:new("Gesture", {
        ges = "swipe",
        direction = "south",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
        distance = 0,
      }):asUserInput()

      UIManager:userInput(swipe_event)

      assert.is.same(3, #UIManager._window_stack)

      local menu_container = UIManager._window_stack[3].widget
      local touch_menu = menu_container[1]
      assert.is_not_nil(touch_menu)

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should switch tabs on swipe left & right on ReaderMenu", function()
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    -- Close any initial loading info/notifications
    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end

    -- Simulate tapping at the top of the screen (e.g. x = width / 2, y = 10)
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(3, #UIManager._window_stack)

    local menu_container = UIManager._window_stack[3].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    local initial_tab = touch_menu.cur_tab
    assert.is_not_nil(initial_tab)
    local page_num = touch_menu.page_num

    -- Swipe left (west) page_num times to go to the next tab
    for i = 1, page_num do
      local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
      local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
      local swipe_left_event = Event:new("Gesture", {
        ges = "swipe",
        direction = "west",
        pos = Geom:new({ x = center_x, y = center_y }),
        time = require("ui/time").monotonic() + i * 1000,
      }):asUserInput()
      UIManager:userInput(swipe_left_event)
    end

    assert.is.same(3, #UIManager._window_stack)

    local next_tab = touch_menu.cur_tab

    -- Swipe right (east) once to go back to the previous tab (since page reset to 1 on tab switch)
    local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
    local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
    local swipe_right_event = Event:new("Gesture", {
      ges = "swipe",
      direction = "east",
      pos = Geom:new({ x = center_x, y = center_y }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(swipe_right_event)

    assert.is.same(3, #UIManager._window_stack)

    local final_tab = touch_menu.cur_tab

    assert.is_not.same(initial_tab, next_tab)
    assert.is.same(initial_tab, final_tab)

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should not spawn a new TouchMenu layer when swiping south on top-level TouchMenu",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      while #UIManager._window_stack > 1 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end

      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
      }):asUserInput()

      UIManager:userInput(tap_event)

      assert.is.same(3, #UIManager._window_stack)
      local menu_container = UIManager._window_stack[3].widget
      local touch_menu = menu_container[1]
      assert.is_not_nil(touch_menu)

      local old_activate_menu = G_named_settings.activate_menu
      G_named_settings.activate_menu = function()
        return "swipe"
      end
      readerui.menu.activation_menu = "swipe" -- Update the cached value in the readerui menu module

      local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
      local center_y = 50 -- Inside DTAP_ZONE_MENU (0 to 100) and inside TouchMenu (0 to 607)
      local swipe_south_event = Event:new("Gesture", {
        ges = "swipe",
        direction = "south",
        pos = Geom:new({ x = center_x, y = center_y }),
        time = require("ui/time").monotonic(),
      }):asUserInput()
      UIManager:userInput(swipe_south_event)

      -- Check that stack size did not grow (it should stay 3, or close the menu to <= 2)
      assert.is_true(#UIManager._window_stack <= 3)

      G_named_settings.activate_menu = old_activate_menu
      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should close TouchMenu on swipe north", function()
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end

    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(3, #UIManager._window_stack)
    local menu_container = UIManager._window_stack[3].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    -- Swipe north on TouchMenu
    local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
    local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
    local swipe_north_event = Event:new("Gesture", {
      ges = "swipe",
      direction = "north",
      pos = Geom:new({ x = center_x, y = center_y }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(swipe_north_event)

    -- We assert 2, because bottom menu (ConfigDialog) is expected to stay open.
    assert.is.same(2, #UIManager._window_stack)

    readerui:onExit()
    readerui:onClose()
  end)

  it("should close TouchMenu on tapping up button", function()
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    while #UIManager._window_stack > 1 do
      UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end

    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()

    UIManager:userInput(tap_event)

    assert.is.same(3, #UIManager._window_stack)
    local menu_container = UIManager._window_stack[3].widget
    local touch_menu = menu_container[1]
    assert.is_not_nil(touch_menu)

    -- Force repaint to ensure positions are calculated
    UIManager:forceRepaint()

    -- Find up button
    local up_button = touch_menu.footer[1][1][1]
    assert.is_not_nil(up_button)

    -- Simulate tap on up button
    local pos = up_button.dimen
    local tap_up_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = pos.x + pos.w / 2, y = pos.y + pos.h / 2 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(tap_up_event)

    -- Menu should be closed, but bottom menu (ConfigDialog) is expected to stay open
    assert.is.same(2, #UIManager._window_stack)

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should cycle through multiple tabs on successive swipe west gestures",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      while #UIManager._window_stack > 1 do
        UIManager:close(
          UIManager._window_stack[#UIManager._window_stack].widget
        )
      end

      local Event = require("ui/event")
      local Geom = require("ui/geometry")
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
      }):asUserInput()

      UIManager:userInput(tap_event)

      assert.is.same(3, #UIManager._window_stack)
      local menu_container = UIManager._window_stack[3].widget
      local touch_menu = menu_container[1]
      assert.is_not_nil(touch_menu)

      local tabs_visited = {}
      local initial_tab = touch_menu.cur_tab
      tabs_visited[initial_tab] = true

      local current_tab = initial_tab
      -- We try to switch tab 3 times and expect to see 3 different tabs
      for step = 1, 3 do
        local limit = 10
        local count = 0
        local prev_tab = current_tab
        while touch_menu.cur_tab == prev_tab and count < limit do
          local center_x = touch_menu.dimen.x + touch_menu.dimen.w / 2
          local center_y = touch_menu.dimen.y + touch_menu.dimen.h / 2
          local swipe_left_event =
            Event:new("Gesture", {
              ges = "swipe",
              direction = "west",
              pos = Geom:new({ x = center_x, y = center_y }),
              time = require("ui/time").monotonic()
                + (step * 10 + count) * 1000,
            }):asUserInput()
          UIManager:userInput(swipe_left_event)
          count = count + 1
        end
        current_tab = touch_menu.cur_tab
        assert.is_not.same(prev_tab, current_tab)
        assert.is.same(3, #UIManager._window_stack)
        tabs_visited[current_tab] = true
      end

      local visited_count = 0
      for _ in pairs(tabs_visited) do
        visited_count = visited_count + 1
      end
      assert.is_true(visited_count > 1)

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should not crash when reloading and swiping menu", function()
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })

    -- Open TouchMenu (tap top)
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(tap_event)

    assert.is.same(3, #UIManager._window_stack)

    -- Reload document
    readerui:onReload()
    readerui = ReaderUI.instance

    -- Swipe west
    local swipe_event = Event:new("Gesture", {
      ges = "swipe",
      direction = "west",
      distance = 100,
      pos = Geom:new({
        x = Screen:getWidth() / 2,
        y = Screen:getHeight() / 2,
      }),
      time = require("ui/time").monotonic() + 1000,
    }):asUserInput()

    UIManager:userInput(swipe_event)

    if readerui then
      readerui:onExit()
      readerui:onClose()
    end
  end)

  it("should not leak menu when switching documents repeatedly", function()
    local Event = require("ui/event")
    local Geom = require("ui/geometry")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local ReadHistory = require("readhistory")

    -- Clear history
    ReadHistory.hist = {}
    ReadHistory:flush()

    local file1 = "spec/front/unit/data/2col.pdf"
    local file2 = "spec/front/unit/data/paper.pdf"

    purgeDir(DocSettings:open(file1).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(file1))
    purgeDir(DocSettings:open(file2).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(file2))

    -- 1. Open file1
    ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(file1),
    })

    -- 2. Open file2 (file1 goes to history)
    ReaderUI:showReader(file2)
    readerui = ReaderUI.instance

    -- 3. Open menu in file2 reader (tap top)
    local tap_event = Event:new("Gesture", {
      ges = "tap",
      pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
      time = require("ui/time").monotonic(),
    }):asUserInput()
    UIManager:userInput(tap_event)

    -- Check stack: ReaderUI, ConfigDialog, menu_container
    local center_containers = 0
    for i = 1, #UIManager._window_stack do
      if getmetatable(UIManager._window_stack[i].widget) == CenterContainer then
        center_containers = center_containers + 1
      end
    end
    assert.is_true(center_containers == 1)

    -- 4. Go to previous file (file1)
    readerui:onOpenLastDoc()
    readerui = ReaderUI.instance

    -- Check stack: should NOT have stale menu_container
    center_containers = 0
    for i = 1, #UIManager._window_stack do
      if getmetatable(UIManager._window_stack[i].widget) == CenterContainer then
        center_containers = center_containers + 1
      end
    end
    assert.is_true(center_containers == 0)

    -- 5. Open menu in file1 reader
    tap_event.time = require("ui/time").monotonic() + 1000
    UIManager:userInput(tap_event)

    center_containers = 0
    for i = 1, #UIManager._window_stack do
      if getmetatable(UIManager._window_stack[i].widget) == CenterContainer then
        center_containers = center_containers + 1
      end
    end
    assert.is_true(center_containers == 1)

    -- 6. Go to previous file (file2)
    readerui:onOpenLastDoc()
    readerui = ReaderUI.instance

    -- Check stack: should NOT have stale menu
    center_containers = 0
    for i = 1, #UIManager._window_stack do
      if getmetatable(UIManager._window_stack[i].widget) == CenterContainer then
        center_containers = center_containers + 1
      end
    end
    assert.is_true(center_containers == 0)

    -- Cleanup
    if readerui then
      readerui:onExit()
      readerui:onClose()
    end
  end)

  it(
    "should not leak menu when panning south on top while menu is open",
    function()
      local Event = require("ui/event")
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      local Geom = require("ui/geometry")
      local CenterContainer = require("ui/widget/container/centercontainer")

      -- Open menu (tap top)
      local tap_event = Event:new("Gesture", {
        ges = "tap",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic(),
      }):asUserInput()
      UIManager:userInput(tap_event)

      assert.is.same(3, #UIManager._window_stack)

      -- Pan south (in trigger zone)
      local pan_event = Event:new("Gesture", {
        ges = "pan",
        direction = "south",
        pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }),
        time = require("ui/time").monotonic() + 1000,
      }):asUserInput()
      UIManager:userInput(pan_event)

      -- Check for duplicate menu_container
      local center_containers = 0
      for i = 1, #UIManager._window_stack do
        local w = UIManager._window_stack[i].widget
        local class = getmetatable(w)
        if class == CenterContainer then
          center_containers = center_containers + 1
        end
      end
      assert.is_true(center_containers < 2)

      if readerui then
        readerui:onExit()
        readerui:onClose()
      end
    end
  )

  it(
    "should not trigger TouchMenu assertion under normal conditions",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      -- Show menu once
      assert.has_no.errors(function()
        readerui.menu:_showMenu()
      end)

      -- Close it
      readerui.menu:onCloseReaderMenu()

      -- Show it again
      assert.has_no.errors(function()
        readerui.menu:_showMenu()
      end)

      if readerui then
        readerui:onExit()
        readerui:onClose()
      end
    end
  )

  it(
    "should trigger TouchMenu assertion when showing multiple instances",
    function()
      local sample_pdf = "spec/front/unit/data/2col.pdf"
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })

      -- Show menu once
      readerui.menu:_showMenu()
      local first_menu = readerui.menu.menu_container

      -- Show menu twice (without closing first) should assert
      assert.has.errors(function()
        readerui.menu:_showMenu()
      end, "Multiple TouchMenu instances detected!")

      if first_menu then
        UIManager:close(first_menu)
      end

      if readerui then
        readerui:onExit()
        readerui:onClose()
      end
    end
  )

  it("should not leak FileManager menu when opening document", function()
    local FileManager = require("apps/filemanager/filemanager")
    local filemanager = FileManager:new({
      dimen = Screen:getSize(),
      root_path = "spec/unit/data",
    })

    -- Open FileManager menu
    filemanager.menu:onShowMenu()

    -- Open a file (this should trigger showReader and close FileManager)
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    filemanager:openFile(sample_pdf)

    -- Now ReaderUI should be active.
    local readerui = ReaderUI.instance
    assert.is_not_nil(readerui)

    -- Try to open ReaderMenu, should not assert
    assert.has_no.errors(function()
      readerui.menu:_showMenu()
    end)

    if readerui then
      readerui:onExit()
      readerui:onClose()
    end
    if FileManager.instance then
      FileManager.instance:onClose()
    end
  end)

  local function createReaderUI()
    local sample_pdf = "spec/front/unit/data/2col.pdf"
    return ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
  end

  it("should compute tab index from touch position correctly", function()
    local readerui = createReaderUI()
    local menu = readerui.menu
    assert.is_not_nil(menu)

    local Geom = require("ui/geometry")
    assert.is_number(menu:_getTabIndexFromLocation(nil))
    local left_ges = { pos = Geom:new({ x = 10, y = 10 }) }
    local right_ges = { pos = Geom:new({ x = Screen:getWidth() - 10, y = 10 }) }
    local mid_ges = { pos = Geom:new({ x = Screen:getWidth() / 2, y = 10 }) }
    assert.are.equal(menu:_getTabIndexFromLocation(left_ges), 1)
    assert.are.equal(
      menu:_getTabIndexFromLocation(right_ges),
      #menu.tab_item_table
    )
    assert.are.equal(
      menu:_getTabIndexFromLocation(mid_ges),
      menu.last_tab_index
    )

    readerui:onExit()
    readerui:onClose()
  end)

  it("should handle menu search, press menu, and dimensions updates", function()
    local readerui = createReaderUI()
    finally(function()
      if readerui.document then
        readerui:onExit()
      end
      readerui:onClose()
    end)

    local menu = readerui.menu
    menu:onMenuSearch()
    assert.is_not_nil(menu.menu_container)
    assert.is_true(UIManager:isWindowWidget(menu.menu_container))
    menu:closeMenu()
    assert.is_nil(menu.menu_container)

    assert.is_true(menu:onPressMenu())
    assert.is_not_nil(menu.menu_container)
    menu:closeMenu()
    assert.is_nil(menu.menu_container)

    menu:_showMenu()
    assert.is_not_nil(menu.menu_container)
    menu:onSetDimensions(Screen:getSize())
    assert.are.same(Screen:getSize(), menu.menu_container.dimen)
    menu:closeMenu()
    assert.is_nil(menu.menu_container)
  end)

  it(
    "should execute filemanager and document settings menu callbacks",
    function()
      local readerui = createReaderUI()
      local home_stub = stub(readerui, "onHome")
      local save_default_stub = stub(readerui.menu, "saveDocumentSettingsAsDefault")
      finally(function()
        home_stub:revert()
        save_default_stub:revert()
        if readerui.document then
          readerui:onExit()
        end
        readerui:onClose()
      end)

      local menu = readerui.menu
      menu:setUpdateItemTable()
      assert.is_table(menu.menu_items.filemanager)
      assert.is_table(menu.menu_items.reset_document_settings)
      assert.is_table(menu.menu_items.save_document_settings)

      menu.menu_items.filemanager.callback()
      assert.stub(home_stub).was_called(1)

      menu.menu_items.reset_document_settings.callback()
      local reset_confirm = UIManager:getTopmostVisibleWidget()
      assert.is_not_nil(reset_confirm)
      assert.are_not.equal(readerui, reset_confirm)
      assert.is_function(reset_confirm.ok_callback)
      UIManager:close(reset_confirm)

      menu.menu_items.save_document_settings.callback()
      local save_confirm = UIManager:getTopmostVisibleWidget()
      assert.is_not_nil(save_confirm)
      assert.are_not.equal(readerui, save_confirm)
      assert.is_function(save_confirm.ok_callback)
      save_confirm.ok_callback()
      UIManager:close(save_confirm)
      assert.stub(save_default_stub).was_called(1)
    end
  )

  it(
    "should exercise screensaver and open previous document menu items",
    function()
      local Device = require("device")
      local orig_supports_ss = Device.supportsScreensaver
      local orig_ss_type = G_reader_settings:read("screensaver_type")
      local orig_show_msg = G_reader_settings:read("screensaver_show_message")
      local readerui
      local open_last_stub, prev_file_stub
      finally(function()
        if open_last_stub then
          open_last_stub:revert()
        end
        if prev_file_stub then
          prev_file_stub:revert()
        end
        Device.supportsScreensaver = orig_supports_ss
        package.loaded["ui/elements/screensaver_menu"] = nil
        if orig_ss_type == nil then
          G_reader_settings:delete("screensaver_type")
        else
          G_reader_settings:save("screensaver_type", orig_ss_type)
        end
        if orig_show_msg == nil then
          G_reader_settings:delete("screensaver_show_message")
        else
          G_reader_settings:save("screensaver_show_message", orig_show_msg)
        end
        if readerui then
          if readerui.document then
            readerui:onExit()
          end
          readerui:onClose()
        end
      end)

      Device.supportsScreensaver = function()
        return true
      end
      package.loaded["ui/elements/screensaver_menu"] = nil

      readerui = createReaderUI()
      local menu = readerui.menu
      open_last_stub = stub(readerui, "onOpenLastDoc")
      prev_file_stub = stub(
        menu,
        "getPreviousFile",
        "spec/front/unit/data/leaves.epub"
      )
      menu:setUpdateItemTable()

      local ss_menu = assert(menu.menu_items.screensaver)
      local ss_table = assert(ss_menu.sub_item_table)
      assert.is_true(#ss_table >= 2)
      local wallpaper_radio = ss_table[1].sub_item_table[2]
      wallpaper_radio.callback()
      assert.is_true(wallpaper_radio.checked_func())
      assert.are.equal(
        "document_cover",
        G_reader_settings:read("screensaver_type")
      )

      local msg_toggle = ss_table[2].sub_item_table[1]
      local msg_before = msg_toggle.checked_func()
      assert.is_boolean(msg_before)
      msg_toggle.callback()
      assert.are.equal(not msg_before, msg_toggle.checked_func())

      local prev_item = assert(menu.menu_items.open_previous_document)
      assert.is_string(prev_item:text_func())
      assert.is_true(prev_item:enabled_func())
      prev_item.callback()
      assert.stub(open_last_stub).was_called(1)

      prev_item.hold_callback()
      local confirm = UIManager:getTopmostVisibleWidget()
      assert.is_not_nil(confirm)
      assert.are_not.equal(readerui, confirm)
      assert.is_function(confirm.ok_callback)
      UIManager:close(confirm)
    end
  )

  it(
    "should register key events for devices with few keys or standard keyboard",
    function()
      local Device = require("device")
      local old_keys = Device.hasKeys
      local old_few = Device.hasFewKeys
      local readerui = createReaderUI()
      finally(function()
        Device.hasKeys = old_keys
        Device.hasFewKeys = old_few
        if readerui.document then
          readerui:onExit()
        end
        readerui:onClose()
      end)

      local menu = readerui.menu
      Device.hasKeys = function()
        return true
      end
      Device.hasFewKeys = function()
        return true
      end
      menu:registerKeyEvents()
      assert.are.same({ { { "Menu", "Right" } } }, menu.key_events.PressMenu)

      Device.hasFewKeys = function()
        return false
      end
      menu:registerKeyEvents()
      assert.are.same({ { "Menu" } }, menu.key_events.PressMenu)
    end
  )

  it("asserts when ui or ui.document is nil in init", function()
    local ReaderMenu = require("apps/reader/modules/readermenu")
    assert.has_error(function()
      ReaderMenu:new()
    end)
    assert.has_error(function()
      ReaderMenu:new({ ui = {} })
    end)
  end)

  it("omits cloud_storage menu entry when Device:hasNetwork() is false", function()
    local Device = require("device")
    local orig_has_network = Device.hasNetwork
    local readerui
    finally(function()
      Device.hasNetwork = orig_has_network
      if readerui and ReaderUI.instance == readerui then
        readerui:onExit()
        readerui:onClose()
      end
    end)

    Device.hasNetwork = function()
      return false
    end
    readerui = createReaderUI()
    readerui.menu:setUpdateItemTable()
    assert.is_nil(readerui.menu.menu_items.cloud_storage)
  end)

  it(
    "prioritizes readermenu_pan and readermenu_ext_pan over rolling_pan on south pan in scroll mode",
    function()
      local book = DataStorage:getDataDir() .. "/readermenu_priority_pan.html"
      local rui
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
          if rui.menu then
            rui.menu:onCloseReaderMenu()
          end
          closeOverlays()
          if rui.document then
            rui:onExit(true)
          else
            UIManager:close(rui)
          end
        end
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
            .. " for scroll-mode pan priority testing.</p>"
        )
      end
      f:write(
        "<html><head><title>Menu Priority</title></head><body>"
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

      local zone = G_defaults:read("DTAP_ZONE_MENU")
      local ext = G_defaults:read("DTAP_ZONE_MENU_EXT")
      local w, h = Screen:getWidth(), Screen:getHeight()
      local south_pan = function(x, y)
        return UIManager:userInput(Event:new("Gesture", {
          ges = "pan",
          direction = "south",
          distance = 100,
          relative = { x = 0, y = 100 },
          pos = Geom:new({ x = x, y = y }),
          time = time.monotonic(),
        }):asUserInput())
      end

      -- Non-overlapping DTAP_ZONE_MENU region (outside EXT and top-right corner)
      south_pan(math.floor(w * 0.8), 10)
      assert.is_not_nil(rui.menu.menu_container)

      rui.menu:onCloseReaderMenu()
      closeOverlays()
      assert.is_nil(rui.menu.menu_container)

      -- Non-overlapping DTAP_ZONE_MENU_EXT region (below DTAP_ZONE_MENU)
      south_pan(math.floor(w / 2), math.floor(h * (zone.h + ext.h) / 2))
      assert.is_not_nil(rui.menu.menu_container)
    end
  )

  it(
    "sets close_menu and hold_close_menu on reader menu items that leave the menu",
    function()
      local Device = require("device")
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local orig_can_toggle_ms = Device.canToggleMassStorage
      local rui
      finally(function()
        Device.canToggleMassStorage = orig_can_toggle_ms
        package.loaded["ui/elements/common_settings_menu_table"] = nil
        if rui and ReaderUI.instance == rui then
          rui:onExit(true)
        end
        DocSettings:open(sample_epub):purge()
        os.remove(DocSettings:getHistoryPath(sample_epub))
      end)

      Device.canToggleMassStorage = function()
        return true
      end
      package.loaded["ui/elements/common_settings_menu_table"] = nil

      rui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      rui.menu:setUpdateItemTable()
      local items = rui.menu.menu_items

      for _, key in ipairs({
        "table_of_contents",
        "bookmarks",
        "go_to",
        "skim_to",
        "book_map",
        "page_browser",
        "book_status",
        "go_to_previous_location",
        "go_to_next_location",
        "open_previous_document",
        "cloud_storage",
        "mass_storage_actions",
      }) do
        assert.is_table(items[key], key .. " should be present")
        assert.is_true(items[key].close_menu, key .. " should close menu")
      end
      assert.is_true(items.book_map.hold_close_menu)
    end
  )
end)
