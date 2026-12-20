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
  return setmetatable({ body = body, playerSquare = nil, lastWindow = nil }, PZWorld)
end

-- The window object between two neighbouring squares, if any.
local function windowBetween(from, to)
  return from:getWindowTo(to) or from:getWindowFrameTo(to) or from:getWindowThumpableTo(to)
end

-- Safe = no broken glass left to cut him (frames and built windows have none).
local function isSafe(win)
  if instanceof(win, "IsoWindow") then return not (win:isSmashed() and not win:isGlassRemoved()) end
  return true
end

-- Notice the player climbing through a window: their square changes across
-- a window edge.
function PZWorld:watchPlayerWindow(p, now)
  local sq = p:getCurrentSquare()
  local prev = self.playerSquare
  self.playerSquare = sq
  if not sq or not prev or sq == prev then return end
  local win = windowBetween(prev, sq)
  if not win then return end
  local wsq = win:getSquare()
  self.lastWindow = {
    x = wsq:getX(), y = wsq:getY(), z = wsq:getZ(),
    north = win:getNorth(), safe = isSafe(win), at = now,
  }
end

local function panicOf(npc)
  local ok, v = pcall(function() return npc:getStats():get(CharacterStat.PANIC) end)
  return ok and v or 0
end

function PZWorld:snapshot()
  local p = getPlayer()
  local npc = self.body:npc()
  local now = getTimestampMs()
  self:watchPlayerWindow(p, now)
  return {
    now = now,
    player = {
      x = p:getX(), y = p:getY(), z = p:getZ(),
      sneaking = p:isSneaking(),
      lastWindow = self.lastWindow,
    },
    child = {
      x = npc:getX(), y = npc:getY(), z = npc:getZ(),
      walking = npc:getCharacterActions():size() > 0,
      dead = npc:isDead(),
      panic = panicOf(npc),
    },
  }
end

COA.Adapters.PZWorld = PZWorld
return PZWorld
