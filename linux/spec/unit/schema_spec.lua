describe("schema module", function()
  local Schema
  local logger

  setup(function()
    require("commonrequire")
    package.loaded.rapidjson = nil
    Schema = require("schema")
    logger = require("logger")
  end)

  describe("module isolation and descriptor tagging", function()
    it("does not eagerly load rapidjson on require or non-JSON validation", function()
      package.loaded.rapidjson = nil
      local spec = Schema.record({ host = Schema.str({ nonempty = true }) })
      local parsed, err = Schema.parse({ host = "example.org" }, spec)
      assert.is_nil(err)
      assert.are.same({ host = "example.org" }, parsed)
      assert.is_nil(package.loaded.rapidjson)
    end)

    it("does not collide with config fields named type, kind, or default", function()
      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)

      local sample = {
        sync_server = {
          type = "webdav",
          kind = "cloud",
          default = false,
        },
      }
      local dest = {
        sync_server = {
          type = "dropbox",
          kind = 42,
          default = true,
          extra = "keep",
        },
      }
      local ret = Schema.repair(dest, sample)
      assert.are.equal(dest, ret)
      assert.are.equal("dropbox", dest.sync_server.type)
      assert.are.equal("cloud", dest.sync_server.kind)
      assert.is_true(dest.sync_server.default)
      assert.are.equal("keep", dest.sync_server.extra)
      assert.stub(warn_stub).was_called(1)

      assert.has_error(function()
        Schema.parse({ type = "int" }, { type = "int" })
      end)
      assert.has_error(function()
        Schema.parse({}, { flag = false })
      end)
      assert.has_error(function()
        Schema.record({ flag = false })
      end)
    end)

    it("preserves descriptor compatibility and active logger stubs across module reloads", function()
      local orig_schema = Schema
      local orig_logger = logger
      local warn_stub
      finally(function()
        if warn_stub then
          warn_stub:revert()
        end
        package.loaded.schema = orig_schema
        package.loaded.logger = orig_logger
        Schema = orig_schema
        logger = orig_logger
      end)

      local reloaded_schema = package.reload("schema")
      local reloaded_logger = package.reload("logger")
      warn_stub = stub(reloaded_logger, "warn")

      local cross_desc = reloaded_schema.record({
        mode = reloaded_schema.enum({ "a", "b" }, "a"),
        note = reloaded_schema.opt(reloaded_schema.str({ nonempty = true })),
      })
      local parsed, perr = orig_schema.parse({ mode = "b", note = "ok" }, cross_desc)
      assert.is_nil(perr)
      assert.are.same({ mode = "b", note = "ok" }, parsed)

      local repaired = orig_schema.repair({ mode = "bad", note = "" }, cross_desc)
      assert.are.same({ mode = "a" }, repaired)
      assert.stub(warn_stub).was_called(2)
    end)
  end)

  describe("primitives and combinators", function()
    it("validates booleans including false defaults", function()
      assert.are.equal(true, Schema.parse(true, Schema.bool()))
      assert.are.equal(false, Schema.parse(false, Schema.bool()))
      local ok_nil, err = Schema.parse(nil, Schema.bool(false))
      assert.is_nil(ok_nil)
      assert.is_string(err)

      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)
      local d = Schema.repair({ flag = "bad" }, { flag = Schema.bool(false) })
      assert.is_false(d.flag)
      assert.stub(warn_stub).was_called(1)

      assert.has_error(function()
        Schema.bool("true")
      end)
    end)

    it("enforces 64-bit integer bounds, normalization, and range on both VMs", function()
      local math_type = rawget(math, "type")
      local min_int = rawget(math, "mininteger")
      local max_int = rawget(math, "maxinteger")

      local zero, zerr = Schema.parse(-0.0, Schema.int())
      assert.is_nil(zerr)
      assert.are.equal(0, zero)
      assert.are.equal("0", tostring(zero):gsub("%.0$", ""))

      local div_one, derr = Schema.parse(2 / 2, Schema.int({ min = 1, max = 10 }))
      assert.is_nil(derr)
      assert.are.equal(1, div_one)
      if math_type then
        assert.are.equal("integer", math_type(zero))
        assert.are.equal("integer", math_type(div_one))
      end

      assert.are.equal(-9223372036854775808.0, Schema.parse(-9223372036854775808.0, Schema.int()))
      if min_int ~= nil then
        assert.are.equal(min_int, Schema.parse(min_int, Schema.int()))
      end
      if max_int ~= nil then
        assert.are.equal(max_int, Schema.parse(max_int, Schema.int()))
      end

      for _, bad in ipairs({
        1.5,
        0 / 0,
        math.huge,
        -math.huge,
        9223372036854775808.0,
        -9223372036854777856.0,
        1e20,
        "42",
        true,
      }) do
        local v, err = Schema.parse(bad, Schema.int())
        assert.is_nil(v)
        assert.is_string(err)
      end

      local low, low_err = Schema.parse(0, Schema.int({ min = 1, max = 5 }))
      assert.is_nil(low)
      assert.is_truthy(low_err:find(">= 1", 1, true))
      local high, high_err = Schema.parse(6, Schema.int({ min = 1, max = 5 }))
      assert.is_nil(high)
      assert.is_truthy(high_err:find("<= 5", 1, true))

      assert.has_error(function()
        Schema.int({ min = 1.5 })
      end)
      assert.has_error(function()
        Schema.int({ min = 5, max = 1 })
      end)
      assert.has_error(function()
        Schema.int({ min = 5, default = 2 })
      end)
    end)

    it("validates finite numbers and string options in trim -> nonempty -> pattern order", function()
      assert.are.equal(1.5, Schema.parse(1.5, Schema.num({ min = 0.5, max = 2.0 })))
      assert.is_nil(Schema.parse(0 / 0, Schema.num()))
      assert.is_nil(Schema.parse(math.huge, Schema.num()))
      assert.is_nil(Schema.parse(-math.huge, Schema.num()))
      assert.has_error(function()
        Schema.num({ min = math.huge })
      end)
      assert.has_error(function()
        Schema.num({ default = 0 / 0 })
      end)

      local str_spec = Schema.str({
        trim = true,
        nonempty = true,
        pattern = "^[a-z]+$",
        default = "  abc  ",
      })
      assert.are.equal("abc", str_spec.default)
      assert.are.equal("hello", Schema.parse("  hello  ", str_spec))
      local empty_res, empty_err = Schema.parse("   ", str_spec)
      assert.is_nil(empty_res)
      assert.is_truthy(empty_err:find("non-empty", 1, true))
      assert.is_nil(Schema.parse("  abc123  ", str_spec))

      assert.has_error(function()
        Schema.str({ pattern = "[invalid" })
      end)
      assert.has_error(function()
        Schema.str({ trim = true, nonempty = true, default = "   " })
      end)
    end)

    it("validates literal, enum, table, and any descriptors", function()
      assert.are.equal(false, Schema.parse(false, Schema.literal(false)))
      assert.are.equal(0, Schema.parse(-0.0, Schema.literal(0)))
      assert.is_nil(Schema.parse("v2", Schema.literal("v1")))
      assert.has_error(function()
        Schema.literal({})
      end)

      local enum_spec = Schema.enum({ false, "auto", 0 }, false)
      assert.are.equal(false, Schema.parse(false, enum_spec))
      assert.are.equal("auto", Schema.parse("auto", enum_spec))
      assert.are.equal(0, Schema.parse(-0.0, enum_spec))
      assert.is_nil(Schema.parse(true, enum_spec))
      assert.has_error(function()
        Schema.enum({})
      end)
      assert.has_error(function()
        Schema.enum({ "a", "b" }, "c")
      end)

      local enum_map_spec = Schema.enum({ BINARY = 0, FILENAME = 1, ENABLED = true }, 0)
      assert.are.equal(0, Schema.parse(0, enum_map_spec))
      assert.are.equal(0, Schema.parse(-0.0, enum_map_spec))
      assert.are.equal(true, Schema.parse(true, enum_map_spec))
      assert.is_nil(Schema.parse("BINARY", enum_map_spec))
      assert.has_error(function()
        Schema.enum({ BAD = {} })
      end)

      local t_def = { k = "v", [0] = "zero" }
      local t_spec = Schema.table(t_def)
      t_def.k = "mutated"
      local repaired_t = Schema.repair(nil, t_spec)
      assert.are.same({ k = "v", [0] = "zero" }, repaired_t)
      repaired_t.k = "changed"
      assert.are.equal("v", t_spec.default.k)
      assert.are.same({ [0] = "zero" }, Schema.parse({ [0] = "zero" }, Schema.table()))

      local any_false = Schema.any(false)
      assert.is_false(Schema.repair(nil, any_false))
      assert.are.equal("x", Schema.parse("x", Schema.any()))
      assert.are.equal(false, Schema.parse(false, Schema.any()))
      assert.is_nil(Schema.parse(nil, Schema.any()))
      assert.is_nil(Schema.parse(0 / 0, Schema.any()))
      assert.has_error(function()
        Schema.any(0 / 0)
      end)
      local rapidjson = require("rapidjson")
      assert.has_error(function()
        Schema.any(rapidjson.null)
      end)
    end)

    it("handles opt semantics across parse, repair, and rapidjson.null", function()
      local rapidjson = require("rapidjson")
      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)

      local opt_str = Schema.opt(Schema.str({ nonempty = true }))
      local v1, e1 = Schema.parse(nil, opt_str)
      assert.is_nil(v1)
      assert.is_nil(e1)
      local v2, e2 = Schema.parse(rapidjson.null, opt_str)
      assert.is_nil(v2)
      assert.is_nil(e2)
      local v3, e3 = Schema.parse("", opt_str)
      assert.is_nil(v3)
      assert.is_string(e3)

      local opt_def = Schema.opt(Schema.table(), { a = 1 })
      local d1 = Schema.parse(rapidjson.null, opt_def)
      local d2 = Schema.parse(nil, opt_def)
      assert.are.same({ a = 1 }, d1)
      assert.are_not.equal(d1, d2)

      local cfg = Schema.repair({ a = nil, b = nil, c = 123 }, {
        a = Schema.opt(Schema.str({ nonempty = true })),
        b = Schema.opt(Schema.str(), "def"),
        c = Schema.opt(Schema.str({ nonempty = true })),
      })
      assert.is_nil(cfg.a)
      assert.are.equal("def", cfg.b)
      assert.is_nil(cfg.c)
      assert.stub(warn_stub).was_called(1)

      local sub = { host = 123, extra = "keep" }
      local opt_rec = Schema.opt(Schema.record({
        host = Schema.str({ default = "localhost" }),
      }))
      local rep_sub = Schema.repair(sub, opt_rec)
      assert.are.equal(sub, rep_sub)
      assert.are.equal("localhost", sub.host)
      assert.are.equal("keep", sub.extra)
      assert.stub(warn_stub).was_called(2)

      assert.has_error(function()
        Schema.opt("not-a-descriptor")
      end)
      assert.has_error(function()
        Schema.opt(Schema.int({ min = 1 }), 0)
      end)
    end)

    it("handles union and custom descriptors without misinterpreting err strings", function()
      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)

      local u = Schema.union(Schema.int({ min = 1 }), Schema.literal("auto"))
      assert.are.equal(3, Schema.parse(3, u))
      assert.are.equal("auto", Schema.parse("auto", u))
      assert.is_nil(Schema.parse("bad", u))
      assert.has_error(function()
        Schema.repair("auto", u)
      end)
      assert.has_error(function()
        Schema.repair(nil, u)
      end)

      local opt_u = Schema.opt(u, "auto")
      local rep_u = Schema.repair("auto", opt_u)
      assert.are.equal("auto", rep_u)
      assert.stub(warn_stub).was_not_called()

      local bad_u = Schema.repair("bad", opt_u)
      assert.are.equal("auto", bad_u)
      assert.stub(warn_stub).was_called(1)

      warn_stub:clear()
      local opt_rec_union = Schema.opt(Schema.union(
        Schema.str(),
        Schema.record({ x = Schema.int({ default = 1 }) })
      ))
      local valid_rec = { x = 7, extra = "keep" }
      local rep_valid_rec = Schema.repair(valid_rec, opt_rec_union)
      assert.are.equal(valid_rec, rep_valid_rec)
      assert.are.equal(7, valid_rec.x)
      assert.are.equal("keep", valid_rec.extra)
      assert.stub(warn_stub).was_not_called()

      local bad_rec = { x = "bad", extra = "keep" }
      local rep_bad_rec = Schema.repair(bad_rec, opt_rec_union)
      assert.are.equal(bad_rec, rep_bad_rec)
      assert.are.equal(1, bad_rec.x)
      assert.are.equal("keep", bad_rec.extra)
      assert.stub(warn_stub).was_called(1)

      local rec_or_arr = Schema.opt(Schema.union(
        Schema.record({ x = Schema.int({ default = 1 }) }),
        Schema.array(Schema.int())
      ))
      assert.are.same({ 10, 20 }, Schema.repair({ 10, 20 }, rec_or_arr))
      assert.stub(warn_stub).was_called(1)

      local port_check = Schema.custom(function(v)
        return type(v) == "number" and v == 8080, "must be 8080"
      end)
      local pv, perr = Schema.parse(8080, port_check)
      assert.is_nil(perr)
      assert.are.equal(8080, pv)
      local bv, berr = Schema.parse(80, port_check)
      assert.is_nil(bv)
      assert.are.equal("must be 8080", berr)
      assert.is_nil(Schema.parse(nil, port_check))
    end)
  end)

  describe("containers, repair, parse, decodeJson, and filterArray", function()
    it("parses records with path errors, defaults to whitelist stripping, and supports strict/allow_unknown", function()
      local rapidjson = require("rapidjson")
      local spec = Schema.record({
        name = Schema.str({ nonempty = true }),
        port = Schema.opt(Schema.int({ min = 1, max = 65535 }), 443),
        ["x-meta"] = Schema.record({
          enabled = Schema.bool(),
        }),
      })

      local input = {
        name = "srv",
        port = rapidjson.null,
        ["x-meta"] = { enabled = false, drop_me = 1 },
        extra = "ignored",
      }
      local parsed, err = Schema.parse(input, spec)
      assert.is_nil(err)
      assert.are.same({
        name = "srv",
        port = 443,
        ["x-meta"] = { enabled = false },
      }, parsed)
      assert.are_not.equal(input, parsed)
      assert.are.equal("ignored", input.extra)

      local kept, kerr = Schema.parse({
        name = "srv",
        ["x-meta"] = { enabled = true, extra_in = "ok" },
        extra_top = 9,
        null_unknown = rapidjson.null,
      }, spec, { allow_unknown = true })
      assert.is_nil(kerr)
      assert.are.equal("ok", kept["x-meta"].extra_in)
      assert.are.equal(9, kept.extra_top)
      assert.is_nil(kept.null_unknown)

      local sres, serr = Schema.parse({
        name = "srv",
        ["x-meta"] = { enabled = true },
        extra_top = 9,
      }, spec, { strict = true })
      assert.is_nil(sres)
      assert.is_truthy(serr:find("extra_top", 1, true))

      local _, path_err = Schema.parse({
        name = "srv",
        ["x-meta"] = { enabled = "nope" },
      }, spec)
      assert.is_truthy(path_err:find('["x-meta"].enabled', 1, true))

      assert.has_error(function()
        Schema.parse({}, spec, { allow_unknown = true, strict = true })
      end)

      local allow_rec = Schema.record({ a = Schema.int() }, { allow_unknown = true })
      local kept_rec, rec_err = Schema.parse(
        { a = 1, extra = "keep" },
        allow_rec,
        { strict = true }
      )
      assert.is_nil(rec_err)
      assert.are.same({ a = 1, extra = "keep" }, kept_rec)

      local strict_rec = Schema.record({ a = Schema.int() }, { strict = true })
      local srec_val, srec_err = Schema.parse(
        { a = 1, extra = "keep" },
        strict_rec,
        { allow_unknown = true }
      )
      assert.is_nil(srec_val)
      assert.is_truthy(srec_err:find("unknown key", 1, true))

      local strip_rec = Schema.record({ a = Schema.int() }, { allow_unknown = false })
      local stripped_from_strict, st_err = Schema.parse(
        { a = 1, extra = "drop" },
        strip_rec,
        { strict = true }
      )
      assert.is_nil(st_err)
      assert.are.same({ a = 1 }, stripped_from_strict)
    end)

    it("enforces dense arrays and rejects sparse or keyed tables", function()
      local rapidjson = require("rapidjson")
      local arr_spec = Schema.array(Schema.int({ min = 1 }), { min_len = 1, max_len = 3 })
      assert.are.same({ 1, 2 }, Schema.parse({ 1.0, 2 }, arr_spec))

      for _, bad in ipairs({
        {},
        { 1, 2, 3, 4 },
        { 1, "bad" },
        { "a", extra = "k" },
        { [0] = 1, [1] = 2 },
        { [1] = 1, [3] = 3 },
        { [1000000000] = 1 },
        { 1, rapidjson.null, 3 },
      }) do
        local v, err = Schema.parse(bad, arr_spec)
        assert.is_nil(v)
        assert.is_string(err)
      end
      local opt_arr = Schema.array(Schema.opt(Schema.int()))
      local nil_elem, nil_err = Schema.parse({ 1, rapidjson.null }, opt_arr)
      assert.is_nil(nil_elem)
      assert.is_string(nil_err)
    end)

    it("validates map keys/values and rejects duplicate normalized keys", function()
      local rapidjson = require("rapidjson")
      local mspec = Schema.map(
        Schema.str({ trim = true, nonempty = true }),
        Schema.opt(Schema.int({ min = 0 }))
      )
      local out, err = Schema.parse({
        [" a "] = 1.0,
        b = rapidjson.null,
      }, mspec)
      assert.is_nil(err)
      assert.are.same({ a = 1 }, out)

      local dup, derr = Schema.parse({ [" a "] = 1, a = 2 }, mspec)
      assert.is_nil(dup)
      assert.is_truthy(derr:find("duplicate normalized map key", 1, true))

      local nil_dup_spec = Schema.map(Schema.str({ trim = true }), Schema.opt(Schema.str()))
      local nil_dup, nil_derr = Schema.parse({ [" a "] = rapidjson.null, ["a"] = "ok" }, nil_dup_spec)
      assert.is_nil(nil_dup)
      assert.is_truthy(nil_derr:find("duplicate normalized map key", 1, true))

      local bad_k, kerr = Schema.parse({ ["   "] = 1 }, mspec)
      assert.is_nil(bad_k)
      assert.is_string(kerr)
    end)

    it("repairs hybrid settings in-place, handles cycles, and detects cyclic specs", function()
      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)

      local spec = {
        ratio = 1, -- bare number allows float in repair
        mode = Schema.enum({ "prompt", "auto", "disable" }, "prompt"),
        custom_server = Schema.opt(Schema.str({ nonempty = true, trim = true })),
        retries = Schema.int({ min = 0, max = 5, default = 2 }),
        nested = {
          enabled = true,
          tags = Schema.array(Schema.str()),
        },
      }
      local dest = {
        ratio = 1.5,
        mode = "bogus",
        custom_server = "   ",
        retries = 99,
        extra_keep = "stay",
        nested = {
          enabled = false,
          tags = { "ok", 123 },
        },
      }
      local r1, r2 = Schema.repair(dest, spec)
      assert.are.equal(dest, r1)
      assert.is_nil(r2)
      assert.are.equal(1, select("#", Schema.repair({ nested = {} }, { nested = {} })))
      assert.are.equal(1.5, dest.ratio)
      assert.are.equal("prompt", dest.mode)
      assert.is_nil(dest.custom_server)
      assert.are.equal(2, dest.retries)
      assert.are.equal("stay", dest.extra_keep)
      assert.is_false(dest.nested.enabled)
      assert.are.same({}, dest.nested.tags)
      assert.stub(warn_stub).was_called(4)

      local cyclic_dest = {}
      cyclic_dest.sub = cyclic_dest
      assert.are.equal(cyclic_dest, Schema.repair(cyclic_dest, { sub = { a = 1 } }))
      assert.are.equal(1, cyclic_dest.a)

      local cyclic_spec = {}
      cyclic_spec.sub = cyclic_spec
      assert.has_error(function()
        Schema.repair({}, cyclic_spec)
      end)
      assert.has_error(function()
        Schema.repair(nil, { sub = { bad = 0 / 0 } })
      end)
      assert.has_error(function()
        Schema.repair({}, { bad_fn = function() end })
      end)
      assert.has_error(function()
        Schema.repair({}, { font_size = Schema.int({ min = 1 }) })
      end)
      assert.has_error(function()
        Schema.repair({ font_size = 12 }, { font_size = Schema.int({ min = 1 }) })
      end)
      for _, missing_default_spec in ipairs({
        Schema.bool(),
        Schema.int(),
        Schema.num(),
        Schema.str(),
        Schema.enum({ "a", "b" }),
        Schema.custom(function()
          return true
        end),
        Schema.any(),
      }) do
        assert.has_error(function()
          Schema.repair({}, { field = missing_default_spec })
        end)
      end

      local arr_extra = Schema.repair(
        { { x = 1, extra = "keep" } },
        Schema.array(Schema.record({ x = Schema.int({ default = 1 }) }))
      )
      assert.are.same({ { x = 1, extra = "keep" } }, arr_extra)

      local parse_cyclic = {}
      parse_cyclic.sub = parse_cyclic
      local parse_cyclic_spec = Schema.record({
        sub = Schema.record({
          sub = Schema.int(),
        }),
      })
      local pr, perr = Schema.parse(parse_cyclic, parse_cyclic_spec)
      assert.is_nil(pr)
      assert.is_truthy(perr:find("cyclic table", 1, true))

      local arr_cyclic = {}
      arr_cyclic[1] = arr_cyclic
      local apr, aperr = Schema.parse(arr_cyclic, Schema.array(Schema.array(Schema.int())))
      assert.is_nil(apr)
      assert.is_truthy(aperr:find("cyclic table", 1, true))

      local shared_leaf = { count = 7 }
      local dag_ok, dag_err = Schema.parse(
        { first = shared_leaf, second = shared_leaf },
        Schema.record({
          first = Schema.record({ count = Schema.int() }),
          second = Schema.record({ count = Schema.int() }),
        })
      )
      assert.is_nil(dag_err)
      assert.are.same({ first = { count = 7 }, second = { count = 7 } }, dag_ok)

      warn_stub:clear()
      local mrep_spec = Schema.map(
        Schema.str({ trim = true, nonempty = true }),
        Schema.int({ min = 0, default = 1 })
      )
      local map_dest = {
        [" a "] = 5,
        ["   "] = 9,
        bad_val = -2,
        [123] = 4,
      }
      local mret = Schema.repair(map_dest, mrep_spec)
      assert.are.equal(map_dest, mret)
      assert.are.same({ a = 5, bad_val = 1 }, map_dest)
      assert.stub(warn_stub).was_called(3)
      assert.are.same({}, Schema.repair("bad-map", mrep_spec))
      assert.stub(warn_stub).was_called(4)

      warn_stub:clear()
      local canon_bad = Schema.repair({ ["a"] = "bad", [" a "] = 42 }, mrep_spec)
      assert.are.same({ a = 1 }, canon_bad)
      assert.stub(warn_stub).was_called(2)

      warn_stub:clear()
      local dup_bad_val = Schema.repair({ ["a"] = 42, [" a "] = "bad" }, mrep_spec)
      assert.are.same({ a = 42 }, dup_bad_val)
      assert.stub(warn_stub).was_called(1)

      warn_stub:clear()
      local rapidjson = require("rapidjson")
      local opt_map_spec = Schema.map(Schema.str({ trim = true }), Schema.opt(Schema.int()))
      local null_canon = Schema.repair({ ["a"] = rapidjson.null, [" a "] = 42 }, opt_map_spec)
      assert.are.same({}, null_canon)
      assert.stub(warn_stub).was_called(1)

      warn_stub:clear()
      local sorted_rekey = Schema.repair({ [" a "] = 10, ["  a  "] = 20 }, mrep_spec)
      assert.are.same({ a = 20 }, sorted_rekey)
      assert.stub(warn_stub).was_called(1)
    end)

    it("decodes JSON safely via Schema.decodeJson", function()
      local spec = Schema.record({
        token = Schema.str({ nonempty = true }),
        note = Schema.opt(Schema.str()),
      })

      local v1, e1 = Schema.decodeJson(123, spec)
      assert.is_nil(v1)
      assert.is_string(e1)

      local v2, e2 = Schema.decodeJson("{bad json", spec)
      assert.is_nil(v2)
      assert.is_string(e2)

      local v3, e3 = Schema.decodeJson(
        '{"token":"abc","note":null,"extra":1}',
        spec,
        { decode_opts = { null_as_nil = false } }
      )
      assert.is_nil(e3)
      assert.are.same({ token = "abc" }, v3)
    end)

    it("salvages valid elements in Schema.filterArray and rejects non-tables", function()
      local warn_stub = stub(logger, "warn")
      finally(function()
        warn_stub:revert()
      end)

      local spec = Schema.record({
        id = Schema.int({ min = 1 }),
        name = Schema.str({ nonempty = true }),
      })

      local bad_t, bad_err = Schema.filterArray("not-a-table", spec)
      assert.is_nil(bad_t)
      assert.is_string(bad_err)
      local nil_t, nil_err = Schema.filterArray(nil, spec)
      assert.is_nil(nil_t)
      assert.is_string(nil_err)

      local raw = {
        { id = 1, name = "first", extra = "strip" },
        { id = -5, name = "bad_id" },
        [4] = { id = 2, name = "fourth" },
        junk = "drop",
      }
      local filtered, ferr = Schema.filterArray(raw, spec)
      assert.is_nil(ferr)
      assert.are.same({
        { id = 1, name = "first" },
        { id = 2, name = "fourth" },
      }, filtered)
      assert.stub(warn_stub).was_called(3)
    end)

    it("guards constant tables recursively via Schema.const without breaking iteration or Schema.enum", function()
      local raw = {
        mode = { fast = "fast", slow = "slow" },
        arr = { "alpha", "beta" },
      }
      local chained = Schema.const(raw, "Cfg")
      assert.are.equal(raw, chained)
      assert.are.equal("fast", raw.mode.fast)
      assert.are.equal(2, #raw.arr)

      local seen_arr = {}
      for _, v in ipairs(raw.arr) do
        seen_arr[#seen_arr + 1] = v
      end
      assert.are.same({ "alpha", "beta" }, seen_arr)

      local iter, state, idx = ipairs(raw.arr)
      local step_arr = {}
      while true do
        local next_idx, val = iter(state, idx)
        if next_idx == nil then
          break
        end
        idx = next_idx
        step_arr[#step_arr + 1] = val
      end
      assert.are.same({ "alpha", "beta" }, step_arr)

      local ok_oob, err_oob = pcall(function()
        return raw.arr[3]
      end)
      assert.is_false(ok_oob)
      assert.is_truthy(err_oob:find('Cfg.arr: undefined key "3"', 1, true))

      local keys = {}
      for k in pairs(raw.mode) do
        keys[k] = true
      end
      assert.are.same({ fast = true, slow = true }, keys)

      local ok_read, err_read = pcall(function()
        return raw.mode.missing_field
      end)
      assert.is_false(ok_read)
      assert.is_truthy(err_read:find('Cfg.mode: undefined key "missing_field"', 1, true))

      local ok_root, err_root = pcall(function()
        return raw.missing_root
      end)
      assert.is_false(ok_root)
      assert.is_truthy(err_root:find('Cfg: undefined key "missing_root"', 1, true))

      local ok_write, err_write = pcall(function()
        raw.mode.extra = 1
      end)
      assert.is_false(ok_write)
      assert.is_truthy(err_write:find('Cfg.mode: cannot add key "extra"', 1, true))

      local mode_spec = Schema.enum(raw.mode, raw.mode.fast)
      local valid_mode, valid_err = Schema.parse("slow", mode_spec)
      assert.is_nil(valid_err)
      assert.are.equal("slow", valid_mode)
      local invalid_mode, invalid_err = Schema.parse("unknown", mode_spec)
      assert.is_nil(invalid_mode)
      assert.is_string(invalid_err)

      local existing_mt = { __index = function() return "from_obj" end }
      local custom_obj = setmetatable({ a = 1 }, existing_mt)
      local dag_leaf = { count = 3 }
      local cyclic = { obj = custom_obj, leaf1 = dag_leaf, leaf2 = dag_leaf }
      cyclic.self = cyclic
      Schema.const(cyclic, "Cyclic")
      assert.are.equal(existing_mt, getmetatable(custom_obj))
      assert.are.equal("from_obj", cyclic.obj.missing_ok)
      assert.are.equal(3, cyclic.self.leaf1.count)
      assert.has_error(function()
        return cyclic.leaf2.typo
      end)

      local hybrid = Schema.const({
        count = Schema.int(),
        nested = { mode = "a" },
      }, "Hybrid")
      assert.is_nil(getmetatable(hybrid.count))
      local parsed_count, count_err = Schema.parse(5, hybrid.count)
      assert.is_nil(count_err)
      assert.are.equal(5, parsed_count)
      assert.has_error(function()
        return hybrid.nested.typo
      end)

      assert.has_error(function()
        Schema.const(Schema.int(), "BadDesc")
      end)
      assert.has_error(function()
        Schema.const("not-a-table", "Bad")
      end)
      assert.has_error(function()
        Schema.const({}, "")
      end)
      assert.has_error(function()
        Schema.const(raw, "Again")
      end)
    end)
  end)
end)
