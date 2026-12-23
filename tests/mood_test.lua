-- Spec: mood (docs/templates.md): alert (panic), hardship, hope.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Mood = require "COA/domain/Mood"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function near(actual, expected, what)
  if math.abs(actual - expected) > 0.001 then
    error((what and (what .. ": ") or "") .. "expected " .. expected .. ", got " .. actual, 2)
  end
end

-- zombies: list of { id, seen }; hurt: list of sources ("zombie" | "other").
local function world(now, o)
  o = o or {}
  local zombies = {}
  for i, z in ipairs(o.zombies or {}) do
    zombies[i] = { id = z.id, x = 30.5, y = 0.5, z = 0, seen = z.seen } -- far: no fleeing
  end
  local hurt = {}
  for i, source in ipairs(o.hurt or {}) do hurt[i] = { source = source } end
  return {
    now = now,
    player = { x = 1.5, y = 0.5, z = 0, sneaking = false },
    child = { x = 0.5, y = 0.5, z = 0, walking = false, dead = false, panic = o.panic or 0, hurt = hurt },
    zombies = zombies,
  }
end

local function seen(...)
  local list = {}
  for _, id in ipairs({ ... }) do list[#list + 1] = { id = id, seen = true } end
  return list
end

local function child(template, mood)
  local c = Child.new({ template = template or Templates.cautious_smart, random = function() return 0.5 end, mood = mood })
  c:order({ kind = "stay" })
  return c
end

describe("mood: ln (Kahlua may have no math.log)", function()
  it("matches math.log", function()
    for _, x in ipairs({ 0.01, 0.5, 1, 2, 2.718281828, 10, 50, 100, 12345 }) do
      near(Mood.ln(x), math.log(x), "ln " .. x)
    end
  end)
end)

describe("mood: alert rises with zombies in sight (cautious_smart)", function()
  it("+0.5 per zombie in sight, every 5 s", function()
    local c = child()
    c:decide(world(0, { zombies = seen(1, 2) }))
    c:decide(world(5000, { zombies = seen(1, 2) }))
    near(c:mood().alert, 1.0)
  end)

  it("counts zombies seen in the last 10 s, even out of sight now", function()
    local c = child()
    c:decide(world(0, { zombies = seen(1) }))
    c:decide(world(4000, { zombies = { { id = 1, seen = false } } }))
    c:decide(world(5000, {}))
    near(c:mood().alert, 0.5)
  end)

  it("forgets a zombie unseen for more than 10 s", function()
    local c = child()
    c:decide(world(0, { zombies = seen(1) }))
    c:decide(world(5000, {}))   -- +0.5 (seen 5 s ago)
    c:decide(world(10000, {}))  -- +0.5 (seen 10 s ago), and the 10 s decay
    local before = c:mood().alert
    c:decide(world(15000, {}))  -- no rise (seen 15 s ago); no decay until 20 s
    near(c:mood().alert, before)
  end)

  it("counts at most 10 zombies", function()
    local c = child()
    local many = seen(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)
    c:decide(world(0, { zombies = many }))
    c:decide(world(5000, { zombies = many }))
    near(c:mood().alert, 5.0)
  end)

  it("ignores zombies he does not see", function()
    local c = child()
    c:decide(world(0, { zombies = { { id = 1, seen = false } } }))
    c:decide(world(5000, { zombies = { { id = 1, seen = false } } }))
    near(c:mood().alert, 0)
  end)

  it("the basic child's alert does not rise", function()
    local c = child(Templates.basic)
    c:decide(world(0, { zombies = seen(1, 2), hurt = { "zombie" } }))
    c:decide(world(5000, { zombies = seen(1, 2) }))
    near(c:mood().alert, 0)
  end)
end)

describe("mood: alert decays every 10 s, slowly when high, quickly when low", function()
  local function decayFrom(alert)
    local c = child(nil, { alert = alert })
    c:decide(world(0))
    c:decide(world(10000))
    return c:mood().alert
  end

  it("by 1 at 100", function() near(decayFrom(100), 99) end)
  it("by 1 + ln 2 at 50", function() near(decayFrom(50), 50 - (1 + math.log(2))) end)
  it("by 1 + ln 20 at 5", function() near(decayFrom(5), 5 - (1 + math.log(20))) end)
  it("not below 0", function() near(decayFrom(0.5), 0) end)

  it("not before 10 s", function()
    local c = child(nil, { alert = 50 })
    c:decide(world(0))
    c:decide(world(9000))
    near(c:mood().alert, 50)
  end)
end)

describe("mood: damage", function()
  it("from a zombie: alert to at least 85", function()
    local c = child(nil, { alert = 10 })
    c:decide(world(0, { hurt = { "zombie" } }))
    near(c:mood().alert, 85)
  end)

  it("from anything else: alert to at least 45", function()
    local c = child(nil, { alert = 10 })
    c:decide(world(0, { hurt = { "other" } }))
    near(c:mood().alert, 45)
  end)

  it("never lowers it", function()
    local c = child(nil, { alert = 95 })
    c:decide(world(0, { hurt = { "zombie" } }))
    near(c:mood().alert, 95)
  end)
end)

describe("mood: hardship", function()
  -- Keep alert above 50 (damage every tick) for the given minutes, in 10 s
  -- ticks (n minutes is n * 6 intervals, so n * 6 + 1 ticks).
  local function sufferFor(c, fromMs, minutes)
    local now = fromMs
    for _ = 1, math.floor(minutes * 6) + 1 do
      c:decide(world(now, { hurt = { "zombie" } }))
      now = now + 10000
    end
    return now
  end

  it("is full efficiency at first", function()
    near(child():mood().efficiency, 1.0)
  end)

  it("0.95 after 5 minutes above 50", function()
    local c = child()
    sufferFor(c, 0, 5.1)
    near(c:mood().efficiency, 0.95)
  end)

  it("then -0.05 per 10 more minutes, down to 0.8", function()
    local c = child()
    sufferFor(c, 0, 15.1)
    near(c:mood().efficiency, 0.90, "15 min")
    sufferFor(c, 10000000, 30)
    near(c:mood().efficiency, 0.80, "45 min: capped")
  end)

  it("adds up over separate spells", function()
    local c = child(nil, { hardshipMs = 3 * 60000 })   -- 3 minutes from earlier
    sufferFor(c, 0, 2.2)
    near(c:mood().efficiency, 0.95)
  end)

  it("makes sightings rattle him less", function()
    local c = child(nil, { hardshipMs = 35 * 60000 })
    c:decide(world(0, { zombies = seen(1) }))
    c:decide(world(5000, { zombies = seen(1) }))
    near(c:mood().alert, 0.4)
  end)
end)

describe("mood: hope", function()
  it("is fixed at 50 for now", function()
    near(child():mood().hope, 50)
  end)
end)

describe("mood: decisions and saving", function()
  it("panic for decisions is his alert or the game's panic, whichever is higher", function()
    local c = child(nil, { alert = 85 })
    truthy(c.behavior:isPanicked(c, world(0, { panic = 0 })), "his own alert")
    local calm = child()
    truthy(calm.behavior:isPanicked(calm, world(0, { panic = 90 })), "the game's panic")
  end)

  it("survives a reload", function()
    local c = child(nil, { alert = 60, hardshipMs = 1234 })
    local saved = c:moodState()
    local again = Child.new({ template = Templates.cautious_smart, random = function() return 0.5 end, mood = saved })
    near(again:mood().alert, 60, "alert")
    eq(again:moodState().hardshipMs, 1234, "hardship")
  end)
end)

describe("mood: the clockwork (Mood.update directly)", function()
  local SIGHTINGS = { sightings = true, damage = true, hardship = true }
  local function w(now, o)
    o = o or {}
    return { now = now, child = { hurt = {} }, zombies = o.zombies or {} }
  end
  local function z(id) return { id = id, seen = true } end

  it("a new mood: calm, no hardship, the usual hope", function()
    eq(Mood.state(Mood.new()), { alert = 0, hope = Mood.HOPE, hardshipMs = 0 })
  end)

  it("alert stops at 100", function()
    local m = Mood.new({ alert = 99.9 })
    local many = {}
    for i = 1, Mood.MAX_ZOMBIES do many[i] = z("z" .. i) end
    Mood.update(m, w(0, { zombies = many }), SIGHTINGS)
    Mood.update(m, w(Mood.RISE_MS, { zombies = many }), SIGHTINGS)
    eq(m.alert, 100)
  end)

  it("rises once per RISE_MS, not every tick after", function()
    local m = Mood.new()
    Mood.update(m, w(0, { zombies = { z("a") } }), SIGHTINGS)
    Mood.update(m, w(Mood.RISE_MS, { zombies = { z("a") } }), SIGHTINGS)
    local once = m.alert
    Mood.update(m, w(Mood.RISE_MS + 1, { zombies = { z("a") } }), SIGHTINGS)
    eq(m.alert, once)
  end)

  it("decays once per DECAY_MS, not every tick after", function()
    local m = Mood.new({ alert = 50 })
    Mood.update(m, w(0), SIGHTINGS)
    Mood.update(m, w(Mood.DECAY_MS), SIGHTINGS)
    local once = m.alert
    Mood.update(m, w(Mood.DECAY_MS + 1), SIGHTINGS)
    eq(m.alert, once)
  end)

  it("a zombie seen exactly MEMORY_MS ago still counts; later, it is forgotten", function()
    local m = Mood.new()
    Mood.update(m, w(0), SIGHTINGS)
    Mood.update(m, w(Mood.RISE_MS, { zombies = { z("a") } }), SIGHTINGS)
    Mood.update(m, w(Mood.RISE_MS + Mood.MEMORY_MS), SIGHTINGS) -- a rise tick (MEMORY_MS is two of them)
    truthy(m.seenAt.a, "still remembered")
    Mood.update(m, w(2 * Mood.RISE_MS + Mood.MEMORY_MS), SIGHTINGS)
    eq(m.seenAt.a, nil, "forgotten")
  end)

  it("hardship counts only above HARDSHIP_ALERT, and only with the hardship rule", function()
    local at = Mood.new({ alert = Mood.HARDSHIP_ALERT })
    Mood.update(at, w(0), SIGHTINGS)
    Mood.update(at, w(1000), SIGHTINGS)
    eq(at.hardshipMs, 0, "at the line: not above it")
    local above = Mood.new({ alert = Mood.HARDSHIP_ALERT + 1 })
    Mood.update(above, w(0), SIGHTINGS)
    Mood.update(above, w(1000), SIGHTINGS)
    eq(above.hardshipMs, 1000)
    local noRule = Mood.new({ alert = 90 })
    Mood.update(noRule, w(0), { sightings = true })
    Mood.update(noRule, w(1000), { sightings = true })
    eq(noRule.hardshipMs, 0, "no hardship rule")
  end)
end)

describe("mood: thunder (cautious_smart)", function()
  local CFG = Templates.cautious_smart:configFor()
  local function clap(c, now, n)
    local w = world(now)
    w.weather = { thunder = n }
    c:decide(w)
    return c:mood().alert
  end

  it("each clap raises his alert, up to a point", function()
    local c = child()
    near(clap(c, 0, 1), CFG.thunderAlert)
    near(clap(c, 1, 0), CFG.thunderAlert, "silence")
    near(clap(c, 2, 2), 3 * CFG.thunderAlert)
    near(clap(c, 3, 100), CFG.thunderAlertMax)
  end)

  it("more scared than that already: it changes nothing", function()
    near(clap(child(nil, { alert = CFG.thunderAlertMax + 20 }), 0, 1), CFG.thunderAlertMax + 20)
  end)

  it("a storm alone never makes him scared, nor wears him down", function()
    truthy(CFG.thunderAlertMax < CFG.toneScared and CFG.bodyAlertMax < CFG.toneScared)
    truthy(CFG.thunderAlertMax <= Mood.HARDSHIP_ALERT and CFG.bodyAlertMax <= Mood.HARDSHIP_ALERT)
  end)

  it("the basic child does not mind", function()
    near(clap(child(Templates.basic), 0, 3), 0)
  end)
end)

describe("mood: bodies in sight (cautious_smart)", function()
  local CFG = Templates.cautious_smart:configFor()
  -- ids: the bodies in sight, by the letter; upper case: there, but not in sight.
  local function look(c, now, ids)
    local w = world(now)
    w.bodies = {}
    for id in ids:gmatch("%a") do w.bodies[#w.bodies + 1] = { id = id:lower(), x = 3, y = 3, z = 0, seen = id == id:lower() } end
    c:decide(w)
    return c:mood().alert
  end

  it("each one he had not seen before raises his alert, up to a point", function()
    local c = child()
    near(look(c, 0, ""), 0)
    near(look(c, 1, "aB"), CFG.bodyAlert)
    near(look(c, 2, "ab"), 2 * CFG.bodyAlert)
    near(look(c, 3, "ab"), 2 * CFG.bodyAlert, "the same ones")
    near(look(c, 4, "abcdefghijklmnopqrstuvwxyz"), CFG.bodyAlertMax)
  end)

  it("those there when he came are no shock", function()
    local c = child()
    near(look(c, 0, "ab"), 0)
    near(look(c, 1, "abc"), CFG.bodyAlert)
  end)

  it("more scared than that already: it changes nothing", function()
    local c = child(nil, { alert = 90 })
    look(c, 0, "")
    near(look(c, 1, "a"), 90)
  end)

  it("after much hardship they rattle him less", function()
    local c = child(nil, { hardshipMs = 35 * 60000 })
    look(c, 0, "")
    near(look(c, 1, "a"), 0.8 * CFG.bodyAlert)
  end)

  it("with one in sight he does not calm down below a point", function()
    local function later(alert, ids)
      local c = child(nil, { alert = alert })
      look(c, 0, ids)
      return look(c, Mood.DECAY_MS, ids)
    end
    local hold = CFG.bodyAlertHold
    near(later(hold + 0.5, "a"), hold, "down to it")
    near(later(hold - 5, "a"), hold - 5, "calmer already: he stays so")
    truthy(later(hold, "A") < hold, "none in sight")
    truthy(later(hold + 20, "a") < hold + 20, "more scared: he calms down some")
  end)

  it("the basic child does not mind", function()
    local c = child(Templates.basic, { alert = 5 })
    look(c, 0, "")
    near(look(c, 1, "a"), 5)
    truthy(look(c, Mood.DECAY_MS, "a") < 5)
  end)
end)
