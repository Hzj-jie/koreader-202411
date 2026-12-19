describe("FFI POSIX, pthread, and turbo RISC-V 64 ABI definitions", function()
  local ffi
  local platform
  local syscall
  local fs
  local lfs

  setup(function()
    ffi = require("ffi")
    require("ffi/pthread_h")
    require("ffi/posix_h")
    platform = require("turbo.platform")
    require("turbo.cdef")
    syscall = require("turbo.syscall")
    fs = require("turbo.fs")
    lfs = require("libs/libkoreader-lfs")
  end)

  it(
    "matches Linux pthread_attr_t size and PTHREAD_CREATE_DETACHED",
    function()
      if ffi.os == "Linux" and not os.getenv("IS_ANDROID") then
        if ffi.arch == "x64" or ffi.arch == "riscv64" then
          assert.are.equal(56, ffi.sizeof("pthread_attr_t"))
        elseif ffi.arch == "arm64" or ffi.arch == "arm64be" then
          assert.are.equal(64, ffi.sizeof("pthread_attr_t"))
        elseif ffi.arch == "arm" or ffi.arch == "x86" then
          assert.are.equal(36, ffi.sizeof("pthread_attr_t"))
        end
        assert.are.equal(1, ffi.C.PTHREAD_CREATE_DETACHED)
      end
    end
  )

  it(
    "defines struct stat and statvfs layouts matching the target ABI",
    function()
      if ffi.os == "Linux" then
        if ffi.arch == "riscv64" then
          assert.are.equal(128, ffi.sizeof("struct stat"))
          assert.are.equal(0, ffi.offsetof("struct stat", "st_dev"))
          assert.are.equal(8, ffi.offsetof("struct stat", "st_ino"))
          assert.are.equal(16, ffi.offsetof("struct stat", "st_mode"))
          assert.are.equal(20, ffi.offsetof("struct stat", "st_nlink"))
          assert.are.equal(24, ffi.offsetof("struct stat", "st_uid"))
          assert.are.equal(28, ffi.offsetof("struct stat", "st_gid"))
          assert.are.equal(32, ffi.offsetof("struct stat", "st_rdev"))
          assert.are.equal(40, ffi.offsetof("struct stat", "__pad1"))
          assert.are.equal(48, ffi.offsetof("struct stat", "st_size"))
          assert.are.equal(56, ffi.offsetof("struct stat", "st_blksize"))
          assert.are.equal(60, ffi.offsetof("struct stat", "__pad2"))
          assert.are.equal(64, ffi.offsetof("struct stat", "st_blocks"))
          assert.are.equal(72, ffi.offsetof("struct stat", "st_atim"))
          assert.are.equal(88, ffi.offsetof("struct stat", "st_mtim"))
          assert.are.equal(104, ffi.offsetof("struct stat", "st_ctim"))
          assert.are.equal(
            120,
            ffi.offsetof("struct stat", "__glibc_reserved")
          )
        elseif ffi.arch == "x64" then
          assert.are.equal(144, ffi.sizeof("struct stat"))
        end

        if ffi.abi("64bit") then
          assert.are.equal(112, ffi.sizeof("struct statvfs"))
        end

        assert.are.equal(0x400, ffi.C.O_APPEND)
        assert.are.equal(0x40, ffi.C.O_CREAT)
        assert.are.equal(0x200, ffi.C.O_TRUNC)
        assert.are.equal(0x800, ffi.C.O_NONBLOCK)
        assert.are.equal(0x80000, ffi.C.O_CLOEXEC)
        assert.are.equal(0x20, ffi.C.MAP_ANONYMOUS)
        assert.are.equal(0x541B, ffi.C.FIONREAD)
        assert.are.equal(0x8927, ffi.C.SIOCGIFHWADDR)
        assert.are.equal(0x8B01, ffi.C.SIOCGIWNAME)
        assert.are.equal(0x8B1B, ffi.C.SIOCGIWESSID)
      end
    end
  )

  it(
    "matches turbo platform flags, epoll_event ABI, and syscall table",
    function()
      assert.are.equal(ffi.arch == "riscv64", platform.__RISCV64__)
      assert.are.equal(ffi.arch == "x64", platform.__X64__)
      assert.are.equal(ffi.abi("64bit"), platform.__ABI64__)

      if ffi.os == "Linux" then
        assert.are.equal(-100, syscall.AT_FDCWD)
        if ffi.arch == "riscv64" then
          assert.are.equal(16, ffi.sizeof("struct epoll_event"))
          assert.are.equal(8, ffi.offsetof("struct epoll_event", "data"))
          assert.is_nil(syscall.SYS_stat)
          assert.is_nil(syscall.SYS_lstat)
          assert.are.equal(79, syscall.SYS_newfstatat)
          assert.are.equal(80, syscall.SYS_fstat)
          assert.are.equal(61, syscall.SYS_getdents64)
          assert.are.equal(0, syscall.SYS_io_setup)
          assert.are.equal(1, syscall.SYS_io_destroy)
          assert.are.equal(2, syscall.SYS_io_submit)
          assert.are.equal(3, syscall.SYS_io_cancel)
          assert.are.equal(4, syscall.SYS_io_getevents)
          assert.are.equal(112, syscall.SYS_clock_settime)
          assert.are.equal(113, syscall.SYS_clock_gettime)
          assert.are.equal(114, syscall.SYS_clock_getres)
          assert.are.equal(115, syscall.SYS_clock_nanosleep)
        elseif ffi.arch == "x64" then
          assert.are.equal(12, ffi.sizeof("struct epoll_event"))
          assert.are.equal(4, ffi.offsetof("struct epoll_event", "data"))
          assert.are.equal(4, syscall.SYS_stat)
        end
      end
    end
  )

  it(
    "stats files, directories, symlinks, and statvfs via posix_h and turbo.fs",
    function()
      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      assert.is_true(lfs.mkdir(tmp_dir))
      local file_path = tmp_dir .. "/sample.txt"
      local link_path = tmp_dir .. "/sample.lnk"
      local missing_path = tmp_dir .. "/does_not_exist"
      finally(function()
        os.remove(link_path)
        os.remove(file_path)
        lfs.rmdir(tmp_dir)
      end)

      local fh = assert(io.open(file_path, "wb"))
      fh:write("riscv64-stat-test")
      fh:close()
      assert.is_true(lfs.link(file_path, link_path, true))

      local cstat = ffi.new("struct stat")
      assert.are.equal(0, ffi.C.stat(file_path, cstat))

      local clstat = ffi.new("struct stat")
      assert.are.equal(0, ffi.C.lstat(link_path, clstat))

      if ffi.arch == "riscv64" then
        assert.are.equal(17, tonumber(cstat.st_size))
        assert.is_true(tonumber(cstat.st_blksize) > 0)
        assert.is_true(tonumber(cstat.st_blocks) >= 0)
        assert.is_true(tonumber(cstat.st_mtim.tv_sec) > 0)
        assert.are.equal(#file_path, tonumber(clstat.st_size))
      end

      if ffi.os == "Linux" then
        local svfs = ffi.new("struct statvfs")
        assert.are.equal(0, ffi.C.statvfs(tmp_dir, svfs))
        assert.is_true(tonumber(svfs.f_bsize) > 0)
      end

      local buf, err = fs.stat(file_path)
      assert.is_nil(err)
      assert.are_not.equal(-1, buf)
      assert.are.equal(tonumber(cstat.st_mode), tonumber(buf.st_mode))
      assert.are.equal(tonumber(cstat.st_ino), tonumber(buf.st_ino))
      if ffi.arch == "riscv64" then
        assert.are.equal(17, tonumber(buf.st_size))
      end

      assert.is_true(fs.is_file(file_path))
      assert.is_false(fs.is_dir(file_path))
      assert.is_true(fs.is_dir(tmp_dir))
      assert.is_false(fs.is_file(tmp_dir))

      local ok, missing_err = fs.is_file(missing_path)
      assert.is_false(ok)
      assert.is_string(missing_err)
      assert.is_true(#missing_err > 0)
    end
  )
end)
