-- Domain spec: feeling sick (every child). The game says how sick he is (child.sick,
-- 0..4, its own "sick" mood); he puts it in a word, with what he ate before it
-- came on, says so, and again when it gets worse. Health it costs him is not a wound.
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Mood = require "COA/domain/Mood"
local Senses = require "COA/domain/Senses"
local Templates = require "COA/domain/Templates"
local Wakeups = require "COA/domain/Wakeups"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.basic:configFor()
local R = CFG.reactions.feeling_sick
local STEW = { id = 1, name = "Stew" }

local function world(o)
  local w = { now = 0, hours = 100, player = { x = 10.5, y = 0.5, z = 0 }, zombies = {},
              child = { x = 0.5, y = 0.5, z = 0, walking = false, panic = 0, hunger = 0, thirst = 0, pantry = { foods = {}, drinks = {} } } }
  for k, v in pairs(o or {}) do (k == "hours" and w or w.child)[k] = v end
  return w
end

local function child() return Child.new({ template = Templates.basic, random = function() return 0 end }) end

-- One who ate a stew at 100 hours.
local function fed()
  local c = child()
  eq(c:decide(world({ hunger = 1, pantry = { foods = { STEW }, drinks = {} } })).consume.id, STEW.id)
  return c
end

describe("feeling sick: how, and from what", function()
  it("in a word; not sick, or not known: nil", function()
    local c, how = child(), {}
    for level = 1, 4 do how[level] = c:feeling(world({ sick = level })).how end
    eq(how, { "queasy", "sick", "sick", "awful" })
    eq({ c:feeling(world({ sick = 0 })), c:feeling(world()) }, {})
  end)

  it("what he last ate, if that was not long before", function()
    eq(fed():feeling(world({ sick = 1, hours = 100 + CFG.sickFromMealHours })), { how = "queasy", ate = "Stew" })
    eq(fed():feeling(world({ sick = 1, hours = 100.1 + CFG.sickFromMealHours })), { how = "queasy" })
    eq(child():feeling(world({ sick = 1 })), { how = "queasy" }, "nothing yet")
  end)

  it("not blamed on the meal when he is bitten, or among rotting bodies", function()
    eq(fed():feeling(world({ sick = 1, wounds = { { part = "Neck", bitten = true } } })), { how = "queasy" })
    eq(fed():feeling(world({ sick = 1, wounds = { { part = "Neck", bitten = false } } })).ate, "Stew")
    eq(fed():feeling(world({ sick = 1, stench = true })), { how = "queasy" })
  end)

  it("what he eats once he is sick is not what it came from; well again, it starts over", function()
    local c = fed()
    c:feeling(world({ sick = 1 }))
    c:decide(world({ hours = 101, hunger = 1, pantry = { foods = { { id = 2, name = "Apple" } }, drinks = {} } }))
    c:eatNow("eat")
    c:decide(world({ hours = 101, pantry = { foods = { { id = 2, name = "Apple" } }, drinks = {} } }))
    eq(c:feeling(world({ sick = 2, hours = 101 })), { how = "sick", ate = "Stew" })
    c:feeling(world({ sick = 0 }))
    eq(c:feeling(world({ sick = 1, hours = 101 })).ate, "Apple")
  end)

  it("a drink is not a meal", function()
    local c = fed()
    c:decide(world({ thirst = 1, pantry = { foods = {}, drinks = { { id = 3, name = "Water Bottle" } } } }))
    eq(c:feeling(world({ sick = 1 })).ate, "Stew")
  end)
end)

describe("feeling sick: he says so", function()
  local function setup()
    local g = { s = Senses.new(), c = child(), w = world() }
    g.c.cfg.musingEveryHours = math.huge
    Senses.check(g.s, g.w, g.c)
    function g.says(how, hours, ate)
      g.w.child.sickness = how and { how = how, ate = ate } or nil
      g.w.hours = hours or g.w.hours
      g.s.spokeAt = nil
      local r = Senses.check(g.s, g.w, g.c)
      g.w.now = g.w.now + R.quietMs
      r = r or Senses.check(g.s, g.w, g.c)
      return r and r.type == "feeling_sick" and r or nil
    end
    return g
  end

  it("once, with what he ate; again when it gets worse, not when it gets better", function()
    local g = setup()
    local r = g.says("queasy", 100, "Stew")
    eq({ r.data, r.line }, { { how = "queasy", ate = "Stew", tone = "calm" }, "feelingSick_queasy_calm" })
    eq(g.says("queasy"), nil)
    eq(g.says("sick").data.how, "sick")
    eq(g.says("queasy"), nil)
    eq(g.says("sick"), nil, "no worse than it was")
    eq(g.says("awful").data.how, "awful")
  end)

  it("again after needAgainHours, or when it comes back", function()
    local g = setup()
    g.says("sick", 100)
    eq(g.says("sick", 99.9 + CFG.needAgainHours), nil)
    truthy(g.says("sick", 100 + CFG.needAgainHours))
    g.says(nil)
    truthy(g.says("queasy"))
  end)

  it("the hour not known: nothing", function()
    local g = setup()
    g.w.hours = nil
    eq(g.says("sick"), nil)
  end)

  it("he has a line for each, scared too", function()
    for _, how in ipairs({ "queasy", "sick", "awful" }) do
      for _, tone in ipairs({ "calm", "uneasy", "scared" }) do
        truthy(R.chance[tone] > 0 and Templates.basic.LINES["feelingSick_" .. how .. "_" .. tone], how .. tone)
      end
    end
  end)
end)

describe("feeling sick: the health it costs him", function()
  it("is news of its own, not a wound", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ health = 100 }), CFG)
    eq(Wakeups.check(s, world({ health = 100 - CFG.hurtMinDrop, hurt = { { source = "sickness" } } }), CFG), { { type = "sickness_hurts", data = {} } })
    truthy(Templates.basic.LINES[Wakeups.LINES.sickness_hurts])
  end)

  it("does not put him on his guard", function()
    local rules = { damage = true }
    local function alert(source)
      local m = Mood.new()
      Mood.update(m, world(), rules, CFG)
      Mood.update(m, world({ hurt = { { source = source } } }), rules, CFG)
      return m.alert
    end
    eq({ alert("sickness"), alert("other") }, { Mood.new().alert, Mood.DAMAGE_OTHER })
  end)
end)

describe("ChildService: feeling sick", function()
  it("he knows it in the same tick, and so does the mind", function()
    local w = world({ sick = 2, health = 100 })
    local function nothing() end
    local sent = {}
    local s = ChildService.new({ world = { snapshot = function() return w end },
      body = { exists = function() return true end, apply = nothing, say = nothing },
      events = { emit = function(_, type, data) sent[type] = data end },
      store = setmetatable({}, { __index = function() return nothing end }),
      mind = { online = function() return true end } }, { template = Templates.basic, random = function() return 0 end })
    eq(s:sickness(), nil)
    s:tick()
    eq(s:sickness(), { how = "sick" })
    w.now = R.quietMs
    s:tick()
    eq(sent.feeling_sick, { how = "sick", tone = "calm" })
    w.child.sick = 0
    s:tick()
    eq(s:sickness(), nil)
  end)
end)
