-- Template spec: cautious_smart at home, talked to (Child:talkedTo). He comes to
-- the player and stays beside them while they talk; when neither has said
-- anything for talkHoldMs, he goes back to what he was doing.
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq = T.describe, T.it, T.eq

local CFG = Templates.cautious_smart:configFor()
local HOLD = CFG.talkHoldMs
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 30, y2 = 20 } }
local FAR = CFG.followStart + 5 -- from the TV's spot, still in the house

local function tv(o)
  local t = { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom", on = true, powered = true, channel = 205,
              channels = { { name = "PawsTV", channel = 205, showing = true }, { name = "TURBO", channel = 204, showing = true } } }
  for k, v in pairs(o or {}) do t[k] = v end
  return t
end

-- He stands at (12.5, 10.5), the TV's spot; the player dx tiles east of him.
local function world(o)
  o = o or {}
  local x, y = o.x or 12.5, o.y or 10.5
  return { now = o.now or 0, hour = o.hour or 12,
           player = { x = o.px or 12.5 + (o.dx or FAR), y = 10.5, z = o.pz or 0, seen = o.seen ~= false, sneaking = false },
           child = { x = x, y = y, z = 0, walking = o.walking or false, dead = false, panic = 0, room = "livingroom", path = {} },
           zombies = o.zombies or {}, places = Places.withHome(Places.empty(), HOME), houseRules = o.rules,
           home = { rooms = { { name = "kitchen", x = 3, y = 3, z = 0 } }, windows = { { x = 10, y = 1, z = 0, faceX = 10.5, faceY = 0, room = "livingroom" } },
                    seats = {}, beds = { { x = 16, y = 16, z = 0, room = "bedroom" } }, tvs = { o.tv or tv() } } }
end

local function child(does)
  local c = Child.new({ template = Templates.cautious_smart, config = { homeActivities = { { name = does or "tv", weight = 1 } } },
                        random = function() return 0 end })
  c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  return c
end

-- Watching TV since 0 (or what he does), at its spot.
local function busy(does)
  local c = child(does)
  c:decide(world())
  c:decide(world({ walking = true }))
  c:decide(world())
  return c
end

local BESIDE = { x = 12.5 + FAR - 1 }                       -- where he stands by the player
local APPROACH = { kind = "approach", x = math.floor(12.5 + FAR), y = 10, z = 0 }

describe("home life: talked to", function()
  it("he leaves what he is doing, and comes to the player", function()
    local c = busy()
    c:talkedTo(1000)
    local i = c:decide(world({ now = 1000 }))
    eq({ i.move, i.posture, i.gait, c.homeActivity }, { APPROACH, "stand", "walk", "talk" })
  end)

  it("beside them, he stops, faces them, and stays there", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    local i = c:decide(world({ now = 2000, x = BESIDE.x, walking = true }))
    eq({ i.move, i.face }, { { kind = "stop" }, { x = 12.5 + FAR, y = 10.5 } })
    i = c:decide(world({ now = 3000, x = BESIDE.x }))
    eq({ i.move, i.posture }, { nil, "stand" })
  end)

  it("they walk off through the house: he goes along", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    c:decide(world({ now = 3000, x = BESIDE.x }))
    eq(c:decide(world({ now = 5000, x = BESIDE.x, px = 3.5 })).move, { kind = "approach", x = 3, y = 10, z = 0 })
  end)

  it("near on the map but behind a wall, or on another floor: he comes round", function()
    for name, o in pairs({ wall = { seen = false }, floor = { pz = 1 } }) do
      local c = busy()
      c:talkedTo(1000)
      o.now, o.dx = 1000, 1
      eq(c:decide(world(o)).move, { kind = "approach", x = 13, y = 10, z = o.pz or 0 }, name)
    end
  end)

  it("he can't get there: he tries other squares, then waits a while before the next try", function()
    local c = busy()
    c:talkedTo(0)
    c:decide(world())
    c:decide(world({ walking = true }))
    local now = 0
    for n = 1, CFG.stuckAttempts do
      now = now + CFG.stuckMs
      c:talkedTo(now)
      eq(c:decide(world({ now = now, walking = true })).move.attempt, n)
    end
    now = now + CFG.stuckMs
    c:talkedTo(now)
    eq(c:decide(world({ now = now, walking = true })).move, { kind = "stop" })
    c:talkedTo(now + CFG.stuckPauseMs)
    eq(c:decide(world({ now = now + CFG.stuckPauseMs - 1 })).move, nil)
    eq(c:decide(world({ now = now + CFG.stuckPauseMs })).move, APPROACH)
  end)

  it("beside the player already: he stays as he is, and faces them", function()
    local c = busy()
    c:talkedTo(1000)
    for now = 1000, 1002 do
      local i = c:decide(world({ now = now, dx = 1 }))
      eq({ i.move, i.posture, i.face }, { nil, "sit", { x = 13.5, y = 10.5 } })
    end
    eq(c.homeActivity, "tv", "still watching, for the mind")
  end)

  it("beside the player, on his way elsewhere: he stops", function()
    local c = child("window")
    c:decide(world())
    c:talkedTo(1)
    eq(c:decide(world({ now = 1, dx = CFG.followStart, walking = true })).move, { kind = "stop" })
  end)

  it("a zombie about comes first", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000, zombies = { { id = "z", x = 12.5 + CFG.fleeDistance + 2, y = 10.5, z = 0, seen = true } } }))
    eq(c.homeActivity, "hide")
  end)

  it("asleep, or having a nap: he gets up, and after the talk goes back to bed", function()
    local c = child()
    local night = CFG.bedtimeHour + 1
    c:decide(world({ hour = night }))
    c:decide(world({ hour = night, walking = true }))
    eq(c:decide(world({ hour = night })).posture, "sleep")
    c:talkedTo(1000)
    eq(c:decide(world({ hour = night, now = 1000, dx = 1 })).posture, "stand")
    eq(c.homeActivity, "talk")
    eq(c:decide(world({ hour = night, now = 1000 + HOLD })).move, { kind = "goto", x = 16, y = 16, z = 0 })
    c = child()
    c:wishFor({ name = "sleep" })
    c:decide(world())
    c:decide(world({ walking = true }))
    c:decide(world())
    c:talkedTo(1000)
    eq(c:decide(world({ now = 1000, dx = 1 })).posture, "stand")
    c:decide(world({ now = 1001, dx = 1 }))
    eq(c.homeActivity, "talk")
  end)
end)

describe("home life: after the talk", function()
  -- Talked to at 1000, he went to the player.
  local function talked(does, o)
    local c = busy(does)
    c:talkedTo(1000)
    o = o or {}
    o.now = 1000
    c:decide(world(o))
    c:decide(world({ now = 2000, x = BESIDE.x }))
    return c
  end

  it("talkHoldMs without a word, he goes back to what he was doing, for the time it had left", function()
    local c = talked()
    eq(c:decide(world({ now = 1000 + HOLD - 1, x = BESIDE.x })).move, nil)
    eq(c.homeActivity, "talk")
    local back = 1000 + HOLD
    eq(c:decide(world({ now = back, x = BESIDE.x })).move, { kind = "goto", x = 12, y = 10, z = 0 })
    eq(c.homeActivity, "tv")
    c:decide(world({ now = back + 1000, x = BESIDE.x, walking = true }))
    eq(c:decide(world({ now = back + 5000 })).posture, "sit")
    local left = CFG.homeActivityMinMs - 1000
    c:decide(world({ now = back + 5000 + left - 1 }))
    c:decide(world({ now = back + 5000 + left - 1 }))
    eq(c.homeActivity, "tv")
    c:decide(world({ now = back + 5000 + left }))
    eq(c:decide(world({ now = back + 5000 + left })).move.kind, "goto", "the next one")
  end)

  it("each word of the player's, or of his, starts the wait again", function()
    local c = talked()
    c:talkedTo(20000)
    c:decide(world({ now = 20000 + HOLD - 1, x = BESIDE.x }))
    eq(c.homeActivity, "talk")
    c:talkGoesOn(20000 + HOLD - 1)
    c:decide(world({ now = 20000 + HOLD, x = BESIDE.x }))
    eq(c.homeActivity, "talk")
    c:decide(world({ now = 20000 + 2 * HOLD - 1, x = BESIDE.x }))
    eq(c.homeActivity, "tv")
  end)

  it("what he says by himself is no talk: he does not come for it", function()
    local c = busy()
    c:talkGoesOn(1000)
    c:decide(world({ now = 1000 }))
    eq(c.homeActivity, "tv")
    c = talked()
    c:talkGoesOn(1000 + HOLD)
    c:decide(world({ now = 1000 + HOLD, x = BESIDE.x }))
    eq(c.homeActivity, "tv", "nor once it is over")
  end)

  it("beside the player all along: he goes on without getting up", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000, dx = 1 }))
    c:decide(world({ now = 1001, dx = 1 }))
    local i = c:decide(world({ now = 1000 + HOLD, dx = 1 }))
    eq({ i.move, i.posture, i.face }, { nil, "sit", { x = 12.5, y = 8.5 } })
    c:decide(world({ now = CFG.homeActivityMinMs + HOLD - 1, dx = 1 }))
    c:decide(world({ now = CFG.homeActivityMinMs + HOLD - 1, dx = 1 }))
    eq(c.homeActivity, "tv")
    c:decide(world({ now = CFG.homeActivityMinMs + HOLD, dx = 1 }))
    eq(c:decide(world({ now = CFG.homeActivityMinMs + HOLD, dx = 1 })).move.kind, "goto", "the time of the talk does not count")
  end)

  it("he had been on his way: he sets off again", function()
    local c = child("window")
    c:decide(world())
    c:talkedTo(1)
    c:decide(world({ now = 1, dx = 1 }))
    eq(c:decide(world({ now = 1 + HOLD, dx = 1 })).move, { kind = "goto", x = 10, y = 1, z = 0 })
  end)

  it("reading where he was, with no seat: he goes on beside the player", function()
    local i = talked("read"):decide(world({ now = 1000 + HOLD, x = BESIDE.x }))
    eq({ i.move, i.anim }, { nil, "read" })
  end)

  it("the player turned the TV off meanwhile: he does not turn it on again", function()
    local c = talked()
    c:decide(world({ now = 1000 + HOLD, x = BESIDE.x }))
    c:decide(world({ now = 2000 + HOLD, x = BESIDE.x, walking = true }))
    eq(c:decide(world({ now = 3000 + HOLD, tv = tv({ on = false }) })).device, nil)
  end)

  it("a zombie in between: he still goes back to it", function()
    local c = talked()
    c:decide(world({ now = 3000, x = BESIDE.x, zombies = { { id = "z", x = BESIDE.x + CFG.fleeDistance + 2, y = 10.5, z = 0, seen = true } } }))
    c:decide(world({ now = 1000 + HOLD, x = BESIDE.x }))
    eq(c.homeActivity, "tv")
  end)

  it("a danger with no talk, after one, ends what he was doing, as ever", function()
    local c = child("sit")
    c:talkedTo(0)
    c:decide(world({ dx = 1 }))
    c:decide(world({ now = HOLD, dx = 1 }))
    c:decide(world({ now = HOLD + 1, zombies = { { id = "z", x = 12.5 + CFG.fleeDistance + 2, y = 10.5, z = 0, seen = true } } }))
    eq(c.paused, nil)
  end)

  it("breaking a house rule unseen stays his secret, told once, when he is done", function()
    local c = child()
    local rules = HouseRules.with(nil, { kind = "forbid", text = "no TV", activity = "tv" })
    c:wishFor({ name = "tv" })
    c:decide(world({ rules = rules }))
    c:decide(world({ rules = rules, walking = true }))
    c:decide(world({ rules = rules, seen = false }))
    c:talkedTo(1000)
    c:decide(world({ rules = rules, now = 1000 }))
    eq(#c:takeNews(), 0)
  end)
end)

describe("home life: asked to do something while they talk", function()
  it("he goes and does it, however long they go on talking", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    c:wishFor({ name = "window" })
    eq(c:decide(world({ now = 2000, x = BESIDE.x })).move, { kind = "goto", x = 10, y = 1, z = 0 })
    c:talkedTo(3000)
    c:decide(world({ now = 3000, x = BESIDE.x, walking = true }))
    eq(c.homeActivity, "window")
  end)

  it("another talk, later, and he comes; then goes back to it", function()
    local c = busy()
    c:talkedTo(1000)
    c:wishFor({ name = "window" })
    c:decide(world({ now = 1000 }))
    c:decide(world({ now = 2000, walking = true }))
    c:decide(world({ now = 3000, x = 10.5, y = 1.5 }))
    c:talkedTo(1000 + HOLD)
    c:decide(world({ now = 1000 + HOLD, x = 10.5, y = 1.5 }))
    eq(c.homeActivity, "talk")
    eq(c:decide(world({ now = 1000 + 2 * HOLD, x = BESIDE.x })).move, { kind = "goto", x = 10, y = 1, z = 0 })
  end)

  it("another channel, where he sits beside the player: he changes it from there", function()
    local c = busy()
    c:talkedTo(1000)
    c:decide(world({ now = 1000, dx = 1 }))
    c:wishFor({ name = "tv", channel = "TURBO" })
    local i = c:decide(world({ now = 2000, dx = 1 }))
    eq({ i.move, i.posture, i.device }, { nil, "sit", { kind = "tv", x = 12, y = 8, z = 0, channel = 204 } })
  end)

  it("the basic child has no home life: a talk changes nothing", function()
    local c = Child.new({ random = function() return 0 end })
    c:talkedTo(0)
    eq(c:talking(0), false)
  end)

  it("sent to bed at night: he goes at once, and a last word does not get him up", function()
    local c, night = busy(), CFG.bedtimeHour + 1
    c:talkedTo(1000)
    c:decide(world({ now = 1000, hour = night }))
    c:wishFor({ name = "sleep" })
    eq(c:decide(world({ now = 2000, hour = night, x = BESIDE.x })).move, { kind = "goto", x = 16, y = 16, z = 0 })
    c:talkGoesOn(2000)
    eq(c:decide(world({ now = 3000, hour = night, x = BESIDE.x, walking = true })).move, nil)
    c:talkedTo(4000)
    c:decide(world({ now = 4000, hour = night, x = 16.5, y = 16.5 }))
    eq(c:decide(world({ now = 5000, hour = night, x = 16.5, y = 16.5 })).posture, "sleep")
    c:talkedTo(4000 + HOLD)
    c:decide(world({ now = 4000 + HOLD, hour = night, x = 16.5, y = 16.5 }))
    eq(c.homeActivity, "talk", "another talk, later, does")
  end)

  it("done with it: he goes on with his day, until the next word", function()
    local c = busy("sit")
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    c:wishFor({ name = "tv_off" })
    c:decide(world({ now = 2000, x = BESIDE.x }))
    c:decide(world({ now = 3000, walking = true }))
    eq(c:decide(world({ now = 4000 })).device, { kind = "tv", x = 12, y = 8, z = 0, on = false })
    c:decide(world({ now = 5000 }))
    eq(c.homeActivity, "sit")
    c:talkedTo(6000)
    c:decide(world({ now = 6000 }))
    eq(c.homeActivity, "talk")
  end)

  it("there is no place for it: he stays with the player", function()
    local c = busy("sit")
    c:talkedTo(1000)
    c:wishFor({ name = "tv" })
    local w = world({ now = 1000 })
    w.home.tvs = {}
    c:decide(w)
    w.now = 2000
    c:decide(w)
    eq(c.homeActivity, "talk")
  end)

  it("new orders: he follows them at once, until the next word", function()
    local c = busy("sit")
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    c:order({ kind = "stay", x = 5, y = 5, z = 0 })
    eq(c.paused, nil)
    c:talkGoesOn(1500) -- "Okay."
    c:decide(world({ now = 2000, x = BESIDE.x }))
    eq(c.homeActivity, "sit")
    c:talkedTo(3000)
    c:decide(world({ now = 3000, x = BESIDE.x }))
    eq(c.homeActivity, "talk")
  end)
end)

describe("ChildService: a talk at home", function()
  local function nothing() end
  local function setup()
    local g = { snap = world() }
    g.s = ChildService.new({
      world = { snapshot = function() return g.snap end, homeLayout = function() return g.snap.home end },
      body = { exists = function() return true end, adoptLoaded = function() return true end, apply = nothing, say = nothing },
      store = setmetatable({ loadPlaces = function() return { home = HOME, avoid = {} } end, loadOrders = function() return { kind = "stay" } end },
                           { __index = function() return nothing end }),
    }, { template = Templates.cautious_smart, random = function() return 0 end })
    g.s:adoptLoaded()
    function g.at(now) g.snap = world({ now = now, x = BESIDE.x }); g.s:tick(); return g.s:homeActivity() end
    return g
  end

  it("the player talks to him: he comes; his answer keeps him there", function()
    local g = setup()
    g.s:tick()
    g.s:playerTalked()
    eq(g.at(HOLD - 1), "talk")
    g.s:say("Hi!")
    eq(g.at(HOLD), "talk")
    T.truthy(g.at(2 * HOLD - 1) ~= "talk")
  end)

  it("following, and sent to bed: he goes, and the next word does not call him back", function()
    local g = setup()
    g.s:order({ kind = "follow" })
    g.s:tick()
    g.s:playerTalked()
    g.s:doAtHome({ activity = "sleep" })
    eq(g.at(1000), "sleep")
    g.s:playerTalked()
    eq({ g.at(2000), g.at(3000) }, { "sleep", "sleep" })
  end)

  it("before his first look: nothing to go by yet", function()
    local g = setup()
    g.s:say("Hi!")
    g.s:playerTalked()
    eq(g.s.child.talk, nil)
  end)
end)
