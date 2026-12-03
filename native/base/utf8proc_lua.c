#include <lauxlib.h>
#include <lua.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "utf8proc.h"

#ifndef SIZE_MAX
#define SIZE_MAX ((size_t)-1)
#endif

#if defined(__GNUC__) || defined(__clang__)
#define KOR_EXPORT __attribute__((visibility("default")))
#else
#define KOR_EXPORT
#endif

#define UTF8_REPLACEMENT "\xEF\xBF\xBD"
#define UTF8_REPLACEMENT_CP 0xFFFD

typedef struct {
    char *data;
    size_t len;
    size_t cap;
    char small[512];
} ByteBuf;

static inline void buf_init(ByteBuf *b) {
    b->data = b->small;
    b->len = 0;
    b->cap = sizeof(b->small);
}

static inline void buf_free(ByteBuf *b) {
    if (b->data != b->small) {
        free(b->data);
    }
}

static int buf_reserve(lua_State *L, ByteBuf *b, size_t extra) {
    if (extra > SIZE_MAX - b->len) {
        buf_free(b);
        return luaL_error(L, "utf8proc buffer overflow");
    }
    size_t need = b->len + extra;
    if (need <= b->cap) {
        return 1;
    }
    size_t new_cap = b->cap;
    while (new_cap < need) {
        new_cap = (new_cap > SIZE_MAX / 2) ? need : new_cap * 2;
    }
    char *p;
    if (b->data == b->small) {
        p = (char *)malloc(new_cap);
        if (p && b->len > 0) {
            memcpy(p, b->small, b->len);
        }
    } else {
        p = (char *)realloc(b->data, new_cap);
    }
    if (!p) {
        buf_free(b);
        return luaL_error(L, "out of memory");
    }
    b->data = p;
    b->cap = new_cap;
    return 1;
}

static inline void buf_append_unsafe(ByteBuf *b, const char *s, size_t n) {
    memcpy(b->data + b->len, s, n);
    b->len += n;
}

static void buf_append(lua_State *L, ByteBuf *b, const char *s, size_t n) {
    if (n == 0) {
        return;
    }
    buf_reserve(L, b, n);
    buf_append_unsafe(b, s, n);
}

/* Consumes an ill-formed byte or lead+continuation sequence so surrogate triples
   (0xED 0xA0 0x80) and overlong sequences collapse into a single replacement
   without swallowing valid following ASCII/lead bytes. */
static inline size_t utf8_invalid_len(const uint8_t *p, size_t rem) {
    uint8_t b = p[0];
    size_t max_len = 1;
    if (b >= 0xC0 && b <= 0xDF) {
        max_len = 2;
    } else if (b >= 0xE0 && b <= 0xEF) {
        max_len = 3;
    } else if (b >= 0xF0 && b <= 0xF7) {
        max_len = 4;
    }
    size_t n = 1;
    while (n < max_len && n < rem && (p[n] & 0xC0) == 0x80) {
        n++;
    }
    return n;
}

static inline int is_cjk_codepoint(utf8proc_int32_t code) {
    if (code < 0x1100) {
        return 0;
    }
    return code <= 0x11FF
        || (code >= 0x2E80 && code <= 0x9FFF)
        || (code >= 0xA960 && code <= 0xA97F)
        || (code >= 0xAC00 && code <= 0xD7FF)
        || (code >= 0xF900 && code <= 0xFAFF)
        || (code >= 0xFE30 && code <= 0xFE4F)
        || (code >= 0xFF00 && code <= 0xFFEF)
        || (code >= 0x20000 && code <= 0x2A6DF)
        || (code >= 0x2A700 && code <= 0x2B73F)
        || (code >= 0x2B740 && code <= 0x2B81F)
        || (code >= 0x2B820 && code <= 0x2CEAF)
        || (code >= 0x2CEB0 && code <= 0x2EBEF)
        || (code >= 0x2F800 && code <= 0x2FA1F)
        || (code >= 0x30000 && code <= 0x3134F);
}

static int run_utf8proc_map(lua_State *L, const char *str, size_t len, utf8proc_option_t opts) {
    if (len == 0) {
        lua_pushlstring(L, "", 0);
        return 1;
    }
    opts &= ~UTF8PROC_NULLTERM;
    utf8proc_uint8_t *out = NULL;
    utf8proc_ssize_t out_len = utf8proc_map((const utf8proc_uint8_t *)str,
                                            (utf8proc_ssize_t)len, &out, opts);
    if (out_len >= 0) {
        lua_pushlstring(L, (const char *)out, (size_t)out_len);
        utf8proc_free(out);
        return 1;
    }
    if (out_len == UTF8PROC_ERROR_INVALIDUTF8) {
        ByteBuf clean;
        buf_init(&clean);
        buf_reserve(L, &clean, len);
        const uint8_t *p = (const uint8_t *)str;
        size_t pos = 0;
        while (pos < len) {
            if (p[pos] < 0x80) {
                buf_append_unsafe(&clean, (const char *)(p + pos), 1);
                pos += 1;
            } else {
                utf8proc_int32_t cp;
                utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
                if (n > 0) {
                    buf_append_unsafe(&clean, (const char *)(p + pos), (size_t)n);
                    pos += (size_t)n;
                } else {
                    pos += 1;
                }
            }
        }
        out = NULL;
        out_len = utf8proc_map((const utf8proc_uint8_t *)clean.data,
                               (utf8proc_ssize_t)clean.len, &out, opts);
        buf_free(&clean);
        if (out_len >= 0) {
            lua_pushlstring(L, (const char *)out, (size_t)out_len);
            utf8proc_free(out);
            return 1;
        }
    }
    return luaL_error(L, "%s", utf8proc_errmsg(out_len));
}

static int l_map(lua_State *L) {
    size_t len;
    const char *str = luaL_checklstring(L, 1, &len);
    utf8proc_option_t opts = (utf8proc_option_t)luaL_optinteger(L, 2, 0);
    return run_utf8proc_map(L, str, len, opts);
}

static int l_lowercase_NFKC_Casefold(lua_State *L) {
    size_t len;
    const char *str = luaL_checklstring(L, 1, &len);
    return run_utf8proc_map(L, str, len,
                            UTF8PROC_STABLE | UTF8PROC_COMPOSE | UTF8PROC_COMPAT
                            | UTF8PROC_CASEFOLD | UTF8PROC_IGNORE);
}

static int l_normalize_NFC(lua_State *L) {
    size_t len;
    const char *str = luaL_checklstring(L, 1, &len);
    return run_utf8proc_map(L, str, len, UTF8PROC_STABLE | UTF8PROC_COMPOSE);
}

static int cased_dumb_impl(lua_State *L, int is_lower) {
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    if (len == 0) {
        lua_pushlstring(L, "", 0);
        return 1;
    }
    ByteBuf out;
    buf_init(&out);
    buf_reserve(L, &out, len);

    size_t pos = 0;
    while (pos < len) {
        utf8proc_int32_t cp;
        utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
        if (n <= 0) {
            pos += 1;
            continue;
        }
        utf8proc_int32_t mapped = is_lower ? utf8proc_tolower(cp) : utf8proc_toupper(cp);
        if (mapped < 0x80) {
            char ch = (char)mapped;
            buf_append(L, &out, &ch, 1);
        } else {
            uint8_t tmp[4];
            utf8proc_ssize_t enc_len = utf8proc_encode_char(mapped, tmp);
            if (enc_len > 0) {
                buf_append(L, &out, (const char *)tmp, (size_t)enc_len);
            }
        }
        pos += (size_t)n;
    }
    lua_pushlstring(L, out.data, out.len);
    buf_free(&out);
    return 1;
}

static int l_lowercase_dumb(lua_State *L) {
    return cased_dumb_impl(L, 1);
}

static int l_uppercase_dumb(lua_State *L) {
    return cased_dumb_impl(L, 0);
}

static int l_count(lua_State *L) {
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_Integer count = 0;
    size_t pos = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            count++;
            pos++;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            if (n <= 0) {
                lua_pushinteger(L, count);
                lua_pushboolean(L, 0);
                return 2;
            }
            count++;
            pos += (size_t)n;
        }
    }
    lua_pushinteger(L, count);
    lua_pushboolean(L, 1);
    return 2;
}

static int l_encode(lua_State *L) {
    lua_Number num = luaL_checknumber(L, 1);
    if (!(num >= 0.0 && num <= (lua_Number)0x10FFFF)) {
        lua_pushlstring(L, UTF8_REPLACEMENT, 3);
        return 1;
    }
    utf8proc_int32_t cp = (utf8proc_int32_t)num;
    if (!utf8proc_codepoint_valid(cp)) {
        lua_pushlstring(L, UTF8_REPLACEMENT, 3);
        return 1;
    }
    uint8_t buf[4];
    utf8proc_ssize_t enc_len = utf8proc_encode_char(cp, buf);
    if (enc_len <= 0) {
        lua_pushlstring(L, UTF8_REPLACEMENT, 3);
        return 1;
    }
    lua_pushlstring(L, (const char *)buf, (size_t)enc_len);
    return 1;
}

static int l_decode(lua_State *L) {
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    if (len == 0 || len > 4) {
        lua_pushnil(L);
        return 1;
    }
    utf8proc_int32_t cp;
    utf8proc_ssize_t n = utf8proc_iterate(p, (utf8proc_ssize_t)len, &cp);
    if (n > 0 && (size_t)n == len) {
        lua_pushinteger(L, cp);
    } else {
        lua_pushnil(L);
    }
    return 1;
}

static int l_splitToChars(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_createtable(L, 0, 0);
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_createtable(L, (int)(len < 256 ? len : 64), 0);
    int out_idx = 1;

    size_t pos = 0;
    size_t high_pos = 0;
    utf8proc_int32_t high_cp = 0;
    int has_high = 0;

    while (pos < len) {
        if (p[pos] < 0x80) {
            if (has_high) {
                lua_pushlstring(L, (const char *)(p + high_pos), 3);
                lua_rawseti(L, -2, out_idx++);
                has_high = 0;
            }
            lua_pushlstring(L, (const char *)(p + pos), 1);
            lua_rawseti(L, -2, out_idx++);
            pos += 1;
            continue;
        }
        utf8proc_int32_t cp;
        utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
        if (n > 0) {
            if (has_high) {
                lua_pushlstring(L, (const char *)(p + high_pos), 3);
                lua_rawseti(L, -2, out_idx++);
                has_high = 0;
            }
            lua_pushlstring(L, (const char *)(p + pos), (size_t)n);
            lua_rawseti(L, -2, out_idx++);
            pos += (size_t)n;
            continue;
        }
        /* WTF-8 support: decode UTF-8-encoded surrogate triples and merge high+low pairs. */
        if (pos + 3 <= len && p[pos] == 0xED
            && (p[pos + 1] & 0xE0) == 0xA0 && (p[pos + 2] & 0xC0) == 0x80) {
            utf8proc_int32_t surr = ((utf8proc_int32_t)(p[pos] & 0x0F) << 12)
                                  | ((utf8proc_int32_t)(p[pos + 1] & 0x3F) << 6)
                                  | (utf8proc_int32_t)(p[pos + 2] & 0x3F);
            if (surr <= 0xDBFF) {
                if (has_high) {
                    lua_pushlstring(L, (const char *)(p + high_pos), 3);
                    lua_rawseti(L, -2, out_idx++);
                }
                high_pos = pos;
                high_cp = surr;
                has_high = 1;
            } else if (has_high) {
                utf8proc_int32_t combined = 0x10000
                    + ((high_cp - 0xD800) << 10) + (surr - 0xDC00);
                uint8_t enc[4];
                utf8proc_ssize_t enc_len = utf8proc_encode_char(combined, enc);
                lua_pushlstring(L, (const char *)enc, (size_t)enc_len);
                lua_rawseti(L, -2, out_idx++);
                has_high = 0;
            } else {
                lua_pushlstring(L, (const char *)(p + pos), 3);
                lua_rawseti(L, -2, out_idx++);
            }
            pos += 3;
        } else {
            if (has_high) {
                lua_pushlstring(L, (const char *)(p + high_pos), 3);
                lua_rawseti(L, -2, out_idx++);
                has_high = 0;
            }
            pos += 1;
        }
    }
    if (has_high) {
        lua_pushlstring(L, (const char *)(p + high_pos), 3);
        lua_rawseti(L, -2, out_idx++);
    }
    return 1;
}

static int l_fixUtf8(lua_State *L) {
    size_t len, rep_len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    const char *rep = luaL_optlstring(L, 2, UTF8_REPLACEMENT, &rep_len);
    if (len == 0) {
        lua_pushlstring(L, "", 0);
        return 1;
    }
    ByteBuf out;
    buf_init(&out);
    int modified = 0;
    size_t copy_start = 0;
    size_t pos = 0;

    while (pos < len) {
        if (p[pos] < 0x80) {
            pos += 1;
            continue;
        }
        utf8proc_int32_t cp;
        utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
        if (n > 0) {
            pos += (size_t)n;
            continue;
        }
        if (!modified) {
            buf_reserve(L, &out, len);
            modified = 1;
        }
        if (pos > copy_start) {
            buf_append(L, &out, (const char *)(p + copy_start), pos - copy_start);
        }
        buf_append(L, &out, rep, rep_len);
        pos += utf8_invalid_len(p + pos, len - pos);
        copy_start = pos;
    }
    if (!modified) {
        buf_free(&out);
        lua_pushvalue(L, 1);
        return 1;
    }
    if (pos > copy_start) {
        buf_append(L, &out, (const char *)(p + copy_start), pos - copy_start);
    }
    lua_pushlstring(L, out.data, out.len);
    buf_free(&out);
    return 1;
}

static int l_utf8Reverse(lua_State *L) {
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    if (len <= 1) {
        lua_pushvalue(L, 1);
        return 1;
    }
    char small[512];
    char *out = (len <= sizeof(small)) ? small : (char *)malloc(len);
    if (!out) {
        return luaL_error(L, "out of memory");
    }
    size_t pos = 0;
    size_t out_pos = len;
    while (pos < len) {
        if (p[pos] < 0x80) {
            out[--out_pos] = (char)p[pos];
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            size_t adv = (n > 0) ? (size_t)n : 1;
            out_pos -= adv;
            memcpy(out + out_pos, p + pos, adv);
            pos += adv;
        }
    }
    lua_pushlstring(L, out, len);
    if (out != small) {
        free(out);
    }
    return 1;
}

static int l_codepoints(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_createtable(L, 0, 0);
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_createtable(L, (int)(len < 256 ? len : 64), 0);
    int idx = 1;
    size_t pos = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            lua_pushinteger(L, p[pos]);
            lua_rawseti(L, -2, idx++);
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            if (n > 0) {
                lua_pushinteger(L, cp);
                pos += (size_t)n;
            } else {
                lua_pushinteger(L, UTF8_REPLACEMENT_CP);
                pos += utf8_invalid_len(p + pos, len - pos);
            }
            lua_rawseti(L, -2, idx++);
        }
    }
    return 1;
}

static int l_decodeChars(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_createtable(L, 0, 0);
        lua_createtable(L, 0, 0);
        return 2;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    int hint = (int)(len < 256 ? len : 64);
    lua_createtable(L, hint, 0);
    lua_createtable(L, hint, 0);
    int idx = 1;
    size_t pos = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            lua_pushinteger(L, p[pos]);
            lua_rawseti(L, -3, idx);
            lua_pushlstring(L, (const char *)(p + pos), 1);
            lua_rawseti(L, -2, idx);
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            if (n > 0) {
                lua_pushinteger(L, cp);
                lua_rawseti(L, -3, idx);
                lua_pushlstring(L, (const char *)(p + pos), (size_t)n);
                lua_rawseti(L, -2, idx);
                pos += (size_t)n;
            } else {
                lua_pushinteger(L, UTF8_REPLACEMENT_CP);
                lua_rawseti(L, -3, idx);
                lua_pushlstring(L, UTF8_REPLACEMENT, 3);
                lua_rawseti(L, -2, idx);
                pos += utf8_invalid_len(p + pos, len - pos);
            }
        }
        idx++;
    }
    return 2;
}

static int l_isCJKChar(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    if (len < 3 || len > 4) {
        lua_pushboolean(L, 0);
        return 1;
    }
    utf8proc_int32_t cp;
    utf8proc_ssize_t n = utf8proc_iterate(p, (utf8proc_ssize_t)len, &cp);
    lua_pushboolean(L, n > 0 && (size_t)n == len && is_cjk_codepoint(cp));
    return 1;
}

static int l_hasCJKChar(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    size_t pos = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            if (n > 0) {
                if (n >= 3 && is_cjk_codepoint(cp)) {
                    lua_pushboolean(L, 1);
                    return 1;
                }
                pos += (size_t)n;
            } else {
                pos += 1;
            }
        }
    }
    lua_pushboolean(L, 0);
    return 1;
}

static int l_charwidth(lua_State *L) {
    if (lua_type(L, 1) == LUA_TNUMBER) {
        lua_Number num = lua_tonumber(L, 1);
        if (!(num >= 0.0 && num <= (lua_Number)0x10FFFF)) {
            lua_pushinteger(L, 1);
            return 1;
        }
        lua_pushinteger(L, utf8proc_charwidth((utf8proc_int32_t)num));
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_Integer width = 0;
    size_t pos = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            width += utf8proc_charwidth((utf8proc_int32_t)p[pos]);
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            if (n > 0) {
                width += utf8proc_charwidth(cp);
                pos += (size_t)n;
            } else {
                width += 1;
                pos += utf8_invalid_len(p + pos, len - pos);
            }
        }
    }
    lua_pushinteger(L, width);
    return 1;
}

static int l_utf8Prefix(lua_State *L) {
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_Integer max_bytes_arg = luaL_checkinteger(L, 2);
    if (max_bytes_arg <= 0 || len == 0) {
        lua_pushlstring(L, "", 0);
        return 1;
    }
    size_t max_bytes = (size_t)max_bytes_arg;
    if (max_bytes >= len) {
        lua_pushvalue(L, 1);
        return 1;
    }
    size_t pos = 0;
    while (pos < max_bytes) {
        if (p[pos] < 0x80) {
            pos += 1;
        } else {
            utf8proc_int32_t cp;
            utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
            size_t adv = (n > 0) ? (size_t)n : utf8_invalid_len(p + pos, len - pos);
            if (pos + adv > max_bytes) {
                break;
            }
            pos += adv;
        }
    }
    lua_pushlstring(L, (const char *)p, pos);
    return 1;
}

static int l_splitNonASCII(lua_State *L) {
    if (lua_isnoneornil(L, 1)) {
        lua_createtable(L, 0, 0);
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    lua_createtable(L, 8, 0);
    int idx = 1;
    size_t pos = 0;
    size_t ascii_start = 0;
    while (pos < len) {
        if (p[pos] < 0x80) {
            pos += 1;
            continue;
        }
        if (pos > ascii_start) {
            lua_pushlstring(L, (const char *)(p + ascii_start), pos - ascii_start);
            lua_rawseti(L, -2, idx++);
        }
        utf8proc_int32_t cp;
        utf8proc_ssize_t n = utf8proc_iterate(p + pos, (utf8proc_ssize_t)(len - pos), &cp);
        size_t adv = (n > 0) ? (size_t)n : utf8_invalid_len(p + pos, len - pos);
        lua_pushlstring(L, (const char *)(p + pos), adv);
        lua_rawseti(L, -2, idx++);
        pos += adv;
        ascii_start = pos;
    }
    if (pos > ascii_start) {
        lua_pushlstring(L, (const char *)(p + ascii_start), pos - ascii_start);
        lua_rawseti(L, -2, idx++);
    }
    return 1;
}

static int l_category(lua_State *L) {
    if (lua_type(L, 1) == LUA_TNUMBER) {
        lua_Number num = lua_tonumber(L, 1);
        if (!(num >= 0.0 && num <= (lua_Number)0x10FFFF)) {
            lua_pushstring(L, "Cn");
            return 1;
        }
        lua_pushstring(L, utf8proc_category_string((utf8proc_int32_t)num));
        return 1;
    }
    size_t len;
    const uint8_t *p = (const uint8_t *)luaL_checklstring(L, 1, &len);
    if (len == 0 || len > 4) {
        lua_pushnil(L);
        return 1;
    }
    utf8proc_int32_t cp;
    utf8proc_ssize_t n = utf8proc_iterate(p, (utf8proc_ssize_t)len, &cp);
    if (n <= 0 || (size_t)n != len) {
        lua_pushnil(L);
        return 1;
    }
    lua_pushstring(L, utf8proc_category_string(cp));
    return 1;
}

static const luaL_Reg utf8proc_funcs[] = {
    {"map", l_map},
    {"lowercase_NFKC_Casefold", l_lowercase_NFKC_Casefold},
    {"normalize_NFC", l_normalize_NFC},
    {"lowercase_dumb", l_lowercase_dumb},
    {"uppercase_dumb", l_uppercase_dumb},
    {"count", l_count},
    {"encode", l_encode},
    {"decode", l_decode},
    {"splitToChars", l_splitToChars},
    {"fixUtf8", l_fixUtf8},
    {"utf8Reverse", l_utf8Reverse},
    {"codepoints", l_codepoints},
    {"decodeChars", l_decodeChars},
    {"isCJKChar", l_isCJKChar},
    {"hasCJKChar", l_hasCJKChar},
    {"charwidth", l_charwidth},
    {"utf8Prefix", l_utf8Prefix},
    {"splitNonASCII", l_splitNonASCII},
    {"category", l_category},
    {NULL, NULL},
};

KOR_EXPORT int luaopen_utf8proc(lua_State *L) {
    char version_str[64];
    snprintf(version_str, sizeof(version_str), "utf8proc %s", utf8proc_version());
    lua_createtable(L, 0, sizeof(utf8proc_funcs) / sizeof(utf8proc_funcs[0]));
    luaL_register(L, NULL, utf8proc_funcs);
    lua_pushstring(L, version_str);
    lua_setfield(L, -2, "_VERSION");
    return 1;
}
