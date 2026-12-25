-- Template spec: waking up by himself (cautious_smart), rested or in the morning,
-- is news (woke_up): how long he slept, and on what. Not when something woke
-- him: the mind hears of that anyway. What he remarks on it (COA/domain/senses/
-- WokeUp), and what the service passes on.
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Senses = require "COA/domain/Senses"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()
local WOKE = CFG.reactions.woke_up
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local BED = { x = 16, y = 16, z = 0, room = "bedroom" }
local COUCH = { x = 8, y = 8, z = 0, room = "livingroom", back = true }
local NIGHT, MORNING = CFG.bedtimeHour + 1, CFG.wakeHour
local AWAY = { kind = "stay", x = 50, y = 50, z = 0 }

-- A child, and g.tick(change): the next tick of his world, changed for good.
local function setup(o)
  o = o or {}
  local g = { w = { now = 0, hour = NIGHT, hours = 100, player = { x = 200.5, y = 200.5, z = 0, sneaking = false },
                    child = { x = 5.5, y = 5.5, z = 0, walking = false, dead = false, panic = 0, room = "kitchen", path = {} },
                    zombies = {}, places = Places.withHome(Places.empty(), HOME),
                    home = { rooms = {}, windows = {}, tvs = {}, seats = o.seats or {}, beds = o.beds or {} } } }
  g.c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end, mood = { tired = o.tired or 50 },
                    config = { cryChance = { low = 0, mid = 0, high = 0 }, homeActivities = { { name = "read", weight = 1 } } } })
  g.c:order(o.order or { kind = "stay", x = 5, y = 5, z = 0 })
  function g.tick(change)
    for k, v in pairs(change or {}) do
      if k == "walking" or k == "panic" then g.w.child[k] = v else g.w[k] = v end
    end
    return g.c:decide(g.w)
  end
  function g.asleep() -- off to sleep, and there
    g.tick()
    g.tick({ walking = true })
    g.tick({ walking = false })
    return g.c.sleeping
  end
  function g.news(type)
    local out = {}
    for _, n in ipairs(g.c:takeNews()) do if n.type == (type or "woke_up") then out[#out + 1] = n.data end end
    return out
  end
  return g
end

describe("waking up by himself", function()
  it("in the morning: how long he slept, and on what", function()
    for on, o in pairs({ bed = { beds = { BED } }, seat = { seats = { COUCH } }, ground = {} }) do
      local g = setup(o)
      eq(g.asleep(), on)
      g.tick({ hours = 108 })
      eq(g.news(), {}, "still asleep")
      g.tick({ hours = 109, hour = MORNING })
      eq(g.news(), { { hours = 9, on = on } })
      g.tick()
      eq(g.news(), {}, "once")
    end
  end)

  it("from a nap: rested, or its time is up", function()
    local g = setup({ beds = { BED }, tired = CFG.napAt })
    g.w.hour = 12
    g.asleep()
    local hours = math.ceil((CFG.napAt - CFG.napUntil) / CFG.restPerHourBed) + 1
    g.tick({ hours = 100 + hours })
    g.tick()
    eq(g.news(), { { hours = hours, on = "bed" } })

    g = setup({ beds = { BED } })
    g.w.hour = 12
    g.c:wishFor({ name = "sleep" })
    g.asleep()
    g.tick({ now = CFG.chosenMaxMs, hours = 102 })
    g.tick()
    eq(g.news(), { { hours = 2, on = "bed" } })
  end)

  it("away from home too, on the ground", function()
    local g = setup({ order = AWAY, tired = CFG.roughSleepAt })
    g.w.child.x, g.w.child.y = 50.5, 50.5
    g.tick()
    g.tick({ now = CFG.activityMinMs })
    eq(g.c.sleeping, "ground")
    g.tick({ hours = 106, hour = MORNING })
    eq(g.news(), { { hours = 6, on = "ground" } })
  end)

  it("to the nearest half hour; a moment's sleep is none", function()
    local function slept(hours)
      local g = setup()
      g.asleep()
      g.tick({ hours = 100 + hours, hour = MORNING })
      return g.news()[1]
    end
    eq({ slept(1.2).hours, slept(1.3).hours, slept(CFG.wokeUpMinHours).hours }, { 1, 1.5, CFG.wokeUpMinHours })
    eq(slept(CFG.wokeUpMinHours - 0.01), nil)
  end)

  it("no hours to go by: no news", function()
    local g = setup()
    g.w.hours = nil
    g.asleep()
    g.tick({ hour = MORNING })
    eq(g.news(), {})
    g = setup()
    g.asleep()
    g.w.hours = nil
    g.tick({ hour = MORNING })
    eq(g.news(), {})
  end)

  it("from a nap to his night's sleep: he has not woken up, and it all counts", function()
    local g = setup({ beds = { BED } })
    g.w.hour = 20
    g.c:wishFor({ name = "sleep" })
    g.asleep()
    g.tick({ hours = 102, hour = NIGHT })
    eq({ g.c.homeActivity, g.c.sleeping }, { "sleep", nil }, "getting into it again")
    g.tick({ walking = true })
    g.tick({ walking = false })
    eq(g.news(), {})
    g.tick({ hours = 110, hour = MORNING })
    eq(g.news(), { { hours = 10, on = "bed" } })
  end)

  it("sent to bed in a talk, and the night slept through at high speed: he still wakes by himself", function()
    local g = setup({ beds = { BED } })
    g.c:talkedTo(0)
    g.c:wishFor({ name = "sleep" })
    eq(g.asleep(), "bed")
    g.tick({ now = CFG.talkHoldMs - 1, hours = 109, hour = MORNING })
    eq(g.news(), { { hours = 9, on = "bed" } })
  end)
end)

describe("woken by something", function()
  local function woken(change)
    local g = setup({ beds = { BED } })
    g.asleep()
    g.w.hours = 105
    change(g)
    eq(g.c.sleeping, nil, "up")
    return g
  end
  local WAYS = {
    talk = function(g) g.c:talkedTo(g.w.now); g.w.player.x, g.w.player.y = 6.5, 6.5; g.tick() end,
    orders = function(g) g.c:order({ kind = "follow" }); g.tick() end,
    zombie = function(g) g.tick({ zombies = { { id = 1, x = 5.5 + CFG.fleeDistance + 1, y = 5.5, z = 0, seen = true } } }) end,
    scare = function(g) g.tick({ panic = CFG.panicThreshold }) end,
    bandaging = function(g) g.c:treatPlayer({}); g.w.player.x, g.w.player.y = 12.5, 5.5
      g.w.player.seen, g.w.player.wounds = true, { { part = "Neck", index = 1, bleeding = true } }
      g.w.firstAid = { his = { { id = 1, name = "Bandage" } }, yours = {} }; g.tick() end,
  }
  for name, way in pairs(WAYS) do
    it("no news of it: " .. name, function() eq(woken(way).news(), {}) end)
  end

  it("back to sleep after it: only that counts", function()
    local g = woken(WAYS.scare)
    g.tick({ panic = 0 })
    eq(g.asleep(), "bed")
    g.tick({ hours = 109, hour = MORNING })
    eq(g.news(), { { hours = 4, on = "bed" } })
  end)
end)

describe("just up, and time to himself", function()
  it("one or the other: he is asked what to do later", function()
    local g = setup()
    g.asleep()
    g.tick({ hours = 109, hour = MORNING })
    local types = {}
    for _, n in ipairs(g.c:takeNews()) do types[#types + 1] = n.type end
    eq(types, { "woke_up" })
    g.tick({ now = CFG.homeActivityMaxMs, hours = 109 + CFG.freeTimeEveryHours - 0.1 })
    g.tick()
    eq(g.news("free_time"), {})
    g.tick({ now = 2 * CFG.homeActivityMaxMs, hours = 109 + CFG.freeTimeEveryHours })
    g.tick()
    eq(#g.news("free_time"), 1)
  end)

  it("after a moment's sleep, which is no news: with the next thing he does", function()
    local g = setup()
    g.asleep()
    g.tick({ hour = MORNING })
    eq(g.news("free_time"), {})
    g.tick({ now = CFG.homeActivityMaxMs })
    g.tick()
    eq(#g.news("free_time"), 1)
  end)
end)

describe("senses: he has just woken up", function()
  local function check(on, panic)
    local s, c = Senses.new(), Child.new({ random = function() return 0 end })
    local function at(now) return Senses.check(s, { now = now, player = { x = 50, y = 0, z = 0 }, zombies = {},
                                                    child = { x = 0, y = 0, z = 0, panic = panic } }, c) end
    Senses.wokeUp(s, { hours = 8.5, on = on })
    eq(at(0), nil, "not before it settles")
    local r = at(WOKE.quietMs)
    eq(at(WOKE.quietMs + WOKE.cooldownMs), nil, "once")
    return r
  end

  it("small talk, with the tone; he has a line for each", function()
    for _, on in ipairs({ "bed", "seat", "ground" }) do
      for tone, panic in pairs({ calm = 0, uneasy = CFG.toneUneasy }) do
        local r, line = check(on, panic), "wokeUp_" .. on .. "_" .. tone
        eq({ r.type, r.data, r.line, r.minor }, { "woke_up", { hours = 8.5, on = on, tone = tone }, line, true })
        truthy(Templates.basic.LINES[line], line)
      end
    end
  end)

  it("scared, he waits to be calmer", function() eq(check("bed", CFG.toneScared), nil) end)
end)

describe("ChildService: he woke up", function()
  local function service()
    local sent = {}
    local s = ChildService.new({ world = {}, body = {}, store = {},
      events = { emit = function(_, type, data) sent[#sent + 1] = { type, data } end },
      mind = { online = function() return true end } }, { template = Templates.cautious_smart, random = function() return 0 end })
    return s, sent
  end

  it("the mind hears of it, once it has settled", function()
    local s, sent = service()
    local snap = setup().w
    s.child.news = { { type = "woke_up", data = { hours = 9, on = "seat" } } }
    s:passNews(snap)
    s:checkSenses(snap)
    snap.now = snap.now + WOKE.quietMs
    s:checkSenses(snap)
    eq(sent, { { "woke_up", { hours = 9, on = "seat", tone = "calm", minor = true } } })
  end)

  it("and, asleep, what he sleeps on is in his state", function()
    local s = service()
    eq(s:asleepOn(), nil)
    s.child.sleeping = "seat"
    eq(s:asleepOn(), "seat")
  end)
end)
