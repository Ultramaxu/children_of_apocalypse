-- COA/lib/Json.lua
-- JSON encode/decode in plain Lua (5.1 and PZ's Kahlua), for the bridge to
-- the mind: the Java side only moves strings.
--   Json.encode(value) -> string   tables: a list (1..n, nothing else) is an
--                                  array, anything else an object (keys
--                                  sorted); an empty table is {} unless
--                                  wrapped in Json.array
--   Json.decode(text)  -> value | nil, error   (null becomes nil)

COA = COA or {}
COA.Lib = COA.Lib or {}

local Json = {}

local ARRAY = {}  -- metatable marking a table as an array (for empty ones)

function Json.array(t)
  return setmetatable(t or {}, ARRAY)
end

-- Encode ---------------------------------------------------------------------

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
                  ["\b"] = "\\b", ["\f"] = "\\f" }

local function encodeString(s)
  local out = {}
  for i = 1, #s do
    local ch = s:sub(i, i)
    local b = s:byte(i)
    if ESCAPES[ch] then
      out[#out + 1] = ESCAPES[ch]
    elseif b < 32 then
      out[#out + 1] = string.format("\\u%04x", b)
    else
      out[#out + 1] = ch
    end
  end
  return '"' .. table.concat(out) .. '"'
end

local function isList(t)
  local n = #t
  if n == 0 then return getmetatable(t) == ARRAY end
  local count = 0
  for _ in pairs(t) do count = count + 1 end
  return count == n
end

local encode

local function encodeTable(t)
  local parts = {}
  if isList(t) then
    for i = 1, #t do parts[i] = encode(t[i]) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for i, k in ipairs(keys) do
    local v = t[k]
    if v == nil then v = t[tonumber(k)] end
    parts[i] = encodeString(k) .. ":" .. encode(v)
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

encode = function(v)
  local kind = type(v)
  if v == nil then return "null" end
  if kind == "boolean" then return v and "true" or "false" end
  if kind == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    return string.format("%.14g", v)
  end
  if kind == "string" then return encodeString(v) end
  if kind == "table" then return encodeTable(v) end
  error("cannot encode a " .. kind)
end

function Json.encode(v)
  return encode(v)
end

-- Decode ---------------------------------------------------------------------

-- The game's Lua has UTF-16 strings, as \u escapes are: this is one letter there,
-- and two bytes in Lua 5.1.
local UTF16 = #"\195\169" == 1

local function utf8(code)
  if code < 0x80 then return string.char(code) end
  if code < 0x800 then
    return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
  end
  if code < 0x10000 then
    return string.char(0xE0 + math.floor(code / 0x1000), 0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
  end
  return string.char(0xF0 + math.floor(code / 0x40000), 0x80 + math.floor(code / 0x1000) % 0x40,
                     0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
end

local Decoder = {}
Decoder.__index = Decoder

function Decoder:fail(msg)
  error({ json = msg .. " at " .. self.i }, 0)
end

function Decoder:skip()
  local _, e = self.s:find("^[ \n\r\t]*", self.i)
  self.i = e + 1
end

function Decoder:peek() return self.s:sub(self.i, self.i) end

function Decoder:literal(word, value)
  if self.s:sub(self.i, self.i + #word - 1) ~= word then self:fail("bad literal") end
  self.i = self.i + #word
  return value
end

function Decoder:number()
  local s, e = self.s:find("^-?%d+%.?%d*[eE]?[-+]?%d*", self.i)
  if not s then self:fail("bad number") end
  local n = tonumber(self.s:sub(s, e))
  if n == nil then self:fail("bad number") end
  self.i = e + 1
  return n
end

function Decoder:string()
  self.i = self.i + 1 -- the opening quote
  local out = {}
  while true do
    local ch = self:peek()
    if ch == "" then self:fail("unterminated string") end
    if ch == '"' then
      self.i = self.i + 1
      return table.concat(out)
    end
    if ch == "\\" then
      local esc = self.s:sub(self.i + 1, self.i + 1)
      local simple = ({ ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" })[esc]
      if simple then
        out[#out + 1] = simple
        self.i = self.i + 2
      elseif esc == "u" then
        local code = tonumber(self.s:sub(self.i + 2, self.i + 5), 16)
        if not code then self:fail("bad \\u escape") end
        self.i = self.i + 6
        if not UTF16 and code >= 0xD800 and code <= 0xDBFF and self.s:sub(self.i, self.i + 1) == "\\u" then
          local low = tonumber(self.s:sub(self.i + 2, self.i + 5), 16)
          if low and low >= 0xDC00 and low <= 0xDFFF then
            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
            self.i = self.i + 6
          end
        end
        out[#out + 1] = UTF16 and string.char(code) or utf8(code)
      else
        self:fail("bad escape")
      end
    else
      out[#out + 1] = ch
      self.i = self.i + 1
    end
  end
end

function Decoder:array()
  self.i = self.i + 1
  local list = {}
  self:skip()
  if self:peek() == "]" then
    self.i = self.i + 1
    return Json.array(list)
  end
  while true do
    list[#list + 1] = self:value()
    self:skip()
    local ch = self:peek()
    self.i = self.i + 1
    if ch == "]" then return list end
    if ch ~= "," then self:fail("expected , or ]") end
  end
end

function Decoder:object()
  self.i = self.i + 1
  local obj = {}
  self:skip()
  if self:peek() == "}" then
    self.i = self.i + 1
    return obj
  end
  while true do
    self:skip()
    if self:peek() ~= '"' then self:fail("expected a key") end
    local key = self:string()
    self:skip()
    if self:peek() ~= ":" then self:fail("expected :") end
    self.i = self.i + 1
    obj[key] = self:value()
    self:skip()
    local ch = self:peek()
    self.i = self.i + 1
    if ch == "}" then return obj end
    if ch ~= "," then self:fail("expected , or }") end
  end
end

function Decoder:value()
  self:skip()
  local ch = self:peek()
  if ch == "{" then return self:object() end
  if ch == "[" then return self:array() end
  if ch == '"' then return self:string() end
  if ch == "t" then return self:literal("true", true) end
  if ch == "f" then return self:literal("false", false) end
  if ch == "n" then return self:literal("null", nil) end
  if ch == "-" or ch:find("%d") then return self:number() end
  self:fail("unexpected '" .. ch .. "'")
end

function Json.decode(text)
  if type(text) ~= "string" then return nil, "not a string" end
  local d = setmetatable({ s = text, i = 1 }, Decoder)
  local ok, result = pcall(function()
    local v = d:value()
    d:skip()
    if d.i <= #d.s then d:fail("trailing characters") end
    return v
  end)
  if ok then return result end
  return nil, type(result) == "table" and result.json or tostring(result)
end

COA.Lib.Json = Json
return Json
