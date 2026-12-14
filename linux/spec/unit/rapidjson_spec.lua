-- luacheck: read_globals math.type math.mininteger math.maxinteger
describe("rapidjson module", function()
  local rapidjson
  local lfs

  setup(function()
    require("commonrequire")
    rapidjson = require("rapidjson")
    lfs = require("libs/libkoreader-lfs")
  end)

  describe("module metadata and removed legacy API", function()
    it("exposes expected version string and core functions", function()
      assert.are.equal("rapidjson", rapidjson._NAME)
      assert.is_string(rapidjson._VERSION)
      assert.is_nil(rapidjson._VERSION:match("^scm$"))
      assert.is_function(rapidjson.decode)
      assert.is_function(rapidjson.encode)
      assert.is_function(rapidjson.load)
      assert.is_function(rapidjson.dump)
      assert.is_function(rapidjson.object)
      assert.is_function(rapidjson.array)
      assert.is_not_nil(rapidjson.null)
      assert.is_function(rapidjson.Document)
      assert.is_function(rapidjson.SchemaDocument)
      assert.is_function(rapidjson.SchemaValidator)
      assert.is_nil(rapidjson.load_calibre)
    end)
  end)

  describe("decode and null_as_nil behavior", function()
    it("defaults null_as_nil to true and preserves explicit override", function()
      local doc, err = rapidjson.decode('{"a":1,"b":null,"c":[1,null,3]}')
      assert.is_nil(err)
      assert.are.equal(1, doc.a)
      assert.is_nil(doc.b)
      assert.are.equal(1, doc.c[1])
      assert.is_nil(doc.c[2])
      assert.are.equal(3, doc.c[3])
      assert.are.equal("[1,null,3]", rapidjson.encode(doc.c))

      local root_null, root_err = rapidjson.decode("null")
      assert.is_nil(root_null)
      assert.is_nil(root_err)

      local kept = rapidjson.decode('{"b":null,"c":[null]}', { null_as_nil = false })
      assert.are.equal(rapidjson.null, kept.b)
      assert.are.equal(rapidjson.null, kept.c[1])
      assert.are.equal(rapidjson.null, rapidjson.decode("null", { null_as_nil = false }))
    end)

    it("clears stale values on duplicate keys with null or type mismatches", function()
      local cleared = rapidjson.decode('{"a":1,"a":null}')
      assert.is_nil(cleared.a)
      assert.are.same({}, cleared)

      local filtered_null =
        rapidjson.decode('{"a":{"b":1},"a":null}', { fields = { a = { b = true } } })
      assert.are.same({}, filtered_null)

      local scalar_override =
        rapidjson.decode('{"a":{"b":1},"a":1}', { fields = { a = { b = true } } })
      assert.are.same({}, scalar_override)

      local container_override =
        rapidjson.decode('{"tags":["ok"],"tags":{}}', { fields = { tags = { true } } })
      assert.are.same({}, container_override)
    end)

    it("returns nil and error string for invalid JSON and validates arguments", function()
      local val, err = rapidjson.decode("{bad json")
      assert.is_nil(val)
      assert.is_string(err)

      local empty_val, empty_err = rapidjson.decode("")
      assert.is_nil(empty_val)
      assert.is_string(empty_err)

      assert.has_error(function()
        rapidjson.decode(123)
      end)
      assert.has_error(function()
        rapidjson.decode("{}", "bad_opts")
      end)

      local lud_val, lud_err = rapidjson.decode(rapidjson.null, 0)
      assert.is_nil(lud_val)
      assert.is_string(lud_err)
      assert.has_error(function()
        rapidjson.decode(rapidjson.null, 0, "bad_opts")
      end)
      assert.has_error(function()
        rapidjson.decode(rapidjson.null, -1)
      end)

      for _, truncated in ipairs({ "\194", "\226\130", '{"a":"\194' }) do
        local tr, terr = rapidjson.decode(truncated)
        assert.is_nil(tr)
        assert.is_string(terr)
      end
    end)

    it("supports Calibre-style opts.fields projection and validates field specs", function()
      local sample = [[
        [
          {
            "uuid": "u1",
            "title": "Book One",
            "authors": ["Alice", "Bob"],
            "tags": ["Fiction"],
            "series": "Saga",
            "series_index": 2,
            "size": 4096,
            "lpath": "Book One.epub",
            "last_modified": "2026-01-01",
            "comments": "<p>huge html</p>",
            "user_metadata": {"#custom": {"val": 1}},
            "extra_nested": {"deep": [1, 2, 3]}
          },
          {
            "uuid": "u2",
            "title": "Book Two",
            "authors": {},
            "series": null
          }
        ]
      ]]
      local projected, err = rapidjson.decode(sample, {
        fields = {
          {
            uuid = true,
            title = true,
            authors = { true },
            tags = { true },
            series = true,
            series_index = true,
            size = true,
            lpath = true,
            last_modified = true,
          },
        },
      })
      assert.is_nil(err)
      assert.are.same({
        {
          uuid = "u1",
          title = "Book One",
          authors = { "Alice", "Bob" },
          tags = { "Fiction" },
          series = "Saga",
          series_index = 2,
          size = 4096,
          lpath = "Book One.epub",
          last_modified = "2026-01-01",
        },
        {
          uuid = "u2",
          title = "Book Two",
        },
      }, projected)

      local nul_key = rapidjson.decode('{"a\\u0000b": 7, "drop": 9}', {
        fields = { ["a\0b"] = true },
      })
      assert.are.equal(7, nul_key["a\0b"])
      assert.is_nil(nul_key.drop)

      local bad_root, root_err = rapidjson.decode('{"a":1}', {
        fields = { { a = true } },
      })
      assert.is_nil(bad_root)
      assert.is_string(root_err)

      local cyclic = {}
      cyclic.self = cyclic
      assert.has_error(function()
        rapidjson.decode("{}", { fields = cyclic })
      end)
      assert.has_error(function()
        rapidjson.decode("[]", { fields = { true, a = true } })
      end)
      assert.has_error(function()
        rapidjson.decode("[]", { fields = { [2] = true } })
      end)
    end)
  end)

  describe("encode strictness and dual-VM number precision", function()
    it("rejects untagged sparse arrays, zero-indexed tables, and key collisions", function()
      assert.are.equal('["a",null,"c"]', rapidjson.encode(rapidjson.array({ [1] = "a", [3] = "c" })))

      assert.has_error(function()
        rapidjson.encode({ [1] = "a", [3] = "c" })
      end)
      assert.has_error(function()
        rapidjson.encode({ [0] = "zero", [1] = "one" })
      end)
      assert.has_error(function()
        rapidjson.encode({ [true] = "yes" })
      end)
      assert.are.equal('{"true":"yes"}', rapidjson.encode({ [true] = "yes" }, { stringify_keys = true }))
      assert.has_error(function()
        rapidjson.encode({ [1] = "int", ["1"] = "str" }, { stringify_keys = true })
      end)
      assert.has_error(function()
        rapidjson.encode(0 / 0)
      end)
      assert.has_error(function()
        rapidjson.encode(math.huge)
      end)
    end)

    it("preserves integers and large doubles cleanly across LuaJIT and Lua 5.5", function()
      if math.type then
        -- Lua 5.5 supports true 64-bit signed integers without float rounding
        local big = 9007199254740993
        local encoded = rapidjson.encode({ big = big, min = math.mininteger, max = math.maxinteger })
        local decoded = rapidjson.decode(encoded)
        assert.are.equal("integer", math.type(decoded.big))
        assert.are.equal(big, decoded.big)
        assert.are.equal(math.mininteger, decoded.min)
        assert.are.equal(math.maxinteger, decoded.max)
      else
        -- LuaJIT stores numbers as IEEE-754 doubles: 2^63 must encode cleanly without signed overflow
        local two63 = 9223372036854775808.0
        local encoded = rapidjson.encode({ v = two63 })
        assert.is_string(encoded)
        assert.is_nil(encoded:find("-", 1, true))
      end
    end)
  end)

  describe("file I/O, Document, and SchemaValidator", function()
    it("returns nil and error from load on missing paths and handles UTF-8 BOM + dump errors", function()
      local tmp_file = os.tmpname()
      local tmp_dir = os.tmpname()
      os.remove(tmp_dir)
      lfs.mkdir(tmp_dir)
      finally(function()
        os.remove(tmp_file)
        lfs.rmdir(tmp_dir)
      end)

      local missing_val, missing_err = rapidjson.load(tmp_dir .. "/nonexistent.json")
      assert.is_nil(missing_val)
      assert.is_string(missing_err)

      local dir_val, dir_err = rapidjson.load(tmp_dir)
      assert.is_nil(dir_val)
      assert.is_string(dir_err)

      assert.has_error(function()
        rapidjson.dump({ a = 1 }, tmp_dir)
      end)

      rapidjson.dump({ b = 2, a = 1 }, tmp_file, { sort_keys = true })
      local f = assert(io.open(tmp_file, "rb"))
      local raw = f:read("*a")
      f:close()
      assert.are.equal('{"a":1,"b":2}', raw)

      local fw = assert(io.open(tmp_file, "wb"))
      fw:write('\xEF\xBB\xBF[{"title":"BOM","drop":true,"n":null}]')
      fw:close()
      local loaded = rapidjson.load(tmp_file, { fields = { { title = true, n = true } } })
      assert.are.same({ { title = "BOM" } }, loaded)
    end)

    it("supports Document pointer queries, filtering, schema validation, and stack overflow bounds", function()
      local doc = rapidjson.Document('{"a":null,"c":{"x":null,"y":2,"z":3}}')
      assert.is_nil(doc:get("/a"))
      assert.are.equal(rapidjson.null, doc:get("/a", nil, { null_as_nil = false }))
      assert.are.same({ c = { y = 2 } }, doc:get("", nil, { fields = { c = { x = true, y = true } } }))

      local bad_doc = rapidjson.Document()
      local ok, parse_err = bad_doc:parse("{invalid")
      assert.is_nil(ok)
      assert.is_string(parse_err)

      local deep_json = string.rep('{"a":', 4500) .. "1" .. string.rep("}", 4500)
      local deep_doc = rapidjson.Document(deep_json)
      local val, overflow_err = deep_doc:get("")
      if not math.type then
        assert.is_nil(val)
        assert.are.equal("stack overflow", overflow_err)
      else
        assert.is_true(val == nil or type(val) == "table")
      end

      local sd = rapidjson.SchemaDocument('{"type":"object","required":["id"],"properties":{"id":{"type":"integer"}}}')
      local v = rapidjson.SchemaValidator(sd)
      local valid_ok, valid_err = v:validate(rapidjson.Document('{"id":42}'))
      assert.is_true(valid_ok)
      assert.is_nil(valid_err)
      local invalid_ok, invalid_err = v:validate(rapidjson.Document('{"id":"nope"}'))
      assert.is_false(invalid_ok)
      assert.is_string(invalid_err)
    end)
  end)
end)
