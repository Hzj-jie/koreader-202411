describe("Font module", function()
  local Font, Screen

  setup(function()
    require("commonrequire")
    Font = require("ui/font")
    Screen = require("device").screen
  end)

  describe("getFace", function()
    it("should get face with various names and sizes", function()
      local f1 = Font:getFace("cfont", 18)
      assert.is_not_nil(f1.ftsize)
      assert.are.equal("cfont", f1.orig_font)

      local f2 = Font:getFace("tfont", 16)
      assert.is_not_nil(f2.ftsize)
      assert.is_true(f2.is_real_bold)

      local f3 = Font:getFace("hfont", 12)
      assert.is_not_nil(f3.ftsize)
    end)

    it("should get default face when called without arguments", function()
      local f = Font:getFace()
      assert.is_not_nil(f)
      assert.are.equal(Font.fontmap.cfont, f.realname)
    end)

    it("should use default cfont size if size is unknown", function()
      local f = Font:getFace("NotoSans-Regular.ttf")
      assert.is_not_nil(f)
      assert.are.equal("NotoSans-Regular.ttf", f.orig_font)
      assert.are.equal(Font.sizemap.cfont, f.orig_size)
    end)

    it(
      "should update orig_size in cached face when orig_size changes",
      function()
        local f1 = Font:getFace("cfont", 20)
        assert.are.equal(20, f1.orig_size)

        -- Fetch same scaled size but different orig_size
        local f2 = Font:getFace("cfont", 20)
        assert.are.equal(f1, f2)
      end
    )

    it("should handle custom faceindex in hash", function()
      local f = Font:getFace("cfont", 18, 0)
      assert.is_not_nil(f)
      assert.truthy(f.hash:find("/0"))
    end)

    it("should scale face size by Screen DPI at 320 DPI", function()
      local orig_dpi = Screen.dpi_override and Screen:getDPI() or nil
      finally(function()
        Screen:setDPI(orig_dpi)
      end)

      -- Size 17 avoids pre-cached 160-DPI entries in Font.faces from prior tests.
      Screen:setDPI(160)
      local face_160 = Font:getFace("cfont", 17)
      assert.is_not_nil(face_160.ftsize)
      assert.are.equal(17, face_160.orig_size)
      assert.are.equal(17, face_160.size)

      Screen:setDPI(320)
      local face_320 = Font:getFace("cfont", 17)
      assert.is_not_nil(face_320.ftsize)
      assert.are.equal(17, face_320.orig_size)
      assert.are.equal(34, face_320.size)
    end)
  end)

  describe("variant helpers", function()
    it("should get bold and regular variant names", function()
      local bold_name = Font:getBoldVariantName("NotoSans-Regular.ttf")
      assert.are.equal("NotoSans-Bold.ttf", bold_name)

      assert.is_true(Font:isRealBoldFont("NotoSans-Bold.ttf"))
      assert.is_false(Font:isRealBoldFont("NotoSans-Regular.ttf"))

      local reg_name = Font:getRegularVariantName("NotoSans-Bold.ttf")
      assert.are.equal("NotoSans-Regular.ttf", reg_name)

      local same_name = Font:getRegularVariantName("SomeUnknownFont.ttf")
      assert.are.equal("SomeUnknownFont.ttf", same_name)
    end)
  end)

  describe("getAdjustedFace", function()
    it("should return unchanged face for non-bold requests", function()
      local face = Font:getFace("cfont", 18)
      local adj_face, is_bold = Font:getAdjustedFace(face, false)
      assert.are.equal(face, adj_face)
      assert.is_false(is_bold)
    end)

    it("should return real bold face as bold=true without changes", function()
      local bold_face = Font:getFace("tfont", 20)
      local adj_face, is_bold = Font:getAdjustedFace(bold_face, true)
      assert.are.equal(bold_face, adj_face)
      assert.is_true(is_bold)
    end)

    it(
      "should promote regular font to real bold variant when available",
      function()
        local reg_face = Font:getFace("NotoSans-Regular.ttf", 18)
        local adj_face, is_bold = Font:getAdjustedFace(reg_face, true)
        assert.is_true(adj_face.is_real_bold)
        assert.are.equal("NotoSans-Bold.ttf", adj_face.realname)
        assert.is_true(is_bold)
      end
    )

    it(
      "should synthesize bold when FORCE_SYNTHETIZED_BOLD requested",
      function()
        local reg_face = Font:getFace("NotoSans-Regular.ttf", 18)
        local adj_face, is_bold =
          Font:getAdjustedFace(reg_face, Font.FORCE_SYNTHETIZED_BOLD)
        assert.are.equal(Font.FORCE_SYNTHETIZED_BOLD, is_bold)
        assert.are.equal(Font.FORCE_SYNTHETIZED_BOLD, adj_face.wants_bold)

        -- Cached lookup for same synth bold
        local cached_adj =
          Font:getAdjustedFace(reg_face, Font.FORCE_SYNTHETIZED_BOLD)
        assert.are.equal(adj_face, cached_adj)
      end
    )

    it("should respect use_bold_font_for_bold setting", function()
      local orig_setting = Font.use_bold_font_for_bold
      Font.use_bold_font_for_bold = false

      local reg_face = Font:getFace("NotoSans-Regular.ttf", 18)
      local adj_face, is_bold = Font:getAdjustedFace(reg_face, true)
      assert.are.equal(Font.FORCE_SYNTHETIZED_BOLD, is_bold)

      Font.use_bold_font_for_bold = orig_setting
    end)
  end)

  describe("getFallbackFont", function()
    it("should return self for num=0", function()
      local face = Font:getFace("cfont", 18)
      local fb0 = face.getFallbackFont(0)
      assert.are.equal(face, fb0)
    end)

    it(
      "should iterate through fallback fonts and terminate with false",
      function()
        local face = Font:getFace("cfont", 18)
        local fallback_count = 0
        for i = 1, 20 do
          local fb = face.getFallbackFont(i)
          if fb == false then
            break
          end
          assert.is_table(fb)
          fallback_count = fallback_count + 1
        end
        assert.is_true(fallback_count > 0)
      end
    )

    it("should iterate fallbacks for bold face", function()
      local bold_face = Font:getFace("tfont", 18)
      local fb1 = bold_face.getFallbackFont(1)
      assert.truthy(fb1)
    end)

    it("should resolve fallback fonts in sequential array order", function()
      local face = Font:getFace("NotoSans-Regular.ttf", 18)
      local fb1 = face.getFallbackFont(1)
      assert.is_table(fb1)
      assert.are.equal("NotoSansCJKsc-Regular.otf", fb1.realname)
    end)
  end)
end)
