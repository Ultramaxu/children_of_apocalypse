-- COA_Belongings.lua
-- What the player does with the child's things: give, take, dress, undress,
-- pack. The player does it all, beside the child, with timed actions of their
-- own: an action queued on the child would be cut off by the next walk.
-- What may be done and where things go: COA/domain/Belongings; the items
-- themselves: COA/adapters/PZInventory. The window: COA_InventoryWindow.
--
-- The bag the child wears also shows in the vanilla loot window when you
-- stand next to the child. The pockets do not: clothes being worn are in the
-- same container, and "Loot all" and crafting would take them.

require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferUtil"
require "ISUI/ISInventoryPage"
require "COA/domain/Belongings"
require "COA_Child"

COA = COA or {}

local B = {}
COA.Belongings = B

B.REACH = 3 -- tiles: from this close you walk up to the child; farther, you say so

local REFUSALS = {
  tooHeavy = "That's too much to carry for %s.",
  broken = "That's too torn to wear.",
  favorite = "I'm keeping my favorites.",
  notForAChild = "That's not for %s.",
  staysOn = "%s needs something else on first.",
}

local function inventory() return COA.Child.inventory end
local function child() return COA.Child.body:npc() end

local function refuse(why) getSpecificPlayer(0):Say(string.format(REFUSALS[why], COA.Child.name())) end

function B.near(player, npc)
  local dx, dy = player:getX() - npc:getX(), player:getY() - npc:getY()
  return math.floor(player:getZ()) == math.floor(npc:getZ()) and dx * dx + dy * dy <= B.REACH * B.REACH
end

-- On the same square or the next one, with no wall between.
function B.beside(player, npc)
  local from, to = player:getCurrentSquare(), npc:getCurrentSquare()
  if not from or not to or from:getZ() ~= to:getZ() then return false end
  if from == to then return true end
  return math.abs(from:getX() - to:getX()) <= 1 and math.abs(from:getY() - to:getY()) <= 1 and from:canReachTo(to)
end

-- Go stand beside the child (queued, when not there yet). Returns whether
-- the rest can be queued.
function B.approach()
  local player, npc = getSpecificPlayer(0), child()
  if not npc then return false end
  if B.beside(player, npc) then return true end
  if B.near(player, npc) then
    local square = AdjacentFreeTileFinder.Find(npc:getCurrentSquare(), player)
    if square then
      if square ~= player:getCurrentSquare() then
        ISTimedActionQueue.clear(player)
        ISTimedActionQueue.add(ISWalkToTimedAction:new(player, square))
      end
      return true
    end
  end
  player:Say("I need to be closer.")
  return false
end

-- Dressing: the player's hands, the child's clothes ---------------------------

local DRESS_TIME = 60 -- a little longer than dressing yourself (vanilla: 50)

COADressAction = ISBaseTimedAction:derive("COADressAction")

-- Still the same child, beside you, and the item where it was.
function COADressAction:isValid()
  return child() == self.npc and not self.npc:isDead() and self.item:getContainer() == self.from
end

function COADressAction:waitToStart()
  self.character:faceThisObject(self.npc)
  return self.character:shouldBeTurning()
end

function COADressAction:start()
  self.item:setJobType(self.label)
  self.item:setJobDelta(0.0)
  self:setActionAnim("Loot")
  self:setAnimVariable("LootPosition", "")
  self:setOverrideHandModels(nil, nil)
  self.character:reportEvent("EventLootItem")
  self.sound = self.character:playSound("RummageInInventory")
end

function COADressAction:update()
  self.item:setJobDelta(self:getJobDelta())
  self.character:faceThisObject(self.npc)
  self.character:setMetabolicTarget(Metabolics.LightWork)
  if not B.beside(self.character, self.npc) then self:forceStop() end -- the child walked off
end

function COADressAction:done()
  self.item:setJobDelta(0.0)
  if self.sound then self.character:getEmitter():stopSound(self.sound) end
end

function COADressAction:stop()
  self:done()
  ISBaseTimedAction.stop(self)
end

function COADressAction:perform()
  self:done()
  local done
  if self.on then done = inventory():wear(self.item) else done = inventory():takeOff(self.item) end
  if not done then refuse("staysOn") end
  ISInventoryPage.renderDirty = true
  ISBaseTimedAction.perform(self)
end

-- on: put it on the child, else take it off.
function COADressAction:new(player, npc, item, on)
  local o = ISBaseTimedAction.new(self, player)
  o.npc, o.item, o.on, o.from = npc, item, on, item:getContainer()
  o.label = getText(on and "ContextMenu_Wear" or "ContextMenu_Unequip")
  o.maxTime = player:isTimedActionInstant() and 1 or DRESS_TIME
  return o
end

-- Orders ----------------------------------------------------------------------

local function transfer(item, to)
  ISTimedActionQueue.add(ISInventoryTransferUtil.newInventoryTransferAction(getSpecificPlayer(0), item, item:getContainer(), to))
end

-- Give the child these (the game's items): into the bag, else the pockets.
-- What is the child's already stays where it is.
-- beside: you are already on your way there (or there).
function B.give(items, beside)
  local byId, list, why = {}, {}, nil
  for _, item in ipairs(items) do
    local i = inventory():describe(item)
    if item:isFavorite() then
      why = "favorite" -- vanilla never lets those go
    elseif COA.Domain.Belongings.isUnderwear(i) then
      why = "notForAChild"
    elseif not i.his then
      byId[i.id] = item
      list[#list + 1] = i
    end
  end
  local things = inventory():things()
  if not things then return end
  local plan, refused = COA.Domain.Belongings.plan(things, list)
  if #refused > 0 then why = "tooHeavy" end
  if why then refuse(why) end
  if #plan == 0 or not (beside or B.approach()) then return end
  for _, p in ipairs(plan) do transfer(byId[p.item.id], inventory():container(p.where)) end
end

-- Put these on the child (yours, or the child's own); what cannot be worn is given.
function B.wear(items)
  local things, rest, ready = inventory():things(), {}, nil
  if not things then return end
  for _, item in ipairs(items) do
    local ok, why = COA.Domain.Belongings.mayWear(things, inventory():describe(item))
    if ok and item:isFavorite() and not inventory():describe(item).his then ok, why = nil, "favorite" end
    if ok then
      if ready == nil then ready = B.approach() end
      if ready then ISTimedActionQueue.add(COADressAction:new(getSpecificPlayer(0), child(), item, true)) end
    elseif why == "notClothes" then
      rest[#rest + 1] = item
    else
      refuse(why)
    end
  end
  if #rest > 0 and ready ~= false then B.give(rest, ready) end
end

function B.takeOff(item)
  if B.approach() then ISTimedActionQueue.add(COADressAction:new(getSpecificPlayer(0), child(), item, false)) end
end

-- Take these from the child.
function B.take(items)
  if #items == 0 or not B.approach() then return end
  for _, item in ipairs(items) do transfer(item, getSpecificPlayer(0):getInventory()) end
end

-- where: "bag" | "pockets", the child's.
function B.pack(item, where)
  if B.approach() then transfer(item, inventory():container(where)) end
end

-- One of Belongings.actions, on a row of the window ({ item, ids }).
function B.act(action, row)
  local items = {}
  for _, id in ipairs(row.ids) do items[#items + 1] = inventory():find(id) end -- nil (gone since): skipped
  local first = items[1]
  if not first then return end
  if action == "takeOff" then B.takeOff(first)
  elseif action == "wear" then B.wear({ first })
  elseif action == "take" then B.take({ first })
  elseif action == "takeAll" then B.take(items)
  elseif action == "eat" or action == "drink" then COA.Child.eatNow(action, first:getID())
  elseif action == "toBag" then B.pack(first, "bag")
  elseif action == "toPockets" then B.pack(first, "pockets")
  end
end

-- The bag in the loot window --------------------------------------------------

Events.OnRefreshInventoryWindowContainers.Add(function(page, stage)
  if stage ~= "beforeFloor" or page.onCharacter or page.player ~= 0 then return end
  local npc = COA.Child and child()
  if not npc or not B.beside(getSpecificPlayer(0), npc) then return end
  for _, bag in ipairs(inventory():bags()) do
    local title = COA.Child.name() .. ": " .. bag:getName()
    local button = page:addContainerButton(bag:getInventory(), bag:getTex(), title, title)
    if bag:getVisual() and bag:getClothingItem() then
      local tint = bag:getVisual():getTint(bag:getClothingItem())
      button:setTextureRGBA(tint:getRedFloat(), tint:getGreenFloat(), tint:getBlueFloat(), 1.0)
    end
  end
end)

-- Vanilla refreshes its windows when the player moves; the child moves too.
local CHECK_MS = 250
local nextCheck, wasBeside = 0, false
Events.OnTick.Add(function()
  local now = getTimestampMs()
  if now < nextCheck then return end
  nextCheck = now + CHECK_MS
  local player, npc = getSpecificPlayer(0), COA.Child and child()
  local beside = player ~= nil and npc ~= nil and B.beside(player, npc)
  if beside ~= wasBeside then
    wasBeside = beside
    ISInventoryPage.renderDirty = true
  end
end)
