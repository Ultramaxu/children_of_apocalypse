-- COA/domain/Belongings.lua
-- What the child has on him: his clothes, his bag, food and drink, and the
-- rest. How it is shown, what the player may do with each thing, what he can
-- still carry, and what the mind hears of it. Pure Lua: the game's items come
-- in as plain tables (COA/adapters/PZInventory).
--
-- Things (what he has on him now):
--   { items = { item, ... },
--     load, maxLoad,                 -- what he carries, and at most (the game's weights)
--     bag = nil | { id, name, free, reduction } } -- the bag he wears: the weight it
--                                    -- still takes, and how much lighter it makes it (0..1)
-- Item:
--   { id, name,
--     kind = "food" | "drink" | "clothes" | "bag" | "other",
--     location = nil | "hat" | ...,  -- where it is worn (the game's body location)
--     type = nil | "Base.Hat_Beany",  -- the game's item type
--     weight, wornWeight,            -- carried, and worn
--     worn, inBag, broken,           -- true or not
--     bad = nil | "rotten" | "raw" | ..., -- food or drink he will not have, and why (COA/domain/Pantry)
--     noBag,                         -- too big for the bag he wears, or not allowed in it
--     his }                          -- it is on him already (not the player's)

require "COA/domain/Pantry"

COA = COA or {}
COA.Domain = COA.Domain or {}

local Belongings = {}

Belongings.config = {
  maxLoad = 8,     -- what a child can carry, worn clothes and bag included
  listMax = 12,    -- names in one list for the mind, at most
}

-- Slots, head to feet. main: shown even when he wears nothing there.
local SLOTS = {
  { key = "head",  label = "Head", main = true },
  { key = "face",  label = "Face" },
  { key = "neck",  label = "Neck" },
  { key = "top",   label = "Top", main = true },
  { key = "hands", label = "Hands" },
  { key = "waist", label = "Waist" },
  { key = "legs",  label = "Legs", main = true },
  { key = "feet",  label = "Feet", main = true },
  { key = "back",  label = "Back", main = true },
  { key = "other", label = "Other" },
}

-- The game's body locations (ItemBodyLocation), by slot. One that is not here
-- (another mod's) goes under "other".
local LOCATIONS = {
  head = "hat fullhat fullsuithead fullsuitheadscba",
  face = "eyes lefteye righteye mask maskeyes maskfull nose ears eartop",
  neck = "neck scarf necklace necklace_long gorget",
  top = "tshirt shirt shortsleeveshirt tanktop sweater sweaterhat jersey jacket jacket_bulky jacket_down "
    .. "jackethat jackethat_bulky jacketsuit dress longdress bathrobe fullrobe fulltop fullsuit boilersuit "
    .. "bodycostume torso1 torso1legs1 torsoextra torsoextravest torsoextravestbullet cuirass",
  hands = "hands handsleft handsright leftwrist rightwrist left_middlefinger left_ringfinger "
    .. "right_middlefinger right_ringfinger",
  waist = "belt beltextra fannypackfront fannypackback",
  legs = "pants pants_skinny pantsextra shortpants shortsshort skirt longskirt legs1 legs5",
  feet = "shoes socks",
  back = "back satchel scba scbanotank",
}

-- Underwear (swimwear and lingerie too: the game files them there) is no
-- business of the player's: a child wears what they started with, and it is
-- never shown, given, put on, taken off or told to the mind.
local UNDERWEAR = "underwear underwearbottom underweartop underwearextra1 underwearextra2 codpiece tail"
local UNDERWEAR_TYPES = { ["Base.Dress_SatinNegligee"] = true } -- filed under dresses

-- What dresses the chest and the legs: one of each always stays on
-- (Belongings.bares). Not coats, waistcoats and such, worn open.
local COVERS = {
  top = "tshirt shirt shortsleeveshirt tanktop sweater sweaterhat jersey dress longdress fullrobe fullsuit "
    .. "fullsuithead fullsuitheadscba boilersuit bodycostume torso1 torso1legs1",
  legs = "pants pants_skinny pantsextra shortpants shortsshort skirt longskirt dress longdress fullrobe fullsuit "
    .. "fullsuithead fullsuitheadscba boilersuit bodycostume torso1legs1",
}

-- Worn as far as the game goes, but nothing you could take off him.
local NOT_THINGS = "wound zeddmg bandage makeup_eyes makeup_eyesshadow makeup_fullface makeup_lips"

local slotByLocation, notThings, underwear, covers = {}, {}, {}, { top = {}, legs = {} }
local function eachWord(list, fn) list:gsub("%S+", fn) end -- the game's Lua may lack gmatch
for slot, list in pairs(LOCATIONS) do
  eachWord(list, function(name) slotByLocation[name] = slot end)
end
eachWord(NOT_THINGS, function(name) notThings[name] = true end)
eachWord(UNDERWEAR, function(name) underwear[name] = true end)
for part, list in pairs(COVERS) do
  eachWord(list, function(name) covers[part][name] = true end)
end

-- "base:Hat" -> "hat"
local function plain(location)
  return (string.lower(tostring(location)):gsub("^.*:", ""))
end
Belongings.plain = plain

-- The slot of a body location ("base:hat" or "Hat"), or nil for a wound and such.
function Belongings.slotOf(location)
  local name = plain(location)
  if notThings[name] then return nil end
  return slotByLocation[name] or "other"
end

function Belongings.isUnderwear(item)
  return underwear[plain(item.location)] or UNDERWEAR_TYPES[item.type] or false
end

-- What of his the player and the mind know about.
local function known(things)
  local out = {}
  for _, i in ipairs(things.items) do
    if not Belongings.isUnderwear(i) then out[#out + 1] = i end
  end
  return out
end

-- Would going from wearing something at these locations to those leave the
-- chest or the legs bare, that were not?
function Belongings.bares(before, after)
  local function covered(part, locations)
    for _, location in ipairs(locations) do if covers[part][plain(location)] then return true end end
    return false
  end
  local function bared(part) return covered(part, before) and not covered(part, after) end
  return bared("top") or bared("legs")
end

-- Worn, and the last thing on his chest or legs: another can replace it, but
-- it does not just come off.
local function staysOn(item, things)
  local before, after = {}, {}
  for _, i in ipairs(things.items) do
    if i.worn then
      before[#before + 1] = i.location
      if i.id ~= item.id then after[#after + 1] = i.location end
    end
  end
  return Belongings.bares(before, after)
end

local function isSupply(item) return item.kind == "food" or item.kind == "drink" end

-- What he will not have last, then by name.
local function byName(a, b)
  if (a.item.bad == nil) ~= (b.item.bad == nil) then return a.item.bad == nil end
  return a.item.name < b.item.name
end

-- The same things as one row: { item = the first of them, ids = all of them }.
local function rowsOf(items)
  local rows, byKey = {}, {}
  for _, i in ipairs(items) do
    local key = table.concat({ i.name, i.kind, tostring(i.inBag), tostring(i.bad), tostring(i.broken) }, "|")
    local row = byKey[key]
    if row then
      table.insert(row.ids, i.id)
    else
      row = { item = i, ids = { i.id } }
      byKey[key] = row
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, byName)
  return rows
end

-- What he has on him, to show:
--   { wearing = { { slot, label, item = nil | item, ids }, ... }, -- head to feet; label
--                                      -- on a slot's first row only; no item: nothing there
--     supplies = { { item, ids }, ... },   -- food and drink
--     others = { { item, ids }, ... } }    -- the rest of what he carries
function Belongings.sections(things)
  local worn, supplies, others = {}, {}, {}
  for _, i in ipairs(known(things)) do
    if i.worn then
      local slot = Belongings.slotOf(i.location)
      if slot then
        worn[slot] = worn[slot] or {}
        table.insert(worn[slot], i)
      end
    else
      table.insert(isSupply(i) and supplies or others, i)
    end
  end
  local wearing = {}
  for _, s in ipairs(SLOTS) do
    local list = worn[s.key]
    for n, i in ipairs(list or {}) do
      wearing[#wearing + 1] = { slot = s.key, label = n == 1 and s.label or "", item = i, ids = { i.id } }
    end
    if s.main and not list then wearing[#wearing + 1] = { slot = s.key, label = s.label } end
  end
  return { wearing = wearing, supplies = rowsOf(supplies), others = rowsOf(others) }
end

-- What the player may do with a row, the usual one first:
--   takeOff, wear, take, takeAll, eat, drink, toBag, toPockets
-- Nothing for his last top or bottoms: those are only changed for others.
function Belongings.actions(row, things)
  local i, out = row.item, {}
  if not i then return out end
  local function add(action) out[#out + 1] = action end
  if i.worn then
    if staysOn(i, things) then return out end
    add("takeOff")
    add("take")
    return out
  end
  if i.location and not i.broken then add("wear") end
  add("take")
  if #row.ids > 1 then add("takeAll") end
  if isSupply(i) and not i.bad then add(i.kind == "food" and "eat" or "drink") end
  if things.bag then add(i.inBag and "toPockets" or "toBag") end
  return out
end

local SLACK = 0.001 -- the game's weights are floats

local function canCarry(things, more)
  return things.load + more <= things.maxLoad + SLACK
end

-- Where a thing you give him goes: "bag" or "pockets"; nil and why not.
function Belongings.place(things, item)
  local bag = things.bag
  if bag and not item.noBag and item.weight <= bag.free + SLACK and canCarry(things, item.weight * (1 - bag.reduction)) then
    return "bag"
  end
  if canCarry(things, item.weight) then return "pockets" end
  return nil, "tooHeavy"
end

-- Where each of several things goes, one after the other:
-- { { item, where }, ... }, and those he cannot carry.
function Belongings.plan(things, items)
  local bag = things.bag
  local t = { load = things.load, maxLoad = things.maxLoad,
              bag = bag and { free = bag.free, reduction = bag.reduction } or nil }
  local plan, refused = {}, {}
  for _, i in ipairs(items) do
    local where = Belongings.place(t, i)
    if where == "bag" then
      t.bag.free = t.bag.free - i.weight
      t.load = t.load + i.weight * (1 - t.bag.reduction)
    elseif where then
      t.load = t.load + i.weight
    end
    if where then plan[#plan + 1] = { item = i, where = where } else refused[#refused + 1] = i end
  end
  return plan, refused
end

-- May he put it on? true; nil and why not.
function Belongings.mayWear(things, item)
  if not item.location then return nil, "notClothes" end
  if Belongings.isUnderwear(item) then return nil, "notForAChild" end
  if item.broken then return nil, "broken" end
  if not item.his and not canCarry(things, item.wornWeight) then return nil, "tooHeavy" end
  return true
end

-- Names, the same ones counted ("Nails x20"), in order.
local function counted(names)
  local order, count, out = {}, {}, {}
  for _, name in ipairs(names) do
    if not count[name] then order[#order + 1] = name end
    count[name] = (count[name] or 0) + 1
  end
  local max = Belongings.config.listMax
  for n = 1, math.min(#order, max) do
    local name = order[n]
    out[n] = count[name] > 1 and (name .. " x" .. count[name]) or name
  end
  if #order > max then out[#out + 1] = "and " .. (#order - max) .. " more" end
  return out
end
Belongings.counted = counted

-- For the mind: { wearing, food, drink, other = names, bag = name | nil }.
function Belongings.forMind(things)
  local wearing, food, drink, other = {}, {}, {}, {}
  for _, i in ipairs(known(things)) do
    local list = other
    if i.worn then
      list = wearing
    elseif i.kind == "food" then
      list = food
    elseif i.kind == "drink" then
      list = drink
    end
    local isBag = things.bag and things.bag.id == i.id
    if not isBag and not (i.worn and not Belongings.slotOf(i.location)) then
      table.insert(list, i.bad and (i.name .. " (" .. COA.Domain.Pantry.BAD[i.bad] .. ")") or i.name)
    end
  end
  return { wearing = counted(wearing), bag = things.bag and things.bag.name or nil,
           food = counted(food), drink = counted(drink), other = counted(other) }
end

-- News: what you gave him, took, put on him and took off him since the mind
-- last heard. Several changes become one event (an event costs an LLM call),
-- and what you undo is no news.

function Belongings.newNews() return {} end

-- what: "given" | "taken" | "put_on" | "took_off"; item: { id, name }.
function Belongings.note(news, what, item)
  local e
  for _, known in ipairs(news) do if known.id == item.id then e = known end end
  if not e then
    e = { id = item.id, name = item.name, had = what ~= "given", wore = what == "took_off" }
    e.has, e.wears = e.had, e.wore
    news[#news + 1] = e
  end
  if what == "given" then e.has = true end
  if what == "taken" then e.has = false end
  if what == "put_on" then e.wears = true end
  if what == "took_off" then e.wears = false end
end

-- The event's data: { given?, taken?, put_on?, took_off? = names }, or nil
-- when nothing changed after all.
function Belongings.eventOf(news)
  local given, taken, putOn, tookOff = {}, {}, {}, {}
  for _, e in ipairs(news) do
    if e.has and not e.had then table.insert(given, e.name) end
    if e.had and not e.has then table.insert(taken, e.name) end
    if e.wears and not e.wore then table.insert(putOn, e.name) end
    if e.has and e.wore and not e.wears then table.insert(tookOff, e.name) end
  end
  local event, any = {}, false
  local function add(key, names)
    if #names > 0 then event[key], any = counted(names), true end
  end
  add("given", given)
  add("taken", taken)
  add("put_on", putOn)
  add("took_off", tookOff)
  return any and event or nil
end

COA.Domain.Belongings = Belongings
return Belongings
