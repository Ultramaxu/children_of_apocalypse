-- Template spec: cautious_smart avoids zombies (docs/templates.md). A zombie
-- within 4 tiles (same floor): he stands up and sprints away, staying within
-- 10 tiles of his anchor (the player, while following). At 6+ tiles he goes
-- back to what he was doing.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy
-- Distances come from the template, so tuning it does not break the specs.
local CFG = Templates.cautious_smart.config

-- Child at (0.5, 0.5), player at (2.5, 0.5): close, so following alone does nothing.
local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = o.px or 2.5, y = 0.5, z = 0, sneaking = false },
    child = { x = 0.5, y = 0.5, z = 0, walking = o.walking or false, dead = false, panic = 0 },
    zombies = o.zombies or {},
  }
end

local function zombie(x, y, z) return { x = x, y = y, z = z or 0 } end

local function cautious(template)
  local c = Child.new({ template = template or Templates.cautious_smart, random = function() return 0.5 end })
  c:order({ kind = "follow" })
  return c
end

local FLEE_FROM_4 = { kind = "flee", x = 4, y = 0, z = 0, anchorX = 2, anchorY = 0, radius = 10, safe = CFG.fleeSafeDistance }

describe("cautious_smart: fleeing zombies", function()
  it("gets away at a run, standing, from a zombie within 4 tiles", function()
    local i = cautious():decide(world({ zombies = { zombie(4.5, 0.5) } }))
    eq(i.move, FLEE_FROM_4, "move")
    eq(i.gait, CFG.evadeGait, "gait")
    eq(i.posture, "stand", "posture")
  end)

  it("ignores a zombie just beyond the flee distance", function()
    local i = cautious():decide(world({ zombies = { zombie(0.5 + CFG.fleeDistance + 1, 0.5) } }))
    eq(i.move, nil, "move")
    eq(i.posture, "stand", "posture: the player stands")
  end)

  it("ignores a zombie on another floor", function()
    eq(cautious():decide(world({ zombies = { zombie(1.5, 0.5, 1) } })).move, nil)
  end)

  it("flees from the nearest zombie", function()
    local i = cautious():decide(world({ zombies = { zombie(3.5, 3.5), zombie(0.5, 3.5) } }))
    eq({ i.move.x, i.move.y }, { 0, 3 })
  end)

  it("keeps fleeing, without new moves, until the next re-aim", function()
    local c = cautious()
    c:decide(world({ now = 0, zombies = { zombie(4.5, 0.5) } }))
    local i = c:decide(world({ now = 500, walking = true, zombies = { zombie(4.5, 0.5) } }))
    eq(i.move, nil, "move")
    eq(i.gait, CFG.evadeGait, "gait")
  end)

  it("re-aims every second while the zombie is still close", function()
    local c = cautious()
    c:decide(world({ now = 0, zombies = { zombie(4.5, 0.5) } }))
    eq(c:decide(world({ now = 1000, walking = true, zombies = { zombie(4.5, 0.5) } })).move, FLEE_FROM_4)
  end)

  -- Staying (following is a fight episode instead: tests/template_fight_test.lua).
  it("staying, still counts as fleeing between the flee and safe distances, without re-aiming", function()
    local c = cautious()
    c:order({ kind = "stay", x = 0, y = 0, z = 0 })
    c:decide(world({ now = 0, zombies = { zombie(4.5, 0.5) } }))
    local between = 0.5 + (CFG.fleeDistance + CFG.fleeSafeDistance) / 2
    local i = c:decide(world({ now = 2000, walking = true, zombies = { zombie(between, 0.5) } }))
    eq(i.move, nil, "move")
    eq(i.gait, CFG.evadeGait, "gait")
  end)

  it("staying, goes back to hiding once the zombie is beyond the safe distance", function()
    local c = cautious()
    c:order({ kind = "stay", x = 0, y = 0, z = 0 })
    c:decide(world({ now = 0, zombies = { zombie(4.5, 0.5) } }))
    local i = c:decide(world({ now = 2000, zombies = { zombie(0.5 + CFG.fleeSafeDistance + 1, 0.5) } }))
    eq(i.move, { kind = "hide", x = 0, y = 0, z = 0, radius = 3 }, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("flees whatever his orders (here: sitting)", function()
    local c = cautious()
    c:order({ kind = "sit" })
    local i = c:decide(world({ zombies = { zombie(4.5, 0.5) } }))
    eq(i.move.kind, "flee", "move")
    eq(i.posture, "stand", "posture")
  end)

  it("stays near the point he was told to stay at", function()
    local c = cautious()
    c:order({ kind = "stay", x = 20, y = 30, z = 0 })
    local i = c:decide(world({ zombies = { zombie(4.5, 0.5) } }))
    eq({ i.move.anchorX, i.move.anchorY }, { 20, 30 })
  end)

  it("the basic child does not flee", function()
    eq(cautious(Templates.basic):decide(world({ zombies = { zombie(4.5, 0.5) } })).move, nil)
  end)
end)
