local ffiUtil = require("ffi/util")
local logger = require("logger")
local util = require("util")

local Configurable = {}

local function validateTable(dest, sample)
  if type(dest) ~= "table" then
    if dest ~= nil then
      logger.warn("Configurable: unexpected table value type", type(dest))
    end
    dest = {}
  end
  for k, sv in pairs(sample) do
    local sv_type = type(sv)
    if sv_type == "table" then
      dest[k] = validateTable(dest[k], sv)
    else
      local dv = dest[k]
      local dv_type = type(dv)
      if
        dv_type ~= sv_type
        or (
          sv_type == "number"
          and (dv ~= dv or dv == math.huge or dv == -math.huge)
        )
      then
        if dv ~= nil then
          logger.warn(
            "Configurable: unexpected value type for key",
            k,
            dv_type,
            "expected",
            sv_type
          )
        end
        dest[k] = sv
      end
    end
  end
  return dest
end

local function readValidatedTable(settings, settings_key, fallback)
  return validateTable(
    settings:readTableRef(settings_key, util.tableDeepCopy(fallback)),
    fallback
  )
end

function Configurable:new(o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  return o
end

function Configurable:hash(list)
  for key, value in ffiUtil.orderedPairs(self) do
    local value_type = type(value)
    if value_type == "number" or value_type == "string" then
      table.insert(list, value)
    end
  end
end

function Configurable:loadDefaults(config_options)
  local prefix = config_options.prefix .. "_"
  for i = 1, #config_options do
    local options = config_options[i].options
    for j = 1, #options do
      local key = options[j].name
      local default_value = options[j].default_value
      if default_value ~= nil then
        -- This is dedicated for font_fine_tune, it shouldn't be saved at all,
        -- thus no default value.
        local settings_key = prefix .. key
        if G_reader_settings:has(settings_key) then
          if
            type(default_value) == "number" or type(default_value) == "string"
          then
            self[key] = G_reader_settings:read(settings_key)
          elseif type(default_value) == "table" then
            self[key] = readValidatedTable(
              G_reader_settings,
              settings_key,
              default_value
            )
          else
            assert(false)
          end
        elseif type(default_value) == "table" then
          self[key] = util.tableDeepCopy(default_value)
        else
          self[key] = default_value
        end
        assert(self[key] ~= nil)
      end
    end
  end
  local defaults = util.tableDeepCopy(self)
  -- Avoid copying defaults again.
  self.defaults = defaults
end

function Configurable:load(settings, prefix)
  for key, value in pairs(self) do
    local settings_key = prefix .. key
    if settings:has(settings_key) then
      local value_type = type(value)
      if value_type == "number" or value_type == "string" then
        self[key] = settings:read(settings_key)
      elseif value_type == "table" then
        self[key] = readValidatedTable(settings, settings_key, value)
      else
        assert(false)
      end
    end
    assert(self[key] ~= nil)
  end
end

function Configurable:save(settings, prefix)
  for key, value in pairs(self) do
    if key ~= "defaults" then
      local value_type = type(value)
      if
        value_type == "number"
        or value_type == "string"
        or value_type == "table"
      then
        settings:save(prefix .. key, value, self.defaults[key])
      else
        assert(false)
      end
    end
  end
end

return Configurable
