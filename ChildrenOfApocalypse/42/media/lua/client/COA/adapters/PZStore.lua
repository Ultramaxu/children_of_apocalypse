-- COA/adapters/PZStore.lua
-- Store adapter: the child's data in the save's global ModData, as versioned
-- records (docs/records.md, COA/lib/Records.lua). His body is saved
-- separately, by Java NpcStore.
--
-- ModData "COA_Child" = {
--   orders   = ChildOrders record    his orders
--   mood     = ChildMood record      alert, hope (and its day: COA/domain/Hope), hardship, clearings (COA/domain/Clearing)
--   identity = ChildIdentity record  this save's id, the child's sex and name, the save's town
--   places   = ChildPlaces record    his home and areas to avoid (COA/domain/Places)
--   rules    = HouseRules record     what the player told him about home (COA/domain/HouseRules)
--   mom      = ChildMom record       who his mom is, and where (COA/domain/Mom)
-- }
-- A record from a newer mod is refused: not read, and never overwritten.

require "COA/lib/Records"
require "COA/domain/ChildBody"

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local Records = COA.Lib.Records
local ChildBody = COA.Domain.ChildBody
local KEY = "COA_Child"

local function same(spec) return spec end

local records = Records.new()
records:register("ChildOrders", { current = "coa/v1", migrations = {
  ["coa/v0"] = { to = "coa/v1", migrate = same },          -- the bare orders table
} })
records:register("ChildMood", { current = "coa/v1", migrations = {
  ["coa/v0"] = { to = "coa/v1", migrate = same },          -- the bare mood table
} })
records:register("ChildPlaces", { current = "coa/v1", migrations = {} })
records:register("HouseRules", { current = "coa/v1", migrations = {} })
records:register("ChildMom", { current = "coa/v1", migrations = {} })
records:register("ChildIdentity", { current = "coa/v1", migrations = {
  -- the loose name and town fields of ModData "COA_Child"
  ["coa/v0"] = { to = "coa/v1", migrate = function(s) return { name = s.name, town = s.town } end },
} })

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end -- deep: places nest
  return c
end

-- A new save id: wall-clock ms and a random part (no math.random in Kahlua).
local function newSaveId()
  local r = ZombRand and ZombRand(1000000) or 0
  return string.format("%d-%06d", getTimestampMs(), r)
end

local PZStore = {}
PZStore.__index = PZStore

-- log: function(message)
function PZStore.new(log)
  return setmetatable({ log = log or function() end, refused = {}, checked = {} }, PZStore)
end

function PZStore:read(field, kind, saved)
  local spec, err = records:read(kind, saved)
  if err then
    self.refused[field] = true
    self.log("store: " .. err .. " (left as it is)")
    return nil
  end
  return spec and copy(spec) or nil
end

function PZStore:load(field, kind)
  self.checked[field] = true
  return self:read(field, kind, ModData.getOrCreate(KEY)[field])
end

-- spec nil: forget it. Refused (newer) records are never overwritten.
function PZStore:save(field, kind, spec)
  local data = ModData.getOrCreate(KEY)
  if not self.checked[field] then self:load(field, kind) end
  if self.refused[field] then return end
  data[field] = spec and records:wrap(kind, copy(spec), getTimestampMs()) or nil
end

function PZStore:loadOrders() return self:load("orders", "ChildOrders") end
function PZStore:saveOrders(orders) self:save("orders", "ChildOrders", orders) end
function PZStore:loadMood() return self:load("mood", "ChildMood") end
function PZStore:saveMood(mood) self:save("mood", "ChildMood", mood) end

function PZStore:loadPlaces() return self:load("places", "ChildPlaces") end
function PZStore:savePlaces(places) self:save("places", "ChildPlaces", places) end

function PZStore:loadHouseRules() return self:load("rules", "HouseRules") end
function PZStore:saveHouseRules(rules) self:save("rules", "HouseRules", rules) end

function PZStore:loadMom() return self:load("mom", "ChildMom") end
function PZStore:saveMom(mom) self:save("mom", "ChildMom", mom) end

-- The child's identity in this save: { saveId, sex, name, town }. Before records the name
-- and town were loose fields; they are read as coa/v0.
function PZStore:loadIdentity()
  local data = ModData.getOrCreate(KEY)
  if data.identity == nil and (data.name ~= nil or data.town ~= nil) then
    self.checked.identity = true
    return self:read("identity", "ChildIdentity", { name = data.name, town = data.town })
  end
  return self:load("identity", "ChildIdentity")
end

function PZStore:saveIdentity(identity)
  self:save("identity", "ChildIdentity", identity)
  local data = ModData.getOrCreate(KEY)
  if data.identity ~= nil then data.name, data.town = nil, nil end -- migrated: drop the loose fields
end

-- The identity, with a save id given the first time (and kept).
function PZStore:identity()
  local id = self:loadIdentity() or {}
  if not id.saveId and not self.refused.identity then
    id.saveId = newSaveId()
    self:saveIdentity(id)
  end
  return id
end

-- nil: none was spawned yet, or before there was a choice.
function PZStore:loadSex() return self:identity().sex end

-- A son ("boy") or a daughter ("girl"). Another child does not keep the name.
function PZStore:saveSex(sex)
  local id = self:identity()
  if ChildBody.sexOr(id.sex) ~= sex then id.name = nil end
  id.sex = sex
  self:saveIdentity(id)
end

COA.Adapters.PZStore = PZStore
return PZStore
