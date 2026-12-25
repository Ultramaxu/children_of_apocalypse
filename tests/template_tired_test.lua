-- Template spec: what being tired (COA/domain/Tiredness) does to a
-- cautious_smart child. At home, too tired, he goes to bed by day too, until
-- he is rested. Away from home, told to stay, late at night and very tired, he
-- falls asleep where he hides. Following, he never does.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local LAYOUT = { rooms = {}, windows = {}, seats = {}, tvs = {}, beds = { { x = 16, y = 16, z = 0, room = "bedroom" } } }
local BED = { kind = "bed", x = 16, y = 16, z = 0 }
local TO_BED = { kind = "goto", x = 16, y = 16, z = 0 }
local NIGHT = CFG.bedtimeHour + 1

local function child(tired, o)
  o = o or {}
  local c = Child.new({ template = Templates.cautious_smart, mood = { tired = tired }, random = o.random or function() return 0 end,
                        config = { cryChance = { low = 0, mid = 0, high = 0 }, homeActivities = { { name = "read", weight = 1 } } } })
  c:order(o.order or { kind = "stay", x = 5, y = 5, z = 0 })
  return c
end

local function world(o)
  local at = o.at or { x = 5, y = 5 }
  return { now = o.now or 0, hour = o.hour or 12, hours = o.hours or 100,
           player = { x = 200.5, y = 200.5, z = 0, sneaking = false },
           child = { x = at.x + 0.5, y = at.y + 0.5, z = 0, walking = o.walking or false, dead = false, panic = o.panic or 0,
                     room = "kitchen", path = {} },
           zombies = o.zombies or {}, places = Places.withHome(Places.empty(), HOME), home = LAYOUT, houseRules = o.rules }
end

-- At home, in bed: walked there, and lying in it.
local function inBed(c, o)
  o = o or {}
  o.at = BED
  o.walking = true
  c:decide(world(o))
  o.walking = false
  return c:decide(world(o))
end

describe("tired at home", function()
  it("too tired, he goes to bed by day, and sleeps in it", function()
    local c = child(CFG.napAt)
    eq(c:decide(world({})).move, TO_BED)
    eq(c.homeActivity, "sleep")
    local i = inBed(c)
    eq({ i.posture, i.on }, { "sleep", BED })
  end)

  it("less tired than that, he does not", function()
    local c = child(CFG.napAt - 1)
    c:decide(world({}))
    eq(c.homeActivity, "read")
  end)

  it("until he is rested: a bed takes that long", function()
    local c = child(CFG.napAt)
    c:decide(world({}))
    inBed(c)
    local hours = (CFG.napAt - CFG.napUntil) / CFG.restPerHourBed
    c:decide(world({ at = BED, hours = 100 + hours - 0.1 }))
    eq(c.homeActivity, "sleep", "not yet")
    c:decide(world({ at = BED, hours = 100 + hours + 0.1 }))
    eq(c.homeActivity, "read")
  end)

  it("rested is down to napUntil, no lower", function()
    local c = child(CFG.napAt)
    c:decide(world({}))
    c.tired.level = CFG.napUntil
    c:decide(world({}))
    eq(c.homeActivity, "read")
  end)

  it("on his way to bed he is not asleep yet", function()
    local c = child(CFG.napAt)
    c:decide(world({}))
    c:decide(world({ walking = true, hours = 101 }))
    truthy(c:tiredness() > CFG.napAt)
  end)

  it("what his mind chose, or a talk, keeps him up; then he goes back to bed", function()
    local c = child(CFG.napAt)
    c:wishFor({ name = "read" })
    c:decide(world({}))
    eq(c.homeActivity, "read")
    c:decide(world({ now = CFG.chosenMaxMs }))
    c:decide(world({ now = CFG.chosenMaxMs }))
    eq(c.homeActivity, "sleep")
  end)

  it("staying up past a bedtime rule, he does not give in", function()
    local rules = HouseRules.with(HouseRules.normalize(nil), { kind = "bedtime", text = "bed at 8", at = 20 })
    local c = child(CFG.napAt, { random = function() return 0.99 end }) -- breaks it, for nearly an hour
    c:decide(world({ hour = 20.1, rules = rules }))
    eq(c.homeActivity, "read")
  end)

  it("called away, he is not napping any more", function()
    local c = child(CFG.napAt)
    c:decide(world({}))
    inBed(c)
    c:order({ kind = "stay", x = 5, y = 5, z = 0 })
    c:decide(world({ at = BED, hours = 101 })) -- rested a little: awake again
    eq(c.homeActivity, "read")
  end)
end)

local AWAY = { x = 50, y = 50 }
local STAY = { kind = "stay", x = 50, y = 50, z = 0 }

-- Told to stay away from home: hiding there, and at the time for something else to do.
local function staying(tired, o)
  local c = child(tired, { order = STAY })
  local w = world({ at = AWAY, hour = NIGHT })
  for k, v in pairs(o or {}) do w[k] = v end
  c:decide(w)
  w.now = CFG.activityMinMs
  return c, w, c:decide(w)
end

describe("tired away from home, told to stay", function()
  it("late and very tired, he hides first, then sleeps there on the ground", function()
    local c = child(CFG.roughSleepAt, { order = STAY })
    local i = c:decide(world({ at = AWAY, hour = NIGHT }))
    eq({ i.move.kind, i.posture }, { "hide", "crouch" })
    i = c:decide(world({ at = AWAY, hour = NIGHT, now = CFG.activityMinMs - 1 }))
    eq(i.posture, "crouch")
    i = c:decide(world({ at = AWAY, hour = NIGHT, now = CFG.activityMinMs }))
    eq({ i.posture, i.on, i.move }, { "sleep", nil, nil })
    c:decide(world({ at = AWAY, hour = NIGHT, now = CFG.activityMinMs, hours = 101 }))
    truthy(c:tiredness() < CFG.roughSleepAt, "it rests him")
    truthy(c:tiredness() > CFG.roughSleepAt - CFG.restPerHourBed, "less than a bed")
  end)

  it("he says nothing in his sleep", function()
    local c, w = staying(CFG.roughSleepAt)
    eq(Templates.cautious_smart:tone(c, w), nil)
  end)

  it("not by day, nor when less tired, nor when the hour is not known", function()
    local c, w, i = staying(CFG.roughSleepAt - 1)
    falsy(i.posture == "sleep", "less tired")
    c, w, i = staying(CFG.roughSleepAt, { hour = 12 })
    falsy(i.posture == "sleep", "by day")
    c = child(CFG.roughSleepAt, { order = STAY })
    w.hour, w.now = nil, 0
    c:decide(w)
    w.now = CFG.activityMinMs
    falsy(c:decide(w).posture == "sleep", "no hour")
  end)

  it("not with a zombie about, nor panicked, nor on his feet, nor in a talk", function()
    local zombie = { id = 1, x = 50.5 + CFG.fleeSafeDistance + 1, y = 50.5, z = 0, seen = true }
    local _, _, i = staying(CFG.roughSleepAt, { zombies = { zombie } })
    falsy(i.posture == "sleep", "a zombie")
    local w = world({ at = AWAY, panic = CFG.panicThreshold })
    _, _, i = staying(CFG.roughSleepAt, { child = w.child })
    falsy(i.posture == "sleep", "panicked")
    w = world({ at = AWAY, walking = true })
    _, _, i = staying(CFG.roughSleepAt, { child = w.child })
    falsy(i.posture == "sleep", "walking")
    local c = child(CFG.roughSleepAt, { order = STAY })
    c:decide(world({ at = AWAY, hour = NIGHT }))
    c:talkedTo(CFG.activityMinMs)
    falsy(c:decide(world({ at = AWAY, hour = NIGHT, now = CFG.activityMinMs })).posture == "sleep", "talking")
  end)

  it("sleeps till morning, then hides again", function()
    local c, w = staying(CFG.roughSleepAt)
    w.now = w.now + 100 * CFG.activityMaxMs
    w.hour = CFG.wakeHour - 0.1
    eq(c:decide(w).posture, "sleep")
    w.hour = CFG.wakeHour
    local i = c:decide(w)
    eq({ i.posture, i.move and i.move.kind }, { "crouch", "hide" })
    i = c:decide(w)
    eq({ i.posture, i.move }, { "crouch", nil }, "for a while")
  end)

  it("woken, he hides, and goes back to sleep later though he is less tired", function()
    local c, w = staying(CFG.roughSleepAt)
    w.hours = w.hours + 1
    c:talkedTo(w.now)
    eq(c:decide(w).move.kind, "hide")
    truthy(c:tiredness() < CFG.roughSleepAt)
    w.now = w.now + CFG.talkHoldMs + CFG.activityMaxMs
    eq(c:decide(w).posture, "sleep")
  end)

  it("the next night he is as hard to put to sleep as before", function()
    local c, w = staying(CFG.roughSleepAt)
    w.hour, w.hours = CFG.wakeHour, w.hours + 1
    c:decide(w)
    w.hour, w.now = NIGHT, w.now + CFG.activityMaxMs
    falsy(c:decide(w).posture == "sleep")
  end)

  it("new orders: the same", function()
    local c, w = staying(CFG.roughSleepAt)
    w.hours = w.hours + 1
    c:decide(w)
    c:order(STAY)
    c:decide(w)
    w.now = w.now + CFG.activityMaxMs
    falsy(c:decide(w).posture == "sleep")
  end)
end)

describe("tired on the way", function()
  it("following, he never falls asleep", function()
    local c = child(100, { order = { kind = "follow" } })
    for now = 0, 10 do
      local i = c:decide(world({ at = AWAY, hour = NIGHT, now = now * CFG.activityMaxMs }))
      falsy(i.posture == "sleep")
    end
  end)
end)
