--[[--
Lightweight schema validation and repair helpers.

Provides two boundary modes built from shared descriptors:
- `Schema.repair(dest, spec)`: in-place sanitization for local settings tables,
  accepting hybrid plain-table samples and inline descriptors.
- `Schema.parse(value, spec, opts)` / `Schema.decodeJson(...)`: pure,
  fail-closed descriptor validation for untrusted/remote inputs.
- `Schema.const(tbl, name)`: recursive direct-metatable guard making
  constant tables fail fast on undefined reads and new-key writes.
]]

local logger = require("logger")

local Schema = {}

local REGISTRY = debug.getregistry()
local SCHEMA_TAG = REGISTRY._koreader_schema_tag
if not SCHEMA_TAG then
  SCHEMA_TAG = {}
  REGISTRY._koreader_schema_tag = SCHEMA_TAG
end

local function isDescriptor(v)
  return type(v) == "table" and v[SCHEMA_TAG] ~= nil
end

local function makeSchema(kind, fields)
  local desc = fields or {}
  desc[SCHEMA_TAG] = kind
  return desc
end

local function warn(...)
  return (package.loaded.logger or logger).warn(...)
end

local function isNull(v)
  if v == nil then
    return true
  end
  local rj = package.loaded.rapidjson
  return rj ~= nil and v == rj.null
end

local function isFiniteNumber(v)
  return type(v) == "number"
    and v == v
    and v ~= math.huge
    and v ~= -math.huge
end

local function toInt(v)
  -- Restrict to signed 64-bit integer range identically on LuaJIT and Lua 5.5,
  -- normalizing -0.0 and integer-valued floats to integer 0 / math.floor(v).
  if
    isFiniteNumber(v)
    and v >= -9223372036854775808.0
    and v < 9223372036854775808.0
    and math.floor(v) == v
  then
    local iv = math.floor(v)
    return iv == 0 and 0 or iv
  end
  return nil
end

local function pathJoin(base, seg)
  if type(seg) == "number" then
    return (base or "") .. "[" .. seg .. "]"
  end
  local key = tostring(seg)
  if key:match("^[A-Za-z_][A-Za-z0-9_]*$") then
    return base and (base .. "." .. key) or key
  end
  return (base or "") .. "[" .. string.format("%q", key) .. "]"
end

local function fail(path, msg)
  return nil, path and (path .. ": " .. msg) or msg
end

local function deepCopy(v, active)
  local t = type(v)
  if t == "number" then
    assert(isFiniteNumber(v), "Schema default number must be finite")
    return v
  end
  if t ~= "table" then
    return v
  end
  active = active or {}
  assert(not active[v], "Schema default table must not be cyclic")
  active[v] = true
  local out = {}
  for k, val in pairs(v) do
    assert(
      type(k) ~= "number" or isFiniteNumber(k),
      "Schema default key must be finite"
    )
    out[k] = deepCopy(val, active)
  end
  active[v] = nil
  return out
end

local PARSERS
local parseNode

local function checkRange(v, min_v, max_v, path, kind_label)
  if min_v ~= nil and v < min_v then
    return fail(path, "expected " .. kind_label .. " >= " .. min_v .. ", got " .. v)
  end
  if max_v ~= nil and v > max_v then
    return fail(path, "expected " .. kind_label .. " <= " .. max_v .. ", got " .. v)
  end
  return v, nil
end

PARSERS = {
  bool = function(v, _spec, path)
    if type(v) ~= "boolean" then
      return fail(path, "expected boolean, got " .. type(v))
    end
    return v, nil
  end,

  int = function(v, spec, path)
    local iv = toInt(v)
    if iv == nil then
      return fail(path, "expected integer, got " .. type(v))
    end
    return checkRange(iv, spec.min, spec.max, path, "integer")
  end,

  num = function(v, spec, path)
    if not isFiniteNumber(v) then
      return fail(path, "expected finite number, got " .. type(v))
    end
    return checkRange(v, spec.min, spec.max, path, "finite number")
  end,

  str = function(v, spec, path)
    if type(v) ~= "string" then
      return fail(path, "expected string, got " .. type(v))
    end
    if spec.trim then
      v = v:match("^%s*(.-)%s*$")
    end
    if spec.nonempty and v == "" then
      return fail(path, "expected non-empty string")
    end
    if spec.pattern and not v:match(spec.pattern) then
      return fail(path, "string does not match pattern")
    end
    return v, nil
  end,

  literal = function(v, spec, path)
    if v ~= spec.value then
      return fail(path, "expected " .. tostring(spec.value) .. ", got " .. tostring(v))
    end
    return spec.value, nil
  end,

  enum = function(v, spec, path)
    local canonical = spec.allowed[v]
    if canonical == nil then
      return fail(path, "unexpected enum value " .. tostring(v))
    end
    return canonical, nil
  end,

  table = function(v, _spec, path)
    if type(v) ~= "table" then
      return fail(path, "expected table, got " .. type(v))
    end
    return v, nil
  end,

  any = function(v, _spec, path)
    if type(v) == "number" and not isFiniteNumber(v) then
      return fail(path, "expected finite number, got " .. tostring(v))
    end
    return v, nil
  end,

  custom = function(v, spec, path)
    local ok, err = spec.fn(v)
    if not ok then
      return fail(path, type(err) == "string" and err or "custom validation failed")
    end
    return v, nil
  end,

  union = function(v, spec, path, opts, active)
    local last_err
    for _, variant in ipairs(spec.variants) do
      local parsed, err = parseNode(v, variant, path, opts, active)
      if err == nil then
        return parsed, nil
      end
      last_err = err
    end
    return nil, last_err or select(2, fail(path, "value did not match any union variant"))
  end,

  record = function(v, spec, path, opts, active)
    if type(v) ~= "table" then
      return fail(path, "expected table, got " .. type(v))
    end
    if active[v] then
      return fail(path, "cyclic table")
    end
    local strict, allow_unknown
    if spec.strict ~= nil or spec.allow_unknown ~= nil then
      strict = spec.strict
      allow_unknown = spec.allow_unknown
    elseif opts then
      strict = opts.strict
      allow_unknown = opts.allow_unknown
    end
    active[v] = true
    local out = {}
    for k, field_spec in pairs(spec.fields) do
      local pval, err = parseNode(v[k], field_spec, pathJoin(path, k), opts, active)
      if err ~= nil then
        active[v] = nil
        return nil, err
      end
      if pval ~= nil then
        out[k] = pval
      end
    end
    if strict or allow_unknown then
      for k, raw_val in pairs(v) do
        if spec.fields[k] == nil then
          local kpath = pathJoin(path, k)
          if strict then
            active[v] = nil
            return fail(kpath, "unknown key")
          end
          if type(raw_val) == "number" and not isFiniteNumber(raw_val) then
            active[v] = nil
            return fail(kpath, "expected finite number, got " .. tostring(raw_val))
          end
          if not isNull(raw_val) then
            out[k] = raw_val
          end
        end
      end
    end
    active[v] = nil
    return out, nil
  end,

  array = function(v, spec, path, opts, active)
    if type(v) ~= "table" then
      return fail(path, "expected array table, got " .. type(v))
    end
    if active[v] then
      return fail(path, "cyclic table")
    end
    local count = 0
    local max_i = 0
    for k in pairs(v) do
      local ik = toInt(k)
      if not ik or ik < 1 then
        return fail(pathJoin(path, k), "expected positive integer array index")
      end
      count = count + 1
      if ik > max_i then
        max_i = ik
      end
    end
    if count ~= max_i then
      for i = 1, count do
        if v[i] == nil then
          return fail(pathJoin(path, i), "missing element in sparse array")
        end
      end
    end
    if spec.min_len ~= nil and count < spec.min_len then
      return fail(path, "expected array length >= " .. spec.min_len .. ", got " .. count)
    end
    if spec.max_len ~= nil and count > spec.max_len then
      return fail(path, "expected array length <= " .. spec.max_len .. ", got " .. count)
    end
    active[v] = true
    local out = {}
    for i = 1, count do
      local ipath = pathJoin(path, i)
      local pval, err = parseNode(v[i], spec.elem, ipath, opts, active)
      if err ~= nil then
        active[v] = nil
        return nil, err
      end
      if pval == nil then
        active[v] = nil
        return fail(ipath, "array element cannot be nil")
      end
      out[i] = pval
    end
    active[v] = nil
    return out, nil
  end,

  map = function(v, spec, path, opts, active)
    if type(v) ~= "table" then
      return fail(path, "expected map table, got " .. type(v))
    end
    if active[v] then
      return fail(path, "cyclic table")
    end
    active[v] = true
    local out = {}
    local seen_keys = {}
    for k, raw_val in pairs(v) do
      local kpath = pathJoin(path, k)
      local pk, kerr = parseNode(k, spec.key, kpath, opts, active)
      if kerr ~= nil then
        active[v] = nil
        return nil, kerr
      end
      if pk == nil then
        active[v] = nil
        return fail(kpath, "map key cannot be nil")
      end
      if seen_keys[pk] then
        active[v] = nil
        return fail(kpath, "duplicate normalized map key")
      end
      seen_keys[pk] = true
      local pval, verr = parseNode(raw_val, spec.val, kpath, opts, active)
      if verr ~= nil then
        active[v] = nil
        return nil, verr
      end
      if pval ~= nil then
        out[pk] = pval
      end
    end
    active[v] = nil
    return out, nil
  end,
}

parseNode = function(v, spec, path, opts, active)
  assert(isDescriptor(spec), "Schema spec must be a descriptor")
  local kind = spec[SCHEMA_TAG]
  if kind == "opt" then
    if isNull(v) then
      return deepCopy(spec.default), nil
    end
    return parseNode(v, spec.inner, path, opts, active)
  end
  if isNull(v) then
    return fail(path, "expected " .. kind .. ", got " .. (v == nil and "nil" or "null"))
  end
  return PARSERS[kind](v, spec, path, opts, active)
end

local function normalizeDefault(default, spec)
  if default == nil then
    return nil
  end
  local parsed, err = parseNode(default, spec, "default", nil, {})
  assert(err == nil, "Schema invalid default: " .. tostring(err))
  return deepCopy(parsed)
end

local function buildRangeSchema(kind, opts, parse_bound, bound_name)
  assert(opts == nil or type(opts) == "table", "Schema." .. kind .. " opts must be a table")
  local min_v = opts and opts.min
  local max_v = opts and opts.max
  if min_v ~= nil then
    min_v = assert(parse_bound(min_v), "Schema." .. kind .. " min must be " .. bound_name)
  end
  if max_v ~= nil then
    max_v = assert(parse_bound(max_v), "Schema." .. kind .. " max must be " .. bound_name)
  end
  assert(min_v == nil or max_v == nil or min_v <= max_v, "Schema." .. kind .. " min must be <= max")
  local spec = makeSchema(kind, { min = min_v, max = max_v })
  spec.default = normalizeDefault(opts and opts.default, spec)
  return spec
end

function Schema.bool(default)
  assert(default == nil or type(default) == "boolean", "Schema.bool default must be boolean")
  return makeSchema("bool", { default = default })
end

function Schema.int(opts)
  return buildRangeSchema("int", opts, toInt, "an integer")
end

function Schema.num(opts)
  return buildRangeSchema("num", opts, function(n)
    return isFiniteNumber(n) and n or nil
  end, "finite")
end

function Schema.str(opts)
  assert(opts == nil or type(opts) == "table", "Schema.str opts must be a table")
  local nonempty = opts and opts.nonempty
  local trim = opts and opts.trim
  local pattern = opts and opts.pattern
  assert(nonempty == nil or type(nonempty) == "boolean", "Schema.str nonempty must be boolean")
  assert(trim == nil or type(trim) == "boolean", "Schema.str trim must be boolean")
  if pattern ~= nil then
    assert(type(pattern) == "string", "Schema.str pattern must be string")
    assert(pcall(string.match, "", pattern), "Schema.str pattern must be valid")
  end
  local spec = makeSchema("str", {
    nonempty = nonempty,
    trim = trim,
    pattern = pattern,
  })
  spec.default = normalizeDefault(opts and opts.default, spec)
  return spec
end

function Schema.literal(val)
  local vt = type(val)
  assert(
    vt == "boolean" or vt == "string" or isFiniteNumber(val),
    "Schema.literal expects boolean, string, or finite number"
  )
  return makeSchema("literal", { value = val, default = val })
end

function Schema.enum(values, default)
  assert(type(values) == "table" and next(values) ~= nil, "Schema.enum expects non-empty table")
  local allowed = {}
  for _, item in pairs(values) do
    local it = type(item)
    assert(
      it == "boolean" or it == "string" or isFiniteNumber(item),
      "Schema.enum values must be boolean, string, or finite number"
    )
    allowed[item] = item
  end
  local spec = makeSchema("enum", { allowed = allowed })
  spec.default = normalizeDefault(default, spec)
  return spec
end

function Schema.table(default)
  assert(default == nil or type(default) == "table", "Schema.table default must be a table")
  return makeSchema("table", { default = deepCopy(default) })
end

function Schema.any(default)
  local spec = makeSchema("any")
  spec.default = normalizeDefault(default, spec)
  return spec
end

function Schema.opt(spec, default)
  assert(isDescriptor(spec), "Schema.opt expects a schema descriptor")
  return makeSchema("opt", {
    inner = spec,
    default = normalizeDefault(default, spec),
  })
end

function Schema.union(...)
  local variants = { ... }
  assert(#variants >= 2, "Schema.union expects at least two descriptors")
  for i = 1, #variants do
    assert(isDescriptor(variants[i]), "Schema.union variants must be descriptors")
  end
  return makeSchema("union", { variants = variants })
end

function Schema.custom(fn, default)
  assert(type(fn) == "function", "Schema.custom expects a function")
  local spec = makeSchema("custom", { fn = fn })
  spec.default = normalizeDefault(default, spec)
  return spec
end

function Schema.record(fields, opts)
  assert(type(fields) == "table", "Schema.record fields must be a table")
  assert(opts == nil or type(opts) == "table", "Schema.record opts must be a table")
  assert(
    not (opts and opts.allow_unknown and opts.strict),
    "Schema.record opts cannot combine allow_unknown and strict"
  )
  local copy = {}
  for k, field_spec in pairs(fields) do
    assert(isDescriptor(field_spec), "Schema.record field '" .. tostring(k) .. "' must be a descriptor")
    copy[k] = field_spec
  end
  return makeSchema("record", {
    fields = copy,
    allow_unknown = opts and opts.allow_unknown,
    strict = opts and opts.strict,
  })
end

function Schema.array(elem, opts)
  assert(isDescriptor(elem), "Schema.array elem must be a descriptor")
  assert(opts == nil or type(opts) == "table", "Schema.array opts must be a table")
  local min_len = opts and opts.min_len
  local max_len = opts and opts.max_len
  if min_len ~= nil then
    min_len = assert(toInt(min_len), "Schema.array min_len must be an integer")
    assert(min_len >= 0, "Schema.array min_len must be >= 0")
  end
  if max_len ~= nil then
    max_len = assert(toInt(max_len), "Schema.array max_len must be an integer")
    assert(max_len >= 0, "Schema.array max_len must be >= 0")
  end
  assert(min_len == nil or max_len == nil or min_len <= max_len, "Schema.array min_len must be <= max_len")
  local spec = makeSchema("array", {
    elem = elem,
    min_len = min_len,
    max_len = max_len,
  })
  spec.default = normalizeDefault(opts and opts.default, spec)
  return spec
end

function Schema.map(key_spec, val_spec, opts)
  assert(isDescriptor(key_spec), "Schema.map key_spec must be a descriptor")
  assert(isDescriptor(val_spec), "Schema.map val_spec must be a descriptor")
  assert(opts == nil or type(opts) == "table", "Schema.map opts must be a table")
  local spec = makeSchema("map", {
    key = key_spec,
    val = val_spec,
  })
  spec.default = normalizeDefault(opts and opts.default, spec)
  return spec
end

local repairValue
local REPAIR_PARSE_OPTS = { allow_unknown = true }

local function repairFields(dest, fields, path, active_spec)
  if type(dest) ~= "table" then
    if dest ~= nil then
      warn("Schema.repair: unexpected container type", path or "<root>", type(dest), "expected table")
    end
    dest = {}
  end
  for k, field_spec in pairs(fields) do
    dest[k] = repairValue(dest[k], field_spec, pathJoin(path, k), active_spec)
  end
  return dest
end

local function compareMapKeys(a, b)
  local sa, sb = tostring(a), tostring(b)
  if sa ~= sb then
    return sa < sb
  end
  return type(a) < type(b)
end

local function repairMap(dest, spec, path, active_spec)
  if type(dest) ~= "table" then
    if dest ~= nil then
      warn("Schema.repair: unexpected container type", path or "<root>", type(dest), "expected map table")
    end
    return deepCopy(spec.default or {})
  end
  local keys = {}
  for k in pairs(dest) do
    keys[#keys + 1] = k
  end
  table.sort(keys, compareMapKeys)

  local seen_keys = {}
  local canonical = {}
  local rekeyed = {}
  for i = 1, #keys do
    local k = keys[i]
    local raw_val = dest[k]
    local kpath = pathJoin(path, k)
    local pk, kerr = parseNode(k, spec.key, kpath, REPAIR_PARSE_OPTS, {})
    if kerr ~= nil or pk == nil then
      warn("Schema.repair:", kerr or (kpath .. ": invalid map key"))
      dest[k] = nil
    else
      local entry = {
        k = k,
        pk = pk,
        kpath = kpath,
        raw_val = raw_val,
      }
      if pk == k then
        canonical[#canonical + 1] = entry
      else
        rekeyed[#rekeyed + 1] = entry
      end
    end
  end

  -- Canonical keys claim their slot before normalized keys so hash order
  -- never alters precedence, duplicate detection, or warning counts.
  for i = 1, #canonical do
    local entry = canonical[i]
    seen_keys[entry.pk] = true
    dest[entry.k] = repairValue(entry.raw_val, spec.val, entry.kpath, active_spec)
  end
  for i = 1, #rekeyed do
    local entry = rekeyed[i]
    dest[entry.k] = nil
    if seen_keys[entry.pk] then
      warn("Schema.repair:", entry.kpath, "duplicate normalized map key")
    else
      seen_keys[entry.pk] = true
      dest[entry.pk] = repairValue(entry.raw_val, spec.val, entry.kpath, active_spec)
    end
  end
  return dest
end

local function findSingleContainerVariant(spec)
  local found
  for _, variant in ipairs(spec.variants) do
    local vk = variant[SCHEMA_TAG]
    if vk == "record" or vk == "map" then
      if found ~= nil then
        return nil
      end
      found = variant
    end
  end
  return found
end

local function repairFallback(kind, spec)
  if kind == "array" and spec.default == nil then
    return {}
  end
  return deepCopy(spec.default)
end

repairValue = function(v, spec, path, active_spec)
  if not isDescriptor(spec) then
    local sv_type = type(spec)
    if sv_type == "table" then
      assert(not active_spec[spec], "Schema.repair: cyclic spec")
      active_spec[spec] = true
      local out = repairFields(v, spec, path, active_spec)
      active_spec[spec] = nil
      return out
    end
    if sv_type == "number" then
      assert(isFiniteNumber(spec), "Schema.repair: sample number must be finite")
    else
      assert(
        sv_type == "boolean" or sv_type == "string",
        "Schema.repair: unsupported sample type " .. sv_type
      )
    end
    if type(v) ~= sv_type or (sv_type == "number" and not isFiniteNumber(v)) then
      if v ~= nil then
        warn("Schema.repair: unexpected value for", path or "<root>", type(v), "expected", sv_type)
      end
      return spec
    end
    return v
  end

  local kind = spec[SCHEMA_TAG]
  if kind == "record" then
    assert(not active_spec[spec], "Schema.repair: cyclic spec")
    active_spec[spec] = true
    local out = repairFields(v, spec.fields, path, active_spec)
    active_spec[spec] = nil
    return out
  end
  if kind == "map" then
    assert(not active_spec[spec], "Schema.repair: cyclic spec")
    active_spec[spec] = true
    local out = repairMap(v, spec, path, active_spec)
    active_spec[spec] = nil
    return out
  end
  if kind == "opt" then
    if isNull(v) then
      return deepCopy(spec.default)
    end
    local inner_kind = spec.inner[SCHEMA_TAG]
    if (inner_kind == "record" or inner_kind == "map") and type(v) == "table" then
      return repairValue(v, spec.inner, path, active_spec)
    end
    if inner_kind == "union" and type(v) == "table" then
      local container = findSingleContainerVariant(spec.inner)
      if container then
        -- Prefer in-place repair for the single record/map variant unless an
        -- earlier (or matching non-container) variant like array/table claims v.
        local non_container_matched = false
        for _, variant in ipairs(spec.inner.variants) do
          if variant ~= container then
            local _, verr = parseNode(v, variant, path, REPAIR_PARSE_OPTS, {})
            if verr == nil then
              non_container_matched = true
              break
            end
          elseif select(2, parseNode(v, container, path, REPAIR_PARSE_OPTS, {})) == nil then
            break
          end
        end
        if not non_container_matched then
          return repairValue(v, container, path, active_spec)
        end
      end
    end
    local parsed, err = parseNode(v, spec.inner, path, REPAIR_PARSE_OPTS, {})
    if err == nil then
      return parsed
    end
    warn("Schema.repair:", err)
    return deepCopy(spec.default)
  end
  assert(
    kind ~= "union",
    "Schema.repair: bare union requires Schema.opt(Schema.union(...), default)"
  )
  if kind == "table" then
    if type(v) == "table" then
      return v
    end
    if v ~= nil then
      warn("Schema.repair: unexpected value for", path or "<root>", type(v), "expected table")
    end
    return deepCopy(spec.default or {})
  end
  if kind == "array" then
    assert(
      spec.default ~= nil or (spec.min_len or 0) == 0,
      "Schema.repair: non-empty array requires default"
    )
  else
    assert(spec.default ~= nil, "Schema.repair: " .. kind .. " requires default")
  end

  if isNull(v) then
    if v ~= nil then
      warn("Schema.repair: unexpected null for", path or "<root>")
    end
    return repairFallback(kind, spec)
  end
  local parsed, err = parseNode(v, spec, path, REPAIR_PARSE_OPTS, {})
  if err == nil then
    return parsed
  end
  warn("Schema.repair:", err)
  return repairFallback(kind, spec)
end

local function validateParseOpts(opts, caller)
  if opts ~= nil then
    assert(type(opts) == "table", caller .. " opts must be a table")
    assert(
      not (opts.allow_unknown and opts.strict),
      caller .. " opts cannot combine allow_unknown and strict"
    )
  end
end

function Schema.repair(dest, spec)
  assert(
    type(spec) == "table",
    "Schema.repair spec must be a table or schema descriptor"
  )
  return (repairValue(dest, spec, nil, {}))
end

function Schema.parse(value, spec, opts)
  assert(isDescriptor(spec), "Schema.parse spec must be a schema descriptor")
  validateParseOpts(opts, "Schema.parse")
  return parseNode(value, spec, nil, opts, {})
end

function Schema.decodeJson(raw, spec, opts)
  assert(isDescriptor(spec), "Schema.decodeJson spec must be a schema descriptor")
  validateParseOpts(opts, "Schema.decodeJson")
  if type(raw) ~= "string" then
    return nil, "expected JSON string, got " .. type(raw)
  end
  local rapidjson = require("rapidjson")
  local decoded, err = rapidjson.decode(raw, opts and opts.decode_opts)
  if err ~= nil then
    return nil, err
  end
  return Schema.parse(decoded, spec, opts)
end

function Schema.filterArray(value, elem_spec, opts)
  assert(isDescriptor(elem_spec), "Schema.filterArray elem_spec must be a descriptor")
  validateParseOpts(opts, "Schema.filterArray")
  if type(value) ~= "table" then
    return nil, "expected array table, got " .. type(value)
  end
  local int_keys = {}
  local max_i = 0
  for k in pairs(value) do
    local ik = toInt(k)
    if ik and ik >= 1 then
      int_keys[#int_keys + 1] = ik
      if ik > max_i then
        max_i = ik
      end
    else
      warn("Schema.filterArray: dropping non-array key", tostring(k))
    end
  end
  if #int_keys < max_i then
    warn("Schema.filterArray: compacting sparse array gaps")
  end
  table.sort(int_keys)
  local out = {}
  for i = 1, #int_keys do
    local idx = int_keys[i]
    local pval, err = parseNode(value[idx], elem_spec, pathJoin(nil, idx), opts, {})
    if err == nil and pval ~= nil then
      out[#out + 1] = pval
    else
      warn(
        "Schema.filterArray: dropping invalid item at",
        idx,
        err or "element evaluated to nil"
      )
    end
  end
  return out, nil
end

local IPAIRS_ITER = ipairs({})

local function guardConstTable(t, path, seen)
  if seen[t] then
    return
  end
  seen[t] = true
  setmetatable(t, {
    __index = function(_, k)
      -- Lua 5.5 ipairs() probes t[#t + 1] via __index inside the built-in iterator.
      if type(k) == "number" then
        local info = debug.getinfo(2, "f")
        if info and info.func == IPAIRS_ITER then
          return nil
        end
      end
      error(string.format("%s: undefined key %q", path, tostring(k)), 2)
    end,
    __newindex = function(_, k)
      error(string.format("%s: cannot add key %q", path, tostring(k)), 2)
    end,
  })
  for k, v in pairs(t) do
    if
      type(v) == "table"
      and getmetatable(v) == nil
      and not isDescriptor(v)
      and not seen[v]
    then
      guardConstTable(v, pathJoin(path, k), seen)
    end
  end
end

function Schema.const(tbl, name)
  assert(type(tbl) == "table", "Schema.const expects a table")
  assert(not isDescriptor(tbl), "Schema.const cannot wrap a schema descriptor")
  assert(
    getmetatable(tbl) == nil,
    "Schema.const expects a plain table without metatable"
  )
  assert(
    name == nil or (type(name) == "string" and name ~= ""),
    "Schema.const name must be a non-empty string"
  )
  guardConstTable(tbl, name or "const", {})
  return tbl
end

return Schema
