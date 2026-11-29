describe("assistant.koplugin async request runner", function()
  local Request, UIManager, WidgetContainer, ffiUtil, gettext, http, https, socketutil
  local host_widget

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

    Request = require("plugins/assistant.koplugin/request")
    UIManager = require("ui/uimanager")
    WidgetContainer = require("ui/widget/container/widgetcontainer")
    ffiUtil = require("ffi/util")
    gettext = require("gettext")
    http = require("socket.http")
    https = require("ssl.https")
    socketutil = require("socketutil")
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
      local large_body = string.rep("x", 80 * 1024)
      local got_code, got_body, got_err
      local done = false

      local handle = Request.runSubProcess(function()
        return { code = 200, body = large_body }
      end, function(code, body, err)
        got_code, got_body, got_err = code, body, err
        done = true
      end, { poll_interval = 0.02 })

      drive_until(function()
        return done
      end, 5)

      assert.is_true(done)
      assert.are.equal(200, got_code)
      assert.are.equal(large_body, got_body)
      assert.is_nil(got_err)
      assert.is_nil(ffiUtil.subprocesses[handle.pid])
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
      assert.has_error(function()
        handle.cancel()
      end)

      prevent_spy:revert()
      allow_spy:revert()
    end
  )

  it(
    "cancels a running real fork, leaves no subprocess entry, never fires callback, and rejects double cancel",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local ready_file = string.format(
        "/tmp/ko_assistant_ready_%d_%d",
        os.time(),
        math.random(100000)
      )
      os.remove(ready_file)

      local called = false
      local handle = Request.runSubProcess(function()
        local f = assert(io.open(ready_file, "wb"))
        f:write("ready")
        f:close()
        ffiUtil.sleep(30)
        return { code = 200, body = "too late" }
      end, function()
        called = true
      end, { poll_interval = 0.05 })

      -- Wait until the child is running (past setpgid) before cancelling.
      local wait_deadline = os.time() + 5
      while os.time() <= wait_deadline do
        local f = io.open(ready_file, "rb")
        if f then
          f:close()
          break
        end
        ffiUtil.usleep(10000)
      end
      os.remove(ready_file)

      handle.cancel()
      assert.is_nil(ffiUtil.subprocesses[handle.pid])
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)
      assert.has_error(function()
        handle.cancel()
      end)

      UIManager:handleInput()
      assert.is_false(called)

      prevent_spy:revert()
      allow_spy:revert()
    end
  )

  it(
    "reports an error cleanly when the forked child exits without writing a payload",
    function()
      local prevent_spy = spy.on(UIManager, "preventStandby")
      local allow_spy = spy.on(UIManager, "allowStandby")
      local got_code, got_body, got_err
      local done = false

      local handle = Request.runSubProcess(function()
        error("simulated child failure")
      end, function(code, body, err)
        got_code, got_body, got_err = code, body, err
        done = true
      end, { poll_interval = 0.02 })

      drive_until(function()
        return done
      end, 5)

      assert.is_true(done)
      assert.is_nil(got_code)
      assert.are.equal("", got_body)
      assert.are.equal(gettext("Background request failed unexpectedly."), got_err)
      assert.is_nil(ffiUtil.subprocesses[handle.pid])
      assert.spy(prevent_spy).was.called(1)
      assert.spy(allow_spy).was.called(1)

      prevent_spy:revert()
      allow_spy:revert()
    end
  )

  it("enforces the parent-side wall-clock deadline and reaps the child", function()
    local prevent_spy = spy.on(UIManager, "preventStandby")
    local allow_spy = spy.on(UIManager, "allowStandby")
    local ready_file = string.format(
      "/tmp/ko_assistant_deadline_%d_%d",
      os.time(),
      math.random(100000)
    )
    os.remove(ready_file)

    local got_code, got_err
    local done = false
    local handle = Request.runSubProcess(function()
      local f = assert(io.open(ready_file, "wb"))
      f:write("ready")
      f:close()
      ffiUtil.sleep(30)
      return { code = 200, body = "late" }
    end, function(code, _, err)
      got_code, got_err = code, err
      done = true
    end, { poll_interval = 0.05, deadline_sec = 0.25 })

    drive_until(function()
      return done
    end, 5)
    os.remove(ready_file)

    assert.is_true(done)
    assert.is_nil(got_code)
    assert.are.equal(gettext("Request timed out."), got_err)
    assert.is_nil(ffiUtil.subprocesses[handle.pid])
    assert.spy(prevent_spy).was.called(1)
    assert.spy(allow_spy).was.called(1)

    prevent_spy:revert()
    allow_spy:revert()
  end)

  it(
    "executes HTTP and HTTPS requests with configured timeouts and Content-Length",
    function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      local captured
      local orig_https = https.request
      local orig_http = http.request

      https.request = function(reqt)
        captured = reqt
        reqt.sink('{"ok":true}')
        return 1, 200, {}
      end
      http.request = function()
        return nil, "connection refused"
      end

      local ok, err = pcall(function()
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
        assert
          .spy(set_timeout_spy)
          .was.called_with(socketutil, 60, 120)

        local err_res = Request.execute({
          url = "http://localhost:11434/v1/models",
          method = "GET",
        }, 15, 30)
        assert.are.equal("connection refused", err_res.code)
        assert.are.equal("", err_res.body)
        assert
          .spy(set_timeout_spy)
          .was.called_with(socketutil, 15, 30)
        assert.spy(reset_timeout_spy).was.called(2)
      end)

      https.request = orig_https
      http.request = orig_http
      set_timeout_spy:revert()
      reset_timeout_spy:revert()
      assert.is_true(ok, err)
    end
  )
end)
