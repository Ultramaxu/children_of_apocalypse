-- COA/domain/Clearing.lua
-- The player clears zombies out: the child follows their kills, so that he
-- knows they are fighting, not leaving him, and gets used to it. Pure Lua.
--   A clearing is cfg.clearingKills kills or more, none longer than
--   cfg.clearingGapMs after the last. How many he has been through is saved
--   with his mood (Child:moodState).

COA = COA or {}
COA.Domain = COA.Domain or {}

local Clearing = {}

-- times: the clearings he has been through (state()), or nil.
function Clearing.new(times)
  return {
    times = times or 0,
    total = nil,   -- the game's count of the player's kills; nil: not looked yet
    lastAt = nil,  -- when he last noticed one; nil: none yet
    kills = nil,   -- in this clearing...
    counted = nil, -- ...which is in times
  }
end

-- What is saved; nil: nothing yet.
function Clearing.state(s)
  return s.times > 0 and s.times or nil
end

-- One tick. w: the world snapshot (now, player.kills).
function Clearing.update(s, w, cfg)
  local total = w.player.kills
  if not total then return end
  local more = total - (s.total or total)
  s.total = total
  if more <= 0 then return end -- fewer: another character of the player's
  if not Clearing.now(s, w.now, cfg) then s.kills, s.counted = 0, false end
  s.kills, s.lastAt = s.kills + more, w.now
  if not s.counted and s.kills >= cfg.clearingKills then
    s.counted, s.times = true, s.times + 1
  end
end

local function habit(times, cfg)
  if times >= cfg.clearingUsedTo then return "used_to_it" end
  return times == 1 and "first" or "again"
end

-- The one going on, or just over: { kills, times?, habit? = "first" | "again" |
-- "used_to_it" } (times and habit once there are enough kills), or nil.
function Clearing.now(s, now, cfg)
  if not s.lastAt or now - s.lastAt > cfg.clearingGapMs then return nil end
  if not s.counted then return { kills = s.kills } end
  return { kills = s.kills, times = s.times, habit = habit(s.times, cfg) }
end

COA.Domain.Clearing = Clearing
return Clearing
