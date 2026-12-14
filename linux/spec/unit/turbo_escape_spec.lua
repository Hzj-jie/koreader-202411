describe("turbo.escape JSON helpers", function()
  local escape

  setup(function()
    require("commonrequire")
    package.loaded["turbo.3rdparty.JSON"] = nil
    package.loaded["turbo/escape"] = nil
    escape = require("turbo/escape")
  end)

  it("uses rapidjson rather than turbo.3rdparty.JSON", function()
    assert.is_nil(package.loaded["turbo.3rdparty.JSON"])
    assert.is_table(package.loaded["rapidjson"])
  end)

  it("encodes and decodes JSON objects, arrays, and null", function()
    local encoded = escape.json_encode({ ok = true, items = { 1, 2, 3 } })
    assert.is_string(encoded)
    local decoded = escape.json_decode(encoded)
    assert.are.same({ ok = true, items = { 1, 2, 3 } }, decoded)

    assert.is_nil(escape.json_decode("null"))
  end)

  it("raises an error on invalid JSON input or unencodable tables", function()
    assert.has_error(function()
      escape.json_decode("{invalid json")
    end)
    assert.has_error(function()
      escape.json_decode("")
    end)
    assert.has_error(function()
      escape.json_encode({ fn = function() end })
    end)
  end)
end)
