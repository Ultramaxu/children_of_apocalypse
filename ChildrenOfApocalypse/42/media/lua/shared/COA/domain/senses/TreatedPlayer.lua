-- COA/domain/senses/TreatedPlayer.lua
-- A sense (COA/domain/Senses): how treating the player went
-- (COA/domain/behaviors/Care). Told by the service, not seen.
--   data: { outcome = "done" | "no_wound" | "no_bandage" | "scared" | "gave_up", where? }

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local TreatedPlayer = { type = "treated_player", line = "treatedPlayer", variant = "outcome",
                        variants = { "done", "no_wound", "no_bandage", "scared", "gave_up" } }

function TreatedPlayer.new() return { news = nil } end

function TreatedPlayer.notice(seen)
  local n = seen.news
  if not n then return nil end
  return { outcome = n.outcome, where = n.where }, n.outcome
end

function TreatedPlayer.accept(seen) seen.news = nil end

COA.Domain.SenseTypes.TreatedPlayer = TreatedPlayer
return TreatedPlayer
