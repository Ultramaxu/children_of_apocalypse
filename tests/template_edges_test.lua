-- Template spec: cautious_smart at the edges of his settings (found by
-- mutation testing, tools/mutate_lua.py): what happens exactly at each
-- distance and time, and what he does only once.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CS = Templates.cautious_smart
local CFG = CS:configFor()
local T0 = 100000 -- start late, so "since" and "until" differ from plain times

local function oneOf(line, key)
  for _, l in ipairs(CS.LINES[key]) do if l == line then return true end end
  return false
end

-- Child at (0.5, 0.5), player at (10.5, 0.5) unless told.
local function world(now, o)
  o = o or {}
  return {
    now = now,
    player = { x = o.px or 10.5, y = o.py or 0.5, z = 0, sneaking = false },
    child = { x = o.cx or 0.5, y = o.cy or 0.5, z = 0, walking = o.walking or false, dead = false,
              panic = o.panic or 0, hearing = o.hearing, hurt = {} },
    zombies = o.zombies or {},
    places = o.places,
  }
end

local function z(x, targets, y) return { id = "z" .. x, x = x, y = y or 0.5, z = 0, seen = true, targetsChild = targets or false } end

local function child(order, random, config)
  local c = Child.new({ template = CS, config = config, random = random or function() return 0.5 end })
  c:order(order or { kind = "follow" })
  return c
end

local function rolls(...)
  local values, i = { ... }, 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

describe("cautious_smart edges: a fight while following", function()
  it("a zombie at exactly fleeDistance starts it", function()
    local c = child()
    local i = c:decide(world(T0, { zombies = { z(0.5 + CFG.fleeDistance) } }))
    eq(i.move.kind, "flee")
    truthy(c.fight, "a fight episode, not a plain flee")
  end)

  it("a zombie at exactly fightRadius from the player keeps it going; past it, it is over", function()
    local c = child()
    c:decide(world(T0, { zombies = { z(3.5) } }))
    local i = c:decide(world(T0 + 1000, { zombies = { z(10.5 + CFG.fightRadius) } })) -- beyond the player
    eq(i.face, { x = 10.5, y = 0.5 }, "watching")
    eq(i.move, { kind = "stop" })
    local over = c:decide(world(T0 + 2000, { zombies = { z(10.5 + CFG.fightRadius + 0.01) } }))
    eq(over.move, nil, "over: waiting before he asks")
  end)

  it("looking behind him is away from the player, on both axes", function()
    local c = child()
    c:decide(world(T0, { zombies = { z(3.5) }, py = 4.5 }))
    local near = { z(10.5, false, 4.5) }
    c:decide(world(T0 + 1000, { zombies = near, py = 4.5 }))                  -- starts watching
    local back = T0 + 1000 + CFG.watchCycleMs - CFG.lookBackMs                  -- exactly when he looks back
    eq(c:decide(world(back - 1, { zombies = near, py = 4.5 })).face, { x = 10.5, y = 4.5 }, "not yet")
    eq(c:decide(world(back, { zombies = near, py = 4.5 })).face, { x = -9.5, y = -3.5 })
  end)

  it("with evadeCries, cries out once as he gets away, however long it takes", function()
    local c = child(nil, nil, { evadeCries = true })
    truthy(oneOf(c:decide(world(T0, { zombies = { z(3.5) } })).say, "scared"))
    for t = T0 + 1000, T0 + 2 * CFG.scaredCooldownMs, 1000 do
      eq(c:decide(world(t, { zombies = { z(3.5) } })).say, nil, "at " .. t)
    end
  end)

  it("with evadeCries, cries out again at exactly scaredCooldownMs, not before", function()
    local function secondCry(after)
      local c = child(nil, nil, { evadeCries = true })
      c:decide(world(T0, { zombies = { z(3.5) } }))
      c:decide(world(T0 + 1, { zombies = { z(9.5) } }))                     -- watching
      return c:decide(world(T0 + after, { zombies = { z(2.5) } })).say
    end
    eq(secondCry(CFG.scaredCooldownMs - 1), nil)
    truthy(oneOf(secondCry(CFG.scaredCooldownMs), "scared"))
  end)

  it("targeted at exactly escapeSprintDistance: he sprints", function()
    local c = child()
    c:decide(world(T0, { zombies = { z(3.5) } }))
    eq(c:decide(world(T0 + 1000, { zombies = { z(0.5 + CFG.escapeSprintDistance, true) } })).move.kind, "flee")
  end)

  it("escaping, he aims at once, then re-aims every fleeRepathMs", function()
    local c = child()
    local d = (CFG.fleeDistance + CFG.escapeSprintDistance) / 2
    c:decide(world(0, { zombies = { z(3.5) } }))
    eq(c:decide(world(0, { zombies = { z(0.5 + d, true) } })).move.kind, "flee", "at once, even at time 0")
    eq(c:decide(world(1, { zombies = { z(0.5 + d, true) } })).move, nil, "not again so soon")
    eq(c:decide(world(CFG.fleeRepathMs, { zombies = { z(0.5 + d, true) } })).move.kind, "flee", "re-aims")
  end)

  it("taking cover, he goes there once", function()
    local c = child()
    local far = 0.5 + CFG.escapeSprintDistance + 1
    c:decide(world(T0, { zombies = { z(3.5) } }))
    eq(c:decide(world(T0 + 1000, { zombies = { z(far, true) } })).move.kind, "hide")
    eq(c:decide(world(T0 + 2000, { zombies = { z(far, true) } })).move, nil)
  end)

  it("an escape cut short by a zombie within reach: targeted again, he calls for help again", function()
    local c = child(nil, nil, { evadeCries = true })
    local far = 0.5 + CFG.escapeSprintDistance + 1
    c:decide(world(T0, { zombies = { z(3.5) } }))
    c:decide(world(T0 + 1000, { zombies = { z(far, true) } }))               -- help
    c:decide(world(T0 + 2000, { zombies = { z(2.5) } }))                     -- sprints away
    truthy(oneOf(c:decide(world(T0 + 3000, { zombies = { z(far, true) } })).say, "help"))
  end)
end)

describe("cautious_smart edges: fleeing (not following)", function()
  local STAY = { kind = "stay", x = 0, y = 0, z = 0 }

  it("starts at exactly fleeDistance, ends at exactly fleeSafeDistance", function()
    local c = child(STAY)
    eq(c:decide(world(T0, { zombies = { z(0.5 + CFG.fleeDistance) } })).move.kind, "flee")
    eq(c:decide(world(T0 + 1, { zombies = { z(0.5 + CFG.fleeSafeDistance - 0.01) } })).gait, CFG.evadeGait, "still fleeing")
    eq(c:decide(world(T0 + 2, { zombies = { z(0.5 + CFG.fleeSafeDistance) } })).gait, "walk", "safe")
  end)

  it("re-aims every fleeRepathMs, while the zombie is within fleeDistance", function()
    local c = child(STAY)
    c:decide(world(T0, { zombies = { z(3.5) } }))
    eq(c:decide(world(T0 + CFG.fleeRepathMs - 1, { zombies = { z(3.5) } })).move, nil, "not yet")
    eq(c:decide(world(T0 + CFG.fleeRepathMs, { zombies = { z(0.5 + CFG.fleeDistance) } })).move.kind, "flee")
  end)
end)

describe("cautious_smart edges: hurt-flight", function()
  local function flightFrom(...)
    return CS:flightTarget({ cfg = CFG, random = rolls(...) }, world(T0, { cx = 50.5, cy = 50.5 }))
  end

  it("tries ten spots in the circle, then stays put", function()
    local r = CFG.flightRadius
    local outside = {}
    for _ = 1, 9 do outside[#outside + 1] = 1; outside[#outside + 1] = 1 end
    local tenth = { unpack(outside) }
    tenth[#tenth + 1] = 0.75; tenth[#tenth + 1] = 0.5            -- (r/2, 0): inside
    eq(flightFrom(unpack(tenth)), { x = 50 + math.floor(0.5 + r / 2), y = 50, z = 0 }, "the tenth")
    local eleventh = { unpack(outside) }
    for _, v in ipairs({ 1, 1, 0.75, 0.5 }) do eleventh[#eleventh + 1] = v end
    eq(flightFrom(unpack(eleventh)), { x = 50, y = 50, z = 0 }, "none of ten: where he is")
  end)

  it("bolts at exactly flightPanic; waits for his legs; ends when he stops, or never set off", function()
    local c = child()
    c.flight = { x = 20, y = 0, z = 0 }
    eq(c:decide(world(T0, { panic = CFG.flightPanic })).move, { kind = "bolt", x = 20, y = 0, z = 0 })
    eq(c:decide(world(T0 + 1, { panic = CFG.flightPanic })).gait, "sprint", "not walking yet: still bolting")
    c:decide(world(T0 + 2, { panic = CFG.flightPanic, walking = true }))
    falsy(c:decide(world(T0 + 3, { panic = CFG.flightPanic })).gait == "sprint", "stopped: over")
    eq(c.flight, nil)
    local d = child()
    d.flight = { x = 20, y = 0, z = 0 }
    d:decide(world(T0, { panic = CFG.flightPanic }))
    eq(d:decide(world(T0 + CFG.gotoGiveUpMs - 1, { panic = CFG.flightPanic })).gait, "sprint", "not yet")
    d:decide(world(T0 + CFG.gotoGiveUpMs, { panic = CFG.flightPanic }))
    eq(d.flight, nil, "never set off: over")
  end)

  it("following again after a flight, he walks unless far: no running left over", function()
    local c = child()
    c:decide(world(T0, { px = 0.5 + CFG.runStart + 1 }))                  -- running to catch up
    c.flight = { x = 20, y = 0, z = 0 }
    c:decide(world(T0 + 1, { panic = CFG.flightPanic }))
    c:decide(world(T0 + 2, { panic = CFG.flightPanic, walking = true }))
    local mid = (CFG.runStart + CFG.runStop) / 2
    eq(c:decide(world(T0 + 3, { panic = CFG.flightPanic, px = 0.5 + mid })).gait, "walk")
  end)
end)

describe("cautious_smart edges: running home", function()
  local HOME = { name = "home", x = 0, y = 0, z = 0 }
  local function placesAt(d) return Places.withHome(Places.empty(), { name = "home", x = math.floor(d), y = 0, z = 0 }) end

  it("runs home when it is exactly homeRunDistance away", function()
    local c = child({ kind = "stay", x = 0, y = 0, z = 0 })
    c:decide(world(T0, { panic = CFG.homeRunPanic, places = placesAt(0.5 + CFG.homeRunDistance - 0.5) }))
    eq(c:orders().kind, "goto")
  end)

  it("tries again only after homeRunRetryMs", function()
    local c = child({ kind = "stay", x = 0, y = 0, z = 0 })
    local p = placesAt(20)
    c:decide(world(T0, { panic = CFG.homeRunPanic, places = p }))
    c:order({ kind = "stay", x = 0, y = 0, z = 0 })
    c:decide(world(T0 + CFG.homeRunRetryMs - 1, { panic = CFG.homeRunPanic, places = p }))
    eq(c:orders().kind, "stay", "not yet")
    c:decide(world(T0 + CFG.homeRunRetryMs, { panic = CFG.homeRunPanic, places = p }))
    eq(c:orders().kind, "goto")
  end)
end)

describe("cautious_smart edges: perceiving zombies", function()
  local function perceives(zz, hearing)
    return CS:perceivesZombie({ cfg = CFG }, world(T0, { zombies = { zz }, hearing = hearing }))
  end

  it("hears one at exactly his hearing range, through walls", function()
    truthy(perceives({ x = 0.5 + 4, y = 0.5, z = 0, seen = false }, 4))
    falsy(perceives({ x = 0.5 + 4.01, y = 0.5, z = 0, seen = false }, 4))
  end)

  it("sees one at exactly sightRange", function()
    truthy(perceives({ x = 0.5 + CFG.sightRange, y = 0.5, z = 0, seen = true }, 1))
    falsy(perceives({ x = 0.5 + CFG.sightRange + 0.01, y = 0.5, z = 0, seen = true }, 1))
  end)
end)

describe("cautious_smart edges: staying", function()
  -- He stays at tile (4, 6), radius stayRadius; its middle is (4.5, 6.5).
  local R = CFG.stayRadius
  local LIMIT = R + 0.5
  local function sw(now, o)
    o = o or {}
    return {
      now = now,
      player = { x = 20.5, y = 20.5, z = 0, sneaking = false },
      child = { x = o.cx or 4.5, y = o.cy or 6.5, z = 0, walking = o.walking ~= false, dead = false,
                panic = 0, path = o.path or {} },
      zombies = {},
      places = o.places,
    }
  end
  local function node(x, y) return { x = x, y = y, z = 0 } end
  local LEAVES = { node(4.5, 6.5), node(4.5, 6.5 + LIMIT + 2), node(6.5, 7.5) }

  -- Staying, and wandering from activityMinMs on, starting from (cx, 6.5).
  local function wanderingFrom(cx, places)
    local c = Child.new({ template = CS, random = rolls(0.0, 0.0, 1.0) })
    c:order({ kind = "stay", x = 4, y = 6, z = 0 })
    c:decide(sw(0, { walking = false, places = places }))
    c:decide(sw(100, { path = { node(4.5, 6.5) }, places = places }))
    local i = c:decide(sw(CFG.activityMinMs, { cx = cx, walking = false, places = places }))
    assert(i.move.kind == "wander", "set up: wandering")
    return c
  end

  it("picks the next activity only past each one's share of the odds", function()
    local first = CFG.activityWeights[1]
    local c = Child.new({ template = CS, random = rolls(0.0, first.weight, 1.0) })
    c:order({ kind = "stay" })
    c:decide(sw(0, { walking = false }))
    c:decide(sw(CFG.activityMinMs, { walking = false }))
    eq(c.activity, CFG.activityWeights[2].name)
  end)

  it("setting off from exactly the radius's edge, his path is checked (east and west)", function()
    eq(wanderingFrom(4.5 + LIMIT):decide(sw(CFG.activityMinMs + 100, { path = LEAVES })).move.kind, "wander")
    eq(wanderingFrom(4.5 - LIMIT):decide(sw(CFG.activityMinMs + 100, { path = LEAVES })).move.kind, "wander")
    eq(wanderingFrom(4.5 + LIMIT + 0.01):decide(sw(CFG.activityMinMs + 100, { path = LEAVES })).move, nil,
       "from outside: he may come back any way")
  end)

  it("a path reaching exactly the edge stays inside (east and west); past it, it leaves", function()
    local east = { node(4.5, 6.5), node(4.5 + LIMIT, 6.5), node(5.5, 6.5) }
    local west = { node(4.5, 6.5), node(4.5 - LIMIT, 6.5), node(3.5, 6.5) }
    eq(wanderingFrom(4.5):decide(sw(CFG.activityMinMs + 100, { path = east })).move, nil)
    eq(wanderingFrom(4.5):decide(sw(CFG.activityMinMs + 100, { path = west })).move, nil)
    local past = { node(4.5, 6.5), node(4.5 + LIMIT + 0.01, 6.5), node(5.5, 6.5) }
    eq(wanderingFrom(4.5):decide(sw(CFG.activityMinMs + 100, { path = past })).move.kind, "wander")
  end)

  it("a new path to another tile on the same row or column is judged", function()
    local c = wanderingFrom(4.5)
    c:decide(sw(CFG.activityMinMs + 100, { path = LEAVES }))                     -- rejected: ends at (6, 7)
    local sameColumn = { node(4.5, 6.5), node(4.5, 6.5 + LIMIT + 2), node(6.5, 4.5) } -- ends at (6, 4)
    eq(c:decide(sw(CFG.activityMinMs + 200, { path = sameColumn })).move.kind, "wander")
  end)

  it("staying inside an area to avoid, he may cross it; the edge counts as inside it (east and west)", function()
    local function area(cx) -- an area whose edge is exactly at his spot's middle
      return Places.withAvoid(Places.empty(), { name = "the yard", x = cx, y = 6, z = 0, radius = 5 })
    end
    local through = { node(4.5, 6.5), node(6.5, 6.5), node(5.5, 6.5) }
    eq(wanderingFrom(4.5, area(9)):decide(sw(CFG.activityMinMs + 100, { path = through, places = area(9) })).move, nil)
    local back = { node(4.5, 6.5), node(2.5, 6.5), node(3.5, 6.5) }
    eq(wanderingFrom(4.5, area(-1)):decide(sw(CFG.activityMinMs + 100, { path = back, places = area(-1) })).move, nil)
  end)

  it("staying inside an area to avoid, a path out of it (within the radius) is fine", function()
    local tiny = Places.withAvoid(Places.empty(), { name = "the shed", x = 4, y = 6, z = 0, radius = 1 })
    local out = { node(4.5, 6.5), node(6.5, 6.5), node(6.5, 7.5) }
    eq(wanderingFrom(4.5, tiny):decide(sw(CFG.activityMinMs + 100, { path = out, places = tiny })).move, nil)
  end)
end)

describe("cautious_smart edges: safe again after fleeing", function()
  it("the encounter is over: how long, how many, whether he remarks on it without a mind", function()
    local c = child({ kind = "stay", x = 0, y = 0, z = 0 }, function() return 0.1 end)
    c:decide(world(T0, { zombies = { z(3.5), z(30.5) } }))
    c:decide(world(T0 + 2500, { zombies = { z(4.5) } }))  -- 2.5 s of fleeing: rounds to 3
    c:takeNews()
    c:decide(world(T0 + 4000, { zombies = { z(0.5 + CFG.fleeSafeDistance) } }))
    local over = {}
    for _, n in ipairs(c:takeNews()) do if n.type == "encounter_over" then over[#over + 1] = n.data end end
    eq(over, { { seconds = 3, zombies = 2, remark = 0.1 < CFG.encounterLineChance } })
  end)
end)
