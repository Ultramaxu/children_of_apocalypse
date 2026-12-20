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

local ZOMBIE_RANGE = 20 -- tiles: zombies farther from the child are left out
local SIGHT_TEST_RANGE = 16 -- tiles: line of sight is only tested this close (it costs)

-- Living zombies near the child, as plain positions. seen: a clear line of
-- sight from him (CanSee is LosUtil.lineClear: geometry only, no player view).
local function zombiesNear(npc)
  local list, zombies = {}, getCell():getZombieList()
  local cx, cy = npc:getX(), npc:getY()
  for i = 0, zombies:size() - 1 do
    local z = zombies:get(i)
    local dx, dy = math.abs(z:getX() - cx), math.abs(z:getY() - cy)
    if not z:isDead() and dx <= ZOMBIE_RANGE and dy <= ZOMBIE_RANGE then
      local seen = dx <= SIGHT_TEST_RANGE and dy <= SIGHT_TEST_RANGE and npc:CanSee(z)
      -- id: tells zombies apart for as long as they exist
      list[#list + 1] = { id = tostring(z), x = z:getX(), y = z:getY(), z = z:getZ(), seen = seen,
                          targetsChild = z:getTarget() == npc }
    end
  end
  return list
end

-- How far he hears through walls: vanilla getDetectionRange (3.5 tiles,
-- adjusted by hearing traits, helmets, fatigue, drunkenness).
local function hearingOf(npc)
  local ok, v = pcall(function() return npc:getDetectionRange() end)
  return ok and v or nil
end

-- Damage this tick: his overall body health dropped. From a zombie if the
-- one that attacked him last is a zombie still within reach, else "other".
function PZWorld:hurtThisTick(npc)
  local health = npc:getBodyDamage():getOverallBodyHealth()
  local before = self.health
  self.health = health
  if not before or health >= before - 0.01 then return {} end
  local attacker = npc:getAttackedBy()
  local byZombie = attacker and instanceof(attacker, "IsoZombie")
    and math.abs(attacker:getX() - npc:getX()) <= 3 and math.abs(attacker:getY() - npc:getY()) <= 3
  return { { source = byZombie and "zombie" or "other" } }
end

local function panicOf(npc)
  local ok, v = pcall(function() return npc:getStats():get(CharacterStat.PANIC) end)
  return ok and v or 0
end

-- Overall body health, 0..100 (nil if the game will not say).
local function healthOf(chr)
  local ok, v = pcall(function() return chr:getBodyDamage():getOverallBodyHealth() end)
  return ok and v or nil
end

-- The game's world age in hours (nil if the game will not say).
local function worldHours()
  local ok, v = pcall(function() return getGameTime():getWorldAgeHours() end)
  return ok and v or nil
end

function PZWorld:snapshot()
  local p = getPlayer()
  local npc = self.body:npc()
  local now = getTimestampMs()
  self:watchPlayerWindow(p, now)
  local hurt = self:hurtThisTick(npc) -- also keeps self.health
  return {
    now = now,
    hours = worldHours(),
    player = {
      x = p:getX(), y = p:getY(), z = p:getZ(),
      sneaking = p:isSneaking(),
      lastWindow = self.lastWindow,
      health = healthOf(p),
    },
    child = {
      x = npc:getX(), y = npc:getY(), z = npc:getZ(),
      walking = npc:getCharacterActions():size() > 0,
      dead = npc:isDead(),
      panic = panicOf(npc),
      hearing = hearingOf(npc),
      hurt = hurt,
      health = self.health,
      path = self.body:currentPath(),
    },
    zombies = zombiesNear(npc),
  }
end

COA.Adapters.PZWorld = PZWorld
return PZWorld
