--[[--
Module for utf8 string operations.

Backed by the native Lua C module libkoreader-utf8proc linking libutf8proc.

@module ffi.utf8proc
]]

local utf8proc_lib = require("libs/libkoreader-utf8proc")

local Utf8Proc = {
  _VERSION = utf8proc_lib._VERSION,
  map = utf8proc_lib.map,
  lowercase_NFKC_Casefold = utf8proc_lib.lowercase_NFKC_Casefold,
  lowercase_dumb = utf8proc_lib.lowercase_dumb,
  uppercase_dumb = utf8proc_lib.uppercase_dumb,
  normalize_NFC = utf8proc_lib.normalize_NFC,
  count = utf8proc_lib.count,
  encode = utf8proc_lib.encode,
  decode = utf8proc_lib.decode,
  splitToChars = utf8proc_lib.splitToChars,
  fixUtf8 = utf8proc_lib.fixUtf8,
  utf8Reverse = utf8proc_lib.utf8Reverse,
  codepoints = utf8proc_lib.codepoints,
  decodeChars = utf8proc_lib.decodeChars,
  isCJKChar = utf8proc_lib.isCJKChar,
  hasCJKChar = utf8proc_lib.hasCJKChar,
  charwidth = utf8proc_lib.charwidth,
  utf8Prefix = utf8proc_lib.utf8Prefix,
  splitNonASCII = utf8proc_lib.splitNonASCII,
  category = utf8proc_lib.category,
}

--- Lowercases an utf8-encoded string
--- @string str string to lowercase
--- @bool normalize normalizes the string during operation
--- @treturn string the lowercased string
function Utf8Proc.lowercase(str, normalize)
  if normalize == nil then
    normalize = true
  end

  if normalize then
    return utf8proc_lib.lowercase_NFKC_Casefold(str)
  else
    return utf8proc_lib.lowercase_dumb(str)
  end
end

function Utf8Proc.cased_dumb(str, is_lower)
  if is_lower then
    return utf8proc_lib.lowercase_dumb(str)
  else
    return utf8proc_lib.uppercase_dumb(str)
  end
end

return Utf8Proc
