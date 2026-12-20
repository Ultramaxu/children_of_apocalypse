-- Plain Lua 5.1 test runner for the pure domain code (no Project Zomboid).
-- Usage: lua5.1 tests/run.lua            (from the repo root)
package.path = "ChildrenOfApocalypse/42/media/lua/shared/?.lua;tests/?.lua;" .. package.path

local T = { passed = 0, failed = 0, current = "" }
_G.T = T

function T.describe(name, fn) T.current = name; fn() end

function T.it(name, fn)
  local ok, err = pcall(fn)
  if ok then
    T.passed = T.passed + 1
  else
    T.failed = T.failed + 1
    print("FAIL  " .. T.current .. ": " .. name .. "\n      " .. tostring(err))
  end
end

local function show(v)
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    local val = v[k] ~= nil and v[k] or v[tonumber(k)]
    parts[#parts + 1] = k .. "=" .. show(val)
  end
  return "{" .. table.concat(parts, ", ") .. "}"
end
T.show = show

function T.eq(actual, expected, what)
  if show(actual) ~= show(expected) then
    error((what and (what .. ": ") or "") .. "expected " .. show(expected) .. ", got " .. show(actual), 2)
  end
end

function T.truthy(v, what) if not v then error((what or "value") .. " should be true", 2) end end
function T.falsy(v, what) if v then error((what or "value") .. " should be false, got " .. show(v), 2) end end

local files = {}
local p = io.popen("ls tests/*_test.lua 2>/dev/null")
for f in p:lines() do files[#files + 1] = f end
p:close()
for _, f in ipairs(files) do dofile(f) end

print(string.format("%d passed, %d failed", T.passed, T.failed))
os.exit(T.failed == 0 and 0 or 1)
