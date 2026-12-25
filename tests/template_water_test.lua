-- Template spec: cautious_smart at home sees to his water (Supplies). With what
-- he carries nearly empty he goes to the nearest tap and fills it; with nothing to
-- fill, thirsty, he drinks there. Asked to (get_water), the same. A house rule
-- may forbid it. How it went is news: got_supplies.
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Senses = require "COA/domain/Senses"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local SINK = { x = 9, y = 5, z = 0, spotX = 8, spotY = 5, room = "kitchen" }
local BATH = { x = 18, y = 18, z = 0, spotX = 17, spotY = 18, room = "bathroom" }
local LOW = CFG.refillBelow

local function bottle(id, filled) return { id = id, name = "Water Bottle", filled = filled } end

-- g.tick(change): the next tick of his world, changed for good. Fields of the
-- child's go to him.
local OF_CHILD = { x = true, y = true, walking = true, panic = true, thirst = true, pantry = true }
local function setup(o)
  o = o or {}
  local g = { w = { now = 0, hour = 12, hours = 100, player = { x = 200.5, y = 200.5, z = 0, sneaking = false },
                    child = { x = 5.5, y = 5.5, z = 0, walking = false, dead = false, panic = 0, thirst = 0, hunger = 0, room = "livingroom", path = {},
                              pantry = { foods = {}, drinks = {}, bottles = o.bottles or { bottle(1, LOW) } } },
                    zombies = {}, places = Places.withHome(Places.empty(), HOME), houseRules = o.rules,
                    home = { rooms = {}, windows = {}, tvs = {}, seats = {}, beds = {}, water = o.water or { BATH, SINK } } } }
  g.c = Child.new({ template = Templates.cautious_smart, random = o.random or function() return 0 end,
                    config = { cryChance = { low = 0, mid = 0, high = 0 }, homeActivities = { { name = "read", weight = 1 } } } })
  g.c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  function g.tick(change)
    for k, v in pairs(change or {}) do (OF_CHILD[k] and g.w.child or g.w)[k] = v end
    return g.c:decide(g.w)
  end
  -- He walks to where he was sent, and is there.
  function g.there(spot)
    g.tick({ walking = true })
    return g.tick({ walking = false, x = spot.spotX + 0.5, y = spot.spotY + 0.5 })
  end
  -- He is done at the tap, and has that much.
  function g.done(change)
    g.tick({ walking = true })
    g.tick(change)
    g.tick({ walking = false })
    return g.tick({ now = g.w.now + CFG.fillSettleMs })
  end
  function g.news(type)
    local out = {}
    for _, n in ipairs(g.c:takeNews()) do if n.type == type then out[#out + 1] = n.data end end
    return out
  end
  return g
end

local TO_SINK = { kind = "goto", x = 8, y = 5, z = 0 }
local function pantry(...) return { foods = {}, drinks = { { id = 1, name = "Water Bottle" } }, bottles = { ... } } end

describe("water at home: when he goes", function()
  it("what he carries is nearly empty: to the nearest tap", function()
    local g = setup()
    eq(g.tick().move, TO_SINK)
    eq(g.c.homeActivity, "get_water")
  end)

  it("not with enough in one of them", function()
    local g = setup({ bottles = { bottle(1, 0), bottle(2, LOW + 0.01) } })
    g.tick()
    eq(g.c.homeActivity, "read")
  end)

  it("nothing to fill: only when thirsty, with nothing to drink", function()
    local function doing(change)
      local g = setup({ bottles = {} })
      g.tick(change)
      return g.c.homeActivity
    end
    local puddle = { foods = {}, drinks = { { id = 5, name = "Water Bottle", bad = "tainted" } }, bottles = {} }
    eq(doing({ thirst = CFG.drinkAtThirst, pantry = puddle }), "get_water", "what he has is no good")
    local juice = { foods = {}, drinks = { { id = 5, name = "Juice" } }, bottles = {} }
    eq({ doing({ thirst = CFG.drinkAtThirst }), doing({ thirst = CFG.drinkAtThirst - 0.01 }),
         doing({ thirst = CFG.drinkAtThirst, pantry = juice }) }, { "get_water", "read", "read" })
  end)

  it("not without a tap, nor when his things or the hour are not known", function()
    local function doing(o, change)
      local g = setup(o)
      change(g.w)
      g.tick()
      return g.c.homeActivity
    end
    local function nothing() end
    eq({ doing({ water = {} }, nothing), doing({}, function(w) w.home.water = nil end), doing({}, function(w) w.child.pantry = nil end),
         doing({}, function(w) w.child.pantry.bottles = nil end), doing({}, function(w) w.hours = nil end) },
       { "read", "read", "read", "read", "read" })
  end)

  it("he drops what the dice chose, not what he was asked to do", function()
    local g = setup({ bottles = { bottle(1, 1) } })
    g.tick()
    eq(g.tick({ pantry = pantry(bottle(1, 0)) }).move, TO_SINK)
    g = setup({ bottles = { bottle(1, 1) } })
    g.c:wishFor({ name = "read" })
    g.tick()
    g.tick({ pantry = pantry(bottle(1, 0)) })
    eq(g.c.homeActivity, "read")
  end)

  it("not at night: it waits until morning", function()
    local g = setup()
    g.tick({ hour = CFG.bedtimeHour + 1 })
    eq(g.c.homeActivity, "sleep")
  end)

  it("in vain, not again before supplyAgainHours", function()
    local g = setup()
    g.tick()
    g.there(SINK)
    g.done()
    g.tick()
    eq(g.c.homeActivity, "read")
    g.tick({ hours = 100 + CFG.supplyAgainHours - 0.1 })
    eq(g.c.homeActivity, "read")
    g.tick({ hours = 100 + CFG.supplyAgainHours })
    eq(g.c.homeActivity, "get_water")
  end)
end)

describe("water at home: at the tap", function()
  it("he fills all that is not full, and drinks when thirsty, once, facing it", function()
    local g = setup({ bottles = { bottle(1, 0), bottle(2, 0.2) } })
    g.tick()
    local i = g.there(SINK)
    eq({ i.fill, i.face, i.posture }, { { x = 9, y = 5, z = 0, ids = { 1, 2 }, drink = false }, { x = 9.5, y = 5.5 }, "stand" })
    eq(g.tick({ walking = true }).fill, nil)
    g = setup({ bottles = { bottle(1, 0) } })
    g.tick({ thirst = CFG.drinkAtThirst })
    eq(g.there(SINK).fill.drink, true)
    g = setup()
    g.tick()
    eq(g.there(SINK).fill.drink, false, "one to fill, not thirsty")
  end)

  it("asked to, with one that is full: he leaves that one", function()
    local g = setup({ bottles = { bottle(1, 1), bottle(2, 0.99) } })
    g.c:wishFor({ name = "get_water" })
    g.tick()
    eq(g.there(SINK).fill.ids, { 2 })
  end)

  it("he could not get to it: he fills nothing from afar", function()
    for _, at in ipairs({ { x = 9.5 - CFG.fillReachTiles - 0.1, y = 5.5 }, { x = 8.5, y = 5.5, z = 1 } }) do
      local g = setup()
      g.tick()
      g.tick({ walking = true })
      g.w.child.z = at.z or 0
      eq(g.tick({ walking = false, x = at.x, y = at.y }).fill, nil)
      eq(g.news("got_supplies")[1].outcome, "none")
    end
    local g = setup()
    g.tick()
    g.tick({ walking = true })
    eq(g.tick({ walking = false, x = 9.5 - CFG.fillReachTiles }).fill.ids, { 1 }, "just within reach")
  end)

  it("he stays until his hands have stopped for a while", function()
    local g = setup()
    g.tick()
    g.there(SINK)
    g.tick({ walking = true, now = 5000 })
    g.tick({ walking = false, now = 6000, pantry = pantry(bottle(1, 1)) })
    g.tick({ now = 6000 + CFG.fillSettleMs - 1 })
    eq(#g.news("got_supplies"), 0)
    g.tick({ now = 6000 + CFG.fillSettleMs })
    eq(#g.news("got_supplies"), 1)
    g.tick()
    eq({ g.c.homeActivity, g.c.wish }, { "read", nil })
  end)

  it("his hands never stop: he gives up", function()
    local g = setup()
    g.tick({ now = 7000 })
    g.there(SINK)
    eq(g.tick({ walking = true, now = 7000 + CFG.fillGiveUpMs - 1 }).move, nil)
    eq(g.tick({ now = 7000 + CFG.fillGiveUpMs }).move, { kind = "stop" })
    g.tick({ walking = false })
    eq(g.c.homeActivity, "read")
  end)

  it("called away by a talk, he comes back and does it over", function()
    local g = setup()
    g.tick()
    g.there(SINK)
    g.w.player.x, g.w.player.y = 6.5, 6.5
    g.c:talkedTo(0)
    g.tick()
    eq(g.c.homeActivity, "talk")
    g.tick({ now = CFG.talkHoldMs, x = 6.5, y = 5.5 })
    eq(g.there(SINK).fill.ids, { 1 })
  end)

  it("then he drinks at once, thirsty, whenever he last tried to", function()
    local g = setup()
    g.tick({ thirst = CFG.drinkAtThirst })
    g.there(SINK)
    eq(g.done({ pantry = pantry(bottle(1, 1)) }).consume, { kind = "drink", id = 1, portion = CFG.drinkPortion })
  end)
end)

describe("water at home: how it went", function()
  local function went(o, change)
    local g = setup(o)
    if o.asked then g.c:wishFor({ name = "get_water" }) end
    g.tick(o.first)
    g.there(SINK)
    g.done(change)
    return g.news("got_supplies")[1]
  end

  it("he has water now, or not; asked, or of his own accord", function()
    local full = { pantry = pantry(bottle(1, 1)) }
    eq(went({}, full), { what = "water", outcome = "got", room = "kitchen", asked = false })
    eq(went({ asked = true }, full), { what = "water", outcome = "got", room = "kitchen", asked = true })
    eq(went({}, {}).outcome, "none")
    eq(went({}, { pantry = pantry(bottle(1, LOW + 0.01)) }).outcome, "got", "some is better than none")
    eq(went({ asked = true, bottles = { bottle(1, 0.5) } }, {}).outcome, "none", "the tap ran dry, whatever he had")
    eq(went({ asked = true, bottles = { bottle(1, 1) } }, {}).outcome, "got", "all full already")
    eq(went({ bottles = {}, first = { thirst = CFG.drinkAtThirst } }, { thirst = 0 }).outcome, "got", "he drank")
    eq(went({ bottles = {}, first = { thirst = CFG.drinkAtThirst } }, {}).outcome, "none")
  end)
end)

describe("water at home: house rules", function()
  local RULES = HouseRules.with(nil, { kind = "forbid", text = "ask before you use the water", activity = "get_water" })

  it("one that forbids it, kept: he does not go; he thinks again after supplyAgainHours", function()
    local rolls = 0
    local g = setup({ rules = RULES, random = function() rolls = rolls + 1; return 0 end })
    g.tick()
    eq(g.c.homeActivity, "read")
    local before = rolls
    g.tick()
    eq(rolls, before, "not every tick")
  end)

  it("broken: he goes, and it is his secret, or he is caught", function()
    local function broken(px)
      local g = setup({ rules = RULES, random = function() return 0.99 end })
      g.tick()
      eq(g.c.homeActivity, "get_water")
      g.w.player.x, g.w.player.y = px, 5.5
      g.there(SINK)
      g.done({ pantry = pantry(bottle(1, 1)) })
      local types = {}
      for _, n in ipairs(g.c:takeNews()) do types[n.type] = n.data.activity or true end
      return types
    end
    eq(broken(200.5), { got_supplies = true, rule_secret = "get_water" })
    eq(broken(9.5), { got_supplies = true, broke_rule = "get_water" })
  end)

  it("a room he is to keep out of: another tap, if there is one", function()
    local rules = HouseRules.with(nil, { kind = "forbid", text = "keep out of the kitchen", room = "kitchen" })
    eq(setup({ rules = rules }).tick().move.x, BATH.spotX)
    local g = setup({ rules = rules, water = { SINK } })
    g.tick()
    eq(g.c.homeActivity, "read", "the only one is in there: he keeps out")
    eq(setup({ rules = rules, water = { SINK }, random = function() return 0.99 end }).tick().move, TO_SINK, "or does not")
  end)
end)

describe("water at home: for the mind", function()
  it("something he can do there, when there is a tap", function()
    local g = setup()
    eq(g.c:homeChoices(g.w).activities, { "get_food", "get_water", "read", "roam", "sit", "sleep" })
    g.w.home.water = {}
    eq(g.c:homeChoices(g.w).activities, { "get_food", "read", "roam", "sit", "sleep" })
  end)

  it("while he sees to it, he does not say he is thirsty; found none, he says that he looked", function()
    local function noticed(child)
      local s, c = Senses.new(), Child.new({ random = function() return 0 end })
      local function at(now)
        local ch = { x = 0, y = 0, z = 0, panic = 0, thirst = child.hunger and 0 or 1, hunger = 0, pantry = { foods = {}, drinks = {} } }
        for k, v in pairs(child) do ch[k] = v end
        return Senses.check(s, { now = now, hours = 1, player = { x = 50, y = 0, z = 0 }, zombies = {}, child = ch }, c)
      end
      at(0)
      local r = at(CFG.reactions.own_needs.quietMs)
      return r and r.data
    end
    eq(noticed({ getting = "get_water" }), nil)
    eq(noticed({ hunger = 1, getting = "get_food" }), nil)
    eq(noticed({ hunger = 1, getting = "get_water" }), { need = "hungry", tone = "calm" })
    eq(noticed({ getting = "read" }), { need = "thirsty", tone = "calm" })
    eq(noticed({ lookedFor = { thirsty = true } }), { need = "thirsty", tone = "calm", looked = true })
  end)

  it("he said it already: going to look in between does not make him say it again", function()
    local s, c = Senses.new(), Child.new({ random = function() return 0 end })
    local ch = { x = 0, y = 0, z = 0, panic = 0, thirst = 1, hunger = 0, pantry = { foods = {}, drinks = {} } }
    local now = 0
    local function says(hours, getting)
      ch.getting = getting
      local r
      for _ = 1, 2 do
        r = Senses.check(s, { now = now, hours = hours, player = { x = 50, y = 0, z = 0 }, zombies = {}, child = ch }, c) or r
        now = now + CFG.reactions.own_needs.cooldownMs
      end
      return r ~= nil
    end
    local h = CFG.needAgainHours
    eq({ says(1), says(2, "get_water"), says(3), says(1 + h, "get_water"), says(1 + h) }, { true, false, false, false, true })
  end)

  it("his child knows both", function()
    local g = setup()
    eq({ g.c:getting(), g.c.lookedFor }, { nil, {} })
    local basic = Child.new({ template = Templates.basic })
    basic:wishFor({ name = "get_water" })
    eq(basic:getting(), nil, "a basic child sees to nothing")
    g.tick()
    eq(g.c:getting(), "get_water")
    g.there(SINK)
    g.done()
    eq({ g.c:getting(), g.c.lookedFor }, { nil, { thirsty = true } })
    g.tick({ hours = 100 + CFG.supplyAgainHours })
    g.there(SINK)
    g.done({ pantry = pantry(bottle(1, 1)) })
    eq(g.c.lookedFor, {})
  end)
end)

describe("ChildService: got_supplies", function()
  local WHEN = CFG.reactions.got_supplies

  local function service(online)
    local g = { sent = {}, said = {} }
    g.s = ChildService.new({ world = {}, body = { exists = function() return true end, say = function(_, t) g.said[#g.said + 1] = t end }, store = {},
      events = { emit = function(_, type, data) g.sent[#g.sent + 1] = { type, data } end },
      mind = { online = function() return online end } }, { template = Templates.cautious_smart, random = function() return 0 end })
    function g.news(data)
      local snap = setup().w
      snap.child.pantry = nil
      g.s.child.news = { { type = "got_supplies", data = data } }
      g.s:passNews(snap)
      local direct = #g.sent
      g.s:checkSenses(snap)
      snap.now = snap.now + WHEN.quietMs
      g.s:checkSenses(snap)
      return direct
    end
    return g
  end

  it("asked to: the mind hears at once how it went", function()
    local g = service(true)
    eq(g.news({ what = "water", outcome = "none", room = "kitchen", asked = true }), 1)
    eq(g.sent, { { "got_supplies", { what = "water", outcome = "none", room = "kitchen" } } })
  end)

  it("of his own accord: small talk, and only if he got some", function()
    local g = service(true)
    eq(g.news({ what = "water", outcome = "got", room = "kitchen", asked = false }), 0)
    eq(g.sent, { { "got_supplies", { what = "water", outcome = "got", room = "kitchen", tone = "calm", minor = true } } })
    g = service(true)
    g.news({ what = "water", outcome = "none", asked = false })
    eq(g.sent, {})
  end)

  it("with no mind: a line of his own; he has one for each", function()
    local g = service(false)
    g.news({ what = "water", outcome = "got", asked = false })
    eq(g.said, { Templates.basic.LINES.gotSupplies_got_calm[1] })
    for _, key in ipairs({ "got", "none", "got_calm", "got_uneasy" }) do truthy(Templates.basic.LINES["gotSupplies_" .. key], key) end
  end)

  it("what he is getting is in his snapshot", function()
    local intent
    local w = setup().w
    w.places, w.child.pantry.bottles = nil, { bottle(1, 0) }
    local layout = w.home
    local function nothing() end
    local s = ChildService.new({ world = { snapshot = function() return w end, homeLayout = function() return layout end },
      body = { exists = function() return true end, apply = function(_, i) intent = i end, say = nothing },
      store = setmetatable({ loadPlaces = function() return Places.withHome(Places.empty(), HOME) end }, { __index = function() return nothing end }),
      mind = { online = function() return true end } }, { template = Templates.cautious_smart, random = function() return 0 end })
    s.child:order({ kind = "stay", x = 5, y = 5, z = 0 })
    s:tick()
    eq({ intent.move, w.child.getting }, { TO_SINK, nil })
    s:tick()
    eq({ w.child.getting, w.child.lookedFor }, { "get_water", {} })
  end)
end)
