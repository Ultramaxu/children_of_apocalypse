-- Spec: his places in what he does. Every child goes home when told; the
-- cautious_smart child also runs home by himself when he is scared, staying
-- somewhere close to it, and his wandering keeps out of areas to avoid.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 40, y = 6, z = 0, bounds = { x1 = 36, y1 = 2, x2 = 44, y2 = 10 } }

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = o.px or 4.5, y = 6.5, z = 0, sneaking = false },
    child = { x = o.cx or 4.5, y = o.cy or 6.5, z = 0, walking = o.walking or false, dead = false,
              panic = o.panic or 0, path = o.path or {} },
    zombies = o.zombies or {},
    places = o.places or Places.withHome(Places.empty(), HOME),
  }
end

local function rolls(...)
  local values, i = { ... }, 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

describe("going home (every child)", function()
  it("walks to his home's spot", function()
    local c = Child.new({ template = Templates.basic, random = rolls(0) })
    c:order({ kind = "home" })
    c:decide(world())
    local i = c:decide(world({ now = 100 }))
    eq(i.move, { kind = "goto", x = 40, y = 6, z = 0 })
  end)

  it("without a home, says so and stays", function()
    local c = Child.new({ template = Templates.basic, random = rolls(0) })
    c:order({ kind = "home" })
    local i = c:decide(world({ places = Places.empty() }))
    truthy(i.say, "a line")
    eq(c:orders().kind, "stay")
  end)
end)

describe("cautious_smart: running home when scared", function()
  -- Staying at (4, 6), 36 tiles from home's edge.
  local function staying(o)
    o = o or {}
    local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.5), config = o.config })
    c:order({ kind = o.kind or "stay" })
    c:decide(world({ walking = false }))
    return c
  end

  it("panicked while staying, with home close enough: runs home, saying so", function()
    local c = staying()
    local i = c:decide(world({ now = 1000, panic = CFG.homeRunPanic }))
    truthy(i.say, "a line")
    local i2 = c:decide(world({ now = 1100, panic = CFG.homeRunPanic }))
    eq(i2.move, { kind = "goto", x = 40, y = 6, z = 0 })
    eq(i2.gait, "run")
  end)

  it("from hiding too", function()
    local c = staying({ kind = "hide" })
    c:decide(world({ now = 1000, panic = CFG.homeRunPanic }))
    eq(c:orders().kind, "goto")
  end)

  it("not when calm enough", function()
    local c = staying()
    c:decide(world({ now = 1000, panic = CFG.homeRunPanic - 1 }))
    eq(c:orders().kind, "stay")
  end)

  it("not while following: he stays with the player", function()
    local c = staying({ kind = "follow" })
    c:decide(world({ now = 1000, panic = 100, px = 6.5 }))
    eq(c:orders().kind, "follow")
  end)

  it("not when home is too far", function()
    local c = staying({ config = { homeRunDistance = 20 } })
    c:decide(world({ now = 1000, panic = 100 }))
    eq(c:orders().kind, "stay")
  end)

  it("not when he is home already", function()
    local c = staying()
    c:decide(world({ now = 1000, panic = 100, cx = 40.5, cy = 6.5 }))
    eq(c:orders().kind, "stay")
  end)

  it("tries again only after a while (he may not get there)", function()
    local c = staying()
    c:decide(world({ now = 1000, panic = 100 }))
    c:order({ kind = "stay" })  -- say he gave up on the way
    c:decide(world({ now = 2000, panic = 100 }))
    eq(c:orders().kind, "stay", "not right away")
    c:decide(world({ now = 1000 + CFG.homeRunRetryMs, panic = 100 }))
    eq(c:orders().kind, "goto", "later, yes")
  end)
end)

describe("cautious_smart: wandering keeps out of areas to avoid", function()
  local function node(x, y) return { x = x, y = y, z = 0 } end
  -- The area: around (6, 6), radius 1. A wander path through (6, 6), and one around it.
  local AREA = Places.withAvoid(Places.empty(), { name = "the shed", x = 6, y = 6, z = 0, radius = 1 })
  local THROUGH = { node(4.5, 6.5), node(5.5, 6.5), node(6.5, 6.5), node(6.5, 7.5) }
  local AROUND = { node(4.5, 6.5), node(4.5, 8.5), node(5.5, 8.5) }

  local function wandering()
    local c = Child.new({ template = Templates.cautious_smart, random = rolls(0.0, 0.1, 1.0) })
    c:order({ kind = "stay" })
    c:decide(world({ now = 0, places = AREA }))
    c:decide(world({ now = 100, places = AREA, walking = true, path = { node(4.5, 6.5) } }))
    local i = c:decide(world({ now = 15000, places = AREA }))
    assert(i.move.kind == "wander", "set up: wandering")
    return c
  end

  it("rejects a path through an area to avoid", function()
    local c = wandering()
    local i = c:decide(world({ now = 15100, places = AREA, walking = true, path = THROUGH }))
    eq(i.move and i.move.kind, "wander", "another spot")
  end)

  it("lets a path around it be", function()
    local c = wandering()
    eq(c:decide(world({ now = 15100, places = AREA, walking = true, path = AROUND })).move, nil)
  end)
end)
