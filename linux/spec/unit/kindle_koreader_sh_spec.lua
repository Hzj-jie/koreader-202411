local lfs = require("libs/libkoreader-lfs")

describe("kindle/koreader.sh framebuffer dump handling", function()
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

  local function writeExecutable(path, content)
    writeFile(path, content)
    assert.are.same(0, os.execute(string.format("chmod +x %q", path)))
  end

  local function createSandbox(pretty_version, luajit_script)
    local sandbox = string.format(
      "%s/kindle_fb_dump_%d_%d",
      tmp_root,
      os.time(),
      math.floor(os.clock() * 1e6)
    )
    local ko_dir = sandbox .. "/ko"
    local vartmp_dir = sandbox .. "/vartmp"
    local stub_bin = sandbox .. "/bin"
    local fb0_file = sandbox .. "/fb0"
    local pretty_file = sandbox .. "/prettyversion.txt"

    for _, d in ipairs({ sandbox, ko_dir, vartmp_dir, stub_bin }) do
      assert(lfs.mkdir(d))
    end

    writeFile(fb0_file, "INITIAL_KINDLE_HOME_FB\n")
    writeFile(pretty_file, pretty_version .. "\n")

    writeExecutable(
      sandbox .. "/koreader.sh",
      readFile(workspace_dir .. "/kindle/koreader.sh")
        :gsub("/mnt/us/koreader([^%.])", ko_dir .. "%1")
        :gsub("/mnt/us/", sandbox .. "/")
        :gsub("/var/tmp", vartmp_dir)
        :gsub("/dev/fb0", fb0_file)
        :gsub("/etc/prettyversion%.txt", pretty_file)
        :gsub("/var/local/system/userpasswdenabled", sandbox .. "/no_passcode")
        :gsub("/etc/init%.d/volumd", sandbox .. "/no_volumd")
        :gsub("/etc/upstart/volumd%.conf", sandbox .. "/no_volumd_upstart")
    )
    writeExecutable(ko_dir .. "/fbink", "#!/bin/sh\nexit 0\n")
    writeFile(
      ko_dir .. "/libkohelper.sh",
      "INIT_TYPE='upstart'\nf_log() { :; }\neips_print_bottom_centered() { :; }\n"
    )
    writeFile(ko_dir .. "/reader.lua", "")
    writeExecutable(ko_dir .. "/luajit", luajit_script)

    for _, cmd in ipairs({
      "lipc-set-prop",
      "lipc-get-prop",
      "iptables",
      "killall",
      "start",
      "stop",
      "usleep",
      "wmctrl",
    }) do
      writeExecutable(stub_bin .. "/" .. cmd, "#!/bin/sh\nexit 0\n")
    end
    writeExecutable(stub_bin .. "/pidof", "#!/bin/sh\nexit 1\n")
    writeExecutable(stub_bin .. "/nice", "#!/bin/sh\necho 0\n")

    return {
      sandbox = sandbox,
      ko_dir = ko_dir,
      vartmp_dir = vartmp_dir,
      stub_bin = stub_bin,
      fb0_file = fb0_file,
    }
  end

  local function runLauncher(env)
    return os.execute(
      string.format(
        "PATH=%q:/bin:/usr/bin sh %q --kual --asap >/dev/null 2>&1",
        env.stub_bin,
        env.sandbox .. "/koreader.sh"
      )
    )
  end

  setup(function()
    require("commonrequire")
    tmp_root = require("datastorage"):getTmpDir()
    workspace_dir =
      assert(os.getenv("KO_WORKSPACE_DIR"), "KO_WORKSPACE_DIR must be set")
  end)

  for _, case in ipairs({
    {
      name = "PILLOW_HARD_DISABLED (FW >= 5.6.5)",
      pretty_version = "Kindle 5.14.2 (123456)",
      pillow_prop = "disableEnablePillow enable",
    },
    {
      name = "PILLOW_SOFT_DISABLED (FW < 5.6.5)",
      pretty_version = "Kindle 5.4.3 (123456)",
      pillow_prop = "nativeBridge.showMe()",
    },
  }) do
    it(
      "stores fb dump in KOREADER_DIR, restores /dev/fb0, and removes it on exit for "
        .. case.name,
      function()
        local env = createSandbox(
          case.pretty_version,
          "#!/bin/sh\n"
            .. 'if [ -f "koreader-fb.dump" ]; then\n'
            .. '  cat "koreader-fb.dump" > mid_dump.txt\n'
            .. "fi\n"
            .. 'if [ -e "../vartmp/koreader-fb.dump" ]; then\n'
            .. "  : > saw_vartmp_dump\n"
            .. "fi\n"
            .. 'printf "KOREADER_ACTIVE_FB\\n" > ../fb0\n'
            .. "exit 0\n"
        )
        finally(function()
          os.execute(string.format("rm -rf %q", env.sandbox))
        end)

        writeExecutable(
          env.stub_bin .. "/lipc-set-prop",
          string.format(
            "#!/bin/sh\nprintf '%%s\\n' \"$*\" >>%q\nexit 0\n",
            env.sandbox .. "/lipc.log"
          )
        )

        assert.are.same(0, runLauncher(env))
        assert.is_nil(lfs.attributes(env.ko_dir .. "/saw_vartmp_dump"))
        assert.is_nil(lfs.attributes(env.vartmp_dir .. "/koreader-fb.dump"))
        assert.is_nil(lfs.attributes(env.ko_dir .. "/koreader-fb.dump"))
        assert.are.same(
          "INITIAL_KINDLE_HOME_FB\n",
          readFile(env.ko_dir .. "/mid_dump.txt")
        )
        assert.are.same("INITIAL_KINDLE_HOME_FB\n", readFile(env.fb0_file))
        assert.truthy(
          readFile(env.sandbox .. "/lipc.log"):find(case.pillow_prop, 1, true)
        )
      end
    )
  end

  it(
    "cleans up partial dump on capture failure and skips restoring empty/missing dump on exit",
    function()
      local env = createSandbox(
        "Kindle 5.14.2 (123456)",
        "#!/bin/sh\n"
          .. 'if [ -e "koreader-fb.dump" ]; then\n'
          .. "  : > saw_dump_after_fail\n"
          .. "fi\n"
          .. 'printf "KOREADER_ACTIVE_FB\\n" > ../fb0\n'
          .. "exit 0\n"
      )
      finally(function()
        os.execute(string.format("rm -rf %q", env.sandbox))
      end)

      writeExecutable(
        env.stub_bin .. "/cat",
        string.format(
          "#!/bin/sh\n"
            .. 'if [ "${1:-}" = %q ]; then\n'
            .. '  printf "PARTIAL_FB_BYTES"\n'
            .. "  exit 1\n"
            .. "fi\n"
            .. 'exec /bin/cat "$@"\n',
          env.fb0_file
        )
      )

      assert.are.same(0, runLauncher(env))
      assert.is_nil(lfs.attributes(env.ko_dir .. "/saw_dump_after_fail"))
      assert.is_nil(lfs.attributes(env.ko_dir .. "/koreader-fb.dump"))
      assert.are.same("KOREADER_ACTIVE_FB\n", readFile(env.fb0_file))

      -- Empty (0-byte) dump left before exit must not clobber /dev/fb0 and must be removed.
      writeExecutable(env.stub_bin .. "/cat", '#!/bin/sh\nexec /bin/cat "$@"\n')
      writeExecutable(
        env.ko_dir .. "/luajit",
        "#!/bin/sh\n"
          .. ': > "koreader-fb.dump"\n'
          .. 'printf "KOREADER_ACTIVE_FB\\n" > ../fb0\n'
          .. "exit 0\n"
      )
      assert.are.same(0, runLauncher(env))
      assert.is_nil(lfs.attributes(env.ko_dir .. "/koreader-fb.dump"))
      assert.are.same("KOREADER_ACTIVE_FB\n", readFile(env.fb0_file))
    end
  )
end)
