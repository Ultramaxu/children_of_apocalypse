-- COA/adapters/PZStore.lua
-- Store adapter: the child's orders and mood in the save's global ModData.
-- (His body is saved separately, by Java NpcStore.)

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZStore = {}
PZStore.__index = PZStore

local KEY = "COA_Child"

function PZStore.new()
  return setmetatable({}, PZStore)
end

function PZStore:loadOrders()
  local saved = ModData.getOrCreate(KEY).orders
  if type(saved) ~= "table" then return nil end
  local copy = {}
  for k, v in pairs(saved) do copy[k] = v end
  return copy
end

function PZStore:saveOrders(orders)
  local copy = {}
  for k, v in pairs(orders) do copy[k] = v end
  ModData.getOrCreate(KEY).orders = copy
end

function PZStore:loadMood()
  local saved = ModData.getOrCreate(KEY).mood
  if type(saved) ~= "table" then return nil end
  return { alert = saved.alert, hope = saved.hope, hardshipMs = saved.hardshipMs }
end

function PZStore:saveMood(mood)
  local data = ModData.getOrCreate(KEY)
  if not mood then data.mood = nil; return end
  data.mood = { alert = mood.alert, hope = mood.hope, hardshipMs = mood.hardshipMs }
end

COA.Adapters.PZStore = PZStore
return PZStore
