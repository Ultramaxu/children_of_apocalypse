-- COA/domain/senses/PlayerWounded.lua
-- A sense (COA/domain/Senses): the player bleeds somewhere he can see
-- (COA/domain/Sight). Not a bite: that is urgent (COA/domain/Wakeups). A wound
-- he knows is news again only once it has stopped bleeding in between.
--   data: { where = the body parts' names }

require "COA/domain/Sight"
local Sight = COA.Domain.Sight

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local PlayerWounded = { type = "player_wounded", line = "playerWounded", sight = true }

-- known: by body part, the bleeding ones he has taken in; nil: he has not looked yet.
function PlayerWounded.new()
  return { known = nil, showing = nil }
end

function PlayerWounded.notice(seen, w)
  local known, where = {}, {}
  seen.showing = {}
  for _, wound in ipairs(w.player.wounds or {}) do
    if wound.bleeding then
      known[wound.part] = seen.known and seen.known[wound.part]
      if Sight.shows(wound) then
        seen.showing[#seen.showing + 1] = wound.part
        if not wound.bitten and not known[wound.part] then where[#where + 1] = wound.part end
      end
    end
  end
  local first = not seen.known
  seen.known = known
  if first then PlayerWounded.accept(seen) end
  if first or #where == 0 then return nil end
  return { where = where }, table.concat(where, ",")
end

function PlayerWounded.accept(seen)
  for _, part in ipairs(seen.showing) do seen.known[part] = true end
end

COA.Domain.SenseTypes.PlayerWounded = PlayerWounded
return PlayerWounded
