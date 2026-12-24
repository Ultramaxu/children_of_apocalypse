-- COA/domain/senses/PlayerDrunk.lua
-- A sense (COA/domain/Senses): the player has been drinking: tipsy, then drunk.
-- Not again as they sober up, until they are.
--   w.player.drunk  the game's intoxication, 0..100
--   data: { level = "tipsy" | "drunk" }

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local LEVELS = { "tipsy", "drunk" }

local PlayerDrunk = { type = "player_drunk", line = "playerDrunk", variant = "level", variants = LEVELS, sight = true }

-- known: the level (0: sober) he has taken in; nil: he has not looked yet.
function PlayerDrunk.new()
  return { known = nil, now = nil }
end

function PlayerDrunk.notice(seen, w, cfg)
  local drunk = w.player.drunk or 0
  seen.now = drunk >= cfg.drunkVery and 2 or drunk >= cfg.drunkTipsy and 1 or 0
  if not seen.known or seen.now == 0 then seen.known = seen.now end
  if seen.now <= seen.known then return nil end
  return { level = LEVELS[seen.now] }, seen.now
end

function PlayerDrunk.accept(seen)
  seen.known = seen.now
end

COA.Domain.SenseTypes.PlayerDrunk = PlayerDrunk
return PlayerDrunk
