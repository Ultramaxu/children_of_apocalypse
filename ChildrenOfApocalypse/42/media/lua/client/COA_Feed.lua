-- COA_Feed.lua
-- Giving the child food and drink: right-click next to him ("Give <name>"), or
-- Give on the child panel, lists the food and drinks you carry (bags too);
-- you hand over the one you pick (COA.Belongings.give). He eats or drinks by
-- himself when hungry or thirsty (COA/domain behaviors Base:needs). The
-- right-click menu also opens his inventory, where anything can be given
-- (COA_InventoryWindow), comforts him (COA_Comfort), has first aid (COA_FirstAid),
-- and changes his hair and skin (COA_Looks).

require "ISUI/ISContextMenu"
require "COA/adapters/PZWorld"
require "COA_Belongings"
require "COA_InventoryWindow"
require "COA_FirstAid"
require "COA_Comfort"
require "COA_Looks"

COA = COA or {}

local F = {}
COA.Feed = F

F.MAX_ITEMS = 20       -- listed at most

local function isFood(item) return instanceof(item, "Food") end

-- What you carry that he could eat or drink: { item, kind }, food first.
function F.items(player)
  local out = {}
  local found = player:getInventory():getAllEvalRecurse(function(item)
    return isFood(item) or COA.Adapters.PZWorld.isDrink(item)
  end)
  for i = 0, found:size() - 1 do
    local item = found:get(i)
    out[#out + 1] = { item = item, kind = isFood(item) and "food" or "drink" }
  end
  table.sort(out, function(a, b)
    if a.kind ~= b.kind then return a.kind == "food" end
    return a.item:getDisplayName() < b.item:getDisplayName()
  end)
  return out
end

-- The options, under a "Give <name>" entry of context.
function F.addOptions(context, player)
  local list = F.items(player)
  local parent = context:addOption("Give " .. COA.Child.name())
  local sub = ISContextMenu:getNew(context)
  context:addSubMenu(parent, sub)
  if #list == 0 then
    local none = sub:addOption("Nothing to eat or drink")
    none.notAvailable = true
    return
  end
  for i = 1, math.min(#list, F.MAX_ITEMS) do
    local e = list[i]
    sub:addOption(e.item:getDisplayName(), { e.item }, COA.Belongings.give)
  end
end

-- The child panel's Give button: the same list, at the mouse.
function F.openMenu()
  local player = getSpecificPlayer(0)
  if not player or not COA.Child.body:npc() then return end
  local context = ISContextMenu.get(player:getPlayerNum(), getMouseX(), getMouseY())
  F.addOptions(context, player)
end

-- Right-click next to him (his square or one beside it).
Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldObjects, test)
  if test then return end
  local npc = COA.Child and COA.Child.body:npc()
  local sq = worldObjects and worldObjects[1] and worldObjects[1]:getSquare()
  if not npc or not sq then return end
  if math.abs(sq:getX() - npc:getX()) > 1.5 or math.abs(sq:getY() - npc:getY()) > 1.5
      or sq:getZ() ~= math.floor(npc:getZ()) then
    return
  end
  F.addOptions(context, getSpecificPlayer(playerNum))
  COA.Comfort.addOptions(context)
  context:addOption(COA.Child.name() .. "'s things", nil, COAInventoryWindow.open)
  context:addOption("Check " .. COA.Child.name() .. "'s health", nil, COA.FirstAid.check)
  context:addOption("Ask " .. COA.Child.name() .. " to treat me", nil, COA.FirstAid.treatMe)
  local looks = ISContextMenu:getNew(context)
  context:addSubMenu(context:addOption(COA.Child.name() .. "'s looks"), looks)
  COA.Looks.addOptions(looks)
end)
