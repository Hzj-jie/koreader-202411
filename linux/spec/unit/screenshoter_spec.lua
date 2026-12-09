local stub = require("luassert.stub")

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
          if not UIManager:isWindowWidget(readerui) then
            UIManager:show(readerui)
          end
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
    assert.is_nil(readerui.screenshot)
    local orig_dir = G_reader_settings:read("screenshot_dir")
    local created_path
    finally(function()
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        if top ~= readerui then
          UIManager:close(top)
        else
          UIManager:close(readerui)
          ReaderUI.instance = readerui
        end
      end
      UIManager:quit()
      G_reader_settings:save("screenshot_dir", orig_dir)
      if created_path then
        os.remove(created_path)
      end
    end)

    G_reader_settings:save("screenshot_dir", "screenshots")
    readerui:handleEvent(
      Event:new("SetRotationMode", Screen.DEVICE_ROTATED_UPRIGHT)
    )
    UIManager:quit()
    UIManager:show(readerui)
    UIManager:run()
    UIManager:broadcastEvent(Event:new("Screenshot"))
    for entry in lfs.dir("screenshots") do
      if entry:match("^Reader_.*%.png$") then
        created_path = "screenshots/" .. entry
        break
      end
    end
    assert.truthy(created_path)
    assert.truthy(lfs.attributes(created_path, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.are_not.equal(readerui, dialog)
    UIManager:close(dialog)
    UIManager:close(readerui)
    -- We haven't torn it down yet
    ReaderUI.instance = readerui
    UIManager:quit()
  end)

  it("should get screenshot in landscape", function()
    local orig_dir = G_reader_settings:read("screenshot_dir")
    local created_path
    finally(function()
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        if top ~= readerui then
          UIManager:close(top)
        else
          UIManager:close(readerui)
          ReaderUI.instance = readerui
        end
      end
      UIManager:quit()
      G_reader_settings:save("screenshot_dir", orig_dir)
      if created_path then
        os.remove(created_path)
      end
    end)

    G_reader_settings:save("screenshot_dir", "screenshots")
    readerui:handleEvent(
      Event:new("SetRotationMode", Screen.DEVICE_ROTATED_CLOCKWISE)
    )
    UIManager:quit()
    UIManager:show(readerui)
    UIManager:run()
    UIManager:broadcastEvent(Event:new("Screenshot"))
    for entry in lfs.dir("screenshots") do
      if entry:match("^Reader_.*%.png$") then
        created_path = "screenshots/" .. entry
        break
      end
    end
    assert.truthy(created_path)
    assert.truthy(lfs.attributes(created_path, "mode"))
    local dialog = UIManager._window_stack[#UIManager._window_stack].widget
    assert.are_not.equal(readerui, dialog)
    UIManager:close(dialog)
    UIManager:close(readerui)
    -- We haven't torn it down yet
    ReaderUI.instance = readerui
    UIManager:quit()
  end)

  it(
    "should expose stateless helper API and derive prefixes dynamically",
    function()
      local FileManager = require("apps/filemanager/filemanager")
      local orig_reader = ReaderUI.instance
      local orig_fm = FileManager.instance
      local shot_paths = {}
      local shot_stub, show_stub, refresh_stub
      finally(function()
        if refresh_stub then
          refresh_stub:revert()
        end
        if show_stub then
          show_stub:revert()
        end
        if shot_stub then
          shot_stub:revert()
        end
        ReaderUI.instance = orig_reader
        FileManager.instance = orig_fm
      end)

      assert.is_nil(Screenshoter.new)
      assert.is_nil(Screenshoter.init)
      assert.is_nil(Screenshoter.onScreenshot)
      assert.is_nil(Screenshoter.onKeyPressShoot)
      assert.is_nil(Screenshoter.onTapDiagonal)
      assert.is_nil(Screenshoter.onSwipeDiagonal)
      assert.is_function(Screenshoter.screenshot)
      assert.is_function(Screenshoter.getScreenshotDir)
      assert.is_function(Screenshoter.chooseFolder)

      shot_stub = stub(Screen, "shot", function(_, path)
        table.insert(shot_paths, path)
      end)
      show_stub = stub(UIManager, "show")
      refresh_stub = stub(UIManager, "scheduleRefresh")

      ReaderUI.instance = readerui
      FileManager.instance = nil
      assert.is_true(Screenshoter:screenshot())

      ReaderUI.instance = readerui
      FileManager.instance = { file_chooser = {} }
      assert.is_true(Screenshoter:screenshot())

      ReaderUI.instance = nil
      FileManager.instance = { file_chooser = {} }
      assert.is_true(Screenshoter:screenshot())

      ReaderUI.instance = nil
      FileManager.instance = nil
      assert.is_true(Screenshoter:screenshot())

      assert.are.equal(4, #shot_paths)
      assert.truthy(
        shot_paths[1]:match("/Reader_%d%d%d%d%-%d%d%-%d%d_%d%d%d%d%d%d%.png$")
      )
      assert.truthy(
        shot_paths[2]:match("/Reader_%d%d%d%d%-%d%d%-%d%d_%d%d%d%d%d%d%.png$")
      )
      assert.truthy(
        shot_paths[3]:match(
          "/FileManager_%d%d%d%d%-%d%d%-%d%d_%d%d%d%d%d%d%.png$"
        )
      )
      assert.truthy(
        shot_paths[4]:match(
          "/Screenshot_%d%d%d%d%-%d%d%-%d%d_%d%d%d%d%d%d%.png$"
        )
      )
    end
  )

  it(
    "should get custom screenshot dir and handle chooseFolder dialog",
    function()
      local orig_dir = G_reader_settings:read("screenshot_dir")
      local orig_showChoose = filemanagerutil.showChooseDialog
      finally(function()
        filemanagerutil.showChooseDialog = orig_showChoose
        G_reader_settings:save("screenshot_dir", orig_dir)
      end)

      G_reader_settings:save("screenshot_dir", nil)
      assert.are_equal(
        Screenshoter.default_dir,
        Screenshoter:getScreenshotDir()
      )

      G_reader_settings:save("screenshot_dir", "/custom/screenshots/")
      assert.are_equal("/custom/screenshots", Screenshoter:getScreenshotDir())
      G_reader_settings:save("screenshot_dir", nil)

      -- chooseFolder
      local chosen_callback = nil
      filemanagerutil.showChooseDialog = function(_title, cb, _curr, _def)
        chosen_callback = cb
      end

      Screenshoter:chooseFolder()
      assert.is_not_nil(chosen_callback)
      chosen_callback("/new/screenshots")
      assert.are_equal(
        "/new/screenshots",
        G_reader_settings:read("screenshot_dir")
      )
    end
  )

  it(
    "should trigger all dialog button callbacks and Reader/FileManager integration",
    function()
      local FileManager = require("apps/filemanager/filemanager")
      local orig_reader = ReaderUI.instance
      local orig_fm = FileManager.instance
      local orig_type = G_reader_settings:read("screensaver_type")
      local orig_image = G_reader_settings:read("screensaver_image")
      local shot_name = "screenshots/test_shot.png"
      local shot_cover = "screenshots/test_shot_cover.png"
      local shot_delete = "screenshots/test_shot_delete.png"

      finally(function()
        while #UIManager._window_stack > 0 do
          UIManager:close(
            UIManager._window_stack[#UIManager._window_stack].widget
          )
        end
        ReaderUI.instance = orig_reader
        FileManager.instance = orig_fm
        G_reader_settings:save("screensaver_type", orig_type)
        G_reader_settings:save("screensaver_image", orig_image)
        os.remove(shot_name)
        os.remove(shot_cover)
        os.remove(shot_delete)
      end)

      local custom_cover_set = false
      local refreshed = 0
      local caller_called = false

      ReaderUI.instance = {
        document = { file = "book.epub" },
        bookinfo = {
          setCustomCoverFromImage = function(_, f, img)
            custom_cover_set = (f == "book.epub" and img == shot_cover)
          end,
        },
      }
      FileManager.instance = {
        file_chooser = {
          path = "screenshots",
          refreshPath = function()
            refreshed = refreshed + 1
          end,
        },
      }

      assert.is_true(Screenshoter:screenshot(shot_name, function()
        caller_called = true
      end))
      assert.truthy(lfs.attributes(shot_name, "mode"))

      local dialog = UIManager._window_stack[#UIManager._window_stack].widget
      assert.is_table(dialog)
      assert.is_true(dialog.buttons[1][2].enabled)

      -- Button 3: "View" opens ImageViewer child widget
      dialog.buttons[2][1].callback()
      local viewer = UIManager._window_stack[#UIManager._window_stack].widget
      assert.are_not.equal(dialog, viewer)
      assert.are_equal(shot_name, viewer.file)

      -- Button 4: "Set as wallpaper" saves settings and closes dialog + child ImageViewer
      dialog.buttons[2][2].callback()
      assert.are_equal("image_file", G_reader_settings:read("screensaver_type"))
      assert.are_equal(shot_name, G_reader_settings:read("screensaver_image"))
      assert.is_true(caller_called)
      assert.are.equal(1, refreshed)
      assert.is_false(UIManager:isWindowWidget(dialog))
      assert.is_false(UIManager:isWindowWidget(viewer))

      -- Button 2: "Set as book cover" uses ReaderUI.instance and removes screenshot
      assert.is_true(Screenshoter:screenshot(shot_cover))
      local cover_dialog =
        UIManager._window_stack[#UIManager._window_stack].widget
      cover_dialog.buttons[1][2].callback()
      assert.is_true(custom_cover_set)
      assert.is_nil(lfs.attributes(shot_cover, "mode"))
      assert.are.equal(2, refreshed)

      -- Without open book, "Set as book cover" is disabled and Delete removes screenshot
      ReaderUI.instance = nil
      assert.is_true(Screenshoter:screenshot(shot_delete))
      local delete_dialog =
        UIManager._window_stack[#UIManager._window_stack].widget
      assert.is_false(delete_dialog.buttons[1][2].enabled)
      delete_dialog.buttons[1][1].callback()
      assert.is_nil(lfs.attributes(shot_delete, "mode"))
      assert.are.equal(3, refreshed)
    end
  )
end)
