local logger = require("logger")
local util = require("util")

local LibLipcs = {
  lipc_get_prop = "/usr/bin/lipc-get-prop",
  lipc_set_prop = "/usr/bin/lipc-set-prop",
}

local haslipc, lipc = pcall(require, "liblipclua")

if not haslipc then
  logger.warn("Couldn't load liblipclua: ", lipc)
end

local openlipc
if haslipc then
  openlipc = require("libopenlipclua")
end

local Fake = {}
function Fake:get_string_property() end
function Fake:set_string_property() end
function Fake:get_int_property() end
function Fake:set_int_property() end
function Fake:access_hash_property() end
function Fake:new_hasharray() end
function Fake:register_int_property() end
function Fake:close() end
-- Extensions
function Fake:read_hash_property() end

local function readCliProp(flag, publisher, prop)
  assert(type(publisher) == "string")
  assert(type(prop) == "string")
  local cmd = util.shell_escape({ LibLipcs.lipc_get_prop, flag, publisher, prop })
    .. " 2>/dev/null; printf '\\n%d' $?"
  local std_out = io.popen(cmd, "r")
  if not std_out then
    return nil
  end
  local out = std_out:read("*a")
  std_out:close()
  if not out then
    return nil
  end
  local body, code = out:match("^(.*)\n(%d+)$")
  if code ~= "0" then
    return nil
  end
  return body
end

local function writeCliProp(flag, publisher, prop, formatted_value)
  os.execute(
    util.shell_escape({
      LibLipcs.lipc_set_prop,
      flag,
      publisher,
      prop,
      formatted_value,
    }) .. " >/dev/null 2>&1"
  )
end

local Cli = setmetatable({}, { __index = Fake })

function Cli:get_string_property(publisher, prop)
  local body = readCliProp("-s", publisher, prop)
  if body == nil then
    return nil
  end
  return (body:gsub("\r?\n$", ""))
end

function Cli:set_string_property(publisher, prop, value)
  assert(type(publisher) == "string")
  assert(type(prop) == "string")
  assert(type(value) == "string")
  writeCliProp("-s", publisher, prop, value)
end

function Cli:get_int_property(publisher, prop)
  local body = readCliProp("-i", publisher, prop)
  if body == nil then
    return nil
  end
  return tonumber(body:match("^%s*(-?%d+)%s*$"))
end

function Cli:set_int_property(publisher, prop, value)
  assert(type(publisher) == "string")
  assert(type(prop) == "string")
  assert(
    type(value) == "number"
      and math.floor(value) == value
      and value ~= math.huge
      and value ~= -math.huge
  )
  writeCliProp("-i", publisher, prop, string.format("%d", value))
end

function LibLipcs:supported()
  return haslipc
end

function LibLipcs:isFake(v)
  return v == Fake
end

local Wrapper = {}

function Wrapper:new(l)
  local o = {
    l = l,
  }
  setmetatable(o, self)
  self.__index = self
  return o
end

function Wrapper:get_string_property(...)
  local r, o = pcall(self.l.get_string_property, self.l, ...)
  if r then
    return o
  end
  return nil
end

function Wrapper:set_string_property(...)
  pcall(self.l.set_string_property, self.l, ...)
end

function Wrapper:get_int_property(...)
  local r, o = pcall(self.l.get_int_property, self.l, ...)
  if r then
    return o
  end
  return nil
end

function Wrapper:set_int_property(...)
  pcall(self.l.set_int_property, self.l, ...)
end

function Wrapper:access_hash_property(...)
  local r, o = pcall(self.l.access_hash_property, self.l, ...)
  if r then
    return o
  end
  return nil
end

function Wrapper:new_hasharray(...)
  local r, o = pcall(self.l.new_hasharray, self.l, ...)
  if r then
    return o
  end
  return nil
end

function Wrapper:register_int_property(...)
  local r, o = pcall(self.l.register_int_property, self.l, ...)
  if r then
    return o
  end
  return nil
end

function Wrapper:close(...)
  pcall(self.l.close, self.l, ...)
end

-- Extensions
-- access_hash_property with empty input, and always returns to_table().
function Wrapper:read_hash_property(publisher, prop)
  local input = self:new_hasharray()
  if input == nil then
    return nil
  end
  local result = self:access_hash_property(publisher, prop, input)
  input:destroy()
  if result == nil then
    return nil
  end
  local t = result:to_table()
  result:destroy()
  return t
end

function LibLipcs:_hasCli()
  return util.fileExists(self.lipc_get_prop)
    and util.fileExists(self.lipc_set_prop)
end

function LibLipcs:_fallback()
  if self:_hasCli() then
    return Cli
  end
  logger.warn("Couldn't get lipc handle")
  return Fake
end

function LibLipcs:_check(v)
  if v then
    assert(not self:isFake(v) and v ~= Cli)
    return Wrapper:new(v)
  end
  return self:_fallback()
end

-- Clears cached LIPC handles in forked child subprocesses. LIPC connection sockets
-- cannot be safely shared across processes after fork(); resetting them ensures the
-- child acquires its own fresh, independent handle.
function LibLipcs:resetLipcs()
  self._ins = nil
  self._no_name = nil
end

function LibLipcs:accessor()
  if not self._ins then
    if haslipc then
      self._ins = self:_check(
        lipc.init(
          "com.github.koreader-" .. tostring(require("ffi/util").getpid())
        )
      )
    else
      self._ins = self:_fallback()
    end
  end
  return self._ins
end

function LibLipcs:hash_accessor()
  if not haslipc then
    return Fake
  end
  if not self._no_name then
    local v = openlipc.open_no_name()
    if v then
      assert(not self:isFake(v) and v ~= Cli)
      self._no_name = Wrapper:new(v)
    else
      logger.warn("Couldn't get lipc handle")
      self._no_name = Fake
    end
  end
  return self._no_name
end

return LibLipcs
