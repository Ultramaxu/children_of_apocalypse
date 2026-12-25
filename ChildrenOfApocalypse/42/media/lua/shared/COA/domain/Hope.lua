-- COA/domain/Hope.lua
-- How much hope the child has left (docs/templates.md), 0..100, kept with his
-- mood (COA/domain/Mood: m.hope). Pure Lua.
--   update  what he sees wears it down (zombies, dead bodies), what he likes to
--           do brings it back; by the world's hours (w.hours)
--   rate    what the mind makes of a talk, or of what is on TV
--   comfort the player hugs him, say
--   lose    what happens once in a life (his mom)
--   spirits what that makes of him: low, mid or high. What it does to him is up to
--           the behaviours (Base:spirits) and to the mind
-- Each, but the last, has so much a day at most (m.hopeDay, saved), so that no day alone
-- breaks him or heals him; and a whole talk counts as one rating (m.hopeTalk).

COA = COA or {}
COA.Domain = COA.Domain or {}

local Hope = {}

local function clamp(v, min, max) return math.max(min, math.min(max, v)) end

local function move(m, by) m.hope = clamp(m.hope + by, 0, 100) end

-- What this day has had so far: seen, done, up and down (ratings), held (comfort). No hours: the
-- day goes on.
local function today(m, hours)
  local day = hours and math.floor(hours / 24)
  if not m.hopeDay or (day and m.hopeDay.day ~= day) then
    m.hopeDay = { day = day, seen = 0, done = 0, up = 0, down = 0, held = 0 }
  end
  return m.hopeDay
end

-- As much of by as the day has left of max for that.
local function ration(day, what, by, max)
  local had = day[what] or 0 -- nil: a day saved before there was such a thing
  by = math.min(by, max - had)
  day[what] = had + by
  return by
end

local function anySeen(list)
  for _, e in ipairs(list or {}) do
    if e.seen then return true end
  end
  return false
end

-- One tick. pastime: he is doing something that lifts his spirits.
function Hope.update(m, w, pastime, cfg)
  if not w.hours then return end
  local passed = math.max(0, w.hours - (m.hopeAt or w.hours))
  m.hopeAt = w.hours
  local day, perHour = today(m, w.hours), 0
  if not w.child.asleep then
    if anySeen(w.zombies) then perHour = perHour + cfg.hopeZombiesPerHour end
    if anySeen(w.bodies) then perHour = perHour + cfg.hopeBodiesPerHour end
  end
  move(m, -ration(day, "seen", passed * perHour, cfg.hopeSeenPerDay))
  if pastime then move(m, ration(day, "done", passed * cfg.hopePastimePerHour, cfg.hopePastimePerDay)) end
end

-- The mind's rating (by), now (ms), at that world hour (or nil). Ratings less than
-- cfg.hopeTalkMs apart are of one talk: together they stay within the bounds of
-- one. Returns what is left of it.
function Hope.rate(m, by, now, hours, cfg)
  local min, max = cfg.hopeRatingMin, cfg.hopeRatingMax
  local talk = m.hopeTalk
  if not talk or now - talk.at >= cfg.hopeTalkMs then talk = { sum = 0 } end
  m.hopeTalk, talk.at = talk, now
  by = clamp(talk.sum + clamp(by, min, max), min, max) - talk.sum
  local day = today(m, hours)
  if by > 0 then
    by = ration(day, "up", by, cfg.hopeRatingsPerDay)
  else
    by = -ration(day, "down", -by, cfg.hopeRatingsPerDay)
  end
  talk.sum = talk.sum + by
  move(m, by)
  return by
end

-- Comforted, worth that much. Returns what is left of it.
function Hope.comfort(m, by, hours, cfg)
  by = ration(today(m, hours), "held", by, cfg.hopeComfortPerDay)
  move(m, by)
  return by
end

-- That much gone at once, whatever the day has had.
function Hope.lose(m, by) move(m, -by) end

-- Set by hand (the debug panel): the day and the talk start over.
function Hope.set(m, hope)
  m.hope, m.hopeDay, m.hopeTalk = clamp(hope, 0, 100), nil, nil
end

-- "low" (little hope left), "mid" (he gets by) or "high" (a child again, while nothing scares him).
function Hope.spirits(m, cfg)
  if m.hope < cfg.lowHope then return "low" end
  return m.hope < cfg.highHope and "mid" or "high"
end

COA.Domain.Hope = Hope
return Hope
