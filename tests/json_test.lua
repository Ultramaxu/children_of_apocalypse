-- Spec: JSON for the bridge (COA/lib/Json.lua), in plain Lua so the Java
-- side only ever moves strings.
local Json = require "COA/lib/Json"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Half a surrogate pair: UTF-8 bytes in Lua 5.1, one UTF-16 unit in the game's Lua.
local UTF16 = #"\195\169" == 1
local HIGH = UTF16 and string.char(0xD800) or "\237\160\128"
local LOW = UTF16 and string.char(0xDC00) or "\237\176\128"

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

describe("json: edges", function()
  it("an array marker with nothing in it", function()
    eq(Json.encode(Json.array()), "[]")
  end)

  it("numbers JSON cannot hold become null", function()
    eq(Json.encode(0 / 0), "null")
    eq(Json.encode(math.huge), "null")
    eq(Json.encode(-math.huge), "null")
  end)

  it("empty arrays and objects", function()
    eq(Json.encode(Json.decode("[]")), "[]")
    eq(Json.decode("{}"), {})
    eq(Json.decode('{"a":[],"b":1}'), { a = {}, b = 1 })
  end)

  it("\\u escapes to UTF-8, at each length's edges", function()
    eq(Json.decode('"\\u007f"'), "\127", "1 byte")
    eq(Json.decode('"\\u0080"'), "\194\128", "2 bytes")
    eq(Json.decode('"\\u07ff"'), "\223\191")
    eq(Json.decode('"\\u0800"'), "\224\160\128", "3 bytes")
    eq(Json.decode('"\\u20ac"'), "\226\130\172", "the euro sign")
    eq(Json.decode('"\\uffff"'), "\239\191\191")
  end)

  it("surrogate pairs to 4-byte UTF-8", function()
    eq(Json.decode('"\\ud800\\udc00"'), "\240\144\128\128", "U+10000")
    eq(Json.decode('"\\ud83d\\ude00"'), "\240\159\152\128", "U+1F600")
    eq(Json.decode('"\\udbff\\udfff"'), "\244\143\191\191", "U+10FFFF")
    eq(Json.decode('"\\ud83d\\ude00!"'), "\240\159\152\128!", "and what follows")
  end)

  it("a lone or unpaired surrogate is kept as it is", function()
    eq(Json.decode('"\\ud800x"'), HIGH .. "x", "lone")
    eq(Json.decode('"\\ud800\\u0041"'), HIGH .. "A", "followed by another escape")
    eq(Json.decode('"\\udc00"'), LOW, "a low one alone")
  end)

  it("says what is wrong, in words", function()
    local _, err = Json.decode("{}x")
    eq(err, "trailing characters at 3")
  end)
end)

describe("json: what pairs with what", function()
  it("only a high surrogate pairs, and only with a low one", function()
    eq(Json.decode('"\\u0041\\udc00"'), "A" .. LOW, "not a high one first")
    eq(Json.decode('"\\uffff\\udc00"'), "\239\191\191" .. LOW, "past the high ones")
  end)
end)
