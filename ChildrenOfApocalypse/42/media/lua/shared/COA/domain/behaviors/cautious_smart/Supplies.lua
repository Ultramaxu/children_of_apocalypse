-- COA/domain/behaviors/cautious_smart/Supplies.lua
-- cautious_smart at home sees to what he needs himself: an activity of his home
-- life (HomeLife), which he goes to by himself, or is told to (Child:wishFor).
--   get_water   what he carries is nearly empty (cfg.refillBelow): to the nearest
--               tap, and fills it; with nothing to fill, thirsty, he drinks there
-- By himself it is a wish of his own (c.wish.own): before what the dice say, after
-- a talk, danger, sleep and what he was asked to do. At most every
-- cfg.supplyAgainHours; a house rule against it he keeps, or not, each time.
-- How it went is news: got_supplies { what, outcome = "got" | "none", room?, asked }.
-- c.lookedFor: what he went for in vain, by need ("thirsty"): senses/OwnNeeds.

require "COA/domain/Geo"
local Geo = COA.Domain.Geo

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

-- By activity: what it gets him, the need it is for, and whether he is short of it.
local GETS = {
  { name = "get_water", what = "water", need = "thirsty", short = shortOfWater },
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

-- Done with it: how it went.
function Supplies:supplied(c, st, got, room)
  local g = BY_NAME[st.name]
  c.lookedFor[g.need] = not got or nil
  c.nextConsume = {} -- he has some now: he need not wait
  self:news(c, "got_supplies", { what = g.what, outcome = got and "got" or "none", room = room, asked = not st.wish.own })
  return true
end

local function bottlesOf(w) return w.child.pantry and w.child.pantry.bottles or {} end

-- How much water he has, all told: in his bottles, and in him. More of it: he got some.
local function waterOf(w)
  local sum = -w.child.thirst
  for _, b in ipairs(bottlesOf(w)) do sum = sum + b.filled end
  return sum
end

local function atTap(c, w, t)
  return t.z == math.floor(w.child.z) and Geo.dist(t.x + 0.5, t.y + 0.5, w.child.x, w.child.y) <= c.cfg.fillReachTiles
end

-- At the tap. True: done.
function Supplies:getWater(c, w, intent, st)
  local tap, f, cfg = st.target, st.filling, c.cfg
  intent.face = { x = tap.tap.x + 0.5, y = tap.tap.y + 0.5 }
  if not f then
    if not atTap(c, w, tap.tap) then return self:supplied(c, st, false) end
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
  return self:supplied(c, st, f.needless or waterOf(w) > f.had, tap.room)
end

COA.Domain.Behaviors.CautiousSmartParts.Supplies = Supplies
return Supplies
