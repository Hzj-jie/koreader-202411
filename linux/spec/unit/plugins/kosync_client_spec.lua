describe("KOSyncClient plugin module", function()
  local KOSyncClient, NetworkMgr, socketutil, orig_service_spec
  local T, gettext

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    T = require("ffi/util").template
    gettext = require("gettext")
    NetworkMgr = require("ui/network/manager")
    socketutil = require("socketutil")
    KOSyncClient = require("plugins/kosync.koplugin/KOSyncClient")
    orig_service_spec = KOSyncClient.service_spec
    KOSyncClient.service_spec = "{}"
  end)

  teardown(function()
    if KOSyncClient then
      KOSyncClient.service_spec = orig_service_spec
    end
  end)

  before_each(function()
    stub(NetworkMgr, "isOnline", function()
      return true
    end)
    stub(socketutil, "set_timeout")
    stub(socketutil, "reset_timeout")
  end)

  after_each(function()
    NetworkMgr.isOnline:revert()
    socketutil.set_timeout:revert()
    socketutil.reset_timeout:revert()
  end)

  it("should instantiate KOSyncClient instance", function()
    local mock_client = {
      reset_middlewares = function() end,
      enable = function() end,
      register = function()
        return { status = 201, body = { message = "User created" } }
      end,
      authorize = function()
        return { status = 200, body = { key = "secret_key" } }
      end,
      update_progress = function()
        return { status = 200, body = { progress = "10" } }
      end,
      get_progress = function()
        return { status = 200, body = { progress = "10" } }
      end,
    }

    local inst = setmetatable(
      { client = mock_client },
      { __index = KOSyncClient }
    )
    assert.is_table(inst)
    assert.are.equal(mock_client, inst.client)
  end)

  it("should initialize with Spore spec safely", function()
    local orig_spore = package.loaded["Spore"]
    local mock_spore = {
      new_from_spec = function()
        return {
          reset_middlewares = function() end,
          enable = function() end,
        }
      end,
    }
    package.loaded["Spore"] = mock_spore

    local client = KOSyncClient:new({ service_spec = "{}" })
    assert.is_table(client)

    package.loaded["Spore"] = orig_spore
  end)

  it("should initialize KOSyncClient and use default server URL from api.json", function()
    local client = KOSyncClient:new({
      service_spec = "plugins/kosync.koplugin/api.json",
      username = "test_user",
      password = "test_password",
    })

    assert.is_table(client)
    assert.are.equal("test_user", client.username)

    local captured_env
    local http_request_stub = stub(client.client, "http_request", function(_, env)
      captured_env = env
      return { status = 200, headers = {}, body = { authorized = "OK" } }
    end)
    finally(function()
      http_request_stub:revert()
    end)

    local ok, body = client:authorize("test_user", "test_password")
    assert.is_true(ok)
    assert.are.same({ authorized = "OK" }, body)
    assert.are.equal("https://kosync-server.duckdns.org/", captured_env.spore.method.base_url)
    assert.are.equal("https", captured_env.spore.url_scheme)
    assert.are.equal("kosync-server.duckdns.org", captured_env.SERVER_NAME)
  end)

  it(
    "should initialize KOSyncClient with custom_url and set middlewares",
    function()
      local client = KOSyncClient:new({
        service_spec = "plugins/kosync.koplugin/api.json",
        custom_url = "https://custom.sync.server:8080",
      })

      assert.is_table(client)
      assert.are.equal("https://custom.sync.server:8080", client.custom_url)

      -- Test GinClient middleware header
      local gin_middleware = require("Spore.Middleware.GinClient")
      assert.is_table(gin_middleware)
      local mock_req = { headers = {} }
      gin_middleware.call(nil, mock_req)
      assert.are.equal(
        "application/vnd.koreader.v1+json",
        mock_req.headers["accept"]
      )

      -- Test KOSyncAuth middleware headers
      local auth_middleware = require("Spore.Middleware.KOSyncAuth")
      assert.is_table(auth_middleware)
      local auth_req = { headers = {} }
      auth_middleware.call({ username = "u1", userkey = "k1" }, auth_req)
      assert.are.equal("u1", auth_req.headers["x-auth-user"])
      assert.are.equal("k1", auth_req.headers["x-auth-key"])
    end
  )

  describe("register", function()
    it(
      "returns true and body on successful registration (status 201)",
      function()
        local mock_client = {
          reset_middlewares = function() end,
          enable = function() end,
          register = function(self, args)
            assert.are.equal("testuser", args.username)
            assert.are.equal("password123", args.password)
            return {
              status = 201,
              body = { username = "testuser" },
            }
          end,
        }

        local inst = setmetatable(
          { client = mock_client },
          { __index = KOSyncClient }
        )
        local success, body = inst:register("testuser", "password123")
        assert.is_true(success)
        assert.is_table(body)
        assert.are.equal("testuser", body.username)
        assert.stub(socketutil.set_timeout).was_called()
        assert.stub(socketutil.reset_timeout).was_called()
      end
    )

    it(
      "returns false when registration returns status other than 201",
      function()
        local mock_client = {
          reset_middlewares = function() end,
          enable = function() end,
          register = function()
            return {
              status = 402,
              body = { message = "Username taken" },
            }
          end,
        }

        local inst = setmetatable(
          { client = mock_client },
          { __index = KOSyncClient }
        )
        local success, body = inst:register("existing", "pass")
        assert.is_false(success)
        assert.are.equal("Username taken", body.message)
      end
    )

    it("returns false when register throws error", function()
      local mock_client = {
        reset_middlewares = function() end,
        enable = function() end,
        register = function()
          error("network error")
        end,
      }

      local inst = setmetatable(
        { client = mock_client },
        { __index = KOSyncClient }
      )
      local success, body = inst:register("testuser", "pass")
      assert.is_false(success)
      assert.is_string(body)
      assert.truthy(body:match("network error"))
      assert.stub(socketutil.reset_timeout).was_called()
    end)

    it("returns false and offline when network is offline", function()
      NetworkMgr.isOnline.returns(false)
      local inst = setmetatable({ client = {} }, { __index = KOSyncClient })
      local success, err = inst:register("testuser", "pass")
      assert.is_false(success)
      assert.are.equal("offline", err)
    end)
  end)

  describe("authorize", function()
    it(
      "returns true and body on successful authorization (status 200)",
      function()
        local mock_client = {
          reset_middlewares = function() end,
          enable = function() end,
          authorize = function()
            return { status = 200, body = { key = "auth_key" } }
          end,
        }

        local inst = setmetatable(
          { client = mock_client },
          { __index = KOSyncClient }
        )
        local success, body = inst:authorize("testuser", "auth_key")
        assert.is_true(success)
        assert.are.equal("auth_key", body.key)
        assert.stub(socketutil.set_timeout).was_called()
        assert.stub(socketutil.reset_timeout).was_called()
      end
    )

    it("returns false when authorization returns non-200 status", function()
      local mock_client = {
        reset_middlewares = function() end,
        enable = function() end,
        authorize = function()
          return { status = 401, body = { message = "Unauthorized" } }
        end,
      }

      local inst = setmetatable(
        { client = mock_client },
        { __index = KOSyncClient }
      )
      local success, body = inst:authorize("testuser", "wrong_key")
      assert.is_false(success)
      assert.are.equal("Unauthorized", body.message)
    end)

    it("returns false when authorize throws error", function()
      local mock_client = {
        reset_middlewares = function() end,
        enable = function() end,
        authorize = function()
          error("timeout")
        end,
      }

      local inst = setmetatable(
        { client = mock_client },
        { __index = KOSyncClient }
      )
      local success, body = inst:authorize("testuser", "key")
      assert.is_false(success)
      assert.is_string(body)
      assert.truthy(body:match("timeout"))
    end)

    it("returns false and offline when network is offline", function()
      NetworkMgr.isOnline.returns(false)
      local inst = setmetatable({ client = {} }, { __index = KOSyncClient })
      local success, err = inst:authorize("testuser", "key")
      assert.is_false(success)
      assert.are.equal("offline", err)
    end)
  end)

  describe("update_progress", function()
    it(
      "returns true and body on successful progress update (status 200)",
      function()
        local captured_args
        local mock_client = {
          reset_middlewares = function() end,
          enable = function() end,
          update_progress = function(self, args)
            captured_args = args
            return {
              status = 200,
              body = { document = args.document, timestamp = 12345 },
            }
          end,
        }

        local inst = setmetatable(
          { client = mock_client },
          { __index = KOSyncClient }
        )
        local success, body = inst:update_progress(
          "testuser",
          "testkey",
          "doc123",
          50,
          0.5,
          "Kobo",
          "dev1"
        )
        assert.is_true(success)
        assert.are.equal("doc123", body.document)
        assert.are.equal("50", captured_args.progress) -- tostring conversion
        assert.are.equal(0.5, captured_args.percentage)
        assert.are.equal("Kobo", captured_args.device)
        assert.are.equal("dev1", captured_args.device_id)
        assert.stub(socketutil.set_timeout).was_called()
        assert.stub(socketutil.reset_timeout).was_called()
      end
    )

    it("returns false on update_progress error status or exception", function()
      local mock_client = {
        reset_middlewares = function() end,
        enable = function() end,
        update_progress = function()
          return { status = 401, body = { message = "Unauthorized" } }
        end,
      }

      local inst = setmetatable(
        { client = mock_client },
        { __index = KOSyncClient }
      )
      local success, body =
        inst:update_progress("testuser", "key", "doc", 1, 0.1, "d", "id")
      assert.is_false(success)
      assert.are.equal("Unauthorized", body.message)

      -- Exception
      mock_client.update_progress = function()
        error("connection reset")
      end
      local err_success, _ =
        inst:update_progress("testuser", "key", "doc", 1, 0.1, "d", "id")
      assert.is_false(err_success)
    end)

    it("returns false and offline when network is offline", function()
      NetworkMgr.isOnline.returns(false)
      local inst = setmetatable({ client = {} }, { __index = KOSyncClient })
      local success, err =
        inst:update_progress("testuser", "key", "doc", 1, 0.1, "d", "id")
      assert.is_false(success)
      assert.are.equal("offline", err)
    end)
  end)

  describe("get_progress", function()
    it(
      "returns true and body on successful get_progress (status 200)",
      function()
        local captured_args
        local mock_client = {
          reset_middlewares = function() end,
          enable = function() end,
          get_progress = function(self, args)
            captured_args = args
            return {
              status = 200,
              body = {
                progress = "80",
                percentage = 0.8,
                device = "DeviceB",
                timestamp = 54321,
              },
            }
          end,
        }

        local inst = setmetatable(
          { client = mock_client },
          { __index = KOSyncClient }
        )
        local success, body = inst:get_progress("testuser", "testkey", "doc123")
        assert.is_true(success)
        assert.are.equal("doc123", captured_args.document)
        assert.are.equal("80", body.progress)
        assert.are.equal(0.8, body.percentage)
        assert.are.equal("DeviceB", body.device)
        assert.stub(socketutil.set_timeout).was_called()
        assert.stub(socketutil.reset_timeout).was_called()
      end
    )

    it("returns false on get_progress error status or exception", function()
      local mock_client = {
        reset_middlewares = function() end,
        enable = function() end,
        get_progress = function()
          return { status = 404, body = { message = "Not found" } }
        end,
      }

      local inst = setmetatable(
        { client = mock_client },
        { __index = KOSyncClient }
      )
      local success, body = inst:get_progress("testuser", "key", "doc")
      assert.is_false(success)
      assert.are.equal("Not found", body.message)

      -- Exception
      mock_client.get_progress = function()
        error("broken pipe")
      end
      local err_success, _ = inst:get_progress("testuser", "key", "doc")
      assert.is_false(err_success)
    end)

    it("returns false and offline when network is offline", function()
      NetworkMgr.isOnline.returns(false)
      local inst = setmetatable({ client = {} }, { __index = KOSyncClient })
      local success, err = inst:get_progress("testuser", "key", "doc")
      assert.is_false(success)
      assert.are.equal("offline", err)
    end)
  end)

  describe("error extraction", function()
    it("extracts Spore response messages, 429 Retry-After, HTTP status, and transport status", function()
      local throw_val
      local inst = setmetatable({
        client = {
          reset_middlewares = function() end,
          enable = function() end,
          register = function()
            error(throw_val)
          end,
          authorize = function()
            error(throw_val)
          end,
          update_progress = function()
            error(throw_val)
          end,
          get_progress = function()
            error(throw_val)
          end,
        },
      }, { __index = KOSyncClient })

      local orig_body = { message = "Too many failed requests", extra = 1 }
      throw_val = {
        response = {
          status = 429,
          headers = { ["Retry-After"] = " 30 " },
          body = orig_body,
        },
        reason = "429 not expected",
      }
      local ok, body = inst:authorize("u", "k")
      assert.is_false(ok)
      assert.are.same({
        message = T(gettext("%1 (retry in %2s)"), "Too many failed requests", "30"),
        extra = 1,
      }, body)
      assert.are.equal("Too many failed requests", orig_body.message)

      throw_val = {
        response = {
          status = 429,
          headers = { ["retry-after"] = "12" },
          body = "Rate limited",
        },
        reason = "429 not expected",
      }
      ok, body = inst:update_progress("u", "k", "doc", 1, 0.1, "d", "id")
      assert.is_false(ok)
      assert.are.equal(T(gettext("%1 (retry in %2s)"), "Rate limited", "12"), body)

      throw_val = {
        response = {
          status = 401,
          headers = {},
          body = "",
        },
        reason = "401 not expected",
      }
      ok, body = inst:get_progress("u", "k", "doc")
      assert.is_false(ok)
      assert.are.equal("HTTP 401", body)

      throw_val = {
        response = {
          status = 503,
          headers = { ["Retry-After"] = "60" },
          body = "Service Unavailable",
        },
        reason = "503 not expected",
      }
      ok, body = inst:update_progress("u", "k", "doc", 1, 0.1, "d", "id")
      assert.is_false(ok)
      assert.are.equal("Service Unavailable", body)

      throw_val = {
        response = {
          status = 500,
          headers = {},
          body = { message = "   " },
        },
        reason = "500 not expected",
      }
      ok, body = inst:get_progress("u", "k", "doc")
      assert.is_false(ok)
      assert.are.equal("HTTP 500", body)

      local orig_retry_tr = gettext.translation["%1 (retry in %2s)"]
      gettext.translation["%1 (retry in %2s)"] = "%1 (%2s)"
      finally(function()
        gettext.translation["%1 (retry in %2s)"] = orig_retry_tr
      end)
      throw_val = {
        response = {
          status = 429,
          headers = { ["RETRY-AFTER"] = "45" },
          body = "",
        },
        reason = "429 not expected",
      }
      ok, body = inst:register("u", "k")
      assert.is_false(ok)
      assert.are.equal(T(gettext("%1 (retry in %2s)"), "HTTP 429", "45"), body)
      assert.are.equal("HTTP 429 (45s)", body)

      throw_val = {
        response = {
          status = "timeout",
          body = "",
        },
        reason = "timeout not expected",
      }
      ok, body = inst:get_progress("u", "k", "doc")
      assert.is_false(ok)
      assert.are.equal("timeout", body)

      throw_val = {
        response = {},
        reason = "socket closed",
      }
      ok, body = inst:authorize("u", "k")
      assert.is_false(ok)
      assert.are.equal("socket closed", body)
    end)
  end)
end)
