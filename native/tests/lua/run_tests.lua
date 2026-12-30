-- Shared runtime smoke and regression checks for LuaJIT and Lua 5.5 binaries.
-- Must stay within the common Lua 5.1 / Lua 5.5 subset.

local ffi = require("ffi")
local is_luajit = _VERSION == "Lua 5.1"

if is_luajit then
  assert(ffi.libc == "GNU", "unexpected ffi.libc: " .. tostring(ffi.libc))
  assert(require("jit.vmdef"), "failed to load jit.vmdef")
else
  assert(ffi.cast("void (*)()", 0) == ffi.nullptr)
end

-- table.pack / table.unpack with sparse nil holes (no full LUA52COMPAT needed).
local p = table.pack(1, nil, 3, nil)
assert(p.n == 4 and p[1] == 1 and p[2] == nil and p[3] == 3 and p[4] == nil)
local a, b, c, d = table.unpack(p, 1, p.n)
assert(a == 1 and b == nil and c == 3 and d == nil)

-- Basic FFI calls, callbacks, and null pointer comparison.
ffi.cdef([[
  int getpid(void);
  int snprintf(char *s, size_t n, const char *fmt, ...);
]])
assert(ffi.C.getpid() > 0)
local buf = ffi.new("char[256]")
ffi.C.snprintf(buf, 256, "pid: %d", ffi.C.getpid())
assert(ffi.string(buf):find("^pid: "))
local cb = ffi.cast("int (*)(int, int)", function(x, y)
  return x + y
end)
assert(cb(10, 20) == 30)
cb:free()
assert(ffi.cast("void (*)()", 0) == nil)

-- Hot-loop FFI variadic snprintf with mixed double/int args (GPRs and stack spill).
local i2 = ffi.new("int", 2)
local i4 = ffi.new("int", 4)
local i6 = ffi.new("int", 6)
local i8 = ffi.new("int", 8)
local i10 = ffi.new("int", 10)
for i = 1, 200 do
  local n = ffi.C.snprintf(
    buf,
    256,
    "%.1f %d %.2f %d %.1f %d %.1f %d %.2f %d %.1f",
    1.5,
    i2,
    3.25,
    i4,
    5.5,
    i6,
    7.5,
    i8,
    9.75,
    i10,
    11.5
  )
  local s = ffi.string(buf, n)
  assert(
    s == "1.5 2 3.25 4 5.5 6 7.5 8 9.75 10 11.5",
    "snprintf mismatch at " .. i .. ": " .. s
  )
end

-- Simple arithmetic loop.
local sum = 0
for i = 1, 10000 do
  sum = sum + i
end
assert(sum == 50005000)

-- RV64 JIT regression check: lj_asm_patchexit must never patch GC-check exit JALs.
if is_luajit and jit.status and jit.status() and jit.arch == "riscv64" then
  local jutil = require("jit.util")

  jit.flush()
  jit.opt.start("hotloop=10", "hotexit=5")
  local keep = {}
  local function gc_loop(flag)
    local acc = 0
    for i = 1, 100 do
      if flag then
        local t = { i }
        keep[(i % 16) + 1] = t
        acc = acc + t[1]
      else
        acc = acc + 2
      end
    end
    return acc
  end

  assert(gc_loop(true) == 5050)
  local gc_jals = {}
  local before_traces = 0
  for tr = 1, 30 do
    local mc = jutil.tracemc(tr)
    if mc then
      before_traces = before_traces + 1
      local nwords = math.floor(#mc / 4)
      local ptr = ffi.cast("const uint32_t*", mc)
      for w = 0, nwords - 3 do
        if ptr[w] == 0x0010e0b3 and ptr[w + 1] == 0x00050463 then
          gc_jals[#gc_jals + 1] = { tr = tr, w = w, jal = ptr[w + 2] }
        end
      end
    end
  end
  assert(
    #gc_jals >= 1,
    "expected at least one GC-check exit in compiled traces"
  )

  for _ = 1, 30 do
    assert(gc_loop(false) == 200)
  end
  local after_traces = 0
  for tr = 1, 30 do
    if jutil.tracemc(tr) then
      after_traces = after_traces + 1
    end
  end
  assert(after_traces > before_traces, "expected side trace to compile")
  for _, entry in ipairs(gc_jals) do
    local mc = assert(jutil.tracemc(entry.tr))
    local now_jal = ffi.cast("const uint32_t*", mc)[entry.w + 2]
    assert(
      now_jal == entry.jal,
      string.format(
        "GC-check JAL in trace %d word %d was patched: %x -> %x",
        entry.tr,
        entry.w + 2,
        entry.jal,
        now_jal
      )
    )
  end
end
