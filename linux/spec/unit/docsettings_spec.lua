describe("docsettings module", function()
  local DataStorage, docsettings, docsettings_dir, ffiutil, lfs
  local getSidecarFile = function(doc_path)
    return docsettings:getSidecarDir(doc_path)
      .. "/"
      .. docsettings.getSidecarFilename(doc_path)
  end

  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    docsettings = require("docsettings")
    ffiutil = require("ffi/util")
    lfs = require("libs/libkoreader-lfs")

    docsettings_dir = DataStorage:getDocSettingsDir()
  end)

  it(
    "should generate sidecar folder path in book folder (by default)",
    function()
      G_reader_settings:delete("document_metadata_folder")
      assert.Equals("../../foo.sdr", docsettings:getSidecarDir("../../foo.pdf"))
      assert.Equals("/foo/bar.sdr", docsettings:getSidecarDir("/foo/bar.pdf"))
      assert.Equals("baz.sdr", docsettings:getSidecarDir("baz.pdf"))
    end
  )

  it("should generate sidecar folder path in book folder", function()
    G_reader_settings:save("document_metadata_folder", "doc")
    assert.Equals("../../foo.sdr", docsettings:getSidecarDir("../../foo.pdf"))
    assert.Equals("/foo/bar.sdr", docsettings:getSidecarDir("/foo/bar.pdf"))
    assert.Equals("baz.sdr", docsettings:getSidecarDir("baz.pdf"))
  end)

  it("should generate sidecar folder path in docsettings folder", function()
    G_reader_settings:save("document_metadata_folder", "dir")
    assert.Equals(
      docsettings_dir .. "/foo/bar.sdr",
      docsettings:getSidecarDir("/foo/bar.pdf")
    )
    assert.Equals(
      docsettings_dir .. "baz.sdr",
      docsettings:getSidecarDir("baz.pdf")
    )
  end)

  it("should generate sidecar metadata file (book folder)", function()
    G_reader_settings:save("document_metadata_folder", "doc")
    assert.Equals(
      "../../foo.sdr/metadata.pdf.lua",
      getSidecarFile("../../foo.pdf")
    )
    assert.Equals(
      "/foo/bar.sdr/metadata.pdf.lua",
      getSidecarFile("/foo/bar.pdf")
    )
    assert.Equals("baz.sdr/metadata.epub.lua", getSidecarFile("baz.epub"))
  end)

  it("should generate sidecar metadata file (docsettings folder)", function()
    G_reader_settings:save("document_metadata_folder", "dir")
    assert.Equals(
      docsettings_dir .. "/foo/bar.sdr/metadata.pdf.lua",
      getSidecarFile("/foo/bar.pdf")
    )
    assert.Equals(
      docsettings_dir .. "baz.sdr/metadata.epub.lua",
      getSidecarFile("baz.epub")
    )
  end)

  it("should read legacy history file", function()
    G_reader_settings:delete("document_metadata_folder")
    local file = "file.pdf"
    local d = docsettings:open(file)
    d:save("a", "b")
    d:save("c", "d")
    d:close()
    -- Now the sidecar file should be written.

    local legacy_files = {
      docsettings:getHistoryPath(file),
      d.doc_sidecar_dir .. "/file.pdf.lua",
      "file.pdf.kpdfview.lua",
    }

    for _, f in ipairs(legacy_files) do
      assert.False(
        os.rename(d.doc_sidecar_dir .. "/" .. d.sidecar_filename, f) == nil
      )
      d = docsettings:open(file)
      assert.True(
        os.remove(d.doc_sidecar_dir .. "/" .. d.sidecar_filename) == nil
      )
      -- Legacy history files should not be removed before flush has been
      -- called.
      assert.Equals(lfs.attributes(f, "mode"), "file")
      assert.Equals(d:read("a"), "b")
      assert.Equals(d:read("c"), "d")
      assert.Equals(d:read("e"), nil)
      d:close()
      -- legacy history files should be removed as sidecar_file is
      -- preferred.
      assert.True(os.remove(f) == nil)
    end

    assert.False(
      os.remove(d.doc_sidecar_dir .. "/" .. d.sidecar_filename) == nil
    )
    d:purge()
  end)

  it("should respect newest history file", function()
    local file = "file.pdf"
    local d = docsettings:open(file)

    local legacy_files = {
      docsettings:getHistoryPath(file),
      d.doc_sidecar_dir .. "/file.pdf.lua",
      "file.pdf.kpdfview.lua",
    }

    -- docsettings:flush will remove legacy files.
    for i, v in ipairs(legacy_files) do
      d:save("a", i)
      d:flush()
      assert.False(
        os.rename(d.doc_sidecar_dir .. "/" .. d.sidecar_filename, v .. "1")
          == nil
      )
    end

    d:close()
    for _, v in ipairs(legacy_files) do
      assert.False(os.rename(v .. "1", v) == nil)
    end

    d = docsettings:open(file)
    assert.Equals(d:read("a"), #legacy_files)
    d:close()
    d:purge()
  end)

  it("should build correct legacy history path", function()
    local file = "/a/b/c--d/c.txt"
    local history_path = ffiutil.basename(docsettings:getHistoryPath(file))
    local path_from_history = docsettings:getPathFromHistory(history_path)
    local name_from_history = docsettings:getNameFromHistory(history_path)
    assert.is.same(file, path_from_history .. "/" .. name_from_history)
  end)

  it("handles hash sidecar location and hash directory", function()
    G_reader_settings:save("document_metadata_folder", "hash")
    local file = "/tmp/test_hash_doc.pdf"
    local sidecar_dir = docsettings:getSidecarDir(file, "hash")
    assert.is_truthy(sidecar_dir)
    assert.is_truthy(sidecar_dir:match("%.sdr$"))

    local d = docsettings:open(file)
    assert.is_not_nil(d)
    d:save("title", "Hash Book")
    d:flush()

    local sidecar_file = docsettings:findSidecarFile(file)
    assert.is_truthy(sidecar_file)
    local loaded = docsettings.openSettingsFile(sidecar_file)
    assert.is_not_nil(loaded)
    assert.are.equal("Hash Book", loaded.data.title)

    local hash_files = docsettings.findSidecarFilesInHashLocation()
    assert.is_table(hash_files)

    d:close()
    d:purge()
    G_reader_settings:delete("document_metadata_folder")
  end)

  it("handles custom cover, custom metadata, and updateLocation", function()
    local file = "/tmp/test_custom_doc.epub"
    local d = docsettings:open(file)
    d:save("author", "Test Author")
    d:flush()

    local tmp_cover = "/tmp/test_cover.jpg"
    local f = io.open(tmp_cover, "w")
    if f then f:write("cover data"); f:close() end

    d:flushCustomCover(file, tmp_cover)
    d:flushCustomMetadata(file)

    local found_cover = d:findCustomCoverFile(file)
    local found_meta = d:findCustomMetadataFile(file)
    assert.is_truthy(found_cover)
    assert.is_truthy(found_meta)

    -- Test updateLocation copy and move
    local new_file = "/tmp/test_custom_doc_moved.epub"
    docsettings.updateLocation(file, new_file, true) -- copy
    assert.is_true(docsettings:hasSidecarFile(new_file))

    -- cleanup
    docsettings.updateLocation(new_file, nil) -- delete
    docsettings.updateLocation(file, nil) -- delete
    os.remove(tmp_cover)
  end)

  it(
    "handles missing, nil, valid, and corrupted files in openSettingsFile",
    function()
      local util = require("util")
      local tmp_dir = ffiutil.realpath(".") .. "/tmp_open_settings_file_test"
      util.makePath(tmp_dir)
      local book_file = tmp_dir .. "/corrupted_meta_book.epub"
      local book_fh = assert(io.open(book_file, "w"))
      book_fh:write("dummy epub")
      book_fh:close()
      finally(function()
        docsettings.updateLocation(book_file, nil)
        ffiutil.purgeDir(tmp_dir)
        G_reader_settings:delete("document_metadata_folder")
      end)

      local nil_loaded = docsettings.openSettingsFile(nil)
      assert.is_nil(nil_loaded.file)
      assert.are.same({}, nil_loaded.data)
      assert.is_nil(nil_loaded:read("doc_props"))
      assert.are.same({}, nil_loaded:readTableRef("custom_props"))

      local missing_path = tmp_dir .. "/missing.lua"
      local missing_loaded = docsettings.openSettingsFile(missing_path)
      assert.are.equal(missing_path, missing_loaded.file)
      assert.are.same({}, missing_loaded.data)

      G_reader_settings:save("document_metadata_folder", "doc")
      local ds = docsettings:open(book_file)
      ds:flush()
      ds:flushCustomMetadata(book_file)
      ds:close()

      local custom_meta_file = docsettings:findCustomMetadataFile(book_file)
      assert.is_truthy(custom_meta_file)

      for _, payload in ipairs({
        "",
        "return",
        "return nil",
        "return 1",
        "return true",
        'return "corrupted"',
        "return { broken syntax",
        "return {}",
      }) do
        local f = assert(io.open(custom_meta_file, "w"))
        f:write(payload)
        f:close()

        local loaded = docsettings.openSettingsFile(custom_meta_file)
        assert.are.equal(custom_meta_file, loaded.file)
        assert.are.same({}, loaded.data)
        assert.is_nil(loaded:read("doc_props"))
        assert.are.same({}, loaded:readTableRef("custom_props"))
      end

      local valid_f = assert(io.open(custom_meta_file, "w"))
      valid_f:write(
        "return { doc_props = { title = 'Recovered' }, custom_props = { authors = 'Ada' } }"
      )
      valid_f:close()

      local valid_loaded = docsettings.openSettingsFile(custom_meta_file)
      assert.are.equal("Recovered", valid_loaded:read("doc_props").title)
      assert.are.equal("Ada", valid_loaded:readTableRef("custom_props").authors)
    end
  )

  it(
    "invalidates doc_hash_cache on size or mtime change and preserves it after removal",
    function()
      local util = require("util")
      local tmp = os.tmpname()
      os.remove(tmp)
      local tmp_dir = tmp .. "_docsettings"
      util.makePath(tmp_dir)
      local book_path = tmp_dir .. "/cached_book.epub"
      local orig_attr = lfs.attributes
      local orig_partial = util.partialMD5
      local attr_state = { size = 9, modification = 1000 }
      local hash_calls = 0
      local f = assert(io.open(book_path, "wb"))
      f:write("version 1")
      f:close()

      finally(function()
        lfs.attributes = orig_attr
        util.partialMD5 = orig_partial
        os.remove(book_path)
        ffiutil.purgeDir(tmp_dir)
      end)

      lfs.attributes = function(path, req)
        if path == book_path then
          if attr_state == nil then
            return nil
          end
          if req then
            return attr_state[req]
          end
          return {
            mode = "file",
            size = attr_state.size,
            modification = attr_state.modification,
          }
        end
        return orig_attr(path, req)
      end
      util.partialMD5 = function(path)
        if path == book_path then
          hash_calls = hash_calls + 1
        end
        return orig_partial(path)
      end

      local h1 = orig_partial(book_path)
      assert.is_truthy(
        docsettings:getSidecarDir(book_path, "hash"):find(h1, 1, true)
      )
      assert.are.equal(1, hash_calls)

      -- Unchanged size + mtime hits cache.
      assert.is_truthy(
        docsettings:getSidecarDir(book_path, "hash"):find(h1, 1, true)
      )
      assert.are.equal(1, hash_calls)

      -- Changing mtime with same size invalidates cache.
      attr_state = { size = 9, modification = 1001 }
      assert.is_truthy(
        docsettings:getSidecarDir(book_path, "hash"):find(h1, 1, true)
      )
      assert.are.equal(2, hash_calls)

      -- Changing file content/size invalidates cache and yields new hash dir.
      f = assert(io.open(book_path, "wb"))
      f:write("version 2 updated content")
      f:close()
      local h2 = orig_partial(book_path)
      assert.are_not.equal(h1, h2)
      attr_state = { size = 25, modification = 1001 }
      assert.is_truthy(
        docsettings:getSidecarDir(book_path, "hash"):find(h2, 1, true)
      )
      assert.are.equal(3, hash_calls)

      -- Missing previously-cached file keeps last cached hash for updateLocation() after rename/remove.
      os.remove(book_path)
      attr_state = nil
      assert.is_truthy(
        docsettings:getSidecarDir(book_path, "hash"):find(h2, 1, true)
      )
      assert.are.equal(3, hash_calls)

      -- Never-cached missing file falls back to "doc" .sdr path.
      assert.are.equal(
        tmp_dir .. "/never_existed.sdr",
        docsettings:getSidecarDir(tmp_dir .. "/never_existed.epub", "hash")
      )
    end
  )
end)


