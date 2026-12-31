describe("PdfDocument", function()
  local CanvasContext
  local DocCache
  local DocSettings
  local DocumentRegistry
  local PdfDocument
  local ffiUtil
  local sample_pdf = "spec/front/unit/data/2col.pdf"

  setup(function()
    require("commonrequire")
    CanvasContext = require("document/canvascontext")
    DocCache = require("document/doccache")
    DocSettings = require("docsettings")
    DocumentRegistry = require("document/documentregistry")
    PdfDocument = require("document/pdfdocument")
    ffiUtil = require("ffi/util")

    CanvasContext:init(require("device"))
  end)

  after_each(function()
    for file, entry in pairs(DocumentRegistry.registry) do
      if entry.doc and entry.doc.is_open then
        pcall(entry.doc.close, entry.doc)
      end
      DocumentRegistry.registry[file] = nil
    end
  end)

  describe("Initialization & Layout", function()
    it(
      "should initialize document, update color rendering, and layout document",
      function()
        local doc = PdfDocument:new({ file = sample_pdf })
        doc:init()
        assert.is_true(doc.is_open)
        assert.is_true(doc.info.has_pages)
        assert.is_boolean(doc.is_reflowable)
        assert.is_number(doc.reflowable_font_size)

        -- updateColorRendering
        doc:updateColorRendering()

        -- layoutDocument with font_size
        doc:layoutDocument(24)
        assert.are.equal(24, doc.reflowable_font_size)

        doc._document:close()
        doc.is_open = false
      end
    )

    it("should convert kopt font size to reflowable font size", function()
      local doc = PdfDocument:new({ file = sample_pdf })
      doc:init()

      -- Explicit argument
      assert.are.equal(33, doc:convertKoptToReflowableFontSize(1.5))

      -- From DocSettings sidecar
      local tmp_file = "/tmp/test_kopt_" .. ffiUtil.getpid() .. ".pdf"
      local src = assert(io.open(sample_pdf, "rb"))
      local content = src:read("*all")
      src:close()
      local dst = assert(io.open(tmp_file, "wb"))
      dst:write(content)
      dst:close()

      local tmp_doc = PdfDocument:new({ file = tmp_file })
      tmp_doc:init()

      local ds = DocSettings:open(tmp_file)
      ds:save("kopt_font_size", 2.0)
      ds:flush()
      assert.are.equal(44, tmp_doc:convertKoptToReflowableFontSize())

      ds:purge()
      tmp_doc._document:close()
      tmp_doc.is_open = false
      os.remove(tmp_file)

      -- Fallback when no settings
      local saved_readFloat = G_reader_settings.readFloat
      local saved_def_float = G_defaults.readFloat
      local warn_stub
      finally(function()
        if warn_stub then
          warn_stub:revert()
        end
        G_reader_settings:delete("kopt_font_size")
        G_reader_settings.readFloat = saved_readFloat
        G_defaults.readFloat = saved_def_float
      end)
      G_reader_settings.readFloat = function(_self, key)
        if key == "kopt_font_size" then
          return 1.0
        end
      end
      assert.are.equal(22, doc:convertKoptToReflowableFontSize())

      G_reader_settings.readFloat = function()
        return nil
      end
      G_defaults.readFloat = function(_self, key)
        if key == "DKOPTREADER_CONFIG_FONT_SIZE" then
          return 0.5
        end
      end
      assert.are.equal(11, doc:convertKoptToReflowableFontSize())

      G_defaults.readFloat = function()
        return nil
      end
      assert.are.equal(22, doc:convertKoptToReflowableFontSize())

      G_defaults.readFloat = saved_def_float
      G_reader_settings.readFloat = saved_readFloat
      G_reader_settings:save("kopt_font_size", "not-a-float")
      local logger = require("logger")
      warn_stub = stub(logger, "warn")
      assert.are.equal(22, doc:convertKoptToReflowableFontSize())
      assert.stub(warn_stub).was_called(1)

      doc._document:close()
      doc.is_open = false
    end)
  end)

  describe("Page Boxes, Bounding Boxes, and Links", function()
    it("should get page text boxes with caching", function()
      local doc = PdfDocument:new({ file = sample_pdf })
      doc:init()

      DocCache:clear()
      local text1 = doc:getPageTextBoxes(1)
      assert.is_table(text1)

      -- Second call hits cache
      local text2 = doc:getPageTextBoxes(1)
      assert.are.equal(text1, text2)

      doc._document:close()
      doc.is_open = false
    end)

    it("should get used bbox with coordinate clamping and caching", function()
      local doc = PdfDocument:new({ file = sample_pdf })
      doc:init()

      DocCache:clear()
      local ubbox1 = doc:getUsedBBox(1)
      assert.is_table(ubbox1)
      assert.is_number(ubbox1.x0)
      assert.is_number(ubbox1.y0)
      assert.is_number(ubbox1.x1)
      assert.is_number(ubbox1.y1)
      assert.is_true(ubbox1.x0 >= 0)
      assert.is_true(ubbox1.y0 >= 0)

      -- Second call hits cache
      local ubbox2 = doc:getUsedBBox(1)
      assert.are.equal(ubbox1, ubbox2)

      doc._document:close()
      doc.is_open = false
    end)

    it("should get page links with caching", function()
      local doc = PdfDocument:new({ file = sample_pdf })
      doc:init()

      DocCache:clear()
      local links1 = doc:getPageLinks(1)
      assert.is_table(links1)

      -- Second call hits cache
      local links2 = doc:getPageLinks(1)
      assert.are.equal(links1, links2)

      doc._document:close()
      doc.is_open = false
    end)
  end)

  describe("Export Highlights", function()
    local function readFile(path)
      local f = assert(io.open(path, "rb"))
      local data = f:read("*all")
      f:close()
      return data
    end

    local function readPdfAnnots(path, password)
      local ffi = require("ffi")
      local mupdf = require("ffi/mupdf")
      local W = ffi.loadlib("wrap-mupdf")
      local ctx =
        W.fz_new_context_imp(nil, nil, mupdf.cache_size, mupdf.version)
      assert.is_truthy(ctx ~= nil)
      W.fz_register_document_handlers(ctx)
      local doc = W.mupdf_open_document(ctx, path)
      assert.is_truthy(doc ~= nil)
      if password then
        assert.is_true(W.fz_authenticate_password(ctx, doc, password) ~= 0)
      end
      local page = W.mupdf_load_page(ctx, doc, 0)
      assert.is_truthy(page ~= nil)
      local annots = {}
      local annot = W.mupdf_pdf_first_annot(ctx, ffi.cast("pdf_page*", page))
      while annot ~= nil do
        local contents_ptr = W.mupdf_pdf_annot_contents(ctx, annot)
        table.insert(annots, {
          type = W.mupdf_pdf_annot_type(ctx, annot),
          contents = contents_ptr ~= nil and ffi.string(contents_ptr) or "",
          quads = W.mupdf_pdf_annot_quad_point_count(ctx, annot),
        })
        annot = W.mupdf_pdf_next_annot(ctx, annot)
      end
      W.fz_drop_page(ctx, page)
      W.fz_drop_document(ctx, doc)
      W.fz_drop_context(ctx)
      return annots
    end

    local function writeEncryptedPdf(src_path, dst_path, password)
      local ffi = require("ffi")
      local mupdf = require("ffi/mupdf")
      local W = ffi.loadlib("wrap-mupdf")
      local ctx =
        W.fz_new_context_imp(nil, nil, mupdf.cache_size, mupdf.version)
      assert.is_truthy(ctx ~= nil)
      W.fz_register_document_handlers(ctx)
      local doc = W.mupdf_open_document(ctx, src_path)
      assert.is_truthy(doc ~= nil)
      local opts = ffi.new("pdf_write_options[1]")
      opts[0].do_encrypt = 4 -- AES-256
      opts[0].permissions = -1
      ffi.copy(opts[0].upwd_utf8, password)
      ffi.copy(opts[0].opwd_utf8, password .. "_owner")
      local ok = W.mupdf_pdf_save_document(
        ctx,
        ffi.cast("pdf_document*", doc),
        dst_path,
        opts
      )
      W.fz_drop_document(ctx, doc)
      W.fz_drop_context(ctx)
      assert.is_true(ok)
    end

    it(
      "exports highlights to a new PDF without modifying source file or live document",
      function()
        local ffi = require("ffi")
        local lfs = require("libs/libkoreader-lfs")
        local util = require("util")
        local tmp_dir = "/tmp/test_pdf_export_" .. ffiUtil.getpid()
        local src_pdf = tmp_dir .. "/book.pdf"
        local out_pdf = tmp_dir .. "/book.highlighted.pdf"
        lfs.mkdir(tmp_dir)
        local doc
        local live_dump = tmp_dir .. "/live_check.pdf"
        finally(function()
          if doc and doc.is_open then
            doc:close()
          end
          os.execute("chmod -R u+w " .. util.shell_escape({ tmp_dir }))
          os.remove(live_dump)
          os.remove(out_pdf)
          os.remove(out_pdf .. ".tmp")
          os.remove(src_pdf)
          lfs.rmdir(tmp_dir)
        end)

        ffiUtil.copyFile(sample_pdf, src_pdf)
        -- Read-only source file inside a writable directory must still export.
        os.execute("chmod 444 " .. util.shell_escape({ src_pdf }))
        local src_bytes_before = readFile(src_pdf)
        local src_md5_before = util.partialMD5(src_pdf)
        local src_mtime_before = lfs.attributes(src_pdf, "modification")

        doc = DocumentRegistry:openDocument(src_pdf, PdfDocument)
        assert.is_not_nil(doc)
        local initial_annots = readPdfAnnots(src_pdf)

        local entries = {
          {
            page = 1,
            pboxes = { { x = 72, y = 100, w = 200, h = 12 } },
            drawer = "lighten",
            color = "yellow",
            note = "Note café 日本語",
          },
          {
            page = 1,
            pboxes = { { x = 72, y = 150, w = 150, h = 12 } },
            drawer = "underscore",
            color = "blue",
          },
          {
            page = 1,
            pboxes = { { x = 72, y = 200, w = 180, h = 12 } },
            drawer = "strikeout",
            color = "red",
            note = "",
          },
          {
            page = 1,
            pboxes = {
              { x = 72, y = 250, w = 100, h = 12 },
              { x = 72, y = 266, w = 80, h = 12 },
            },
            drawer = "invert",
          },
        }
        local orig_pbox_x = entries[1].pboxes[1].x

        local ok, err = doc:exportHighlights(out_pdf, entries)
        assert.is_true(ok, err)
        assert.is_false(util.pathExists(out_pdf .. ".tmp"))

        -- Caller entry coordinates must not be mutated.
        assert.are.equal(orig_pbox_x, entries[1].pboxes[1].x)

        -- Source PDF bytes, hash, and mtime remain untouched.
        assert.are.equal(src_bytes_before, readFile(src_pdf))
        assert.are.equal(src_md5_before, util.partialMD5(src_pdf))
        assert.are.equal(
          src_mtime_before,
          lfs.attributes(src_pdf, "modification")
        )

        -- Live PdfDocument._document remains unpolluted; exported PDF has all 4 annotations.
        doc._document:writeDocument(live_dump)
        assert.are.equal(#initial_annots, #readPdfAnnots(live_dump))

        local exported_annots = readPdfAnnots(out_pdf)
        assert.are.equal(#initial_annots + 4, #exported_annots)
        assert.are.equal(
          ffi.C.PDF_ANNOT_HIGHLIGHT,
          exported_annots[#initial_annots + 1].type
        )
        assert.are.equal(
          "Note café 日本語",
          exported_annots[#initial_annots + 1].contents
        )
        assert.are.equal(1, exported_annots[#initial_annots + 1].quads)
        assert.are.equal(
          ffi.C.PDF_ANNOT_UNDERLINE,
          exported_annots[#initial_annots + 2].type
        )
        assert.are.equal("", exported_annots[#initial_annots + 2].contents)
        assert.are.equal(
          ffi.C.PDF_ANNOT_STRIKE_OUT,
          exported_annots[#initial_annots + 3].type
        )
        assert.are.equal("", exported_annots[#initial_annots + 3].contents)
        assert.are.equal(
          ffi.C.PDF_ANNOT_HIGHLIGHT,
          exported_annots[#initial_annots + 4].type
        )
        assert.are.equal(2, exported_annots[#initial_annots + 4].quads)

        -- Color entries match BlitBuffer.HIGHLIGHT_COLORS ("blue" = #0066FF, "red" = #FF3300).
        local raw_out = readFile(out_pdf)
        assert.is_truthy(raw_out:find("/Subtype/Underline/C%[0 %.4 1%]"))
        assert.is_truthy(raw_out:find("/Subtype/StrikeOut/C%[1 %.2 0%]"))

        assert.has_error(function()
          doc:exportHighlights(src_pdf, entries)
        end)
      end
    )

    it(
      "cleans up temporary file on rename failure and refuses overwriting source",
      function()
        local lfs = require("libs/libkoreader-lfs")
        local util = require("util")
        local tmp_dir = "/tmp/test_pdf_export_fail_" .. ffiUtil.getpid()
        local src_pdf = tmp_dir .. "/book.pdf"
        local out_pdf = tmp_dir .. "/book.highlighted.pdf"
        lfs.mkdir(tmp_dir)
        local rename_stub
        local doc
        finally(function()
          if rename_stub then
            rename_stub:revert()
          end
          if doc and doc.is_open then
            doc:close()
          end
          os.remove(out_pdf)
          os.remove(out_pdf .. ".tmp")
          os.remove(src_pdf)
          lfs.rmdir(tmp_dir)
        end)

        ffiUtil.copyFile(sample_pdf, src_pdf)
        doc = DocumentRegistry:openDocument(src_pdf, PdfDocument)

        rename_stub = stub(os, "rename", function()
          return nil, "simulated rename failure"
        end)
        local ok, err = doc:exportHighlights(out_pdf, {
          {
            page = 1,
            pboxes = { { x = 72, y = 100, w = 100, h = 12 } },
            drawer = "lighten",
          },
        })
        assert.is_nil(ok)
        assert.is_truthy(
          tostring(err):find("simulated rename failure", 1, true)
        )
        assert.is_false(util.pathExists(out_pdf))
        assert.is_false(util.pathExists(out_pdf .. ".tmp"))
      end
    )

    it(
      "retains unlock password only until final close and exports encrypted PDFs",
      function()
        local ffi = require("ffi")
        local lfs = require("libs/libkoreader-lfs")
        local util = require("util")
        local tmp_dir = "/tmp/test_pdf_export_enc_" .. ffiUtil.getpid()
        local enc_pdf = tmp_dir .. "/secret.pdf"
        local out_pdf = tmp_dir .. "/secret.highlighted.pdf"
        lfs.mkdir(tmp_dir)
        local doc1, doc2
        finally(function()
          if doc2 and doc2.is_open then
            doc2:close()
          end
          if doc1 and doc1.is_open then
            doc1:close()
          end
          os.remove(out_pdf)
          os.remove(out_pdf .. ".tmp")
          os.remove(enc_pdf)
          lfs.rmdir(tmp_dir)
        end)

        writeEncryptedPdf(sample_pdf, enc_pdf, "secret")
        doc1 = DocumentRegistry:openDocument(enc_pdf, PdfDocument)
        assert.is_true(doc1.is_locked)

        -- Without password, export fails cleanly with no leftover temp file.
        local ok_locked, err_locked = doc1:exportHighlights(out_pdf, {
          {
            page = 1,
            pboxes = { { x = 72, y = 100, w = 120, h = 12 } },
            drawer = "lighten",
            note = "Encrypted note",
          },
        })
        assert.is_nil(ok_locked)
        assert.is_truthy(err_locked)
        assert.is_false(util.pathExists(out_pdf .. ".tmp"))

        assert.is_false(doc1:unlock("wrong"))
        assert.is_nil(doc1._password)
        assert.is_true(doc1:unlock("secret"))
        assert.are.equal("secret", doc1._password)

        -- Extra registry reference must keep _password alive on first close().
        doc2 = DocumentRegistry:openDocument(enc_pdf, PdfDocument)
        assert.are.equal(doc1, doc2)
        assert.is_false(doc1:close())
        assert.are.equal("secret", doc1._password)

        local ok, err = doc1:exportHighlights(out_pdf, {
          {
            page = 1,
            pboxes = { { x = 72, y = 100, w = 120, h = 12 } },
            drawer = "lighten",
            note = "Encrypted note",
          },
        })
        assert.is_true(ok, err)
        assert.is_false(util.pathExists(out_pdf .. ".tmp"))

        local exported_annots = readPdfAnnots(out_pdf, "secret")
        assert.are.equal(1, #exported_annots)
        assert.are.equal(ffi.C.PDF_ANNOT_HIGHLIGHT, exported_annots[1].type)
        assert.are.equal("Encrypted note", exported_annots[1].contents)

        -- Final close clears _password.
        assert.is_true(doc2:close())
        assert.is_nil(doc1._password)
      end
    )
  end)

  describe("Provider Registration", function()
    it("should register document and image providers in registry", function()
      local registered = {}
      local mock_registry = {
        addProvider = function(_self, ext, mime, provider, weight)
          table.insert(
            registered,
            { ext = ext, mime = mime, provider = provider, weight = weight }
          )
        end,
      }
      PdfDocument:register(mock_registry)
      assert.is_true(#registered > 10)

      local found_pdf = false
      local found_png = false
      for _, entry in ipairs(registered) do
        if entry.ext == "pdf" then
          found_pdf = true
        end
        if entry.ext == "png" then
          found_png = true
        end
      end
      assert.is_true(found_pdf)
      assert.is_true(found_png)
    end)
  end)

  describe("Defect verifications", function()
    it(
      "registers pbm/pgm/pnm/ppm with standard ascii hyphen in mimetype",
      function()
        local registered = {}
        local mock_registry = {
          addProvider = function(_self, ext, mime, provider, weight)
            registered[ext] = mime
          end,
        }
        PdfDocument:register(mock_registry)

        -- Bug: pdfdocument.lua lines 493, 494, 496, 497 register with U+2011 non-breaking hyphen
        -- ("image/x\xe2\x80\x91portable\xe2\x80\x91bitmap") instead of ASCII hyphen ("image/x-portable-bitmap").
        assert.are.equal("image/x-portable-bitmap", registered["pbm"])
        assert.are.equal("image/x-portable-bitmap", registered["pgm"])
        assert.are.equal("image/x-portable-bitmap", registered["pnm"])
        assert.are.equal("image/x-portable-bitmap", registered["ppm"])
      end
    )
  end)

  describe("Locked documents", function()
    it("returns nil cover while locked and renders cover after unlock", function()
      local cases = {
        { file = "spec/base/unit/data/encrypted-plain.zip", password = "qwerty" },
        { file = "spec/base/unit/data/testdocument.pdf", password = "test" },
      }
      local open_docs = {}
      local covers = {}
      finally(function()
        for _, bb in ipairs(covers) do
          bb:free()
        end
        for _, locked_doc in ipairs(open_docs) do
          if locked_doc.is_open then
            locked_doc:close()
          end
        end
      end)

      for _, case in ipairs(cases) do
        local locked_doc = assert(DocumentRegistry:openDocument(case.file))
        table.insert(open_docs, locked_doc)
        assert.is_true(locked_doc.is_locked)
        assert.is_nil(locked_doc:getCoverPageImage())

        assert.is_true(locked_doc:unlock(case.password))
        assert.is_false(locked_doc.is_locked)
        local cover = locked_doc:getCoverPageImage()
        assert.truthy(cover)
        table.insert(covers, cover)
        assert.is_true(cover:getWidth() > 0)
        assert.is_true(cover:getHeight() > 0)
        cover:free()
        table.remove(covers)
        locked_doc:close()
        assert.is_nil(DocumentRegistry:getReferenceCount(case.file))
      end
    end)
  end)
end)
