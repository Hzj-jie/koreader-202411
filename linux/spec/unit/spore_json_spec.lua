describe("Spore JSON support", function()
  local Spore

  setup(function()
    require("commonrequire")
    package.loaded["json"] = nil
    package.loaded["Spore"] = nil
    package.loaded["Spore.Middleware.Format.JSON"] = nil
    package.loaded["Spore.Protocols"] = nil
    Spore = require("Spore")
  end)

  it("loads specs via rapidjson without requiring luajson/json", function()
    local client = Spore.new_from_string([[
      {
        "base_url": "https://example.org/",
        "name": "test",
        "methods": {
          "echo": {
            "path": "/echo",
            "method": "POST",
            "expected_status": [200]
          }
        }
      }
    ]])
    assert.is_table(client)
    assert.is_nil(package.loaded["json"])
    assert.is_table(package.loaded["rapidjson"])
  end)

  it("raises a descriptive error when given malformed JSON spec", function()
    local ok, err = pcall(Spore.new_from_string, "{bad json")
    assert.is_false(ok)
    assert.is_string(err)
    assert.is_nil(err:find("attempt to index", 1, true))
  end)

  it("handles valid JSON, JSON null, and invalid JSON responses in Format.JSON", function()
    local client = Spore.new_from_string([[
      {
        "base_url": "https://example.org/",
        "name": "test",
        "methods": {
          "get_item": {
            "path": "/item",
            "method": "POST",
            "optional_payload": true,
            "expected_status": [200]
          }
        }
      }
    ]])
    client:enable("Format.JSON")

    local captured_payload
    client:enable("Mock", {
      "/item$",
      function(req)
        captured_payload = req.env.spore.payload
        return {
          status = 200,
          headers = {},
          body = '{"ok":true,"missing":null}',
        }
      end,
    })

    local res = client:get_item({ payload = { id = 7 } })
    assert.is_string(captured_payload)
    assert.are.same({ ok = true }, res.body)

    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("Mock", {
      "/item$",
      function()
        return { status = 200, headers = {}, body = "null" }
      end,
    })
    local null_res = client:get_item({})
    assert.is_nil(null_res.body)

    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("Mock", {
      "/item$",
      function()
        return { status = 200, headers = {}, body = "<html>bad</html>" }
      end,
    })
    assert.has_error(function()
      client:get_item({})
    end)

    client:reset_middlewares()
    client:enable("Format.JSON")
    client:enable("Mock", {
      "/item$",
      function()
        return { status = 502, headers = {}, body = "<html>bad gateway</html>" }
      end,
    })
    assert.has_error(function()
      client:get_item({})
    end)
  end)

  it("raises a descriptive error on invalid Swagger and Discovery specs", function()
    local tmp = os.tmpname()
    finally(function()
      os.remove(tmp)
    end)
    local f = assert(io.open(tmp, "wb"))
    f:write("{bad json")
    f:close()

    local Swagger = require("Spore.Swagger")
    local ok_sw, err_sw = pcall(Swagger.new_from_swagger, tmp)
    assert.is_false(ok_sw)
    assert.is_string(err_sw)
    assert.is_nil(err_sw:find("attempt to index", 1, true))

    local Discovery = require("Spore.GoogleDiscovery")
    local ok_gd, err_gd = pcall(Discovery.new_from_discovery, tmp)
    assert.is_false(ok_gd)
    assert.is_string(err_gd)
    assert.is_nil(err_gd:find("attempt to index", 1, true))
  end)
end)
