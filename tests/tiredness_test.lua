-- Spec: how tired he is (COA/domain/Tiredness), 0 (rested) to 100: it builds
-- up while he is awake and goes down while he sleeps, fastest in a bed, slowest on
-- the ground. By the world's hours, so it follows a night slept through at
-- high speed. And how the child keeps it (cautious_smart; the basic child,
-- who never sleeps, does not tire).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Tiredness = require "COA/domain/Tiredness"
local Hours = require "COA/domain/Hours"
local ChildService = require "COA/app/ChildService"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()

local function near(actual, expected, what)
  if not actual or math.abs(actual - expected) > 0.001 then
    error((what and (what .. ": ") or "") .. "expected " .. expected .. ", got " .. tostring(actual), 2)
  end
end

-- From `level`, `hours` later, asleep on that ("bed" | "seat" | "ground") or awake (nil).
local function after(level, hours, sleeping)
  local t = Tiredness.new(level)
  Tiredness.update(t, { hours = 100, hour = 12 }, sleeping, CFG)
  Tiredness.update(t, { hours = 100 + hours, hour = 12 }, sleeping, CFG)
  return t.level
end

describe("hours: since an hour of the day", function()
  it("around the clock", function()
    eq({ Hours.since(12, 7), Hours.since(7, 7), Hours.since(3, 21) }, { 5, 0, 6 })
  end)
end)

describe("tiredness: up and down", function()
  it("builds up while he is awake", function()
    near(after(10, 2, nil), 10 + 2 * CFG.tiredPerHour)
  end)

  it("goes down while he sleeps, faster in a bed, and on a seat somewhere between", function()
    near(after(90, 2, "bed"), 90 - 2 * CFG.restPerHourBed)
    near(after(90, 2, "seat"), 90 - 2 * CFG.restPerHourSeat)
    near(after(90, 2, "ground"), 90 - 2 * CFG.restPerHourGround)
    truthy(CFG.restPerHourBed > CFG.restPerHourSeat)
    truthy(CFG.restPerHourSeat > CFG.restPerHourGround)
  end)

  it("between 0 and 100", function()
    eq({ after(90, 1000, nil), after(10, 1000, "bed") }, { 100, 0 })
  end)

  it("every tick counts, however short", function()
    local t = Tiredness.new(0)
    for i = 0, 100 do Tiredness.update(t, { hours = 50 + i / 100 }, nil, CFG) end
    near(t.level, CFG.tiredPerHour)
  end)

  it("the clock set back: nothing happens, and it goes on from there", function()
    local t = Tiredness.new(50)
    Tiredness.update(t, { hours = 100 }, nil, CFG)
    Tiredness.update(t, { hours = 90 }, nil, CFG)
    near(t.level, 50)
    Tiredness.update(t, { hours = 91 }, nil, CFG)
    near(t.level, 50 + CFG.tiredPerHour)
  end)

  it("no hours: as it was", function()
    local t = Tiredness.new(50)
    Tiredness.update(t, {}, nil, CFG)
    near(t.level, 50)
  end)

  it("not known yet (a new child, or a save from before): as if he got up at his wake hour", function()
    local t = Tiredness.new(nil)
    Tiredness.update(t, {}, nil, CFG)
    eq(t.level, nil, "no hour to go by")
    Tiredness.update(t, { hours = 100, hour = CFG.wakeHour + 3 }, nil, CFG)
    near(t.level, 3 * CFG.tiredPerHour)
    local late = Tiredness.new(nil)
    Tiredness.update(late, { hour = CFG.wakeHour - 0.5 }, nil, CFG)
    eq(late.level, 100, "at most")
  end)
end)

describe("tiredness: a normal day and a bad night (the settings)", function()
  local day = Hours.since(CFG.bedtimeHour, CFG.wakeHour)
  local night = 24 - day

  it("a day up does not send him to bed before his bedtime; a night in bed undoes it", function()
    local evening = after(0, day, nil)
    truthy(evening < CFG.napAt, "no nap")
    eq(after(evening, night, "bed"), 0)
  end)

  it("a night on the ground does not: the next evening he is in bed earlier", function()
    local morning = after(after(0, day, nil), night, "ground")
    truthy(morning > 0)
    truthy(after(morning, day, nil) >= CFG.napAt)
  end)

  it("up all night, he needs a nap in the morning", function()
    truthy(after(0, day + night, nil) >= CFG.napAt)
  end)
end)

local function world(o)
  return { now = o.now or 0, hour = o.hour or 12, hours = o.hours,
           player = { x = 1.5, y = 0.5, z = 0, sneaking = false },
           child = { x = 0.5, y = 0.5, z = 0, walking = false, dead = false, panic = 0 }, zombies = {} }
end

local function child(template, mood)
  return Child.new({ template = template, random = function() return 0 end, mood = mood })
end

describe("tiredness: the child", function()
  it("tires as the hours pass", function()
    local c = child(Templates.cautious_smart, { tired = 20 })
    c:decide(world({ hours = 10 }))
    c:decide(world({ hours = 11 }))
    near(c:tiredness(), 20 + CFG.tiredPerHour)
  end)

  it("is saved with his mood", function()
    local c = child(Templates.cautious_smart, { tired = 20 })
    c:decide(world({ hours = 10 }))
    eq(c:moodState().tired, 20)
    eq(child(Templates.cautious_smart, c:moodState()):tiredness(), 20)
  end)

  it("the basic child does not tire", function()
    local c = child(Templates.basic)
    c:decide(world({ hours = 10, hour = 20 }))
    eq(c:tiredness(), nil)
  end)
end)

describe("ChildService: tiredness", function()
  it("reaches his senses: he says he is tired", function()
    local snap, sent = world({ hours = 10 }), {}
    snap.child.pantry = { foods = {}, drinks = {} }
    local function nothing() end
    local s = ChildService.new({
      world = { snapshot = function() return snap end },
      body = { exists = function() return true end, apply = nothing, say = nothing },
      store = { loadOrders = nothing, saveOrders = nothing, saveMood = nothing, loadMood = nothing },
      events = { emit = function(_, type, data) sent[type] = data end },
      mind = { online = function() return true end },
    }, { template = Templates.cautious_smart, random = function() return 0 end })
    s.child = child(Templates.cautious_smart, { tired = CFG.tiredAt })
    s:tick()
    for _ = 1, 2 do
      snap = world({ hours = 10, now = snap.now + CFG.reactions.own_needs.quietMs })
      s:tick()
    end
    eq(sent.own_needs and sent.own_needs.need, "tired")
  end)

  it("asleep or not, for the mind", function()
    local s = ChildService.new({ world = {}, body = {}, store = {} }, { template = Templates.cautious_smart, random = function() return 0 end })
    eq(s:asleep(), false)
    s.child.sleeping = "ground"
    eq(s:asleep(), true)
  end)
end)
