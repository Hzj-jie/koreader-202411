describe("ffi/blitbuffer module", function()
  local Blitbuffer

  setup(function()
    require("commonrequire")
    Blitbuffer = require("ffi/blitbuffer")
  end)

  describe("inverse-mismatched C blitter fast-path", function()
    local function fillPattern(bb)
      local w, h = bb:getWidth(), bb:getHeight()
      for y = 0, h - 1 do
        for x = 0, w - 1 do
          local v = (x * 29 + y * 53) % 256
          if bb:getType() == Blitbuffer.TYPE_BB8A then
            bb:setPixel(x, y, Blitbuffer.Color8A(v, 0x80))
          else
            bb:setPixel(
              x,
              y,
              Blitbuffer.ColorRGB32(v, (v + 40) % 256, (v + 95) % 256, 0xFF)
            )
          end
        end
      end
    end

    local function assertBuffersMatch(dst_cbb, dst_lua, tolerance, label)
      assert.are.equal(dst_lua:getWidth(), dst_cbb:getWidth())
      assert.are.equal(dst_lua:getHeight(), dst_cbb:getHeight())
      for y = 0, dst_lua:getHeight() - 1 do
        for x = 0, dst_lua:getWidth() - 1 do
          local pc = dst_cbb:getPixel(x, y)
          local pl = dst_lua:getPixel(x, y)
          if tolerance == 0 then
            assert.are.same(
              pl,
              pc,
              string.format("%s pixel mismatch at (%d, %d)", label or "", x, y)
            )
          else
            local c32, l32 = pc:getColorRGB32(), pl:getColorRGB32()
            local msg = string.format(
              "%s at (%d, %d): cbb=(%d,%d,%d,%d) lua=(%d,%d,%d,%d)",
              label or "",
              x,
              y,
              c32.r,
              c32.g,
              c32.b,
              c32.alpha,
              l32.r,
              l32.g,
              l32.b,
              l32.alpha
            )
            assert.is_true(math.abs(c32.r - l32.r) <= tolerance, msg)
            assert.is_true(math.abs(c32.g - l32.g) <= tolerance, msg)
            assert.is_true(math.abs(c32.b - l32.b) <= tolerance, msg)
            assert.are.equal(l32.alpha, c32.alpha, msg)
          end
        end
      end
    end

    it(
      "matches Lua blitDefault across RGB32/BB8/BB8A inverse mismatches and excludes BB4",
      function()
        assert.is_true(Blitbuffer.has_cblitbuffer)
        local was_cbb = Blitbuffer:getUseCBB()
        local allocs = {}
        finally(function()
          Blitbuffer:enableCBB(was_cbb)
          for _, bb in ipairs(allocs) do
            bb:free()
          end
        end)

        local types = {
          Blitbuffer.TYPE_BB8,
          Blitbuffer.TYPE_BB8A,
          Blitbuffer.TYPE_BBRGB16,
          Blitbuffer.TYPE_BBRGB24,
          Blitbuffer.TYPE_BBRGB32,
        }
        local inv_pairs = { { 1, 0 }, { 0, 1 } }

        for _, inv_pair in ipairs(inv_pairs) do
          local src_inv, dst_inv = inv_pair[1], inv_pair[2]
          for _, src_type in ipairs(types) do
            for _, dst_type in ipairs(types) do
              local src = Blitbuffer.new(10, 8, src_type)
              local dst_cbb = Blitbuffer.new(12, 10, dst_type)
              local dst_cbb0 = Blitbuffer.new(12, 10, dst_type)
              local dst_lua = Blitbuffer.new(12, 10, dst_type)
              table.insert(allocs, src)
              table.insert(allocs, dst_cbb)
              table.insert(allocs, dst_cbb0)
              table.insert(allocs, dst_lua)

              Blitbuffer:enableCBB(false)
              fillPattern(src)
              dst_cbb:fill(Blitbuffer.Color8(0x22))
              dst_cbb0:fill(Blitbuffer.Color8(0x22))
              dst_lua:fill(Blitbuffer.Color8(0x22))

              -- CBB reference: 0->0 blit followed by invertRect on the blitted region
              Blitbuffer:enableCBB(true)
              dst_cbb0:blitFrom(src, 3, 2, 1, 1, 6, 5)
              dst_cbb0:invertRect(3, 2, 6, 5)
              dst_cbb0:setInverse(dst_inv)

              src:setInverse(src_inv)
              dst_cbb:setInverse(dst_inv)
              dst_lua:setInverse(dst_inv)

              Blitbuffer:enableCBB(false)
              dst_lua:blitFrom(src, 3, 2, 1, 1, 6, 5)
              Blitbuffer:enableCBB(true)
              dst_cbb:blitFrom(src, 3, 2, 1, 1, 6, 5)

              local label = string.format(
                "inv=(%d->%d) %d->%d",
                src_inv,
                dst_inv,
                src_type,
                dst_type
              )
              assertBuffersMatch(dst_cbb, dst_cbb0, 0, label .. " vs cbb0")

              local is_gray_dst = dst_type == Blitbuffer.TYPE_BB8
                or dst_type == Blitbuffer.TYPE_BB8A
              local has_cbb0_diff = (
                dst_type == Blitbuffer.TYPE_BB8A
                and src_type ~= Blitbuffer.TYPE_BB8A
              )
                or (src_type == Blitbuffer.TYPE_BBRGB16 and is_gray_dst)
              if not has_cbb0_diff then
                local is_rgb_to_gray = is_gray_dst
                  and (
                    src_type == Blitbuffer.TYPE_BBRGB24
                    or src_type == Blitbuffer.TYPE_BBRGB32
                  )
                assertBuffersMatch(
                  dst_cbb,
                  dst_lua,
                  is_rgb_to_gray and 1 or 0,
                  label .. " vs lua"
                )
              end
              if
                src_type == Blitbuffer.TYPE_BB8A
                and dst_type == Blitbuffer.TYPE_BB8A
              then
                assert.are.equal(0x80, dst_cbb:getPixel(3, 2).alpha)
              end
            end
          end
        end

        -- Rotated target + out-of-bounds clipping
        local rsrc = Blitbuffer.new(10, 8, Blitbuffer.TYPE_BBRGB16)
        local rdst_cbb = Blitbuffer.new(12, 10, Blitbuffer.TYPE_BBRGB32)
        local rdst_lua = Blitbuffer.new(12, 10, Blitbuffer.TYPE_BBRGB32)
        table.insert(allocs, rsrc)
        table.insert(allocs, rdst_cbb)
        table.insert(allocs, rdst_lua)
        Blitbuffer:enableCBB(false)
        fillPattern(rsrc)
        rdst_cbb:rotate(90)
        rdst_lua:rotate(90)
        rsrc:setInverse(1)
        rdst_cbb:setInverse(0)
        rdst_lua:setInverse(0)
        rdst_lua:blitFrom(rsrc, 4, 3, 2, 1, 20, 20)
        Blitbuffer:enableCBB(true)
        rdst_cbb:blitFrom(rsrc, 4, 3, 2, 1, 20, 20)
        assertBuffersMatch(rdst_cbb, rdst_lua, 0)

        -- TYPE_BB4 as source or destination falls back cleanly to Lua blitDefault
        local bb4 = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BB4)
        local dst32_c = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BBRGB32)
        local dst32_l = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BBRGB32)
        table.insert(allocs, bb4)
        table.insert(allocs, dst32_c)
        table.insert(allocs, dst32_l)
        Blitbuffer:enableCBB(false)
        fillPattern(bb4)
        bb4:setInverse(1)
        dst32_l:blitFrom(bb4)
        Blitbuffer:enableCBB(true)
        dst32_c:blitFrom(bb4)
        assertBuffersMatch(dst32_c, dst32_l, 0, "bb4->rgb32")

        for _, inv_pair in ipairs(inv_pairs) do
          for _, src_type in ipairs({
            Blitbuffer.TYPE_BBRGB32,
            Blitbuffer.TYPE_BB8,
          }) do
            local src = Blitbuffer.new(8, 8, src_type)
            local bb4_c = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BB4)
            local bb4_l = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BB4)
            table.insert(allocs, src)
            table.insert(allocs, bb4_c)
            table.insert(allocs, bb4_l)
            Blitbuffer:enableCBB(false)
            fillPattern(src)
            src:setInverse(inv_pair[1])
            bb4_c:setInverse(inv_pair[2])
            bb4_l:setInverse(inv_pair[2])
            bb4_l:blitFrom(src)
            Blitbuffer:enableCBB(true)
            bb4_c:blitFrom(src)
            assertBuffersMatch(
              bb4_c,
              bb4_l,
              0,
              string.format(
                "%d->bb4 inv=(%d->%d)",
                src_type,
                inv_pair[1],
                inv_pair[2]
              )
            )
          end
        end
      end
    )

    it(
      "uses C blitter without Lua per-pixel allocations on inverse mismatch",
      function()
        assert.is_true(Blitbuffer.has_cblitbuffer)
        local was_cbb = Blitbuffer:getUseCBB()
        local was_jit = jit.status()
        local src = Blitbuffer.new(16, 16, Blitbuffer.TYPE_BBRGB16)
        local dst_w = Blitbuffer.new(16, 16, Blitbuffer.TYPE_BBRGB24)
        local dst_n = Blitbuffer.new(16, 16, Blitbuffer.TYPE_BBRGB16)
        finally(function()
          collectgarbage("restart")
          if was_jit then
            jit.on()
          end
          Blitbuffer:enableCBB(was_cbb)
          dst_n:free()
          dst_w:free()
          src:free()
        end)

        Blitbuffer:enableCBB(true)
        fillPattern(src)

        local function measureBlitBytes(dst, src_bb)
          jit.off()
          for _ = 1, 10 do
            dst:blitFrom(src_bb)
          end
          collectgarbage()
          collectgarbage()
          collectgarbage("stop")
          local before = collectgarbage("count") * 1024
          for _ = 1, 100 do
            dst:blitFrom(src_bb)
          end
          local per_call = (collectgarbage("count") * 1024 - before) / 100
          collectgarbage("restart")
          return per_call
        end

        -- Case 1: writePNG path (src inv=1 -> dst inv=0)
        src:setInverse(1)
        dst_w:setInverse(0)
        local bytes_write = measureBlitBytes(dst_w, src)
        assert.is_true(
          bytes_write <= 150,
          string.format(
            "expected <= 150 B/call for src inv=1 -> dst inv=0, got %.2f",
            bytes_write
          )
        )

        -- Case 2: Night-mode repaint path (src inv=0 -> dst inv=1)
        src:setInverse(0)
        dst_n:setInverse(1)
        local bytes_night = measureBlitBytes(dst_n, src)
        assert.is_true(
          bytes_night <= 150,
          string.format(
            "expected <= 150 B/call for src inv=0 -> dst inv=1, got %.2f",
            bytes_night
          )
        )
      end
    )
  end)
end)
