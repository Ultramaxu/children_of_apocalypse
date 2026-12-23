-- COA/domain/senses/PlayerBloody.lua
-- A sense (COA/domain/Senses): blood on the player, theirs or not: enough of it
-- (cfg.bloodMin), and cfg.bloodStep more than he knows of. Washed off, the next
-- is news again.
--   w.player.blood  0..1, over the whole body, skin and clothes
--   data: { amount = "some" | "lots" }  -- lots: from cfg.bloodLots

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local PlayerBloody = { type = "player_bloody", line = "playerBloody", sight = true }

-- known: the blood he has taken in; nil: he has not looked yet.
function PlayerBloody.new()
  return { known = nil }
end

function PlayerBloody.notice(seen, w, cfg)
  local blood = w.player.blood or 0
  seen.known = math.min(seen.known or blood, blood)
  if blood < cfg.bloodMin or blood - seen.known < cfg.bloodStep then return nil end
  local amount = blood >= cfg.bloodLots and "lots" or "some"
  return { amount = amount }, amount
end

function PlayerBloody.accept(seen, w)
  seen.known = w.player.blood
end

COA.Domain.SenseTypes.PlayerBloody = PlayerBloody
return PlayerBloody
