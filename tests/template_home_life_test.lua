-- Template spec: cautious_smart's home life. Staying inside his home, he
-- lives there: by day one activity after another (roam to another room, look
-- out of a window, sit, read, watch TV); at night he sleeps in a bed; a
-- zombie about, he hides in the house. House rules (COA/domain/HouseRules)
-- forbid or favour activities and set his bedtime; he keeps them, mostly
-- (his obedience), and the game hears when he breaks one, seen or not.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()

local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local LAYOUT = {
  rooms = { { name = "kitchen", x = 3, y = 3, z = 0 }, { name = "bedroom", x = 15, y = 15, z = 0 } },
  windows = { { x = 10, y = 1, z = 0, faceX = 10.5, faceY = 0, room = "livingroom" } },
  seats = { { x = 8, y = 8, z = 0, room = "livingroom" } },
  beds = { { x = 16, y = 16, z = 0, room = "bedroom" } },
  tvs = { { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom" } },
}

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    hour = o.hour or 12,
    player = { x = o.px or 100.5, y = o.py or 100.5, z = 0, sneaking = false },
    child = { x = o.cx or 5.5, y = o.cy or 5.5, z = 0, walking = o.walking or false, dead = false, panic = 0,
              room = o.room or "kitchen", path = {} },
    zombies = o.zombies or {},
    places = Places.withHome(Places.empty(), HOME),
    home = o.layout == nil and LAYOUT or (o.layout or nil),
    houseRules = o.rules,
  }
end

local function only(name) return { homeActivities = { { name = name, weight = 1 } } } end

local function child(o)
  o = o or {}
  local r = o.random or 0
  local c = Child.new({ template = Templates.cautious_smart, config = o.config,
                        random = type(r) == "function" and r or function() return r end })
  c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  return c
end

local function rules(...)
  local r = HouseRules.normalize(nil)
  for _, rule in ipairs({ ... }) do r = HouseRules.with(r, rule) end
  return r
end

-- Walk to (x, y): a tick walking there, then one standing there. Returns the
-- intent of the second.
local function arrive(c, x, y, o)
  o = o or {}
  local function w(walking)
    local ww = world({ now = o.now or 0, hour = o.hour, cx = x + 0.5, cy = y + 0.5, walking = walking,
                       rules = o.rules, px = o.px, py = o.py, room = o.room })
    return ww
  end
  c:decide(w(true))
  return c:decide(w(false))
end

local function news(c, type)
  local out = {}
  for _, n in ipairs(c:takeNews()) do if n.type == type then out[#out + 1] = n.data end end
  return out
end

describe("cautious_smart home life: by day", function()
  it("staying at home, he goes off to an activity instead of hiding", function()
    local c = child({ config = only("tv") })
    eq(c:decide(world()).move, { kind = "goto", x = 12, y = 10, z = 0 })
    eq(c.homeActivity, "tv")
  end)

  it("there, he sits facing the TV and turns it on", function()
    local c = child({ config = only("tv") })
    c:decide(world())
    local i = arrive(c, 12, 10)
    eq(i.posture, "sit")
    eq(i.face, { x = 12.5, y = 8.5 })
    eq(i.device, { kind = "tv", x = 12, y = 8, z = 0, on = true })
  end)

  it("when its time is up he turns it off and picks the next one", function()
    local c = child({ config = only("tv") })
    c:decide(world())
    arrive(c, 12, 10)
    local done = c:decide(world({ now = CFG.homeActivityMinMs, cx = 12.5, cy = 10.5 }))
    eq(done.device, { kind = "tv", x = 12, y = 8, z = 0, on = false })
    eq(c:decide(world({ now = CFG.homeActivityMinMs + 1 })).move,
       { kind = "goto", x = 12, y = 10, z = 0 }, "the next activity")
  end)

  it("roams to another room than the one he is in", function()
    local c = child({ config = only("roam") })
    eq(c:decide(world({ room = "kitchen" })).move, { kind = "goto", x = 15, y = 15, z = 0 })
    local i = arrive(c, 15, 15, { room = "bedroom" })
    eq(i.posture, "stand")
  end)

  it("looks out of a window", function()
    local c = child({ config = only("window") })
    eq(c:decide(world()).move, { kind = "goto", x = 10, y = 1, z = 0 })
    local i = arrive(c, 10, 1)
    eq(i.posture, "stand")
    eq(i.face, { x = 10.5, y = 0 })
  end)

  it("reads, sitting", function()
    local c = child({ config = only("read") })
    eq(c:decide(world()).move, { kind = "goto", x = 8, y = 8, z = 0 }, "to a seat")
    local i = arrive(c, 8, 8)
    eq(i.posture, "sit")
    eq(i.anim, "read")
  end)

  it("with nowhere to go for it, does it where he is", function()
    local c = child({ config = only("read") })
    local i = c:decide(world({ layout = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {} } }))
    eq(i.move, nil)
    eq(i.posture, "sit")
    eq(i.anim, "read")
  end)

  it("skips what the house does not have", function()
    local c = child({ config = { homeActivities = { { name = "tv", weight = 1 }, { name = "read", weight = 1 } } } })
    c:decide(world({ layout = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {} } }))
    eq(c.homeActivity, "read")
  end)

  it("a gave-up walk still ends in the activity, where he is", function()
    local c = child({ config = only("read") })
    c:decide(world({ now = 0 }))
    local i = c:decide(world({ now = CFG.gotoGiveUpMs }))
    eq(i.posture, "sit")
  end)
end)

describe("cautious_smart home life: not at home, or not yet known", function()
  it("staying away from home, he hides as always", function()
    local c = child()
    c:order({ kind = "stay", x = 50, y = 50, z = 0 })
    eq(c:decide(world({ cx = 50.5, cy = 50.5 })).move.kind, "hide")
  end)

  it("at home without its layout, he hides as always", function()
    local c = child()
    eq(c:decide(world({ layout = false })).move.kind, "hide")
  end)
end)

describe("cautious_smart home life: danger", function()
  it("a zombie about (not close enough to flee): he hides in the house, crouched", function()
    local c = child({ config = only("tv") })
    c:decide(world())
    local z = { id = "z", x = 5.5 + CFG.fleeDistance + 2, y = 5.5, z = 0, seen = true }
    local i = c:decide(world({ zombies = { z } }))
    eq(i.move, { kind = "hide", x = 5, y = 5, z = 0, radius = CFG.stayRadius })
    eq(i.posture, "crouch")
  end)
end)

describe("cautious_smart home life: night", function()
  it("from his bedtime he goes to bed and sleeps there", function()
    local c = child()
    local hour = CFG.bedtimeHour + 0.5
    eq(c:decide(world({ hour = hour })).move, { kind = "goto", x = 16, y = 16, z = 0 })
    eq(c.homeActivity, "sleep")
    eq(arrive(c, 16, 16, { hour = hour }).posture, "sleep")
  end)

  it("sleeps until he wakes up", function()
    local c = child()
    eq(c:decide(world({ hour = CFG.wakeHour - 1 })).move, { kind = "goto", x = 16, y = 16, z = 0 })
    local d = child({ config = only("read") })
    d:decide(world({ hour = CFG.wakeHour }))
    eq(d.homeActivity, "read")
  end)

  it("no bed: he sleeps where he is", function()
    local c = child()
    local i = c:decide(world({ hour = CFG.bedtimeHour, layout = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {} } }))
    eq(i.move, nil)
    eq(i.posture, "sleep")
  end)
end)

describe("cautious_smart home life: bedtime, with the TV he turned on still on", function()
  local NIGHT, ON = CFG.bedtimeHour, { { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom", on = true } }
  local TV_OFF = { kind = "tv", x = 12, y = 8, z = 0, on = false }
  local function at(x, y, o)
    o = o or {}
    o.cx, o.cy, o.hour = x + 0.5, y + 0.5, o.hour or NIGHT
    o.layout = {}
    for k, v in pairs(LAYOUT) do o.layout[k] = v end
    o.layout.tvs = o.tvs or ON
    return world(o)
  end
  -- Watching it since before his bedtime; he turned it on, unless it was on already.
  local function watching(tvs)
    local c = child({ config = only("tv") })
    c:decide(world())
    c:decide(at(12, 10, { hour = 12, walking = true }))
    c:decide(at(12, 10, { hour = 12, tvs = tvs or LAYOUT.tvs }))
    return c
  end

  it("he turns it off, then goes to bed", function()
    local c = watching()
    eq(c:decide(at(12, 10)).device, nil)
    eq(c:decide(at(12, 10)).move, { kind = "goto", x = 12, y = 10, z = 0 })
    c:decide(at(12, 10, { walking = true }))
    eq(c:decide(at(12, 10)).device, TV_OFF)
    eq(c:decide(at(12, 10)).move, { kind = "goto", x = 16, y = 16, z = 0 }, "though the TV is read as on a while longer")
    eq(c.homeActivity, "sleep")
  end)

  it("sent to bed in a talk: the same, and in the morning he does not go back to it", function()
    local c = watching()
    c:talkedTo(0)
    c:decide(at(12, 10, { px = 1.5, py = 1.5 }))
    c:wishFor({ name = "sleep" })
    c:decide(at(12, 10, { px = 1.5, py = 1.5 }))
    c:decide(at(12, 10, { px = 1.5, py = 1.5 }))
    eq({ c.homeActivity, c.paused }, { "tv_off", nil })
    c:decide(at(12, 10, { walking = true }))
    eq(c:decide(at(12, 10)).device, TV_OFF)
    eq(c:decide(at(12, 10)).move, { kind = "goto", x = 16, y = 16, z = 0 })
  end)

  it("what he was at when the talk came, breaking a rule unseen, is still his secret", function()
    local r = rules({ kind = "forbid", text = "no TV", activity = "tv" })
    local c = child({ config = only("tv") })
    c:wishFor({ name = "tv" })
    c:decide(world({ rules = r }))
    c:decide(world({ rules = r, cx = 12.5, cy = 10.5, walking = true }))
    c:decide(world({ rules = r, cx = 12.5, cy = 10.5 }))
    c:talkedTo(0)
    c:decide(world({ rules = r, cx = 12.5, cy = 10.5, px = 1.5, py = 1.5 }))
    c:takeNews()
    c:wishFor({ name = "sleep" })
    c:decide(at(12, 10, { rules = r }))
    eq(news(c, "rule_secret"), { { id = "r1", rule = "no TV", activity = "tv" } })
  end)

  it("not while the player watches it", function()
    local d = CFG.tvSeatTiles
    local c = watching()
    eq(c:decide(at(12, 10, { px = 12 + d, py = 8 })).move, { kind = "goto", x = 16, y = 16, z = 0 }, "watching")
    c = watching()
    c:decide(at(12, 10, { px = 12 + d + 0.1, py = 8 }))
    c:decide(at(12, 10, { px = 12 + d + 0.1, py = 8 }))
    eq(c.homeActivity, "tv_off", "too far to watch")
    c = watching()
    local up = at(12, 10, { px = 12, py = 8 })
    up.player.z = 1
    c:decide(up)
    c:decide(up)
    eq(c.homeActivity, "tv_off", "upstairs")
  end)

  it("not one that was on before he came, nor one that is off or gone", function()
    local c = watching(ON)
    eq(c:decide(at(12, 10)).move, { kind = "goto", x = 16, y = 16, z = 0 }, "someone else's")
    c = watching()
    eq(c:decide(at(12, 10, { tvs = LAYOUT.tvs })).move, { kind = "goto", x = 16, y = 16, z = 0 }, "off")
    c = watching()
    eq(c:decide(at(12, 10, { tvs = {} })).move, { kind = "goto", x = 16, y = 16, z = 0 }, "gone")
  end)

  it("nor one he turned off, or somebody else did, and that is on again", function()
    local c = watching()
    c:decide(at(12, 10, { now = CFG.homeActivityMinMs, hour = 12 }))
    eq(c:decide(at(12, 10, { now = CFG.homeActivityMinMs + 1 })).move, { kind = "goto", x = 16, y = 16, z = 0 })
    c = watching()
    local off = { { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom", on = false } }
    c:decide(at(12, 10, { now = CFG.tvZapMs, hour = 12, tvs = off }))
    eq(c:decide(at(12, 10, { now = CFG.tvZapMs + 1 })).move, { kind = "goto", x = 16, y = 16, z = 0 })
  end)
end)

describe("cautious_smart home life: house rules", function()
  local BED_AT_8 = { kind = "bedtime", text = "bed by 8", at = 20 }

  it("a bedtime rule he keeps: in bed at that hour", function()
    local c = child({ random = 0 })
    eq(c:decide(world({ hour = 20.1, rules = rules(BED_AT_8) })).move, { kind = "goto", x = 16, y = 16, z = 0 })
  end)

  it("a bedtime rule he breaks: he stays up a while longer", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules(BED_AT_8)
    c:decide(world({ hour = 20.1, rules = r }))
    eq(c.homeActivity, "read", "still up")
    local late = 20 + 0.99 * CFG.lateMaxMinutes / 60
    c:decide(world({ hour = late + 0.01, rules = r }))
    eq(c.homeActivity, "sleep", "but not all night")
  end)

  it("a bedtime just before midnight: as much longer, past midnight", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules({ kind = "bedtime", text = "bed before midnight", at = 24 - 0.01 })
    c:decide(world({ hour = 24 - 0.005, rules = r }))
    local late = 0.99 * CFG.lateMaxMinutes / 60
    c:decide(world({ hour = late - 0.02, rules = r }))
    eq(c.homeActivity, "read", "still up")
    c:decide(world({ hour = late, rules = r }))
    eq(c.homeActivity, "sleep")
  end)

  it("staying up against the rule, seen by the player, is news", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules(BED_AT_8)
    c:decide(world({ hour = 20.1, rules = r }))
    c:takeNews()
    c:decide(world({ hour = 20.2, rules = r, px = 6.5, py = 5.5 }))
    eq(news(c, "broke_rule"), { { id = "r1", rule = "bed by 8", activity = "sleep", caught = true } })
  end)

  it("staying up against the rule unseen, then off to bed: his secret", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules(BED_AT_8)
    c:decide(world({ hour = 20.1, rules = r }))
    c:decide(world({ hour = 21.5, rules = r }))
    eq(news(c, "rule_secret"), { { id = "r1", rule = "bed by 8", activity = "sleep" } })
  end)

  it("his activity is only his home life's: away from home, none", function()
    local c = child({ config = only("read") })
    c:decide(world())
    eq(c.homeActivity, "read")
    c:order({ kind = "follow" })
    c:decide(world())
    eq(c.homeActivity, nil)
  end)

  it("a forbidden activity he keeps away from", function()
    local c = child({ random = 0, config = { homeActivities = { { name = "tv", weight = 1 }, { name = "read", weight = 1 } } } })
    c:decide(world({ hour = 13, rules = rules({ kind = "forbid", text = "no TV at lunch", activity = "tv", from = 12, to = 14 }) }))
    eq(c.homeActivity, "read")
  end)

  it("a forbidden room he keeps out of", function()
    local c = child({ random = 0, config = only("roam") })
    c:decide(world({ room = "kitchen", rules = rules({ kind = "forbid", text = "not in my bedroom", room = "Bedroom" }) }))
    eq(c.homeActivity, "idle", "nothing else to do: he idles where he is")
  end)

  it("a forbidden activity he does anyway: unseen, it is his secret", function()
    local c = child({ random = 0.99, config = only("tv") })
    local r = rules({ kind = "forbid", text = "no TV", activity = "tv" })
    c:decide(world({ rules = r }))
    eq(c.homeActivity, "tv")
    arrive(c, 12, 10, { rules = r })
    eq(news(c, "broke_rule"), {}, "nobody saw")
    c:decide(world({ now = CFG.homeActivityMaxMs, cx = 12.5, cy = 10.5, rules = r }))
    eq(news(c, "rule_secret"), { { id = "r1", rule = "no TV", activity = "tv" } })
  end)

  it("seen doing it, once", function()
    local c = child({ random = 0.99, config = only("tv") })
    local r = rules({ kind = "forbid", text = "no TV", activity = "tv" })
    c:decide(world({ rules = r }))
    arrive(c, 12, 10, { rules = r, px = 13.5, py = 10.5 })
    eq(news(c, "broke_rule"), { { id = "r1", rule = "no TV", activity = "tv", caught = true } })
    c:decide(world({ now = 1, cx = 12.5, cy = 10.5, rules = r, px = 13.5, py = 10.5 }))
    eq(news(c, "broke_rule"), {}, "once")
    c:decide(world({ now = CFG.homeActivityMaxMs, cx = 12.5, cy = 10.5, rules = r }))
    eq(news(c, "rule_secret"), {}, "no secret: he was seen")
  end)

  it("low hope makes him less obedient", function()
    local r = rules({ kind = "forbid", text = "keep away from the windows", activity = "window" })
    local roll = CFG.obedience - CFG.lowHopeObedienceDrop / 2
    local c = child({ random = roll, config = only("window") })
    c:decide(world({ rules = r }))
    eq(c.homeActivity, "idle", "keeps the rule")
    local d = child({ random = roll, config = only("window") })
    d.moodData.hope = CFG.lowHope - 1
    d:decide(world({ rules = r }))
    eq(d.homeActivity, "window", "breaks it")
  end)

  it("how willing he is, for the mind: his obedience, lower with low hope", function()
    local c = child()
    eq(c:obedience(), CFG.obedience)
    c.moodData.hope = CFG.lowHope - 1
    eq(c:obedience(), CFG.obedience - CFG.lowHopeObedienceDrop)
    eq(Child.new({ random = function() return 0 end }):obedience(), nil, "the basic child has none")
  end)

  it("a preferred activity comes up more often", function()
    local two = { homeActivities = { { name = "read", weight = 1 }, { name = "sit", weight = 1 } } }
    local c = child({ random = 0.5, config = two })
    c:decide(world({ hour = 15 }))
    eq(c.homeActivity, "sit", "even odds: the second half")
    local d = child({ random = 0.5, config = two })
    d:decide(world({ hour = 15, rules = rules({ kind = "prefer", text = "read in the afternoon", activity = "read",
                                                from = 14, to = 17 }) }))
    eq(d.homeActivity, "read")
  end)
end)

describe("cautious_smart obedience: edges", function()
  it("hope at the line is not low", function()
    local c = child()
    c.moodData.hope = CFG.lowHope
    eq(c:obedience(), CFG.obedience)
  end)

  it("a roll equal to his obedience breaks the rule (he keeps it below)", function()
    local r = rules({ kind = "forbid", text = "no TV", activity = "tv" })
    local c = child({ random = CFG.obedience, config = only("tv") })
    c:decide(world({ rules = r }))
    eq(c.homeActivity, "tv")
  end)

  it("the player exactly caughtDistance away sees him", function()
    local c = child({ random = 0.99, config = only("tv") })
    local r = rules({ kind = "forbid", text = "no TV", activity = "tv" })
    c:decide(world({ rules = r }))
    arrive(c, 12, 10, { rules = r, px = 12.5 + CFG.caughtDistance, py = 10.5 })
    eq(#news(c, "broke_rule"), 1)
  end)
end)

describe("cautious_smart home life: edges", function()
  local T0 = 100000
  local EMPTY = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {} }

  it("hiding in the house, he goes to his spot once", function()
    local c = child({ config = only("tv") })
    local zz = { id = "z", x = 5.5 + CFG.fleeDistance + 2, y = 5.5, z = 0, seen = true }
    eq(c:decide(world({ zombies = { zz } })).move.kind, "hide")
    eq(c:decide(world({ now = 1, zombies = { zz } })).move, nil)
  end)

  it("without the hour of the day, it is never night", function()
    local c = child({ config = only("read") })
    local ww = world()
    ww.hour = nil
    c:decide(ww)
    eq(c.homeActivity, "read")
  end)

  it("with no bedtime rule he goes to bed at his own bedtime, whatever the dice", function()
    local c = child({ random = 0.99 })
    c:decide(world({ hour = CFG.bedtimeHour + 0.01 }))
    eq(c.homeActivity, "sleep")
  end)

  it("breaking bedtime, he stays up for his roll's share of lateMaxMinutes, no less", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules({ kind = "bedtime", text = "bed by 8", at = 20 })
    c:decide(world({ hour = 20.1, rules = r }))
    c:decide(world({ hour = 20 + 0.99 * CFG.lateMaxMinutes / 60 - 0.01, rules = r }))
    eq(c.homeActivity, "read", "still up")
  end)

  it("his secret about bedtime is told once", function()
    local c = child({ random = 0.99, config = only("read") })
    local r = rules({ kind = "bedtime", text = "bed by 8", at = 20 })
    c:decide(world({ hour = 20.1, rules = r }))
    c:decide(world({ hour = 21.5, rules = r }))
    c:takeNews()
    c:decide(world({ now = 1, hour = 21.6, rules = r }))
    eq(news(c, "rule_secret"), {})
  end)

  it("a TV is watched from its spot, or from where it stands without one", function()
    local layout = { rooms = {}, windows = {}, seats = {}, beds = {},
                     tvs = { { x = 12, y = 8, z = 0, spotX = 14, spotY = 10, room = "livingroom" } } }
    local c = child({ config = only("tv") })
    eq(c:decide(world({ layout = layout })).move, { kind = "goto", x = 14, y = 10, z = 0 })
    local bare = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = { { x = 12, y = 8, z = 0, room = "den" } } }
    local d = child({ config = only("tv") })
    eq(d:decide(world({ layout = bare })).move, { kind = "goto", x = 12, y = 8, z = 0 })
  end)

  it("with no seat, he sits where he is", function()
    local c = child({ config = only("sit") })
    local i = c:decide(world({ layout = EMPTY }))
    eq(i.move, nil)
    eq(i.posture, "sit")
  end)

  it("picks among several places by the dice", function()
    local two = { rooms = {}, windows = {}, beds = {}, tvs = {},
                  seats = { { x = 8, y = 8, z = 0, room = "a" }, { x = 9, y = 2, z = 0, room = "b" } } }
    eq(child({ random = 0, config = only("sit") }):decide(world({ layout = two })).move.x, 8, "the first")
    eq(child({ random = 0.6, config = only("sit") }):decide(world({ layout = two })).move.x, 9, "the second")
  end)

  it("a favoured activity's odds are multiplied; the others' are not", function()
    local two = { homeActivities = { { name = "read", weight = 1 }, { name = "sit", weight = 1 } } }
    local c = child({ random = 0.7, config = two })
    c:decide(world({ hour = 15, rules = rules({ kind = "prefer", text = "read", activity = "read", from = 14, to = 17 }) }))
    eq(c.homeActivity, "read")
  end)

  it("walking to it takes as long as it takes: not there before he set off", function()
    local c = child({ config = only("tv") })
    c:decide(world({ now = T0 }))
    local i = c:decide(world({ now = T0 + 1 }))
    eq(i.posture, "stand", "still on his way")
    eq(i.device, nil)
  end)

  it("an activity lasts its roll's share between min and max", function()
    local c = child({ random = 0.5, config = only("read") })
    c:decide(world({ now = T0, layout = EMPTY }))
    local half = CFG.homeActivityMinMs + 0.5 * (CFG.homeActivityMaxMs - CFG.homeActivityMinMs)
    eq(c:decide(world({ now = T0 + half - 1, layout = EMPTY })).anim, "read", "still reading")
    eq(c:decide(world({ now = T0 + half, layout = EMPTY })).anim, nil, "done")
  end)

  it("as an activity ends he is still in its posture", function()
    local c = child({ config = only("tv") })
    c:decide(world())
    arrive(c, 12, 10)
    eq(c:decide(world({ now = CFG.homeActivityMaxMs, cx = 12.5, cy = 10.5 })).posture, "sit")
  end)

  it("to bed on his own floor, even with a nearer one on another floor", function()
    local beds = { rooms = {}, windows = {}, seats = {}, tvs = {},
                   beds = { { x = 5, y = 6, z = 1, room = "up" }, { x = 15, y = 15, z = 0, room = "down" } } }
    local c = child()
    eq(c:decide(world({ hour = CFG.bedtimeHour + 0.5, layout = beds })).move, { kind = "goto", x = 15, y = 15, z = 0 })
  end)

  it("on his way to bed he is still standing", function()
    local c = child()
    local hour = CFG.bedtimeHour + 0.5
    c:decide(world({ hour = hour }))
    local ww = world({ now = 1, hour = hour, walking = true })
    eq(c:decide(ww).posture, "stand")
  end)
end)
