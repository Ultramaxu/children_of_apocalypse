-- COA/domain/senses/PlayerArmed.lua
-- A sense (COA/domain/Senses): a weapon in the player's hands that he does not
-- know yet, or has not seen for cfg.weaponFamiliarMs. The game counts pens and
-- spoons as weapons: only those that do cfg.weaponMinDamage are.
--   w.player.weapon = nil | { name, gun, damage }
--   data: { weapon = name, kind = "gun" | "melee" }

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local PlayerArmed = { type = "player_armed", line = "playerArmed", sight = true }

-- known: weapon name -> when he last saw it; holding: the one in hand, to tell the mind.
function PlayerArmed.new()
  return { known = {}, holding = nil, looked = false }
end

function PlayerArmed.notice(seen, w, cfg)
  local weapon, first = w.player.weapon, not seen.looked
  seen.looked = true
  if weapon and weapon.damage < cfg.weaponMinDamage then weapon = nil end
  seen.holding = weapon and weapon.name
  if not weapon then return nil end
  local at = seen.known[weapon.name]
  if first or (at and w.now - at < cfg.weaponFamiliarMs) then
    seen.known[weapon.name] = w.now
    return nil
  end
  return { weapon = weapon.name, kind = weapon.gun and "gun" or "melee" }, weapon.name
end

function PlayerArmed.accept(seen, w)
  seen.known[seen.holding] = w.now
end

COA.Domain.SenseTypes.PlayerArmed = PlayerArmed
return PlayerArmed
