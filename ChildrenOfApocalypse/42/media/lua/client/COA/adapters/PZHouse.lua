-- COA/adapters/PZHouse.lua
-- HousePort adapter: the containers of the building the child is in, and what
-- is in one (COA/app/ChildService: house). Makes no decisions of its own.
--
-- The game puts the loot in a container when someone first opens it: looking
-- inside does the same as the player's loot window (ISInventoryPage:checkExplored).
-- Untested in the game.

require "COA/adapters/PZWorld"

COA = COA or {}
COA.Adapters = COA.Adapters or {}
local PZWorld = COA.Adapters.PZWorld

local PZHouse = {}
PZHouse.__index = PZHouse

-- body: the PZBody adapter, to find the child's IsoPlayer.
-- grab(item), to set: he takes that item of the game's (PZInventory).
function PZHouse.new(body)
  return setmetatable({ body = body, open = {}, grab = function() end }, PZHouse) -- open: by spot id, a function giving its items
end

-- As the loot window names it.
local function titleOf(container)
  return container:getCustomName() or getTextOrNull("IGUI_ContainerTitle_" .. container:getType()) or container:getType()
end

local function openContainer(container)
  if not container:isExplored() then
    ItemPicker.fillContainer(container, getSpecificPlayer(0))
    container:setExplored(true)
  end
  return container:getItems()
end

-- What it gives, or nil when the game will not have it read: he then finds
-- nothing, rather than stop thinking.
local function try(what, fn, ...)
  local ok, v = pcall(fn, ...)
  if ok then return v end
  print("[COA-House] " .. what .. ": " .. tostring(v))
  return nil
end

-- Everything there is to look in: { id, x, y, z, spotX, spotY, what, room }.
-- What lies on a room's floor is one of them. nil: he is in no building.
function PZHouse:spots() return try("the containers", self.findSpots, self) end

function PZHouse:findSpots()
  local here = self.body:npc():getCurrentSquare()
  local building = here and here:getBuilding()
  if not building then return nil end
  local def, cell = building:getDef(), getCell()
  local out, floors = {}, {}
  self.open = {}
  local function add(x, y, z, what, room, items)
    local spotX, spotY = PZWorld.spotNear(cell, x, y, z, room, 1)
    local id = string.format("%d,%d,%d,%d", x, y, z, #out + 1)
    out[#out + 1] = { id = id, x = x, y = y, z = z, spotX = spotX, spotY = spotY, what = what, room = room }
    self.open[id] = items
  end
  for z = def:getMinLevel(), def:getMaxLevel() do
    for x = def:getX(), def:getX2() do
      for y = def:getY(), def:getY2() do
        local sq = cell:getGridSquare(x, y, z) -- nil when not loaded, or nothing there
        local room = PZWorld.roomName(sq)
        if room and sq:getBuilding() == building then
          local objects = sq:getObjects()
          for i = 0, objects:size() - 1 do
            local o = objects:get(i)
            if not (instanceof(o, "IsoThumpable") and o:isLockedToCharacter(self.body:npc())) then
              for n = 0, o:getContainerCount() - 1 do
                local container = o:getContainerByIndex(n)
                add(x, y, z, titleOf(container), room, function() return openContainer(container) end)
              end
            end
          end
          local lying = sq:getWorldObjects()
          if lying:size() > 0 then
            local key = room .. "@" .. z
            if not floors[key] then
              floors[key] = {}
              local squares = floors[key]
              add(x, y, z, "floor", room, function() return PZHouse.lyingOn(squares) end)
            end
            table.insert(floors[key], sq)
          end
        end
      end
    end
  end
  return out
end

-- The items lying on these squares now, as a game list would give them.
function PZHouse.lyingOn(squares)
  local items = {}
  for _, sq in ipairs(squares) do
    local lying = sq:getWorldObjects()
    for i = 0, lying:size() - 1 do items[#items + 1] = lying:get(i):getItem() end
  end
  return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

-- Good to eat as it is: as the game's own double click on it would have it
-- (ISInventoryPane), and not frozen.
local function isMeal(item, npc)
  return instanceof(item, "Food") and item:getHungChange() < 0 and not item:getScriptItem():isCantEat()
    and not item:isBurnt() and not item:isRotten() and not item:isFrozen() and not npc:isKnownPoison(item)
    and not (item:isbDangerousUncooked() and not item:isCooked())
end

-- What is in it, bags and boxes in it too: { name, type, category, food = its id, when
-- he can eat it as it is }.
function PZHouse:lookIn(id) return try("a container", self.itemsIn, self, id) or {} end

-- Every item of the game's in it.
function PZHouse:allIn(id)
  local out, items = {}, self.open[id]
  local function read(list)
    for i = 0, list:size() - 1 do
      local item = list:get(i)
      out[#out + 1] = item
      if instanceof(item, "InventoryContainer") then read(item:getInventory():getItems()) end
    end
  end
  if items then read(items()) end
  return out
end

function PZHouse:itemsIn(id)
  local out = {}
  for i, item in ipairs(self:allIn(id)) do
    out[i] = { name = item:getDisplayName(), type = item:getType(), category = item:getDisplayCategory() or "",
               food = isMeal(item, self.body:npc()) and item:getID() or nil }
  end
  return out
end

-- He takes those (ids, item.food) out of it, the ones that are still there.
function PZHouse:take(id, ids) try("taking food", self.takeFrom, self, id, ids) end

function PZHouse:takeFrom(id, ids)
  local wanted = {}
  for _, n in ipairs(ids) do wanted[n] = true end
  for _, item in ipairs(self:allIn(id)) do
    if wanted[item:getID()] then self.grab(item) end
  end
end

COA.Adapters.PZHouse = PZHouse
return PZHouse
