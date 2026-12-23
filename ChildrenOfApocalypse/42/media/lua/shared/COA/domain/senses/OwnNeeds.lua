-- COA/domain/senses/OwnNeeds.lua
-- A sense (COA/domain/Senses): what he needs himself and cannot see to:
-- thirsty or hungry with nothing on him for it (with something, he just has
-- it: Base:needs), or tired: still up late at night. By the hour, not the
-- game's fatigue: he does not really sleep yet, so that would never go down.
-- Told again after cfg.needAgainHours, or when it comes back.
--   w.child = { hunger, thirst, pantry }, w.hour, w.hours
--   data: { need = "thirsty" | "hungry" | "tired" }

require "COA/domain/HouseRules"
local HouseRules = COA.Domain.HouseRules

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local NEEDS = { "thirsty", "hungry", "tired" } -- the first that is news goes first

local OwnNeeds = { type = "own_needs", line = "ownNeeds", variant = "need", variants = NEEDS }

-- told: by need, the game hours when he said so, for as long as it lasts.
function OwnNeeds.new()
  return { told = {}, need = nil }
end

local function hasFood(pantry)
  for _, food in ipairs(pantry.foods) do if not food.rotten then return true end end
  return false
end

function OwnNeeds.notice(seen, w, cfg)
  local ch, pantry = w.child, w.child.pantry
  if not w.hours then return nil end
  local has = {
    thirsty = pantry and #pantry.drinks == 0 and (ch.thirst or 0) >= cfg.drinkAtThirst,
    hungry = pantry and not hasFood(pantry) and (ch.hunger or 0) >= cfg.eatAtHunger,
    tired = w.hour and HouseRules.holds({ from = cfg.tiredFromHour, to = cfg.tiredToHour }, w.hour),
  }
  seen.need = nil
  for _, need in ipairs(NEEDS) do
    local at = seen.told[need]
    if not has[need] then
      seen.told[need] = nil
    elseif not at or w.hours - at >= cfg.needAgainHours then
      seen.need = seen.need or need
    end
  end
  if not seen.need then return nil end
  return { need = seen.need }, seen.need
end

function OwnNeeds.accept(seen, w)
  seen.told[seen.need] = w.hours
end

COA.Domain.SenseTypes.OwnNeeds = OwnNeeds
return OwnNeeds
