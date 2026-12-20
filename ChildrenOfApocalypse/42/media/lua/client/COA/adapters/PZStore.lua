-- COA/adapters/PZStore.lua
-- Store adapter: the child's orders in the save's global ModData. (His body
-- is saved separately, by Java NpcStore.)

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

COA.Adapters.PZStore = PZStore
return PZStore
