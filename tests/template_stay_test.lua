-- Template spec: cautious_smart "stay here" (docs/templates.md). He stays
-- within 3 tiles of the point, hiding (crouched, by a wall if possible), and
-- now and then picks an activity: wander (within the radius), idle (back to
-- hiding), or sit (at the hiding spot).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy
local CFG = Templates.cautious_smart.config -- distances from the template

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = 20.5, y = 20.5, z = 0, sneaking = false },
    child = { x = o.cx or 4.5, y = o.cy or 6.5, z = 0, walking = o.walking or false, dead = false, panic = 0 },
    zombies = o.zombies or {},
  }
end

-- random() returns the given values in turn (then the last one forever).
local function rolls(...)
  local values, i = { ... }, 0
  return function()
    i = math.min(i + 1, #values)
    return values[i]
  end
end

local function staying(random, order)
  local c = Child.new({ template = Templates.cautious_smart, random = random or rolls(0.5) })
  c:order(order or { kind = "stay" })
  return c
end

local HIDE_HERE = { kind = "hide", x = 4, y = 6, z = 0, radius = 3 }

describe("cautious_smart: stay here", function()
  it("anchors where he is and goes to hide there, crouched", function()
    local i = staying():decide(world())
    eq(i.move, HIDE_HERE, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("remembers the point in his orders, so it survives a reload", function()
    local c = staying()
    c:decide(world())
    eq(c:orders(), { kind = "stay", x = 4, y = 6, z = 0 })
  end)

  it("hides around a given point", function()
    local i = staying(nil, { kind = "stay", x = 10, y = 11, z = 0 }):decide(world())
    eq(i.move, { kind = "hide", x = 10, y = 11, z = 0, radius = 3 })
  end)

  it("does nothing new until it is time for an activity", function()
    local c = staying(rolls(0.0))            -- first activity after 15 s
    c:decide(world({ now = 0 }))
    eq(c:decide(world({ now = 14900 })).move, nil)
  end)

  it("wanders within the radius (roll below 0.4)", function()
    local c = staying(rolls(0.0, 0.1))
    c:decide(world({ now = 0 }))
    local i = c:decide(world({ now = 15000 }))
    eq(i.move, { kind = "wander", x = 4, y = 6, z = 0, radius = 3 }, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("idles back in hiding (roll from 0.4 to 0.8)", function()
    local c = staying(rolls(0.0, 0.5))
    c:decide(world({ now = 0 }))
    local i = c:decide(world({ now = 15000 }))
    eq(i.move, HIDE_HERE, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("sits at the hiding spot (roll 0.8 and up)", function()
    local c = staying(rolls(0.0, 0.9))
    c:decide(world({ now = 0 }))
    local i = c:decide(world({ now = 15000 }))
    eq(i.move, HIDE_HERE, "move")
    eq(i.posture, "sit", "posture")
  end)

  it("keeps an activity for 15 to 40 s", function()
    local c = staying(rolls(0.0, 0.9, 1.0, 0.1)) -- 15 s; sit; next after 40 s; then wander
    c:decide(world({ now = 0 }))
    c:decide(world({ now = 15000 }))
    eq(c:decide(world({ now = 54900 })).posture, "sit", "still sitting at 54.9 s")
    eq(c:decide(world({ now = 55000 })).move.kind, "wander", "next activity at 55 s")
  end)

  it("goes back to hiding after fleeing", function()
    local c = staying()
    c:decide(world({ now = 0 }))
    c:decide(world({ now = 100, zombies = { { x = 6.5, y = 6.5, z = 0 } } }))  -- flees
    local gone = 9.5 - CFG.fleeSafeDistance - 1 -- beyond the safe distance from him at 9.5
    local i = c:decide(world({ now = 3000, cx = 9.5, zombies = { { x = gone, y = 6.5, z = 0 } } }))
    eq(i.move, HIDE_HERE, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("the basic child just stops", function()
    local c = Child.new({ template = Templates.basic })
    c:order({ kind = "stay" })
    eq(c:decide(world()).move, { kind = "stop" })
  end)
end)

describe("cautious_smart: no wandering while he perceives a zombie", function()
  -- He stays at (4, 6). The snapshot gives his hearing range (vanilla
  -- getDetectionRange, through walls) and, per zombie, whether he sees it.
  local function zworld(now, zombies, o)
    local w = world({ now = now, zombies = zombies, walking = o and o.walking })
    w.child.hearing = (o and o.hearing) or 3.5
    return w
  end
  local function z(x, y, seen) return { x = x, y = y, z = 0, seen = seen or false } end

  -- Rolls: first activity at 15 s, then a wander roll, then long periods.
  local function readyToWander()
    local c = staying(rolls(0.0, 0.1, 1.0))
    c:decide(zworld(0, {}))
    return c
  end

  -- Default hearing (3.5) is inside the flee distance: what he hears that
  -- close he flees. Better hearing (traits) reaches past it.
  it("does not wander while he hears a zombie (through walls): he idles", function()
    local c = readyToWander()
    local d = CFG.fleeDistance + 1                                   -- beyond flee, unseen
    local i = c:decide(zworld(15000, { z(4.5, 6.5 + d) }, { hearing = d + 1 }))
    eq(i.move, HIDE_HERE, "move")
    eq(c.activity, "idle", "activity")
  end)

  it("does not wander while he sees a zombie within 15 tiles", function()
    local c = readyToWander()
    c:decide(zworld(15000, { z(4.5, 20.5, true) }))           -- 14 tiles, seen
    eq(c.activity, "idle")
  end)

  it("wanders when the zombie is neither heard nor seen", function()
    local c = readyToWander()
    local d = math.max(CFG.fleeDistance, 3.5) + 2                    -- beyond flee and hearing, unseen
    eq(c:decide(zworld(15000, { z(4.5, 6.5 + d) })).move.kind, "wander")
  end)

  it("wanders when the only zombie he sees is over 15 tiles away", function()
    local c = readyToWander()
    eq(c:decide(zworld(15000, { z(4.5, 22.5, true) })).move.kind, "wander") -- 16 tiles
  end)

  it("ignores a zombie he hears on another floor", function()
    local c = readyToWander()
    local w = zworld(15000, { { x = 4.5, y = 7.5, z = 1, seen = false } })
    eq(c:decide(w).move.kind, "wander")
  end)

  it("stops wandering and goes back to hiding when a zombie shows up", function()
    local c = readyToWander()
    c:decide(zworld(15000, {}))                               -- wandering
    local i = c:decide(zworld(16000, { z(4.5, 15.5, true) }, { walking = true }))
    eq(i.move, HIDE_HERE, "move")
    eq(c.activity, "idle", "activity")
  end)

  it("may still sit while he perceives a zombie", function()
    local c = staying(rolls(0.0, 0.9, 1.0))                   -- sit roll
    c:decide(zworld(0, {}))
    c:decide(zworld(15000, { z(4.5, 15.5, true) }))
    eq(c.activity, "sit")
  end)
end)
