-- luacheck: ignore 122
describe("util module", function()
  local DataStorage, lfs, util, ffiUtil
  setup(function()
    require("commonrequire")
    DataStorage = require("datastorage")
    lfs = require("libs/libkoreader-lfs")
    util = require("util")
    ffiUtil = require("ffi/util")
  end)

  it("should strip punctuation marks around word", function()
    assert.is_equal("hello world", util.stripPunctuation('"hello world"'))
    assert.is_equal("hello world", util.stripPunctuation('"hello world?"'))
    assert.is_equal("hello, world", util.stripPunctuation('"hello, world?"'))
    assert.is_equal("你好", util.stripPunctuation("“你好“"))
    assert.is_equal("你好", util.stripPunctuation("“你好?“"))
    assert.is_equal("", util.stripPunctuation(""))
    assert.is_nil(util.stripPunctuation(nil))
  end)

  describe("gsplit()", function()
    it("should split string with patterns", function()
      local sentence = "Hello world, welcome to KOReader!"
      local words = {}
      for word in util.gsplit(sentence, "%s+", false) do
        table.insert(words, word)
      end
      assert.are_same(
        { "Hello", "world,", "welcome", "to", "KOReader!" },
        words
      )
    end)
    it("should split command line arguments with quotation", function()
      local command =
        './sdcv -nj "words" "a lot" \'more or less\' --data-dir=dict'
      local argv = {}
      for arg1 in util.gsplit(command, "[\"'].-[\"']", true) do
        for arg2 in util.gsplit(arg1, "^[^\"'].-%s+", true) do
          for arg3 in util.gsplit(arg2, "[\"']", false) do
            local trimmed = util.trim(arg3)
            if trimmed ~= "" then
              table.insert(argv, trimmed)
            end
          end
        end
      end
      assert.are_same(
        { "./sdcv", "-nj", "words", "a lot", "more or less", "--data-dir=dict" },
        argv
      )
    end)
    it("should split string with dashes", function()
      local words = {}
      for word in util.gsplit("a-b-c-d", "-", false) do
        table.insert(words, word)
      end
      assert.are_same({ "a", "b", "c", "d" }, words)
    end)
    it("should split string with dashes with final dash", function()
      local words = {}
      for word in util.gsplit("a-b-c-d-", "-", false) do
        table.insert(words, word)
      end
      assert.are_same({ "a", "b", "c", "d" }, words)
    end)
  end)

  describe("splitToWords()", function()
    it("should split line into words", function()
      local words = util.splitToWords("one two,three  four . five")
      assert.are_same({
        "one",
        " ",
        "two",
        ",",
        "three",
        "  ",
        "four",
        " . ",
        "five",
      }, words)
    end)
    it("should split ancient greek words", function()
      local words = util.splitToWords(
        "Λαρισαῖος Λευκοθέα Λιγυαστάδης."
      )
      assert.are_same({
        "Λαρισαῖος",
        " ",
        "Λευκοθέα",
        " ",
        "Λιγυαστάδης",
        ".",
      }, words)
    end)
    it("should split Chinese words", function()
      local words =
        util.splitToWords("彩虹是通过太阳光的折射引起的。")
      assert.are_same({
        "彩",
        "虹",
        "是",
        "通",
        "过",
        "太",
        "阳",
        "光",
        "的",
        "折",
        "射",
        "引",
        "起",
        "的",
        "。",
      }, words)
    end)
    it("should split Japanese words", function()
      local words = util.splitToWords(
        "色は匂へど散りぬるを我が世誰ぞ常ならむ"
      )
      assert.are_same({
        "色",
        "は",
        "匂",
        "へ",
        "ど",
        "散",
        "り",
        "ぬ",
        "る",
        "を",
        "我",
        "が",
        "世",
        "誰",
        "ぞ",
        "常",
        "な",
        "ら",
        "む",
      }, words)
    end)
    it("should split Korean words", function()
      -- Technically splitting on spaces is correct but we treat Korean
      -- as if it were any other CJK text.
      local words = util.splitToWords(
        "대한민국의 국기는 대한민국 국기법에 따라 태극기"
      )
      assert.are_same({
        "대",
        "한",
        "민",
        "국",
        "의",
        " ",
        "국",
        "기",
        "는",
        " ",
        "대",
        "한",
        "민",
        "국",
        " ",
        "국",
        "기",
        "법",
        "에",
        " ",
        "따",
        "라",
        " ",
        "태",
        "극",
        "기",
      }, words)
    end)
    it("should split words of multilingual text", function()
      local words = util.splitToWords("BBC纪录片")
      assert.are_same({ "BBC", "纪", "录", "片" }, words)
    end)
    it("keeps ASCII runs intact inside CJK words", function()
      assert.are_same(
        { "foo", "界", "bar", "世" },
        util.splitToWords("foo界bar世")
      )
    end)
  end)

  describe("splitToChars()", function()
    it("should split text to line - unicode", function()
      local text =
        "Pójdźże, chmurność glück schließen Štěstí neštěstí. Uñas gavilán"
      local word = ""
      local table_of_words = {}
      local c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        word = word .. c
        if util.isSplittable(c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "Pójdźże, ",
        "chmurność ",
        "glück ",
        "schließen ",
        "Štěstí ",
        "neštěstí. ",
        "Uñas ",
        "gavilán",
      }, table_of_words)
    end)
    it("should split text to line - CJK Chinese", function()
      local text = "彩虹是通过太阳光的折射引起的。"
      local word = ""
      local table_of_words = {}
      local c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        word = word .. c
        if util.isSplittable(c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "彩",
        "虹",
        "是",
        "通",
        "过",
        "太",
        "阳",
        "光",
        "的",
        "折",
        "射",
        "引",
        "起",
        "的",
        "。",
      }, table_of_words)
    end)
    it("should split text to line - CJK Japanese", function()
      local text = "色は匂へど散りぬるを我が世誰ぞ常ならむ"
      local word = ""
      local table_of_words = {}
      local c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        word = word .. c
        if util.isSplittable(c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "色",
        "は",
        "匂",
        "へ",
        "ど",
        "散",
        "り",
        "ぬ",
        "る",
        "を",
        "我",
        "が",
        "世",
        "誰",
        "ぞ",
        "常",
        "な",
        "ら",
        "む",
      }, table_of_words)
    end)
    it("should split text to line - CJK Korean", function()
      local text =
        "대한민국의 국기는 대한민국 국기법에 따라 태극기"
      local word = ""
      local table_of_words = {}
      local c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        word = word .. c
        if util.isSplittable(c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "대",
        "한",
        "민",
        "국",
        "의",
        " ",
        "국",
        "기",
        "는",
        " ",
        "대",
        "한",
        "민",
        "국",
        " ",
        "국",
        "기",
        "법",
        "에",
        " ",
        "따",
        "라",
        " ",
        "태",
        "극",
        "기",
      }, table_of_words)
    end)
    it("should split text to line - mixed CJK and latin", function()
      local text =
        "This is Russian: русский язык, Chinese: 汉语, Japanese: 日本語、 Korean: 한국어。"
      local word = ""
      local table_of_words = {}
      local c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        word = word .. c
        if util.isSplittable(c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "This ",
        "is ",
        "Russian: ",
        "русский ",
        "язык, ",
        "Chinese: ",
        "汉",
        "语",
        ", ",
        "Japanese: ",
        "日",
        "本",
        "語",
        "、",
        " ",
        "Korean: ",
        "한",
        "국",
        "어",
        "。",
      }, table_of_words)
    end)
    it("should split text to line with next_c - unicode", function()
      local text =
        "Ce test : 1) est très simple ; 2 ) simple comme ( 2/2 ) > 50 % ? ok."
      local word = ""
      local table_of_words = {}
      local c, next_c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        next_c = i < #table_chars and table_chars[i + 1] or nil
        word = word .. c
        if util.isSplittable(c, next_c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "Ce ",
        "test : ",
        "1) ",
        "est ",
        "très ",
        "simple ; ",
        "2 ) ",
        "simple ",
        "comme ",
        "( ",
        "2/2 ) > ",
        "50 % ? ",
        "ok.",
      }, table_of_words)
    end)
    it("should split text to line with next_c and prev_c - unicode", function()
      local text =
        "Ce test : 1) est « très simple » ; 2 ) simple comme ( 2/2 ) > 50 % ? ok."
      local word = ""
      local table_of_words = {}
      local c, next_c, prev_c
      local table_chars = util.splitToChars(text)
      for i = 1, #table_chars do
        c = table_chars[i]
        next_c = i < #table_chars and table_chars[i + 1] or nil
        prev_c = i > 1 and table_chars[i - 1] or nil
        word = word .. c
        if util.isSplittable(c, next_c, prev_c) then
          table.insert(table_of_words, word)
          word = ""
        end
        if i == #table_chars and word ~= "" then
          table.insert(table_of_words, word)
        end
      end
      assert.are_same({
        "Ce ",
        "test : ",
        "1) ",
        "est ",
        "« très ",
        "simple » ; ",
        "2 ) ",
        "simple ",
        "comme ",
        "( 2/2 ) > 50 % ? ",
        "ok.",
      }, table_of_words)
    end)
    it("flushes trailing high surrogates and rejects invalid 5-byte sequences", function()
      assert.are_same({ "a", "\xED\xA0\x80" }, util.splitToChars("a\xED\xA0\x80"))
      assert.are_same({ "\u{10345}", "a" }, util.splitToChars("\xED\xA0\x80\xED\xBD\x85a"))
      assert.are_same({ "a", "b" }, util.splitToChars("a\xF8\x88\x80\x80\x80b"))
    end)
  end)

  it("should split file path and name", function()
    local test = function(full, path, name)
      local p, n = util.splitFilePathName(full)
      assert.are_same(p, path)
      assert.are_same(n, name)
    end
    test("/a/b/c.txt", "/a/b/", "c.txt")
    test("/a/b////c.txt", "/a/b////", "c.txt")
    test("/a/b/", "/a/b/", "")
    test("c.txt", "", "c.txt")
    test("", "", "")
    test(nil, "", "")
    test("a/b", "a/", "b")
    test("/b", "/", "b")
    assert.are_same("/a/b/", util.splitFilePathName("/a/b/c.txt"))
  end)

  it("should split file name and suffix", function()
    local test = function(full, name, suffix)
      local n, s = util.splitFileNameSuffix(full)
      assert.are_same(n, name)
      assert.are_same(s, suffix)
    end
    test("a.txt", "a", "txt")
    test("/a/b.txt", "/a/b", "txt")
    test("a", "a", "")
    test("/a/b", "/a/b", "")
    test("/a/", "/a/", "")
    test("/a/.txt", "/a/", "txt")
    test(nil, "", "")
    test("", "", "")
    assert.are_same("a", util.splitFileNameSuffix("a.txt"))
  end)

  describe("getSafeFileName()", function()
    it("should replace unsafe characters", function()
      assert.is_equal("___", util.getSafeFilename("|||"))
    end)
    it("should truncate any characters beyond the limit", function()
      assert.is_equal(
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        util.getSafeFilename(
          "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        )
      )
    end)
    it("should truncate extension beyond the limit", function()
      assert.is_equal(
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        util.getSafeFilename(
          "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        )
      )
    end)
    it("should strip HTML from the filename", function()
      assert.is_equal("lalala", util.getSafeFilename("<span>lalala</span>"))
    end)
  end)

  describe("partialMD5()", function()
    it("should calculate partial md5 hash of pdf file", function()
      assert.is_equal(
        util.partialMD5("spec/front/unit/data/tall.pdf"),
        "41cce710f34e5ec21315e19c99821415"
      )
    end)
    it("should calculate partial md5 hash of epub file", function()
      assert.is_equal(
        util.partialMD5("spec/front/unit/data/leaves.epub"),
        "59d481d168cca6267322f150c5f6a2a3"
      )
    end)
  end)

  describe("fixUtf8()", function()
    it("should replace invalid UTF-8 characters with an underscore", function()
      assert.is_equal("\127 _ _\127 ", util.fixUtf8("\127 \128 \194\127 ", "_"))
    end)

    it(
      "should replace invalid UTF-8 characters with multiple characters",
      function()
        assert.is_equal(
          "\127 __ __\127 ",
          util.fixUtf8("\127 \128 \194\127 ", "__")
        )
      end
    )

    it("should replace invalid UTF-8 characters with empty char", function()
      assert.is_equal("\127  \127 ", util.fixUtf8("\127 \128 \194\127 ", ""))
    end)

    it("should not replace valid UTF-8 � character", function()
      assert.is_equal(
        "�valid � char �",
        util.fixUtf8("�valid � char �", "__")
      )
    end)

    it("should not replace valid UTF-8 characters", function()
      assert.is_equal(
        "\99 \244\129\130\190",
        util.fixUtf8("\99 \244\129\130\190", "_")
      )
    end)

    it("should not replace valid UTF-8 characters Polish chars", function()
      assert.is_equal(
        "Pójdźże źółć",
        util.fixUtf8("Pójdźże źółć", "_")
      )
    end)

    it("should not replace valid UTF-8 characters German chars", function()
      assert.is_equal(
        "glück schließen",
        util.fixUtf8("glück schließen", "_")
      )
    end)

    it("coalesces ill-formed overlong and surrogate sequences into one replacement", function()
      assert.is_equal("?", util.fixUtf8("\xED\xA0\x80", "?"))
      assert.is_equal("a?b", util.fixUtf8("a\xC0\xAFb", "?"))
      assert.is_equal("\u{FFFD}", util.fixUtf8("\x80"))
    end)
  end)

  describe("splitToArray()", function()
    it("should split input to array", function()
      assert.are_same(
        { "100", "abc", "", "def", "ghi200" },
        util.splitToArray("100\tabc\t\tdef\tghi200\t", "\t", true)
      )
    end)

    it("should also split input to array", function()
      assert.are_same(
        { "", "bc", "bc", "bc", "bc" },
        util.splitToArray("abcabcabcabca", "a", true)
      )
    end)

    it("should split input to array without empty entities", function()
      assert.are_same(
        { "100", "abc", "def", "ghi200" },
        util.splitToArray("100  abc   def ghi200  ", " ", false)
      )
    end)
  end)

  describe("htmlToPlainTextIfHtml()", function()
    it("should guess it is not HTML and let is as is", function()
      local s = "if (i < 0 && j < 0) j = i&amp;"
      assert.is_equal(s, util.htmlToPlainTextIfHtml(s))
    end)
    it("should guess it is HTML and convert it to text", function()
      assert.is_equal(
        "Making unit tests is fun & nécéssaire",
        util.htmlToPlainTextIfHtml(
          "<div> <br> Making <b>unit&nbsp;tests</b> is <i class='notreally'>fun &amp; n&#xE9;c&#233;ssaire</i><br/> </div>"
        )
      )
    end)
    it(
      "should guess it is double encoded HTML and convert it to text",
      function()
        assert.is_equal(
          "Deux parties.\nPrologue.Désespérée, elle le tue...\nPremière partie. Sur la route & dans la nuit",
          util.htmlToPlainTextIfHtml(
            "Deux parties.&lt;br&gt;Prologue.Désespérée, elle le tue...&lt;br&gt;Première partie. Sur la route &amp;amp; dans la nuit"
          )
        )
      end
    )
  end)

  describe("isEmptyDir()", function()
    it("should return true on empty dir", function()
      assert.is_true(util.isEmptyDir(DataStorage:getDataDir() .. "/history")) -- should be empty during unit tests
    end)
    it("should return false on non-empty dir", function()
      assert.is_false(util.isEmptyDir(DataStorage:getDataDir())) -- should contain subdirectories
    end)
    it("should return nil on non-existent dir", function()
      assert.is_nil(
        util.isEmptyDir(
          "/this/is/just/some/nonsense/really/this/should/not/exist"
        )
      )
    end)
  end)

  describe("isDirContainingFiles()", function()
    it("returns false on non-existent directory", function()
      assert.is_false(
        util.isDirContainingFiles("/tmp/nonexistent_dir_for_files_xyz")
      )
    end)

    it("returns false on empty directory", function()
      local dir = "/tmp/test_dir_containing_files_empty_" .. ffiUtil.getpid()
      util.makePath(dir)
      assert.is_false(util.isDirContainingFiles(dir))
      lfs.rmdir(dir)
    end)

    it("returns false on directory with only empty subdirectories", function()
      local base_dir = "/tmp/test_dir_containing_empty_subdirs_"
        .. ffiUtil.getpid()
      local nested = base_dir .. "/sub1/sub2/sub3"
      util.makePath(nested)
      assert.is_false(util.isDirContainingFiles(base_dir))
      util.removeEmptyTree(base_dir)
    end)

    it(
      "returns true on directory containing a regular file or symlink",
      function()
        local base_dir = "/tmp/test_dir_containing_file_" .. ffiUtil.getpid()
        local nested = base_dir .. "/a/b"
        util.makePath(nested)
        local file = nested .. "/hello.txt"
        local f = assert(io.open(file, "w"))
        f:write("content")
        f:close()
        assert.is_true(util.isDirContainingFiles(base_dir))
        os.remove(file)
        util.removeEmptyTree(base_dir)

        -- Regular file at root
        util.makePath(base_dir)
        local root_file = base_dir .. "/root.txt"
        local rf = assert(io.open(root_file, "w"))
        rf:write("content")
        rf:close()
        assert.is_true(util.isDirContainingFiles(base_dir))
        os.remove(root_file)

        -- Symlink in directory
        local target = "/tmp/test_target_symlink_" .. ffiUtil.getpid()
        local tf = assert(io.open(target, "w"))
        tf:write("target")
        tf:close()
        local link = base_dir .. "/test_link"
        os.execute(string.format("ln -s %q %q", target, link))
        assert.is_true(util.isDirContainingFiles(base_dir))
        os.remove(link)
        os.remove(target)
        lfs.rmdir(base_dir)
      end
    )

    it("rethrows unexpected errors raised inside util.findFiles", function()
      local orig_findFiles = util.findFiles
      local dir = "/tmp/test_dir_findfiles_err_" .. ffiUtil.getpid()
      util.makePath(dir)
      finally(function()
        util.findFiles = orig_findFiles
        lfs.rmdir(dir)
      end)
      util.findFiles = function()
        error("unexpected error in findFiles")
      end
      assert.has_error(function()
        util.isDirContainingFiles(dir)
      end)
    end)
  end)

  describe("findFiles()", function()
    it("returns nil and does not error on non-existent dir", function()
      local count = 0
      assert.has_no_errors(function()
        util.findFiles("/nonexistent_findfiles_dir_xyz", function()
          count = count + 1
        end)
      end)
      assert.is_equal(0, count)
    end)

    it(
      "recursively finds files, ignores . and .., and never calls lfs.attributes on . or ..",
      function()
        local orig_dir = lfs.dir
        local orig_attr = lfs.attributes

        local mock_fs = {
          ["/mock/root"] = {
            entries = { ".", "..", "sub", "file1.txt" },
          },
          ["/mock/root/sub"] = {
            entries = { ".", "..", "empty_sub", "file2.txt" },
          },
          ["/mock/root/sub/empty_sub"] = {
            entries = { ".", ".." },
          },
        }

        lfs.dir = function(current)
          local node = mock_fs[current]
          if not node then
            error("directory not found: " .. tostring(current))
          end
          local idx = 0
          return function()
            idx = idx + 1
            return node.entries[idx]
          end,
            nil
        end

        local queried_attributes = {}
        lfs.attributes = function(path)
          table.insert(queried_attributes, path)
          if path == "/mock/root/sub" or path == "/mock/root/sub/empty_sub" then
            return { mode = "directory" }
          elseif
            path == "/mock/root/file1.txt"
            or path == "/mock/root/sub/file2.txt"
          then
            return { mode = "file" }
          end
          return nil
        end

        local found = {}
        local ok, err = pcall(function()
          util.findFiles("/mock/root", function(path, name, attr)
            found[name] = { path = path, mode = attr.mode }
          end)
        end)

        lfs.dir = orig_dir
        lfs.attributes = orig_attr

        assert.is_true(ok, "findFiles encountered error: " .. tostring(err))

        -- Ensure lfs.attributes was never called on '.' or '..' entries
        for _, path in ipairs(queried_attributes) do
          assert.is_falsy(
            path:match("/%.$"),
            "lfs.attributes called on '.': " .. path
          )
          assert.is_falsy(
            path:match("/%..$"),
            "lfs.attributes called on '..': " .. path
          )
        end

        -- Verify expected attribute queries took place
        assert.are_same({
          "/mock/root/sub",
          "/mock/root/sub/empty_sub",
          "/mock/root/sub/file2.txt",
          "/mock/root/file1.txt",
        }, queried_attributes)

        -- Verify callback received expected files
        assert.is_truthy(found["file1.txt"])
        assert.is_equal("file", found["file1.txt"].mode)
        assert.is_equal("/mock/root/file1.txt", found["file1.txt"].path)

        assert.is_truthy(found["file2.txt"])
        assert.is_equal("file", found["file2.txt"].mode)
        assert.is_equal("/mock/root/sub/file2.txt", found["file2.txt"].path)

        assert.is_nil(found["."])
        assert.is_nil(found[".."])
        assert.is_nil(found["sub"])
        assert.is_nil(found["empty_sub"])
      end
    )
  end)

  describe("removeEmptyTree()", function()
    it("returns true on non-existent directory", function()
      assert.is_true(
        util.removeEmptyTree("/tmp/nonexistent_dir_for_remove_empty_tree_xyz")
      )
    end)

    it(
      "removes empty directory tree bottom-up and preserves parent directory",
      function()
        local base_dir = "/tmp/test_remove_empty_tree_base_" .. ffiUtil.getpid()
        local target_dir = base_dir .. "/target"
        local nested_empty = target_dir .. "/sub1/sub2/sub3"
        finally(function()
          ffiUtil.purgeDir(base_dir)
        end)
        util.makePath(nested_empty)
        assert.is_true(util.directoryExists(nested_empty))

        local ok, err = util.removeEmptyTree(target_dir)
        assert.is_true(ok)
        assert.is_nil(err)
        assert.is_nil(lfs.attributes(target_dir, "mode"))
        -- Parent directory should remain intact
        assert.is_equal("directory", lfs.attributes(base_dir, "mode"))
      end
    )

    it(
      "does not delete non-empty directories or files and returns error",
      function()
        local base_dir = "/tmp/test_remove_non_empty_tree_" .. ffiUtil.getpid()
        local nested = base_dir .. "/a/b"
        local file = nested .. "/sample.txt"
        finally(function()
          ffiUtil.purgeDir(base_dir)
        end)
        util.makePath(nested)
        local f = assert(io.open(file, "w"))
        f:write("content")
        f:close()

        local ok, err = util.removeEmptyTree(base_dir)
        assert.is_nil(ok)
        assert.is_truthy(err)
        -- Files and directories should still exist
        assert.is_equal("file", lfs.attributes(file, "mode"))
        assert.is_equal("directory", lfs.attributes(nested, "mode"))
        assert.is_equal("directory", lfs.attributes(base_dir, "mode"))
      end
    )

    it("does not prune through a directory symlink", function()
      local pid = ffiUtil.getpid()
      local base_dir = "/tmp/test_remove_empty_tree_symlink_base_" .. pid
      local outside_dir = "/tmp/test_remove_empty_tree_symlink_outside_" .. pid
      local outside_nested = outside_dir .. "/a/b"
      local link_path = base_dir .. "/link_to_outside"
      finally(function()
        os.remove(link_path)
        ffiUtil.purgeDir(base_dir)
        ffiUtil.purgeDir(outside_dir)
      end)
      util.makePath(outside_nested)
      util.makePath(base_dir)

      os.execute(string.format("ln -s '%s' '%s'", outside_dir, link_path))
      assert.is_equal("link", lfs.symlinkattributes(link_path, "mode"))

      local ok, err = util.removeEmptyTree(base_dir)
      assert.is_nil(ok)
      assert.is_truthy(err)

      -- Outside directory structure must remain completely intact
      assert.is_equal("directory", lfs.attributes(outside_nested, "mode"))
      assert.is_equal("directory", lfs.attributes(outside_dir, "mode"))
      assert.is_equal("link", lfs.symlinkattributes(link_path, "mode"))

      -- Direct call on the symlink must also refuse to prune the target
      local link_ok, link_err = util.removeEmptyTree(link_path)
      assert.is_nil(link_ok)
      assert.is_truthy(link_err)
      assert.is_equal("directory", lfs.attributes(outside_nested, "mode"))
    end)
  end)

  describe(
    "isDirContainingFiles() + removeEmptyTree() on inaccessible dirs",
    function()
      local base

      local function cleanup()
        if base then
          os.execute("chmod -R 755 '" .. base .. "' 2>/dev/null")
          os.execute("rm -rf '" .. base .. "'")
        end
      end

      before_each(function()
        base = "/tmp/test_inaccessible_dir_sweep_" .. ffiUtil.getpid()
        cleanup()
        util.makePath(base .. "/locked_empty")
        util.makePath(base .. "/locked_with_file")
        local f = io.open(base .. "/locked_with_file/precious.lua", "w")
        f:write("return {}")
        f:close()
        util.makePath(base .. "/ordinary_empty")
        os.execute(
          "chmod 000 '"
            .. base
            .. "/locked_empty' '"
            .. base
            .. "/locked_with_file'"
        )
      end)

      after_each(cleanup)

      it("does not delete a directory it cannot read", function()
        -- Guard: root ignores permission bits, which would make this vacuous.
        if util.directoryExists(base .. "/locked_empty") then
          pending("running as root; chmod 000 does not restrict access")
          return
        end

        -- The probe cannot see into the locked directories, so it reports no files.
        -- That is a false negative, and the sweep must still be safe.
        assert.is_false(util.isDirContainingFiles(base))

        util.removeEmptyTree(base)

        -- An unreadable *empty* directory must survive. rmdir(2) authorises against
        -- the parent's write bit, not the target's own mode, so it would otherwise
        -- be removable -- this is what the early return in removeEmptyTree protects.
        assert.is_not_nil(lfs.attributes(base .. "/locked_empty", "mode"))

        -- An unreadable directory holding a file must survive, with its contents.
        assert.is_not_nil(lfs.attributes(base .. "/locked_with_file", "mode"))

        -- The root must survive, since it is not empty.
        assert.is_not_nil(lfs.attributes(base, "mode"))

        -- ...and the sweep did run: an ordinary empty sibling was pruned.
        assert.is_nil(lfs.attributes(base .. "/ordinary_empty", "mode"))
      end)

      it("preserves files inside an unreadable directory", function()
        if util.directoryExists(base .. "/locked_empty") then
          pending("running as root; chmod 000 does not restrict access")
          return
        end

        util.removeEmptyTree(base)

        os.execute("chmod 755 '" .. base .. "/locked_with_file'")
        assert.is_not_nil(
          lfs.attributes(base .. "/locked_with_file/precious.lua", "mode")
        )
      end)

      it("reports failure rather than claiming success", function()
        if util.directoryExists(base .. "/locked_empty") then
          pending("running as root; chmod 000 does not restrict access")
          return
        end

        local ok, err = util.removeEmptyTree(base)
        assert.is_nil(ok)
        assert.is_not_nil(err)
      end)
    end
  )

  describe("getFriendlySize()", function()
    describe("should convert bytes to friendly size as string", function()
      it("to 100.0 GB", function()
        assert.is_equal(
          "100.0 GB",
          util.getFriendlySize(100 * 1000 * 1000 * 1000)
        )
      end)
      it("to 1.0 GB", function()
        assert.is_equal("1.0 GB", util.getFriendlySize(1000 * 1000 * 1000 + 1))
      end)
      it("to 1.0 MB", function()
        assert.is_equal("1.0 MB", util.getFriendlySize(1000 * 1000 + 1))
      end)
      it("to 1.0 kB", function()
        assert.is_equal("1.0 kB", util.getFriendlySize(1000 + 1))
      end)
      it("to B", function()
        assert.is_equal("10 B", util.getFriendlySize(10))
      end)
      it("to 100.0 GB with minimum field width alignment", function()
        assert.is_equal(
          " 100.0 GB",
          util.getFriendlySize(100 * 1000 * 1000 * 1000, true)
        )
      end)
      it("to 1.0 GB with minimum field width alignment", function()
        assert.is_equal(
          "   1.0 GB",
          util.getFriendlySize(1000 * 1000 * 1000 + 1, true)
        )
      end)
      it("to 1.0 MB with minimum field width alignment", function()
        assert.is_equal(
          "   1.0 MB",
          util.getFriendlySize(1000 * 1000 + 1, true)
        )
      end)
      it("to 1.0 kB with minimum field width alignment", function()
        assert.is_equal("   1.0 kB", util.getFriendlySize(1000 + 1, true))
      end)
      it("to B with minimum field width alignment", function()
        assert.is_equal("    10 B", util.getFriendlySize(10, true))
      end)
    end)
    it("should return nil when input is nil or false", function()
      assert.is_nil(util.getFriendlySize(nil))
      assert.is_nil(util.getFriendlySize(false))
    end)
    it("should return nil when input is not a number", function()
      assert.is_nil(util.getFriendlySize("a string"))
    end)
  end)

  describe("urlEncode() and urlDecode", function()
    it("should encode string", function()
      assert.is_equal(
        "Secret_Password123",
        util.urlEncode("Secret_Password123")
      )
      assert.is_equal(
        "Secret%20Password123",
        util.urlEncode("Secret Password123")
      )
      assert.is_equal(
        "S*cret%3DP%40%24%24word*!%23%3F",
        util.urlEncode("S*cret=P@$$word*!#?")
      )
      assert.is_equal(
        "~%5E-_%5C%25!*'()%3B%3A%40%26%3D%2B%24%2C%2F%3F%23%5B%5D",
        util.urlEncode("~^-_\\%!*'();:@&=+$,/?#[]")
      )
    end)
    it("should decode string", function()
      assert.is_equal(
        "Secret_Password123",
        util.urlDecode("Secret_Password123")
      )
      assert.is_equal(
        "Secret Password123",
        util.urlDecode("Secret%20Password123")
      )
      assert.is_equal(
        "S*cret=P@$$word*!#?",
        util.urlDecode("S*cret%3DP%40%24%24word*!%23%3F")
      )
      assert.is_equal(
        "~^-_\\%!*'();:@&=+$,/?#[]",
        util.urlDecode(
          "~%5E-_%5C%25!*'()%3B%3A%40%26%3D%2B%24%2C%2F%3F%23%5B%5D"
        )
      )
    end)
    it("should encode and back decode string", function()
      assert.is_equal(
        "Secret_Password123",
        util.urlDecode(util.urlEncode("Secret_Password123"))
      )
      assert.is_equal(
        "Secret Password123",
        util.urlDecode(util.urlEncode("Secret Password123"))
      )
      assert.is_equal(
        "S*cret=P@$$word*!#?",
        util.urlDecode(util.urlEncode("S*cret=P@$$word*!#?"))
      )
      assert.is_equal(
        "~^-_%!*'();:@&=+$,/?#[]",
        util.urlDecode(util.urlEncode("~^-_%!*'();:@&=+$,/?#[]"))
      )
    end)
  end)

  describe("arrayIsEmpty()", function()
    it("should return true when input is nil", function()
      assert.is_true(util.arrayIsEmpty(nil))
    end)
    it("should return true when array is empty", function()
      assert.is_true(util.arrayIsEmpty({}))
    end)
    it("should return false when array has elements", function()
      assert.is_false(util.arrayIsEmpty({ 1, 2, 3 }))
    end)
  end)

  describe("utf8Reverse()", function()
    it("should reverse ASCII and UTF-8 strings correctly", function()
      assert.is_equal("olleh", util.utf8Reverse("hello"))
      assert.is_equal("界世好你", util.utf8Reverse("你好世界"))
      assert.is_equal("🚀界\0a", util.utf8Reverse("a\0界🚀"))
    end)
  end)

  describe("unicodeCodepointToUtf8() and CJK predicates", function()
    it("replaces negative, surrogate, and out-of-range codepoints with U+FFFD", function()
      assert.are.equal("\xEF\xBF\xBD", util.unicodeCodepointToUtf8(-1))
      assert.are.equal("\xEF\xBF\xBD", util.unicodeCodepointToUtf8(0xD800))
      assert.are.equal("\xEF\xBF\xBD", util.unicodeCodepointToUtf8(0x110000))
      assert.are.equal("🚀", util.unicodeCodepointToUtf8(0x1F680))
    end)

    it("detects CJK codepoints while rejecting overlong UTF-8 sequences", function()
      assert.is_true(util.isCJKChar("界"))
      assert.is_false(util.isCJKChar("\xF0\x81\x84\x80"))
      assert.is_true(util.hasCJKChar("a\0界"))
      assert.is_false(util.hasCJKChar("abc\xC0\xAF"))
    end)
  end)

  describe("arrayReverse()", function()
    it("should reverse array in-place", function()
      local arr = { 1, 2, 3, 4, 5 }
      util.arrayReverse(arr)
      assert.are_same({ 5, 4, 3, 2, 1 }, arr)
    end)
  end)

  describe("arrayDfSearch()", function()
    it("should find nested elements using depth-first search", function()
      local nested = { { "target" } }
      local found, depth = util.arrayDfSearch(nested, "target")
      assert.is_true(found)
      assert.is_equal(3, depth)

      local not_found = util.arrayDfSearch(nested, "missing")
      assert.is_false(not_found)
    end)
  end)

  describe("ltrim() and rtrim()", function()
    it("should trim whitespace from ends", function()
      assert.is_equal("hello", util.ltrim("   hello"))
      assert.is_equal("hello", util.rtrim("hello   "))
    end)
  end)

  describe("getFormattedSize()", function()
    it("should format bytes into human readable string", function()
      assert.is_equal("500", util.getFormattedSize(500))
      assert.is_equal("1,024", util.getFormattedSize(1024))
      assert.is_equal("1,048,576", util.getFormattedSize(1024 * 1024))
    end)
  end)

  describe("functionFingerprint()", function()
    it("should raise error for non-functions", function()
      assert.has_error(function()
        util.functionFingerprint("hello")
      end)
      assert.has_error(function()
        util.functionFingerprint(123)
      end)
      assert.has_error(function()
        util.functionFingerprint(nil)
      end)
    end)

    it(
      "should distinguish functions with different bytecode implementations",
      function()
        local f1 = function()
          return 1
        end
        local f2 = function()
          return 2
        end
        assert.is_not_equal(
          util.functionFingerprint(f1),
          util.functionFingerprint(f2)
        )
      end
    )

    it(
      "should generate identical fingerprints for closures capturing identical upvalues",
      function()
        local function makeClosure(x, y)
          return function()
            return x + y
          end
        end
        local c1 = makeClosure(10, 20)
        local c2 = makeClosure(10, 20)
        assert.is_equal(
          util.functionFingerprint(c1),
          util.functionFingerprint(c2)
        )
      end
    )

    it("should distinguish closures capturing different upvalues", function()
      local function makeClosure(doc)
        return function()
          return doc
        end
      end
      local c1 = makeClosure("book1.epub")
      local c2 = makeClosure("book2.epub")
      assert.is_not_equal(
        util.functionFingerprint(c1),
        util.functionFingerprint(c2)
      )
    end)

    it("should handle closures capturing tables with name property", function()
      local obj1 = { name = "PluginA", id = 1 }
      local obj2 = { name = "PluginB", id = 2 }

      local function makeAction(target)
        return function()
          return target.name
        end
      end

      local a1 = makeAction(obj1)
      local a2 = makeAction(obj2)
      assert.is_not_equal(
        util.functionFingerprint(a1),
        util.functionFingerprint(a2)
      )
    end)

    it("should handle nested closures recursively", function()
      local function makeCurried(a)
        return function(b)
          return function()
            return a + b
          end
        end
      end

      local nested1 = makeCurried(1)(2)
      local nested2 = makeCurried(1)(2)
      local nested3 = makeCurried(1)(3)

      assert.is_equal(
        util.functionFingerprint(nested1),
        util.functionFingerprint(nested2)
      )
      assert.is_not_equal(
        util.functionFingerprint(nested1),
        util.functionFingerprint(nested3)
      )
    end)

    it(
      "should handle self-referencing recursive closure via visited cycle guard",
      function()
        local f
        f = function()
          return f
        end
        local fp = util.functionFingerprint(f)
        assert.is_string(fp)
        assert.is_equal(32, #fp)
      end
    )

    it(
      "should fallback to cfunc when string.dump fails on C functions and captured C function upvalues",
      function()
        -- Direct C function
        local fp_cfunc = util.functionFingerprint(math.sin)
        assert.is_string(fp_cfunc)
        assert.is_equal(32, #fp_cfunc)

        -- Lua closure capturing a C function upvalue
        local sin = math.sin
        local f_capture = function(x)
          return sin(x)
        end
        local fp_closure = util.functionFingerprint(f_capture)
        assert.is_string(fp_closure)
        assert.is_equal(32, #fp_closure)

        -- Distinguish different C functions
        assert.is_not_equal(
          util.functionFingerprint(math.sin),
          util.functionFingerprint(math.cos)
        )
      end
    )
  end)

  describe("isDirRW()", function()
    it("returns false on nil or empty path", function()
      assert.is_false(util.isDirRW(nil))
      assert.is_false(util.isDirRW(""))
    end)

    it("returns false for non-existent path without create", function()
      assert.is_false(util.isDirRW("/nonexistent_dir_rw_xyz_123"))
    end)

    it("returns true for existing writable directory like /tmp", function()
      assert.is_true(util.isDirRW("/tmp"))
    end)

    it("creates and verifies new directory when create is true", function()
      local test_dir = "/tmp/koreader_test_isdirrw_" .. ffiUtil.getpid()
      finally(function()
        lfs.rmdir(test_dir)
      end)
      assert.is_true(util.isDirRW(test_dir, true))
    end)

    it("returns false if path exists as a regular file", function()
      local test_file = "/tmp/koreader_test_isdirrw_file_" .. ffiUtil.getpid()
      finally(function()
        os.remove(test_file)
      end)
      local f = assert(io.open(test_file, "w"))
      f:write("test")
      f:close()
      assert.is_false(util.isDirRW(test_file))
      assert.is_false(util.isDirRW(test_file, true))
    end)

    it("handles trailing slashes and ensures no probe files remain", function()
      local test_dir = "/tmp/koreader_test_trailing_" .. ffiUtil.getpid()
      finally(function()
        ffiUtil.purgeDir(test_dir)
      end)
      lfs.mkdir(test_dir)
      assert.is_true(util.isDirRW(test_dir .. "///"))
      for file in lfs.dir(test_dir) do
        assert.is_not_match("^%.rw_probe_", file)
      end
    end)

    it("returns false for a read-only directory", function()
      local test_dir = "/tmp/koreader_test_isdirrw_ro_" .. ffiUtil.getpid()
      finally(function()
        os.execute("chmod 755 " .. test_dir .. " 2>/dev/null")
        lfs.rmdir(test_dir)
      end)
      os.execute("mkdir -p " .. test_dir .. " && chmod 555 " .. test_dir)
      assert.is_false(util.isDirRW(test_dir))
    end)

    it("returns false for directories without write permission", function()
      local ro_dir = "/tmp/koreader_test_ro_" .. ffiUtil.getpid()
      finally(function()
        os.execute("chmod 0700 " .. ro_dir .. " 2>/dev/null")
        lfs.rmdir(ro_dir)
      end)
      lfs.mkdir(ro_dir)
      os.execute("chmod 0500 " .. ro_dir)
      assert.is_false(util.isDirRW(ro_dir))
    end)

    it("returns false when directory creation fails", function()
      assert.is_false(util.isDirRW("/proc/koreader_impossible_dir", true))
    end)
  end)

  describe("isFileRW()", function()
    local test_file

    before_each(function()
      test_file = "/tmp/koreader_test_isfilerw_" .. ffiUtil.getpid()
      os.execute("chmod 644 " .. test_file .. " 2>/dev/null")
      os.remove(test_file)
    end)

    after_each(function()
      os.execute("chmod 644 " .. test_file .. " 2>/dev/null")
      os.remove(test_file)
    end)

    it("returns false on nil, empty path, or path ending with slash", function()
      assert.is_false(util.isFileRW(nil))
      assert.is_false(util.isFileRW(""))
      assert.is_false(util.isFileRW("/tmp/"))
    end)

    it("returns false for a directory", function()
      assert.is_false(util.isFileRW("/tmp"))
      assert.is_false(util.isFileRW("/tmp", true))
    end)

    it("returns false for non-existent path without create", function()
      assert.is_false(util.isFileRW(test_file))
    end)

    it("returns true for an existing readable and writable file", function()
      local f = io.open(test_file, "w")
      assert.is_not_nil(f)
      f:write("hello world")
      f:close()

      assert.is_true(util.isFileRW(test_file))

      -- verify content is intact and not truncated
      f = io.open(test_file, "r")
      assert.is_not_nil(f)
      local content = f:read("*all")
      f:close()
      assert.are.equal("hello world", content)
    end)

    it("returns false for an existing read-only file", function()
      local f = io.open(test_file, "w")
      assert.is_not_nil(f)
      f:write("readonly content")
      f:close()

      os.execute("chmod 444 " .. test_file)

      assert.is_false(util.isFileRW(test_file))
      assert.is_false(util.isFileRW(test_file, true))
    end)

    it("creates and verifies new file when create is true", function()
      assert.is_true(util.isFileRW(test_file, true))
      assert.is_true(util.fileExists(test_file))
    end)
  end)

  describe("fileExists()", function()
    local test_file

    before_each(function()
      test_file = "/tmp/koreader_test_file_" .. ffiUtil.getpid()
      local f = assert(io.open(test_file, "w"))
      f:write("test")
      f:close()
    end)

    after_each(function()
      os.execute("chmod 644 " .. test_file .. " 2>/dev/null")
      os.remove(test_file)
    end)

    it("returns true for an existing readable file", function()
      assert.is_true(util.fileExists(test_file))
    end)

    it("returns false for a non-existent path", function()
      assert.is_false(util.fileExists(test_file .. "_non_existent"))
    end)

    it("returns false for a directory", function()
      assert.is_false(util.fileExists("/tmp"))
    end)

    it("returns false for an unreadable file", function()
      os.execute("chmod 000 " .. test_file)
      assert.is_false(util.fileExists(test_file))
    end)
  end)

  describe("pathNotExistsOrIs()", function()
    local test_file
    local test_dir

    before_each(function()
      local pid = ffiUtil.getpid()
      test_file = "/tmp/koreader_test_pathnotexists_" .. pid
      test_dir = "/tmp/koreader_test_pathnotexists_dir_" .. pid
      local f = assert(io.open(test_file, "w"))
      f:write("test")
      f:close()
      os.execute("mkdir -p " .. test_dir)
    end)

    after_each(function()
      os.remove(test_file)
      lfs.rmdir(test_dir)
    end)

    it("returns false for invalid inputs", function()
      assert.is_false(util.pathNotExistsOrIs(nil, "file"))
      assert.is_false(util.pathNotExistsOrIs("", "file"))
      assert.is_false(util.pathNotExistsOrIs(test_file, nil))
      assert.is_false(util.pathNotExistsOrIs(test_file, ""))
    end)

    it("returns true for non-existent paths", function()
      assert.is_true(
        util.pathNotExistsOrIs("/nonexistent_path_xyz_123", "file")
      )
      assert.is_true(
        util.pathNotExistsOrIs("/nonexistent_path_xyz_123", "directory")
      )
    end)

    it("returns true when mode matches existing path", function()
      assert.is_true(util.pathNotExistsOrIs(test_file, "file"))
      assert.is_true(util.pathNotExistsOrIs(test_dir, "directory"))
    end)

    it("returns false when mode does not match existing path", function()
      assert.is_false(util.pathNotExistsOrIs(test_file, "directory"))
      assert.is_false(util.pathNotExistsOrIs(test_dir, "file"))
    end)
  end)

  describe("directoryExists()", function()
    local test_dir
    local test_file

    before_each(function()
      local pid = ffiUtil.getpid()
      test_dir = "/tmp/koreader_test_direxists_" .. pid
      test_file = "/tmp/koreader_test_direxists_file_" .. pid
      os.execute("mkdir -p " .. test_dir)
      local f = assert(io.open(test_file, "w"))
      f:write("file")
      f:close()
    end)

    after_each(function()
      os.execute("chmod 755 " .. test_dir .. " 2>/dev/null")
      lfs.rmdir(test_dir)
      os.remove(test_file)
    end)

    it("returns false for nil, empty, or non-existent path", function()
      assert.is_false(util.directoryExists(nil))
      assert.is_false(util.directoryExists(""))
      assert.is_false(util.directoryExists("/nonexistent_dir_xyz_123"))
    end)

    it("returns true for an existing readable directory", function()
      assert.is_true(util.directoryExists(test_dir))
      assert.is_true(util.directoryExists("/tmp"))
    end)

    it("returns false for a regular file", function()
      assert.is_false(util.directoryExists(test_file))
    end)

    it("returns false for an unreadable directory", function()
      os.execute("chmod 000 " .. test_dir)
      assert.is_false(util.directoryExists(test_dir))
    end)

    it("returns false for a directory without execute permission", function()
      os.execute("chmod 444 " .. test_dir)
      assert.is_false(util.directoryExists(test_dir))
    end)
  end)

  describe("makePath() with existing files", function()
    it("returns error if path exists as a regular file", function()
      local test_file = "/tmp/koreader_test_makepath_file_" .. ffiUtil.getpid()
      finally(function()
        os.remove(test_file)
      end)
      local f = assert(io.open(test_file, "w"))
      f:write("test")
      f:close()
      local ok, err = util.makePath(test_file)
      assert.is_nil(ok)
      assert.is_truthy(err)
    end)
  end)

  describe("writeToFile() with directory targets", function()
    it("returns false if path exists as a directory", function()
      local ok, err = util.writeToFile("some content", "/tmp")
      assert.is_false(ok)
      assert.is_truthy(err)
    end)

    it(
      "cleans up .new and keeps original file when file:write fails",
      function()
        local test_file = "/tmp/test_write_to_file_write_fail_"
          .. ffiUtil.getpid()
          .. ".txt"
        local new_file = test_file .. ".new"
        local orig_io_open = io.open
        finally(function()
          io.open = orig_io_open
          os.remove(new_file)
          os.remove(test_file)
        end)
        os.remove(test_file)
        os.remove(new_file)
        local f = assert(orig_io_open(test_file, "w"))
        f:write("original content")
        f:close()

        io.open = function(path, mode)
          if path == new_file then
            local real_file = orig_io_open(path, mode)
            return {
              write = function()
                return nil, "disk full"
              end,
              close = function()
                if real_file then
                  real_file:close()
                end
                return true
              end,
            }
          end
          return orig_io_open(path, mode)
        end
        local ok, err = util.writeToFile("new content", test_file)
        io.open = orig_io_open

        assert.is_false(ok)
        assert.same("disk full", err)
        assert.is_nil(lfs.attributes(new_file))
        local content = util.readFromFile(test_file)
        assert.same("original content", content)
      end
    )

    it(
      "cleans up .new and keeps original file when fsyncOpenedFile fails",
      function()
        local test_file = "/tmp/test_write_to_file_sync_fail_"
          .. ffiUtil.getpid()
          .. ".txt"
        local new_file = test_file .. ".new"
        local orig_fsync = ffiUtil.fsyncOpenedFile
        finally(function()
          ffiUtil.fsyncOpenedFile = orig_fsync
          os.remove(new_file)
          os.remove(test_file)
        end)
        os.remove(test_file)
        os.remove(new_file)
        local f = assert(io.open(test_file, "w"))
        f:write("original content")
        f:close()

        ffiUtil.fsyncOpenedFile = function()
          return false, "sync error"
        end
        local ok, err = util.writeToFile("new content", test_file)
        ffiUtil.fsyncOpenedFile = orig_fsync

        assert.is_false(ok)
        assert.same("sync error", err)
        assert.is_nil(lfs.attributes(new_file))
        local content = util.readFromFile(test_file)
        assert.same("original content", content)
      end
    )

    it(
      "cleans up .new and keeps original file when file:close fails",
      function()
        local test_file = "/tmp/test_write_to_file_close_fail_"
          .. ffiUtil.getpid()
          .. ".txt"
        local new_file = test_file .. ".new"
        local orig_fsync = ffiUtil.fsyncOpenedFile
        local orig_io_open = io.open
        finally(function()
          io.open = orig_io_open
          ffiUtil.fsyncOpenedFile = orig_fsync
          os.remove(new_file)
          os.remove(test_file)
        end)
        os.remove(test_file)
        os.remove(new_file)
        local f = assert(orig_io_open(test_file, "w"))
        f:write("original content")
        f:close()

        ffiUtil.fsyncOpenedFile = function()
          return true
        end
        io.open = function(path, mode)
          if path == new_file then
            local real_file = orig_io_open(path, mode)
            return {
              write = function(self, d)
                return real_file:write(d)
              end,
              close = function()
                if real_file then
                  real_file:close()
                end
                return nil, "close error"
              end,
            }
          end
          return orig_io_open(path, mode)
        end
        local ok, err = util.writeToFile("new content", test_file)
        io.open = orig_io_open
        ffiUtil.fsyncOpenedFile = orig_fsync

        assert.is_false(ok)
        assert.same("close error", err)
        assert.is_nil(lfs.attributes(new_file))
        local content = util.readFromFile(test_file)
        assert.same("original content", content)
      end
    )

    it("cleans up .new and keeps original file when os.rename fails", function()
      local test_file = "/tmp/test_write_to_file_rename_fail_"
        .. ffiUtil.getpid()
        .. ".txt"
      local new_file = test_file .. ".new"
      local orig_rename = os.rename
      finally(function()
        os.rename = orig_rename
        os.remove(new_file)
        os.remove(test_file)
      end)
      os.remove(test_file)
      os.remove(new_file)
      local f = assert(io.open(test_file, "w"))
      f:write("original content")
      f:close()

      os.rename = function(from, to)
        if from == new_file then
          return nil, "rename error"
        end
        return orig_rename(from, to)
      end
      local ok, err = util.writeToFile("new content", test_file)
      os.rename = orig_rename

      assert.is_false(ok)
      assert.same("rename error", err)
      assert.is_nil(lfs.attributes(new_file))
      local content = util.readFromFile(test_file)
      assert.same("original content", content)
    end)
  end)

  describe("lfs.dir() contract", function()
    it("returns (iter, dir_obj) on existing directory", function()
      local lfs = require("libs/libkoreader-lfs")
      local iter, dir_obj, err = lfs.dir(".")
      assert.is_not_nil(iter)
      assert.is_equal("function", type(iter))
      assert.is_not_nil(dir_obj)
      assert.is_nil(err)
    end)

    it(
      "returns (nil, nil, err) on non-existent directory without throwing",
      function()
        local lfs = require("libs/libkoreader-lfs")
        local iter, dir_obj, err =
          lfs.dir("/nonexistent/directory/path/here/12345")
        assert.is_nil(iter)
        assert.is_nil(dir_obj)
        assert.is_not_nil(err)
        assert.is_equal("string", type(err))
      end
    )

    it("raises an error when path is not a string", function()
      local lfs = require("libs/libkoreader-lfs")
      assert.has_error(function()
        lfs.dir(nil)
      end)
    end)
  end)

  describe("getFilesystemType()", function()
    local orig_io_open

    setup(function()
      orig_io_open = io.open
    end)

    teardown(function()
      io.open = orig_io_open
    end)

    it("does not match mount points as substrings in filenames", function()
      local mock_mounts = {
        "/dev/root / ext4 rw,relatime 0 0",
        "/dev/sda1 /boot vfat rw,relatime 0 0",
      }

      io.open = function(path, mode)
        if path == "/proc/mounts" then
          local idx = 0
          return {
            lines = function()
              return function()
                idx = idx + 1
                return mock_mounts[idx]
              end
            end,
            close = function() end,
          }
        end
        return orig_io_open(path, mode)
      end

      -- /tmp/boot.img is under root (/), not /boot
      local fs = util.getFilesystemType("/tmp/boot.img")
      assert.are.equal("ext4", fs)
    end)

    it(
      "does not treat dashes in mount points as Lua pattern quantifiers",
      function()
        local mock_mounts = {
          "/dev/root / ext4 rw,relatime 0 0",
          "/dev/sda2 /mnt/sd-card f2fs rw,relatime 0 0",
        }

        io.open = function(path, mode)
          if path == "/proc/mounts" then
            local idx = 0
            return {
              lines = function()
                return function()
                  idx = idx + 1
                  return mock_mounts[idx]
                end
              end,
              close = function() end,
            }
          end
          return orig_io_open(path, mode)
        end

        -- /mnt/scard should not match /mnt/sd-card
        local fs = util.getFilesystemType("/mnt/scard/file.txt")
        assert.are.equal("ext4", fs)
      end
    )
  end)

  describe("prettifyCSS()", function()
    it(
      "preserves multi-argument functional pseudo-classes on a single line",
      function()
        local css = ":is(td, th) { color: red; }"
        local prettified = util.prettifyCSS(css)
        assert.is_true(prettified:find(":is(td, th)", 1, true) ~= nil)
      end
    )
  end)

  describe("runInSubProcess and subprocess output capture", function()
    it("captures subprocess stdout and stderr in util.subprocesses", function()
      local pid = ffiUtil.runInSubProcess(function()
        io.stdout:write("hello from stdout\n")
        io.stderr:write("hello from stderr\n")
      end)
      assert.is_number(pid)
      local entry = ffiUtil.subprocesses[pid]
      assert.is_not_nil(entry)
      assert.is_string(entry.cmd)
      assert.is_number(entry.start_time)
      local saved_fd = entry.fd

      local done = ffiUtil.isSubProcessDone(pid, true)
      assert.is_true(done)
      assert.are.equal("hello from stdout\nhello from stderr\n", entry.output)
      assert.is_nil(ffiUtil.subprocesses[pid])

      local C = require("ffi").C
      local ret = C.fcntl(saved_fd, 1) -- F_GETFD
      assert.are.equal(-1, ret)
      assert.are.equal(9, require("ffi").errno()) -- EBADF
    end)

    it("uses custom label_func when provided", function()
      local dummy_func = function() end
      local info = debug.getinfo(dummy_func, "S")
      local expected_cmd = info.short_src .. ":" .. info.linedefined

      local pid = ffiUtil.runInSubProcess(function()
        io.stdout:write("test cmd\n")
      end, false, dummy_func)
      assert.is_number(pid)
      local entry = ffiUtil.subprocesses[pid]
      assert.is_not_nil(entry)
      assert.are.equal(expected_cmd, entry.cmd)
      ffiUtil.isSubProcessDone(pid, true)
    end)

    it("resets subprocesses table in child process", function()
      local pipe_fds = require("ffi").new("int[2]")
      local C = require("ffi").C
      assert.are.equal(0, C.pipe(pipe_fds))
      local rfd, wfd = pipe_fds[0], pipe_fds[1]

      local pid = ffiUtil.runInSubProcess(function()
        local count = 0
        for _ in pairs(ffiUtil.subprocesses) do
          count = count + 1
        end
        local msg = count == 0 and "EMPTY" or "NOT_EMPTY"
        C.write(wfd, msg, #msg)
        C.close(wfd)
      end)
      C.close(wfd)

      local buf = require("ffi").new("char[?]", 16)
      local n = tonumber(C.read(rfd, buf, 16))
      C.close(rfd)
      ffiUtil.isSubProcessDone(pid, true)
      assert.are.equal("EMPTY", require("ffi").string(buf, n))
    end)

    it("accumulates output incrementally across non-blocking polls", function()
      local sync_fds = require("ffi").new("int[2]")
      local ack_fds = require("ffi").new("int[2]")
      local C = require("ffi").C
      assert.are.equal(0, C.pipe(sync_fds))
      assert.are.equal(0, C.pipe(ack_fds))
      local sync_r, sync_w = sync_fds[0], sync_fds[1]
      local ack_r, ack_w = ack_fds[0], ack_fds[1]

      local pid = ffiUtil.runInSubProcess(function()
        C.close(sync_r)
        C.close(ack_w)
        local ch = require("ffi").new("char[1]")

        io.stdout:write("chunk 1\n")
        io.stdout:flush()
        C.write(sync_w, "1", 1)
        C.read(ack_r, ch, 1)

        io.stdout:write("chunk 2\n")
        io.stdout:flush()
        C.write(sync_w, "2", 1)
        C.read(ack_r, ch, 1)

        C.close(sync_w)
        C.close(ack_r)
      end)
      C.close(sync_w)
      C.close(ack_r)

      local ch = require("ffi").new("char[1]")
      -- Wait for chunk 1
      assert.are.equal(1, tonumber(C.read(sync_r, ch, 1)))
      local done1 = ffiUtil.isSubProcessDone(pid, false)
      assert.is_false(done1)
      local entry = ffiUtil.subprocesses[pid]
      assert.is_not_nil(entry)
      assert.are.equal("chunk 1\n", entry.output)
      C.write(ack_w, "a", 1)

      -- Wait for chunk 2
      assert.are.equal(1, tonumber(C.read(sync_r, ch, 1)))
      local done2 = ffiUtil.isSubProcessDone(pid, false)
      assert.is_false(done2)
      assert.are.equal("chunk 1\nchunk 2\n", entry.output)
      C.write(ack_w, "b", 1)

      -- Reap
      local done3 = ffiUtil.isSubProcessDone(pid, true)
      assert.is_true(done3)
      assert.are.equal("chunk 1\nchunk 2\n", entry.output)
      assert.is_nil(ffiUtil.subprocesses[pid])

      C.close(sync_r)
      C.close(ack_w)
    end)

    it("closes pipe fd on normal reap and upon termination", function()
      local sync_fds = require("ffi").new("int[2]")
      local C = require("ffi").C
      assert.are.equal(0, C.pipe(sync_fds))
      local sync_r, sync_w = sync_fds[0], sync_fds[1]

      local pid = ffiUtil.runInSubProcess(function()
        C.close(sync_r)
        C.write(sync_w, "1", 1)
        C.close(sync_w)
        while true do
          ffiUtil.usleep(50000)
        end
      end)
      C.close(sync_w)

      local ch = require("ffi").new("char[1]")
      assert.are.equal(1, tonumber(C.read(sync_r, ch, 1)))
      C.close(sync_r)

      assert.is_number(pid)
      local entry = ffiUtil.subprocesses[pid]
      assert.is_not_nil(entry)
      local saved_fd = entry.fd

      ffiUtil.terminateSubProcess(pid)
      local done = ffiUtil.isSubProcessDone(pid, true)
      assert.is_true(done)
      assert.is_nil(ffiUtil.subprocesses[pid])

      local ret = C.fcntl(saved_fd, 1)
      assert.are.equal(-1, ret)
      assert.are.equal(9, require("ffi").errno())
    end)

    it(
      "terminates and reaps a subprocess immediately after fork without racing setpgid",
      function()
        local time = require("ui/time")
        local start = time.monotonic()
        for _ = 1, 3 do
          local pid = ffiUtil.runInSubProcess(function()
            ffiUtil.sleep(3)
          end)
          assert.is_number(pid)
          ffiUtil.terminateSubProcess(pid)
          assert.is_true(ffiUtil.isSubProcessDone(pid, true))
          assert.is_nil(ffiUtil.subprocesses[pid])
        end
        assert.is_true(time.to_s(time.since(start)) < 1)
      end
    )

    it("caps captured output to 64 KiB", function()
      local pid = ffiUtil.runInSubProcess(function()
        local chunk = string.rep("x", 1024) .. "\n"
        for _ = 1, 80 do
          io.stdout:write(chunk)
        end
      end)
      assert.is_number(pid)
      local entry = ffiUtil.subprocesses[pid]
      assert.is_not_nil(entry)
      ffiUtil.isSubProcessDone(pid, true)
      assert.are.equal(65536, #entry.output)
      assert.is_nil(ffiUtil.subprocesses[pid])
    end)

    it(
      "forwards complete lines to parent stdout and flushes partial line on completion",
      function()
        local file_mt = debug.getmetatable(io.stdout).__index
        local orig_write = file_mt.write
        local forwarded = {}
        finally(function()
          file_mt.write = orig_write
        end)
        file_mt.write = function(self, data, ...)
          if self == io.stdout and type(data) == "string" then
            table.insert(forwarded, data)
          end
          return orig_write(self, data, ...)
        end

        local sync_fds = require("ffi").new("int[2]")
        local ack_fds = require("ffi").new("int[2]")
        local C = require("ffi").C
        assert.are.equal(0, C.pipe(sync_fds))
        assert.are.equal(0, C.pipe(ack_fds))
        local sync_r, sync_w = sync_fds[0], sync_fds[1]
        local ack_r, ack_w = ack_fds[0], ack_fds[1]

        local pid = ffiUtil.runInSubProcess(function()
          C.close(sync_r)
          C.close(ack_w)
          local ch = require("ffi").new("char[1]")

          io.stdout:write("line 1\n")
          io.stdout:flush()
          C.write(sync_w, "1", 1)
          C.read(ack_r, ch, 1)

          io.stdout:write("line 2\npartial line")
          io.stdout:flush()
          C.write(sync_w, "2", 1)
          C.read(ack_r, ch, 1)

          C.close(sync_w)
          C.close(ack_r)
        end)
        C.close(sync_w)
        C.close(ack_r)

        local ch = require("ffi").new("char[1]")
        -- Line 1 forwarded while child runs
        assert.are.equal(1, tonumber(C.read(sync_r, ch, 1)))
        ffiUtil.isSubProcessDone(pid, false)
        local combined_mid = table.concat(forwarded, "")
        assert.is_truthy(combined_mid:find("line 1\n", 1, true))
        assert.is_falsy(combined_mid:find("line 2\n", 1, true))
        C.write(ack_w, "a", 1)

        -- Line 2 forwarded, partial buffered
        assert.are.equal(1, tonumber(C.read(sync_r, ch, 1)))
        ffiUtil.isSubProcessDone(pid, false)
        local combined_mid2 = table.concat(forwarded, "")
        assert.is_truthy(combined_mid2:find("line 2\n", 1, true))
        assert.is_falsy(combined_mid2:find("partial line", 1, true))
        C.write(ack_w, "b", 1)

        -- On reap, partial line is flushed with newline
        ffiUtil.isSubProcessDone(pid, true)
        local combined = table.concat(forwarded, "")
        assert.is_truthy(combined:find("partial line\n", 1, true))

        C.close(sync_r)
        C.close(ack_w)
      end
    )
  end)

  describe("ffi/util basename()", function()
    local ffiUtil
    setup(function()
      ffiUtil = require("ffi/util")
    end)

    it(
      "should handle root slash, trailing slashes, and empty string correctly",
      function()
        assert.are.equal("/", ffiUtil.basename("/"))
        assert.are.equal("/", ffiUtil.basename("///"))
        assert.are.equal("b", ffiUtil.basename("/a/b/"))
        assert.are.equal("b", ffiUtil.basename("/a/b"))
        assert.are.equal("", ffiUtil.basename(""))
      end
    )
  end)

  describe("util.backup_dir()", function()
    it(
      "returns lfs.currentdir() in monkey test mode and Device.home_dir otherwise",
      function()
        local Device = require("device")
        local orig_isMonkeyTest = util.isMonkeyTest
        local orig_home_dir = Device.home_dir
        Device.home_dir = "/mock/home"

        finally(function()
          util.isMonkeyTest = orig_isMonkeyTest
          Device.home_dir = orig_home_dir
        end)

        util.isMonkeyTest = function()
          return true
        end
        assert.are.equal(lfs.currentdir(), util.backup_dir())

        util.isMonkeyTest = function()
          return false
        end
        assert.are.equal("/mock/home", util.backup_dir())
      end
    )
  end)

  describe("isCallable()", function()
    it("identifies functions, callable tables, protected metatables, and primitives", function()
      assert.is_true(util.isCallable(function() end))

      local callable = setmetatable({}, {
        __call = function() end,
      })
      assert.is_true(util.isCallable(callable))

      assert.is_false(util.isCallable({}))
      assert.is_false(util.isCallable(setmetatable({}, {})))
      assert.is_false(util.isCallable(setmetatable({}, { __call = false })))
      assert.is_false(util.isCallable(setmetatable({}, { __call = 123 })))
      assert.is_false(util.isCallable(setmetatable({}, { __call = {} })))
      assert.is_false(util.isCallable(setmetatable({}, { __call = callable })))
      assert.is_false(util.isCallable(setmetatable({}, { __metatable = true })))
      assert.is_false(util.isCallable(setmetatable({}, {
        __metatable = "locked",
        __call = function() end,
      })))
      assert.is_false(util.isCallable(setmetatable({}, { __metatable = {} })))

      assert.is_false(util.isCallable(nil))
      assert.is_false(util.isCallable(true))
      assert.is_false(util.isCallable(false))
      assert.is_false(util.isCallable(123))
      assert.is_false(util.isCallable("abc"))

      local obj = { fn = function() end }
      util.wrapMethod(obj, "fn")
      assert.is_true(util.isCallable(obj.fn))
    end)
  end)
end)
