-- Template spec: cautious_smart at home, doing what his mind chose (a wish,
-- Child:wishFor) instead of what the dice say, and how he watches TV: he turns
-- it on, tunes it to the channel he wants, or to one with something on, and
-- leaves it alone when it is someone else's. Now and then, with time to
-- himself, he asks his mind what to do (news: free_time).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local Television = require "COA/domain/Television"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }

local function tv(o)
  local t = { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom", on = false, powered = true, channel = 200,
              channels = { { name = "Triple-N", channel = 200, showing = false }, { name = "PawsTV", channel = 205, showing = true },
                           { name = "TURBO", channel = 204, showing = true } } }
  for k, v in pairs(o or {}) do t[k] = v end
  return t
end

local function layout(...)
  local tvs = { ... }
  if #tvs == 0 then tvs = { tv() } end
  return {
    rooms = { { name = "kitchen", x = 3, y = 3, z = 0 }, { name = "bedroom", x = 15, y = 15, z = 0 } },
    windows = { { x = 10, y = 1, z = 0, faceX = 10.5, faceY = 0, room = "livingroom" } },
    seats = { { x = 8, y = 8, z = 0, room = "livingroom" }, { x = 14, y = 14, z = 0, room = "bedroom" } },
    beds = { { x = 16, y = 16, z = 0, room = "bedroom" } }, tvs = tvs,
  }
end

-- He is at (12, 10), the TV's spot, unless told otherwise; the player is far.
local function world(o)
  o = o or {}
  return { now = o.now or 0, hours = o.hours, hour = o.hour or 12,
           player = { x = o.px or 100.5, y = o.py or 100.5, z = 0, sneaking = false },
           child = { x = o.cx or 12.5, y = o.cy or 10.5, z = 0, walking = o.walking or false, dead = false, panic = 0,
                     room = o.room or "kitchen", path = {} },
           zombies = o.zombies or {}, places = Places.withHome(Places.empty(), HOME), home = o.home or layout(), houseRules = o.rules }
end

local function child(o)
  o = o or {}
  local config = { homeActivities = { { name = o.does or "sit", weight = 1 } } }
  local c = Child.new({ template = Templates.cautious_smart, config = config, random = function() return o.random or 0 end })
  c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  return c
end

local function news(c, type)
  local out = {}
  for _, n in ipairs(c:takeNews()) do if n.type == type then out[#out + 1] = n.data end end
  return out
end

-- Sent to do it, there (he set off, and stands at its spot): the intent, and
-- when that was.
local function doing(c, o)
  o = o or {}
  local t = o.now or 0
  local function w(walking)
    local copy = {}
    for k, v in pairs(o) do copy[k] = v end
    copy.now, copy.walking = t, walking
    return world(copy)
  end
  c:decide(w(false))
  c:decide(w(true))
  return c:decide(w(false))
end

local DEVICE = { kind = "tv", x = 12, y = 8, z = 0 }
local function device(o)
  local d = {}
  for k, v in pairs(DEVICE) do d[k] = v end
  for k, v in pairs(o) do d[k] = v end
  return d
end

describe("home life: what his mind chose", function()
  it("he does that instead of what he was doing", function()
    local c = child()
    c:decide(world())
    eq(c.homeActivity, "sit")
    c:wishFor({ name = "window" })
    eq(c:decide(world()).move, { kind = "goto", x = 10, y = 1, z = 0 })
    eq(c.homeActivity, "window")
  end)

  it("longer than what the dice picked, then he goes back to those", function()
    local c = child({ does = "read" })
    c:wishFor({ name = "sit" })
    doing(c)
    c:decide(world({ now = CFG.chosenMinMs - 1 }))
    eq(c.homeActivity, "sit")
    c:decide(world({ now = CFG.chosenMinMs }))
    c:decide(world({ now = CFG.chosenMinMs + 1 }))
    eq(c.homeActivity, "read")
    eq(c.wish, nil)
  end)

  it("for his roll's share between chosenMinMs and chosenMaxMs", function()
    local c = child({ random = 0.5 })
    c:wishFor({ name = "read" })
    doing(c)
    local half = CFG.chosenMinMs + 0.5 * (CFG.chosenMaxMs - CFG.chosenMinMs)
    eq(c:decide(world({ now = half - 1 })).anim, "read")
    eq(c:decide(world({ now = half })).anim, nil)
  end)

  it("in the room he was told, whatever its case or a part of its name", function()
    local c = child()
    c:wishFor({ name = "sit", room = "Bed" })
    eq(c:decide(world()).move, { kind = "goto", x = 14, y = 14, z = 0 })
  end)

  it("a room's name is taken as it is written", function()
    local home = layout()
    home.seats[2].room = "kid's room (2)"
    local c = child()
    c:wishFor({ name = "sit", room = "(2" })
    eq(c:decide(world({ home = home })).move, { kind = "goto", x = 14, y = 14, z = 0 })
  end)

  it("a room without a place for it: another room", function()
    local c = child()
    c:wishFor({ name = "sit", room = "garage" })
    eq(c:decide(world()).move, { kind = "goto", x = 8, y = 8, z = 0 })
  end)

  it("sent to another room: he goes there", function()
    local c = child()
    c:wishFor({ name = "roam", room = "bedroom" })
    eq(c:decide(world()).move, { kind = "goto", x = 15, y = 15, z = 0 })
  end)

  it("sent to the room he is in: he stays there", function()
    local c = child({ does = "read" })
    c:wishFor({ name = "roam", room = "kitchen" })
    eq(c:decide(world({ room = "kitchen" })).move, nil)
    eq(c.homeActivity, "roam")
  end)

  it("something else to do where he is, while walking: he stops", function()
    local c = child()
    c:decide(world())
    c:wishFor({ name = "roam", room = "kitchen" })
    eq(c:decide(world({ walking = true })).move, { kind = "stop" })
  end)

  it("what the house has no place for is dropped", function()
    local c = child()
    local bare = layout()
    bare.windows = {}
    c:wishFor({ name = "window" })
    c:decide(world({ home = bare }))
    eq(c.homeActivity, "sit")
    eq(c.wish, nil)
  end)

  it("danger comes first; he takes it up again after", function()
    local c = child()
    c:wishFor({ name = "read" })
    doing(c)
    local z = { id = "z", x = 12.5 + CFG.fleeDistance + 2, y = 10.5, z = 0, seen = true }
    c:decide(world({ zombies = { z } }))
    eq(c.homeActivity, "hide")
    c:decide(world({ now = 1000 }))
    eq(c.homeActivity, "read")
  end)

  it("new orders end it", function()
    local c = child()
    c:wishFor({ name = "read" })
    c:order({ kind = "follow" })
    eq(c.wish, nil)
  end)

  it("late at night he stays up for it, then goes to bed", function()
    local c = child()
    local hour = CFG.bedtimeHour + 0.5
    c:wishFor({ name = "read" })
    doing(c, { hour = hour })
    eq(c.homeActivity, "read")
    c:decide(world({ hour = hour, now = CFG.chosenMinMs }))
    c:decide(world({ hour = hour, now = CFG.chosenMinMs + 1 }))
    eq(c.homeActivity, "sleep")
  end)

  it("a nap by day, in a bed; at night it is just going to bed", function()
    local c = child()
    c:wishFor({ name = "sleep" })
    eq(c:decide(world()).move, { kind = "goto", x = 16, y = 16, z = 0 })
    eq(doing(c).posture, "sleep")
    c:decide(world({ hour = CFG.bedtimeHour + 0.5 }))
    eq({ c.homeActivity, c.wish }, { "sleep", nil })
  end)

  it("a nap with no bed in the house: on the ground where he is, for as long as any wish", function()
    local house = layout()
    house.beds, house.seats = {}, {}
    local c = child()
    c:wishFor({ name = "sleep" })
    local i = c:decide(world({ home = house }))
    eq({ i.posture, i.on, i.move, c.homeActivity }, { "sleep", nil, nil, "sleep" })
    i = c:decide(world({ home = house, now = CFG.chosenMinMs - 1 }))
    eq({ i.posture, c.wish and c.wish.name }, { "sleep", "sleep" })
  end)

  it("a rule on the room he goes to counts, not one on the room he leaves", function()
    local function caught(room)
      local c = child()
      c:wishFor({ name = "window" })
      doing(c, { rules = HouseRules.with(nil, { kind = "forbid", text = "keep out", room = room }), px = 13.5, py = 10.5 })
      return #news(c, "broke_rule")
    end
    eq({ caught("livingroom"), caught("kitchen") }, { 1, 0 })
  end)

  it("against a house rule: he is breaking it", function()
    local c = child()
    local rules = HouseRules.with(nil, { kind = "forbid", text = "no TV", activity = "tv" })
    c:wishFor({ name = "tv" })
    doing(c, { rules = rules, px = 13.5, py = 10.5 })
    eq(#news(c, "broke_rule"), 1)
  end)
end)

describe("home life: watching TV", function()
  it("turns it on, and finds a channel with something on", function()
    local c = child({ does = "tv" })
    eq(doing(c).device, device({ on = true, channel = 205 }))
    eq(doing(child({ does = "tv", random = 0.99 })).device.channel, 204, "by the dice")
  end)

  it("what is on now will do", function()
    eq(doing(child({ does = "tv" }), { home = layout(tv({ channel = 204 })) }).device, device({ on = true }))
  end)

  it("the channel his mind wants, by name, whatever is on there; and how loud", function()
    local c = child()
    c:wishFor({ name = "tv", channel = "triple-n", volume = "quiet" })
    eq(doing(c, { home = layout(tv({ channel = 205 })) }).device, device({ on = true, channel = 200, volume = Television.VOLUMES.quiet }))
  end)

  it("a TV without power is no use", function()
    local c = child({ does = "tv" })
    c:decide(world({ home = layout(tv({ powered = false })) }))
    eq(c.homeActivity, "idle")
  end)

  it("the TV that is on, when there are two", function()
    local c = child()
    c:wishFor({ name = "tv" })
    local second = tv({ x = 2, y = 2, spotX = 2, spotY = 4, on = true })
    eq(c:decide(world({ home = layout(tv(), second) })).move, { kind = "goto", x = 2, y = 4, z = 0 })
  end)

  it("one that was on already he leaves as it is, on and tuned", function()
    local c = child({ does = "tv" })
    local home = layout(tv({ on = true }))
    eq(doing(c, { home = home }).device, nil)
    eq(c:decide(world({ now = CFG.tvZapMs, home = home })).device, nil, "nothing on there, but it is not his to change")
    eq(c:decide(world({ now = CFG.homeActivityMinMs, home = home })).device, nil, "nor to turn off")
  end)

  it("asked to change the channel while he watches: he does, where he sits", function()
    local c = child({ does = "tv" })
    doing(c)
    local home = layout(tv({ on = true, channel = 205 }))
    c:wishFor({ name = "tv", channel = "TURBO" })
    local i = c:decide(world({ now = 1, home = home }))
    eq({ i.move, i.posture, i.device }, { nil, "sit", device({ channel = 204 }) })
    eq(c:decide(world({ now = 2, home = home })).device, nil, "once")
    eq(c:decide(world({ now = CFG.homeActivityMinMs, home = home })).posture, "sit")
    eq(c.homeActivity, "tv", "and goes on watching")
    eq(c:decide(world({ now = CFG.chosenMinMs + 1, home = home })).device, device({ on = false }), "he turned it on: he turns it off")
  end)

  it("asked for a channel it does not have: he takes what is on", function()
    local c = child()
    c:wishFor({ name = "tv", channel = "Cartoon Planet" })
    eq(doing(c).device.channel, 205)
  end)

  it("the show is over: he zaps to another, at most every tvZapMs", function()
    local c = child({ does = "tv" })
    doing(c)
    local over = tv({ on = true, channel = 205 })
    over.channels = { { name = "PawsTV", channel = 205, showing = false }, { name = "TURBO", channel = 204, showing = true } }
    eq(c:decide(world({ now = CFG.tvZapMs - 1, home = layout(over) })).device, nil)
    eq(c:decide(world({ now = CFG.tvZapMs, home = layout(over) })).device, device({ channel = 204 }))
    eq(c:decide(world({ now = CFG.tvZapMs + 1, home = layout(over) })).device, nil)
  end)

  it("not away from the channel his mind asked for, nor from a tape", function()
    local silent = { { name = "Triple-N", channel = 200, showing = false }, { name = "TURBO", channel = 204, showing = true } }
    local c = child()
    c:wishFor({ name = "tv", channel = "Triple-N" })
    doing(c)
    eq(c:decide(world({ now = CFG.tvZapMs, home = layout(tv({ on = true, channels = silent })) })).device, nil)
    local d = child({ does = "tv" })
    eq(doing(d, { home = layout(tv({ tape = true })) }).device, device({ on = true }))
    eq(d:decide(world({ now = CFG.tvZapMs, home = layout(tv({ on = true, tape = true })) })).device, nil)
  end)

  it("on a channel that is none of the TV's, he watches on", function()
    local c = child({ does = "tv" })
    doing(c)
    local i = c:decide(world({ now = CFG.tvZapMs, home = layout(tv({ on = true, channel = 999 })) }))
    eq({ i.device, i.say, c.homeActivity }, { nil, nil, "tv" })
  end)

  it("nothing on anywhere: he says so, and does something else", function()
    local c = child({ does = "tv" })
    doing(c)
    local dead = tv({ on = true, channels = { { name = "Triple-N", channel = 200, showing = false } } })
    local i = c:decide(world({ now = CFG.tvZapMs, home = layout(dead) }))
    truthy(i.say)
    eq(i.device, device({ on = false }))
    eq(c:decide(world({ now = CFG.tvZapMs + 1, home = layout(dead) })).move.kind, "goto", "the next activity")
  end)

  it("the player turned it off: he gets up, and leaves it off", function()
    local c = child({ does = "tv" })
    doing(c)
    local i = c:decide(world({ now = CFG.tvZapMs, home = layout(tv({ on = false })) }))
    eq({ i.device, i.say }, { nil, nil })
    eq(c:decide(world({ now = CFG.tvZapMs + 1 })).move.kind, "goto")
  end)

  it("done, with the player there watching: he leaves it on", function()
    local c = child({ does = "tv" })
    doing(c)
    eq(c:decide(world({ now = CFG.homeActivityMinMs, px = 13.5, py = 10.5 })).device, nil)
  end)

  it("off to something else: he turns off what he turned on", function()
    local c = child({ does = "tv" })
    doing(c)
    c:wishFor({ name = "window" })
    local i = c:decide(world({ now = 1, home = layout(tv({ on = true })) }))
    eq({ i.device, i.move.x }, { device({ on = false }), 10 })
  end)

  it("told to turn it off: he goes there, turns it off, and is done", function()
    local c = child()
    local on = layout(tv({ on = true }))
    c:wishFor({ name = "tv_off" })
    eq(c:decide(world({ cx = 5.5, cy = 5.5, home = on })).move, { kind = "goto", x = 12, y = 10, z = 0 })
    c:decide(world({ walking = true, home = on }))
    local i = c:decide(world({ home = on }))
    eq({ i.device, i.posture }, { device({ on = false }), "stand" })
    eq(c.wish, nil)
  end)

  it("told to turn off what is off: nothing to do", function()
    local c = child()
    c:wishFor({ name = "tv_off" })
    c:decide(world())
    eq({ c.homeActivity, c.wish }, { "sit", nil })
  end)
end)

describe("home life: time to himself", function()
  it("he asks his mind what to do: at first, then every freeTimeEveryHours", function()
    local c = child()
    c:decide(world({ hours = 100 }))
    eq(news(c, "free_time"), { {} })
    local function next(now, hours)
      c:decide(world({ now = now, hours = hours })) -- its time is up
      c:decide(world({ now = now, hours = hours })) -- the next one
      return #news(c, "free_time")
    end
    doing(c, { hours = 100 })
    eq(next(CFG.homeActivityMinMs, 100 + CFG.freeTimeEveryHours - 0.1), 0)
    doing(c, { now = CFG.homeActivityMinMs, hours = 100 })
    eq(next(CFG.homeActivityMinMs * 2, 100 + CFG.freeTimeEveryHours), 1)
  end)

  it("not when he has something to do, nor when the game will not say the time", function()
    local c = child()
    c:wishFor({ name = "read" })
    c:decide(world({ hours = 100 }))
    eq(news(c, "free_time"), {})
    local d = child()
    d:decide(world())
    eq(news(d, "free_time"), {})
  end)
end)

describe("home life: what there is to do, for the mind", function()
  it("the activities, the rooms and the TVs", function()
    local c = child()
    eq(c:homeChoices(world()), {
      activities = { "get_food", "read", "roam", "sit", "sleep", "tv", "window" }, rooms = { "bedroom", "kitchen" },
      tvs = { { room = "livingroom", on = false, channel = "Triple-N", showing = { "PawsTV", "TURBO" }, nothing_on = { "Triple-N" } } } })
  end)

  it("two rooms of a name are one", function()
    local house = layout()
    table.insert(house.rooms, { name = "bedroom", x = 1, y = 15, z = 0 })
    eq(child():homeChoices(world({ home = house })).rooms, { "bedroom", "kitchen" })
  end)

  it("only what the house has: a TV without power is none", function()
    local bare = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = { tv({ powered = false }) } }
    eq(child():homeChoices(world({ home = bare })), { activities = { "get_food", "read", "roam", "sit", "sleep" }, rooms = {}, tvs = {} })
  end)

  it("none away from home, nor for the basic child", function()
    eq(child():homeChoices(world({ cx = 50, cy = 50 })), nil)
    eq(Child.new({ random = function() return 0 end }):homeChoices(world()), nil)
  end)
end)

describe("television: which one, and how loud", function()
  it("the one standing exactly there", function()
    local set = tv()
    eq(Television.at({ set }, { x = 12, y = 8, z = 0 }), set)
    for _, other in ipairs({ { x = 1, y = 8, z = 0 }, { x = 12, y = 1, z = 0 }, { x = 12, y = 8, z = 1 } }) do
      eq(Television.at({ set }, other), nil)
    end
  end)
  it("quiet, normal and loud are volumes the game has (0 to 1), each louder", function()
    local v = Television.VOLUMES
    truthy(0 < v.quiet and v.quiet < v.normal and v.normal < v.loud and v.loud <= 1)
  end)
end)

describe("television: channels by name", function()
  local set = tv()
  it("whole, a part, or its number; whatever the case", function()
    eq(Television.named(set, "pawstv").channel, 205)
    eq(Television.named(set, "paws").channel, 205)
    eq(Television.named(set, "the TURBO channel").channel, 204)
    eq(Television.named(set, "204").channel, 204)
    eq(Television.named(set, "xyz"), nil)
    eq(Television.named(set, "triple-n news").channel, 200, "a dash is a dash")
    eq(Television.named({ channels = { { name = "Fun (Kids)", channel = 7 } } }, "(kids").channel, 7, "and a bracket a bracket")
    eq(Television.named({ channels = { { name = "T", channel = 8 } } }, "t v").channel, 8, "from its first letter")
    eq(Television.named(set, ""), nil)
  end)
  it("the exact name before a part of another", function()
    local two = { channels = { { name = "GBC News", channel = 1 }, { name = "GBC", channel = 2 } } }
    eq(Television.named(two, "gbc").channel, 2)
  end)
end)
