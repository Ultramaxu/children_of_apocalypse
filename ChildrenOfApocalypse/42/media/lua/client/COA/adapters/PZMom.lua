-- COA/adapters/PZMom.lua
-- The child's mom in the game (the moms port of COA/app/MomService): the Java half does
-- it (Mom.java), but for what the child sees of her, and a spot near the player.

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZMom = {}
PZMom.__index = PZMom

-- body: the PZBody adapter, to find the child.
function PZMom.new(body) return setmetatable({ body = body }, PZMom) end

-- Is the Java half there, and new enough?
function PZMom:ready() return coaMomFind ~= nil end

function PZMom:houses(x, y, min, max) return coaMomHouses(x, y, min, max) end
function PZMom:spot(house) return coaMomSpot(house.x, house.y) end
function PZMom:make(mark, look, x, y, z) return coaMomMake(mark, look, x, y, z) end
function PZMom:remove(mark) coaMomRemove(mark) end

local SIGHT_TEST_RANGE = 16 -- tiles: as PZWorld's

function PZMom:find(mark, last)
  local her = coaMomFind(mark, last.x, last.y, last.z)
  if not her or not her.body then return her end
  local npc = self.body:npc()
  her.id = tostring(her.body) -- as PZWorld names the zombies
  her.seen = npc ~= nil and math.abs(her.x - npc:getX()) <= SIGHT_TEST_RANGE
    and math.abs(her.y - npc:getY()) <= SIGHT_TEST_RANGE and npc:CanSee(her.body)
  her.body = nil
  return her
end

-- 16 directions around a circle.
local DIRECTIONS = {
  { 1, 0 }, { 0.92, 0.38 }, { 0.71, 0.71 }, { 0.38, 0.92 }, { 0, 1 }, { -0.38, 0.92 }, { -0.71, 0.71 }, { -0.92, 0.38 },
  { -1, 0 }, { -0.92, -0.38 }, { -0.71, -0.71 }, { -0.38, -0.92 }, { 0, -1 }, { 0.38, -0.92 }, { 0.71, -0.71 }, { 0.92, -0.38 },
}

-- About ten tiles from the player, on their floor: { x, y, z }, where they can see her if there
-- is such a spot; nil if there is none at all.
function PZMom.nearPlayer()
  local p, hidden = getSpecificPlayer(0), nil
  for _, r in ipairs({ 10, 9, 11, 8, 12 }) do
    for _, d in ipairs(DIRECTIONS) do
      local sq = getCell():getGridSquare(math.floor(p:getX() + r * d[1]), math.floor(p:getY() + r * d[2]), math.floor(p:getZ()))
      if sq and sq:isFree(false) then
        local at = { x = sq:getX(), y = sq:getY(), z = sq:getZ() }
        if sq:isCanSee(0) then return at end
        hidden = hidden or at
      end
    end
  end
  return hidden
end

COA.Adapters.PZMom = PZMom
return PZMom
