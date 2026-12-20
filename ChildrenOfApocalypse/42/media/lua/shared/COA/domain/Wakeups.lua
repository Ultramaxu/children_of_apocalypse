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
--   player_back  { hours }  the player came back within cfg.backTiles of him,
--                           after cfg.absenceHours (game hours) or more farther
--                           than cfg.absenceTiles
--
-- The snapshot needs (beyond COA/domain/Child's): hours (the game's world
-- hours), player.health, child.health (0..100).

COA = COA or {}
COA.Domain = COA.Domain or {}

local Wakeups = {}

-- The line he says himself (a key of his template's LINES) when no mind answers.
Wakeups.LINES = {
  zombies_many = "zombiesMany",
  player_hurt = "playerHurt",
  child_hurt = "childHurt",
  player_back = "playerBack",
}

function Wakeups.new()
  return {
    crowded = false,                        -- zombies_many sent, not thinned out yet
    player = { mark = nil, nextAt = 0 },    -- mark: health the next loss counts from
    child = { mark = nil, nextAt = 0, by = nil },
    awaySince = nil,                        -- game hours the player went far, or nil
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

-- What happened this tick, as events { type, data }, in a fixed order.
function Wakeups.check(s, w, cfg)
  local out = {}
  local function add(type, data) out[#out + 1] = { type = type, data = data } end

  local n = zombiesWithin(w, cfg.manyZombiesRange)
  if not s.crowded and n > cfg.manyZombies then
    s.crowded = true
    add("zombies_many", { count = n })
  elseif s.crowded and n <= cfg.manyZombiesRearm then
    s.crowded = false
  end

  if hurt(s.player, w.player.health, w.now, cfg) then add("player_hurt", {}) end
  for _, h in ipairs(w.child.hurt or {}) do s.child.by = h.source end
  if hurt(s.child, w.child.health, w.now, cfg) then
    add("child_hurt", { by = s.child.by })
    s.child.by = nil
  end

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
