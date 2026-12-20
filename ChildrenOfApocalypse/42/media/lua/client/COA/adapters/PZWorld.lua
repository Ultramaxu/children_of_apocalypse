-- COA/adapters/PZWorld.lua
-- WorldPort adapter: reads Project Zomboid into the plain snapshot the domain
-- understands (see COA/domain/Child.lua). The only place the domain's view of
-- the world comes from. Add fields here as rules need them.

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZWorld = {}
PZWorld.__index = PZWorld

-- body: the PZBody adapter, to find the child's IsoPlayer.
function PZWorld.new(body)
  return setmetatable({ body = body }, PZWorld)
end

function PZWorld:snapshot()
  local p = getPlayer()
  local npc = self.body:npc()
  return {
    now = getTimestampMs(),
    player = {
      x = p:getX(), y = p:getY(), z = p:getZ(),
      sneaking = p:isSneaking(),
    },
    child = {
      x = npc:getX(), y = npc:getY(), z = npc:getZ(),
      walking = npc:getCharacterActions():size() > 0,
      dead = npc:isDead(),
    },
  }
end

COA.Adapters.PZWorld = PZWorld
return PZWorld
