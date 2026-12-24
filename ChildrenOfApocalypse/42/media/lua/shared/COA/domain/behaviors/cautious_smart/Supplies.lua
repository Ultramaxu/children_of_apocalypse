-- COA/domain/behaviors/cautious_smart/Supplies.lua
-- cautious_smart at home sees to what he needs himself: an activity of his home
-- life (HomeLife), which he goes to by himself, or is told to (Child:wishFor).
--   get_water   what he carries is nearly empty (cfg.refillBelow): to the nearest
--               tap, and fills it; with nothing to fill, thirsty, he drinks there
--   get_food    hungry, with nothing good on him: he looks into the containers of
--               the house (w.house), one after the other, the kitchen's first, until
--               there is something to eat, and takes some
-- By himself it is a wish of his own (c.wish.own): before what the dice say, after
-- a talk, danger, sleep and what he was asked to do. At most every
-- cfg.supplyAgainHours; a house rule against it he keeps, or not, each time.
-- How it went is news: got_supplies { what, outcome = "got" | "none", asked,
-- room?, container?, items? }.
-- c.lookedFor: what he went for in vain, by need ("thirsty", "hungry"): senses/OwnNeeds.
-- c.foodAt: where he found food last, { x, y, z }: he looks there first.

require "COA/domain/Geo"
require "COA/domain/HouseRules"
local Geo = COA.Domain.Geo
local HouseRules = COA.Domain.HouseRules

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Supplies = {}

local FULL = 1

-- Is he short of water? Not known what he carries: no.
local function shortOfWater(c, w)
  local p, cfg = w.child.pantry, c.cfg
  if not p or not p.bottles then return false end
  if #p.bottles == 0 then return #p.drinks == 0 and w.child.thirst >= cfg.drinkAtThirst end
  for _, b in ipairs(p.bottles) do if b.filled > cfg.refillBelow then return false end end
  return true
end

-- How much food he has that is good.
local function foodOf(w)
  local good = {}
  for _, f in ipairs(w.child.pantry and w.child.pantry.foods or {}) do if not f.rotten then good[#good + 1] = f end end
  return #good
end

local function shortOfFood(c, w)
  return w.child.pantry ~= nil and foodOf(w) == 0 and w.child.hunger >= c.cfg.eatAtHunger
end

-- By activity: what it gets him, the need it is for, and whether he is short of it.
local GETS = {
  { name = "get_water", what = "water", need = "thirsty", short = shortOfWater },
  { name = "get_food", what = "food", need = "hungry", short = shortOfFood },
}
local BY_NAME = {}
for _, g in ipairs(GETS) do BY_NAME[g.name] = g end

function Supplies:isSupply(name) return BY_NAME[name] ~= nil end

-- He is short of something, and can see to it: then that is what he wants to do.
function Supplies:seeToNeeds(c, w)
  if c.wish or not w.hours then return end
  for _, g in ipairs(GETS) do
    local last = c.wentFor[g.name]
    if g.short(c, w) and not (last and w.hours - last < c.cfg.supplyAgainHours) then
      c.wish = { name = g.name, own = true }
      local option = self:wishOption(c, w)
      if option then
        c.wentFor[g.name] = w.hours
        if not option.breaking or not self:keeps(c, option.breaking) then return end
      end
      c.wish = nil -- the house has none, or he keeps to the rule
    end
  end
end

-- Done with it: how it went, and more of it (data).
function Supplies:supplied(c, st, got, data)
  local g = BY_NAME[st.name]
  c.lookedFor[g.need] = not got or nil
  c.nextConsume = {} -- he has some now: he need not wait
  data.what, data.outcome, data.asked = g.what, got and "got" or "none", not st.wish.own
  self:news(c, "got_supplies", data)
  return true
end

local function bottlesOf(w) return w.child.pantry and w.child.pantry.bottles or {} end

-- How much water he has, all told: in his bottles, and in him. More of it: he got some.
local function waterOf(w)
  local sum = -w.child.thirst
  for _, b in ipairs(bottlesOf(w)) do sum = sum + b.filled end
  return sum
end

-- Near enough to that tap or container?
local function atIt(c, w, t)
  return t.z == math.floor(w.child.z) and Geo.dist(t.x + 0.5, t.y + 0.5, w.child.x, w.child.y) <= c.cfg.fillReachTiles
end

-- At the tap. True: done.
function Supplies:getWater(c, w, intent, st)
  local tap, f, cfg = st.target, st.filling, c.cfg
  intent.face = { x = tap.tap.x + 0.5, y = tap.tap.y + 0.5 }
  if not f then
    if not atIt(c, w, tap.tap) then return self:supplied(c, st, false, {}) end
    local ids = {}
    for _, b in ipairs(bottlesOf(w)) do
      if b.filled < FULL then ids[#ids + 1] = b.id end
    end
    st.filling = { at = w.now, had = waterOf(w), needless = #ids == 0 and not shortOfWater(c, w) }
    intent.fill = { x = tap.tap.x, y = tap.tap.y, z = tap.tap.z, ids = ids,
                    drink = #ids == 0 or w.child.thirst >= cfg.drinkAtThirst }
    return false
  end
  if w.now - f.at >= cfg.fillGiveUpMs then
    intent.move = { kind = "stop" }
  elseif w.child.walking then -- any action of his, not just walking
    f.idleAt = nil
    return false
  else
    f.idleAt = f.idleAt or w.now
    if w.now - f.idleAt < cfg.fillSettleMs then return false end
  end
  return self:supplied(c, st, f.needless or waterOf(w) > f.had, { room = tap.room })
end

local function isPlace(p, x) return p ~= nil and p.x == x.x and p.y == x.y and p.z == x.z end

-- The containers to look in, as targets. Not what lies on the floor, nor in a room he
-- is to keep out of.
local function placesFor(w)
  local out = {}
  for _, s in ipairs(w.house and w.house.spots or {}) do
    local rule = HouseRules.forbidding(w.houseRules, "get_food", s.room, w.hour)
    if s.what ~= "floor" and not (rule and rule.room) then
      out[#out + 1] = { x = s.spotX, y = s.spotY, z = s.z, room = s.room, spot = s }
    end
  end
  return out
end

-- On to the next container: where he found some last, then the kitchen's, then the
-- rest; the nearest of them. True: there is none left.
function Supplies:nextPlace(c, w, intent, st)
  local f = st.food
  f.at, f.items, f.took = nil, nil, nil
  local function those(keep)
    local some = {}
    for _, t in ipairs(f.places) do if keep(t) then some[#some + 1] = t end end
    return self:nearestTo(w, some)
  end
  local t = those(function(p) return isPlace(c.foodAt, p.spot) end)
    or those(function(p) return string.find(p.room, "kitchen") end)
    or self:nearestTo(w, f.places)
  if not t then return self:supplied(c, st, false, {}) end
  for i, p in ipairs(f.places) do
    if p == t then table.remove(f.places, i) break end
  end
  st.target = t
  if not atIt(c, w, t.spot) then intent.move = self:setOff(st, w) end
  return false
end

-- The food to take of these: its ids, and its names.
local function pick(items, most)
  local ids, names = {}, {}
  for _, item in ipairs(items or {}) do
    if item.food and #ids < most then ids[#ids + 1], names[#names + 1] = item.food, item.name end
  end
  return ids, names
end

-- At a container, or about to go to the first. True: done.
function Supplies:getFood(c, w, intent, st)
  local f = st.food
  if not f then
    st.food, c.wantHouse = {}, true -- w.house, next tick
    return false
  elseif not f.places then
    f.places = placesFor(w)
    return self:nextPlace(c, w, intent, st)
  end
  local spot = st.target.spot
  if f.took then
    if foodOf(w) <= f.took.had then return self:nextPlace(c, w, intent, st) end -- it was gone, or no room for it
    c.foodAt = { x = spot.x, y = spot.y, z = spot.z }
    return self:supplied(c, st, true, { room = spot.room, container = spot.what, items = f.took.names })
  end
  if not atIt(c, w, spot) then return self:nextPlace(c, w, intent, st) end -- he can't get to it
  intent.face = { x = spot.x + 0.5, y = spot.y + 0.5 }
  if not f.at then
    f.at, intent.look = w.now, spot.id
    return false
  end
  if w.looked and w.looked.id == spot.id then f.items = w.looked.items end
  if w.now - f.at < c.cfg.searchLookMs then return false end
  local ids, names = pick(f.items, c.cfg.foodToTake)
  if #ids == 0 then return self:nextPlace(c, w, intent, st) end
  f.took = { had = foodOf(w), names = names }
  intent.take = { id = spot.id, items = ids }
  return false
end

COA.Domain.Behaviors.CautiousSmartParts.Supplies = Supplies
return Supplies
