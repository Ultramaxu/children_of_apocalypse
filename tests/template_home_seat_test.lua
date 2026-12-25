-- Template spec: cautious_smart at home, what he sits and lies on (intent.on).
-- The house's seats and beds are furniture: once there, the intent says which
-- one, and the body gets on it (PZBody). Watching TV he takes a seat that
-- looks at it, if one is near enough.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq = T.describe, T.it, T.eq

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 40, y2 = 40 } }
local NIGHT = CFG.bedtimeHour + 0.5

local TV = { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom" } -- it looks south
local CHAIR = { x = 8, y = 20, z = 0, room = "livingroom" }
local BED = { x = 16, y = 16, z = 0, room = "bedroom" }
local COUCH = { x = 9, y = 24, z = 0, room = "livingroom", back = true }

local function seat(o)
  local s = { x = 12, y = 11, z = 0, room = "livingroom" }
  for k, v in pairs(o or {}) do s[k] = v end
  return s
end

local function world(o)
  return { now = o.now or 0, hour = o.hour or 12,
           player = { x = o.px or 35.5, y = 35.5, z = 0, seen = o.seen or false, sneaking = false },
           child = { x = o.x or 5.5, y = o.y or 5.5, z = 0, walking = o.walking or false, dead = false, panic = 0,
                     room = "livingroom", path = {} },
           zombies = {}, places = Places.withHome(Places.empty(), HOME),
           home = { rooms = {}, windows = {}, seats = o.seats or { CHAIR }, beds = o.beds or { BED }, tvs = { o.tv or TV } } }
end

local function child(does)
  local c = Child.new({ template = Templates.cautious_smart, config = { homeActivities = { { name = does, weight = 1 } } },
                        random = function() return 0 end })
  c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  return c
end

-- Off to it, a tick walking, and there. Returns the first intent and the last.
local function there(c, o)
  local function w(more)
    local all = {}
    for k, v in pairs(o or {}) do all[k] = v end
    for k, v in pairs(more) do all[k] = v end
    return world(all)
  end
  local first = c:decide(w({}))
  local going = c:decide(w({ walking = true }))
  eq(going.on, nil, "on his way he sits on nothing")
  return first, c:decide(w({}))
end

describe("home life: what he sits and lies on", function()
  for _, does in ipairs({ "sit", "read" }) do
    it(does .. ": on the seat he went to", function()
      local c = child(does)
      local off, i = there(c)
      eq(off.move, { kind = "goto", x = 8, y = 20, z = 0 })
      eq({ i.posture, i.on }, { "sit", { kind = "seat", x = 8, y = 20, z = 0 } })
    end)
  end

  it("still on it as his time there ends", function()
    local c = child("sit")
    there(c)
    local i = c:decide(world({ now = CFG.homeActivityMaxMs }))
    eq({ i.posture, i.on }, { "sit", { kind = "seat", x = 8, y = 20, z = 0 } })
  end)

  it("no seat in the house: on the ground where he is", function()
    local i = child("sit"):decide(world({ seats = {} }))
    eq({ i.posture, i.on }, { "sit", nil })
  end)

  it("at night, in the bed", function()
    local off, i = there(child("sit"), { hour = NIGHT })
    eq(off.move, { kind = "goto", x = 16, y = 16, z = 0 })
    eq({ i.posture, i.on }, { "sleep", { kind = "bed", x = 16, y = 16, z = 0 } })
  end)

  it("no bed in the house: he sleeps on the nearest seat with a back", function()
    local far = { x = 30, y = 30, z = 0, room = "den", back = true }
    local off, i = there(child("sit"), { hour = NIGHT, beds = {}, seats = { far, COUCH, CHAIR } })
    eq(off.move, { kind = "goto", x = 9, y = 24, z = 0 })
    eq({ i.posture, i.on }, { "sleep", { kind = "seat", x = 9, y = 24, z = 0 } })
  end)

  it("on his own floor, if there is one", function()
    local upstairs = { x = 6, y = 6, z = 1, room = "den", back = true }
    local off = there(child("sit"), { hour = NIGHT, beds = {}, seats = { upstairs, COUCH } })
    eq(off.move, { kind = "goto", x = 9, y = 24, z = 0 })
  end)

  it("a bed comes first, however near the couch", function()
    local off = there(child("sit"), { hour = NIGHT, x = 9.5, y = 23.5, seats = { COUCH } })
    eq(off.move, { kind = "goto", x = 16, y = 16, z = 0 })
  end)

  it("no bed, and nothing with a back: he sleeps on the ground", function()
    local i = child("sit"):decide(world({ hour = NIGHT, beds = {} }))
    eq({ i.posture, i.on }, { "sleep", nil })
  end)

  it("told to sleep by day: in the bed too", function()
    local c = child("sit")
    c:wishFor({ name = "sleep" })
    local _, i = there(c)
    eq({ i.posture, i.on }, { "sleep", { kind = "bed", x = 16, y = 16, z = 0 } })
  end)

  it("told to nap: the bed, not the couch; the couch when there is no bed, or he is to nap in its room", function()
    local function on(wish, o)
      local c = child("sit")
      c:wishFor(wish)
      local _, i = there(c, o)
      eq(i.posture, "sleep")
      return i.on and i.on.kind
    end
    local both = { seats = { COUCH, CHAIR } }
    eq({ on({ name = "sleep" }, both), on({ name = "sleep", room = "bedroom" }, both),
         on({ name = "sleep", room = "Livingroom" }, both), on({ name = "sleep", room = "kitchen" }, both),
         on({ name = "sleep" }, { beds = {}, seats = { CHAIR, COUCH } }), on({ name = "sleep" }, { beds = {} }) },
       { "bed", "bed", "seat", "bed", "seat", nil })
  end)

  it("looking out of a window or roaming he sits on nothing", function()
    local c = child("roam")
    eq(c:decide(world({})).on, nil)
  end)
end)

describe("home life: talked to on a seat", function()
  local HERE = { x = 8.5, y = 20.5 }

  local function talked(px)
    local c = child("sit")
    there(c, HERE)
    c:talkedTo(1000)
    local function w(now) return world({ now = now, x = HERE.x, y = HERE.y, px = px, seen = true }) end
    return c, w
  end

  it("the player is beside him: he stays on it, tick after tick, and after", function()
    local c = child("sit")
    there(c, HERE)
    c:talkedTo(1000)
    local function w(now)
      local ww = world({ now = now, x = HERE.x, y = HERE.y, px = 9.5, seen = true })
      ww.player.y = HERE.y
      return ww
    end
    for _, now in ipairs({ 1000, 2000, 1000 + CFG.talkHoldMs, 2000 + CFG.talkHoldMs }) do
      local i = c:decide(w(now))
      eq({ i.move, i.posture, i.on }, { nil, "sit", { kind = "seat", x = 8, y = 20, z = 0 } }, "at " .. now)
    end
  end)

  it("the player is elsewhere: up from it, to them", function()
    local c, w = talked(35.5)
    local i = c:decide(w(1000))
    eq({ i.move.kind, i.posture, i.on }, { "approach", "stand", nil })
  end)
end)

describe("home life: a seat to watch TV from", function()
  local function from(seats, tv)
    local off, i = there(child("tv"), { seats = seats, tv = tv })
    return off.move, i
  end
  local SPOT = { kind = "goto", x = 12, y = 10, z = 0 }

  it("in front of it: he sits there, and works it from there", function()
    local move, i = from({ seat() })
    eq(move, { kind = "goto", x = 12, y = 11, z = 0 })
    eq({ i.posture, i.on, i.device }, { "sit", { kind = "seat", x = 12, y = 11, z = 0 },
                                        { kind = "tv", x = 12, y = 8, z = 0, on = true } })
  end)

  it("of two, the nearer to it", function()
    eq(from({ seat({ y = 12 }), seat({ y = 11 }), seat({ y = 13 }) }).y, 11)
  end)

  it("as near as another: the first; off to a side, or right up to it, will do", function()
    eq(from({ seat({ x = 11 }), seat({ x = 13 }) }).x, 11)
    eq(from({ seat({ x = 10 }) }).x, 10)
    local close = { x = 12, y = 8, z = 0, spotX = 12, spotY = 9, room = "livingroom" }
    local _, i = from({ seat({ y = 9 }) }, close)
    eq(i.on, { kind = "seat", x = 12, y = 9, z = 0 })
  end)

  it("a TV that looks east: a seat east of it", function()
    local east = { x = 12, y = 8, z = 0, spotX = 14, spotY = 8, room = "livingroom" }
    local function on(o) return from({ seat(o) }, east).x end
    eq(on({ x = 15, y = 8, faceX = -1, faceY = 0 }), 15)
    eq(on({ x = 15, y = 7 }), 15, "a little to its side")
    eq(on({ x = 10, y = 8 }), 14, "behind it: at its spot")
  end)

  it("none: on the ground, at its spot", function()
    local move, i = from({})
    eq({ move, i.posture, i.on }, { SPOT, "sit", nil })
  end)

  it("none that would do: behind or beside it, too far, in another room, on another floor", function()
    for what, o in pairs({ behind = { y = 7 }, beside = { x = 14, y = 8 }, far = { y = TV.y + CFG.tvSeatTiles + 1 },
                           room = { room = "kitchen" }, floor = { z = 1 } }) do
      eq(from({ seat(o) }), SPOT, what)
    end
    eq(from({ seat({ y = TV.y + CFG.tvSeatTiles }) }).y, TV.y + CFG.tvSeatTiles, "just near enough")
  end)

  it("nor one that looks away from it, or past it", function()
    eq(from({ seat({ faceX = 0, faceY = 1 }) }), SPOT, "away")
    eq(from({ seat({ faceX = 1, faceY = 0 }) }), SPOT, "past")
    eq(from({ seat({ faceX = 0, faceY = -1 }) }).y, 11, "at it")
  end)
end)
