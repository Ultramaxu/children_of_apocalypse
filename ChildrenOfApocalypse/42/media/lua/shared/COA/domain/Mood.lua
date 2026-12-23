-- COA/domain/Mood.lua
-- The child's mood (docs/templates.md): alert (panic, 0..100), hardship (time
-- spent with alert above 50, which wears down how much sightings rattle him),
-- and hope (fixed for now). Pure Lua. Which rules apply is up to the
-- behaviour (rules.sightings, rules.damage, rules.hardship, rules.thunder,
-- rules.bodies: the last two with numbers from its config); decay always.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Mood = {}

Mood.RISE_MS = 5000          -- sightings raise alert every 5 s
Mood.RISE_PER_ZOMBIE = 0.5
Mood.MAX_ZOMBIES = 10
Mood.MEMORY_MS = 10000       -- a zombie seen in the last 10 s still counts
Mood.DECAY_MS = 10000        -- alert decays every 10 s
Mood.DAMAGE_ZOMBIE = 85      -- hurt by a zombie: alert at least this
Mood.DAMAGE_OTHER = 45       -- hurt by anything else: at least this
Mood.HARDSHIP_ALERT = 50     -- time above this alert counts as hardship
Mood.HOPE = 50               -- fixed for now

local LN2 = 0.6931471805599453

-- Natural log in plain arithmetic: Kahlua may not have math.log.
function Mood.ln(x)
  local k = 0
  while x > 2 do x = x / 2; k = k + 1 end
  while x < 1 do x = x * 2; k = k - 1 end
  local t = (x - 1) / (x + 1)  -- x in [1, 2]: t in [0, 1/3], so the series converges fast
  local t2, term, sum = t * t, t, 0
  for i = 1, 41, 2 do
    sum = sum + term / i
    term = term * t2
  end
  return k * LN2 + 2 * sum
end

-- Sightings' effect after this much hardship: 1, then 0.95 at 5 minutes and
-- -0.05 per 10 more minutes, down to 0.8.
function Mood.efficiency(hardshipMs)
  local minutes = hardshipMs / 60000
  if minutes < 5 then return 1.0 end
  local steps = 1 + math.floor((minutes - 5) / 10)
  return math.max(0.8, 1.0 - 0.05 * steps)
end

-- saved: { alert, hope, hardshipMs } (from state()), or nil for a new child.
function Mood.new(saved)
  saved = saved or {}
  return {
    alert = saved.alert or 0,
    hope = saved.hope or Mood.HOPE,
    hardshipMs = saved.hardshipMs or 0,
    seenAt = {},   -- zombie id -> when he last saw it
    bodies = nil,  -- the dead bodies he has seen, by id; nil: not looked yet
  }
end

-- What is saved.
function Mood.state(m)
  return { alert = m.alert, hope = m.hope, hardshipMs = m.hardshipMs }
end

local function clamp(v) return math.max(0, math.min(100, v)) end

-- Something unsettling, that alone brings him to max at most.
local function unsettle(m, by, max)
  m.alert = math.max(m.alert, math.min(max, m.alert + by))
end

-- Dead bodies: each he had not seen before unsettles him (those there at the
-- first look do not). Returns whether there is one in sight.
local function lookAtBodies(m, w, cfg)
  local first, inSight = not m.bodies, false
  m.bodies = m.bodies or {}
  for _, b in ipairs(w.bodies or {}) do
    if b.seen then
      inSight = true
      if not first and not m.bodies[b.id] then
        unsettle(m, cfg.bodyAlert * Mood.efficiency(m.hardshipMs), cfg.bodyAlertMax)
      end
      m.bodies[b.id] = true
    end
  end
  return inSight
end

-- One tick. w: the world snapshot (zombies with id and seen; child.hurt;
-- weather.thunder; bodies with id and seen). cfg: his settings (thunder*, body*).
function Mood.update(m, w, rules, cfg)
  local now = w.now
  if not m.lastNow then
    m.lastNow, m.riseAt, m.decayAt = now, now + Mood.RISE_MS, now + Mood.DECAY_MS
  end

  if rules.hardship and m.alert > Mood.HARDSHIP_ALERT then
    m.hardshipMs = m.hardshipMs + (now - m.lastNow)
  end

  for _, z in ipairs(w.zombies or {}) do
    if z.seen and z.id ~= nil then m.seenAt[z.id] = now end
  end

  if rules.damage then
    for _, h in ipairs(w.child.hurt or {}) do
      m.alert = math.max(m.alert, h.source == "zombie" and Mood.DAMAGE_ZOMBIE or Mood.DAMAGE_OTHER)
    end
  end

  local claps = rules.thunder and w.weather and w.weather.thunder or 0
  if claps > 0 then unsettle(m, claps * cfg.thunderAlert, cfg.thunderAlertMax) end
  local bodies = rules.bodies and lookAtBodies(m, w, cfg)

  if now >= m.riseAt then
    m.riseAt = now + Mood.RISE_MS
    if rules.sightings then
      local n = 0
      for id, at in pairs(m.seenAt) do
        if now - at <= Mood.MEMORY_MS then n = n + 1 else m.seenAt[id] = nil end
      end
      n = math.min(n, Mood.MAX_ZOMBIES)
      m.alert = clamp(m.alert + Mood.RISE_PER_ZOMBIE * n * Mood.efficiency(m.hardshipMs))
    end
  end

  if now >= m.decayAt then
    m.decayAt = now + Mood.DECAY_MS
    if m.alert > 0 then
      local lowest = bodies and math.min(m.alert, cfg.bodyAlertHold) or 0
      m.alert = math.max(lowest, m.alert - (1 + Mood.ln(100 / m.alert)))
    end
  end

  m.lastNow = now
end

COA.Domain.Mood = Mood
return Mood
