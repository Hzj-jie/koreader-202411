describe("SyncService", function()
  local SyncService
  local mock_network_mgr
  local mock_dropbox_api
  local mock_webdav_api
  local mock_ffiutil
  local mock_os
  local mock_uimanager
  local original_os_remove
  local gettext_called_with
  local mock_cs_servers

  setup(function()
    require("commonrequire")
  end)

  before_each(function()
    gettext_called_with = {}
    mock_os = {
      removed_files = {},
    }
    original_os_remove = os.remove
    -- luacheck: ignore 122
    os.remove = function(path)
      table.insert(mock_os.removed_files, path)
      return true
    end

    -- Mock dependencies
    package.loaded["datastorage"] = {
      getSettingsDir = function()
        return "/tmp"
      end,
      getTmpDir = function()
        return "/tmp"
      end,
    }
    package.loaded["ui/font"] = {
      getFace = function()
        return "mock_face"
      end,
    }
    package.loaded["ui/widget/infomessage"] = {
      new = function(self, args)
        args._type = "infomessage"
        return args
      end,
    }
    mock_cs_servers = {}
    package.loaded["luasettings"] = {
      open = function(_, _path)
        return {
          readTableRef = function(_, key)
            if key == "cs_servers" then
              return mock_cs_servers
            end
            return {}
          end,
        }
      end,
    }

    -- Simple Mock Widget / Menu
    local Widget = {
      init = function(self) end,
      new = function(self, o)
        o = o or {}
        setmetatable(o, self)
        self.__index = self
        if o.init then
          o:init()
        end
        return o
      end,
      extend = function(self, props)
        local class = {}
        for k, v in pairs(props or {}) do
          class[k] = v
        end
        setmetatable(class, self)
        self.__index = self
        class.init = function(self_inst) end
        class.showWidget = function(self_inst, widget, ...)
          require("ui/uimanager"):show(widget, ...)
        end
        return class
      end,
    }
    package.loaded["ui/widget/menu"] = Widget

    mock_network_mgr = {
      runWhenOnline_called = false,
      runWhenConnected_called = false,
      runWhenOnline = function(self, cb)
        self.runWhenOnline_called = true
        self.cb = cb
      end,
      runWhenConnected = function(self, cb)
        self.runWhenConnected_called = true
        self.cb = cb
      end,
    }
    package.loaded["ui/network/manager"] = mock_network_mgr

    package.loaded["ui/widget/notification"] = {
      new = function(self, args)
        args._type = "notification"
        return args
      end,
    }

    package.loaded["device"] = {
      screen = {
        getWidth = function()
          return 800
        end,
        getHeight = function()
          return 600
        end,
      },
    }

    mock_uimanager = {
      shown_widget = nil,
      show = function(self, widget)
        self.shown_widget = widget
      end,
    }
    package.loaded["ui/uimanager"] = mock_uimanager

    mock_ffiutil = {
      basename_called_with = nil,
      basename = function(path)
        mock_ffiutil.basename_called_with = path
        return path:match("^.+/(.+)$") or path
      end,
      copyFile_called = false,
      copyFile = function(src, dest)
        mock_ffiutil.copyFile_called = true
        mock_ffiutil.copy_src = src
        mock_ffiutil.copy_dest = dest
      end,
      df = function()
        return 1024 * 1024 * 1024, 1024 * 1024 * 1024
      end,
    }
    package.loaded["ffi/util"] = mock_ffiutil

    local mock_util = {
      stringStartsWith = function(str, prefix)
        return str:sub(1, #prefix) == prefix
      end,
      stringEndsWith = function(str, suffix)
        return suffix == "" or str:sub(-#suffix) == suffix
      end,
      urlDecode = function(str)
        return str
      end,
    }
    package.loaded["util"] = mock_util

    package.loaded["gettext"] = function(text)
      table.insert(gettext_called_with, text)
      return text
    end

    mock_dropbox_api = {
      downloadFile_called = false,
      downloadFile = function(self, path, token, dest)
        self.downloadFile_called = true
        self.download_path = path
        self.download_token = token
        self.download_dest = dest
        local code = self.download_code or 200
        -- If we have a list of codes, use them one by one
        if type(self.download_code_list) == "table" then
          code = table.remove(self.download_code_list, 1) or 200
        end
        return code, self.download_etag or "etag123"
      end,
      uploadFile_called = false,
      uploadFile = function(self, url_base, token, path, etag, _autorename)
        self.uploadFile_called = true
        self.upload_url_base = url_base
        self.upload_token = token
        self.upload_path = path
        self.upload_etag = etag
        local code = self.upload_code or 200
        if type(self.upload_code_list) == "table" then
          code = table.remove(self.upload_code_list, 1) or 200
        end
        return code
      end,
      getAccessToken = function(self, password, _address)
        return "token_" .. password
      end,
    }
    package.loaded["apps/cloudstorage/dropboxapi"] = mock_dropbox_api

    mock_webdav_api = {
      downloadFile_called = false,
      downloadFile = function(self, path, username, password, dest)
        self.downloadFile_called = true
        self.download_path = path
        self.download_username = username
        self.download_password = password
        self.download_dest = dest
        local code = self.download_code or 200
        if type(self.download_code_list) == "table" then
          code = table.remove(self.download_code_list, 1) or 200
        end
        return code, self.download_etag or "etag123"
      end,
      uploadFile_called = false,
      uploadFile = function(self, path, username, password, src, etag)
        self.uploadFile_called = true
        self.upload_path = path
        self.upload_username = username
        self.upload_password = password
        self.upload_src = src
        self.upload_etag = etag
        local code = self.upload_code or 200
        if type(self.upload_code_list) == "table" then
          code = table.remove(self.upload_code_list, 1) or 200
        end
        return code
      end,
      getJoinedPath = function(self, p1, p2)
        if p1:sub(-1) == "/" then
          p1 = p1:sub(1, -2)
        end
        if p2:sub(1, 1) == "/" then
          p2 = p2:sub(2)
        end
        return p1 .. "/" .. p2
      end,
    }
    package.loaded["apps/cloudstorage/webdavapi"] = mock_webdav_api

    package.loaded["logger"] = {
      err = function() end,
      warn = function() end,
    }

    package.loaded["apps/cloudstorage/syncservice"] = nil
    SyncService = require("apps/cloudstorage/syncservice")
  end)

  after_each(function()
    -- luacheck: ignore 122
    os.remove = original_os_remove
    package.loaded["apps/cloudstorage/syncservice"] = nil
    package.loaded["datastorage"] = nil
    package.loaded["ui/font"] = nil
    package.loaded["ui/widget/infomessage"] = nil
    package.loaded["luasettings"] = nil
    package.loaded["ui/widget/menu"] = nil
    package.loaded["ui/network/manager"] = nil
    package.loaded["ui/widget/notification"] = nil
    package.loaded["device"] = nil
    package.loaded["ui/uimanager"] = nil
    package.loaded["ffi/util"] = nil
    package.loaded["util"] = nil
    package.loaded["gettext"] = nil
    package.loaded["apps/cloudstorage/dropboxapi"] = nil
    package.loaded["apps/cloudstorage/webdavapi"] = nil
    package.loaded["ui/downloadmgr"] = nil
    package.loaded["apps/cloudstorage/cloudstorage"] = nil
    package.loaded["logger"] = nil
  end)

  describe("getReadablePath", function()
    it("should format Dropbox path correctly", function()
      local server = {
        type = "dropbox",
        url = "myfolder",
      }
      assert.are.equal("/myfolder/", SyncService.getReadablePath(server))

      server.url = "/myfolder"
      assert.are.equal("/myfolder/", SyncService.getReadablePath(server))

      server.url = "myfolder/"
      assert.are.equal("/myfolder/", SyncService.getReadablePath(server))
    end)

    it("should format WebDAV path correctly", function()
      local server = {
        type = "webdav",
        address = "http://example.com",
        url = "myfolder",
      }
      assert.are.equal(
        "http://example.com/myfolder/",
        SyncService.getReadablePath(server)
      )

      server.address = "http://example.com/"
      server.url = "/myfolder"
      assert.are.equal(
        "http://example.com/myfolder/",
        SyncService.getReadablePath(server)
      )

      server.address = "http://example.com/"
      server.url = "myfolder/"
      assert.are.equal(
        "http://example.com/myfolder/",
        SyncService.getReadablePath(server)
      )
    end)
  end)

  describe("removeLastSyncDB", function()
    it("should remove the sync DB file", function()
      SyncService.removeLastSyncDB("/path/to/file")
      assert.are.equal(1, #mock_os.removed_files)
      assert.are.equal("/path/to/file.sync", mock_os.removed_files[1])
    end)
  end)

  describe("notFound", function()
    it("treats 404 and 409 as a missing remote file", function()
      assert.is_true(SyncService.notFound(404))
      assert.is_true(SyncService.notFound(409))
    end)

    it("does not treat 200 as a missing remote file", function()
      assert.is_false(SyncService.notFound(200))
    end)
  end)

  describe("sync", function()
    it("should assert if wrong server type", function()
      local server = {
        type = "unknown",
      }
      local cb_called = false
      SyncService.sync(server, "/path/to/file", function()
        cb_called = true
      end, true)

      -- Since it is unknown type, it runs on connected (WebDAV is default if not dropbox)
      -- Wait, if server.type ~= "dropbox" and server.type ~= "webdav"
      -- But SyncService.sync has:
      -- if server.type == "dropbox" then NetworkMgr:runWhenOnline(exec) else NetworkMgr:runWhenConnected(exec) end
      -- So "unknown" will run NetworkMgr:runWhenConnected(exec)
      assert.is_true(mock_network_mgr.runWhenConnected_called)

      -- Trigger exec
      mock_network_mgr.cb()

      assert.is_false(cb_called)
      assert.is_nil(mock_uimanager.shown_widget) -- silent = true
    end)

    it("should show wrong server type error if not silent", function()
      local server = {
        type = "unknown",
      }
      SyncService.sync(server, "/path/to/file", function() end, false)
      mock_network_mgr.cb()

      assert.truthy(mock_uimanager.shown_widget)
      assert.are.equal("Wrong server type.", mock_uimanager.shown_widget.text)
    end)

    describe("Dropbox flow", function()
      local server
      before_each(function()
        server = {
          type = "dropbox",
          url = "/books",
          password = "mypasstoken",
          address = "", -- no address means no getAccessToken override
        }
      end)

      it("should download, callback, upload, and copy on success", function()
        local cb_called = false
        local cb_args = {}
        local sync_cb = function(file, cached, income)
          cb_called = true
          cb_args = { file, cached, income }
          return true
        end

        SyncService.sync(server, "/path/to/book.epub", sync_cb, true)

        assert.is_true(mock_network_mgr.runWhenOnline_called)
        assert.is_false(mock_network_mgr.runWhenConnected_called)

        -- Execute
        mock_network_mgr.cb()

        assert.is_true(mock_dropbox_api.downloadFile_called)
        assert.are.equal("/books/book.epub", mock_dropbox_api.download_path)
        assert.are.equal("mypasstoken", mock_dropbox_api.download_token)
        assert.are.equal("/tmp/book.epub.temp", mock_dropbox_api.download_dest)

        assert.is_true(cb_called)
        assert.are.equal("/path/to/book.epub", cb_args[1])
        assert.are.equal("/path/to/book.epub.sync", cb_args[2])
        assert.are.equal("/tmp/book.epub.temp", cb_args[3])

        assert.is_true(mock_dropbox_api.uploadFile_called)
        assert.are.equal("/books", mock_dropbox_api.upload_url_base)
        assert.are.equal("mypasstoken", mock_dropbox_api.upload_token)
        assert.are.equal("/path/to/book.epub", mock_dropbox_api.upload_path)
        assert.are.equal("etag123", mock_dropbox_api.upload_etag)

        -- Cleanups
        -- Temporaries are removed (income_file_path twice: once inside retry loop start, and once at the end)
        -- The copyFile replaces cached_file_path atomically without pre-removing.
        local expected_removed = {
          "/tmp/book.epub.temp", -- start of loop
          "/tmp/book.epub.temp", -- end of function
        }
        assert.are.equal(#expected_removed, #mock_os.removed_files)
        for i, path in ipairs(expected_removed) do
          assert.are.equal(path, mock_os.removed_files[i])
        end

        assert.is_true(mock_ffiutil.copyFile_called)
        assert.are.equal("/path/to/book.epub", mock_ffiutil.copy_src)
        assert.are.equal("/path/to/book.epub.sync", mock_ffiutil.copy_dest)
      end)

      it("should not upload if download fails", function()
        mock_dropbox_api.download_code = 500
        local cb_called = false

        SyncService.sync(server, "/path/to/book.epub", function()
          cb_called = true
          return true
        end, true)
        mock_network_mgr.cb()

        assert.is_true(mock_dropbox_api.downloadFile_called)
        assert.is_false(cb_called)
        assert.is_false(mock_dropbox_api.uploadFile_called)
        assert.is_false(mock_ffiutil.copyFile_called)
      end)

      it("should not upload if callback returns false", function()
        local cb_called = false
        SyncService.sync(server, "/path/to/book.epub", function()
          cb_called = true
          return false
        end, true)
        mock_network_mgr.cb()

        assert.is_true(mock_dropbox_api.downloadFile_called)
        assert.is_true(cb_called)
        assert.is_false(mock_dropbox_api.uploadFile_called)
        assert.is_false(mock_ffiutil.copyFile_called)
      end)

      it(
        "should retry on 412 (etag conflict) and succeed on second attempt",
        function()
          -- First download returns 200
          -- First upload returns 412
          -- Second download returns 200
          -- Second upload returns 200
          mock_dropbox_api.upload_code_list = { 412, 200 }

          local cb_count = 0
          local sync_cb = function()
            cb_count = cb_count + 1
            return true
          end

          local original_download = mock_dropbox_api.downloadFile
          local download_count = 0
          mock_dropbox_api.downloadFile = function(self, ...)
            download_count = download_count + 1
            return original_download(self, ...)
          end

          local original_upload = mock_dropbox_api.uploadFile
          local upload_count = 0
          mock_dropbox_api.uploadFile = function(self, ...)
            upload_count = upload_count + 1
            return original_upload(self, ...)
          end

          SyncService.sync(server, "/path/to/book.epub", sync_cb, true)
          mock_network_mgr.cb()

          assert.are.equal(2, download_count)
          assert.are.equal(2, cb_count)
          assert.are.equal(2, upload_count)
          assert.is_true(mock_ffiutil.copyFile_called)
        end
      )
    end)

    describe("WebDAV flow", function()
      local server
      before_each(function()
        server = {
          type = "webdav",
          address = "http://mywebdav.com",
          url = "/books",
          username = "davuser",
          password = "davpassword",
        }
      end)

      it("should download, callback, upload, and copy on success", function()
        local cb_called = false
        local cb_args = {}
        local sync_cb = function(file, cached, income)
          cb_called = true
          cb_args = { file, cached, income }
          return true
        end

        SyncService.sync(server, "/path/to/book.epub", sync_cb, true)

        assert.is_false(mock_network_mgr.runWhenOnline_called)
        assert.is_true(mock_network_mgr.runWhenConnected_called)

        -- Execute
        mock_network_mgr.cb()

        assert.is_true(mock_webdav_api.downloadFile_called)
        -- Joined path: http://mywebdav.com + /books + book.epub -> http://mywebdav.com/books/book.epub
        assert.are.equal(
          "http://mywebdav.com/books/book.epub",
          mock_webdav_api.download_path
        )
        assert.are.equal("davuser", mock_webdav_api.download_username)
        assert.are.equal("davpassword", mock_webdav_api.download_password)
        assert.are.equal("/tmp/book.epub.temp", mock_webdav_api.download_dest)

        assert.is_true(cb_called)
        assert.are.equal("/path/to/book.epub", cb_args[1])
        assert.are.equal("/path/to/book.epub.sync", cb_args[2])
        assert.are.equal("/tmp/book.epub.temp", cb_args[3])

        assert.is_true(mock_webdav_api.uploadFile_called)
        assert.are.equal(
          "http://mywebdav.com/books/book.epub",
          mock_webdav_api.upload_path
        )
        assert.are.equal("davuser", mock_webdav_api.upload_username)
        assert.are.equal("davpassword", mock_webdav_api.upload_password)
        assert.are.equal("/path/to/book.epub", mock_webdav_api.upload_src)
        assert.are.equal("etag123", mock_webdav_api.upload_etag)

        assert.is_true(mock_ffiutil.copyFile_called)
      end)
    end)

    describe("exec exits and finish_cb contract", function()
      local server
      before_each(function()
        server = {
          type = "dropbox",
          url = "/books",
          password = "mypasstoken",
          address = "",
        }
      end)

      it("Wrong server type -> false, shows 'Wrong server type.'", function()
        local wrong_server = { type = "unknown" }
        local finish_res
        local ret = SyncService.sync(
          wrong_server,
          "/path/to/file",
          function() end,
          false,
          function(res)
            finish_res = res
          end
        )
        assert.is_nil(ret)
        mock_network_mgr.cb()
        assert.is_false(finish_res)
        assert.truthy(mock_uimanager.shown_widget)
        assert.are.equal("Wrong server type.", mock_uimanager.shown_widget.text)
      end)

      it(
        "Download fails (e.g. 500) -> false, generic message, sync_cb not called",
        function()
          mock_dropbox_api.download_code = 500
          local cb_called = false
          local finish_res
          local ret = SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              cb_called = true
              return true
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          assert.is_nil(ret)
          mock_network_mgr.cb()
          assert.is_false(cb_called)
          assert.is_false(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            "Something went wrong when syncing, please check your network connection and try again later.",
            mock_uimanager.shown_widget.text
          )
          local expected_removed = {
            "/tmp/book.epub.temp",
            "/tmp/book.epub.temp",
          }
          assert.are.equal(#expected_removed, #mock_os.removed_files)
          for i, path in ipairs(expected_removed) do
            assert.are.equal(path, mock_os.removed_files[i])
          end
        end
      )

      it(
        "Dropbox 409 or 404 on download -> sync_cb is called with code, file treated as missing",
        function()
          for _, code in ipairs({ 409, 404 }) do
            mock_dropbox_api.download_code = code
            local cb_called = false
            local received_code
            local finish_res
            SyncService.sync(
              server,
              "/path/to/book.epub",
              function(file, cached, income, resp_code)
                cb_called = true
                received_code = resp_code
                return nil
              end,
              false,
              function(res)
                finish_res = res
              end
            )
            mock_network_mgr.cb()
            assert.is_true(cb_called)
            assert.are.equal(code, received_code)
            assert.is_nil(finish_res)
          end
        end
      )

      it(
        "getTmpDir returns nil -> false, generic message, does not crash",
        function()
          package.loaded["datastorage"].getTmpDir = function()
            return nil
          end
          local gettext = require("gettext")
          local cb_called = false
          local finish_res
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              cb_called = true
              return true
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(cb_called)
          assert.is_false(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            gettext(
              "Something went wrong when syncing, please check your network connection and try again later."
            ),
            mock_uimanager.shown_widget.text
          )
        end
      )

      it(
        "sync_cb raises -> false, generic message, income temp file removed",
        function()
          local finish_res
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              error("simulated callback crash")
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            "Something went wrong when syncing, please check your network connection and try again later.",
            mock_uimanager.shown_widget.text
          )
          local expected_removed = {
            "/tmp/book.epub.temp",
            "/tmp/book.epub.temp",
          }
          assert.are.equal(#expected_removed, #mock_os.removed_files)
          for i, path in ipairs(expected_removed) do
            assert.are.equal(path, mock_os.removed_files[i])
          end
        end
      )

      it(
        "sync_cb returns nil -> nil, no message, no upload, income temp file removed",
        function()
          local finish_res = "unset"
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return nil
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_nil(finish_res)
          assert.is_nil(mock_uimanager.shown_widget)
          assert.is_false(mock_dropbox_api.uploadFile_called)
          local expected_removed = {
            "/tmp/book.epub.temp",
            "/tmp/book.epub.temp",
          }
          assert.are.equal(#expected_removed, #mock_os.removed_files)
          for i, path in ipairs(expected_removed) do
            assert.are.equal(path, mock_os.removed_files[i])
          end
        end
      )

      it(
        "sync_cb returns false -> false, generic message, no upload",
        function()
          local finish_res
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return false
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            "Something went wrong when syncing, please check your network connection and try again later.",
            mock_uimanager.shown_widget.text
          )
          assert.is_false(mock_dropbox_api.uploadFile_called)
        end
      )

      it(
        "Upload 2xx -> true, 'Successfully synchronized.' shown, .sync copy written",
        function()
          mock_dropbox_api.upload_code = 200
          local finish_res
          local ret = SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return true
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          assert.is_nil(ret)
          mock_network_mgr.cb()
          assert.is_true(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            "Successfully synchronized.",
            mock_uimanager.shown_widget.text
          )
          assert.is_true(mock_ffiutil.copyFile_called)
          assert.are.equal("/path/to/book.epub.sync", mock_ffiutil.copy_dest)
        end
      )

      it(
        "Upload succeeds but copyFile fails -> false, failure message, source preserved",
        function()
          mock_dropbox_api.upload_code = 200
          local orig_copyFile = mock_ffiutil.copyFile
          mock_ffiutil.copyFile = function()
            mock_ffiutil.copyFile_called = true
            return "disk full"
          end

          local finish_res
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return true
            end,
            false,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(finish_res)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal("infomessage", mock_uimanager.shown_widget._type)
          assert.are.equal(3, mock_uimanager.shown_widget.timeout)
          assert.are.equal(
            "Something went wrong when syncing, please check your network connection and try again later.",
            mock_uimanager.shown_widget.text
          )
          assert.is_true(mock_ffiutil.copyFile_called)
          mock_ffiutil.copyFile = orig_copyFile
        end
      )

      it("Upload fails -> false, generic message, .sync untouched", function()
        mock_dropbox_api.upload_code = 500
        local finish_res
        SyncService.sync(
          server,
          "/path/to/book.epub",
          function()
            return true
          end,
          false,
          function(res)
            finish_res = res
          end
        )
        mock_network_mgr.cb()
        assert.is_false(finish_res)
        assert.truthy(mock_uimanager.shown_widget)
        assert.are.equal("infomessage", mock_uimanager.shown_widget._type)
        assert.are.equal(3, mock_uimanager.shown_widget.timeout)
        assert.are.equal(
          "Something went wrong when syncing, please check your network connection and try again later.",
          mock_uimanager.shown_widget.text
        )
        assert.is_false(mock_ffiutil.copyFile_called)
      end)

      it(
        "is_silent = true: sync_cb returns false or the upload fails -> still false, no message",
        function()
          -- sync_cb returns false
          local finish_res6
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return false
            end,
            true,
            function(res)
              finish_res6 = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(finish_res6)
          assert.is_nil(mock_uimanager.shown_widget)

          -- The upload fails
          mock_dropbox_api.upload_code = 500
          local finish_res8
          SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return true
            end,
            true,
            function(res)
              finish_res8 = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(finish_res8)
          assert.is_nil(mock_uimanager.shown_widget)
        end
      )

      it(
        "No finish_cb passed -> nothing errors, so the statistics caller still works",
        function()
          assert.has_no.errors(function()
            SyncService.sync(server, "/path/to/book.epub", function()
              return true
            end, false)
            mock_network_mgr.cb()
          end)
          assert.truthy(mock_uimanager.shown_widget)
          assert.are.equal(
            "Successfully synchronized.",
            mock_uimanager.shown_widget.text
          )
        end
      )

      it(
        "Postponed (runWhenOnline / runWhenConnected queue callback) -> finish_cb runs once when callback fires",
        function()
          local finish_count = 0
          local finish_res = nil
          local ret = SyncService.sync(
            server,
            "/path/to/book.epub",
            function()
              return true
            end,
            false,
            function(res)
              finish_count = finish_count + 1
              finish_res = res
            end
          )
          assert.is_nil(ret)
          assert.are.equal(0, finish_count)
          assert.is_nil(finish_res)

          mock_network_mgr.cb()
          assert.are.equal(1, finish_count)
          assert.is_true(finish_res)
        end
      )

      it(
        "proactively uses persistent fallback when /tmp free space is below 2x local size + 4 MiB or nil",
        function()
          local lfs = require("libs/libkoreader-lfs")
          local base = os.tmpname()
          original_os_remove(base)
          assert(lfs.mkdir(base))
          local persist_dir = base .. "/persist"
          local tmp_dir = base .. "/tmp"
          assert(lfs.mkdir(persist_dir))
          assert(lfs.mkdir(tmp_dir))
          local db_path = persist_dir .. "/stats.sqlite3"
          finally(function()
            os.execute(string.format("rm -rf %q", base))
          end)

          package.loaded["datastorage"].getTmpDir = function()
            return tmp_dir
          end
          local f = assert(io.open(db_path, "wb"))
          f:write(string.rep("x", 100 * 1024))
          f:close()

          local min_headroom = 4 * 1024 * 1024
          for _, free_bytes in ipairs({ min_headroom + 100 * 1024, false }) do
            mock_ffiutil.df = function()
              if not free_bytes then
                return nil, nil
              end
              return 16 * 1024 * 1024, free_bytes
            end
            local seen_income, finish_res
            mock_dropbox_api.download_dest = nil
            SyncService.sync(
              server,
              db_path,
              function(_, _, income)
                seen_income = income
                return nil
              end,
              true,
              function(res)
                finish_res = res
              end
            )
            mock_network_mgr.cb()
            assert.is_nil(finish_res)
            assert.are.equal(db_path .. ".temp", mock_dropbox_api.download_dest)
            assert.are.equal(db_path .. ".temp", seen_income)
          end
        end
      )

      it(
        "uses boundary-safe tmp matching and settings dir fallback when file_path is inside tmp_dir",
        function()
          mock_ffiutil.df = function()
            return 16 * 1024 * 1024, 1024 * 1024
          end
          package.loaded["datastorage"].getTmpDir = function()
            return "/tmp/"
          end
          package.loaded["datastorage"].getSettingsDir = function()
            return "/mnt/us/koreader/settings"
          end

          -- Sibling prefix /tmp2/... must use /tmp2/book.db.temp directly rather than settings dir.
          local seen_sibling
          SyncService.sync(server, "/tmp2/book.db", function(_, _, income)
            seen_sibling = income
            return nil
          end, true)
          mock_network_mgr.cb()
          assert.are.equal("/tmp2/book.db.temp", seen_sibling)

          -- File actually inside /tmp resolves fallback to persistent settings dir.
          local seen_anno
          SyncService.sync(server, "/tmp/anno.json", function(_, _, income)
            seen_anno = income
            return nil
          end, true)
          mock_network_mgr.cb()
          assert.are.equal(
            "/mnt/us/koreader/settings/anno.json.temp",
            seen_anno
          )
        end
      )

      it(
        "retries download in persistent storage on ENOSPC, preserves fallback across 412 retries, and stops if persistent storage is also full",
        function()
          local attempts = {}
          local fail_all = false
          mock_dropbox_api.downloadFile = function(self, _, _, dest)
            table.insert(attempts, dest)
            if #attempts == 1 or fail_all then
              return "No space left on device"
            end
            return 200, "etag_" .. #attempts
          end
          mock_dropbox_api.upload_code_list = { 412, 200 }

          local seen_incomes = {}
          local finish_res
          SyncService.sync(
            server,
            "/persistent/stats.sqlite3",
            function(_, _, income)
              table.insert(seen_incomes, income)
              return true
            end,
            true,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()

          assert.is_true(finish_res)
          assert.are.same({
            "/tmp/stats.sqlite3.temp",
            "/persistent/stats.sqlite3.temp",
            "/persistent/stats.sqlite3.temp",
          }, attempts)
          assert.are.same({
            "/persistent/stats.sqlite3.temp",
            "/persistent/stats.sqlite3.temp",
          }, seen_incomes)

          -- Reactive fallback does not loop endlessly if persistent write also fails with ENOSPC.
          attempts = {}
          fail_all = true
          local fail_res
          SyncService.sync(
            server,
            "/persistent/stats.sqlite3",
            function()
              return true
            end,
            false,
            function(res)
              fail_res = res
            end
          )
          mock_network_mgr.cb()
          assert.is_false(fail_res)
          assert.are.same({
            "/tmp/stats.sqlite3.temp",
            "/persistent/stats.sqlite3.temp",
          }, attempts)
          assert.truthy(mock_uimanager.shown_widget)
        end
      )

      it(
        "relocates downloaded tmp file to persistent storage when post-download headroom is low and aborts if copyFile fails",
        function()
          local lfs = require("libs/libkoreader-lfs")
          local base = os.tmpname()
          original_os_remove(base)
          assert(lfs.mkdir(base))
          local tmp_dir = base .. "/tmp"
          local persist_dir = base .. "/persist"
          assert(lfs.mkdir(tmp_dir))
          assert(lfs.mkdir(persist_dir))
          finally(function()
            os.execute(string.format("rm -rf %q", base))
          end)

          package.loaded["datastorage"].getTmpDir = function()
            return tmp_dir
          end
          local df_calls = 0
          mock_ffiutil.df = function()
            df_calls = df_calls + 1
            if df_calls == 1 then
              return 16 * 1024 * 1024, 5 * 1024 * 1024
            end
            return 16 * 1024 * 1024, 3 * 1024 * 1024
          end
          mock_dropbox_api.downloadFile = function(_, _, _, dest)
            local fh = assert(io.open(dest, "wb"))
            fh:write(string.rep("a", 2 * 1024 * 1024))
            fh:close()
            return 200, "etag1"
          end

          local db_path = persist_dir .. "/vocab.sqlite3"
          local seen_income, finish_res
          SyncService.sync(
            server,
            db_path,
            function(_, _, income)
              seen_income = income
              return nil
            end,
            true,
            function(res)
              finish_res = res
            end
          )
          mock_network_mgr.cb()

          assert.is_nil(finish_res)
          assert.is_true(mock_ffiutil.copyFile_called)
          assert.are.equal(tmp_dir .. "/vocab.sqlite3.temp", mock_ffiutil.copy_src)
          assert.are.equal(db_path .. ".temp", mock_ffiutil.copy_dest)
          assert.are.equal(db_path .. ".temp", seen_income)

          -- If copyFile fails during post-download relocate, abort without calling sync_cb and clean both paths.
          df_calls = 0
          mock_ffiutil.copyFile = function()
            return "disk full"
          end
          local cb_called = false
          local relocate_fail_res
          mock_os.removed_files = {}
          SyncService.sync(
            server,
            db_path,
            function()
              cb_called = true
              return true
            end,
            false,
            function(res)
              relocate_fail_res = res
            end
          )
          mock_network_mgr.cb()

          assert.is_false(cb_called)
          assert.is_false(relocate_fail_res)
          assert.truthy(mock_uimanager.shown_widget)
          local saw_fallback_rm = false
          local saw_tmp_rm = false
          for _, p in ipairs(mock_os.removed_files) do
            if p == db_path .. ".temp" then
              saw_fallback_rm = true
            elseif p == tmp_dir .. "/vocab.sqlite3.temp" then
              saw_tmp_rm = true
            end
          end
          assert.is_true(saw_fallback_rm)
          assert.is_true(saw_tmp_rm)
        end
      )
    end)
  end)

  describe("init and generateItemTable", function()
    it(
      "should handle empty or unsupported cs_servers list with only Add service item",
      function()
        mock_cs_servers = {
          { name = "FTP", type = "ftp" },
        }

        local inst = SyncService:new()

        assert.are.equal(800, inst.width)
        assert.are.equal(600, inst.height)
        assert.are.equal(1, #inst.item_table)
        assert.are.equal("Add service", inst.item_table[1].text)
        assert.is_true(inst.item_table[1].bold)
        assert.is_true(inst.item_table[1].keep_menu_open)

        for _, item in ipairs(inst.item_table) do
          assert.are_not.equal("Choose cloud service:", item.text)
        end
      end
    )

    it(
      "should generate items for dropbox and webdav and invoke DownloadMgr callback",
      function()
        local dropbox_server = {
          name = "My Dropbox",
          type = "dropbox",
          address = "app_key",
          password = "tok",
          url = "/old",
        }
        local webdav_server = {
          name = "My WebDAV",
          type = "webdav",
          address = "https://dav.example.com",
          username = "u",
          password = "p",
          url = "/dav",
        }
        mock_cs_servers = {
          dropbox_server,
          webdav_server,
          { name = "Ignored FTP", type = "ftp" },
        }

        local captured_opts = nil
        local choose_cloud_dir_called = false
        package.loaded["ui/downloadmgr"] = {
          new = function(self, opts)
            captured_opts = opts
            return {
              chooseCloudDir = function()
                choose_cloud_dir_called = true
              end,
            }
          end,
        }

        local confirmed_server = nil
        local exit_called = false
        local inst = SyncService:new({
          onConfirm = function(server)
            confirmed_server = server
          end,
          onExit = function()
            exit_called = true
          end,
        })

        local items = inst.item_table
        assert.are.equal(4, #items)
        assert.are.equal("Choose cloud service:", items[1].text)
        assert.is_true(items[1].bold)

        assert.are.equal("My Dropbox", items[2].text)
        assert.are.equal("Dropbox", items[2].mandatory)
        assert.are.equal("dropbox", items[2].type)

        assert.are.equal("My WebDAV", items[3].text)
        assert.are.equal("WebDAV", items[3].mandatory)
        assert.are.equal("webdav", items[3].type)

        assert.are.equal("Add service", items[4].text)
        assert.is_true(items[4].bold)
        assert.is_true(items[4].keep_menu_open)

        items[2].callback()

        assert.is_true(choose_cloud_dir_called)
        assert.are.equal(items[2], captured_opts.item)

        captured_opts.onConfirm("/new/cloud/dir")
        assert.are.equal("/new/cloud/dir", dropbox_server.url)
        assert.are.equal(dropbox_server, confirmed_server)
        assert.is_true(exit_called)
      end
    )

    it(
      "should handle Add service item callback and refresh menu on CloudStorage onExit",
      function()
        mock_cs_servers = {}

        local orig_onexit_called_with = nil
        local mock_cloud_storage = {
          onExit = function(this)
            orig_onexit_called_with = this
          end,
        }
        package.loaded["apps/cloudstorage/cloudstorage"] = {
          new = function()
            return mock_cloud_storage
          end,
        }

        local switched_title = false
        local switched_table = nil
        local inst = SyncService:new()
        inst.switchItemTable = function(self, title, new_table)
          switched_title = title
          switched_table = new_table
        end

        local add_item = inst.item_table[1]
        assert.are.equal("Add service", add_item.text)
        assert.is_true(add_item.keep_menu_open)

        add_item.callback()

        assert.are.equal(mock_cloud_storage, mock_uimanager.shown_widget)

        -- Update mock_cs_servers before onExit to verify freshly generated item table
        table.insert(mock_cs_servers, {
          name = "New Dropbox",
          type = "dropbox",
          address = "k",
          password = "p",
          url = "/",
        })

        mock_cloud_storage:onExit()

        assert.are.equal(mock_cloud_storage, orig_onexit_called_with)
        assert.is_nil(switched_title)
        assert.is_table(switched_table)
        assert.are.equal(3, #switched_table)
        assert.are.equal("Choose cloud service:", switched_table[1].text)
        assert.are.equal("New Dropbox", switched_table[2].text)
        assert.are.equal("Add service", switched_table[3].text)
      end
    )
  end)

  describe("getLastSyncTime", function()
    it("returns modification timestamp of .sync file or nil", function()
      local tmp_file = os.tmpname()
      original_os_remove(tmp_file)
      local sync_file = tmp_file .. ".sync"
      finally(function()
        original_os_remove(tmp_file)
        original_os_remove(sync_file)
      end)

      assert.is_nil(SyncService.getLastSyncTime(tmp_file))

      local f = assert(io.open(sync_file, "w"))
      f:write("dummy")
      f:close()

      local mtime = SyncService.getLastSyncTime(tmp_file)
      assert.is_number(mtime)
      assert.is_true(mtime > 0)
    end)
  end)
end)
