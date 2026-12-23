-- COA/domain/FirstAid.lua
-- First aid: which wound to bandage, with what, and what the mind is told of
-- it. Pure Lua. Doing it: COA/domain/behaviors/Care.
--   wounds  { { part = "Left Hand", index, bleeding, bitten, bandaged, covered }, ... }
--           -- index: the game's; covered: by whole clothes (COA/domain/Sight)
--   kit     { his, yours = { { id, name, power }, ... } }  -- clean bandages on
--           him and on the player; power: the game's bandage power

require "COA/domain/Sight"
local Sight = COA.Domain.Sight

local FirstAid = {}

local function urgency(wound)
  if wound.bleeding then return 2 end
  return wound.bitten and 1 or 0
end

-- The wound to bandage, or nil: the worst one he can see.
-- opts.part: that one, by its name; opts.any: hidden ones too (he is shown).
function FirstAid.pick(wounds, opts)
  local best
  for _, wound in ipairs(wounds or {}) do
    local meant
    if opts.part then meant = wound.part:lower() == opts.part:lower() else meant = opts.any or Sight.shows(wound) end
    if meant and not wound.bandaged and (not best or urgency(wound) > urgency(best)) then best = wound end
  end
  return best
end

-- The wound at that index, or nil when it is gone.
function FirstAid.at(wounds, index)
  for _, wound in ipairs(wounds or {}) do
    if wound.index == index then return wound end
  end
  return nil
end

local function strongest(items)
  local best
  for _, item in ipairs(items) do
    if not best or item.power > best.power then best = item end
  end
  return best
end

-- What to bandage with, and whose it is ("his" | "yours"); nil: nothing.
function FirstAid.bandage(kit)
  if not kit then return nil end
  local his = strongest(kit.his)
  if his then return his, "his" end
  local yours = strongest(kit.yours)
  if yours then return yours, "yours" end
  return nil
end

local function describe(wound)
  local how = {}
  if wound.bandaged then
    how[1] = "bandaged"
  else
    if wound.bitten then how[#how + 1] = "bitten" end
    if wound.bleeding then how[#how + 1] = "bleeding" end
  end
  return #how == 0 and wound.part or wound.part .. " (" .. table.concat(how, ", ") .. ")"
end

-- For the mind: his wounds, the player's he can see (a bandage shows; nil
-- wounds: he does not see the player), and how many bandages each has.
function FirstAid.forMind(own, players, kit)
  local out = { your_wounds = {}, your_bandages = kit and #kit.his or 0, player_bandages = kit and #kit.yours or 0 }
  for _, wound in ipairs(own) do table.insert(out.your_wounds, describe(wound)) end
  if players then
    out.player_wounds = {}
    for _, wound in ipairs(players) do
      if wound.bandaged or Sight.shows(wound) then table.insert(out.player_wounds, describe(wound)) end
    end
  end
  return out
end

COA.Domain.FirstAid = FirstAid
return FirstAid
