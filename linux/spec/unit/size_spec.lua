describe("Size module", function()
  local Size
  setup(function()
    require("commonrequire")
    Size = require("ui/size")
  end)
  describe("should get size", function()
    it("for window border", function()
      assert.is_true(Size.border.window >= 1)
    end)
  end)
  it("fails fast on undefined reads and writes even when debug is off", function()
    local dbg = require("dbg")
    dbg:turnOff()
    Size = package.reload("ui/size")

    assert.is_false(dbg.is_on)
    local ok_root, err_root = pcall(function()
      return Size.supercalifragilisticexpialidocious
    end)
    assert.is_false(ok_root)
    assert.is_truthy(
      err_root:find('Size: undefined key "supercalifragilisticexpialidocious"', 1, true)
    )

    local ok_nested, err_nested = pcall(function()
      return Size.border.supercalifragilisticexpialidocious
    end)
    assert.is_false(ok_nested)
    assert.is_truthy(
      err_nested:find(
        'Size.border: undefined key "supercalifragilisticexpialidocious"',
        1,
        true
      )
    )

    local ok_write, err_write = pcall(function()
      Size.span.vertical_small = 1
    end)
    assert.is_false(ok_write)
    assert.is_truthy(
      err_write:find('Size.span: cannot add key "vertical_small"', 1, true)
    )

    for _, group in pairs(Size) do
      assert.is_nil(rawget(group, "_name"))
    end
  end)
end)
