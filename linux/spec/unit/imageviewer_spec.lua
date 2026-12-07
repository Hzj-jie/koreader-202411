local spy = require("luassert.spy")

describe("ImageViewer", function()
  local ImageViewer
  local UIManager
  local ImageWidget
  local Widget
  local Geom

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    ImageViewer = require("ui/widget/imageviewer")
    UIManager = require("ui/uimanager")
    ImageWidget = require("ui/widget/imagewidget")
    Widget = require("ui/widget/widget")
    Geom = require("ui/geometry")

    local DummyImageWidget = Widget:extend()
    function DummyImageWidget:init()
      self.dimen = Geom:new({ w = 100, h = 100 })
    end
    function DummyImageWidget:getCurrentHeight()
      return 100
    end
    function DummyImageWidget:getCurrentWidth()
      return 100
    end
    function DummyImageWidget:getScaleFactor()
      return 1
    end
    function DummyImageWidget:getOriginalHeight()
      return 100
    end
    function DummyImageWidget:getOriginalWidth()
      return 100
    end
    function DummyImageWidget:getScaleFactorExtrema()
      return 0.5, 2.0
    end
    function DummyImageWidget:getPanByCenterRatio()
      return 0, 0
    end
    function DummyImageWidget:panBy(x, y)
      return true
    end
    function DummyImageWidget:getCurrentDiagonal()
      return 141
    end
    function DummyImageWidget:free() end

    stub(ImageWidget, "new", function(self, _args)
      return DummyImageWidget:new()
    end)
  end)

  teardown(function()
    ImageWidget.new:revert()
  end)

  it("opens image file directly", function()
    spy.on(UIManager, "show")

    ImageViewer:openFile("dummy_image.png")

    assert.spy(UIManager.show).was.called(1)
    local widget = UIManager.show.calls[1].refs[2]
    assert.is_not_nil(widget)
    assert.equal("dummy_image.png", widget.file)

    UIManager:close(widget)
    UIManager.show:revert()
  end)

  it("is modal by default to display on top of other modal windows", function()
    local viewer = ImageViewer:new({ file = "dummy.png" })
    assert.is_true(viewer.modal)
    assert.is_true(viewer:isAlwaysOnTop())
  end)

  it("should handle navigation across image list", function()
    local viewer = ImageViewer:new({
      image = { "img1", "img2", "img3" },
    })

    assert.are.equal(1, viewer._images_list_cur)
    assert.are.equal("img1", viewer.image)

    viewer:onShowPrevImage()
    assert.are.equal(1, viewer._images_list_cur)
    assert.are.equal("img1", viewer.image)

    viewer:onShowNextImage()
    assert.are.equal(2, viewer._images_list_cur)
    assert.are.equal("img2", viewer.image)

    viewer:onShowNextImage()
    assert.are.equal(3, viewer._images_list_cur)
    assert.are.equal("img3", viewer.image)

    viewer:onShowNextImage()
    assert.are.equal(3, viewer._images_list_cur)
    assert.are.equal("img3", viewer.image)

    viewer:onShowPrevImage()
    assert.are.equal(2, viewer._images_list_cur)
    assert.are.equal("img2", viewer.image)
  end)

  it("handles zoom helpers, gestures, and pan/swipe/spread/pinch", function()
    local viewer = ImageViewer:new({
      file = "dummy.png",
      caption = "Test Caption",
      caption_visible = true,
      buttons_visible = true,
    })

    -- Zoom helpers
    viewer:onZoomIn(0.1)
    assert.is_near(1.1, viewer.scale_factor, 1e-6)
    viewer:onZoomOut(0.1)
    assert.is_near(0.99, viewer.scale_factor, 1e-6)
    local Screen = require("device").screen
    local orig_shot = Screen.shot
    local captured_shot
    Screen.shot = function(_, filename)
      captured_shot = filename
    end
    local saved_dialog
    local restored = false
    finally(function()
      Screen.shot = orig_shot
      if saved_dialog then
        UIManager:closeIfShown(saved_dialog)
      end
      if not restored then
        viewer.buttons_visible = true
      end
    end)
    assert.is_nil(viewer.onTapDiagonal)
    viewer:onSaveImageView()
    assert.truthy(captured_shot)
    assert.truthy(captured_shot:match("ImageViewer_.*%.png$"))
    saved_dialog = UIManager:getTopmostVisibleWidget()
    assert.truthy(saved_dialog)
    saved_dialog:onExit()
    restored = true
    assert.is_true(viewer.buttons_visible)

    -- Pan / Gestures
    viewer:panBy(10, -10)
    viewer:onPan(nil, { relative = { x = 5, y = 5 } })
    viewer:onPanRelease(nil, {})

    viewer:onHold(nil, { pos = { x = 50, y = 50 } })
    viewer:onHoldRelease(nil, { pos = { x = 50, y = 50 } })

    viewer:onSwipe(
      nil,
      { direction = "west", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "east", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "north", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "south", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "northeast", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "northwest", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "southeast", distance = 20, pos = { x = 200, y = 200 } }
    )
    viewer:onSwipe(
      nil,
      { direction = "southwest", distance = 20, pos = { x = 200, y = 200 } }
    )
    -- Tap gestures
    viewer:onTap(nil, { pos = Geom:new({ x = 300, y = 400 }) })

    -- Rotate, Scale via button callbacks
    local rotate_btn = viewer.button_table:getButtonById("rotate")
    if rotate_btn and rotate_btn.callback then
      rotate_btn.callback()
    end
    local scale_btn = viewer.button_table:getButtonById("scale_to_fit")
    if scale_btn and scale_btn.callback then
      scale_btn.callback()
    end

    -- Spread & Pinch gestures across all directions
    viewer:onSpread(nil, {
      direction = "vertical",
      distance = 30,
      pos = Geom:new({ x = 50, y = 50 }),
    })
    viewer:onSpread(nil, {
      direction = "horizontal",
      distance = 30,
      pos = Geom:new({ x = 50, y = 50 }),
    })
    viewer:onSpread(nil, {
      direction = "diagonal",
      distance = 30,
      pos = Geom:new({ x = 50, y = 50 }),
    })

    viewer:onPinch(nil, {
      direction = "vertical",
      distance = 20,
      pos = Geom:new({ x = 50, y = 50 }),
    })
    viewer:onPinch(nil, {
      direction = "horizontal",
      distance = 20,
      pos = Geom:new({ x = 50, y = 50 }),
    })
    viewer:onPinch(nil, {
      direction = "diagonal",
      distance = 20,
      pos = Geom:new({ x = 50, y = 50 }),
    })

    -- MultiSwipe
    assert.is_true(viewer:onMultiSwipe())

    -- Exit & Close
    assert.is_true(viewer:onExit())
    viewer:onClose()

    -- Registry
    local mock_registry = {
      addAuxProvider = function(self, prov)
        if prov.enabled_func then
          prov.enabled_func("test.png")
        end
        if prov.callback then
          prov.callback("test.png")
        end
      end,
      isImageFile = function(self, f)
        return true
      end,
    }
    ImageViewer:register(mock_registry)
  end)

  it("dismisses from UIManager on Back key press", function()
    local Blitbuffer = require("ffi/blitbuffer")
    local Key = require("device/key")
    local bb = Blitbuffer.new(100, 100)
    local viewer = ImageViewer:new({
      image = bb,
      image_disposable = true,
      file = nil,
    })
    UIManager:show(viewer)
    assert.is_true(UIManager:isWindowWidget(viewer))
    viewer:onKeyPress(Key:new("Back", {}))
    assert.is_false(UIManager:isWindowWidget(viewer))
  end)
end)
