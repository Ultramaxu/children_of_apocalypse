-- COA_Dev.lua
-- Dev only: runs Lua sent to the Java dev server (DevServer.java), one
-- request per tick, on the game's own Lua thread. Does nothing when the
-- Java half or the dev server is off.

-- Kahlua has no table.maxn or table.pack, so count the values ourselves.
local function pack(...) return { n = select("#", ...), ... } end

local function run(code)
  local loaded = pack(pcall(loadstring, code))
  if not loaded[1] then return "compile error: " .. tostring(loaded[2]) end
  local fn = loaded[2]
  if not fn then return "compile error: " .. tostring(loaded[3]) end
  local r = pack(pcall(fn))
  if not r[1] then return "error: " .. tostring(r[2]) end
  if r.n < 2 then return "nil" end
  local parts = {}
  for i = 2, r.n do parts[#parts + 1] = tostring(r[i]) end
  return table.concat(parts, "\t")
end

Events.OnTick.Add(function()
  if not coaDevNext then return end
  local code = coaDevNext()
  if code then
    local ok, result = pcall(run, code)
    coaDevDone(ok and result or ("dev runner failed: " .. tostring(result)))
  end
end)
