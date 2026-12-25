-- Template spec: cautious_smart at home gets himself something to eat (Supplies).
-- Hungry with nothing good on him, he looks into the house's containers, one
-- after the other, and takes some. Asked to (get_food), the same. How it went is
-- news: got_supplies.
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 30, y2 = 20 } }
local DRAWER = { id = "drawer", x = 8, y = 5, z = 0, spotX = 7, spotY = 5, what = "Drawer", room = "bedroom" }
local FRIDGE = { id = "fridge", x = 15, y = 5, z = 0, spotX = 14, spotY = 5, what = "Fridge", room = "kitchen" }
local SHELF = { id = "shelf", x = 20, y = 5, z = 0, spotX = 19, spotY = 5, what = "Shelf", room = "kitchen" }
local FLOOR = { id = "floor", x = 14, y = 6, z = 0, spotX = 13, spotY = 6, what = "floor", room = "kitchen" }

local function food(name, id) return { name = name, type = name, category = "Food", food = id } end
local HAMMER = { name = "Hammer", type = "Hammer", category = "Tool" }

-- g.tick(change): the next tick of his world, changed for good. Fields of the
-- child's go to him. As the service does, the house's containers come with the
-- tick after he wants them, and what is in one (g.inside) after he opens it.
local OF_CHILD = { x = true, y = true, walking = true, panic = true, hunger = true, pantry = true }
local function setup(o)
  o = o or {}
  local g = { inside = o.inside or {}, looked = {} }
  g.w = { now = 0, hour = 12, hours = 100, player = { x = 200.5, y = 200.5, z = 0, sneaking = false },
          child = { x = 5.5, y = 5.5, z = 0, walking = false, dead = false, panic = 0, thirst = 0, hunger = o.hunger or CFG.eatAtHunger,
                    room = "livingroom", path = {}, pantry = o.pantry or { foods = {}, drinks = {}, bottles = { { id = 1, name = "Bottle", filled = 1 } } } },
          zombies = {}, places = Places.withHome(Places.empty(), HOME), houseRules = o.rules,
          home = { rooms = {}, windows = {}, tvs = {}, seats = {}, beds = {} } }
  g.c = Child.new({ template = Templates.cautious_smart, random = o.random or function() return 0 end,
                    config = { cryChance = { low = 0, mid = 0, high = 0 }, homeActivities = { { name = "read", weight = 1 } } } })
  g.c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  if o.asked then g.c:wishFor({ name = "get_food" }) end
  local opened
  function g.tick(change)
    for k, v in pairs(change or {}) do (OF_CHILD[k] and g.w.child or g.w)[k] = v end
    g.w.house = g.c:wantsHouse() and o.spots ~= false and { spots = o.spots or { DRAWER, SHELF, FRIDGE, FLOOR } } or nil
    g.w.looked = opened and { id = opened, items = g.inside[opened] or {} } or nil
    local i = g.c:decide(g.w)
    opened = i.look
    if opened then g.looked[#g.looked + 1] = opened end
    return i
  end
  -- He wants to know what containers there are, then sets off.
  function g.start()
    g.tick()
    return g.tick()
  end
  function g.there(spot)
    g.tick({ walking = true })
    return g.tick({ walking = false, x = spot.spotX + 0.5, y = spot.spotY + 0.5 })
  end
  -- He is done looking in it.
  function g.seen()
    g.tick()
    return g.tick({ now = g.w.now + CFG.searchLookMs })
  end
  -- What he took is on him.
  function g.has(...)
    local foods = {}
    for i, name in ipairs({ ... }) do foods[i] = { id = i, name = name } end
    return g.tick({ pantry = { foods = foods, drinks = {}, bottles = {} } })
  end
  function g.news(type)
    local out = {}
    for _, n in ipairs(g.c:takeNews()) do if n.type == (type or "got_supplies") then out[#out + 1] = n.data end end
    return out
  end
  return g
end

local function to(spot) return { kind = "goto", x = spot.spotX, y = spot.spotY, z = spot.z } end

describe("food at home: when he goes", function()
  it("hungry, with nothing on him that is good", function()
    local function doing(o)
      local g = setup(o)
      g.tick()
      return g.c.homeActivity
    end
    local function has(...) return { foods = { ... }, drinks = {} } end
    eq({ doing(), doing({ hunger = CFG.eatAtHunger - 0.01 }) }, { "get_food", "read" })
    eq({ doing({ pantry = has({ id = 1, name = "Apple" }) }), doing({ pantry = has({ id = 1, name = "Steak", bad = "raw" }) }) }, { "read", "get_food" })
  end)

  it("not told what he carries: no", function()
    local g = setup()
    g.w.child.pantry = nil
    g.tick()
    eq(g.c.homeActivity, "read")
  end)

  it("in vain, not again before supplyAgainHours", function()
    local g = setup({ spots = {} })
    g.start()
    g.tick()
    eq(g.c.homeActivity, "read")
    g.tick({ hours = 100 + CFG.supplyAgainHours })
    eq(g.c.homeActivity, "get_food")
  end)

  it("he asks for the containers once", function()
    local g = setup()
    eq(g.c:wantsHouse(), false)
    g.tick()
    eq(g.c:wantsHouse(), true)
    g.tick()
    eq(g.c:wantsHouse(), false)
    g.c:lookFor({ what = "a hammer", words = { "hammer" } })
    eq(g.c:wantsHouse(), true, "looking for something, too")
  end)
end)

describe("food at home: where he looks", function()
  it("the kitchen first, the nearest there; then the rest of the house; not what lies on the floor", function()
    local g = setup()
    eq(g.start().move, to(FRIDGE))
    g.there(FRIDGE)
    eq(g.seen().move, to(SHELF))
    g.there(SHELF)
    eq(g.seen().move, to(DRAWER))
    g.there(DRAWER)
    g.seen()
    eq(g.looked, { "fridge", "shelf", "drawer" })
    eq(g.news(), { { what = "food", outcome = "none", asked = false } })
    eq(g.c.lookedFor, { hungry = true })
  end)

  it("first where he found some the last time", function()
    local g = setup({ inside = { drawer = { food("Crisps", 1) } } })
    g.start()
    g.there(FRIDGE)
    g.seen()
    g.there(SHELF)
    g.seen()
    g.there(DRAWER)
    g.seen()
    g.has("Crisps")
    g.tick({ hours = 100 + CFG.supplyAgainHours, pantry = { foods = {}, drinks = {} } })
    g.w.child.x = 25.5
    eq(g.tick().move, to(DRAWER))
  end)

  it("there, he opens it, and looks for a while, facing it", function()
    local g = setup()
    g.start()
    local i = g.there(FRIDGE)
    eq({ i.look, i.face, i.posture }, { "fridge", { x = 15.5, y = 5.5 }, "stand" })
    i = g.tick({ now = CFG.searchLookMs - 1 })
    eq({ i.look, i.move, i.face }, { nil, nil, { x = 15.5, y = 5.5 } })
  end)

  it("beside the next one already: he opens it without a walk", function()
    local cupboard = { id = "cupboard", x = 14, y = 4, z = 0, spotX = 14, spotY = 5, what = "Cupboard", room = "kitchen" }
    local g = setup({ spots = { FRIDGE, cupboard } })
    g.w.child.x = 14.5
    eq(g.start().move, nil)
    g.tick()
    eq(g.looked, { "fridge" })
    g.seen()
    eq(g.tick().move, nil)
    eq(g.looked, { "fridge", "cupboard" })
  end)

  it("one he can't get to, he skips", function()
    local g = setup({ spots = { FRIDGE, SHELF } })
    g.start()
    g.tick({ walking = true })
    eq(g.tick({ walking = false }).move, to(SHELF), "stopped short")
    eq(g.looked, {})
    eq(g.tick({ now = CFG.gotoGiveUpMs - 1 }).move, nil)
    g.tick({ now = CFG.gotoGiveUpMs })
    eq(g.news()[1].outcome, "none", "never set off")
  end)

  it("in no building: none", function()
    local g = setup({ spots = false })
    g.start()
    eq(g.news()[1].outcome, "none")
  end)
end)

describe("food at home: what he takes", function()
  it("what is good to eat, not more than foodToTake; it is on him: got", function()
    local all, ids, names = { HAMMER, food("Raw Meat") }, {}, {}
    for n = 1, CFG.foodToTake + 1 do all[#all + 1] = food("Apple " .. n, n) end
    for n = 1, CFG.foodToTake do ids[n], names[n] = n, "Apple " .. n end
    local g = setup({ inside = { fridge = all } })
    g.start()
    g.there(FRIDGE)
    eq(g.seen().take, { id = "fridge", items = ids })
    eq(#g.news(), 0, "not before he has it")
    g.has("Apple 1")
    eq(g.news(), { { what = "food", outcome = "got", asked = false, room = "kitchen", container = "Fridge", items = names } })
    eq(g.c.lookedFor, {})
    g.tick()
    eq(g.c.homeActivity, "read")
  end)

  it("then he eats at once, whenever he last did", function()
    local g = setup({ inside = { fridge = { food("Apple", 1) } } })
    g.c.nextConsume = { eat = math.huge }
    g.start()
    g.there(FRIDGE)
    g.seen()
    eq(g.has("Apple").consume.kind, "eat")
  end)

  it("he could not take it (gone, or no room for it): on to the next", function()
    local g = setup({ inside = { fridge = { food("Apple", 1) } }, spots = { FRIDGE, SHELF } })
    g.start()
    g.there(FRIDGE)
    g.seen()
    eq(g.tick().move, to(SHELF))
  end)

  it("told to: he does, hungry or not, and says it was asked of him", function()
    local function told()
      local g = setup({ asked = true, hunger = 0, inside = { fridge = { food("Apple", 1) } }, pantry = { foods = { { id = 9, name = "Pear" } }, drinks = {} } })
      g.start()
      g.there(FRIDGE)
      g.seen()
      return g
    end
    local g = told()
    g.has("Pear", "Apple")
    local n = g.news()[1]
    eq({ n.outcome, n.asked }, { "got", true })
    eq(told().has("Pear").move, to(SHELF), "the pear he had before is not what he took")
  end)
end)

describe("food at home: interrupted", function()
  it("a talk: after it he goes back to the one he was at, and opens it again", function()
    local g = setup({ inside = { fridge = { food("Apple", 1) } } })
    g.start()
    g.there(FRIDGE)
    g.w.player.x, g.w.player.y = 10.5, 5.5
    g.c:talkedTo(0)
    g.tick()
    eq(g.c.homeActivity, "talk")
    g.tick({ x = 11.5 })
    eq(g.tick({ now = CFG.talkHoldMs }).move, to(FRIDGE))
    g.there(FRIDGE)
    eq({ g.looked, g.seen().take.id }, { { "fridge", "fridge" }, "fridge" })
  end)
end)

describe("food at home: house rules", function()
  it("one that forbids it, kept: he does not go; broken, it is his secret", function()
    local rules = HouseRules.with(nil, { kind = "forbid", text = "ask before you eat", activity = "get_food" })
    local g = setup({ rules = rules })
    g.tick()
    eq(g.c.homeActivity, "read")
    g = setup({ rules = rules, random = function() return 0.99 end, inside = { fridge = { food("Apple", 1) } } })
    g.start()
    g.there(FRIDGE)
    g.seen()
    g.has("Apple")
    eq(g.news("rule_secret")[1].activity, "get_food")
  end)

  it("he looks in no room he is to keep out of", function()
    local rules = HouseRules.with(nil, { kind = "forbid", text = "keep out of the kitchen", room = "kitchen" })
    eq(setup({ rules = rules }).start().move, to(DRAWER))
  end)
end)

describe("food at home: for the mind", function()
  it("something he can do there; he does not say he is hungry meanwhile", function()
    local g = setup()
    local listed = {}
    for _, name in ipairs(g.c:homeChoices(g.w).activities) do listed[name] = true end
    truthy(listed.get_food)
    g.tick()
    eq(g.c:getting(), "get_food")
  end)
end)

describe("ChildService: getting food", function()
  it("gives him the containers when he wants them, and has the house hand him what he takes", function()
    local w = setup({ inside = {} }).w
    local layout, asked, took = w.home, 0, nil
    w.places = nil
    local function nothing() end
    local s = ChildService.new({ world = { snapshot = function() w.house = nil; return w end, homeLayout = function() return layout end },
      body = { exists = function() return true end, apply = nothing, say = nothing },
      house = { spots = function() asked = asked + 1; return { FRIDGE } end, lookIn = function() return { food("Apple", 4) } end,
                take = function(_, id, items) took = { id, items } end },
      store = setmetatable({ loadPlaces = function() return Places.withHome(Places.empty(), HOME) end }, { __index = function() return nothing end }),
      mind = { online = function() return true end } }, { template = Templates.cautious_smart, random = function() return 0 end })
    s.child:order({ kind = "stay", x = 5, y = 5, z = 0 })
    w.child.x = 14.5
    for _ = 1, 4 do
      s:tick()
      w.now = w.now + CFG.searchLookMs
    end
    eq({ asked, took }, { 1, { "fridge", { 4 } } })
  end)
end)
