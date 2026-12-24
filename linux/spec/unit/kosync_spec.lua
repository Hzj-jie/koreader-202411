describe("KOSyncClient integration", function()
  local KOSyncClient, NetworkMgr, http, json, ltn12, socketutil
  local orig_http_request

  local function readRequestBody(req)
    if not req.source then
      return nil
    end
    local chunks = {}
    while true do
      local chunk, err = req.source()
      assert.is_nil(err)
      if not chunk then
        break
      end
      table.insert(chunks, chunk)
    end
    return table.concat(chunks)
  end

  local function writeResponseBody(sink, body)
    assert.are.equal(1, ltn12.pump.all(ltn12.source.string(body), sink))
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    package.loaded["Spore"] = nil
    NetworkMgr = require("ui/network/manager")
    http = require("socket.http")
    json = require("rapidjson")
    ltn12 = require("ltn12")
    socketutil = require("socketutil")
    KOSyncClient = require("plugins/kosync.koplugin/KOSyncClient")

    stub(NetworkMgr, "isOnline", function()
      return true
    end)
    orig_http_request = http.request
  end)

  after_each(function()
    http.request = orig_http_request
    NetworkMgr.isOnline:revert()
    socketutil:reset_timeout()
    package.unload("plugins/kosync.koplugin/KOSyncClient")
  end)

  it("should create new user without Spore", function()
    local captured
    http.request = function(req)
      captured = {
        method = req.method,
        url = req.url,
        redirect = req.redirect,
        headers = req.headers,
        body = readRequestBody(req),
      }
      writeResponseBody(req.sink, '{"username":"alice"}')
      return 1, 201
    end

    local client = KOSyncClient:new()
    assert.is_nil(client.service_spec)
    local ok, body = client:register("alice", "secret")

    assert.is_true(ok)
    assert.are.same({ username = "alice" }, body)
    assert.is_nil(package.loaded["Spore"])
    assert.are.equal("POST", captured.method)
    assert.are.equal("https://kosync-server.duckdns.org/users/create", captured.url)
    assert.is_false(captured.redirect)
    assert.are.equal("application/vnd.koreader.v1+json", captured.headers["accept"])
    assert.are.equal("application/json", captured.headers["content-type"])
    assert.are.equal(tostring(#captured.body), captured.headers["content-length"])
    assert.are.same({ username = "alice", password = "secret" }, json.decode(captured.body))
  end)

  it("should authorize user", function()
    local captured
    http.request = function(req)
      captured = {
        method = req.method,
        url = req.url,
        redirect = req.redirect,
        headers = req.headers,
        body = readRequestBody(req),
      }
      writeResponseBody(req.sink, '{"authorized":"OK"}')
      return 1, 200
    end

    local client = KOSyncClient:new()
    local ok, body = client:authorize("alice", "secret")

    assert.is_true(ok)
    assert.are.same({ authorized = "OK" }, body)
    assert.are.equal("GET", captured.method)
    assert.are.equal("https://kosync-server.duckdns.org/users/auth", captured.url)
    assert.is_false(captured.redirect)
    assert.is_nil(captured.body)
    assert.are.equal("application/vnd.koreader.v1+json", captured.headers["accept"])
    assert.are.equal("alice", captured.headers["x-auth-user"])
    assert.are.equal("secret", captured.headers["x-auth-key"])
  end)

  it("should update progress", function()
    local captured
    http.request = function(req)
      captured = {
        method = req.method,
        url = req.url,
        redirect = req.redirect,
        headers = req.headers,
        body = readRequestBody(req),
      }
      writeResponseBody(req.sink, '{"document":"dummy","timestamp":123456}')
      return 1, 200
    end

    local client = KOSyncClient:new()
    local ok, body = client:update_progress(
      "alice",
      "secret",
      "dummy",
      123,
      0.5,
      "kobo",
      "dev1"
    )

    assert.is_true(ok)
    assert.are.same({ document = "dummy", timestamp = 123456 }, body)
    assert.are.equal("PUT", captured.method)
    assert.are.equal("https://kosync-server.duckdns.org/syncs/progress", captured.url)
    assert.is_false(captured.redirect)
    assert.are.equal("application/vnd.koreader.v1+json", captured.headers["accept"])
    assert.are.equal("application/json", captured.headers["content-type"])
    assert.are.equal("alice", captured.headers["x-auth-user"])
    assert.are.equal("secret", captured.headers["x-auth-key"])
    assert.are.equal(tostring(#captured.body), captured.headers["content-length"])
    assert.are.same({
      document = "dummy",
      progress = "123",
      percentage = 0.5,
      device = "kobo",
      device_id = "dev1",
    }, json.decode(captured.body))
  end)

  it("should get progress and percent-encode document identifiers", function()
    local captured
    http.request = function(req)
      captured = {
        method = req.method,
        url = req.url,
        redirect = req.redirect,
        headers = req.headers,
        body = readRequestBody(req),
      }
      writeResponseBody(
        req.sink,
        '{"document":"my book?v=1#2/3","progress":"123","percentage":0.5,"device":"kobo","device_id":"dev1"}'
      )
      return 1, 200
    end

    local client = KOSyncClient:new({
      custom_url = "https://custom.example.com/kosync/",
    })
    assert.are.equal("https://custom.example.com/kosync/", client.custom_url)
    local ok, body = client:get_progress("alice", "secret", "my book?v=1#2/3")

    assert.is_true(ok)
    assert.are.same({
      document = "my book?v=1#2/3",
      progress = "123",
      percentage = 0.5,
      device = "kobo",
      device_id = "dev1",
    }, body)
    assert.are.equal("GET", captured.method)
    assert.are.equal(
      "https://custom.example.com/kosync/syncs/progress/my%20book%3Fv%3D1%232%2F3",
      captured.url
    )
    assert.is_false(captured.redirect)
    assert.are.equal("alice", captured.headers["x-auth-user"])
    assert.are.equal("secret", captured.headers["x-auth-key"])
    assert.is_nil(captured.body)
  end)

  it("validates custom_url scheme and host during init", function()
    local http_client = KOSyncClient:new({ custom_url = "http://localhost:7200" })
    assert.are.equal("http://localhost:7200", http_client.base_url)

    for _, bad_url in ipairs({
      "invalid_url",
      "ftp://sync.example.com",
      "https://",
      "",
      "https://sync.example.com?foo=bar",
      "https://sync.example.com#frag",
      "https://sync.example.com:abc",
      "https://sync.example.com:0x10",
      "https://sync.example.com:",
    }) do
      local ok = pcall(function()
        KOSyncClient:new({ custom_url = bad_url })
      end)
      assert.is_false(ok)
    end
  end)
end)
