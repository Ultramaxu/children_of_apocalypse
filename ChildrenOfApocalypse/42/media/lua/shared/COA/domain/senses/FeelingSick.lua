-- COA/domain/senses/FeelingSick.lua
-- A sense (COA/domain/Senses): he feels sick (COA/domain/Sickness). Told again when it
-- gets worse, after cfg.needAgainHours, or when it comes back.
--   w.child.sickness = nil | { how, ate }, w.hours
--   data: { how = "queasy" | "sick" | "awful", ate = what he last ate before | nil }

require "COA/domain/Sickness"
local WORSE = COA.Domain.Sickness.WORSE

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local FeelingSick = { type = "feeling_sick", line = "feelingSick", variant = "how", variants = { "queasy", "sick", "awful" } }

-- told: { how, at = game hours } he last said, for as long as it lasts; how: now.
function FeelingSick.new() return { told = nil, how = nil } end

function FeelingSick.notice(seen, w, cfg)
  local now, told = w.child.sickness, seen.told
  if not now then seen.told = nil end
  if not now or not w.hours then return nil end
  if told and WORSE[now.how] <= WORSE[told.how] and w.hours - told.at < cfg.needAgainHours then return nil end
  seen.how = now.how
  return { how = now.how, ate = now.ate }, now.how
end

function FeelingSick.accept(seen, w) seen.told = { how = seen.how, at = w.hours } end

COA.Domain.SenseTypes.FeelingSick = FeelingSick
return FeelingSick
