local Schema = require("schema")
local http = require("socket.http")
local logger = require("logger")
local ltn12 = require("ltn12")
local socketutil = require("socketutil")

local CONDITION_SCHEMA = Schema.record({
  text = Schema.opt(Schema.str()),
}, { allow_unknown = true })

local CURRENT_SCHEMA = Schema.record({
  temp_c = Schema.opt(Schema.num()),
  temp_f = Schema.opt(Schema.num()),
  feelslike_c = Schema.opt(Schema.num()),
  feelslike_f = Schema.opt(Schema.num()),
  condition = Schema.opt(CONDITION_SCHEMA),
}, { allow_unknown = true })

local FORECAST_DAY_SCHEMA = Schema.record({
  date = Schema.opt(Schema.str()),
  day = Schema.opt(Schema.record({
    condition = Schema.opt(CONDITION_SCHEMA),
    avgtemp_c = Schema.opt(Schema.num()),
    maxtemp_c = Schema.opt(Schema.num()),
    mintemp_c = Schema.opt(Schema.num()),
    avgtemp_f = Schema.opt(Schema.num()),
    maxtemp_f = Schema.opt(Schema.num()),
    mintemp_f = Schema.opt(Schema.num()),
  }, { allow_unknown = true })),
  astro = Schema.opt(Schema.record({
    moon_phase = Schema.opt(Schema.str()),
    moon_illumination = Schema.opt(Schema.union(Schema.str(), Schema.num())),
    moonrise = Schema.opt(Schema.str()),
    moonset = Schema.opt(Schema.str()),
    sunrise = Schema.opt(Schema.str()),
    sunset = Schema.opt(Schema.str()),
  }, { allow_unknown = true })),
  hour = Schema.opt(Schema.array(Schema.table())),
}, { allow_unknown = true })

local ERROR_RESPONSE_SCHEMA = Schema.record({
  error = Schema.record({
    code = Schema.opt(Schema.int()),
    message = Schema.str({ nonempty = true }),
  }, { allow_unknown = true }),
}, { allow_unknown = true })

local FORECAST_RESPONSE_SCHEMA = Schema.record({
  location = Schema.record({
    name = Schema.str({ nonempty = true }),
    localtime_epoch = Schema.opt(Schema.int()),
  }, { allow_unknown = true }),
  current = Schema.opt(CURRENT_SCHEMA),
  forecast = Schema.opt(Schema.record({
    forecastday = Schema.array(FORECAST_DAY_SCHEMA),
  }, { allow_unknown = true })),
  error = Schema.opt(Schema.custom(function()
    return false, "unexpected error field"
  end)),
}, { allow_unknown = true })

local RESPONSE_SCHEMA = Schema.union(ERROR_RESPONSE_SCHEMA, FORECAST_RESPONSE_SCHEMA)

local WeatherApi = {
  api_key = "2eec368fb9a149dd8a4224549212507",
}
--
-- Create a new instance of the WeatherApi
--
-- @returns WeatherApi
--
function WeatherApi:new(o)
  o = o or {}
  self.__index = self
  setmetatable(o, self)
  return o
end
--
-- Takes a URL to an API endpoint and
-- returns a decoded json object of the result
--
-- @returns JSON
--
function WeatherApi:_makeRequest(url)
  local sink = {}
  socketutil:set_timeout()
  local request = {
    url = url,
    method = "GET",
    sink = ltn12.sink.table(sink),
  }
  -- Make request
  local _, _, headers = http.request(request)
  socketutil:reset_timeout()
  -- Check to see if headers exist
  if headers == nil then
    return nil
  end
  -- Not sure what this does
  local result_response = table.concat(sink)
  -- Output result to debugger
  logger.dbg("result: ", result_response)
  -- Check for result
  if result_response ~= "" then
    local result, err = Schema.decodeJson(result_response, RESPONSE_SCHEMA)
    if result ~= nil then
      return result
    end
    logger.warn("WeatherApi: invalid JSON response:", err)
  end
  return nil
end
--
--
--
-- @returns table of forecast
--
function WeatherApi:getForecast(forecast_days, postal_code)
  -- Construct the endpoint URL
  -- TODO: Put the postal code var in this method
  -- if it's not given, default to origx
  local url = string.format(
    "http://api.weatherapi.com/v1/forecast.json?key=%s&q=%s&days=%s&aqi=no&alerts=no",
    self.api_key,
    postal_code,
    forecast_days
  )
  -- Make the request
  local result = self:_makeRequest(url)
  -- Check to see if the result is empty
  if result == nil then
    return false
  end
  -- Return our result!
  logger.dbg(result)
  return result
end

return WeatherApi
