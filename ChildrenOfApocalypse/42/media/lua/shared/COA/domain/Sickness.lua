-- COA/domain/Sickness.lua
-- How sick he feels, in a word, and what he thinks it came from. Pure Lua.
--   w.child.sick     nil | 0..4, the game's own mood for it: bad food or water, rotting
--                    bodies near, or a zombie's bite
--   w.child.stench   true: rotting bodies near make him sick
--   the last meal    { name, hours } (Base:needs), or nil
-- He blames what he ate last, up to cfg.sickFromMealHours before; not when he is bitten
-- or among rotting bodies. It stays what he blames until he is well.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Sickness = {}

Sickness.HOW = { "queasy", "sick", "sick", "awful" }
-- The greater, the worse.
Sickness.WORSE = { queasy = 1, sick = 2, awful = 3 }

local function isBitten(child)
  for _, wound in ipairs(child.wounds or {}) do if wound.bitten then return true end end
  return false
end

local function blames(w, meal, cfg)
  if not meal or not w.hours or w.child.stench or isBitten(w.child) then return nil end
  return w.hours - meal.hours <= cfg.sickFromMealHours and meal.name or nil
end

-- was: what this gave last time. Returns nil (well) or { how, ate = a food's name | nil }.
function Sickness.feeling(was, w, meal, cfg)
  local how = Sickness.HOW[w.child.sick or 0]
  if not how then return nil end
  if was then return { how = how, ate = was.ate } end
  return { how = how, ate = blames(w, meal, cfg) }
end

COA.Domain.Sickness = Sickness
return Sickness
