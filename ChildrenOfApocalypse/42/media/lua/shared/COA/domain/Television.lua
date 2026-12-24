-- COA/domain/Television.lua
-- TVs: which channel is meant, and what the mind is told of them. Pure Lua.
-- Watching one: COA/domain/behaviors/cautious_smart/HomeLife.
--   tv = { x, y, z, spotX, spotY, room,       -- spot: where to watch from
--          on, powered, tape,                 -- tape: it plays a tape, not a channel
--          channel,                           -- the number it is on
--          channels = { { name, channel, showing }, ... } }  -- showing: something is on there

COA = COA or {}
COA.Domain = COA.Domain or {}

local Television = {}

-- How loud, in words -> the game's volume (0..1).
Television.VOLUMES = { quiet = 0.15, normal = 0.5, loud = 0.9 }

-- The TV standing at (at.x, at.y, at.z), or nil.
function Television.at(tvs, at)
  for _, tv in ipairs(tvs) do
    if tv.x == at.x and tv.y == at.y and tv.z == at.z then return tv end
  end
  return nil
end

-- The channel it is on, or nil.
function Television.current(tv)
  for _, ch in ipairs(tv.channels or {}) do
    if ch.channel == tv.channel then return ch end
  end
  return nil
end

-- The channel meant by a name (whole, a part of it, or with more around it) or
-- its number, or nil.
function Television.named(tv, name)
  name = string.lower(name)
  if name == "" then return nil end
  local part
  for _, ch in ipairs(tv.channels or {}) do
    local own = string.lower(ch.name)
    if own == name or tostring(ch.channel) == name then return ch end
    if own:find(name, 1, true) or name:find(own, 1, true) then part = part or ch end
  end
  return part
end

-- A channel with something on, by the dice (roll: 0 <= roll < 1), or nil.
function Television.somethingOn(tv, roll)
  local showing = {}
  for _, ch in ipairs(tv.channels or {}) do
    if ch.showing then showing[#showing + 1] = ch end
  end
  return showing[math.floor(roll * #showing) + 1]
end

function Television.forMind(tvs)
  local out = {}
  for i, tv in ipairs(tvs) do
    local current = Television.current(tv)
    local t = { room = tv.room, on = tv.on, tape = tv.tape, channel = current and current.name, showing = {}, nothing_on = {} }
    for _, ch in ipairs(tv.channels or {}) do
      local list = ch.showing and t.showing or t.nothing_on
      list[#list + 1] = ch.name
    end
    out[i] = t
  end
  return out
end

COA.Domain.Television = Television
return Television
