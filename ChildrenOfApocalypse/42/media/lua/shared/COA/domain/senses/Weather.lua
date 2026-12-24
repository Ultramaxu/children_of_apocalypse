-- COA/domain/senses/Weather.lua
-- A sense (COA/domain/Senses): thunder, rain, or cold (the air where he is),
-- each news when he has had none of it for cfg.weatherAgainHours. Thunder also
-- raises his alert (COA/domain/Mood).
--   w.weather = { thunder = claps since the last tick, raining, temperature }
--   data: { what = "thunder" | "rain" | "cold" }

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local KINDS = { "thunder", "rain", "cold" } -- the first that is news goes first

local Weather = { type = "weather", line = "weather", variant = "what", variants = KINDS }

-- at: by kind, the game hours when he last had it; clapAt: ms.
function Weather.new()
  return { looked = false, at = {}, clapAt = nil, what = nil }
end

function Weather.notice(seen, w, cfg)
  local weather, hours = w.weather or {}, w.hours
  if not hours then return nil end
  if (weather.thunder or 0) > 0 then seen.clapAt = w.now end
  local here = {
    thunder = seen.clapAt and w.now - seen.clapAt < cfg.thunderMemoryMs,
    rain = weather.raining,
    cold = weather.temperature and weather.temperature < cfg.coldBelow,
  }
  local first = not seen.looked
  seen.looked, seen.what = true, nil
  for _, what in ipairs(KINDS) do
    if here[what] then
      local at = seen.at[what]
      if first or (at and hours - at < cfg.weatherAgainHours) then
        seen.at[what] = hours
      else
        seen.what = seen.what or what
      end
    end
  end
  if not seen.what then return nil end
  return { what = seen.what }, seen.what
end

function Weather.accept(seen, w)
  seen.at[seen.what] = w.hours
end

COA.Domain.SenseTypes.Weather = Weather
return Weather
