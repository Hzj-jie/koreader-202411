-- luacheck: ignore 122
local http = require("socket.http")

describe("WeatherApi module", function()
  local WeatherApi

  setup(function()
    require("commonrequire")
    WeatherApi = require("plugins/weather.koplugin/weatherapi")
  end)

  it("should initialize with default api key", function()
    local api = WeatherApi:new()
    assert.is_table(api)
    assert.is_string(api.api_key)
  end)

  it(
    "should construct request URL with postal code and forecast days",
    function()
      local requested_url = nil
      local orig_request = http.request
      http.request = function(req)
        requested_url = req.url
        if req.sink then
          req.sink('{"location": {"name": "Seattle"}}')
        end
        return 1, 200, { ["content-type"] = "application/json" }, "OK"
      end
      finally(function()
        http.request = orig_request
      end)

      local api = WeatherApi:new()
      local res = api:getForecast(3, "98101")
      assert.is_table(res)
      assert.is_not_nil(requested_url)
      assert.is_true(requested_url:find("days=3") ~= nil)
      assert.is_true(requested_url:find("q=98101") ~= nil)
    end
  )

  it("returns decoded error payload on non-200 HTTP response", function()
    local orig_request = http.request
    http.request = function(req)
      if req.sink then
        req.sink(
          '{"error": {"code": 2008, "message": "API key has been disabled"}}'
        )
      end
      return 1, 401, { ["content-type"] = "application/json" }, "Unauthorized"
    end
    finally(function()
      http.request = orig_request
    end)

    local api = WeatherApi:new()
    local res = api:_makeRequest("http://api.weatherapi.com/v1/forecast.json")
    assert.is_table(res)
    assert.is_table(res.error)
    assert.are.equal("API key has been disabled", res.error.message)
  end)

  it("returns nil when JSON decoding fails or yields a non-table without loading json", function()
    assert.is_nil(package.loaded["json"])
    local orig_request = http.request
    finally(function()
      http.request = orig_request
    end)

    local api = WeatherApi:new()
    for _, payload in ipairs({ "<html><body>502 Bad Gateway</body></html>", "null", "123" }) do
      http.request = function(req)
        if req.sink then
          req.sink(payload)
        end
        return 1, 200, { ["content-type"] = "text/html" }, "OK"
      end
      assert.is_nil(api:_makeRequest("http://api.weatherapi.com/v1/forecast.json"))
    end
  end)

  it("rejects malformed nested fields in forecast and error JSON payloads", function()
    local orig_request = http.request
    finally(function()
      http.request = orig_request
    end)

    local api = WeatherApi:new()
    for _, payload in ipairs({
      "{}",
      '{"location": {"name": ""}}',
      '{"location": {"name": 123}}',
      '{"location": {"name": "Seattle"}, "forecast": {"forecastday": "bad"}}',
      '{"location": {"name": "Seattle"}, "forecast": {"forecastday": [{"day": "bad"}]}}',
      '{"error": {"code": 2008}}',
      '{"error": "disabled"}',
      '{"location": {"name": "Seattle"}, "error": "disabled"}',
      '{"location": {"name": "Seattle"}, "error": {"code": 2008}}',
    }) do
      http.request = function(req)
        if req.sink then
          req.sink(payload)
        end
        return 1, 200, { ["content-type"] = "application/json" }, "OK"
      end
      assert.is_nil(api:_makeRequest("http://api.weatherapi.com/v1/forecast.json"))
      assert.is_false(api:getForecast(3, "98101"))
    end
  end)
end)
