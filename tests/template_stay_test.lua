-- Template spec: cautious_smart "stay here" (docs/templates.md). He stays
-- within 3 tiles of the point, hiding (crouched, by a wall if possible), and
-- now and then picks an activity: wander (within the radius), idle (back to
-- hiding), or sit (at the hiding spot).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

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
    local i = c:decide(world({ now = 3000, cx = 9.5, zombies = { { x = 1.5, y = 6.5, z = 0 } } }))
    eq(i.move, HIDE_HERE, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("the basic child just stops", function()
    local c = Child.new({ template = Templates.basic })
    c:order({ kind = "stay" })
    eq(c:decide(world()).move, { kind = "stop" })
  end)
end)
