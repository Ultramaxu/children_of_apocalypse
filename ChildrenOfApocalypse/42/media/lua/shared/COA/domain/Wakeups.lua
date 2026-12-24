-- COA/domain/Wakeups.lua
-- Events that wake the mind: what, in the world snapshot, is worth a thought
-- of his own (an LLM call in the sidecar, within its budget). Pure Lua.
--
--   zombies_many { count }  more than cfg.manyZombies within cfg.manyZombiesRange
--                           tiles of him; again only once they have thinned out
--                           to cfg.manyZombiesRearm
--   player_hurt  {}         the player lost cfg.hurtMinDrop health (of 100)
--   child_hurt   { by? }    he did ("zombie" | "other": what hurt him last);
--                           each at most every cfg.hurtCooldownMs
--   sickness_hurts {}       the same, but he is sick, and that is what it was
--   player_bitten { where } he sees a bite on the player he did not know of
--                           (COA/domain/Sight: not under a bandage or clothes);
--                           where: the body parts' names
--   player_back  { hours }  the player came back within cfg.backTiles of him,
--                           after cfg.absenceHours (game hours) or more farther
--                           than cfg.absenceTiles
--   woken { by, channel? }  asleep, a loud TV or radio near him woke him (by: "tv"
--                           | "radio"); at most every cfg.noiseAgainMs
-- Asleep (w.child.asleep) he hears of that, of being hurt, and of the player hurt
-- within cfg.hurtWakesTiles: each wakes him (ChildService). The rest waits until
-- he is awake.
--
-- The snapshot needs (beyond COA/domain/Child's): hours (the game's world
-- hours), player.health, child.health (0..100), player.seen, player.wounds, heard
-- (COA/domain/senses/Broadcast).

require "COA/domain/Geo"
require "COA/domain/Sight"
require "COA/domain/senses/Broadcast"
local Geo = COA.Domain.Geo
local Sight = COA.Domain.Sight
local Broadcast = COA.Domain.SenseTypes.Broadcast

local Wakeups = {}

-- The line he says himself (a key of his template's LINES) when no mind answers.
Wakeups.LINES = {
  zombies_many = "zombiesMany",
  player_hurt = "playerHurt",
  child_hurt = "childHurt",
  sickness_hurts = "sicknessHurts",
  player_bitten = "playerBitten",
  player_back = "playerBack",
  woken = "tooLoud",
}

function Wakeups.new()
  return {
    crowded = false,                        -- zombies_many sent, not thinned out yet
    player = { mark = nil, nextAt = 0 },    -- mark: health the next loss counts from
    child = { mark = nil, nextAt = 0, by = nil },
    bites = nil,                            -- by body part, those he has seen; nil: not looked yet
    awaySince = nil,                        -- game hours the player went far, or nil
    noiseAt = nil,                          -- a noise last woke him
  }
end

local function dist2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

local function zombiesWithin(w, range)
  local n, r2 = 0, range * range
  for _, z in ipairs(w.zombies or {}) do
    if dist2(z, w.child) <= r2 then n = n + 1 end
  end
  return n
end

-- Has this one (s.player or s.child) lost enough health to tell?
local function hurt(h, health, now, cfg)
  if health == nil then return false end
  if h.mark == nil or health > h.mark then
    h.mark = health
    return false
  end
  if h.mark - health < cfg.hurtMinDrop or now < h.nextAt then return false end
  h.mark, h.nextAt = health, now + cfg.hurtCooldownMs
  return true
end

-- The bites he sees on the player, and had not before (at the first look: none).
local function newBites(s, w, cfg)
  local where, first = {}, not s.bites
  if not Sight.seesPlayer(w, cfg) then return where end
  s.bites = s.bites or {}
  for _, wound in ipairs(w.player.wounds or {}) do
    if wound.bitten and Sight.shows(wound) and not s.bites[wound.part] then
      s.bites[wound.part] = true
      if not first then where[#where + 1] = wound.part end
    end
  end
  return where
end

-- The first loud TV or radio near him, or nil.
local function noise(w, cfg)
  for _, line in ipairs(w.heard or {}) do
    if (line.volume or 0) >= cfg.noiseVolume and Broadcast.near(w.child, line, cfg) then return line end
  end
  return nil
end

-- What happened this tick, as events { type, data }, in a fixed order.
function Wakeups.check(s, w, cfg)
  local out = {}
  local function add(type, data) out[#out + 1] = { type = type, data = data } end

  local asleep, p, ch = w.child.asleep, w.player, w.child
  local loud = asleep and noise(w, cfg)
  if loud and not (s.noiseAt and w.now - s.noiseAt < cfg.noiseAgainMs) then
    s.noiseAt = w.now
    add("woken", { by = loud.source, channel = loud.channel })
  end

  local n = zombiesWithin(w, cfg.manyZombiesRange)
  if not s.crowded and not asleep and n > cfg.manyZombies then
    s.crowded = true
    add("zombies_many", { count = n })
  elseif s.crowded and n <= cfg.manyZombiesRearm then
    s.crowded = false
  end

  if hurt(s.player, p.health, w.now, cfg) and not (asleep and Geo.dist(p.x, p.y, ch.x, ch.y) > cfg.hurtWakesTiles) then
    add("player_hurt", {})
  end
  for _, h in ipairs(w.child.hurt or {}) do s.child.by = h.source end
  if hurt(s.child, w.child.health, w.now, cfg) then
    if s.child.by == "sickness" then add("sickness_hurts", {}) else add("child_hurt", { by = s.child.by }) end
    s.child.by = nil
  end
  if asleep then return out end

  local bites = newBites(s, w, cfg)
  if #bites > 0 then add("player_bitten", { where = bites }) end

  if w.hours ~= nil then
    local d2 = dist2(w.player, w.child)
    if d2 > cfg.absenceTiles * cfg.absenceTiles then
      s.awaySince = s.awaySince or w.hours
    elseif d2 <= cfg.backTiles * cfg.backTiles and s.awaySince then
      local away = w.hours - s.awaySince
      s.awaySince = nil
      if away >= cfg.absenceHours then add("player_back", { hours = math.floor(away + 0.5) }) end
    end
  end
  return out
end

COA.Domain.Wakeups = Wakeups
return Wakeups
