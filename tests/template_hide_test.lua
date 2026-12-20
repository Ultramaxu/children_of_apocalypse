-- Template spec: cautious_smart "hide" = take cover (docs/templates.md). He
-- goes to the best cover within 3 tiles of where he was told, and stays
-- there crouched: no activities. After fleeing he goes back to it.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy
local CFG = Templates.cautious_smart.config -- distances from the template

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = 20.5, y = 20.5, z = 0, sneaking = false },
    child = { x = o.cx or 4.5, y = o.cy or 6.5, z = 0, walking = o.walking or false, dead = false,
              panic = 0, path = o.path or {} },
    zombies = o.zombies or {},
  }
end

local function hiding()
  local c = Child.new({ template = Templates.cautious_smart, random = function() return 0.0 end })
  c:order({ kind = "hide" })
  return c
end

local COVER = { kind = "hide", x = 4, y = 6, z = 0, radius = 3 }

describe("cautious_smart: hide = take cover", function()
  it("goes to the best cover near where he is, crouched", function()
    local i = hiding():decide(world())
    eq(i.move, COVER, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("remembers the point in his orders", function()
    local c = hiding()
    c:decide(world())
    eq(c:orders(), { kind = "hide", x = 4, y = 6, z = 0 })
  end)

  it("then stays put: no activities, however long", function()
    local c = hiding()
    c:decide(world({ now = 0 }))
    for t = 1000, 120000, 1000 do
      local i = c:decide(world({ now = t }))
      if i.move then error("moved at " .. t .. " ms: " .. T.show(i.move)) end
    end
  end)

  it("rejects a way to cover that leaves the radius", function()
    local c = hiding()
    c:decide(world({ now = 0 }))
    local leaves = { { x = 4.5, y = 6.5, z = 0 }, { x = 4.5, y = 11.5, z = 0 }, { x = 6.5, y = 7.5, z = 0 } }
    eq(c:decide(world({ now = 100, walking = true, path = leaves })).move.avoid, { { x = 6, y = 7 } })
  end)

  it("goes back to his cover after fleeing", function()
    local c = hiding()
    c:decide(world({ now = 0 }))
    c:decide(world({ now = 100, zombies = { { id = "z", x = 6.5, y = 6.5, z = 0, seen = true } } }))
    local gone = 9.5 - CFG.fleeSafeDistance - 1 -- beyond the safe distance from him at 9.5
    local i = c:decide(world({ now = 3000, cx = 9.5, zombies = { { id = "z", x = gone, y = 6.5, z = 0, seen = true } } }))
    eq(i.move, COVER)
  end)

  it("the basic child just crouches where he is", function()
    local c = Child.new({ template = Templates.basic })
    c:order({ kind = "hide" })
    local i = c:decide(world())
    eq(i.move, { kind = "stop" }, "move")
    eq(i.posture, "crouch", "posture")
  end)
end)
