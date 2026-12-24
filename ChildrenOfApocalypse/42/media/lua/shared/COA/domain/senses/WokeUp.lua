-- COA/domain/senses/WokeUp.lua
-- A sense (COA/domain/Senses): he has just woken up by himself (COA/domain/Slept).
-- Told by the service, not seen.
--   data: { hours, on = "bed" | "seat" | "ground" }

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local WokeUp = { type = "woke_up", line = "wokeUp", variant = "on", variants = { "bed", "seat", "ground" } }

function WokeUp.new() return { news = nil } end

function WokeUp.notice(seen)
  local n = seen.news
  if not n then return nil end
  return { hours = n.hours, on = n.on }, n.on
end

function WokeUp.accept(seen) seen.news = nil end

COA.Domain.SenseTypes.WokeUp = WokeUp
return WokeUp
