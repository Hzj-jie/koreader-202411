describe("PDF document module", function()
  local DocumentRegistry

  setup(function()
    require("commonrequire")
    DocumentRegistry = require("document/documentregistry")
  end)

  local doc
  it("should open document", function()
    local sample_pdf = "spec/front/unit/data/tall.pdf"
    doc = DocumentRegistry:openDocument(sample_pdf)
    assert.truthy(doc)
  end)
  it("should get page dimensions", function()
    local dimen = doc:getPageDimensions(1, 1, 0)
    assert.are.same(dimen.w, 567)
    assert.are.same(dimen.h, 1418)
  end)
  it("should get cover image", function()
    local image = doc:getCoverPageImage()
    assert.truthy(image)
    assert.are.same(320, image:getWidth())
    assert.are.same(800, image:getHeight())
  end)
  local pos0 = { page = 1, x = 0, y = 20 }
  local pos1 = { page = 1, x = 300, y = 120 }
  local pboxes = {
    { x = 26, y = 42, w = 240, h = 22 },
    { x = 48, y = 82, w = 185, h = 22 },
  }
  it("should clip page rect to PNG file", function()
    local clip0_path = os.tmpname()
    local clip1_path = os.tmpname()
    finally(function()
      os.remove(clip0_path)
      os.remove(clip1_path)
    end)

    doc:clipPagePNGFile(pos0, pos1, nil, nil, clip0_path)
    doc:clipPagePNGFile(pos0, pos1, pboxes, "lighten", clip1_path)

    local f0 = assert(io.open(clip0_path, "rb"))
    local data0 = f0:read("*a")
    f0:close()
    local f1 = assert(io.open(clip1_path, "rb"))
    local data1 = f1:read("*a")
    f1:close()

    local png_sig = "\137PNG\r\n\26\n"
    assert.is_true(#data0 > #png_sig)
    assert.is_true(#data1 > #png_sig)
    assert.are.equal(png_sig, data0:sub(1, #png_sig))
    assert.are.equal(png_sig, data1:sub(1, #png_sig))
    assert.are_not.equal(data0, data1)
  end)
  it("should clip page rect to PNG string", function()
    local clip0 = doc:clipPagePNGString(pos0, pos1, nil, nil)
    assert.truthy(clip0)
    local clip1 = doc:clipPagePNGString(pos0, pos1, pboxes, "lighten")
    assert.truthy(clip1)
  end)
  it("should close document", function()
    doc:close()
  end)
end)

describe("EPUB document module", function()
  local DocumentRegistry, cre

  setup(function()
    require("commonrequire")
    cre = require("libs/libkoreader-cre")
    DocumentRegistry = require("document/documentregistry")
  end)

  local doc
  it("should open document", function()
    local sample_epub = "spec/front/unit/data/leaves.epub"
    doc = DocumentRegistry:openDocument(sample_epub)
    assert.truthy(doc)
  end)
  it("should get cover image", function()
    local image = doc:getCoverPageImage()
    assert.truthy(image)
    assert.are.same(image:getWidth(), 442)
    assert.are.same(image:getHeight(), 616)
  end)
  it("should register droid sans fallback", function()
    local face_list = cre.getFontFaces()
    local has_droid_sans = false
    for i, v in ipairs(face_list) do
      if v == "Droid Sans Mono" then
        has_droid_sans = true
        break
      end
    end
    assert.is_true(has_droid_sans)
    assert.is_true(#face_list >= 10)
  end)
  it("should close document", function()
    doc:close()
  end)
end)
