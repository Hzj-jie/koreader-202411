local Utf8Proc

describe("ffi/utf8proc module", function()
  setup(function()
    require("commonrequire")
    Utf8Proc = require("ffi/utf8proc")
  end)

  it("counts unicode codepoints accurately", function()
    local count = Utf8Proc.count("hello")
    assert.are.equal(5, count)

    local cjk_count = Utf8Proc.count("你好世界")
    assert.are.equal(4, cjk_count)
  end)

  it("normalizes strings to NFC form", function()
    local normalized = Utf8Proc.normalize_NFC("cafe\xCC\x81")
    assert.is_string(normalized)
    assert.are.equal("café", normalized)
  end)

  it("converts strings with lowercase_dumb and uppercase_dumb", function()
    assert.are.equal("hello world", Utf8Proc.lowercase_dumb("HELLO WORLD"))
    assert.are.equal("HELLO WORLD", Utf8Proc.uppercase_dumb("hello world"))
  end)

  it(
    "does not mutate LuaJIT global interned string memory in cased_dumb",
    function()
      local baseline = (" "):rep(10)
      assert.are.equal("          ", baseline)

      Utf8Proc.lowercase_dumb("A")

      local after = (" "):rep(10)
      assert.are.equal("          ", after)
    end
  )

  it("handles NUL bytes and invalid UTF-8 safely in count, normalize, and case conversion", function()
    assert.are.same({ 3, true }, { Utf8Proc.count("a\0b") })
    assert.are.same({ 1, false }, { Utf8Proc.count("a\xFFb") })
    assert.are.same({ 1, false }, { Utf8Proc.count("é\x80") })

    assert.are.equal("a\0b", Utf8Proc.lowercase("A\0B", true))
    assert.are.equal("a\0b", Utf8Proc.lowercase_dumb("A\0B"))
    assert.are.equal("A\0B", Utf8Proc.uppercase_dumb("a\0b"))
    assert.are.equal("café\0x", Utf8Proc.normalize_NFC("caf\x65\xCC\x81\0x"))
    assert.are.equal("éèä л", Utf8Proc.lowercase_dumb("ÉÈÄ Л"))
    assert.are.equal("ÉÈÄ Л", Utf8Proc.uppercase_dumb("éèä л"))

    -- Invalid UTF-8 must not dereference NULL or return nil
    assert.are.equal("ab", Utf8Proc.lowercase("A\xFFb", true))
    assert.are.equal("ab", Utf8Proc.normalize_NFC("a\xFFb"))
    assert.are.equal("ab", Utf8Proc.lowercase_dumb("A\xFFb"))
    assert.are.equal("AB", Utf8Proc.uppercase_dumb("a\xFFb"))
  end)

  it("encodes and decodes codepoints while rejecting surrogates and invalid scalars", function()
    assert.are.equal("A", Utf8Proc.encode(0x41))
    assert.are.equal("\0", Utf8Proc.encode(0))
    assert.are.equal("é", Utf8Proc.encode(0xE9))
    assert.are.equal("世", Utf8Proc.encode(0x4E16))
    assert.are.equal("🚀", Utf8Proc.encode(0x1F680))
    assert.are.equal("\xEF\xBF\xBD", Utf8Proc.encode(0xD800))
    assert.are.equal("\xEF\xBF\xBD", Utf8Proc.encode(0xDFFF))
    assert.are.equal("\xEF\xBF\xBD", Utf8Proc.encode(-1))
    assert.are.equal("\xEF\xBF\xBD", Utf8Proc.encode(0x110000))
    assert.are.equal("\xEF\xBF\xBD", Utf8Proc.encode(0x100000000))
    assert.has_error(function()
      Utf8Proc.encode(nil)
    end)

    assert.are.equal(0x41, Utf8Proc.decode("A"))
    assert.are.equal(0, Utf8Proc.decode("\0"))
    assert.are.equal(0x754C, Utf8Proc.decode("界"))
    assert.are.equal(0x1F680, Utf8Proc.decode("🚀"))
    assert.is_nil(Utf8Proc.decode(""))
    assert.is_nil(Utf8Proc.decode("\x80"))
    assert.is_nil(Utf8Proc.decode("abc"))
    assert.is_nil(Utf8Proc.decode("\xED\xA0\x80"))
  end)

  it("splits UTF-8 and WTF-8 strings into chars and preserves binary non-reversibility", function()
    assert.are.same({}, Utf8Proc.splitToChars(nil))
    assert.are.same({}, Utf8Proc.splitToChars(""))
    assert.are.same({ "a", "\0", "界", "🚀" }, Utf8Proc.splitToChars("a\0界🚀"))
    -- Surrogate pair merges cleanly; lone/trailing high surrogates flush cleanly.
    assert.are.same(
      { "\u{10345}", "a" },
      Utf8Proc.splitToChars("\xED\xA0\x80\xED\xBD\x85a")
    )
    assert.are.same(
      { "\xED\xA0\x80", "\u{10345}" },
      Utf8Proc.splitToChars("\xED\xA0\x80\xED\xA0\x80\xED\xBD\x85")
    )
    assert.are.same(
      { "\xED\xBD\x85", "a" },
      Utf8Proc.splitToChars("\xED\xBD\x85a")
    )
    assert.are.same(
      { "a", "\xED\xA0\x80" },
      Utf8Proc.splitToChars("a\xED\xA0\x80")
    )
    -- Invalid bytes are dropped so binary content fails checkTextEditability.
    local bin = "abc\x80\xC0\xAF\xFFdef"
    assert.are.same({ "a", "b", "c", "d", "e", "f" }, Utf8Proc.splitToChars(bin))
    assert.is_true(table.concat(Utf8Proc.splitToChars(bin)) ~= bin)
  end)

  it("fixes, reverses, truncates, measures width, and classifies CJK text", function()
    local clean = "glück\0世界🚀"
    assert.are.equal(clean, Utf8Proc.fixUtf8(clean, "?"))
    assert.are.equal("a?_?b", Utf8Proc.fixUtf8("a\x80_\xC0\xAFb", "?"))
    assert.are.equal("a\0b?", Utf8Proc.fixUtf8("a\0b\xED\xA0\x80", "?"))
    assert.are.equal("??", Utf8Proc.fixUtf8("\xED\xA0\x80\xED\xA0\x80", "?"))

    assert.are.equal("🚀界世\0olleh", Utf8Proc.utf8Reverse("hello\0世界🚀"))
    assert.are.equal("", Utf8Proc.utf8Reverse(""))

    assert.are.equal("你", Utf8Proc.utf8Prefix("你好a", 4))
    assert.are.equal("你好", Utf8Proc.utf8Prefix("你好a", 6))
    assert.are.equal("", Utf8Proc.utf8Prefix("你好a", 2))
    assert.are.equal("a\0", Utf8Proc.utf8Prefix("a\0你", 4))
    assert.are.equal("", Utf8Proc.utf8Prefix(string.rep("\128", 51), 47))
    assert.are.equal("a", Utf8Proc.utf8Prefix("a\x80b", 3))

    assert.are.equal(3, Utf8Proc.charwidth("abc"))
    assert.are.equal(4, Utf8Proc.charwidth("你好"))
    assert.are.equal(1, Utf8Proc.charwidth("e\xCC\x81"))

    assert.is_true(Utf8Proc.isCJKChar("界"))
    assert.is_true(Utf8Proc.isCJKChar("\u{20000}"))
    assert.is_false(Utf8Proc.isCJKChar("a"))
    assert.is_false(Utf8Proc.isCJKChar(""))
    assert.is_false(Utf8Proc.isCJKChar("\xFF\xFF\xFF"))
    assert.is_true(Utf8Proc.hasCJKChar("hello\0界"))
    assert.is_false(Utf8Proc.hasCJKChar("hello\0é"))

    assert.are.same({ "BBC", "纪", "录", "片" }, Utf8Proc.splitNonASCII("BBC纪录片"))
    assert.are.same({ "a\0", "界", "b" }, Utf8Proc.splitNonASCII("a\0界b"))
    assert.are.same({ "你", "好" }, Utf8Proc.splitNonASCII("你好"))
  end)

  it("decodes codepoints and optional byte-end offsets in batch for text rendering", function()
    assert.are.same({}, Utf8Proc.codepoints(nil))
    assert.are.same({}, Utf8Proc.codepoints(""))
    assert.are.same(
      { 0x41, 0, 0xE9, 0x4E16, 0x1F680 },
      Utf8Proc.codepoints("A\0é世🚀")
    )
    assert.are.same(
      { 0x61, 0xFFFD, 0xFFFD, 0x62 },
      Utf8Proc.codepoints("a\x80\xED\xA0\x80b")
    )
    assert.are.same(
      { 0xFFFD, 0xFFFD, 0xFFFD, 0x41 },
      Utf8Proc.codepoints("\xE2\x82\xC0\xAF\xC3A")
    )

    local nil_cps, nil_ends = Utf8Proc.codepoints(nil, true)
    assert.are.same({}, nil_cps)
    assert.are.same({}, nil_ends)

    local cps, ends = Utf8Proc.codepoints("a\0\x80界🚀", true)
    assert.are.same({ 0x61, 0, 0xFFFD, 0x754C, 0x1F680 }, cps)
    assert.are.same({ 1, 2, 3, 6, 10 }, ends)
  end)
end)
