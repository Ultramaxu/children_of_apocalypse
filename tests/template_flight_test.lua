-- Template spec: cautious_smart hurt-flight (docs/templates.md). Each zombie
-- injury: a 5% chance he bolts, sprinting to a random tile within 30 tiles.
-- It ends when he is hit again (that hit rolls again), his panic drops below
-- 80, or he gets there; then his orders again.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Child at (0.5, 0.5), player at (10.5, 0.5).
local function world(now, o)
  o = o or {}
  local hurt = {}
  for i, source in ipairs(o.hurt or {}) do hurt[i] = { source = source } end
  return {
    now = now,
    player = { x = 10.5, y = 0.5, z = 0, sneaking = false },
    child = { x = 0.5, y = 0.5, z = 0, walking = o.walking or false, dead = false, panic = 0, hurt = hurt },
    zombies = o.zombies or {},
  }
end

local function rolls(...)
  local values, i = { ... }, 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

local function following(random, template)
  local c = Child.new({ template = template or Templates.cautious_smart, random = random })
  c:order({ kind = "follow" })
  return c
end

-- A 5% hit (0.04), then the target: dx = (0.75 * 2 - 1) * 30 = 15, dy = 0.
local LUCKY = { 0.04, 0.75, 0.5 }
local BOLT = { kind = "bolt", x = 15, y = 0, z = 0 }

describe("cautious_smart: hurt-flight", function()
  it("a zombie injury and a 5% roll: he bolts, standing, sprinting", function()
    local i = following(rolls(unpack(LUCKY))):decide(world(0, { hurt = { "zombie" } }))
    eq(i.move, BOLT, "move")
    eq(i.gait, "sprint", "gait")
    eq(i.posture, "stand", "posture")
  end)

  it("no bolt on a roll of 0.05", function()
    eq(following(rolls(0.05)):decide(world(0, { hurt = { "zombie" } })).move.kind, "approach")
  end)

  it("other damage never makes him bolt", function()
    eq(following(rolls(0.0, 0.75, 0.5)):decide(world(0, { hurt = { "other" } })).move.kind, "approach")
  end)

  it("beats fleeing a close zombie", function()
    local close = { { id = "z", x = 2.5, y = 0.5, z = 0, seen = true } }
    eq(following(rolls(unpack(LUCKY))):decide(world(0, { hurt = { "zombie" }, zombies = close })).move, BOLT)
  end)

  it("keeps sprinting there without new moves", function()
    local c = following(rolls(unpack(LUCKY)))
    c:decide(world(0, { hurt = { "zombie" } }))
    local i = c:decide(world(100, { walking = true }))
    eq(i.move, nil, "move")
    eq(i.gait, "sprint", "gait")
  end)

  it("ends when his panic drops below 80", function()
    local c = following(rolls(unpack(LUCKY)))
    c:decide(world(0, { hurt = { "zombie" } }))
    c.moodData.alert = 70
    eq(c:decide(world(100, { walking = true })).gait, "run", "back to following (10 tiles: running)")
  end)

  it("ends when he is hit again, which rolls again: no luck", function()
    local c = following(rolls(0.04, 0.75, 0.5, 0.9))
    c:decide(world(0, { hurt = { "zombie" } }))
    eq(c:decide(world(100, { walking = true, hurt = { "zombie" } })).move.kind, "approach")
  end)

  it("ends when he is hit again, which rolls again: a new bolt", function()
    local c = following(rolls(0.04, 0.75, 0.5, 0.01, 0.5, 1.0))
    c:decide(world(0, { hurt = { "zombie" } }))
    eq(c:decide(world(100, { walking = true, hurt = { "zombie" } })).move, { kind = "bolt", x = 0, y = 30, z = 0 })
  end)

  it("ends when he gets there", function()
    local c = following(rolls(unpack(LUCKY)))
    c:decide(world(0, { hurt = { "zombie" } }))
    c:decide(world(100, { walking = true }))
    eq(c:decide(world(5000, { walking = false })).move.kind, "approach")
  end)

  it("the basic child never bolts", function()
    eq(following(rolls(0.0, 0.75, 0.5), Templates.basic):decide(world(0, { hurt = { "zombie" } })).move.kind, "approach")
  end)
end)
