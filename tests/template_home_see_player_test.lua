-- Template spec: cautious_smart at home, going to see what the player is up to:
-- beside them for a while, out of the house too, by day, while they are within
-- seePlayerTiles of it. Then home again.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq = T.describe, T.it, T.eq

local CFG = Templates.cautious_smart:configFor()
local BOUNDS = { x1 = 0, y1 = 0, x2 = 30, y2 = 20 }
local EDGE = BOUNDS.x2 + 1 -- the first tile outside, to the east
local OUT = EDGE + CFG.seePlayerTiles -- as far as he goes
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = BOUNDS }
local GO_HOME = { kind = "goto", x = 5, y = 5, z = 0 }

-- He is at (x, 10.5), 12.5 at first; the player at (px, 10.5).
local function world(o)
  o = o or {}
  return { now = o.now or 0, hour = o.hour or 12,
           player = { x = o.px or OUT, y = 10.5, z = 0, seen = true, sneaking = o.sneaking or false },
           child = { x = o.x or 12.5, y = 10.5, z = 0, walking = o.walking or false, dead = false, panic = 0, room = o.room or "livingroom", path = {} },
           zombies = o.zombies or {}, places = o.places or Places.withHome(Places.empty(), HOME), houseRules = o.rules,
           home = { rooms = { { name = "kitchen", x = 3, y = 3, z = 0 } }, windows = {}, seats = {}, beds = o.beds or {}, tvs = {} } }
end

local function approach(x) return { kind = "approach", x = math.floor(x), y = 10, z = 0 } end
local function zombie(x) return { { id = "z", x = x, y = 10.5, z = 0, seen = true } } end

local function child(o)
  local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end,
                        config = { homeActivities = o or { { name = "see_player", weight = 1 } } } })
  c:order({ kind = "stay" })
  return c
end

-- With the player, outside, since 0.
local function out(o)
  local c = child(o)
  c:decide(world())
  c:decide(world({ now = 1000, x = OUT - 1 }))
  return c
end

describe("home life: what is the player up to?", function()
  it("one of the things he does", function()
    local found
    for _, a in ipairs(CFG.homeActivities) do found = found or a.name == "see_player" end
    T.truthy(found)
  end)

  it("he goes to them, stays beside them and watches, for as long as an activity lasts", function()
    local c = child()
    local i = c:decide(world({ px = 25.5 }))
    eq({ i.move, i.posture, c.homeActivity }, { approach(25.5), "stand", "see_player" })
    i = c:decide(world({ now = 1000, x = 24.5, px = 25.5, walking = true }))
    eq({ i.move, i.face }, { { kind = "stop" }, { x = 25.5, y = 10.5 } })
    eq(c:decide(world({ now = 5000, x = 24.5, px = 15.5 })).move, approach(15.5), "they go elsewhere")
    c:decide(world({ now = CFG.homeActivityMinMs - 1, x = 16.5, px = 15.5 }))
    T.truthy(c.bt, "at it")
    c.cfg.homeActivities = { { name = "roam", weight = 1 } }
    c:decide(world({ now = CFG.homeActivityMinMs, x = 16.5, px = 15.5 }))
    eq(c:decide(world({ now = CFG.homeActivityMinMs, x = 16.5, px = 15.5 })).move, { kind = "goto", x = 3, y = 3, z = 0 })
  end)

  it("outside too, up to seePlayerTiles from the house", function()
    eq(child():decide(world()).move, approach(OUT))
    local c = child()
    c:decide(world({ px = OUT + 0.1 }))
    eq(c.homeActivity, "idle", "too far: something else")
  end)

  it("from the house's edge, whichever side; a corner is further", function()
    local p = Places.withHome(Places.empty(), HOME)
    eq(Places.pastHome(p, 5, 5), 0)
    eq(Places.pastHome(p, EDGE, BOUNDS.y2 + 1), 0)
    eq(Places.pastHome(p, EDGE + 4, 5), 4)
    eq(Places.pastHome(p, -4, 5), 4)
    eq(Places.pastHome(p, 5, -4), 4)
    eq(Places.pastHome(p, 5, BOUNDS.y2 + 1 + 4), 4)
    eq(Places.pastHome(p, EDGE + 3, -4), 5)
    eq(Places.pastHome(Places.empty(), 5, 5), nil)
    eq(Places.pastHome(Places.withHome(Places.empty(), { name = "camp", x = 0, y = 0, z = 0 }), 100.5, 0.5), 100)
  end)

  it("not to an area he is to keep out of", function()
    local c = child()
    local places = Places.withAvoid(Places.withHome(Places.empty(), HOME), { name = "shed", x = math.floor(OUT), y = 10, radius = 3 })
    c:decide(world({ places = places }))
    eq(c.homeActivity, "idle")
  end)

  it("sneaking, he sneaks along", function()
    eq(child():decide(world({ sneaking = true })).posture, "crouch")
  end)

  it("they go too far: he walks home, and does something there", function()
    local c = out({ { name = "see_player", weight = 1 }, { name = "read", weight = 1 } })
    c:decide(world({ now = 2000, x = OUT - 1, px = OUT + 1 }))
    local i = c:decide(world({ now = 2100, x = OUT - 1, px = OUT + 1 }))
    eq({ i.move, i.gait, i.posture, c.homeActivity }, { GO_HOME, "walk", "stand", "read" })
    c:decide(world({ now = 3000, x = OUT - 5, px = OUT + 1, walking = true }))
    eq(c:decide(world({ now = 9000, x = 5.5, px = OUT + 1 })).anim, "read")
  end)

  it("night falls: home to bed; by night he does not go out", function()
    local night = CFG.bedtimeHour
    local c = out()
    eq(c:decide(world({ now = 2000, x = OUT - 1, hour = night, beds = { { x = 16, y = 16, z = 0, room = "bedroom" } } })).move,
       { kind = "goto", x = 16, y = 16, z = 0 })
    c = out()
    eq(c:decide(world({ now = 2000, x = OUT - 1, hour = night })).move, GO_HOME, "no bed")
    c = child()
    c:wishFor({ name = "see_player" })
    c:decide(world({ hour = night }))
    eq(c.wish, nil)
    c:wishFor({ name = "see_player" })
    eq(c:decide(world({ hour = night, px = 25.5 })).move, approach(25.5), "in the house he does")
  end)

  it("a zombie about: he runs home, and hides there", function()
    local c = out()
    local z = zombie(OUT - 1 + CFG.fleeDistance + 2)
    local function at(o) o.zombies = z; return c:decide(world(o)) end
    local i = at({ now = 2000, x = OUT - 1 })
    eq({ i.move, i.gait, i.posture }, { GO_HOME, "run", "stand" })
    i = at({ now = 2100, x = OUT - 2, walking = true })
    eq({ i.move, i.gait }, { nil, "run" })
    eq(at({ now = 2000 + CFG.gotoGiveUpMs, x = OUT - 2, walking = true }).move, nil)
    eq(at({ now = 2000 + CFG.gotoGiveUpMs - 1, x = OUT - 2 }).move, nil)
    eq(at({ now = 2000 + CFG.gotoGiveUpMs, x = OUT - 2 }).move, GO_HOME, "stopped on the way: again")
    z = zombie(20.5)
    i = at({ now = 9000, x = 12.5 })
    eq({ i.move.kind, i.posture }, { "hide", "crouch" })
  end)

  it("his orders keep his home's spot, so he comes back whatever happens", function()
    local c = child()
    c:decide(world({ px = 25.5 }))
    eq(c:orders(), { kind = "stay" }, "in the house: no need")
    eq(out():orders(), { kind = "stay", x = 5, y = 5, z = 0 })
    c = child()
    c:order({ kind = "stay", x = 7, y = 8, z = 0 })
    c:decide(world())
    eq(c:orders(), { kind = "stay", x = 7, y = 8, z = 0 }, "a spot of his own")
  end)

  it("told to stay out there: he stays there", function()
    local c = out()
    c:order({ kind = "stay" })
    c:decide(world({ now = 2000, x = OUT - 1 }))
    eq(c:orders().x, math.floor(OUT - 1))
    eq(c.homeActivity, nil)
  end)

  it("forbidden, he keeps in, or not; a room's rule is no matter", function()
    local function does(rule, keeps)
      local c = child()
      c.random = function() return keeps and 0 or 0.999 end
      c:decide(world({ rules = HouseRules.with(nil, rule) }))
      return c.homeActivity
    end
    local rule = { kind = "forbid", text = "stay inside", activity = "see_player" }
    eq(does(rule, true), "idle")
    eq(does(rule, false), "see_player")
    eq(does({ kind = "forbid", text = "not the living room", room = "livingroom" }, true), "see_player")
  end)

  it("his mind can choose it, when they are near enough", function()
    local c = child({ { name = "read", weight = 1 } })
    local function offered(o)
      for _, a in ipairs(c:homeChoices(world(o)).activities) do if a == "see_player" then return true end end
      return false
    end
    eq({ offered(), offered({ px = OUT + 1 }) }, { true, false })
    c:wishFor({ name = "see_player", room = "kitchen" })
    eq(c:decide(world()).move, approach(OUT))
    eq(c:homeChoices(world({ x = OUT - 1 })).activities[1], "read", "outside with them, too: he can be sent in")
    c:wishFor({ name = "read" })
    eq(c:decide(world({ now = 1000, x = OUT - 1 })).move, GO_HOME)
  end)
end)

describe("home life: talked to from outside", function()
  local function answers(o, rule)
    local c = child({ { name = "read", weight = 1 } })
    c:decide(world(o))
    c:talkedTo(0)
    o = o or {}
    o.rules = rule and HouseRules.with(nil, rule)
    c:decide(world(o))
    return c.homeActivity
  end

  it("near the house he comes out; not too far, by night, or when he is to stay in", function()
    eq(answers(), "talk")
    eq(answers({ px = OUT + 1 }), "read")
    eq(answers({ hour = CFG.bedtimeHour }), "sleep")
    local rule = { kind = "forbid", text = "stay inside", activity = "see_player" }
    eq(answers(nil, rule), "read")
    eq(answers({ px = 25.5 }, rule), "talk", "in the house, always")
  end)

  it("then he goes back in, to what he was doing", function()
    local c = child({ { name = "read", weight = 1 } })
    c:decide(world())
    c:talkedTo(1000)
    c:decide(world({ now = 1000 }))
    c:decide(world({ now = 5000, x = OUT - 1 }))
    eq(c.homeActivity, "talk")
    eq(c:decide(world({ now = 1000 + CFG.talkHoldMs, x = OUT - 1 })).move, GO_HOME)
    eq(c.homeActivity, "read")
  end)

  it("with the player already: after the talk he goes on", function()
    local c = out()
    c:talkedTo(2000)
    c:decide(world({ now = 2000, x = OUT - 1 }))
    eq(c.homeActivity, "talk")
    c:decide(world({ now = 2001, x = OUT - 1 }))
    eq(c:decide(world({ now = 2000 + CFG.talkHoldMs, x = OUT - 1 })).move, nil)
    eq(c.homeActivity, "see_player")
  end)
end)
