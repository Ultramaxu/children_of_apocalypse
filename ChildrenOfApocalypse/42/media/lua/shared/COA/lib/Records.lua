-- COA/lib/Records.lua
-- Versioned records with migrations (docs/records.md): everything the mod
-- saves goes in an envelope { apiVersion, kind, metadata, spec }, and older
-- records are migrated step by step on read. Pure Lua (5.1 and Kahlua).
--
--   local r = Records.new()
--   r:register("ChildMood", { current = "coa/v1", migrations = {
--     ["coa/v0"] = { to = "coa/v1", migrate = function(spec) return spec end } } })
--   saved = r:wrap("ChildMood", spec, nowMs)
--   spec, err = r:read("ChildMood", saved)   -- nil, nil: nothing saved yet

COA = COA or {}
COA.Lib = COA.Lib or {}

local Records = {}
Records.__index = Records

Records.LEGACY = "coa/v0" -- data saved before records existed

local function versionNumber(v)
  return tonumber(tostring(v):match("^coa/v(%d+)$"))
end

function Records.new()
  return setmetatable({ kinds = {} }, Records)
end

-- kind: a name; def: { current = "coa/vN", migrations = { [from] = { to, migrate } } }
function Records:register(kind, def)
  assert(versionNumber(def.current), "records: bad current version for " .. kind)
  self.kinds[kind] = { current = def.current, migrations = def.migrations or {} }
end

function Records:wrap(kind, spec, savedAt)
  local def = self.kinds[kind]
  if not def then error("records: unknown kind " .. tostring(kind), 2) end
  return { apiVersion = def.current, kind = kind, metadata = { savedAt = savedAt }, spec = spec }
end

-- The spec of a saved record at the current version, migrating as needed.
-- Returns spec | nil, error. Nothing saved (nil): nil and no error.
function Records:read(kind, saved)
  if saved == nil then return nil, nil end
  local def = self.kinds[kind]
  if not def then return nil, "records: unknown kind " .. tostring(kind) end
  if type(saved) ~= "table" then return nil, "records: " .. kind .. " is not a table" end

  local version, spec = saved.apiVersion, saved.spec
  if version == nil then
    version, spec = Records.LEGACY, saved -- from before records: the table is the spec
  elseif saved.kind ~= kind then
    return nil, "records: expected " .. kind .. ", found " .. tostring(saved.kind)
  end

  local n, current = versionNumber(version), versionNumber(def.current)
  if not n then return nil, "records: bad version " .. tostring(version) .. " for " .. kind end
  if n > current then
    return nil, "records: " .. kind .. " " .. version .. " is newer than this mod (" .. def.current .. ")"
  end

  local steps = 0
  while version ~= def.current do
    local step = def.migrations[version]
    if not step then return nil, "records: no migration for " .. kind .. " from " .. version end
    local ok, result = pcall(step.migrate, spec)
    if not ok then return nil, "records: migrating " .. kind .. " from " .. version .. ": " .. tostring(result) end
    version, spec = step.to, result
    steps = steps + 1
    if steps > 100 then return nil, "records: migration loop for " .. kind end
  end
  return spec, nil
end

COA.Lib.Records = Records
return Records
