-- luacheck: ignore 122
local ffi
local FramebufferIon

describe("ffi/framebuffer_ion module", function()
  local upval_C_idx
  local orig_C
  local dummy_buf

  setup(function()
    require("commonrequire")
    ffi = require("ffi")
    FramebufferIon = require("ffi/framebuffer_ion")
    for i = 1, 20 do
      local name, val = debug.getupvalue(FramebufferIon.init, i)
      if name == "C" then
        upval_C_idx = i
        orig_C = val
        break
      end
    end
    dummy_buf = ffi.new("uint8_t[?]", 524288)
  end)

  after_each(function()
    if upval_C_idx and orig_C then
      debug.setupvalue(FramebufferIon.init, upval_C_idx, orig_C)
    end
  end)

  local function setupMockC()
    debug.setupvalue(
      FramebufferIon.init,
      upval_C_idx,
      setmetatable({
        open = function()
          return 99
        end,
        close = function()
          return 0
        end,
        ioctl = function(fd, req, arg)
          if req == ffi.C.FBIOGET_FSCREENINFO then
            local finfo = ffi.cast("struct fb_fix_screeninfo*", arg)
            finfo.type = ffi.C.FB_TYPE_PACKED_PIXELS
            finfo.smem_len = 500000
            return 0
          elseif req == ffi.C.FBIOGET_VSCREENINFO then
            local vinfo = ffi.cast("struct fb_var_screeninfo*", arg)
            vinfo.xres = 600
            vinfo.yres = 800
            vinfo.bits_per_pixel = 8
            vinfo.rotate = 0
            return 0
          elseif req == ffi.C.ION_IOC_ALLOC then
            ffi.cast("struct ion_allocation_data*", arg).handle = 1
            return 0
          elseif req == ffi.C.ION_IOC_MAP then
            ffi.cast("struct ion_fd_data*", arg).fd = 101
            return 0
          elseif req == ffi.C.ION_IOC_FREE then
            return 0
          end
          return orig_C.ioctl(fd, req, arg)
        end,
        mmap = function()
          return dummy_buf
        end,
        munmap = function()
          return 0
        end,
      }, {
        __index = orig_C,
      })
    )
  end

  it("validates fb_size against smem_len in init", function()
    setupMockC()

    local mock_fb = FramebufferIon:extend({
      fb_node = "/dev/fb0",
      ion_node = "/dev/ion",
      disp_node = "/dev/disp",
      fb_bpp = 8,
      boot_rota = 0,
      debug = function() end,
    })

    mock_fb:init()
    assert.are.equal(480000, mock_fb.fb_size)
    assert.is_not_nil(mock_fb.bb)
    assert.are.equal(600, mock_fb.bb:getWidth())
    assert.are.equal(800, mock_fb.bb:getHeight())
    assert.are.equal(
      600 * 0x100000000,
      tonumber(mock_fb.layer.info.fb.crop.width)
    )
    assert.are.equal(
      800 * 0x100000000,
      tonumber(mock_fb.layer.info.fb.crop.height)
    )
  end)

  it(
    "fails init when smem_len is smaller than fb_size even at 0x1000",
    function()
      setupMockC()

      local mock_fb = FramebufferIon:extend({
        fb_node = "/dev/fb0",
        ion_node = "/dev/ion",
        disp_node = "/dev/disp",
        fb_bpp = 8,
        boot_rota = 0,
        debug = function() end,
        fbinfoOverride = function(_, finfo)
          finfo.smem_len = 0x1000
        end,
      })

      assert.error_matches(function()
        mock_fb:init()
      end, "computed fb memory region too large")
    end
  )

  it("fails init when fb_size exceeds smem_len above 0x1000", function()
    setupMockC()

    local mock_fb = FramebufferIon:extend({
      fb_node = "/dev/fb0",
      ion_node = "/dev/ion",
      disp_node = "/dev/disp",
      fb_bpp = 8,
      boot_rota = 0,
      debug = function() end,
      fbinfoOverride = function(_, finfo)
        finfo.smem_len = 0x2000
      end,
    })

    assert.error_matches(function()
      mock_fb:init()
    end, "computed fb memory region too large")
  end)
end)
