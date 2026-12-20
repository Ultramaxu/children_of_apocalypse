-- Template spec: cautious_smart (docs/templates.md).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = o.px or 10.5, y = o.py or 7.5, z = 0, sneaking = o.sneaking or false,
               lastWindow = o.window },
    child = { x = 0.5, y = o.cy or 0.5, z = 0, walking = o.walking or false, dead = false,
              panic = o.panic or 0 },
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

local function cautious(order, random)
  local c = Child.new({ template = Templates.cautious_smart, random = random or rolls(0.5) })
  c:order(order or { kind = "follow" })
  return c
end

describe("cautious_smart: crouching follows the player's lead", function()
  it("crouches when the player crouches, while following", function()
    eq(cautious():decide(world({ sneaking = true })).posture, "crouch")
  end)

  it("stands when the player stands, while following", function()
    eq(cautious():decide(world({ sneaking = false })).posture, "stand")
  end)

  it("hides crouched while staying, whatever the player does", function()
    eq(cautious({ kind = "stay" }):decide(world({ sneaking = false })).posture, "crouch")
  end)

  it("still sits when told to", function()
    eq(cautious({ kind = "sit" }):decide(world({ sneaking = true })).posture, "sit")
  end)

  it("calm, always follows the lead, whatever the dice say", function()
    eq(cautious(nil, rolls(0.0)):decide(world({ panic = 70, sneaking = true })).posture, "crouch")
  end)

  it("panicked (80+) while the player crouches, a 5% roll makes him not follow", function()
    eq(cautious(nil, rolls(0.04)):decide(world({ panic = 80, sneaking = true })).posture, "stand", "rolled 0.04")
    eq(cautious(nil, rolls(0.05)):decide(world({ panic = 80, sneaking = true })).posture, "crouch", "rolled 0.05")
  end)

  it("panicked while the player stands, he just stands", function()
    eq(cautious(nil, rolls(0.99)):decide(world({ panic = 90, sneaking = false })).posture, "stand")
  end)

  it("keeps the roll for 5 s, then rolls again", function()
    local c = cautious(nil, rolls(0.01, 0.9))
    eq(c:decide(world({ now = 0, panic = 90, sneaking = true })).posture, "stand", "first roll")
    eq(c:decide(world({ now = 4900, panic = 90, sneaking = true })).posture, "stand", "same roll at 4.9 s")
    eq(c:decide(world({ now = 5000, panic = 90, sneaking = true })).posture, "crouch", "new roll at 5 s")
  end)

  it("follows the lead again as soon as he calms down", function()
    local c = cautious(nil, rolls(0.01))
    c:decide(world({ now = 0, panic = 90, sneaking = true }))
    eq(c:decide(world({ now = 1000, panic = 60, sneaking = true })).posture, "crouch")
  end)
end)

describe("cautious_smart: windows", function()
  -- The player climbed south through a window on the north edge of (5, 5);
  -- the child is still north of it.
  local function through(safe, panic)
    local win = { x = 5, y = 5, z = 0, north = true, safe = safe, at = 0 }
    return cautious():decide(world({ now = 1000, px = 5.5, py = 7.5, window = win, panic = panic })).move
  end

  it("at panic 70 he still checks: no window with broken glass", function()
    eq(through(false, 70).kind, "approach")
  end)

  it("at panic 80 he does not check", function()
    eq(through(false, 80).kind, "climbWindow")
  end)

  it("uses a safe window when calm", function()
    eq(through(true, 0).kind, "climbWindow")
  end)
end)
