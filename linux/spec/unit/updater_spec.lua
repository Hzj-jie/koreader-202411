describe("Updater module", function()
  local Updater
  local Device, FfiUtil, NetworkMgr, UIManager, util
  local http, lfs, socketutil, gettext, T
  local orig_currentdir, temp_root, install_dir

  local function writeFile(path, content)
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
  end

  local function readFile(path)
    local f = assert(io.open(path, "r"))
    local content = f:read("*a")
    f:close()
    return content
  end

  local function exists(path)
    return lfs.attributes(path) ~= nil
  end

  setup(function()
    require("commonrequire")
    Device = require("device")
    FfiUtil = require("ffi/util")
    NetworkMgr = require("ui/network/manager")
    UIManager = require("ui/uimanager")
    util = require("util")
    http = require("socket.http")
    lfs = require("libs/libkoreader-lfs")
    socketutil = require("socketutil")
    gettext = require("gettext")
    T = FfiUtil.template
    orig_currentdir = lfs.currentdir
  end)

  before_each(function()
    temp_root = "/tmp/koreader_updater_spec_" .. tostring(FfiUtil.getpid())
    FfiUtil.purgeDir(temp_root)
    assert(lfs.mkdir(temp_root))
    install_dir = temp_root .. "/koreader"
    assert(lfs.mkdir(install_dir))
    lfs.currentdir = function()
      return install_dir
    end
    package.loaded["ui/updater"] = nil
    Updater = require("ui/updater")
  end)

  after_each(function()
    lfs.currentdir = orig_currentdir
    if temp_root then
      FfiUtil.purgeDir(temp_root)
    end
    socketutil:reset_timeout()
  end)

  describe("getPackageName", function()
    it("parses pw2, legacy, and kobo packages from real ko_update.sh scripts", function()
      local repo_root = os.getenv("KO_WORKSPACE_DIR") or ".."
      for _, pkg in ipairs({ "pw2", "legacy", "kobo" }) do
        lfs.currentdir = function()
          return repo_root .. "/" .. pkg
        end
        assert.are.equal(pkg, Updater:getPackageName())
      end
    end)

    it("errors when ./ko_update.sh is missing and returns nil when it lacks PACKAGE", function()
      assert.has_error(function()
        Updater:getPackageName()
      end)
      writeFile(install_dir .. "/ko_update.sh", "#!/bin/sh\necho no package\n")
      assert.is_nil(Updater:getPackageName())
    end)
  end)

  describe("update workflow", function()
    local stubs
    local shown_widgets
    local mock_online
    local mock_free_bytes
    local mock_http_fn
    local mock_unpack_ok, mock_unpack_err

    local function captureShown(widget)
      table.insert(shown_widgets, widget)
    end

    before_each(function()
      stubs = {}
      shown_widgets = {}
      mock_online = true
      mock_free_bytes = 512 * 1024 * 1024
      mock_unpack_ok = true
      mock_unpack_err = nil
      mock_http_fn = function(req)
        req.sink("tarball-bytes")
        req.sink(nil)
        return 1, 200, {}
      end

      writeFile(install_dir .. "/ko_update.sh", '#!/bin/sh\nPACKAGE="pw2"\n')

      table.insert(stubs, stub(NetworkMgr, "runWhenOnline"))
      table.insert(
        stubs,
        stub(NetworkMgr, "runWhenConnected", function(_, cb)
          cb()
        end)
      )
      table.insert(
        stubs,
        stub(NetworkMgr, "isOnline", function()
          return mock_online
        end)
      )
      table.insert(
        stubs,
        stub(UIManager, "show", function(_, widget)
          captureShown(widget)
        end)
      )
      table.insert(stubs, stub(UIManager, "close"))
      table.insert(
        stubs,
        stub(UIManager, "tickAfterNext", function(_, cb)
          cb()
        end)
      )
      table.insert(
        stubs,
        stub(FfiUtil, "df", function()
          if not mock_free_bytes then
            return nil, nil
          end
          return 1024 * 1024 * 1024, mock_free_bytes
        end)
      )
      table.insert(stubs, stub(socketutil, "set_timeout"))
      table.insert(stubs, stub(socketutil, "reset_timeout"))
      table.insert(
        stubs,
        stub(http, "request", function(req)
          return mock_http_fn(req)
        end)
      )
      table.insert(
        stubs,
        stub(Device, "unpackArchive", function(_, archive, extract_to)
          if not mock_unpack_ok then
            return false, mock_unpack_err
          end
          assert.is_true(exists(archive))
          writeFile(extract_to .. "/ko_update.sh", '#!/bin/sh\nPACKAGE="pw2"\n')
          return true
        end)
      )
      table.insert(stubs, stub(Device, "install"))
    end)

    after_each(function()
      for i = #stubs, 1, -1 do
        stubs[i]:revert()
      end
    end)

    it("errors when ko_update.sh lacks a package name", function()
      writeFile(install_dir .. "/ko_update.sh", "#!/bin/sh\n")

      assert.has_error(function()
        Updater:update()
      end)
      assert.stub(NetworkMgr.runWhenConnected).was_not_called()
    end)

    it(
      "uses runWhenConnected and shows confirmation without offline warning when online",
      function()
        mock_online = true
        Updater:update()

        assert.stub(NetworkMgr.runWhenOnline).was_not_called()
        assert.stub(NetworkMgr.runWhenConnected).was_called(1)
        assert.are.equal(1, #shown_widgets)
        local confirm = shown_widgets[1]
        assert.are.equal(
          gettext.pgettext("Application update | Button", "Update"),
          confirm.ok_text
        )
        assert.are.equal(
          T(gettext("Download and unpack the latest update (%1)?"), "pw2"),
          confirm.text
        )
      end
    )

    it(
      "warns about offline network state inside confirmation when offline",
      function()
        mock_online = false
        Updater:update()

        assert.stub(NetworkMgr.runWhenConnected).was_called(1)
        assert.are.equal(1, #shown_widgets)
        local confirm = shown_widgets[1]
        assert.are.equal(
          gettext(
            "Network connection is offline or unstable. The update download may fail."
          )
            .. "\n\n"
            .. T(
              gettext("Download and unpack the latest update (%1)?"),
              "pw2"
            ),
          confirm.text
        )
      end
    )

    it(
      "aborts before download when free disk space is insufficient",
      function()
        mock_free_bytes = 64 * 1024 * 1024
        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(http.request).was_not_called()
        assert.stub(Device.unpackArchive).was_not_called()
        assert.stub(Device.install).was_not_called()
        assert.are.equal(2, #shown_widgets)
        assert.are.equal(
          gettext("Not enough free space to download and unpack the update."),
          shown_widgets[2].text
        )
        assert.is_false(exists(install_dir .. ".update.tar.gz.part"))
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
      end
    )

    it(
      "aborts before download when free disk space check fails",
      function()
        mock_free_bytes = nil
        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(http.request).was_not_called()
        assert.are.equal(2, #shown_widgets)
        assert.are.equal(
          gettext("Not enough free space to download and unpack the update."),
          shown_widgets[2].text
        )
      end
    )

    it(
      "cleans up partial archive and reports error on HTTP failure",
      function()
        local part_path = install_dir .. ".update.tar.gz.part"
        local orig_io_open = io.open
        local orig_os_remove = os.remove
        local opened_file
        local closed_before_remove = false
        io.open = function(path, mode)
          local f, err = orig_io_open(path, mode)
          if path == part_path then
            opened_file = f
          end
          return f, err
        end
        os.remove = function(path)
          if path == part_path and opened_file then
            closed_before_remove = io.type(opened_file) == "closed file"
          end
          return orig_os_remove(path)
        end
        finally(function()
          io.open = orig_io_open
          os.remove = orig_os_remove
        end)

        mock_http_fn = function(req)
          req.sink("partial")
          return nil, "timeout"
        end

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(UIManager.tickAfterNext).was_called(1)
        assert.stub(socketutil.reset_timeout).was_called(1)
        assert.stub(UIManager.close).was_called(1)
        assert.stub(Device.unpackArchive).was_not_called()
        assert.stub(Device.install).was_not_called()
        assert.is_true(closed_before_remove)
        assert.is_false(exists(part_path))
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.are.equal(
          T(gettext("Failed to download update:\n%1"), "timeout"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "closes output handle and reports error when flush fails on close",
      function()
        local part_path = install_dir .. ".update.tar.gz.part"
        local orig_io_open = io.open
        local orig_os_remove = os.remove
        local real_file
        local closed_before_remove = false
        io.open = function(path, mode)
          local f, err = orig_io_open(path, mode)
          if path == part_path and f then
            real_file = f
            return {
              write = function(_, data)
                return f:write(data)
              end,
              close = function()
                f:close()
                return nil, "No space left on device"
              end,
            }
          end
          return f, err
        end
        os.remove = function(path)
          if path == part_path and real_file then
            closed_before_remove = io.type(real_file) == "closed file"
          end
          return orig_os_remove(path)
        end
        finally(function()
          io.open = orig_io_open
          os.remove = orig_os_remove
        end)

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.is_true(closed_before_remove)
        assert.stub(Device.unpackArchive).was_not_called()
        assert.stub(Device.install).was_not_called()
        assert.is_false(exists(part_path))
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.are.equal(
          T(
            gettext("Failed to download update:\n%1"),
            "No space left on device"
          ),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it("rejects insecure HTTPS to HTTP downgrade redirects", function()
      http.request:revert()
      local orig_http_open = http.open
      local opened_hosts = {}
      finally(function()
        http.open = orig_http_open
      end)
      http.open = function(host)
        table.insert(opened_hosts, host)
        return {
          sendrequestline = function() end,
          sendheaders = function() end,
          receivestatusline = function()
            return 302, "HTTP/1.1 302 Found"
          end,
          receiveheaders = function()
            return { location = "http://insecure.example/pw2.tar.gz" }
          end,
          receivebody = function(_, _, sink)
            sink("redirected")
            sink(nil)
          end,
          close = function() end,
        }
      end

      Updater:update()
      shown_widgets[1].ok_callback()

      assert.are.same({ "github.com" }, opened_hosts)
      assert.stub(socketutil.reset_timeout).was_called(1)
      assert.stub(Device.unpackArchive).was_not_called()
      assert.is_false(exists(install_dir .. ".update.tar.gz.part"))
      assert.is_false(exists(install_dir .. ".update.tar.gz"))
      assert.are.equal(
        T(gettext("Failed to download update:\n%1"), "HTTP/1.1 302 Found"),
        shown_widgets[#shown_widgets].text
      )
    end)

    it("cleans up on non-200 HTTP responses", function()
      mock_http_fn = function(req)
        req.sink("not found")
        req.sink(nil)
        return 1, 404, {}
      end

      Updater:update()
      shown_widgets[1].ok_callback()

      assert.stub(Device.unpackArchive).was_not_called()
      assert.is_false(exists(install_dir .. ".update.tar.gz.part"))
      assert.is_false(exists(install_dir .. ".update.tar.gz"))
      assert.are.equal(
        T(gettext("Failed to download update:\n%1"), 404),
        shown_widgets[#shown_widgets].text
      )
    end)

    it(
      "cleans up downloaded archive and temp directory when unpack fails",
      function()
        mock_unpack_ok = false
        mock_unpack_err = "corrupt archive"

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(Device.unpackArchive).was_called(1)
        assert.stub(Device.install).was_not_called()
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.is_false(exists(install_dir .. ".update.tmp"))
        assert.is_false(exists(install_dir .. ".update"))
        assert.are.equal(
          T(gettext("Failed to unpack update:\n%1"), "corrupt archive"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "reports download error and cleans up when opening .part archive fails",
      function()
        local part_path = install_dir .. ".update.tar.gz.part"
        local orig_io_open = io.open
        finally(function()
          io.open = orig_io_open
        end)
        io.open = function(path, mode)
          if path == part_path then
            return nil, "Permission denied"
          end
          return orig_io_open(path, mode)
        end

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(http.request).was_not_called()
        assert.stub(UIManager.close).was_called(1)
        assert.stub(Device.unpackArchive).was_not_called()
        assert.is_false(exists(part_path))
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.are.equal(
          T(gettext("Failed to download update:\n%1"), "Permission denied"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "cleans up partial archive and reports error when renaming download fails",
      function()
        local part_path = install_dir .. ".update.tar.gz.part"
        local archive_path = install_dir .. ".update.tar.gz"
        local orig_os_rename = os.rename
        local rename_stub = stub(os, "rename", function(from, to)
          if from == part_path and to == archive_path then
            return nil, "Cross-device link"
          end
          return orig_os_rename(from, to)
        end)
        finally(function()
          rename_stub:revert()
        end)

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(UIManager.close).was_called(1)
        assert.stub(Device.unpackArchive).was_not_called()
        assert.is_false(exists(part_path))
        assert.is_false(exists(archive_path))
        assert.are.equal(
          T(gettext("Failed to download update:\n%1"), "Cross-device link"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "cleans up downloaded archive and reports error when creating temp unpack dir fails",
      function()
        local tmp_update_dir = install_dir .. ".update.tmp"
        local orig_mkdir = lfs.mkdir
        finally(function()
          lfs.mkdir = orig_mkdir
        end)
        lfs.mkdir = function(path)
          if path == tmp_update_dir then
            return nil, "Read-only file system"
          end
          return orig_mkdir(path)
        end

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(UIManager.close).was_called(1)
        assert.stub(Device.unpackArchive).was_not_called()
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.is_false(exists(tmp_update_dir))
        assert.are.equal(
          T(gettext("Failed to unpack update:\n%1"), "Read-only file system"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "cleans up temp unpack dir and reports error when staging .update fails",
      function()
        local tmp_update_dir = install_dir .. ".update.tmp"
        local staged_dir = install_dir .. ".update"
        local orig_os_rename = os.rename
        local rename_stub = stub(os, "rename", function(from, to)
          if from == tmp_update_dir and to == staged_dir then
            return nil, "Device or resource busy"
          end
          return orig_os_rename(from, to)
        end)
        finally(function()
          rename_stub:revert()
        end)

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.stub(UIManager.close).was_called(1)
        assert.stub(Device.unpackArchive).was_called(1)
        assert.stub(Device.install).was_not_called()
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.is_false(exists(tmp_update_dir))
        assert.is_false(exists(staged_dir))
        assert.are.equal(
          T(gettext("Failed to unpack update:\n%1"), "Device or resource busy"),
          shown_widgets[#shown_widgets].text
        )
      end
    )

    it(
      "stages update cleanly into sibling .update and calls Device:install on success",
      function()
        -- Pre-populate stale update artifacts to verify pre-run cleanup
        writeFile(install_dir .. ".update.tar.gz.part", "stale")
        assert(lfs.mkdir(install_dir .. ".update"))
        writeFile(install_dir .. ".update/stale_file", "old")

        local captured_req
        mock_http_fn = function(req)
          captured_req = req
          req.sink("valid-archive")
          req.sink(nil)
          return 1, 200, {}
        end

        Updater:update()
        shown_widgets[1].ok_callback()

        assert.is_table(captured_req)
        assert.are.equal(
          "https://github.com/Hzj-jie/koreader-202411/releases/latest/download/pw2.tar.gz",
          captured_req.url
        )
        assert.are.equal("identity", captured_req.headers["Accept-Encoding"])
        assert
          .stub(socketutil.set_timeout)
          .was_called_with(socketutil, socketutil.FILE_BLOCK_TIMEOUT, -1)
        assert.stub(UIManager.tickAfterNext).was_called(1)
        assert.are.equal(2, #shown_widgets)
        assert.are.equal(
          gettext("Downloading may take several minutes…"),
          shown_widgets[2].text
        )
        assert.is_false(shown_widgets[2].dismissable)
        assert.is_nil(shown_widgets[2].key_events.AnyKeyPressed)
        assert.is_nil(shown_widgets[2].ges_events.TapClose)
        assert.stub(UIManager.close).was_called_with(UIManager, shown_widgets[2])
        assert.stub(socketutil.reset_timeout).was_called(1)
        assert.stub(Device.unpackArchive).was_called_with(
          Device,
          install_dir .. ".update.tar.gz",
          install_dir .. ".update.tmp"
        )
        assert.stub(Device.install).was_called(1)
        assert.is_false(exists(install_dir .. ".update.tar.gz.part"))
        assert.is_false(exists(install_dir .. ".update.tar.gz"))
        assert.is_false(exists(install_dir .. ".update.tmp"))
        assert.is_false(exists(install_dir .. ".update/stale_file"))
        assert.is_true(exists(install_dir .. ".update/ko_update.sh"))
      end
    )
  end)

  describe("removed files cleanup", function()
    local function shellQuote(s)
      return "'" .. s:gsub("'", "'\\''") .. "'"
    end

    it(
      "validates koreader/data/removed-files.txt and its platform symlinks",
      function()
        local repo_root = os.getenv("KO_WORKSPACE_DIR") or ".."
        local raw = readFile(repo_root .. "/koreader/data/removed-files.txt")
        local entries = {}
        local seen = {}
        for line in raw:gmatch("([^\n]*)\n?") do
          if line ~= "" and line:sub(1, 1) ~= "#" then
            assert.are.not_equal("\r", line:sub(-1))
            assert.are.equal(line, line:match("^%s*(.-)%s*$"))
            assert.is_nil(line:match("^/"))
            assert.is_nil(line:match("/$"))
            assert.is_nil(seen[line])
            seen[line] = true
            table.insert(entries, line)
            local rel = line
            if rel:sub(1, 3) == "../" then
              assert.is_truthy(rel:match("^%.%./extensions/.+"))
              rel = rel:sub(4)
            end
            for seg in (rel .. "/"):gmatch("([^/]*)/") do
              assert.are.not_equal("", seg)
              assert.are.not_equal(".", seg)
              assert.are.not_equal("..", seg)
            end
          end
        end
        assert.is_true(#entries > 0)
        for _, pkg in ipairs({ "kobo", "legacy", "linux", "pw2" }) do
          local sym_path = repo_root .. "/" .. pkg .. "/data/removed-files.txt"
          assert.are.equal("link", lfs.symlinkattributes(sym_path, "mode"))
          assert.are.equal(raw, readFile(sym_path))
        end
      end
    )

    it(
      "deletes stale files before copying payload in pw2, legacy, and kobo ko_update.sh",
      function()
        local repo_root = os.getenv("KO_WORKSPACE_DIR") or ".."
        local list_content =
          readFile(repo_root .. "/koreader/data/removed-files.txt")

        for _, pkg in ipairs({ "pw2", "legacy", "kobo" }) do
          local sandbox = temp_root .. "/" .. pkg
          local pkg_install = sandbox .. "/koreader"
          local pkg_update = sandbox .. "/koreader.update"
          local pkg_ext_bin = sandbox .. "/extensions/koreader/bin"
          local pkg_tmp = sandbox .. "/tmp"
          assert(util.makePath(pkg_install .. "/frontend/device"))
          assert(util.makePath(pkg_install .. "/libs"))
          assert(util.makePath(pkg_install .. "/plugins/kochess.koplugin"))
          assert(util.makePath(pkg_update .. "/data"))
          assert(util.makePath(pkg_update .. "/frontend"))
          assert(util.makePath(pkg_update .. "/plugins/kochess.koplugin"))
          assert(util.makePath(pkg_ext_bin))
          assert(util.makePath(pkg_tmp))

          writeFile(pkg_install .. "/fbink", "#!/bin/sh\nexit 0\n")
          writeFile(pkg_install .. "/frontend/device/wakeupmgr.lua", "stale")
          writeFile(pkg_install .. "/libs/libcurl.so.4", "stale-lib")
          writeFile(
            pkg_install .. "/plugins/kochess.koplugin/old.lua",
            "stale-plugin"
          )
          writeFile(pkg_ext_bin .. "/koreader", "stale-ext")
          writeFile(pkg_install .. "/settings.reader.lua", "user-settings")

          writeFile(pkg_update .. "/data/removed-files.txt", list_content)
          writeFile(
            pkg_update .. "/plugins/kochess.koplugin/README.koreader-202411.md",
            "tombstone"
          )
          writeFile(pkg_update .. "/frontend/version.lua", "new-version")

          assert.are.equal(
            0,
            os.execute(table.concat({
              "chmod +x " .. shellQuote(pkg_install .. "/fbink"),
              "&&",
              "KO_UPDATE_SLEEP=0",
              "TMPDIR=" .. shellQuote(pkg_tmp),
              "/bin/sh",
              shellQuote(repo_root .. "/" .. pkg .. "/ko_update.sh"),
              shellQuote(pkg_update),
              shellQuote(pkg_install),
            }, " "))
          )

          assert.is_false(exists(pkg_install .. "/frontend/device/wakeupmgr.lua"))
          assert.is_false(exists(pkg_install .. "/libs/libcurl.so.4"))
          assert.is_false(
            exists(pkg_install .. "/plugins/kochess.koplugin/old.lua")
          )
          assert.is_false(exists(pkg_ext_bin))
          assert.are.equal(
            "tombstone",
            readFile(
              pkg_install
                .. "/plugins/kochess.koplugin/README.koreader-202411.md"
            )
          )
          assert.are.equal(
            "new-version",
            readFile(pkg_install .. "/frontend/version.lua")
          )
          assert.are.equal(
            "user-settings",
            readFile(pkg_install .. "/settings.reader.lua")
          )
          assert.is_false(exists(pkg_update))
        end
      end
    )

    it(
      "invokes remote rm -rf for removed-files.txt entries from remove-removed-files.sh",
      function()
        assert(util.makePath(temp_root .. "/koreader/data"))
        assert(lfs.mkdir(temp_root .. "/pw2"))
        writeFile(
          temp_root .. "/remove-removed-files.sh",
          readFile(
            (os.getenv("KO_WORKSPACE_DIR") or "..")
              .. "/remove-removed-files.sh"
          )
        )
        writeFile(
          temp_root .. "/koreader/data/removed-files.txt",
          "# comment\n\ncustom/obsolete.lua\n../extensions/koreader/bin"
        )

        local stub_bin = temp_root .. "/bin"
        local ssh_log = temp_root .. "/ssh_args.log"
        assert(lfs.mkdir(stub_bin))
        writeFile(
          stub_bin .. "/ssh",
          "#!/bin/sh\nfor arg in \"$@\"; do printf '%s\\n' \"$arg\" >> \"$STUB_SSH_LOG\"; done\n"
        )

        assert.are.equal(
          0,
          os.execute(table.concat({
            "chmod +x " .. shellQuote(stub_bin .. "/ssh"),
            "&&",
            "(cd " .. shellQuote(temp_root .. "/pw2"),
            "&& PATH=" .. shellQuote(stub_bin) .. ':"$PATH"',
            "STUB_SSH_LOG=" .. shellQuote(ssh_log),
            "bash ../remove-removed-files.sh kindle-host /mnt/us/)",
          }, " "))
        )

        local actual_args = {}
        for line in io.lines(ssh_log) do
          table.insert(actual_args, line)
        end
        assert.are.same({
          "root@kindle-host",
          "rm",
          "-rf",
          "--",
          "/mnt/us/koreader/custom/obsolete.lua",
          "/mnt/us/koreader/../extensions/koreader/bin",
        }, actual_args)
      end
    )
  end)
end)
