-- Domain spec: following the player through a window. When the player
-- climbs through a window and the child is left on the other side, window
-- rules decide whether he climbs after them. Built-in: calm, he only uses a
-- safe window (no broken glass); panicked, he does not stop to check.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Base = require "COA/domain/behaviors/Base"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- A window on the north edge of tile (5, 5): it separates y < 5 (north) from
-- y >= 5 (south). The player climbed from north to south at time 0.
local function window(o)
  o = o or {}
  return { x = 5, y = 5, z = 0, north = true, safe = o.safe ~= false, at = o.at or 0 }
end

local function world(o)
  o = o or {}
  return {
    now = o.now or 1000,
    player = { x = o.px or 5.5, y = o.py or 7.5, z = 0, sneaking = false, lastWindow = o.window },
    child = { x = o.cx or 5.5, y = o.cy or 3.5, z = 0, walking = o.walking or false, dead = false,
              panic = o.panic or 0 },
  }
end

local CLIMB = { kind = "climbWindow", x = 5, y = 5, z = 0, north = true }

-- The window rules here are cautious_smart's (calm: safe windows only).
local function following(template)
  local c = Child.new({ template = template or Templates.cautious_smart, random = function() return 0.5 end })
  c:order({ kind = "follow" })
  return c
end

describe("following through a window", function()
  it("calm, he climbs after the player through a safe window", function()
    eq(following():decide(world({ window = window() })).move, CLIMB)
  end)

  it("calm, he does not use a window with broken glass and goes around", function()
    eq(following():decide(world({ window = window({ safe = false }) })).move,
       { kind = "approach", x = 5, y = 7, z = 0 })
  end)

  it("panicked (80+), he climbs through even with broken glass", function()
    eq(following():decide(world({ window = window({ safe = false }), panic = 80 })).move, CLIMB)
  end)

  it("the basic child climbs through any window, without checking", function()
    eq(following(Templates.basic):decide(world({ window = window({ safe = false }) })).move, CLIMB)
  end)

  it("ignores the window when he is already on the player's side", function()
    local i = following():decide(world({ window = window(), cy = 6.5, py = 7.5 }))
    eq(i.move, nil, "close on the same side: nothing to do")
  end)

  it("ignores a window the player used long ago", function()
    eq(following():decide(world({ now = 20000, window = window({ at = 0 }) })).move,
       { kind = "approach", x = 5, y = 7, z = 0 })
  end)

  it("ignores windows when not following", function()
    local c = Child.new({ template = Templates.basic })
    c:order({ kind = "stay" })
    c:decide(world())
    eq(c:decide(world({ now = 1100, window = window() })).move, nil)
  end)

  it("makes no other moves while climbing", function()
    local c = following()
    c:decide(world({ window = window() }))
    eq(c:decide(world({ now = 4500, window = window(), walking = true })).move, nil)
  end)

  it("follows normally again once through", function()
    local c = following()
    c:decide(world({ window = window() }))
    eq(c:decide(world({ now = 2000, window = window(), cy = 5.5, py = 10.5 })).move,
       { kind = "approach", x = 5, y = 10, z = 0 })
  end)

  it("gives up on a window he could not get through in 10 s, and goes around", function()
    local c = following()
    c:decide(world({ now = 1000, window = window() }))
    c:decide(world({ now = 5000, window = window(), walking = true, cy = 4.5 }))
    eq(c:decide(world({ now = 11000, window = window(), walking = false })).move,
       { kind = "approach", x = 5, y = 7, z = 0 })
  end)

  it("works for windows on a west edge too", function()
    local w = { x = 5, y = 5, z = 0, north = false, safe = true, at = 0 }
    local i = following():decide(world({ window = w, px = 7.5, py = 5.5, cx = 3.5, cy = 5.5 }))
    eq(i.move, { kind = "climbWindow", x = 5, y = 5, z = 0, north = false })
  end)

  it("a behaviour can override the window decision", function()
    local NoWindows = Base:extend({ name = "no windows" })
    function NoWindows:windowDecision() return "avoid" end
    eq(following(NoWindows):decide(world({ window = window() })).move, { kind = "approach", x = 5, y = 7, z = 0 })
  end)
end)
