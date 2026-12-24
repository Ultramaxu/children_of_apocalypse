-- COA/adapters/PZInventory.lua
-- What the child has on him, in Project Zomboid: reads his items into the
-- plain things COA/domain/Belongings understands, and dresses him. Makes no
-- decisions of its own.
--
-- How PZ needs things done:
-- - His inventory is an IsoPlayer's: worn clothes are in it too, and a worn
--   bag is an item in it with a container of its own. All of it is saved with
--   the body (Java: NpcStore).
-- - Items change hands through vanilla's ISTransferAction.transferItem, which
--   every vanilla transfer ends in (dragging, "Take", ...). It only undresses
--   the character doing the transfer, the player: watchTransfers takes what
--   the child wears off him first, and reports what was given and taken.
-- - His inventory's capacity is what the game lets anyone put in it
--   (limitLoad).
-- - Underwear and the last top and bottoms stay on the child, whichever way
--   they are asked for (Belongings.isUnderwear, bares): checked here, where
--   things really change, since several actions can be queued at once.
-- - Clothes: a son and a daughter both have the game's male body underneath
--   (COA/domain/ChildBody), and every vanilla garment has a model for it.

require "COA/domain/Belongings"
require "COA/adapters/PZWorld"
require "TimedActions/ISTransferAction"

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZInventory = {}
PZInventory.__index = PZInventory

-- body: the PZBody adapter, to find the child's IsoPlayer.
-- onChange(what, item), to set: told about every change (Belongings.note).
function PZInventory.new(body)
  return setmetatable({ body = body, onChange = function() end }, PZInventory)
end

local function each(list, fn)
  for i = 0, list:size() - 1 do fn(list:get(i)) end
end

-- Where an item is worn (a bag: canBeEquipped; clothes: getBodyLocation), or
-- nil. The game gives nil for what cannot be worn.
local function wearLocation(item)
  return item:canBeEquipped() or item:getBodyLocation()
end

local function isWearableBag(item)
  return item:IsInventoryContainer() and item:canBeEquipped() ~= nil
end

local function kindOf(item)
  if instanceof(item, "Food") then return "food" end
  if COA.Adapters.PZWorld.isDrink(item) then return "drink" end
  if isWearableBag(item) then return "bag" end
  return wearLocation(item) and "clothes" or "other"
end

local function wornBy(npc)
  local worn = {}
  each(npc:getWornItems(), function(w) worn[w:getItem()] = w:getLocation() end)
  return worn
end

-- The locations of worn (wornBy), without that item.
local function locations(worn, without)
  local out = {}
  for item, location in pairs(worn) do
    if item ~= without then out[#out + 1] = tostring(location) end
  end
  return out
end

local function isUnderwear(item)
  local location = wearLocation(item)
  return COA.Domain.Belongings.isUnderwear({ location = location and tostring(location), type = item:getFullType() })
end

-- He wears it, and it does not come off him.
local function staysOn(npc, item)
  local worn = wornBy(npc)
  if not worn[item] then return false end
  return isUnderwear(item) or COA.Domain.Belongings.bares(locations(worn), locations(worn, item))
end

local function isOn(npc, container)
  return npc ~= nil and container ~= nil and container:getCharacter() == npc
end

-- The bags he wears (the game's items), the biggest first.
function PZInventory:bags()
  local npc, bags = self.body:npc(), {}
  if not npc then return bags end
  each(npc:getWornItems(), function(w)
    if isWearableBag(w:getItem()) then bags[#bags + 1] = w:getItem() end
  end)
  local function size(b) return b:getInventory():getEffectiveCapacity(getSpecificPlayer(0)) end
  table.sort(bags, function(a, b) return size(a) > size(b) end)
  return bags
end

-- A game item as COA/domain/Belongings sees it.
-- bag: the bag he wears (default: looked up); worn: wornBy (default: likewise).
function PZInventory:describe(item, bag, worn)
  local npc = self.body:npc()
  bag = bag or self:bags()[1]
  local location = (worn or (npc and wornBy(npc)) or {})[item]
  local container = item:getContainer()
  local noBag = false
  if bag then
    local max = bag:getMaxItemSize() -- 0: no limit
    noBag = item == bag or (max > 0 and item:getUnequippedWeight() > max)
      or not bag:getInventory():isItemAllowed(item)
  end
  local where = location or wearLocation(item)
  local kind = kindOf(item)
  return {
    id = item:getID(), name = item:getDisplayName(), kind = kind,
    location = where and tostring(where) or nil, type = item:getFullType(),
    weight = item:getUnequippedWeight(), wornWeight = item:getEquippedWeight(),
    worn = location ~= nil,
    his = isOn(npc, container),
    inBag = isOn(npc, container) and container ~= npc:getInventory(),
    bad = (kind == "food" or kind == "drink") and COA.Adapters.PZWorld.badness(item, npc) or nil,
    broken = item:isBroken(),
    noBag = noBag,
  }
end

-- What he has on him (Belongings' things), or nil without a child. What is in
-- a bag he only carries stays in it, unseen.
function PZInventory:things()
  local npc = self.body:npc()
  if not npc then return nil end
  local worn, bags, items = wornBy(npc), self:bags(), {}
  local bag = bags[1]
  local function add(item) items[#items + 1] = self:describe(item, bag, worn) end
  each(npc:getInventory():getItems(), add)
  for _, b in ipairs(bags) do each(b:getInventory():getItems(), add) end
  local inside = bag and bag:getInventory()
  return {
    items = items, load = npc:getInventoryWeight(), maxLoad = COA.Domain.Belongings.config.maxLoad,
    bag = bag and {
      id = bag:getID(), name = bag:getDisplayName(),
      free = inside:getEffectiveCapacity(getSpecificPlayer(0)) - inside:getCapacityWeight(),
      reduction = bag:getWeightReduction() / 100,
    } or nil,
  }
end

-- The game's item with that id, wherever on him, or nil when it is gone.
function PZInventory:find(id)
  local npc = self.body:npc()
  return npc and npc:getInventory():getItemWithIDRecursiv(id) or nil
end

-- "bag" | "pockets" (Belongings.place): that container of his. Without a bag, his pockets.
function PZInventory:container(where)
  local bag = where == "bag" and self:bags()[1]
  return bag and bag:getInventory() or self.body:npc():getInventory()
end

-- What anyone can put in his pockets: as much as a child carries.
function PZInventory:limitLoad()
  self.body:npc():getInventory():setCapacity(COA.Domain.Belongings.config.maxLoad)
end

function PZInventory:changed(what, item)
  if self.quiet then return end
  self.onChange(what, { id = item:getID(), name = item:getDisplayName() })
end

local function move(item, to)
  if item:getContainer() ~= to then
    ISTransferAction:transferItem(getSpecificPlayer(0), item, item:getContainer(), to, nil)
  end
end

-- Without news of a gift, or of something taken.
function PZInventory:moveQuietly(item, to)
  self.quiet = true
  local ok, err = pcall(move, item, to)
  self.quiet = false
  if not ok then error(err, 0) end
end

-- That item of his ("his") or the player's ("yours") in his own pockets, where
-- vanilla's actions want what they use; nil when it is gone. He takes it
-- himself: no news of a gift.
function PZInventory:toHand(id, from)
  local npc = self.body:npc()
  local owner = from == "his" and npc or getSpecificPlayer(0)
  local item = owner:getInventory():getItemWithIDRecursiv(id)
  if not item then return nil end -- the game's nil: no such item
  self:moveQuietly(item, npc:getInventory())
  return item
end

-- He helps himself to it, out of a container of the house: no news of a gift. No room
-- for it on him: he leaves it.
function PZInventory:grab(item)
  local pockets, from = self.body:npc():getInventory(), item:getContainer()
  if not pockets:hasRoomFor(getSpecificPlayer(0), item) then return end
  self:moveQuietly(item, pockets)
  self:putAway(item)
  from:setDrawDirty(true) -- an open loot window, and how full the shelf looks
  if from:getParent() then ItemPicker.updateOverlaySprite(from:getParent()) end
end

-- He did not use it: back to the player, if he still has it.
function PZInventory:handBack(id)
  local item = self:find(id)
  if item then self:moveQuietly(item, getSpecificPlayer(0):getInventory()) end
end

-- Taken off, it goes in his bag if there is room, else it stays in his pockets.
function PZInventory:putAway(item)
  local bag = self:bags()[1]
  if bag and not isWearableBag(item) and not self:describe(item, bag).noBag
      and bag:getInventory():hasRoomFor(getSpecificPlayer(0), item) then
    move(item, bag:getInventory())
  end
end

-- Put it on him: from his things, or from the player's (then it is given
-- too). What it replaces is put away. Returns whether he wears it now: not
-- when it would push off his last top or bottoms (then he only has it).
function PZInventory:wear(item)
  local npc = self.body:npc()
  local location = wearLocation(item)
  if not npc or not location or isUnderwear(item) then return false end
  move(item, npc:getInventory())
  local before = wornBy(npc)
  npc:setWornItem(location, item, false) -- false: nothing falls on the ground
  local after = wornBy(npc)
  if COA.Domain.Belongings.bares(locations(before), locations(after)) then
    npc:removeWornItem(item, false)
    for old, where in pairs(before) do
      if not after[old] then npc:setWornItem(where, old, false) end
    end
    return false
  end
  self:changed("put_on", item)
  for old in pairs(before) do
    if not after[old] then
      self:changed("took_off", old)
      self:putAway(old)
    end
  end
  return true
end

-- Returns whether it came off (staysOn).
function PZInventory:takeOff(item)
  local npc = self.body:npc()
  if not npc or staysOn(npc, item) then return false end
  npc:removeWornItem(item, false)
  self:changed("took_off", item)
  self:putAway(item)
  return true
end

-- See every transfer in the game: what leaves him is taken off him first, and
-- what is given to him or taken from him is reported. What must stay on him,
-- and underwear for him, do not move (vanilla too gives back an item it did
-- not move). Call once.
function PZInventory:watchTransfers()
  local vanilla = ISTransferAction.transferItem
  local inventory = self
  function ISTransferAction:transferItem(character, item, from, to, square)
    local npc = inventory.body:npc()
    local wasHis = isOn(npc, from)
    local willBeHis = isOn(npc, to)
    if wasHis and not willBeHis and staysOn(npc, item) then return item end
    if willBeHis and not wasHis and isUnderwear(item) then return item end
    if wasHis and not willBeHis and wornBy(npc)[item] then
      npc:removeWornItem(item, false)
      inventory:changed("took_off", item)
    end
    local moved = vanilla(self, character, item, from, to, square)
    local isHis = isOn(npc, moved:getContainer())
    if isHis ~= wasHis then inventory:changed(isHis and "given" or "taken", moved) end
    return moved
  end
end

COA.Adapters.PZInventory = PZInventory
return PZInventory
