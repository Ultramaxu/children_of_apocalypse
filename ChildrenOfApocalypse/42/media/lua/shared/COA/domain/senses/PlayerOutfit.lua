-- COA/domain/senses/PlayerOutfit.lua
-- A sense (COA/domain/Senses): the player dressed otherwise than when he last
-- took it in. Only what a child would notice and mention: clothes put on, and
-- a hat, a mask or a bag taken off. Never underwear, nor the player
-- undressing.
--   w.player.wearing = { { id, name, location, type }, ... }  -- as Belongings' items
--   data: { put_on?, took_off? = names }

require "COA/domain/Belongings"
local Belongings = COA.Domain.Belongings

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local PUT_ON = { head = true, face = true, neck = true, top = true, legs = true, feet = true, back = true }
local TAKEN_OFF = { head = true, face = true, back = true }
local TOO_SMALL = { nose = true, ears = true, eartop = true, lefteye = true, righteye = true, necklace = true,
                    necklace_long = true, socks = true }

local PlayerOutfit = { type = "player_outfit", line = "playerOutfit", sight = true }

-- items: what he took in ({ id, name, slot }); nil: he has not looked yet.
-- wearing: all the names as he last saw them, for the mind.
function PlayerOutfit.new()
  return { items = nil, wearing = nil }
end

-- What he sees of it: the names of all, and the items big enough to notice.
local function look(wearing)
  local names, items = {}, {}
  for _, i in ipairs(wearing or {}) do
    local slot = Belongings.slotOf(i.location)
    if slot and not Belongings.isUnderwear(i) then
      names[#names + 1] = i.name
      if PUT_ON[slot] and not TOO_SMALL[Belongings.plain(i.location)] then
        items[#items + 1] = { id = i.id, name = i.name, slot = slot }
      end
    end
  end
  return Belongings.counted(names), items
end

-- Those of list that are not in others, by id.
local function missing(list, others)
  local has, out = {}, {}
  for _, i in ipairs(others) do has[i.id] = true end
  for _, i in ipairs(list) do if not has[i.id] then out[#out + 1] = i end end
  return out
end

function PlayerOutfit.notice(seen, w)
  local names, items = look(w.player.wearing)
  seen.wearing, seen.now = names, items
  if not seen.items then
    seen.items = items
    return nil
  end
  local putOn, tookOff, covered, ids = {}, {}, {}, {}
  for _, i in ipairs(missing(items, seen.items)) do
    putOn[#putOn + 1], ids[#ids + 1], covered[i.slot] = i.name, i.id, true
  end
  for _, i in ipairs(missing(seen.items, items)) do
    if TAKEN_OFF[i.slot] and not covered[i.slot] then tookOff[#tookOff + 1], ids[#ids + 1] = i.name, i.id end
  end
  if #ids == 0 then return nil end
  table.sort(ids) -- the same clothes may come in another order
  return { put_on = #putOn > 0 and Belongings.counted(putOn) or nil,
           took_off = #tookOff > 0 and Belongings.counted(tookOff) or nil }, table.concat(ids, ",")
end

function PlayerOutfit.accept(seen)
  seen.items = seen.now
end

COA.Domain.SenseTypes.PlayerOutfit = PlayerOutfit
return PlayerOutfit
