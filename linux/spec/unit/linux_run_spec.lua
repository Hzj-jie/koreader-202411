describe("Linux runner wrapper scripts", function()
  local workspace

  setup(function()
    require("commonrequire")
    workspace =
      assert(os.getenv("KO_WORKSPACE_DIR"), "KO_WORKSPACE_DIR must be set")
  end)

  it(
    "forwards command-line arguments from run.sh and run.lua.sh to _run.sh",
    function()
      local lfs = require("libs/libkoreader-lfs")
      local tmp_dirs = {}
      finally(function()
        for _, dir in ipairs(tmp_dirs) do
          os.execute("rm -rf " .. dir)
        end
      end)

      for _, platform in ipairs({ "linux", "linux.riscv" }) do
        local tmp_dir = "tmp_linux_run_args_spec_" .. platform
        assert(lfs.mkdir(tmp_dir))
        table.insert(tmp_dirs, tmp_dir)

        assert.are.equal(
          0,
          os.execute(
            string.format(
              "cp %q %q %s/",
              workspace .. "/" .. platform .. "/run.sh",
              workspace .. "/" .. platform .. "/run.lua.sh",
              tmp_dir
            )
          )
        )

        local stub_fh = assert(io.open(tmp_dir .. "/_run.sh", "w"))
        stub_fh:write('#!/usr/bin/env bash\nprintf \'%s\\n\' "$LUA" "$@"\n')
        stub_fh:close()
        assert.are.equal(
          0,
          os.execute(
            "chmod +x "
              .. tmp_dir
              .. "/_run.sh "
              .. tmp_dir
              .. "/run.sh "
              .. tmp_dir
              .. "/run.lua.sh"
          )
        )

        local function runWrapper(script_name)
          local pipe = assert(
            io.popen(
              string.format(
                'cd %q && ./%s "my book.epub" --flag',
                tmp_dir,
                script_name
              ),
              "r"
            )
          )
          local lines = {}
          for line in pipe:lines() do
            table.insert(lines, line)
          end
          pipe:close()
          return lines
        end

        assert.are.same(
          { "./luajit", "my book.epub", "--flag" },
          runWrapper("run.sh")
        )
        assert.are.same(
          { "./lua", "my book.epub", "--flag" },
          runWrapper("run.lua.sh")
        )
      end
    end
  )

  it(
    "switches between luajit and lua on exit code 89 and clears saved args",
    function()
      local lfs = require("libs/libkoreader-lfs")
      local tmp_dirs = {}
      finally(function()
        for _, dir in ipairs(tmp_dirs) do
          os.execute("rm -rf " .. dir)
        end
      end)

      for _, platform in ipairs({ "linux", "linux.riscv" }) do
        local tmp_dir = "tmp_linux_run_switch_spec_" .. platform
        assert(lfs.mkdir(tmp_dir))
        table.insert(tmp_dirs, tmp_dir)
        assert(lfs.mkdir(tmp_dir .. "/home"))
        assert(lfs.mkdir(tmp_dir .. "/home/.config"))
        assert(lfs.mkdir(tmp_dir .. "/home/.config/koreader"))

        assert.are.equal(
          0,
          os.execute(
            string.format(
              "cp %q %q",
              workspace .. "/" .. platform .. "/_run.sh",
              tmp_dir .. "/_run.sh"
            )
          )
        )
        for _, vm in ipairs({ "luajit", "lua" }) do
          local stub_fh = assert(io.open(tmp_dir .. "/" .. vm, "w"))
          stub_fh:write(
            string.format(
              '#!/bin/sh\nshift\nprintf \'%%s ARGS=%%s\\n\' %q "$*" >>"$PWD/calls.log"\n'
                .. 'if [ -f "$PWD/switch_once" ]; then\n'
                .. '  rm -f "$PWD/switch_once"\n'
                .. "  exit 89\n"
                .. "fi\nexit 0\n",
              vm
            )
          )
          stub_fh:close()
        end
        assert.are.equal(
          0,
          os.execute(
            "chmod +x "
              .. tmp_dir
              .. "/_run.sh "
              .. tmp_dir
              .. "/luajit "
              .. tmp_dir
              .. "/lua"
          )
        )

        local function runSwitch(initial_lua)
          os.remove(tmp_dir .. "/calls.log")
          local flag_fh = assert(io.open(tmp_dir .. "/switch_once", "w"))
          flag_fh:close()
          os.execute(
            string.format(
              'cd %q && HOME="$PWD/home" LUA=%s bash ./_run.sh "my book.epub" >/dev/null 2>&1',
              tmp_dir,
              initial_lua
            )
          )
          local lines = {}
          local log_fh = assert(io.open(tmp_dir .. "/calls.log", "r"))
          for line in log_fh:lines() do
            table.insert(lines, line)
          end
          log_fh:close()
          return lines
        end

        assert.are.same(
          { "luajit ARGS=my book.epub", "lua ARGS=" },
          runSwitch("./luajit")
        )
        assert.are.same(
          { "lua ARGS=my book.epub", "luajit ARGS=" },
          runSwitch("./lua")
        )
      end
    end
  )
end)
