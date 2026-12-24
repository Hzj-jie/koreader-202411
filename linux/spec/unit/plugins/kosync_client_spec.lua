describe("KOSyncClient plugin module", function()
  local KOSyncClient, NetworkMgr, http, ltn12, socketutil
  local T, gettext
  local is_online
  local orig_http_request

  local function writeResponseBody(sink, body)
    assert.are.equal(1, ltn12.pump.all(ltn12.source.string(body), sink))
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
    T = require("ffi/util").template
    gettext = require("gettext")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    NetworkMgr = require("ui/network/manager")
    http = require("socket.http")
    ltn12 = require("ltn12")
    socketutil = require("socketutil")
    KOSyncClient = require("plugins/kosync.koplugin/KOSyncClient")

    orig_http_request = http.request
    is_online = true
    stub(NetworkMgr, "isOnline", function()
      return is_online
    end)
  end)

  after_each(function()
    http.request = orig_http_request
    NetworkMgr.isOnline:revert()
    socketutil:reset_timeout()
    package.unload("plugins/kosync.koplugin/KOSyncClient")
  end)

  it("should instantiate KOSyncClient instance", function()
    local init_called = false
    local client = KOSyncClient:new({
      init = function()
        init_called = true
      end,
    })
    assert.is_true(init_called)
    assert.are.equal(KOSyncClient, getmetatable(client).__index)

    local client_default = KOSyncClient:new()
    assert.are.equal(KOSyncClient, getmetatable(client_default).__index)
    assert.are.equal("https://kosync-server.duckdns.org", client_default.base_url)

    local client_no_init = KOSyncClient:new({ init = false })
    assert.are.equal(KOSyncClient, getmetatable(client_no_init).__index)
    assert.is_nil(client_no_init.base_url)

    local called = false
    http.request = function()
      called = true
      return 1, 200
    end
    local ok_no_init, err_no_init = pcall(function()
      client_no_init:authorize("u1", "hash1")
    end)
    assert.is_false(ok_no_init)
    assert.is_truthy(err_no_init:find("KOSyncClient: not initialized", 1, true))
    assert.is_false(called)
  end)

  it("should initialize KOSyncClient with default and custom URLs", function()
    local default_client = KOSyncClient:new()
    assert.is_nil(default_client.custom_url)
    assert.are.equal("https://kosync-server.duckdns.org", default_client.base_url)
    assert.is_nil(default_client.service_spec)

    local custom_client = KOSyncClient:new({
      custom_url = "https://custom.sync.server:8080/",
    })
    assert.are.equal("https://custom.sync.server:8080/", custom_client.custom_url)
    assert.are.equal("https://custom.sync.server:8080", custom_client.base_url)

    local ipv6_client = KOSyncClient:new({
      custom_url = "https://[::1]:8080/",
    })
    assert.are.equal("https://[::1]:8080", ipv6_client.base_url)

    for _, bad_url in ipairs({
      "invalid_url",
      "ftp://custom.sync.server:8080",
      "https://",
      123,
      "https://custom.sync.server?q=1",
      "https://custom.sync.server#frag",
      "https://custom.sync.server:abc",
      "https://custom.sync.server:0x10",
      "https://custom.sync.server:",
    }) do
      assert.has_error(function()
        KOSyncClient:new({ custom_url = bad_url })
      end)
    end
  end)

  describe("register", function()
    it("sends POST /users/create with AUTH_TIMEOUTS and returns true on 201", function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      finally(function()
        set_timeout_spy:revert()
        reset_timeout_spy:revert()
      end)
      local recorded_req

      http.request = function(req)
        recorded_req = req
        assert.are.equal(5, socketutil.block_timeout)
        assert.are.equal(10, socketutil.total_timeout)
        writeResponseBody(req.sink, '{"username":"u1"}')
        return 1, 201
      end

      local client = KOSyncClient:new({ custom_url = "https://custom.sync.server:8080" })
      local ok, body = client:register("u1", "hash1")

      assert.is_true(ok)
      assert.are.same({ username = "u1" }, body)
      assert.are.equal("POST", recorded_req.method)
      assert.are.equal("https://custom.sync.server:8080/users/create", recorded_req.url)
      assert.is_nil(recorded_req.headers["x-auth-user"])
      assert.spy(set_timeout_spy).was_called_with(socketutil, 5, 10)
      assert.spy(reset_timeout_spy).was_called(1)
    end)

    it(
      "returns false with decoded error body, HTTP status fallback, or Retry-After suffix on non-201 responses",
      function()
        http.request = function(req)
          writeResponseBody(req.sink, '{"message":"Username is already registered."}')
          return 1, 409
        end

        local client = KOSyncClient:new()
        local ok, body = client:register("u1", "hash1")
        assert.is_false(ok)
        assert.are.same({ message = "Username is already registered." }, body)

        http.request = function(req)
          writeResponseBody(req.sink, "Bad Gateway")
          return 1, 502
        end
        local ok_text, body_text = client:register("u1", "hash1")
        assert.is_false(ok_text)
        assert.are.equal("Bad Gateway", body_text)

        http.request = function()
          return 1, 500
        end
        local ok_empty, body_empty = client:register("u1", "hash1")
        assert.is_false(ok_empty)
        assert.are.equal("HTTP 500", body_empty)

        http.request = function(req)
          writeResponseBody(req.sink, "{}")
          return 1, 500
        end
        local ok_empty_json, body_empty_json = client:register("u1", "hash1")
        assert.is_false(ok_empty_json)
        assert.are.equal("HTTP 500", body_empty_json)

        http.request = function(req)
          writeResponseBody(req.sink, '{"message":"   "}')
          return 1, 500
        end
        local ok_blank_msg, body_blank_msg = client:register("u1", "hash1")
        assert.is_false(ok_blank_msg)
        assert.are.equal("HTTP 500", body_blank_msg)

        http.request = function(req)
          writeResponseBody(req.sink, '{"message":"Too many requests","extra":1}')
          return 1, 429, { ["Retry-After"] = " 45 " }
        end
        local ok_429_json, body_429_json = client:register("u1", "hash1")
        assert.is_false(ok_429_json)
        assert.are.same(
          { message = T(gettext("%1 (retry in %2s)"), "Too many requests", "45"), extra = 1 },
          body_429_json
        )

        http.request = function()
          return 1, 429, { ["retry-after"] = "30" }
        end
        local ok_429_empty, body_429_empty = client:register("u1", "hash1")
        assert.is_false(ok_429_empty)
        assert.are.equal(T(gettext("%1 (retry in %2s)"), "HTTP 429", "30"), body_429_empty)

        http.request = function(req)
          writeResponseBody(req.sink, "Slow down")
          return 1, 429, { ["RETRY-AFTER"] = "15" }
        end
        local ok_429_text, body_429_text = client:register("u1", "hash1")
        assert.is_false(ok_429_text)
        assert.are.equal(T(gettext("%1 (retry in %2s)"), "Slow down", "15"), body_429_text)

        local orig_retry_tr = gettext.translation["%1 (retry in %2s)"]
        gettext.translation["%1 (retry in %2s)"] = "%1 (%2s)"
        finally(function()
          gettext.translation["%1 (retry in %2s)"] = orig_retry_tr
        end)
        local ok_429_l10n, body_429_l10n = client:register("u1", "hash1")
        assert.is_false(ok_429_l10n)
        assert.are.equal("Slow down (15s)", body_429_l10n)

        http.request = function(req)
          writeResponseBody(req.sink, "Service Unavailable")
          return 1, 503, { ["Retry-After"] = "60" }
        end
        local ok_503, body_503 = client:register("u1", "hash1")
        assert.is_false(ok_503)
        assert.are.equal("Service Unavailable", body_503)

        http.request = function(req)
          writeResponseBody(req.sink, '"Rate limited"')
          return 1, 503
        end
        local ok_json_str, body_json_str = client:register("u1", "hash1")
        assert.is_false(ok_json_str)
        assert.are.equal("Rate limited", body_json_str)
      end
    )

    it("returns false with error string on transport errors or malformed 201 JSON", function()
      http.request = function()
        return nil, "timeout"
      end

      local client = KOSyncClient:new()
      local ok, body = client:register("u1", "hash1")
      assert.is_false(ok)
      assert.are.equal("timeout", body)

      http.request = function()
        return nil, "   "
      end
      local ok_ws, body_ws = client:register("u1", "hash1")
      assert.is_false(ok_ws)
      assert.is_nil(body_ws)

      http.request = function(req)
        writeResponseBody(req.sink, "{bad json")
        return 1, 201
      end
      local ok_bad, body_bad = client:register("u1", "hash1")
      assert.is_false(ok_bad)
      assert.are.equal(gettext("Invalid server response"), body_bad)

      local orig_invalid_tr = gettext.translation["Invalid server response"]
      gettext.translation["Invalid server response"] = "Bad JSON response"
      finally(function()
        gettext.translation["Invalid server response"] = orig_invalid_tr
      end)
      local ok_bad_l10n, body_bad_l10n = client:register("u1", "hash1")
      assert.is_false(ok_bad_l10n)
      assert.are.equal("Bad JSON response", body_bad_l10n)
    end)

    it("returns false and offline when network is offline", function()
      is_online = false
      local called = false
      http.request = function()
        called = true
        return 1, 201
      end

      local client = KOSyncClient:new()
      local ok, err = client:register("u1", "hash1")
      assert.is_false(ok)
      assert.are.equal("offline", err)
      assert.is_false(called)
    end)
  end)

  describe("authorize", function()
    it("sends GET /users/auth with auth headers and AUTH_TIMEOUTS", function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      finally(function()
        set_timeout_spy:revert()
        reset_timeout_spy:revert()
      end)
      local recorded_req

      http.request = function(req)
        recorded_req = req
        writeResponseBody(req.sink, '{"authorized":"OK"}')
        return 1, 200
      end

      local client = KOSyncClient:new()
      local ok, body = client:authorize("u1", "hash1")

      assert.is_true(ok)
      assert.are.same({ authorized = "OK" }, body)
      assert.are.equal("GET", recorded_req.method)
      assert.are.equal("https://kosync-server.duckdns.org/users/auth", recorded_req.url)
      assert.are.equal("u1", recorded_req.headers["x-auth-user"])
      assert.are.equal("hash1", recorded_req.headers["x-auth-key"])
      assert.spy(set_timeout_spy).was_called_with(socketutil, 5, 10)
      assert.spy(reset_timeout_spy).was_called(1)
    end)

    it("returns false when authorization returns non-200 or transport error", function()
      http.request = function(req)
        writeResponseBody(req.sink, '{"message":"Unauthorized"}')
        return 1, 401
      end

      local client = KOSyncClient:new()
      local ok, body = client:authorize("u1", "bad")
      assert.is_false(ok)
      assert.are.same({ message = "Unauthorized" }, body)

      http.request = function()
        return nil, "closed"
      end
      local ok_net, body_net = client:authorize("u1", "bad")
      assert.is_false(ok_net)
      assert.are.equal("closed", body_net)
    end)

    it("resets timeouts and rethrows unexpected errors from http.request", function()
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      finally(function()
        reset_timeout_spy:revert()
      end)
      http.request = function()
        error("unexpected failure")
      end

      local client = KOSyncClient:new()
      assert.has_error(function()
        client:authorize("u1", "hash1")
      end)
      assert.spy(reset_timeout_spy).was_called(1)
      assert.are.equal(socketutil.DEFAULT_BLOCK_TIMEOUT, socketutil.block_timeout)
      assert.are.equal(socketutil.DEFAULT_TOTAL_TIMEOUT, socketutil.total_timeout)
    end)

    it("enforces socketutil total_timeout on response sink", function()
      local orig_os_time = os.time
      local fake_now = 100
      os.time = function()
        return fake_now
      end
      finally(function()
        os.time = orig_os_time
      end)

      local sink_err
      http.request = function(req)
        assert.are.equal(1, req.sink('{"ok":'))
        fake_now = 111
        local res, err = req.sink('true}')
        assert.is_nil(res)
        sink_err = err
        return nil, err
      end

      local client = KOSyncClient:new()
      local ok, body = client:authorize("u1", "hash1")
      assert.is_false(ok)
      assert.are.equal(socketutil.SINK_TIMEOUT_CODE, body)
      assert.are.equal(socketutil.SINK_TIMEOUT_CODE, sink_err)
    end)

    it("returns false and offline when network is offline", function()
      is_online = false
      local client = KOSyncClient:new()
      local ok, err = client:authorize("u1", "hash1")
      assert.is_false(ok)
      assert.are.equal("offline", err)
    end)
  end)

  describe("update_progress", function()
    it("sends PUT /syncs/progress with PROGRESS_TIMEOUTS and stringified progress", function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      finally(function()
        set_timeout_spy:revert()
        reset_timeout_spy:revert()
      end)
      local recorded_req

      http.request = function(req)
        recorded_req = req
        assert.are.equal(2, socketutil.block_timeout)
        assert.are.equal(5, socketutil.total_timeout)
        writeResponseBody(req.sink, '{"document":"doc123","timestamp":12345}')
        return 1, 200
      end

      local client = KOSyncClient:new()
      local ok, body = client:update_progress("u1", "hash1", "doc123", 42, 0.5, "Kindle", "dev1")

      assert.is_true(ok)
      assert.are.same({ document = "doc123", timestamp = 12345 }, body)
      assert.are.equal("PUT", recorded_req.method)
      assert.are.equal("https://kosync-server.duckdns.org/syncs/progress", recorded_req.url)
      assert.are.equal("application/json", recorded_req.headers["content-type"])
      assert.are.equal("u1", recorded_req.headers["x-auth-user"])
      assert.are.equal("hash1", recorded_req.headers["x-auth-key"])
      assert.spy(set_timeout_spy).was_called_with(socketutil, 2, 5)
      assert.spy(reset_timeout_spy).was_called(1)
    end)

    it("returns true with empty string on empty 200 body and false on error status", function()
      http.request = function()
        return 1, 200
      end
      local client = KOSyncClient:new()
      local ok_empty, body_empty =
        client:update_progress("u1", "hash1", "doc123", 42, 0.5, "Kindle", "dev1")
      assert.is_true(ok_empty)
      assert.are.equal("", body_empty)

      http.request = function(req)
        writeResponseBody(req.sink, '{"message":"Server Error"}')
        return 1, 500
      end
      local ok_err, body_err =
        client:update_progress("u1", "hash1", "doc123", 42, 0.5, "Kindle", "dev1")
      assert.is_false(ok_err)
      assert.are.same({ message = "Server Error" }, body_err)
    end)

    it("returns false and offline when network is offline", function()
      is_online = false
      local client = KOSyncClient:new()
      local ok, err = client:update_progress("u1", "hash1", "doc123", 42, 0.5, "Kindle", "dev1")
      assert.is_false(ok)
      assert.are.equal("offline", err)
    end)
  end)

  describe("get_progress", function()
    it("sends GET /syncs/progress/:document and decodes JSON null as nil", function()
      local set_timeout_spy = spy.on(socketutil, "set_timeout")
      local reset_timeout_spy = spy.on(socketutil, "reset_timeout")
      finally(function()
        set_timeout_spy:revert()
        reset_timeout_spy:revert()
      end)
      local recorded_req

      http.request = function(req)
        recorded_req = req
        writeResponseBody(req.sink, '{"progress":null,"percentage":0.5,"device":"Kindle"}')
        return 1, 200
      end

      local client = KOSyncClient:new()
      local ok, body = client:get_progress("u1", "hash1", "doc_123")

      assert.is_true(ok)
      assert.are.same({ percentage = 0.5, device = "Kindle" }, body)
      assert.is_nil(body.progress)
      assert.are.equal("GET", recorded_req.method)
      assert.are.equal("https://kosync-server.duckdns.org/syncs/progress/doc_123", recorded_req.url)
      assert.are.equal("u1", recorded_req.headers["x-auth-user"])
      assert.are.equal("hash1", recorded_req.headers["x-auth-key"])
      assert.spy(set_timeout_spy).was_called_with(socketutil, 2, 5)
      assert.spy(reset_timeout_spy).was_called(1)
    end)

    it("handles JSON null response body, malformed 200 JSON, and 404 errors", function()
      local client = KOSyncClient:new()

      http.request = function(req)
        writeResponseBody(req.sink, "null")
        return 1, 200
      end
      local ok_null, body_null = client:get_progress("u1", "hash1", "doc123")
      assert.is_false(ok_null)
      assert.are.equal(gettext("Invalid server response"), body_null)

      http.request = function(req)
        writeResponseBody(req.sink, "{bad")
        return 1, 200
      end
      local ok_bad, body_bad = client:get_progress("u1", "hash1", "doc123")
      assert.is_false(ok_bad)
      assert.are.equal(gettext("Invalid server response"), body_bad)

      http.request = function(req)
        writeResponseBody(req.sink, '{"message":"Not Found"}')
        return 1, 404
      end
      local ok_404, body_404 = client:get_progress("u1", "hash1", "doc123")
      assert.is_false(ok_404)
      assert.are.same({ message = "Not Found" }, body_404)
    end)

    it("rejects non-table 200 get_progress bodies and validates error bodies", function()
      local client = KOSyncClient:new()
      local response_body
      local response_status = 200
      http.request = function(req)
        writeResponseBody(req.sink, response_body)
        return 1, response_status
      end

      for _, bad_ok_body in ipairs({ '"<html>502</html>"', "42", "true", "[1,2]", "" }) do
        response_body = bad_ok_body
        local ok, res_body = client:get_progress("u1", "hash1", "doc123")
        assert.is_false(ok)
        assert.are.equal(gettext("Invalid server response"), res_body)
      end

      response_status = 401
      response_body = '{"message":123}'
      local err_ok, err_body = client:authorize("u1", "hash1")
      assert.is_false(err_ok)
      assert.are.equal("HTTP 401", err_body)
    end)

    it("returns false and offline when network is offline", function()
      is_online = false
      local client = KOSyncClient:new()
      local ok, err = client:get_progress("u1", "hash1", "doc123")
      assert.is_false(ok)
      assert.are.equal("offline", err)
    end)

    it("rejects nil or empty document identifier", function()
      local called = false
      http.request = function()
        called = true
        return 1, 200
      end
      local client = KOSyncClient:new()
      for _, bad_doc in ipairs({ { value = nil }, { value = "" } }) do
        local ok, err = pcall(function()
          client:get_progress("u1", "hash1", bad_doc.value)
        end)
        assert.is_false(ok)
        assert.is_truthy(err:find("KOSyncClient: document is required", 1, true))
      end
      assert.is_false(called)
    end)
  end)
end)
