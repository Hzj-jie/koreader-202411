describe("PerceptionExpander plugin module", function()
  local PerceptionExpander, DataStorage, UIManager, LuaSettings, Blitbuffer, Screen
  local settings_path

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    DataStorage = require("datastorage")
    UIManager = require("ui/uimanager")
    LuaSettings = require("luasettings")
    Blitbuffer = require("ffi/blitbuffer")
    Screen = require("device").screen

    settings_path = DataStorage:getSettingsDir() .. "/perception_expander.lua"
    PerceptionExpander = require("plugins/perceptionexpander.koplugin/main")
  end)

  teardown(function()
    os.remove(settings_path)
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    os.remove(settings_path)
  end)

  after_each(function()
    os.remove(settings_path)
  end)

  it("should initialize PerceptionExpander plugin", function()
    local registered_menu = false
    local registered_view = false
    local mock_ui = {
      menu = {
        registerToMainMenu = function()
          registered_menu = true
        end,
      },
      view = {
        registerViewModule = function()
          registered_view = true
        end,
      },
      doc_settings = LuaSettings:extend({
        data = { partial_md5_checksum = "legacy_md5" },
      }),
    }

    local inst = PerceptionExpander:new({ ui = mock_ui })
    inst:init()

    assert.is_table(inst)
    assert.are.equal("perceptionexpander", inst.name)
    assert.is_false(registered_menu)
    assert.is_false(registered_view)

    mock_ui.doc_props = { title = "Book" }
    inst:init()
    assert.is_false(registered_menu)
    assert.is_false(registered_view)

    mock_ui.ready = function()
      return false
    end
    inst:init()
    assert.is_false(registered_menu)
    assert.is_false(registered_view)

    mock_ui.ready = function()
      return true
    end
    inst:init()
    assert.is_true(registered_menu)
    assert.is_true(registered_view)
  end)

  it("should create and update UI in portrait and landscape modes", function()
    local inst = PerceptionExpander:new({
      ui = {
        menu = { registerToMainMenu = function() end },
        view = { registerViewModule = function() end },
      },
    })
    inst:init()
    inst.is_enabled = true
    inst:createUI(false)

    assert.is_table(inst[1])
    assert.is_table(inst.left_line)
    assert.is_table(inst.right_line)

    -- Test paintTo
    local bb = Blitbuffer.new(600, 800)
    assert.is_true(inst:unpainted())
    inst:paintTo(bb, 10, 20)
    assert.is_false(inst:unpainted())
    assert.are.equal(10, rawget(inst.dimen, "x"))
    assert.are.equal(20, rawget(inst.dimen, "y"))

    -- Test resetLayout
    inst:resetLayout()
    assert.is_table(inst[1])
  end)

  it(
    "should add main menu item, toggle enable, and show settings/about",
    function()
      local mock_ui = {
        menu = { registerToMainMenu = function() end },
        view = { registerViewModule = function() end },
      }
      local inst = PerceptionExpander:new({ ui = mock_ui })
      inst:init()

      local menu_items = {}
      inst:addToMainMenu(menu_items)

      local sub_items =
        menu_items.speed_reading_module_perception_expander.sub_item_table
      assert.is_table(sub_items)
      assert.are.equal(3, #sub_items)

      -- 1. Toggle Enable
      assert.is_false(sub_items[1].checked_func())
      sub_items[1].callback()
      assert.is_true(inst.is_enabled)

      -- 2. Open Settings dialog
      local shown_widget
      local orig_show = UIManager.show
      local orig_close = UIManager.close
      UIManager.show = function(self_uim, w)
        shown_widget = w
      end
      UIManager.close = function() end

      sub_items[2].callback()
      assert.is_table(shown_widget)
      assert.is_table(shown_widget.buttons)

      -- Cancel button
      shown_widget.buttons[1][1].callback()

      -- Apply button
      shown_widget.getFields = function()
        return { "3", "0.15", "5", "50" }
      end
      shown_widget.buttons[1][2].callback()
      assert.are.equal(3, inst.line_thickness)
      assert.are.equal(0.15, inst.margin)
      assert.are.equal(0.5, inst.line_color_intensity)
      assert.are.equal(50, inst.shift_each_pages)

      -- 3. About dialog
      sub_items[3].callback()
      assert.is_table(shown_widget)

      UIManager.show = orig_show
      UIManager.close = orig_close
    end
  )

  it("should handle onPageUpdate and auto-shift margins", function()
    local inst = PerceptionExpander:new({
      ui = {
        menu = { registerToMainMenu = function() end },
        view = { registerViewModule = function() end },
      },
    })
    inst:init()
    inst.is_enabled = true
    inst.shift_each_pages = 2
    inst.page_counter = 0
    inst.margin = 0.1
    inst:createUI(false)

    -- Page 1: increments counter to 1
    inst:onPageUpdate(1)
    assert.are.equal(1, inst.page_counter)

    -- Page 2: increments counter to 2
    inst:onPageUpdate(2)
    assert.are.equal(2, inst.page_counter)

    -- Page 3: reaches threshold (>= 2), shifts margin and resets counter to 0
    inst:onPageUpdate(3)
    assert.are.equal(0, inst.page_counter)
    assert.is_true(inst.margin > 0.1)

    -- Disabled: returns early
    inst.is_enabled = false
    inst:onPageUpdate(4)
  end)

  it(
    "should not cumulatively shrink margin on repeated createUI in landscape mode",
    function()
      local inst = PerceptionExpander:new({
        ui = {
          menu = { registerToMainMenu = function() end },
          view = { registerViewModule = function() end },
        },
      })
      inst:init()
      inst.is_enabled = true

      local orig_mode = Screen.getScreenMode
      Screen.getScreenMode = function()
        return "landscape"
      end
      finally(function()
        Screen.getScreenMode = orig_mode
      end)

      inst.margin = 0.1
      inst:createUI(false)
      local initial_landscape_margin = inst.margin

      -- Calling resetLayout / createUI again in landscape should not shrink margin again
      inst:resetLayout()
      assert.are.equal(initial_landscape_margin, inst.margin)
    end
  )

  it(
    "validates and repairs corrupted perception_expander settings via LuaSettings.checkSchema",
    function()
      local util = require("util")
      util.writeToFile(
        [[return {
  ["is_enabled"] = true,
  ["line_thick"] = "bad",
  ["margin"] = 0/0,
  ["line_color_intensity"] = "bad",
  ["shift_each_pages"] = "bad",
  ["page_counter"] = "bad",
  ["extra_key"] = "keep",
}
]],
        settings_path
      )

      local inst = PerceptionExpander:new({
        ui = {
          menu = { registerToMainMenu = function() end },
          view = { registerViewModule = function() end },
        },
      })
      inst:init()

      assert.is_true(inst.is_enabled)
      assert.are.equal(2, inst.line_thickness)
      assert.are.equal(0.1, inst.margin)
      assert.are.equal(0.3, inst.line_color_intensity)
      assert.are.equal(100, inst.shift_each_pages)
      assert.are.equal(0, inst.page_counter)
      assert.are.equal("keep", inst.settings:read("extra_key"))

      local bad_bool = LuaSettings:open(settings_path)
      bad_bool:save("is_enabled", "bad")
      bad_bool:flush()

      local inst2 = PerceptionExpander:new({
        ui = {
          menu = { registerToMainMenu = function() end },
          view = { registerViewModule = function() end },
        },
      })
      inst2:init()
      assert.is_false(inst2.is_enabled)
      assert.is_false(inst2.settings:read("is_enabled"))
    end
  )

  it(
    "scales rendered line_thickness by Screen DPI while keeping setting unscaled",
    function()
      local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
      finally(function()
        Screen:setDPI(orig_dpi)
      end)

      local inst = PerceptionExpander:new({
        ui = {
          menu = { registerToMainMenu = function() end },
          view = { registerViewModule = function() end },
        },
      })
      inst:init()
      inst.is_enabled = true

      Screen:setDPI(160)
      inst:createUI(false)
      assert.are.equal(2, inst.line_thickness)
      assert.are.equal(2, inst.left_line.dimen.w)
      assert.are.equal(2, inst.right_line.dimen.w)

      Screen:setDPI(320)
      inst:createUI(false)
      assert.are.equal(2, inst.line_thickness)
      assert.are.equal(4, inst.left_line.dimen.w)
      assert.are.equal(4, inst.right_line.dimen.w)
      assert.are.equal(4, inst.left_line[1].dimen.w)
    end
  )
end)
