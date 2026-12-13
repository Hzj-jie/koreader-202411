describe("DateTimeWidget module", function()
  local DateTimeWidget

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    DateTimeWidget = require("ui/widget/datetimewidget")
  end)

  describe("Initialization", function()
    it("should initialize date/time picker widget", function()
      local widget = DateTimeWidget:new({
        hour = 10,
        min = 30,
        ok_text = "Set time",
        title_text = "Set time",
      })
      assert.is_table(widget)
    end)

    it(
      "schedules in-place picker repaints when DateTimeWidget is shown",
      function()
        local UIManager = require("ui/uimanager")
        local logger = require("logger")
        local orig_warn = logger.warn
        local warnings = {}
        logger.warn = function(...)
          table.insert(warnings, table.concat({ ... }, " "))
          return orig_warn(...)
        end
        local widget
        finally(function()
          logger.warn = orig_warn
          if widget and UIManager:isWindowWidget(widget) then
            UIManager:close(widget)
          end
          UIManager._window_stack = {}
          UIManager._dirty = {}
          UIManager._task_queue = {}
        end)

        widget = DateTimeWidget:new({
          hour = 12,
          min = 30,
          title_text = "Time",
        })
        UIManager:show(widget)
        UIManager:forceRepaint()
        assert.are.same({}, UIManager._dirty)

        widget.hour_widget.frame[1][1][1].callback()
        assert.are.equal(13, widget.hour_widget:getValue())
        assert.is_true(UIManager._dirty[widget.hour_widget])
        UIManager:forceRepaint()

        assert.are.same({}, warnings)
      end
    )
  end)
end)
