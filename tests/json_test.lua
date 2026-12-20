-- Spec: JSON for the bridge (COA/lib/Json.lua), in plain Lua so the Java
-- side only ever moves strings.
local Json = require "COA/lib/Json"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

describe("json: encode", function()
  it("scalars", function()
    eq(Json.encode(true), "true")
    eq(Json.encode(false), "false")
    eq(Json.encode(nil), "null")
    eq(Json.encode(42), "42")
    eq(Json.encode(-3.5), "-3.5")
    eq(Json.encode(0.1), "0.1")
  end)

  it("strings, escaped", function()
    eq(Json.encode('say "hi"\n\\ok\t'), '"say \\"hi\\"\\n\\\\ok\\t"')
    eq(Json.encode("\1"), '"\\u0001"')
  end)

  it("lists as arrays", function()
    eq(Json.encode({ 1, "a", true }), '[1,"a",true]')
  end)

  it("tables as objects, keys sorted", function()
    eq(Json.encode({ b = 1, a = { c = "x" } }), '{"a":{"c":"x"},"b":1}')
  end)

  it("an empty table as an empty object, or array when asked", function()
    eq(Json.encode({}), "{}")
    eq(Json.encode(Json.array({})), "[]")
  end)
end)

describe("json: decode", function()
  it("scalars", function()
    eq(Json.decode("true"), true)
    eq(Json.decode("false"), false)
    eq(Json.decode("42"), 42)
    eq(Json.decode("-3.5e2"), -350)
    eq(Json.decode('"hi"'), "hi")
  end)

  it("escapes, including unicode", function()
    eq(Json.decode('"a\\"b\\\\c\\nd\\u00e9"'), 'a"b\\c\nd\195\169')
  end)

  it("objects and arrays, with whitespace", function()
    eq(Json.decode(' { "action" : "say", "args" : { "text" : "hi" }, "ids" : [ 1 , 2 ] } '),
       { action = "say", args = { text = "hi" }, ids = { 1, 2 } })
  end)

  it("null becomes nil", function()
    eq(Json.decode('{"a":null,"b":1}'), { b = 1 })
  end)

  it("round-trips", function()
    local v = { id = 7, type = "hello", data = { list = { 1, 2, 3 }, name = "Théo", ok = true } }
    eq(Json.decode(Json.encode(v)), v)
  end)

  it("reports bad input instead of throwing", function()
    local v, err = Json.decode('{"a":')
    eq(v, nil, "value")
    truthy(err, "error message")
    local v2, err2 = Json.decode('{"a":1} trailing')
    eq(v2, nil, "trailing junk")
    truthy(err2)
  end)
end)
