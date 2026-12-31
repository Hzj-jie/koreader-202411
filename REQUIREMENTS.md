# Lua Runtime Requirements

This document defines the Lua runtime contract required to run `koreader-202411` (independent of any specific runtime implementation or fork).

## Baseline

The baseline contract is **Lua 5.1 / LuaJIT 2.1 without `-DLUAJIT_ENABLE_LUA52COMPAT`**:

- **Libraries & FFI:** LuaJIT-compatible `ffi`, `bit`, `jit`, and `string.buffer` (binary `encode` / `decode`).
- **C API / ABI:** Lua 5.1 C API and ABI compatibility for bundled C modules (`luaL_Buffer`, pseudo-indices, and `cdata` type inspection).
- **Language & Syntax:** `LL` / `ULL` 64-bit integer suffixes, mutable `for`-loop control variables, and cross-type userdata `__eq` metamethods.
- **Core Runtime Semantics:**
  - `os.execute()` returns the raw integer status from `system()` (not Lua 5.2+ boolean/reason/code results).
  - `coroutine.running()` returns `nil` on the main thread (single return value).
  - LuaJIT `%.14g` float formatting (without appending `.0` or escalating to `%.17g`) and finite-float truncation toward zero on integer coercion.
  - `newproxy` on Lua 5.1 (`ffi/__gc.lua` uses native `setmetatable` on Lua 5.2+).
- **glibc Extensions:** glibc/POSIX conversion flags (`-`, `_`, `0`, `^`, `#`) in `os.date` and `'e'` (`O_CLOEXEC`) in `io.open`.

## Additional KOReader LuaJIT Extensions

Beyond vanilla LuaJIT 2.1 (with `LUA52COMPAT` disabled), the contract includes:

- **`table.pack` / `table.unpack`:** Exposed unconditionally without enabling the rest of `-DLUAJIT_ENABLE_LUA52COMPAT`.
- **`ffi.libc`:** Retained as part of the upstream KOReader LuaJIT contract (even though this repository does not call it yet).

## Verification

Compatibility with this contract is verified by running the unit test suite (`./run_tests.sh`) on both bundled runtimes (`./luajit` and `./lua`).
