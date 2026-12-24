-- COA/domain/senses/OwnNeeds.lua
-- A sense (COA/domain/Senses): what he needs himself and cannot see to:
-- thirsty or hungry with nothing on him for it (with something, he just has
-- it: Base:needs), or tired: up too long (COA/domain/Tiredness).
-- Not while he sees to it himself (w.child.getting); looked: he has, in vain.
-- Told again after cfg.needAgainHours, or when it comes back.
--   w.child = { hunger, thirst, pantry, tired, getting, lookedFor }, w.hours
--   data: { need = "thirsty" | "hungry" | "tired", looked = true | nil }

require "COA/domain/Pantry"

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local NEEDS = { "thirsty", "hungry", "tired" } -- the first that is news goes first

-- What he does at home about a need (Child:getting).
local SEES_TO = { get_water = "thirsty", get_food = "hungry" }

local OwnNeeds = { type = "own_needs", line = "ownNeeds", variant = "need", variants = NEEDS }

-- told: by need, the game hours when he said so, for as long as it lasts.
function OwnNeeds.new()
  return { told = {}, need = nil }
end

local function none(list) return #COA.Domain.Pantry.good(list) == 0 end

function OwnNeeds.notice(seen, w, cfg)
  local ch, pantry = w.child, w.child.pantry
  if not w.hours then return nil end
  local has = {
    thirsty = pantry and none(pantry.drinks) and (ch.thirst or 0) >= cfg.drinkAtThirst,
    hungry = pantry and none(pantry.foods) and (ch.hunger or 0) >= cfg.eatAtHunger,
    tired = (ch.tired or 0) >= cfg.tiredAt,
  }
  seen.need = nil
  for _, need in ipairs(NEEDS) do
    local at = seen.told[need]
    if not has[need] then
      seen.told[need] = nil
    elseif SEES_TO[ch.getting or ""] ~= need and (not at or w.hours - at >= cfg.needAgainHours) then
      seen.need = seen.need or need
    end
  end
  if not seen.need then return nil end
  return { need = seen.need, looked = ch.lookedFor and ch.lookedFor[seen.need] }, seen.need
end

function OwnNeeds.accept(seen, w)
  seen.told[seen.need] = w.hours
end

COA.Domain.SenseTypes.OwnNeeds = OwnNeeds
return OwnNeeds
