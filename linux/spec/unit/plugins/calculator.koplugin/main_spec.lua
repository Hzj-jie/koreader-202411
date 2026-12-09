describe("Calculator plugin main module", function()
  local Calculator, DataStorage, UIManager
  local orig_reader_settings

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    DataStorage = require("datastorage")
    UIManager = require("ui/uimanager")
    orig_reader_settings = _G.G_reader_settings

    _G.G_reader_settings = require("luasettings"):extend({ data = {} })

    Calculator = require("plugins/calculator.koplugin/main")
  end)

  teardown(function()
    _G.G_reader_settings = orig_reader_settings
  end)

  describe("Initialization & Properties", function()
    it("should set default calculator properties and modes", function()
      assert.is_table(Calculator)
      assert.are.equal(Calculator.name, "calculator")
      assert.is_table(Calculator.angle_modes)
      assert.is_table(Calculator.number_formats)
    end)

    it("should populate main menu items", function()
      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local calc = Calculator:new({
        ui = mock_ui,
      })

      local menu_items = {}
      calc:addToMainMenu(menu_items)
      assert.is_table(menu_items.calculator)
    end)

    it("should register dispatcher actions", function()
      local Dispatcher = require("dispatcher")
      local gettext = require("gettext")
      local register_stub = stub(Dispatcher, "registerAction")
      finally(function()
        register_stub:revert()
      end)

      local mock_ui = {
        menu = {
          registerToMainMenu = function() end,
        },
      }
      local calc = Calculator:new({
        ui = mock_ui,
      })
      calc:onDispatcherRegisterActions()
      assert.stub(register_stub).was_called_with(
        Dispatcher,
        "show_calculator",
        {
          category = "none",
          event = "CalculatorStart",
          title = gettext("Calculator"),
          device = true,
        }
      )
    end)
  end)
end)
