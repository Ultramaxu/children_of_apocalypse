-- COA/domain/Hours.lua
-- Hours of the day (0..24, with fractions). Pure Lua.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Hours = {}

-- Hours since `from`, around the clock. Not with %: in the game's Lua, -9 % 24
-- is -9, not 15.
function Hours.since(hour, from)
  local hours = hour - from
  return hours < 0 and hours + 24 or hours
end

COA.Domain.Hours = Hours
return Hours
