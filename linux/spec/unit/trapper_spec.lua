describe("Trapper module", function()
  local Trapper
  local UIManager
  local Widget
  local logger

  setup(function()
    require("commonrequire")
    Trapper = require("ui/trapper")
    UIManager = require("ui/uimanager")
    Widget = require("ui/widget/widget")
    logger = require("logger")
  end)

  before_each(function()
    Trapper:reset()
    Trapper.current_widget = nil
  end)

  it("should initialize Trapper module", function()
    assert.is_table(Trapper)
    assert.is_function(Trapper.wrap)
    assert.is_function(Trapper.isWrapped)
    assert.is_function(Trapper.clear)
    assert.is_function(Trapper.reset)
    assert.is_function(Trapper.setPausedText)
    assert.is_function(Trapper.info)
    assert.is_function(Trapper.confirm)
    assert.is_function(Trapper.dismissablePopen)
    assert.is_function(Trapper.dismissableRunInSubprocess)
  end)

  describe("wrapping and state management", function()
    it(
      "should execute wrapped functions successfully and manage standby state",
      function()
        local prevent_spy = spy.on(UIManager, "preventStandby")
        local allow_spy = spy.on(UIManager, "allowStandby")
        local executed = false

        local ok, result = Trapper:wrap(function()
          executed = true
          assert.is_true(Trapper:isWrapped())
        end)

        assert.is_true(ok)
        assert.is_true(result)
        assert.is_true(executed)
        assert.spy(prevent_spy).was.called(1)
        assert.spy(allow_spy).was.called(1)

        prevent_spy:revert()
        allow_spy:revert()
      end
    )

    it(
      "should catch and log errors in wrapped functions while resetting standby and scheduling nextTick error",
      function()
        local prevent_spy = spy.on(UIManager, "preventStandby")
        local allow_spy = spy.on(UIManager, "allowStandby")
        local err_called = false
        local orig_err = logger.err
        logger.err = function(...)
          err_called = true
          orig_err(...)
        end
        local next_tick_action = nil
        local orig_nextTick = UIManager.nextTick
        UIManager.nextTick = function(_, action)
          next_tick_action = action
        end

        local ok, result = Trapper:wrap(function()
          error("test wrapped error")
        end)

        assert.is_true(ok)
        assert.is_false(result)
        assert.spy(prevent_spy).was.called(1)
        assert.spy(allow_spy).was.called(1)
        assert.is_true(err_called)
        assert.is_function(next_tick_action)
        assert.has_error(next_tick_action)

        UIManager.nextTick = orig_nextTick
        prevent_spy:revert()
        allow_spy:revert()
        logger.err = orig_err
      end
    )

    it(
      "should report isWrapped correctly depending on execution context",
      function()
        assert.is_false(Trapper:isWrapped())
        Trapper:wrap(function()
          assert.is_true(Trapper:isWrapped())
        end)
        assert.is_false(Trapper:isWrapped())
      end
    )

    it("should set and reset paused text", function()
      -- Unwrapped setPausedText does nothing
      Trapper:setPausedText("Custom Paused", "Custom Abort", "Custom Continue")
      assert.is_nil(Trapper.paused_text)

      -- Wrapped setPausedText sets fields
      Trapper:wrap(function()
        Trapper:setPausedText(
          "Custom Paused",
          "Custom Abort",
          "Custom Continue"
        )
      end)

      assert.is_same("Custom Paused", Trapper.paused_text)
      assert.is_same("Custom Abort", Trapper.paused_abort_text)
      assert.is_same("Custom Continue", Trapper.paused_continue_text)

      Trapper:reset()
      assert.is_nil(Trapper.paused_text)
      assert.is_nil(Trapper.paused_abort_text)
      assert.is_nil(Trapper.paused_continue_text)
    end)

    it("should clear current widget on clear and reset when wrapped", function()
      local close_spy = spy.on(UIManager, "close")
      local repaint_spy = spy.on(UIManager, "forceRepaint")

      local dummy_widget = Widget:new({})
      Trapper.current_widget = dummy_widget

      -- Unwrapped clear does nothing
      Trapper:clear()
      assert.is_same(dummy_widget, Trapper.current_widget)

      -- Wrapped clear closes widget and repaints
      Trapper:wrap(function()
        Trapper:clear()
      end)

      assert.is_nil(Trapper.current_widget)
      assert.spy(close_spy).was.called()
      assert.spy(repaint_spy).was.called()

      close_spy:revert()
      repaint_spy:revert()
    end)
  end)

  describe("info method", function()
    it("should log and return true when called unwrapped", function()
      local info_spy = spy.on(logger, "info")
      local ret = Trapper:info("Unwrapped info message")
      assert.is_true(ret)
      assert.spy(info_spy).was.called()
      info_spy:revert()
    end)

    it("should create and show InfoMessage when called wrapped", function()
      local show_spy = spy.on(UIManager, "show")
      local repaint_spy = spy.on(UIManager, "forceRepaint")

      Trapper:wrap(function()
        local res = Trapper:info("First message")
        assert.is_true(res)
        assert.is_not_nil(Trapper.current_widget)
        assert.is_true(Trapper.current_widget.is_infomessage)
        assert.is_same("First message", Trapper.current_widget.text)
      end)

      assert.spy(show_spy).was.called()
      assert.spy(repaint_spy).was.called()

      show_spy:revert()
      repaint_spy:revert()
    end)

    it(
      "should replace existing InfoMessage after timeout when not dismissed",
      function()
        local orig_scheduleIn = UIManager.scheduleIn

        Trapper:wrap(function()
          Trapper:info("Message 1")
          local widget1 = Trapper.current_widget

          -- Second call to info: should schedule go_on_func
          -- We trigger scheduled go_on_func manually
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end

          local res = Trapper:info("Message 2")
          assert.is_true(res)
          assert.is_not_nil(Trapper.current_widget)
          assert.is_not_same(widget1, Trapper.current_widget)
          assert.is_same("Message 2", Trapper.current_widget.text)
        end)

        UIManager.scheduleIn = orig_scheduleIn
      end
    )

    it(
      "should handle dismissal and resume on continue with custom paused text",
      function()
        local orig_scheduleIn = UIManager.scheduleIn
        local orig_unschedule = UIManager.unschedule
        local orig_show = UIManager.show
        local orig_close = UIManager.close
        local orig_forceRepaint = UIManager.forceRepaint
        finally(function()
          UIManager.scheduleIn = orig_scheduleIn
          UIManager.unschedule = orig_unschedule
          UIManager.show = orig_show
          UIManager.close = orig_close
          UIManager.forceRepaint = orig_forceRepaint
          Trapper:clear()
          Trapper:reset()
        end)

        local abort_box
        UIManager.show = function(_, widget)
          if widget.ok_callback and widget.cancel_callback then
            abort_box = widget
          end
        end
        UIManager.close = function(_, widget) end
        UIManager.forceRepaint = function(_) end
        UIManager.unschedule = function(_, cb) end

        local scheduled_cb
        UIManager.scheduleIn = function(_, delay, callback)
          scheduled_cb = callback
        end

        local res1, res2
        local first_widget
        Trapper:wrap(function()
          Trapper:setPausedText(
            "Custom Pause",
            "Custom Abort",
            "Custom Continue"
          )
          res1 = Trapper:info("Step 1")
          first_widget = Trapper.current_widget
          res2 = Trapper:info("Step 2")
        end)

        assert.is_true(res1)
        assert.is_not_nil(first_widget)
        assert.is_true(first_widget.is_infomessage)
        assert.is_not_nil(scheduled_cb)

        -- Dismiss the first InfoMessage
        first_widget.dismiss_callback()

        assert.is_not_nil(abort_box)
        assert.are.equal("Custom Pause", abort_box.text)
        assert.are.equal("Custom Abort", abort_box.ok_text)
        assert.are.equal("Custom Continue", abort_box.cancel_text)

        -- Tap cancel_callback (Continue)
        abort_box.cancel_callback()

        assert.is_true(res2)
        assert.is_not_nil(Trapper.current_widget)
        assert.are.equal("Step 2", Trapper.current_widget.text)
      end
    )

    it(
      "should handle dismissal and abort on ok_callback closing current widget and abort box",
      function()
        local orig_scheduleIn = UIManager.scheduleIn
        local orig_unschedule = UIManager.unschedule
        local orig_show = UIManager.show
        local orig_close = UIManager.close
        local orig_forceRepaint = UIManager.forceRepaint
        finally(function()
          UIManager.scheduleIn = orig_scheduleIn
          UIManager.unschedule = orig_unschedule
          UIManager.show = orig_show
          UIManager.close = orig_close
          UIManager.forceRepaint = orig_forceRepaint
          Trapper:clear()
          Trapper:reset()
        end)

        local abort_box
        local closed_widgets = {}
        UIManager.show = function(_, widget)
          if widget.ok_callback and widget.cancel_callback then
            abort_box = widget
          end
        end
        UIManager.close = function(_, widget)
          table.insert(closed_widgets, widget)
        end
        UIManager.forceRepaint = function(_) end
        UIManager.unschedule = function(_, cb) end

        local scheduled_cb
        UIManager.scheduleIn = function(_, delay, callback)
          scheduled_cb = callback
        end

        local res1, res2
        local first_widget
        Trapper:wrap(function()
          Trapper:setPausedText(
            "Custom Pause",
            "Custom Abort",
            "Custom Continue"
          )
          res1 = Trapper:info("Step 1")
          first_widget = Trapper.current_widget
          res2 = Trapper:info("Step 2")
        end)

        assert.is_true(res1)
        assert.is_not_nil(first_widget)
        assert.is_true(first_widget.is_infomessage)
        assert.is_not_nil(scheduled_cb)

        -- Dismiss the first InfoMessage
        first_widget:onTapClose()
        first_widget:onClose()

        assert.is_not_nil(abort_box)
        assert.are.equal("Custom Pause", abort_box.text)
        assert.are.equal("Custom Abort", abort_box.ok_text)
        assert.are.equal("Custom Continue", abort_box.cancel_text)

        -- Tap OK button (Abort)
        abort_box[1][1][1][1][3].buttons[1][2].callback()

        assert.is_false(res2)
        local closed_abort = false
        local closed_info = false
        for _, w in ipairs(closed_widgets) do
          if w == abort_box then
            closed_abort = true
          end
          if w == first_widget then
            closed_info = true
          end
        end
        assert.is_true(closed_abort)
        assert.is_true(closed_info)
      end
    )

    it(
      "should perform fast refresh when fast_refresh is true and resumed via go_on_func",
      function()
        local Screen = require("device").screen
        local refresh_spy = spy.on(Screen, "refreshUI")
        local orig_scheduleIn = UIManager.scheduleIn
        local orig_show = UIManager.show
        local orig_close = UIManager.close
        local orig_forceRepaint = UIManager.forceRepaint
        finally(function()
          refresh_spy:revert()
          UIManager.scheduleIn = orig_scheduleIn
          UIManager.show = orig_show
          UIManager.close = orig_close
          UIManager.forceRepaint = orig_forceRepaint
          Trapper:clear()
          Trapper:reset()
        end)

        local scheduled_cb
        UIManager.scheduleIn = function(_, delay, callback)
          scheduled_cb = callback
        end
        UIManager.forceRepaint = function(_) end

        local res1, res2
        Trapper:wrap(function()
          res1 = Trapper:info("Initial")
          res2 = Trapper:info("Updated Fast", true)
        end)

        assert.is_true(res1)
        assert.is_not_nil(scheduled_cb)

        -- Resume coroutine past yield via go_on_func
        scheduled_cb()

        assert.is_true(res2)
        assert.is_not_nil(Trapper.current_widget)
        assert.are.equal("Updated Fast", Trapper.current_widget.text)
        assert.spy(refresh_spy).was.called()
      end
    )
  end)

  describe("confirm method", function()
    it("should return true when called unwrapped", function()
      local info_spy = spy.on(logger, "info")
      local res = Trapper:confirm("Are you sure?")
      assert.is_true(res)
      assert.spy(info_spy).was.called()
      info_spy:revert()
    end)

    it("should show ConfirmBox and return true when OK is tapped", function()
      local orig_show = UIManager.show

      Trapper:wrap(function()
        UIManager.show = function(_, widget)
          if widget.ok_callback then
            widget.ok_callback()
          end
        end

        local res = Trapper:confirm("Proceed?", "No", "Yes")
        assert.is_true(res)
      end)

      UIManager.show = orig_show
    end)

    it(
      "should show ConfirmBox and return false when Cancel is tapped",
      function()
        local orig_show = UIManager.show

        Trapper:wrap(function()
          UIManager.show = function(_, widget)
            if widget.cancel_callback then
              widget.cancel_callback()
            end
          end

          local res = Trapper:confirm("Proceed?", "No", "Yes")
          assert.is_false(res)
        end)

        UIManager.show = orig_show
      end
    )

    it(
      "should close pre-existing widget before displaying ConfirmBox",
      function()
        local close_spy = spy.on(UIManager, "close")
        local orig_show = UIManager.show

        Trapper:wrap(function()
          Trapper:info("Existing info message")
          local info_widget = Trapper.current_widget

          UIManager.show = function(_, widget)
            if widget.ok_callback then
              widget.ok_callback()
            end
          end

          Trapper:confirm("Question?")
          assert.spy(close_spy).was.called_with(UIManager, info_widget)
        end)

        close_spy:revert()
        UIManager.show = orig_show
      end
    )
  end)

  describe("dismissablePopen method", function()
    it("should execute blocking io.popen when unwrapped", function()
      local warn_spy = spy.on(logger, "warn")
      local ok, output = Trapper:dismissablePopen("echo 'hello trapper'")
      assert.is_true(ok)
      assert.is_string(output)
      assert.is_not_nil(output:find("hello trapper"))
      assert.spy(warn_spy).was.called()
      warn_spy:revert()
    end)

    it(
      "should execute dismissablePopen inside coroutine with string widget",
      function()
        local show_spy = spy.on(UIManager, "show")
        local close_spy = spy.on(UIManager, "close")
        local orig_scheduleIn = UIManager.scheduleIn

        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end

          local ok, output =
            Trapper:dismissablePopen("echo 'coroutine popen'", "Running...")
          assert.is_true(ok)
          assert.is_string(output)
          assert.is_not_nil(output:find("coroutine popen"))
        end)

        show_spy:revert()
        close_spy:revert()
        UIManager.scheduleIn = orig_scheduleIn
      end
    )

    it("should handle dismissal in dismissablePopen", function()
      local orig_scheduleIn = UIManager.scheduleIn
      local orig_show = UIManager.show
      finally(function()
        UIManager.scheduleIn = orig_scheduleIn
        UIManager.show = orig_show
        Trapper:clear()
        Trapper:reset()
      end)

      Trapper:wrap(function()
        local test_widget
        UIManager.show = function(_, widget)
          test_widget = widget
        end

        UIManager.scheduleIn = function(_, delay, callback)
          if test_widget and test_widget.dismiss_callback then
            test_widget.dismiss_callback()
          end
        end

        local ok, output =
          Trapper:dismissablePopen("sleep 5; echo 'done'", "Dismiss me")
        assert.is_false(ok)
        assert.is_nil(output)
      end)
    end)

    it(
      "should support table, boolean and nil trap_widget options in dismissablePopen",
      function()
        local orig_scheduleIn = UIManager.scheduleIn

        -- Test with table widget
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local custom_widget = { dismiss_callback = nil }
          local ok, output =
            Trapper:dismissablePopen("echo 'table widget'", custom_widget)
          assert.is_true(ok)
          assert.is_not_nil(output:find("table widget"))
        end)

        -- Test with nil (resend_event = true)
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local ok, output = Trapper:dismissablePopen("echo 'nil widget'", nil)
          assert.is_true(ok)
          assert.is_not_nil(output:find("nil widget"))
        end)

        -- Test with false (resend_event = false)
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local ok, output =
            Trapper:dismissablePopen("echo 'false widget'", false)
          assert.is_true(ok)
          assert.is_not_nil(output:find("false widget"))
        end)

        UIManager.scheduleIn = orig_scheduleIn
      end
    )
  end)

  describe("dismissableRunInSubprocess method", function()
    it("should execute task in-process when unwrapped", function()
      local warn_spy = spy.on(logger, "warn")
      local run_count = 0
      local ok, res = Trapper:dismissableRunInSubprocess(function()
        run_count = run_count + 1
        return "done"
      end, "Processing...")

      assert.is_true(ok)
      assert.is_same(1, run_count)
      assert.is_same("done", res)
      assert.spy(warn_spy).was.called()
      warn_spy:revert()
    end)

    it(
      "should execute task in subprocess returning simple string when wrapped",
      function()
        local orig_scheduleIn = UIManager.scheduleIn

        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end

          local ok, res = Trapper:dismissableRunInSubprocess(function()
            return "subprocess result string"
          end, "Working...", true)

          assert.is_true(ok)
          assert.is_same("subprocess result string", res)
        end)

        UIManager.scheduleIn = orig_scheduleIn
      end
    )

    it(
      "should execute task in subprocess returning complex table when wrapped",
      function()
        local orig_scheduleIn = UIManager.scheduleIn

        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end

          local ok, a, b = Trapper:dismissableRunInSubprocess(function()
            return { key = "val" }, 123
          end, "Working...", false)

          assert.is_true(ok)
          assert.is_table(a)
          assert.is_same("val", a.key)
          assert.is_same(123, b)
        end)

        UIManager.scheduleIn = orig_scheduleIn
      end
    )

    it(
      "should handle widget parameters (table, string, nil, false) in dismissableRunInSubprocess",
      function()
        local orig_scheduleIn = UIManager.scheduleIn

        -- String widget
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local ok, res = Trapper:dismissableRunInSubprocess(function()
            return "s"
          end, "Text Widget", true)
          assert.is_true(ok)
          assert.is_same("s", res)
        end)

        -- Table widget
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local custom_widget = {}
          local ok, res = Trapper:dismissableRunInSubprocess(function()
            return "t"
          end, custom_widget, true)
          assert.is_true(ok)
          assert.is_same("t", res)
        end)

        -- nil widget
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local ok, res = Trapper:dismissableRunInSubprocess(function()
            return "n"
          end, nil, true)
          assert.is_true(ok)
          assert.is_same("n", res)
        end)

        -- false widget
        Trapper:wrap(function()
          UIManager.scheduleIn = function(_, delay, callback)
            callback()
          end
          local ok, res = Trapper:dismissableRunInSubprocess(function()
            return "f"
          end, false, true)
          assert.is_true(ok)
          assert.is_same("f", res)
        end)

        UIManager.scheduleIn = orig_scheduleIn
      end
    )

    it("should handle dismissal in dismissableRunInSubprocess", function()
      local ffiutil = require("ffi/util")
      local orig_term = ffiutil.terminateSubProcess
      local orig_scheduleIn = UIManager.scheduleIn
      local orig_show = UIManager.show

      Trapper:wrap(function()
        local test_widget
        UIManager.show = function(_, widget)
          test_widget = widget
        end

        UIManager.scheduleIn = function(_, delay, callback)
          if test_widget and test_widget.dismiss_callback then
            test_widget.dismiss_callback()
          end
        end

        local term_called = false
        ffiutil.terminateSubProcess = function(pid)
          term_called = true
        end

        local ok, res = Trapper:dismissableRunInSubprocess(function()
          local start = os.time()
          while os.time() - start < 2 do
          end
          return "never reached"
        end, "Cancel me", true)

        assert.is_false(ok)
        assert.is_nil(res)
        assert.is_true(term_called)
      end)

      ffiutil.terminateSubProcess = orig_term
      UIManager.scheduleIn = orig_scheduleIn
      UIManager.show = orig_show
    end)
  end)
end)

describe("Trapper confirmation, pause, and popen edge cases", function()
  local Trapper = require("ui/trapper")
  local UIManager = require("ui/uimanager")
  local ffiutil = require("ffi/util")
  local buffer = require("string.buffer")

  it("should handle setPausedText and confirm dialog", function()
    local shown_confirm
    local orig_show = UIManager.show
    UIManager.show = function(self, w)
      shown_confirm = w
    end

    Trapper:wrap(function()
      Trapper:setPausedText("Pause Title", "Abort Now", "Keep Going")
      assert.are_equal("Pause Title", Trapper.paused_text)
      assert.are_equal("Abort Now", Trapper.paused_abort_text)
      assert.are_equal("Keep Going", Trapper.paused_continue_text)

      UIManager.scheduleIn = function(_, _, cb)
        if shown_confirm and shown_confirm.ok_callback then
          shown_confirm.ok_callback()
        end
      end
      local ans = Trapper:confirm("Are you sure?", "Yes", "No")
      assert.is_true(ans)
    end)

    UIManager.show = orig_show
  end)

  it("should handle info widget text update", function()
    Trapper:wrap(function()
      local ok = Trapper:info("Initial Text")
      assert.is_true(ok)
      assert.is_not_nil(Trapper.current_widget)
      Trapper:info("Updated Text", true)
    end)
    Trapper:clear()
  end)

  it("should handle collect_and_clean callbacks for dismissed popen", function()
    local orig_scheduleIn = UIManager.scheduleIn
    local scheduled_callbacks = {}
    UIManager.scheduleIn = function(_, delay, cb)
      table.insert(scheduled_callbacks, cb)
    end

    Trapper:wrap(function()
      local custom_widget = { dismiss_callback = nil }
      -- Trigger dismiss immediately
      UIManager.scheduleIn = function(_, delay, cb)
        custom_widget.dismiss_callback()
      end

      local ok, out =
        Trapper:dismissablePopen("echo 'dismissed'", custom_widget)
      assert.is_false(ok)
      assert.is_nil(out)
    end)

    UIManager.scheduleIn = orig_scheduleIn
  end)

  it(
    "should handle dismissableRunInSubprocess with various return types and warnings",
    function()
      local orig_scheduleIn = UIManager.scheduleIn
      local orig_runInSubProcess = ffiutil.runInSubProcess
      local orig_readAllFromFD = ffiutil.readAllFromFD
      local orig_isSubProcessDone = ffiutil.isSubProcessDone
      local orig_getNonBlockingReadSize = ffiutil.getNonBlockingReadSize

      -- 1. Task returning non-string when task_returns_simple_string is true
      Trapper:wrap(function()
        UIManager.scheduleIn = function(_, delay, cb)
          cb()
        end
        local ok, res = Trapper:dismissableRunInSubprocess(function()
          return 12345 -- not a string
        end, "Checking...", true)
        assert.is_true(ok)
      end)

      -- 2. Task returning non-serializable object (e.g. function)
      Trapper:wrap(function()
        UIManager.scheduleIn = function(_, delay, cb)
          cb()
        end
        local ok, res = Trapper:dismissableRunInSubprocess(function()
          return function() end -- not serializable
        end, "Checking...", false)
        assert.is_true(ok)
      end)

      -- 3. Subprocess done without output
      Trapper:wrap(function()
        UIManager.scheduleIn = function(_, delay, cb)
          cb()
        end
        ffiutil.isSubProcessDone = function()
          return true
        end
        ffiutil.getNonBlockingReadSize = function()
          return 0
        end
        ffiutil.readAllFromFD = function()
          return ""
        end

        local ok, res = Trapper:dismissableRunInSubprocess(
          function() end,
          false,
          true
        )
        assert.is_true(ok)
        assert.is_nil(res)
      end)

      -- 4. Malformed serialized data handling
      Trapper:wrap(function()
        UIManager.scheduleIn = function(_, delay, cb)
          cb()
        end
        ffiutil.isSubProcessDone = function()
          return true
        end
        ffiutil.getNonBlockingReadSize = function()
          return 10
        end
        ffiutil.readAllFromFD = function()
          return "not_valid_msgpack_binary"
        end

        local ok, res = Trapper:dismissableRunInSubprocess(
          function() end,
          false,
          false
        )
        assert.is_true(ok)
        assert.is_nil(res)
      end)

      -- 5. Subprocess output read while process still alive (scheduled cleanup)
      Trapper:wrap(function()
        local done_state = false
        local cleanup_cb
        UIManager.scheduleIn = function(_, delay, cb)
          cleanup_cb = cb
          cb()
        end
        ffiutil.isSubProcessDone = function()
          return done_state
        end
        ffiutil.getNonBlockingReadSize = function()
          return 5
        end
        ffiutil.readAllFromFD = function()
          return buffer.encode({ "hello" })
        end

        local ok, res = Trapper:dismissableRunInSubprocess(function()
          return "hello"
        end, false, false)
        assert.is_true(ok)
        assert.are_equal("hello", res)

        -- Trigger cleanup callback while still alive, then when done
        if cleanup_cb then
          cleanup_cb()
          done_state = true
          cleanup_cb()
        end
      end)

      -- 6. Dismissed subprocess collect_and_clean callback
      Trapper:wrap(function()
        local custom_widget = {}
        local cleanup_cb
        UIManager.scheduleIn = function(_, delay, cb)
          cleanup_cb = cb
        end

        -- Trigger dismissal
        local old_term = ffiutil.terminateSubProcess
        ffiutil.terminateSubProcess = function() end

        -- Yield and trigger dismiss_callback
        local co = coroutine.running()
        UIManager.scheduleIn = function(_, delay, cb)
          custom_widget.dismiss_callback()
        end

        local ok, res = Trapper:dismissableRunInSubprocess(function()
          return "x"
        end, custom_widget, true)
        assert.is_false(ok)

        -- Run collect_and_clean branches
        ffiutil.isSubProcessDone = function()
          return false
        end
        ffiutil.getNonBlockingReadSize = function()
          return 1
        end
        if cleanup_cb then
          cleanup_cb()
        end
        ffiutil.isSubProcessDone = function()
          return true
        end
        if cleanup_cb then
          cleanup_cb()
        end

        ffiutil.terminateSubProcess = old_term
      end)

      ffiutil.isSubProcessDone = orig_isSubProcessDone
      ffiutil.getNonBlockingReadSize = orig_getNonBlockingReadSize
      ffiutil.readAllFromFD = orig_readAllFromFD
      ffiutil.runInSubProcess = orig_runInSubProcess
      UIManager.scheduleIn = orig_scheduleIn
    end
  )

  describe("Defect verifications", function()
    it(
      "should ensure Trapper.current_widget is cleared after user abort",
      function()
        local orig_scheduleIn = UIManager.scheduleIn
        local orig_unschedule = UIManager.unschedule
        local orig_show = UIManager.show
        local orig_close = UIManager.close
        local orig_forceRepaint = UIManager.forceRepaint
        finally(function()
          UIManager.scheduleIn = orig_scheduleIn
          UIManager.unschedule = orig_unschedule
          UIManager.show = orig_show
          UIManager.close = orig_close
          UIManager.forceRepaint = orig_forceRepaint
          Trapper:clear()
          Trapper:reset()
        end)

        local abort_box
        UIManager.show = function(_, widget)
          if widget.ok_callback and widget.cancel_callback then
            abort_box = widget
          end
        end
        UIManager.close = function(_, widget) end
        UIManager.forceRepaint = function(_) end
        UIManager.unschedule = function(_, cb) end

        local scheduled_cb
        UIManager.scheduleIn = function(_, delay, callback)
          scheduled_cb = callback
        end

        Trapper:reset()
        Trapper.current_widget = nil

        local first_widget
        local res1, res2
        local current_after_abort
        Trapper:wrap(function()
          res1 = Trapper:info("Step 1")
          first_widget = Trapper.current_widget
          res2 = Trapper:info("Step 2")
          current_after_abort = Trapper.current_widget
        end)

        assert.is_true(res1)
        assert.is_not_nil(first_widget)
        assert.is_not_nil(scheduled_cb)

        first_widget.dismiss_callback()
        assert.is_not_nil(abort_box)
        abort_box.ok_callback()

        assert.is_false(res2)
        assert.is_nil(current_after_abort)
      end
    )

    it(
      "should ensure dismissableRunInSubprocess returns nil when subprocess exits with no output",
      function()
        local ffiutil = require("ffi/util")
        local orig_isSubProcessDone = ffiutil.isSubProcessDone
        local orig_getNonBlockingReadSize = ffiutil.getNonBlockingReadSize
        local orig_readAllFromFD = ffiutil.readAllFromFD
        local orig_runInSubProcess = ffiutil.runInSubProcess
        local orig_scheduleIn = UIManager.scheduleIn

        finally(function()
          ffiutil.isSubProcessDone = orig_isSubProcessDone
          ffiutil.getNonBlockingReadSize = orig_getNonBlockingReadSize
          ffiutil.readAllFromFD = orig_readAllFromFD
          ffiutil.runInSubProcess = orig_runInSubProcess
          UIManager.scheduleIn = orig_scheduleIn
          Trapper:clear()
          Trapper:reset()
        end)

        ffiutil.runInSubProcess = function()
          return 1234
        end
        ffiutil.isSubProcessDone = function()
          return true
        end
        ffiutil.getNonBlockingReadSize = function()
          return 0
        end
        ffiutil.readAllFromFD = function()
          return ""
        end

        local scheduled_cb
        UIManager.scheduleIn = function(_, delay, callback)
          scheduled_cb = callback
        end

        Trapper:reset()
        Trapper.current_widget = nil

        local ok, res
        Trapper:wrap(function()
          ok, res = Trapper:dismissableRunInSubprocess(function()
            return ""
          end, false, true)
        end)

        assert.is_not_nil(scheduled_cb)
        scheduled_cb()

        assert.is_true(ok)
        assert.is_nil(res)
      end
    )

    it(
      "aborts info and runs sequential Trapper:confirm dialogs with real UIManager without FixMe warnings",
      function()
        local warn_spy = spy.on(require("logger"), "warn")
        local orig_scheduleIn = UIManager.scheduleIn
        local scheduled_cb
        local info_current_after_abort = "unset"
        local confirm_current_after_first = "unset"
        finally(function()
          warn_spy:revert()
          UIManager.scheduleIn = orig_scheduleIn
          Trapper:clear()
          Trapper:reset()
          UIManager:quit()
        end)

        UIManager.scheduleIn = function(_, _, cb)
          scheduled_cb = cb
        end

        Trapper:reset()
        Trapper.current_widget = nil

        local info_res, confirm1_res, confirm2_res
        Trapper:wrap(function()
          Trapper:info("Initial task")
          info_res = Trapper:info("Long task")
          info_current_after_abort = Trapper.current_widget
          confirm1_res = Trapper:confirm("Proceed first?", "No", "Yes")
          confirm_current_after_first = Trapper.current_widget
          confirm2_res = Trapper:confirm("Proceed second?", "No", "Yes")
        end)

        assert.is_not_nil(scheduled_cb)
        -- Dismiss InfoMessage cleanly via onTapClose then abort via real abort ConfirmBox button.
        local info_widget =
          UIManager._window_stack[#UIManager._window_stack].widget
        info_widget:onTapClose()
        local abort_box =
          UIManager._window_stack[#UIManager._window_stack].widget
        abort_box[1][1][1][1][3].buttons[1][2].callback()
        assert.is_false(info_res)
        assert.is_nil(info_current_after_abort)

        -- Tap Yes on first ConfirmBox, then Yes on second ConfirmBox.
        local box1 = UIManager._window_stack[#UIManager._window_stack].widget
        box1[1][1][1][1][3].buttons[1][2].callback()
        assert.is_true(confirm1_res)
        assert.is_nil(confirm_current_after_first)

        local box2 = UIManager._window_stack[#UIManager._window_stack].widget
        box2[1][1][1][1][3].buttons[1][2].callback()
        assert.is_true(confirm2_res)
        assert.is_nil(Trapper.current_widget)

        for _, call in ipairs(warn_spy.calls) do
          assert.is_nil(tostring(call.vals[1]):match("FixMe"))
        end
      end
    )
  end)
end)
