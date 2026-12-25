-- Template spec: cautious_smart cries now and then when hope is not high, once nothing
-- is wrong; and what comforting (the player's hug, a pat, wiping the tears) does
-- (COA/domain/behaviors/cautious_smart/Crying, COA/domain/Hope).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Hope = require "COA/domain/Hope"
local Mood = require "COA/domain/Mood"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local LOW, MID, HIGH = CFG.lowHope - 10, CFG.lowHope + 10, CFG.highHope + 10
local ZOMBIE = { id = "z", x = 0.5, y = CFG.fleeDistance + 2.5, z = 0, seen = true } -- seen, not yet to flee from

local function world(o)
  o = o or {}
  return { now = o.now or 0, hours = o.hours or 30, hour = o.hour or 12, zombies = o.zombies or {},
           player = { x = o.px or 1.5, y = 0.5, z = o.pz or 0, seen = true, wounds = {} },
           child = { x = 0.5, y = 0.5, z = 0, panic = o.panic or 0, walking = o.walking or false, hurt = {}, path = {},
                     asleep = o.asleep, cared = o.cared },
           places = o.places or Places.empty(), home = o.home }
end

-- g.w: the world, to change; g.tick(ms, hours): on by that much, what he does then.
local function setup(o)
  o = o or {}
  local g = { roll = o.roll or 0, w = world(o) }
  g.c = Child.new({ template = o.template or Templates.cautious_smart, mood = { hope = o.hope or LOW }, config = o.config,
                    random = function() return g.roll end })
  g.c:order(o.orders or { kind = "follow" })
  function g.tick(ms, hours)
    g.w.now, g.w.hours = g.w.now + (ms or 0), g.w.hours + (hours or 0)
    return g.c:decide(g.w)
  end
  g.tick()
  return g
end

local function crying(o)
  local g = setup(o)
  g.start = g.tick(0, 1)
  truthy(g.c.crying, "crying")
  return g
end

local function news(c)
  local out = {}
  for _, n in ipairs(c:takeNews()) do out[#out + 1] = n.type end
  return out
end

describe("crying: when", function()
  it("by a chance each game hour, much higher when low, none when high", function()
    local function cries(hope, roll)
      local g = setup({ hope = hope, roll = roll })
      g.tick(0, 0.9)
      falsy(g.c.crying, "not before the hour is up")
      g.tick(0, 0.1)
      return g.c.crying ~= nil
    end
    eq({ cries(LOW, CFG.cryChance.low - 0.001), cries(LOW, CFG.cryChance.low) }, { true, false })
    eq({ cries(MID, CFG.cryChance.mid - 0.001), cries(MID, CFG.cryChance.mid) }, { true, false })
    eq(cries(HIGH, 0), false)
    truthy(CFG.cryChance.low >= 5 * CFG.cryChance.mid, "way higher")
  end)

  it("one roll an hour", function()
    local g = setup({ roll = 0.99 })
    g.tick(0, 1)
    g.roll = 0
    g.tick(0, 0.9)
    falsy(g.c.crying)
    g.tick(0, 0.1)
    truthy(g.c.crying)
  end)

  it("not in danger, nor busy: it waits until that is over", function()
    for what, change in pairs({
      ["a zombie about"] = { zombies = { ZOMBIE } }, panicked = { panic = CFG.panicThreshold },
      uneasy = { panic = CFG.toneUneasy }, walking = { walking = true }, ["the player has gone ahead"] = { px = CFG.followStart + 1 },
      ["the player is upstairs"] = { pz = 1 },
    }) do
      local g = setup()
      local calm = g.w
      g.w = world(change)
      g.w.hours = 31
      g.c.moodData.alert = 0
      g.tick()
      falsy(g.c.crying, what)
      g.w, g.c.moodData.alert = calm, 0
      g.tick(0, 1)
      truthy(g.c.crying, "after: " .. what)
    end
  end)

  it("not while the player talks to him, nor while he does what he was told to", function()
    local g = setup()
    g.c:talkedTo(0)
    g.tick(0, 1)
    falsy(g.c.crying, "talking")
    g.tick(CFG.talkHoldMs)
    truthy(g.c.crying, "after")
    local d = setup()
    d.c:wishFor({ name = "read" })
    d.tick(0, 1)
    falsy(d.c.crying, "a wish")
  end)

  it("not asleep, nor on his way somewhere, nor hiding", function()
    local g = setup()
    g.c.sleeping = "bed"
    g.tick(0, 1)
    falsy(g.c.crying, "asleep")
    for _, orders in ipairs({ { kind = "goto", x = 9, y = 9, z = 0 }, { kind = "hide" } }) do
      local d = setup({ orders = orders })
      d.tick(0, 1)
      falsy(d.c.crying, orders.kind)
    end
    for _, kind in ipairs({ "stay", "sit", "none" }) do crying({ orders = { kind = kind } }) end
  end)

  it("first aid and errands come first", function()
    local g = setup()
    g.c:treatPlayer({})
    g.w.player.wounds, g.w.firstAid = { { part = "Head", index = 1, bleeding = true } }, { his = { { id = 1, power = 1 } }, yours = {} }
    truthy(g.tick(0, 1).treat)
    falsy(g.c.crying)
  end)

  it("the world hours are not known: never", function()
    local g = setup()
    g.w.hours = nil
    eq(g.c:decide(g.w).anim, nil)
  end)

  it("the basic child does not cry", function()
    local g = setup({ template = Templates.basic })
    g.tick(0, 1)
    g.c:cry()
    g.tick()
    falsy(g.c.crying)
  end)
end)

describe("crying: how", function()
  it("hands over his face, sobbing now and then; the game hears of it once", function()
    local g = crying()
    eq({ g.start.anim, g.start.posture, g.start.move }, { "cry", "stand", nil })
    truthy(g.start.say, "a sob")
    eq(news(g.c), { "crying" })
    eq(g.tick(CFG.crySobMs - 1).say, nil)
    truthy(g.tick(1).say, "again")
    eq(g.tick(1).say, nil)
    eq(news(g.c), {})
  end)

  it("he lasts from cryMinMs to cryMaxMs, then goes on as before", function()
    for roll, ms in pairs({ [0] = CFG.cryMinMs, [0.5] = (CFG.cryMinMs + CFG.cryMaxMs) / 2 }) do
      local g = crying({ roll = roll, config = { cryChance = { low = 1, mid = 1, high = 0 } } })
      eq(g.tick(ms - 1).anim, "cry")
      eq(g.tick(1).anim, nil)
      falsy(g.c.crying)
    end
  end)

  it("not again for a while", function()
    local g = crying()
    g.tick(CFG.cryMaxMs)
    g.tick(0, CFG.cryAgainHours - 0.1)
    falsy(g.c.crying)
    g.tick(0, 0.1)
    truthy(g.c.crying)
  end)

  it("staying, he sits down on the ground for it, or stays on the seat he is on", function()
    eq(crying({ orders = { kind = "stay" } }).start.posture, "sit")
    local home = { name = "home", x = 0, y = 0, z = 0, bounds = { x1 = -5, y1 = -5, x2 = 9, y2 = 9 } }
    local seat = { x = 0, y = 0, z = 0, room = "livingroom" }
    local g = setup({ orders = { kind = "stay", x = 0, y = 0, z = 0 }, hope = LOW, px = 100,
                      config = { homeActivities = { { name = "sit", weight = 1 } }, homeActivityMinMs = 1e9 },
                      places = Places.withHome(Places.empty(), home),
                      home = { rooms = {}, windows = {}, seats = { seat }, beds = {}, tvs = {} } })
    local sitting = g.tick(CFG.gotoGiveUpMs)
    eq({ sitting.posture, sitting.on and sitting.on.kind }, { "sit", "seat" }, "sitting")
    local i = g.tick(0, 1)
    eq({ i.anim, i.posture, i.on.kind, i.on.x }, { "cry", "sit", "seat", 0 })
    eq(g.tick(1).on.kind, "seat", "and stays on it")
  end)

  it("he stops walking for it (asked to, by the debug panel)", function()
    local g = setup({ hope = HIGH })
    g.c:cry()
    g.w.child.walking = true
    local i = g.tick()
    eq({ i.anim, i.move.kind }, { "cry", "stop" })
    g.w.child.walking = false
    eq(g.tick(1).move, nil)
  end)

  it("asked to in danger, he does not, then or later", function()
    local g = setup({ zombies = { ZOMBIE } })
    g.c:cry()
    g.tick()
    g.w.zombies = {}
    g.c.moodData.alert = 0
    g.tick(1)
    falsy(g.c.crying)
  end)

  it("danger, new orders, or the player walking off end it", function()
    local g = crying()
    g.w.zombies = { ZOMBIE }
    eq(g.tick(1).anim, nil, "a zombie about")
    g.w.zombies = {}
    eq(g.tick(1).anim, nil, "over")
    g = crying()
    g.w.child.panic = CFG.toneScared
    eq(g.tick(1).anim, nil, "scared")
    g = crying()
    g.w.child.panic = CFG.toneUneasy
    eq(g.tick(1).anim, "cry", "only uneasy: he goes on")
    g = crying()
    g.w.player.x = 0.5 + CFG.followStart
    eq(g.tick(1).anim, "cry", "not yet too far")
    g.w.player.x = 0.5 + CFG.followStart + 0.1
    eq({ g.tick(1).anim, g.c.crying }, { nil, nil }, "following")
    g = crying()
    g.c:order({ kind = "stay" })
    eq(g.tick(1).anim, nil, "orders")
  end)

  it("staying, the player may be anywhere", function()
    local g = crying({ orders = { kind = "stay" }, px = 100 })
    eq(g.tick(1).anim, "cry")
  end)

  it("reading while he cries does not lift him: he is not reading", function()
    local g = crying({ orders = { kind = "stay" } })
    falsy(g.c.behavior:pastime(g.c, g.w, g.start))
  end)
end)

describe("comfort: a hug, a pat, a hand to wipe the tears", function()
  it("gives hope, a hug the most, so much a day", function()
    for how, does in pairs(CFG.comforts) do
      local g = setup({ hope = 50 })
      eq(g.c:comfort(how, g.w), does.hope, how)
      eq(g.c:mood().hope, 50 + does.hope, how)
    end
    local g = setup({ hope = 50 })
    for _ = 1, 20 do g.c:comfort("hug", g.w) end
    eq(g.c:mood().hope, 50 + CFG.hopeComfortPerDay)
    g.w.hours = 48
    eq(g.c:comfort("hug", g.w), CFG.comforts.hug.hope, "the next day")
  end)

  it("a day saved before there was comfort", function()
    local m = Mood.new({ hope = 50, hopeDay = { day = 1, seen = 0, done = 0, up = 0, down = 0 } })
    eq(Hope.comfort(m, 3, 30, CFG), 3)
    eq(m.hopeDay.held, 3)
  end)

  it("he may stop crying: after a hug, always; then not again for a while", function()
    for how, does in pairs(CFG.comforts) do
      local g = crying()
      g.roll = does.calms - 0.001
      g.c:comfort(how, g.w)
      falsy(g.c.crying, how)
      g.roll = 0
      g.tick(1, CFG.cryAgainHours - 0.1)
      falsy(g.c.crying, "again")
      if does.calms < 1 then
        g = crying()
        g.roll = does.calms
        g.c:comfort(how, g.w)
        truthy(g.c.crying, how .. ", not this time")
      end
    end
    eq(CFG.comforts.hug.calms, 1)
  end)

  it("hugged, he stands still and hugs back; crying waits meanwhile", function()
    local g = crying({ orders = { kind = "stay" } })
    g.w.child.cared = "hug"
    local i = g.tick(1)
    eq({ i.anim, i.posture }, { "hug", "stand" })
    g.w.child.cared = false
    eq(g.tick(1).anim, "cry", "let go of too soon")
    g.w.child.cared = true
    eq(g.tick(1).anim, nil, "treated, he only holds still")
  end)

  it("every template hugs back", function()
    for name, template in pairs(Templates) do
      local g = setup({ template = template, cared = "hug" })
      eq(g.tick(1).anim, "hug", name)
    end
  end)
end)
