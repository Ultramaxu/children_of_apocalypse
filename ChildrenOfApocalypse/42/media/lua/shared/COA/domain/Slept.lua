-- COA/domain/Slept.lua
-- How long the child has slept, and on what, for when he wakes up by himself:
-- in the morning, or rested. Pure Lua.
-- By the world's hours (w.hours), so a night slept through at high speed counts
-- in full.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Slept = {}

-- since: the world's hours when he fell asleep, nil: awake; on: "bed" | "seat" | "ground".
function Slept.new() return { since = nil, on = nil } end

-- One tick. now = { sleeping = what he sleeps on, or nil: awake,
--                   woken = something woke him, or keeps him up,
--                   toBed = on his way to where he will sleep }.
-- Returns { hours (to the nearest half), on } when he has just woken up by himself,
-- after cfg.wokeUpMinHours or more; else nil.
function Slept.update(s, hours, now, cfg)
  if now.sleeping then
    s.since, s.on = s.since or hours, now.sleeping
    return nil
  end
  if now.toBed and not now.woken then return nil end -- from his nap to his night's sleep
  local since, on = s.since, s.on
  s.since, s.on = nil, nil
  if now.woken or not since or not hours or hours - since < cfg.wokeUpMinHours then return nil end
  return { hours = math.floor((hours - since) * 2 + 0.5) / 2, on = on }
end

COA.Domain.Slept = Slept
return Slept
