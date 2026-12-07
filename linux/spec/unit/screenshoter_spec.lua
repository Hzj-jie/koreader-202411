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
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
    assert.is_nil(readerui.screenshot)
    UIManager:broadcastEvent(Event:new("Screenshot", name))
    assert.truthy(lfs.attributes(name, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.is_not_nil(dialog)
    UIManager:close(dialog)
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
      UIManager:close(readerui)
      -- We haven't torn it down yet
      ReaderUI.instance = readerui
    end)
    UIManager:run()
    assert.is_nil(readerui.screenshot)
    UIManager:broadcastEvent(Event:new("Screenshot", name))
    assert.truthy(lfs.attributes(name, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.is_not_nil(dialog)
    UIManager:close(dialog)
    UIManager:quit()
    os.remove(name)
  end)

  it(
    "should test key registration and gesture events across device types",
    function()
      -- Keyboard device
      local orig_hasKb = Device.hasKeyboard
      local orig_hasScreenKB = Device.hasScreenKB
      local orig_isTouch = Device.isTouchDevice

      Device.hasKeyboard = function()
        return true
      end
      Device.hasScreenKB = function()
        return false
      end
      Device.isTouchDevice = function()
        return true
      end

      local s_kb = Screenshoter:new({})
      assert.is_not_nil(s_kb.key_events.KeyPressShoot)
      assert.is_not_nil(s_kb.ges_events.TapDiagonal)
      assert.is_not_nil(s_kb.ges_events.SwipeDiagonal)

      -- ScreenKB device
      Device.hasKeyboard = function()
        return false
      end
      Device.hasScreenKB = function()
        return true
      end
      local s_screenkb = Screenshoter:new({})
      assert.is_not_nil(s_screenkb.key_events.KeyPressShoot)

      -- Non-touch device
      Device.hasKeyboard = function()
        return false
      end
      Device.hasScreenKB = function()
        return false
      end
      Device.isTouchDevice = function()
        return false
      end
      local s_nontouch = Screenshoter:new({})
      assert.is_nil(s_nontouch.ges_events.TapDiagonal)
      assert.is_nil(s_nontouch.ges_events.SwipeDiagonal)

      Device.hasKeyboard = orig_hasKb
      Device.hasScreenKB = orig_hasScreenKB
      Device.isTouchDevice = orig_isTouch
    end
  )

  it(
    "should get custom screenshot dir and handle chooseFolder dialog",
    function()
      local s = Screenshoter:new({})
      assert.are_equal(s.default_dir, s:getScreenshotDir())

      G_reader_settings:save("screenshot_dir", "/custom/screenshots/")
      assert.are_equal("/custom/screenshots", s:getScreenshotDir())
      G_reader_settings:save("screenshot_dir", nil)

      -- chooseFolder
      local chosen_callback = nil
      local orig_showChoose = filemanagerutil.showChooseDialog
      filemanagerutil.showChooseDialog = function(title, cb, curr, def)
        chosen_callback = cb
      end

      s:chooseFolder()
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

      local s = Screenshoter:new()
      local shot_name = "screenshots/test_shot.png"
      local caller_called = false
      assert.is_true(s:onScreenshot(shot_name, function()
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
      assert.is_true(s:onScreenshot(shot_name, function()
        caller_called = true
      end))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      buttons = shown_dialog.buttons

      -- Button 2: "Set as book cover"
      buttons[1][2].callback()
      assert.is_true(custom_cover_set)

      -- Button 4: "Set as wallpaper"
      assert.is_true(s:onScreenshot(shot_name))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      shown_dialog.buttons[2][2].callback()
      assert.are.equal("image_file", G_reader_settings:read("screensaver_type"))
      assert.are.equal(shot_name, G_reader_settings:read("screensaver_image"))

      -- Button 1: "Delete"
      assert.is_true(s:onScreenshot(shot_name, function()
        caller_called = true
      end))
      shown_dialog = UIManager:getTopmostVisibleWidget()
      shown_dialog.buttons[1][1].callback()
      assert.is_true(caller_called)
      assert.is_true(refresh_path_called)

      -- Dynamic prefix without explicit screenshot_name picks Reader, FileManager, or Screenshot
      shot_files = {}
      assert.is_true(s:onScreenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/Reader_.*%.png$"))

      ReaderUI.instance = nil
      assert.is_true(s:onScreenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/FileManager_.*%.png$"))

      FileManager.instance = nil
      assert.is_true(s:onScreenshot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.truthy(shot_files[#shot_files]:match("/Screenshot_.*%.png$"))

      -- Direct event handlers
      assert.is_true(s:onKeyPressShoot())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.is_true(s:onTapDiagonal())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      assert.is_true(s:onSwipeDiagonal())
      UIManager:close(UIManager:getTopmostVisibleWidget())
      s:onPhysicalKeyboardConnected()
    end
  )

  it(
    "handles modal/fullscreen widgets, ImageViewer TapDiagonal, resize, screensaver, and touch lock",
    function()
      local ButtonDialog = require("ui/widget/buttondialog")
      local ConfirmBox = require("ui/widget/confirmbox")
      local FileManager = require("apps/filemanager/filemanager")
      local Geom = require("ui/geometry")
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
      local cur_w, cur_h = Screen:getWidth(), Screen:getHeight()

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

      local orig_new = Screenshoter.new
      local new_calls = 0
      Screenshoter.new = function(...)
        new_calls = new_calls + 1
        return orig_new(...)
      end

      -- Start from a fresh UIManager screenshoter state (kept private inside UIManager)
      assert.is_nil(UIManager._getScreenshoter)
      assert.is_nil(UIManager._screenshoter)
      UIManager:init()
      assert.are.equal(0, new_calls)

      -- Lazy check: unrelated broadcasts do not instantiate Screenshoter eagerly
      UIManager:broadcastEvent(Event:new("UnrelatedEarlyEvent"))
      assert.are.equal(0, new_calls)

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

      finally(function()
        closeTracked()
        UIManager:setIgnoreTouchInput(false)
        Screenshoter.new = orig_new
        Screen.shot = orig_shot
        Screen.getWidth = orig_get_w
        Screen.getHeight = orig_get_h
        FileManager.instance = orig_fm
        ReaderUI.instance = orig_reader
        Device.screen_saver_mode = orig_ss_mode
        Device.hasKeyboard = orig_has_kb
        Device.hasScreenKB = orig_has_screenkb
        Device.hasKeys = orig_has_keys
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

      -- Base screen widget representing an active UI view on the stack
      local fm = InputContainer:new({
        dimen = Geom:new({ x = 0, y = 0, w = cur_w, h = cur_h }),
      })
      UIManager:show(fm)
      table.insert(opened_widgets, fm)

      -- 1. ConfirmBox (modal=true) must not block TapDiagonal
      local confirm = ConfirmBox:new({ text = "Modal Confirm" })
      UIManager:show(confirm)
      table.insert(opened_widgets, confirm)
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      assert.are.equal(1, #shots)
      assert.are.equal(1, new_calls)
      closeTracked()

      -- 2. ButtonDialog (modal=true) must not block SwipeDiagonal and must stack without crashing
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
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
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
      local info = InfoMessage:new({ text = "Modal Info" })
      UIManager:show(info)
      table.insert(opened_widgets, info)
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      assert.are.equal(3, #shots)
      assert.is_true(UIManager:isWindowWidget(info))
      closeTracked()

      -- 4. TextViewer (modal=true) and Dispatcher Event:new("Screenshot")
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
      local tv = TextViewer:new({ text = "Modal TextViewer" })
      UIManager:show(tv)
      table.insert(opened_widgets, tv)
      UIManager:userInput(Event:new("Screenshot"))
      assert.are.equal(4, #shots)
      assert.is_true(UIManager:isWindowWidget(tv))
      closeTracked()

      -- 5. Touch lock suppresses gestures while keeping KeyPressShoot & Dispatcher Screenshot active
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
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
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
      Device.screen_saver_mode = true
      UIManager:userInput(Event:new("Gesture", {
        ges = "two_finger_tap",
        pos = Geom:new({ x = 50, y = 50, w = 0, h = 0 }),
        time = nextTime(),
      }))
      UIManager:userInput(
        Event:new("KeyPress", Key:new("G", { Alt = true, Shift = true }))
      )
      UIManager:userInput(Event:new("Screenshot"))
      assert.are.equal(5, #shots)
      Device.screen_saver_mode = false
      closeTracked()

      -- 7. ScreenResize updates SwipeDiagonal scale
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
      cur_w, cur_h = cur_w * 2, cur_h * 2
      UIManager:broadcastEvent(
        Event:new("ScreenResize", Geom:new({ w = cur_w, h = cur_h }))
      )
      -- Old diagonal is now too short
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

      -- 8. ImageViewer TapDiagonal delegates to chrome-free save, while KeyPressShoot takes raw screenshot
      UIManager:show(fm)
      table.insert(opened_widgets, fm)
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
      assert.is_nil(shots[8]:match("ImageViewer_.*%.png$"))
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
      assert.are.equal(1, new_calls)
    end
  )
end)
