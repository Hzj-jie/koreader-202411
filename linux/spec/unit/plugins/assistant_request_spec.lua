describe("assistant.koplugin async request runner", function()
  local MockTime, Request, UIManager, WidgetContainer, ffiUtil, gettext, http, socketutil, time
  local host_widget

  local function count_subprocesses()
    local n = 0
    for _ in pairs(ffiUtil.subprocesses) do
      n = n + 1
    end
    return n
  end

  local function drive_until(cond, max_seconds)
    local deadline = os.time() + (max_seconds or 5)
    while not cond() and os.time() <= deadline do
      UIManager:handleInput()
      ffiUtil.usleep(10000)
    end
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    MockTime = require("spec/unit/mock_time")
    Request = require("plugins/assistant.koplugin/request")
    UIManager = require("ui/uimanager")
    WidgetContainer = require("ui/widget/container/widgetcontainer")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
    http = require("socket.http")
    socketutil = require("socketutil")
    time = require("ui/time")
  end)

  teardown(function()
    UIManager:quit()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    UIManager:quit()
    host_widget = WidgetContainer:new({
      dimen = require("device").screen:getSize(),
    })
    UIManager:show(host_widget)
  end)

  after_each(function()
    if host_widget then
      UIManager:close(host_widget)
      host_widget = nil
    end
    UIManager:quit()
  end)

  it(
    "delivers a real forked result including >64 KB payloads with balanced standby guards",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local orig_execute = Request.execute
      local large_body = string.rep("x", 80 * 1024)
      local before_procs = count_subprocesses()
      finally(function()
        Request.execute = orig_execute
        prevent_spy:revert()
        allow_spy:revert()
      end)

      Request.execute = function()
        return { code = 200, body = large_body }
      end

      local got_code, got_body
      local done = false
      local handle = Request.send(
        { url = "https://example.test/v1" },
        function(code, body)
          got_code, got_body = code, body
          done = true
        end
      )

      drive_until(function()
        return done
      end, 5)

      assert.is_true(done)
      assert.are.equal(200, got_code)
      assert.are.equal(large_body, got_body)
      assert.are.equal(before_procs, count_subprocesses())
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
      assert.has_error(function()
        handle.cancel()
      end, "request handle already finished or cancelled")
    end
  )

  it(
    "cancels immediately after send without racing setpgid and rejects double cancel",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local orig_execute = Request.execute
      local before_procs = count_subprocesses()
      finally(function()
        Request.execute = orig_execute
        prevent_spy:revert()
        allow_spy:revert()
      end)

      Request.execute = function()
        ffiUtil.sleep(10)
        return { code = 200, body = "too late" }
      end

      local called = false
      local rounds = 15
      local start = time.monotonic()
      for _ = 1, rounds do
        local handle = Request.send(
          { url = "https://example.test/v1" },
          function()
            called = true
          end
        )
        handle.cancel()
        assert.has_error(function()
          handle.cancel()
        end, "request handle already finished or cancelled")
      end
      assert.is_true(time.to_s(time.since(start)) < 8)
      assert.are.equal(before_procs, count_subprocesses())
      assert.spy(prevent_spy).was.called(rounds)
      assert.spy(allow_spy).was.called(rounds)

      UIManager:handleInput()
      assert.is_false(called)
    end
  )

  it(
    "cancels a steady-state running fork quickly without leaving a zombie or firing callback",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local orig_execute = Request.execute
      local before_procs = count_subprocesses()
      local ready_file = os.tmpname()
      os.remove(ready_file)
      finally(function()
        os.remove(ready_file)
        Request.execute = orig_execute
        prevent_spy:revert()
        allow_spy:revert()
      end)

      Request.execute = function()
        local f = assert(io.open(ready_file, "wb"))
        f:write("ready")
        f:close()
        ffiUtil.sleep(30)
        return { code = 200, body = "too late" }
      end

      local called = false
      local handle = Request.send(
        { url = "https://example.test/v1" },
        function()
          called = true
        end
      )

      local wait_deadline = os.time() + 5
      while os.time() <= wait_deadline do
        local f = io.open(ready_file, "rb")
        if f then
          f:close()
          break
        end
        ffiUtil.usleep(10000)
      end

      local start = time.monotonic()
      handle.cancel()
      assert.is_true(time.to_s(time.since(start)) < 8)
      assert.are.equal(before_procs, count_subprocesses())
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
      assert.has_error(function()
        handle.cancel()
      end, "request handle already finished or cancelled")

      UIManager:handleInput()
      assert.is_false(called)
    end
  )

  it(
    "reports an error cleanly when the forked child exits without writing a payload",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local orig_execute = Request.execute
      local before_procs = count_subprocesses()
      finally(function()
        Request.execute = orig_execute
        prevent_spy:revert()
        allow_spy:revert()
      end)

      Request.execute = function()
        error("simulated child failure")
      end

      local got_code, got_body
      local done = false
      Request.send({ url = "https://example.test/v1" }, function(code, body)
        got_code, got_body = code, body
        done = true
      end)

      drive_until(function()
        return done
      end, 5)

      assert.is_true(done)
      assert.are.equal(
        gettext("Background request failed unexpectedly."),
        got_code
      )
      assert.are.equal("", got_body)
      assert.are.equal(before_procs, count_subprocesses())
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
    end
  )

  it(
    "enforces the parent-side wall-clock deadline and terminates the child quickly",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local orig_execute = Request.execute
      local orig_monotonic = time.monotonic
      local before_procs = count_subprocesses()
      MockTime:install()
      finally(function()
        MockTime:uninstall()
        Request.execute = orig_execute
        prevent_spy:revert()
        allow_spy:revert()
      end)

      Request.execute = function()
        ffiUtil.sleep(30)
        return { code = 200, body = "late" }
      end

      local got_code, got_body
      local done = false
      local wall_start = orig_monotonic()

      Request.send({ url = "https://example.test/v1" }, function(code, body)
        got_code, got_body = code, body
        done = true
      end)

      MockTime:increase(130)
      UIManager:handleInput()

      assert.is_true(done)
      assert.is_true(time.to_s(orig_monotonic() - wall_start) < 8)
      assert.are.equal(gettext("Request timed out."), got_code)
      assert.are.equal("", got_body)
      assert.are.equal(before_procs, count_subprocesses())
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
    end
  )

  it(
    "executes HTTP and HTTPS requests via socket.http with timeouts and Content-Length",
    function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      local captured
      local orig_http = http.request
      finally(function()
        http.request = orig_http
        set_timeout_spy:revert()
        reset_timeout_spy:revert()
      end)

      http.request = function(reqt)
        captured = reqt
        if reqt.url:sub(1, 8) == "https://" then
          reqt.sink('{"ok":true}')
          return 1, 200, {}
        end
        return nil, "connection refused"
      end

      local orig_headers = { ["Content-Type"] = "application/json" }
      local res = Request.execute({
        url = "https://api.example.com/v1/chat/completions",
        method = "POST",
        headers = orig_headers,
        body = '{"a":1}',
      })
      assert.are.equal(200, res.code)
      assert.are.equal('{"ok":true}', res.body)
      assert.are.equal("7", captured.headers["Content-Length"])
      assert.is_nil(orig_headers["Content-Length"])
      assert.spy(set_timeout_spy).was.called_with(socketutil, 60, 120)

      local err_res = Request.execute({
        url = "http://localhost:11434/v1/models",
        method = "GET",
      })
      assert.are.equal("connection refused", err_res.code)
      assert.are.equal("", err_res.body)
      assert.spy(reset_timeout_spy).was.called(2)
    end
  )

  it(
    "fails closed when the forked child returns a non-record or invalid IPC table",
    function()
      local orig_execute = Request.execute
      finally(function()
        Request.execute = orig_execute
      end)

      for _, bad_res in ipairs({ {}, { "not-a-record" }, { code = {}, body = 123 } }) do
        Request.execute = function()
          return bad_res
        end
        local got_code, got_body
        local done = false
        Request.send({ url = "https://example.test/v1" }, function(code, body)
          got_code, got_body = code, body
          done = true
        end)

        drive_until(function()
          return done
        end, 5)

        assert.is_true(done)
        assert.are.equal(
          gettext("Background request failed unexpectedly."),
          got_code
        )
        assert.are.equal("", got_body)
      end
    end
  )
end)
