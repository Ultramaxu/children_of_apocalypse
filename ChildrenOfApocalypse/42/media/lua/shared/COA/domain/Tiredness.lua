-- COA/domain/Tiredness.lua
-- How tired the child is (docs/templates.md): 0 (rested) to 100. It builds up
-- while he is awake (cfg.tiredPerHour) and goes down while he sleeps, fastest in
-- a bed (restPerHourBed), then on a seat (restPerHourSeat), slowest on the ground
-- (restPerHourGround). Pure Lua.
-- Our own, not the game's fatigue: that one also changes what he hears and sees.
-- What it does to him is up to the behaviours, and to senses/OwnNeeds.
--
-- By the world's hours (w.hours), so a night slept through at high speed counts
-- in full.

require "COA/domain/Hours"

COA = COA or {}
COA.Domain = COA.Domain or {}
local Hours = COA.Domain.Hours

local Tiredness = {}

Tiredness.MAX = 100

-- level: as saved, or nil: not known (a new child, or a save from before this).
function Tiredness.new(level)
  return { level = level, at = nil }
end

-- By what he sleeps on, the setting for how much it rests him.
local REST = { bed = "restPerHourBed", seat = "restPerHourSeat", ground = "restPerHourGround" }

-- One tick. sleeping: what he sleeps on, "bed" | "seat" | "ground", or nil: awake.
function Tiredness.update(t, w, sleeping, cfg)
  if not t.level then
    if not w.hour then return end
    t.level = math.min(Tiredness.MAX, Hours.since(w.hour, cfg.wakeHour) * cfg.tiredPerHour) -- up since his wake hour
  end
  if not w.hours then return end
  local passed = math.max(0, w.hours - (t.at or w.hours))
  t.at = w.hours
  local perHour = sleeping and -cfg[REST[sleeping]] or cfg.tiredPerHour
  t.level = math.max(0, math.min(Tiredness.MAX, t.level + passed * perHour))
end

COA.Domain.Tiredness = Tiredness
return Tiredness
