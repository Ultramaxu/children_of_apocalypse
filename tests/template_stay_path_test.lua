-- Template spec: while staying, a path that leaves the stay radius is
-- rejected (it would take him around the house, or outside). He retries
-- with other spots, and after 3 rejections gives that up.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- He stays at tile (4, 6), radius 3.
local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = 20.5, y = 20.5, z = 0, sneaking = false },
    child = { x = o.cx or 4.5, y = o.cy or 6.5, z = 0, walking = o.walking ~= false, dead = false,
              panic = 0, path = o.path or {} },
    zombies = o.zombies or {},
  }
end

local function node(x, y) return { x = x, y = y, z = 0 } end
local INSIDE = { node(4.5, 6.5), node(5.5, 6.5), node(6.5, 7.5) }           -- to (6, 7)
local LEAVES = { node(4.5, 6.5), node(4.5, 11.5), node(6.5, 11.5), node(6.5, 7.5) } -- out and back, to (6, 7)
local OTHER_LEAVES = { node(4.5, 6.5), node(0.5, 6.5), node(2.5, 4.5) }      -- to (2, 4)

local function rolls(...)
  local values, i = { ... }, 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

-- Staying, and wandering from 15 s on (rolls: 15 s, wander, then long periods).
local function wandering()
  local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.0, 0.1, 1.0) })
  c:order({ kind = "stay" })
  c:decide(world({ now = 0, walking = false }))
  c:decide(world({ now = 100, path = INSIDE }))          -- reached his hiding spot
  local i = c:decide(world({ now = 15000, walking = false }))
  assert(i.move.kind == "wander", "set up: wandering")
  return c
end

local WANDER = { kind = "wander", x = 4, y = 6, z = 0, radius = 3 }

describe("cautious_smart: staying inside the radius", function()
  it("lets a path that stays inside the radius be", function()
    local c = wandering()
    eq(c:decide(world({ now = 15100, path = INSIDE })).move, nil)
  end)

  it("rejects a wander path that leaves the radius, and tries another spot", function()
    local c = wandering()
    local i = c:decide(world({ now = 15100, path = LEAVES }))
    local expected = { kind = "wander", x = 4, y = 6, z = 0, radius = 3, avoid = { { x = 6, y = 7 } } }
    eq(i.move, expected)
  end)

  it("does not reject the same old path twice while the new one comes", function()
    local c = wandering()
    c:decide(world({ now = 15100, path = LEAVES }))
    eq(c:decide(world({ now = 15200, path = LEAVES })).move, nil)
  end)

  it("avoids every spot it rejected", function()
    local c = wandering()
    c:decide(world({ now = 15100, path = LEAVES }))
    local i = c:decide(world({ now = 15200, path = OTHER_LEAVES }))
    eq(i.move.avoid, { { x = 6, y = 7 }, { x = 2, y = 4 } })
  end)

  it("after 3 rejected wanders, goes back to hiding instead", function()
    local c = wandering()
    c:decide(world({ now = 15100, path = LEAVES }))
    c:decide(world({ now = 15200, path = OTHER_LEAVES }))
    local third = { node(4.5, 6.5), node(8.5, 6.5), node(5.5, 3.5) }      -- to (5, 3)
    local i = c:decide(world({ now = 15300, path = third }))
    eq(i.move, { kind = "hide", x = 4, y = 6, z = 0, radius = 3 }, "move")
    eq(c.activity, "idle", "activity")
  end)

  it("waits for the path before judging it", function()
    local c = wandering()
    eq(c:decide(world({ now = 15100, path = {} })).move, nil)
  end)

  it("checks the way to the hiding spot too, when he starts inside the radius", function()
    local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.5) })
    c:order({ kind = "stay" })
    c:decide(world({ now = 0, walking = false }))
    local i = c:decide(world({ now = 100, path = LEAVES }))
    eq(i.move, { kind = "hide", x = 4, y = 6, z = 0, radius = 3, avoid = { { x = 6, y = 7 } } })
  end)

  it("stays put if no way to any hiding spot stays inside", function()
    local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.5) })
    c:order({ kind = "stay" })
    c:decide(world({ now = 0, walking = false }))
    c:decide(world({ now = 100, path = LEAVES }))
    c:decide(world({ now = 200, path = OTHER_LEAVES }))
    local i = c:decide(world({ now = 300, path = { node(4.5, 6.5), node(8.5, 6.5), node(5.5, 3.5) } }))
    eq(i.move, { kind = "stop" })
  end)

  it("may come back from outside the radius (after fleeing)", function()
    local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.5) })
    c:order({ kind = "stay", x = 4, y = 6, z = 0 })
    c:decide(world({ now = 0, walking = false, cx = 12.5, cy = 6.5 }))  -- 8 tiles out
    eq(c:decide(world({ now = 100, cx = 12.5, cy = 6.5,
                        path = { node(12.5, 6.5), node(12.5, 12.5), node(5.5, 7.5) } })).move, nil)
  end)
end)
