local lfs = require("libs/libkoreader-lfs")

describe("Kindle remove-system.sh", function()
  local tmp_root
  local workspace_dir

  local function readFile(path)
    local f = assert(io.open(path, "rb"))
    local content = f:read("*a")
    f:close()
    return content
  end

  local function writeFile(path, content)
    local f = assert(io.open(path, "wb"))
    assert(f:write(content))
    f:close()
  end

  local function shellQuote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
  end

  local function createSandbox()
    local sandbox = tmp_root .. "/ko-rm-sys-" .. tostring(math.random(1000000))
    assert(lfs.mkdir(sandbox))
    local stub_bin = sandbox .. "/stub_bin"
    assert(lfs.mkdir(stub_bin))
    local sync_log = sandbox .. "/sync.log"
    writeFile(
      stub_bin .. "/dirname",
      "#!/bin/sh\necho 'busybox: dirname unsupported' >&2\nexit 1\n"
    )
    writeFile(
      stub_bin .. "/printf",
      "#!/bin/sh\necho 'busybox: printf unsupported' >&2\nexit 1\n"
    )
    writeFile(
      stub_bin .. "/sync",
      "#!/bin/sh\necho SYNC >>" .. shellQuote(sync_log) .. "\n"
    )
    assert.are.same(
      0,
      os.execute(
        string.format(
          "chmod +x %s %s %s",
          shellQuote(stub_bin .. "/dirname"),
          shellQuote(stub_bin .. "/printf"),
          shellQuote(stub_bin .. "/sync")
        )
      )
    )
    return sandbox, stub_bin, sync_log
  end

  local function cleanupSandbox(sandbox)
    os.execute(
      "chmod -R u+rwx " .. shellQuote(sandbox) .. " 2>/dev/null || true"
    )
    os.execute("rm -rf " .. shellQuote(sandbox))
  end

  local function runScript(sandbox, opts)
    local script_path = workspace_dir
      .. "/"
      .. (opts.script or "kindle/scripts/remove-system.sh")
    local out_file = sandbox .. "/stdout.txt"
    local err_file = sandbox .. "/stderr.txt"
    local parts = {}
    if opts.cwd then
      table.insert(parts, "cd " .. shellQuote(opts.cwd) .. " &&")
    end
    local path_prefix = shellQuote(opts.stub_bin)
    if opts.extra_bin then
      path_prefix = shellQuote(opts.extra_bin) .. ":" .. path_prefix
    end
    table.insert(parts, "PATH=" .. path_prefix .. ":$PATH")
    table.insert(parts, opts.shell or "/bin/sh")
    table.insert(parts, shellQuote(script_path))
    for _, arg in ipairs(opts.args or {}) do
      table.insert(parts, shellQuote(arg))
    end
    table.insert(parts, ">" .. shellQuote(out_file))
    table.insert(parts, "2>" .. shellQuote(err_file))
    local rc = os.execute(table.concat(parts, " "))
    return rc, readFile(out_file), readFile(err_file)
  end

  setup(function()
    require("commonrequire")
    tmp_root = require("datastorage"):getTmpDir()
    workspace_dir =
      assert(os.getenv("KO_WORKSPACE_DIR"), "KO_WORKSPACE_DIR must be set")
  end)

  it(
    "ships as executable POSIX script under kindle/scripts symlinked to pw2 and legacy",
    function()
      local kindle_script = workspace_dir .. "/kindle/scripts/remove-system.sh"
      local attrs = lfs.attributes(kindle_script)
      assert.is_not_nil(attrs)
      assert.are.same("file", attrs.mode)
      assert.truthy(attrs.permissions:sub(3, 3) == "x")

      for _, plat in ipairs({ "pw2", "legacy" }) do
        local link_path = workspace_dir
          .. "/"
          .. plat
          .. "/scripts/remove-system.sh"
        local sym = lfs.symlinkattributes(link_path)
        assert.is_not_nil(sym, link_path .. " missing")
        assert.are.same("link", sym.mode)
        assert.are.same("../../kindle/scripts/remove-system.sh", sym.target)
        assert.are.same("file", lfs.attributes(link_path, "mode"))
      end

      for _, plat in ipairs({ "kobo", "linux" }) do
        assert.is_nil(
          lfs.symlinkattributes(
            workspace_dir .. "/" .. plat .. "/scripts/remove-system.sh"
          )
        )
      end

      local content = readFile(kindle_script)
      assert.truthy(content:sub(1, 10) == "#!/bin/sh\n")
      assert.is_nil(content:find("bash", 1, true))
      assert.is_nil(content:find("dirname", 1, true))
      assert.is_nil(content:find("printf", 1, true))
      assert.is_nil(content:find("pushd", 1, true))
      assert.is_nil(content:find("popd", 1, true))

      assert.are.same(0, os.execute("/bin/sh -n " .. shellQuote(kindle_script)))
      if lfs.attributes("/bin/dash", "mode") == "file" then
        assert.are.same(
          0,
          os.execute("/bin/dash -n " .. shellQuote(kindle_script))
        )
      end
    end
  )

  it(
    "prints help with warning and rejects invalid flags or extra arguments",
    function()
      local sandbox, stub_bin, sync_log = createSandbox()
      finally(function()
        cleanupSandbox(sandbox)
      end)

      for _, flag in ipairs({ "-h", "--help" }) do
        local rc, out, err = runScript(sandbox, {
          stub_bin = stub_bin,
          args = { flag },
        })
        assert.are.same(0, rc)
        assert.are.same("", err)
        assert.truthy(out:find("/mnt/us/system", 1, true))
        assert.truthy(out:find("--delete", 1, true))
      end

      local bad_rc, _, bad_err = runScript(sandbox, {
        stub_bin = stub_bin,
        args = { "--bogus" },
      })
      assert.is_not.same(0, bad_rc)
      assert.truthy(bad_err:find("Unknown option:", 1, true))

      local extra_rc, _, extra_err = runScript(sandbox, {
        stub_bin = stub_bin,
        args = { sandbox .. "/a", sandbox .. "/b" },
      })
      assert.is_not.same(0, extra_rc)
      assert.truthy(extra_err:find("Unexpected extra argument", 1, true))
      assert.is_nil(lfs.attributes(sync_log))
    end
  )

  it("preserves directory and absent target in default dry-run mode", function()
    local sandbox, stub_bin, sync_log = createSandbox()
    finally(function()
      cleanupSandbox(sandbox)
    end)

    local target = sandbox .. "/system"
    assert(lfs.mkdir(target))
    assert(lfs.mkdir(target .. "/.assets"))
    writeFile(target .. "/.assets/ad.png", "asset-data")

    local rc, out, err = runScript(sandbox, {
      stub_bin = stub_bin,
      args = { target },
    })
    assert.are.same(0, rc)
    assert.are.same("", err)
    assert.truthy(out:find("DRY-RUN", 1, true))
    assert.are.same("directory", lfs.attributes(target, "mode"))
    assert.are.same("asset-data", readFile(target .. "/.assets/ad.png"))

    local absent = sandbox .. "/absent_system"
    local rc2, out2, err2 = runScript(sandbox, {
      stub_bin = stub_bin,
      args = { absent },
    })
    assert.are.same(0, rc2)
    assert.are.same("", err2)
    assert.truthy(out2:find("DRY-RUN", 1, true))
    assert.is_nil(lfs.attributes(absent))
    assert.is_nil(lfs.attributes(sync_log))
  end)

  it(
    "removes directory and replaces with blocking text file on -d/--delete and stays idempotent",
    function()
      local sandbox, stub_bin, sync_log = createSandbox()
      finally(function()
        cleanupSandbox(sandbox)
      end)

      -- Remove populated directory (even with trailing slash and via pw2/legacy symlinks)
      for idx, entry in ipairs({
        {
          script = "kindle/scripts/remove-system.sh",
          flag = "-d",
          suffix = "/",
        },
        {
          script = "pw2/scripts/remove-system.sh",
          flag = "--delete",
          suffix = "",
        },
        {
          script = "legacy/scripts/remove-system.sh",
          flag = "-d",
          suffix = "",
        },
      }) do
        local dir_parent = sandbox .. "/run" .. idx
        assert(lfs.mkdir(dir_parent))
        local target = dir_parent .. "/system"
        assert(lfs.mkdir(target))
        assert(lfs.mkdir(target .. "/.assets"))
        writeFile(target .. "/.assets/index.db", "native-index")

        local rc, _, err = runScript(sandbox, {
          script = entry.script,
          stub_bin = stub_bin,
          args = { entry.flag, target .. entry.suffix },
        })
        assert.are.same(0, rc)
        assert.are.same("", err)
        assert.are.same("file", lfs.attributes(target, "mode"))
        local blocker = readFile(target)
        assert.is_true(#blocker > 0)

        -- Idempotent re-run preserves file and does not call sync again
        local before_sync = readFile(sync_log)
        local rc_idem, _, err_idem = runScript(sandbox, {
          script = entry.script,
          stub_bin = stub_bin,
          args = { "--delete", target },
        })
        assert.are.same(0, rc_idem)
        assert.are.same("", err_idem)
        assert.are.same(blocker, readFile(target))
        assert.are.same(before_sync, readFile(sync_log))

        -- Dry-run when already a regular file also succeeds cleanly without sync
        local rc_dry, _, err_dry = runScript(sandbox, {
          script = entry.script,
          stub_bin = stub_bin,
          args = { target },
        })
        assert.are.same(0, rc_dry)
        assert.are.same("", err_dry)
        assert.are.same(before_sync, readFile(sync_log))
      end

      -- Creates placeholder when target does not yet exist, including relative path with parent "."
      local rc_rel, _, err_rel = runScript(sandbox, {
        stub_bin = stub_bin,
        cwd = sandbox,
        args = { "-d", "new_system" },
      })
      assert.are.same(0, rc_rel)
      assert.are.same("", err_rel)
      assert.are.same("file", lfs.attributes(sandbox .. "/new_system", "mode"))
      assert.truthy(readFile(sync_log):find("SYNC", 1, true))
    end
  )

  it(
    "refuses symlinks, special files, dangerous paths, and missing parent directories",
    function()
      local sandbox, stub_bin, sync_log = createSandbox()
      finally(function()
        cleanupSandbox(sandbox)
      end)

      local real_dir = sandbox .. "/real_dir"
      assert(lfs.mkdir(real_dir))
      writeFile(real_dir .. "/keep.txt", "keep")
      local link_target = sandbox .. "/sym_system"
      assert.are.same(
        0,
        os.execute(
          string.format(
            "ln -s %s %s",
            shellQuote(real_dir),
            shellQuote(link_target)
          )
        )
      )
      local dangling = sandbox .. "/dangling_system"
      assert.are.same(
        0,
        os.execute(
          string.format(
            "ln -s %s %s",
            shellQuote(sandbox .. "/missing_target"),
            shellQuote(dangling)
          )
        )
      )
      local fifo = sandbox .. "/fifo_system"
      assert.are.same(0, os.execute("mkfifo " .. shellQuote(fifo)))

      for _, case in ipairs({
        { args = { link_target }, msg = "symlink" },
        { args = { "-d", link_target }, msg = "symlink" },
        { args = { "-d", link_target .. "/" }, msg = "symlink" },
        { args = { "-d", dangling }, msg = "symlink" },
        {
          args = { "-d", fifo },
          msg = "neither a directory nor a regular file",
        },
        { args = { "-d", "" }, msg = "Invalid target" },
        { args = { "-d", "/" }, msg = "Invalid target" },
        { args = { "-d", "///" }, msg = "Invalid target" },
        { args = { "-d", "." }, msg = "Invalid target" },
        { args = { "-d", ".." }, msg = "Invalid target" },
        { args = { "-d", sandbox .. "/." }, msg = "Invalid target" },
        { args = { "-d", sandbox .. "/.." }, msg = "Invalid target" },
        { args = { "-d", sandbox .. "/./" }, msg = "Invalid target" },
        { args = { "-d", "-bad-target" }, msg = "Unknown option:" },
        {
          args = { sandbox .. "/missing_parent/system" },
          msg = "Parent directory",
        },
        {
          args = { "-d", sandbox .. "/missing_parent/system" },
          msg = "Parent directory",
        },
      }) do
        local rc, _, err = runScript(sandbox, {
          stub_bin = stub_bin,
          args = case.args,
        })
        assert.is_not.same(0, rc)
        assert.truthy(err:find(case.msg, 1, true))
      end

      assert.are.same("link", lfs.symlinkattributes(link_target, "mode"))
      assert.are.same("keep", readFile(real_dir .. "/keep.txt"))
      assert.are.same("link", lfs.symlinkattributes(dangling, "mode"))
      assert.is_not_nil(lfs.attributes(fifo))
      assert.is_nil(lfs.attributes(sync_log))
    end
  )

  it(
    "exits non-zero without masking errors when rm or file creation fails",
    function()
      local sandbox, stub_bin, sync_log = createSandbox()
      finally(function()
        cleanupSandbox(sandbox)
      end)

      local target = sandbox .. "/locked_system"
      assert(lfs.mkdir(target))
      writeFile(target .. "/busy.dat", "in-use")

      for _, case in ipairs({
        {
          name = "fail_rm_bin",
          body = "#!/bin/sh\necho 'busy' >&2\nexit 1\n",
          msg = "Failed to remove",
        },
        {
          name = "noop_rm_bin",
          body = "#!/bin/sh\nexit 0\n",
          msg = "still exists after removal",
        },
      }) do
        local rm_bin = sandbox .. "/" .. case.name
        assert(lfs.mkdir(rm_bin))
        writeFile(rm_bin .. "/rm", case.body)
        assert.are.same(
          0,
          os.execute("chmod +x " .. shellQuote(rm_bin .. "/rm"))
        )

        local rm_rc, _, rm_err = runScript(sandbox, {
          stub_bin = stub_bin,
          extra_bin = rm_bin,
          args = { "-d", target },
        })
        assert.is_not.same(0, rm_rc)
        assert.truthy(rm_err:find(case.msg, 1, true))
        assert.are.same("directory", lfs.attributes(target, "mode"))
        assert.are.same("in-use", readFile(target .. "/busy.dat"))
      end

      local ro_parent = sandbox .. "/ro_parent"
      assert(lfs.mkdir(ro_parent))
      assert.are.same(0, os.execute("chmod 555 " .. shellQuote(ro_parent)))
      local write_rc, _, write_err = runScript(sandbox, {
        stub_bin = stub_bin,
        args = { "-d", ro_parent .. "/system" },
      })
      assert.is_not.same(0, write_rc)
      assert.truthy(write_err:find("Failed to create file", 1, true))
      assert.is_nil(lfs.attributes(ro_parent .. "/system"))
      assert.is_nil(lfs.attributes(sync_log))
    end
  )
end)
