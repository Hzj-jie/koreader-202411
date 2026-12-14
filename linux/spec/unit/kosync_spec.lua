local service = [[
{
    "base_url" : "https://sync.koreader.rocks:443/",
    "name" : "api",
    "methods" : {
        "register" : {
            "path" : "/users/create",
            "method" : "POST",
            "required_params" : [
                "username",
                "password"
            ],
            "payload" : [
                "username",
                "password"
            ],
            "expected_status" : [201, 402]
        },
        "authorize" : {
            "path" : "/users/auth",
            "method" : "GET",
            "expected_status" : [200, 401]
        },
        "update_progress" : {
            "path" : "/syncs/progress",
            "method" : "PUT",
            "required_params" : [
                "document",
                "progress",
                "percentage",
                "device"
            ],
            "payload" : [
                "document",
                "progress",
                "percentage",
                "device"
            ],
            "expected_status" : [200, 202, 401]
        },
        "get_progress" : {
            "path" : "/syncs/progress/:document",
            "method" : "GET",
            "required_params" : [
                "document"
            ],
            "expected_status" : [200, 401]
        }
    }
}
]]

describe("KOSync modules", function()
  local json, sha2, client
  local username, password, doc, percentage, progress, device

  setup(function()
    require("commonrequire")
    json = require("rapidjson")
    sha2 = require("ffi/sha2")
    local Spore = require("Spore")
    client = Spore.new_from_string(service)
    package.loaded["Spore.Middleware.GinClient"] = {
      call = function(_, req)
        req.headers["accept"] = "application/vnd.koreader.v1+json"
      end,
    }
    package.loaded["Spore.Middleware.KOSyncAuth"] = {
      call = function(args, req)
        req.headers["x-auth-user"] = args.username
        req.headers["x-auth-key"] = args.userkey
      end,
    }
    -- password should be hashed before submitting to server
    username, password = "koreader", sha2.md5("koreader")
    -- fake progress data
    doc, percentage, progress, device =
      "41cce710f34e5ec21315e19c99821415", -- fast digest of the document
      0.356, -- percentage of the progress
      "69", -- page number or xpointer
      "my kpw" -- device name
  end)

  teardown(function()
    package.loaded["Spore.Middleware.GinClient"] = nil
    package.loaded["Spore.Middleware.KOSyncAuth"] = nil
  end)

  it("should create new user", function()
    local captured
    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("GinClient")
    client:enable("Mock", {
      "/users/create$",
      function(req)
        captured = req
        return {
          status = 201,
          headers = {},
          body = json.encode({ username = username }),
        }
      end,
    })

    local res = client:register({
      username = username,
      password = password,
    })
    assert.is_table(captured)
    assert.are.equal("POST", captured.env.REQUEST_METHOD)
    assert.are.equal(
      "application/vnd.koreader.v1+json",
      captured.headers["accept"]
    )
    assert.are.equal("application/json", captured.headers["content-type"])
    assert.are.same(
      { username = username, password = password },
      json.decode(captured.env.spore.payload)
    )
    assert.are.equal(201, res.status)
    assert.are.equal(username, res.body.username)
  end)

  it("should authorize user", function()
    local captured
    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("GinClient")
    client:enable("KOSyncAuth", {
      username = username,
      userkey = password,
    })
    client:enable("Mock", {
      "/users/auth$",
      function(req)
        captured = req
        return {
          status = 200,
          headers = {},
          body = json.encode({ authorized = "OK" }),
        }
      end,
    })

    local res = client:authorize()
    assert.is_table(captured)
    assert.are.equal("GET", captured.env.REQUEST_METHOD)
    assert.are.equal(
      "application/vnd.koreader.v1+json",
      captured.headers["accept"]
    )
    assert.are.equal(username, captured.headers["x-auth-user"])
    assert.are.equal(password, captured.headers["x-auth-key"])
    assert.are.equal(200, res.status)
    assert.are.equal("OK", res.body.authorized)
  end)

  it("should update progress", function()
    local captured
    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("GinClient")
    client:enable("KOSyncAuth", {
      username = username,
      userkey = password,
    })
    client:enable("Mock", {
      "/syncs/progress$",
      function(req)
        captured = req
        return {
          status = 200,
          headers = {},
          body = json.encode({
            document = doc,
            timestamp = "2026-01-01T00:00:00Z",
          }),
        }
      end,
    })

    local res = client:update_progress({
      document = doc,
      progress = progress,
      percentage = percentage,
      device = device,
    })
    assert.is_table(captured)
    assert.are.equal("PUT", captured.env.REQUEST_METHOD)
    assert.are.equal(
      "application/vnd.koreader.v1+json",
      captured.headers["accept"]
    )
    assert.are.equal("application/json", captured.headers["content-type"])
    assert.are.equal(username, captured.headers["x-auth-user"])
    assert.are.equal(password, captured.headers["x-auth-key"])
    assert.are.same({
      document = doc,
      progress = progress,
      percentage = percentage,
      device = device,
    }, json.decode(captured.env.spore.payload))
    assert.are.equal(200, res.status)
    assert.are.equal(doc, res.body.document)
    assert.are.equal("2026-01-01T00:00:00Z", res.body.timestamp)
  end)

  it("should get progress", function()
    local captured
    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("GinClient")
    client:enable("KOSyncAuth", {
      username = username,
      userkey = password,
    })
    client:enable("Mock", {
      "/syncs/progress/" .. doc .. "$",
      function(req)
        captured = req
        return {
          status = 200,
          headers = {},
          body = json.encode({
            document = doc,
            progress = progress,
            percentage = percentage,
            device = device,
          }),
        }
      end,
    })

    local res = client:get_progress({
      document = doc,
    })
    assert.is_table(captured)
    assert.are.equal("GET", captured.env.REQUEST_METHOD)
    assert.are.equal(
      "application/vnd.koreader.v1+json",
      captured.headers["accept"]
    )
    assert.are.equal(username, captured.headers["x-auth-user"])
    assert.are.equal(password, captured.headers["x-auth-key"])
    assert.are.equal(200, res.status)
    assert.are.equal(progress, res.body.progress)
    assert.are.equal(percentage, res.body.percentage)
    assert.are.equal(device, res.body.device)
  end)

  it("loads the shipped kosync api.json spec cleanly", function()
    local real_client = require("Spore").new_from_spec("plugins/kosync.koplugin/api.json")
    assert.is_table(real_client)
    assert.is_function(real_client.register)
    assert.is_function(real_client.authorize)
    assert.is_function(real_client.update_progress)
    assert.is_function(real_client.get_progress)
  end)
end)
