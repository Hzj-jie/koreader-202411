local ffi
local KOPTContext

describe("ffi/koptcontext module", function()
  local orig_ffi_string

  setup(function()
    require("commonrequire")
    ffi = require("ffi")
    orig_ffi_string = ffi.string
    ffi.string = function(ptr, len)
      if ptr == nil or ptr == ffi.null then
        error(
          "bad argument #1 to 'string' (cannot convert 'NULL' to 'const char *')\n"
            .. debug.traceback()
        )
      end
      return orig_ffi_string(ptr, len)
    end
    KOPTContext = require("ffi/koptcontext")
  end)

  teardown(function()
    ffi.string = orig_ffi_string
  end)

  it("initializes with default settings", function()
    local kc = KOPTContext.new()
    assert.are.equal(1, kc.trim)
    assert.are.equal(1, kc.wrap)
    assert.are.equal(2, kc.columns)
    assert.are.equal(1.2, kc.line_spacing)
    assert.are.equal(0.06, kc.margin)
  end)

  it("serializes and restores rectmaps matching allocated size", function()
    local kc = KOPTContext.new()
    kc:setLanguage("eng")
    kc.rectmaps.n = 2
    kc.rectmaps.na = 10
    kc.rectmaps.wrectmap = ffi.C.malloc(ffi.sizeof("WRECTMAP") * 2)

    local tbl = KOPTContext.totable(kc)
    ffi.C.free(kc.rectmaps.wrectmap)
    kc.rectmaps.wrectmap = nil
    kc.rectmaps.n = 0
    kc.rectmaps.na = 0

    assert.are.equal(2, tbl.rectmaps.n)
    assert.are.equal(2, tbl.rectmaps.na)

    local restored = KOPTContext.fromtable(tbl)
    assert.are.equal(2, restored.rectmaps.n)
    assert.are.equal(2, restored.rectmaps.na)
    if restored.rectmaps.wrectmap ~= nil then
      ffi.C.free(restored.rectmaps.wrectmap)
      restored.rectmaps.wrectmap = nil
    end
  end)

  it("handles version mismatch gracefully by returning nil", function()
    local kc = KOPTContext.new()
    kc:setLanguage("eng")
    kc.rectmaps.n = 1
    kc.rectmaps.na = 1
    kc.rectmaps.wrectmap = ffi.C.malloc(ffi.sizeof("WRECTMAP"))

    local tbl = KOPTContext.totable(kc)
    ffi.C.free(kc.rectmaps.wrectmap)
    kc.rectmaps.wrectmap = nil

    assert.is_not_nil(tbl)
    local restored = KOPTContext.fromtable(tbl)
    assert.is_not_nil(restored)
    if restored.rectmaps.wrectmap ~= nil then
      ffi.C.free(restored.rectmaps.wrectmap)
      restored.rectmaps.wrectmap = nil
    end

    tbl.__version__ = "mismatched_version_0.0.0"
    local mismatch_restored = KOPTContext.fromtable(tbl)
    assert.is_nil(mismatch_restored)
  end)

  it(
    "reflows source bitmap synchronously and asynchronously with precache",
    function()
      local k2pdfopt = KOPTContext.k2pdfopt
      local buf = ffi.new("uint8_t[?]", 100 * 100 * 2)
      ffi.fill(buf, 100 * 100 * 2, 0xFF)

      local function initContext()
        local kc = KOPTContext.new()
        kc:setLanguage("eng")
        kc:setDeviceDim(200, 300)
        kc:setDeviceDPI(150)
        kc:setBBox(0, 0, 100, 100)
        kc.src.width = 100
        kc.src.height = 100
        k2pdfopt.pixmap_to_bmp(kc.src, buf, 2)
        return kc
      end

      local sync_kc, bg_kc, free_kc
      finally(function()
        if sync_kc then
          sync_kc:free()
        end
        if bg_kc then
          bg_kc:free()
        end
        if free_kc then
          free_kc:free()
        end
      end)

      sync_kc = initContext()
      sync_kc:reflow()
      assert.is_true(sync_kc.dst.width > 0)
      assert.is_true(sync_kc.dst.height > 0)
      assert.is_true(sync_kc.dst.data ~= nil)
      local sync_bb = sync_kc:dstToBlitBuffer()
      assert.is_not_nil(sync_bb)
      sync_bb:free()
      local sw, sh = sync_kc:getPageDim()
      assert.is_true(sw > 0)
      assert.is_true(sh > 0)

      bg_kc = initContext()
      bg_kc:setPreCache()
      bg_kc:reflow()
      local usleep = require("ffi/util").usleep
      for _ = 1, 5000 do
        if bg_kc.precache == 0 then
          break
        end
        usleep(1000)
      end
      assert.are.equal(0, bg_kc.precache)
      assert.are.equal(1, bg_kc:isPreCache())
      assert.is_true(bg_kc:waitForPreCache())
      assert.is_false(bg_kc:waitForPreCache())
      assert.is_true(bg_kc.dst.width > 0)
      assert.is_true(bg_kc.dst.height > 0)
      assert.is_true(bg_kc.dst.data ~= nil)
      local bg_bb = bg_kc:dstToBlitBuffer()
      assert.is_not_nil(bg_bb)
      bg_bb:free()
      local bw, bh = bg_kc:getPageDim()
      assert.are.equal(0, bg_kc:isPreCache())
      assert.is_true(bw > 0)
      assert.is_true(bh > 0)

      free_kc = initContext()
      free_kc:setPreCache()
      free_kc:reflow()
      free_kc:free()
      assert.are.equal(0, free_kc:isPreCache())
      assert.is_false(free_kc:waitForPreCache())
    end
  )
end)
