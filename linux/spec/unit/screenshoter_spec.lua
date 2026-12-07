describe("ReaderScreenshot module", function()
  local DocumentRegistry, ReaderUI, lfs, UIManager, Event, Screen, Screenshoter, Device, filemanagerutil
  local sample_epub = "spec/front/unit/data/leaves.epub"
  local readerui

  setup(function()
    require("commonrequire")
    package.unloadAll()
    local dev = require("device")
    require("document/canvascontext"):init(dev)

    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    lfs = require("libs/libkoreader-lfs")
    UIManager = require("ui/uimanager")
    Event = require("ui/event")
    Screen = require("device").screen
    Screenshoter = require("ui/widget/screenshoter")
    Device = require("device")
    filemanagerutil = require("apps/filemanager/filemanagerutil")

    lfs.mkdir("screenshots")

    readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
  end)

  teardown(function()
    pcall(function()
      if readerui then
        readerui:handleEvent(
          Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
        )
        if readerui.document then
          readerui:onExit()
          readerui:onClose()
        end
      end
    end)
    pcall(function()
      os.execute("rm -rf screenshots")
    end)
  end)

  it("should get screenshot in portrait", function()
    local name = "screenshots/reader_screenshot_portrait.png"
    readerui:handleEvent(
      Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
    )
    UIManager:quit()
    UIManager:show(readerui)
    UIManager:scheduleIn(1, function()
      UIManager:quit()
    end)
    UIManager:run()
    assert.is_nil(readerui.screenshot)
    UIManager:broadcastEvent(Event:new("Screenshot", name))
    assert.truthy(lfs.attributes(name, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.is_not_nil(dialog)
    UIManager:close(dialog)
    UIManager:close(readerui)
    ReaderUI.instance = readerui
    UIManager:quit()
    os.remove(name)
  end)

  it("should get screenshot in landscape", function()
    local name = "screenshots/reader_screenshot_landscape.png"
    readerui:handleEvent(
      Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
    )
    UIManager:quit()
    UIManager:show(readerui)
    UIManager:scheduleIn(2, function()
      UIManager:quit()
    end)
    UIManager:run()
    assert.is_nil(readerui.screenshot)
    UIManager:broadcastEvent(Event:new("Screenshot", name))
    assert.truthy(lfs.attributes(name, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.is_not_nil(dialog)
    UIManager:close(dialog)
    UIManager:close(readerui)
    ReaderUI.instance = readerui
    UIManager:quit()
    os.remove(name)
  end)

  it(
    "exposes a stateless helper API without widget or gesture methods",
    function()
      assert.is_nil(Screenshoter.new)
      assert.is_nil(Screenshoter.init)
      assert.is_nil(Screenshoter.onScreenshot)
      assert.is_nil(Screenshoter.onKeyPressShoot)
      assert.is_nil(Screenshoter.onTapDiagonal)
      assert.is_nil(Screenshoter.onSwipeDiagonal)
      assert.is_function(Screenshoter.screenshot)
      assert.is_function(Screenshoter.getScreenshotDir)
      assert.is_function(Screenshoter.chooseFolder)
    end
  )

  it(
    "should get custom screenshot dir and handle chooseFolder dialog",
    function()
      assert.are_equal(
        Screenshoter.default_dir,
        Screenshoter:getScreenshotDir()
      )

      G_reader_settings:save("screenshot_dir", "/custom/screenshots/")
      assert.are_equal("/custom/screenshots", Screenshoter:getScreenshotDir())
      G_reader_settings:save("screenshot_dir", nil)

      -- chooseFolder
      local chosen_callback = nil
      local orig_showChoose = filemanagerutil.showChooseDialog
      filemanagerutil.showChooseDialog = function(title, cb, curr, def)
        chosen_callback = cb
      end

      Screenshoter:chooseFolder()
      assert.is_not_nil(chosen_callback)
      chosen_callback("/new/screenshots")
      assert.are_equal(
        "/new/screenshots",
        G_reader_settings:read("screenshot_dir")
      )
      G_reader_settings:save("screenshot_dir", nil)

      filemanagerutil.showChooseDialog = orig_showChoose
    end
  )

  it(
    "should trigger all dialog button callbacks and dynamic active UI lookup",
    function()
      local FileManager = require("apps/filemanager/filemanager")
      local orig_reader_instance = ReaderUI.instance
      local orig_fm_instance = FileManager.instance
      local orig_shot = Screen.shot
      local orig_screensaver_type = G_reader_settings:read("screensaver_type")
      local orig_screensaver_image = G_reader_settings:read("screensaver_image")
      local custom_cover_set = false
      local refresh_path_called = false
      local shot_files = {}

      Screen.shot = function(_, filename)
        table.insert(shot_files, filename)
      end
      ReaderUI.instance = {
        document = { file = "book.epub" },
        bookinfo = {
          setCustomCoverFromImage = function(_, f, img)
            custom_cover_set = f == "book.epub"
              and img == "screenshots/test_shot.png"
          end,
        },
      }
      FileManager.instance = {
        file_chooser = {
          path = "screenshots",
          refreshPath = function()
            refresh_path_called = true
          end,
        },
      }

      local shown_dialog
      finally(function()
        Screen.shot = orig_shot
        ReaderUI.instance = orig_reader_instance
        FileManager.instance = orig_fm_instance
        G_reader_settings:save("screensaver_type", orig_screensaver_type)
        G_reader_settings:save("screensaver_image", orig_screensaver_image)
        if shown_dialog then
          UIManager:closeIfShown(shown_dialog)
        end
      end)

      local shot_name = "screenshots/test_shot.png"
      local caller_called = false
      assert.is_true(Screenshoter:screenshot(shot_name, function()
        caller_called = true
      end))

      shown_dialog = UIManager:getTopmostVisibleWidget()
      assert.is_not_nil(shown_dialog)
      assert.is_true(UIManager:isWindowWidget(shown_dialog))
      local buttons = shown_dialog.buttons

      -- Button 3: "View" opens ImageViewer as a child shown widget of dialog
      buttons[2][1].callback()
      local image_viewer = UIManager:getTopmostVisibleWidget()
      assert.are_not.equal(shown_dialog, image_viewer)
      assert.are.equal(shot_name, image_viewer.file)
      -- Closing dialog cleans up its shown ImageViewer too
      UIManager:close(shown_dialog)
      assert.is_false(UIManager:isWindowWidget(image_viewer))

      -- Reopen to test remaining buttons with explicit ReaderUI + FileManager lookup
      assert.is_true(Screenshoter:screenshot(shot_name, function()
        caller_called = true
      end))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      buttons = shown_dialog.buttons

      -- Button 2: "Set as book cover"
      buttons[1][2].callback()
      assert.is_true(custom_cover_set)

      -- Button 4: "Set as wallpaper"
      assert.is_true(Screenshoter:screenshot(shot_name))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      shown_dialog.buttons[2][2].callback()
      assert.are.equal("image_file", G_reader_settings:read("screensaver_type"))
      assert.are.equal(shot_name, G_reader_settings:read("screensaver_image"))

      -- Button 1: "Delete"
      assert.is_true(Screenshoter:screenshot(shot_name, function()
        caller_called = true
      end))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      shown_dialog.buttons[1][1].callback()
      assert.is_true(caller_called)
      assert.is_true(refresh_path_called)

      -- Dynamic prefix without explicit screenshot_name picks Reader, FileManager, or Screenshot
      shot_files = {}
      assert.is_true(Screenshoter:screenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/Reader_.*%.png$"))

      ReaderUI.instance = nil
      assert.is_true(Screenshoter:screenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/FileManager_.*%.png$"))

      FileManager.instance = nil
      assert.is_true(Screenshoter:screenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/Screenshot_.*%.png$"))
    end
  )

  it(
    "handles modal/fullscreen widgets, ImageViewer save, resize, screensaver, and touch lock via DeviceListener and Gestures",
    function()
      local ButtonDialog = require("ui/widget/buttondialog")
      local ConfirmBox = require("ui/widget/confirmbox")
      local DataStorage = require("datastorage")
      local DeviceListener = require("device/devicelistener")
      local FileManager = require("apps/filemanager/filemanager")
      local Geom = require("ui/geometry")
      local Gestures = require("plugins/gestures.koplugin/main")
      local ImageViewer = require("ui/widget/imageviewer")
      local InfoMessage = require("ui/widget/infomessage")
      local InputContainer = require("ui/widget/container/inputcontainer")
      local Key = require("device/key")
      local TextViewer = require("ui/widget/textviewer")
      local gettext = require("gettext")
      local time = require("ui/time")

      local orig_shot = Screen.shot
      local orig_get_w = Screen.getWidth
      local orig_get_h = Screen.getHeight
      local orig_fm = FileManager.instance
      local orig_reader = ReaderUI.instance
      local orig_ss_mode = Device.screen_saver_mode
      local orig_has_kb = Device.hasKeyboard
      local orig_has_screenkb = Device.hasScreenKB
      local orig_has_keys = Device.hasKeys
      local orig_is_touch = Device.isTouchDevice
      local cur_w, cur_h = Screen:getWidth(), Screen:getHeight()

      local gestures_path = DataStorage:getSettingsDir() .. "/gestures.lua"
      local orig_gestures_file = io.open(gestures_path, "rb")
      local orig_gestures_content = orig_gestures_file
        and orig_gestures_file:read("*a")
      if orig_gestures_file then
        orig_gestures_file:close()
      end
      os.remove(gestures_path)

      local shots = {}
      Screen.shot = function(_, filename)
        table.insert(shots, filename)
      end
      Screen.getWidth = function()
        return cur_w
      end
      Screen.getHeight = function()
        return cur_h
      end
      Device.hasKeyboard = function()
        return true
      end
      Device.isTouchDevice = function()
        return true
      end

      assert.is_nil(UIManager._getScreenshoter)
      assert.is_nil(UIManager._screenshoter)
      UIManager:init()

      local opened_widgets = {}
      local function closeTracked()
        for i = #opened_widgets, 1, -1 do
          UIManager:closeIfShown(opened_widgets[i])
          opened_widgets[i] = nil
        end
        while true do
          local top = UIManager:getTopmostVisibleWidget()
          if
            top
            and top.title
            and top.title:find(gettext("Screenshot saved to:"), 1, true)
          then
            UIManager:close(top)
          else
            break
          end
        end
      end

      local fm = InputContainer:new({
        dimen = Geom:new({ x = 0, y = 0, w = cur_w, h = cur_h }),
        paintTo = function() end,
        menu = { registerToMainMenu = function() end },
        registerModule = function(self, name, module)
          self[name] = module
          table.insert(self, module)
        end,
      })
      fm:registerModule("devicelistener", DeviceListener:new({ ui = fm }))
      fm:registerModule(
        "gestures",
        Gestures:new({ ui = fm, path = "plugins/gestures.koplugin" })
      )

      finally(function()
        closeTracked()
        UIManager:closeIfShown(fm)
        fm.gestures:onClose()
        fm.devicelistener:onClose()
        UIManager:setIgnoreTouchInput(false)
        Screen.shot = orig_shot
        Screen.getWidth = orig_get_w
        Screen.getHeight = orig_get_h
        FileManager.instance = orig_fm
        ReaderUI.instance = orig_reader
        Device.screen_saver_mode = orig_ss_mode
        Device.hasKeyboard = orig_has_kb
        Device.hasScreenKB = orig_has_screenkb
        Device.hasKeys = orig_has_keys
        Device.isTouchDevice = orig_is_touch
        if orig_gestures_content ~= nil then
          local f = assert(io.open(gestures_path, "wb"))
          f:write(orig_gestures_content)
          f:close()
        else
          os.remove(gestures_path)
        end
        UIManager:init()
      end)

      local t_counter = 100
      local function nextTime()
        t_counter = t_counter + 5
        return time.s(t_counter)
      end

      -- Empty window stack does not trigger screenshot
      UIManager._window_stack = {}
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(0, #shots)

      -- Keep base screen widget active across modal/overlay scenarios
      UIManager:show(fm)

      -- 1. ConfirmBox (modal=true) must not block two_finger_tap_diagonal
      local confirm = ConfirmBox:new({ text = "Modal Confirm" })
      UIManager:show(confirm)
      table.insert(opened_widgets, confirm)
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(1, #shots)
      closeTracked()

      -- 2. ButtonDialog (modal=true) must not block long_diagonal_swipe and must stack without crashing
      local bd = ButtonDialog:new({
        buttons = { { { text = "Action", id = "act" } } },
      })
      UIManager:show(bd)
      table.insert(opened_widgets, bd)
      local diag = math.sqrt(cur_w ^ 2 + cur_h ^ 2)
      UIManager:userInput(Event:new("Gesture", {
        ges = "swipe",
        direction = "northeast",
        distance = diag,
        pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(2, #shots)
      assert.is_true(UIManager:isWindowWidget(bd))
      closeTracked()

      -- 3. InfoMessage (dismissable AnyKeyPressed + modal) must not lose Alt+Shift+G to AnyKeyPressed
      local info = InfoMessage:new({ text = "Modal Info" })
      UIManager:show(info)
      table.insert(opened_widgets, info)
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(3, #shots)
      assert.is_true(UIManager:isWindowWidget(info))
      closeTracked()

      -- 4. TextViewer (modal=true) and Dispatcher Broadcast Event:new("Screenshot")
      local tv = TextViewer:new({ text = "Modal TextViewer" })
      UIManager:show(tv)
      table.insert(opened_widgets, tv)
      UIManager:broadcastEvent(Event:new("Screenshot"))
      assert.are.equal(4, #shots)
      assert.is_true(UIManager:isWindowWidget(tv))
      closeTracked()

      -- 5. Touch lock suppresses non-always_active gestures while keeping KeyPressShoot active
      UIManager:setIgnoreTouchInput(true)
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(4, #shots)
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(5, #shots)
      closeTracked()
      UIManager:setIgnoreTouchInput(false)

      -- 6. ScreenSaver mode suppresses userInput screenshot triggers
      Device.screen_saver_mode = true
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(5, #shots)
      Device.screen_saver_mode = false
      closeTracked()

      -- 7. ScreenResize updates long_diagonal_swipe scale
      cur_w, cur_h = cur_w * 2, cur_h * 2
      UIManager:broadcastEvent(
        Event:new("ScreenResize", Geom:new({ w = cur_w, h = cur_h }))
      )
      -- Old diagonal is now too short for long_diagonal_swipe (falls through to short_diagonal_swipe: full_refresh)
      UIManager:userInput(Event:new("Gesture", {
        ges = "swipe",
        direction = "northeast",
        distance = diag,
        pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(5, #shots)
      UIManager:userInput(Event:new("Gesture", {
        ges = "swipe",
        direction = "northeast",
        distance = math.sqrt(cur_w ^ 2 + cur_h ^ 2),
        pos = Geom:new({ x = 10, y = 10, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(6, #shots)
      closeTracked()

      -- 8. All screenshot triggers on top of ImageViewer delegate to chrome-free save
      local iv = ImageViewer:new({
        image = require("ffi/blitbuffer").new(100, 100),
        image_disposable = true,
        with_title_bar = true,
        buttons_visible = true,
      })
      UIManager:show(iv)
      table.insert(opened_widgets, iv)
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(7, #shots)
      assert.truthy(shots[7]:match("ImageViewer_.*%.png$"))
      UIManager:close(UIManager:getTopmostVisibleWidget())
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(8, #shots)
      assert.truthy(shots[8]:match("ImageViewer_.*%.png$"))
      UIManager:close(UIManager:getTopmostVisibleWidget())
      UIManager:close(iv)
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(9, #shots)
      assert.is_nil(shots[9]:match("ImageViewer_.*%.png$"))
      closeTracked()

      -- 9. Keyboard hotplug updates UIManager:keyEvents() even when Device:hasKeys() stays true
      Device.hasKeyboard = function()
        return true
      end
      Device.hasKeys = function()
        return true
      end
      UIManager:broadcastEvent(Event:new("PhysicalKeyboardConnected"))
      Device.hasKeyboard = function()
        return false
      end
      Device.hasScreenKB = function()
        return false
      end
      UIManager:broadcastEvent(Event:new("PhysicalKeyboardDisconnected"))
      local keys_after_disconnect = {}
      for k in UIManager:keyEvents() do
        keys_after_disconnect[k] = true
      end
      assert.is_nil(keys_after_disconnect.KeyPressShoot)

      Device.hasKeyboard = function()
        return true
      end
      UIManager:broadcastEvent(Event:new("PhysicalKeyboardConnected"))
      local keys_after_connect = {}
      for k in UIManager:keyEvents() do
        keys_after_connect[k] = true
      end
      assert.is_not_nil(keys_after_connect.KeyPressShoot)
    end
  )
end)
