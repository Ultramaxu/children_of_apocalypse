-- Domain spec for the child: given orders and a world snapshot, what does he
-- intend to do? Pure Lua, no Project Zomboid.
local Child = require "COA/domain/Child"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- A world snapshot (the WorldPort contract). Defaults: player and child on
-- the same floor, 10 tiles apart, nobody sneaking, child not walking.
local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = {
      x = o.px or 10.5, y = o.py or 0.5, z = o.pz or 0,
      sneaking = o.sneaking or false,
    },
    child = {
      x = o.cx or 0.5, y = o.cy or 0.5, z = o.cz or 0,
      walking = o.walking or false,
      dead = o.dead or false,
    },
  }
end

local function following()
  local c = Child.new()
  c:order({ kind = "follow" })
  return c
end

describe("a new child", function()
  it("has no orders and does nothing", function()
    local i = Child.new():decide(world())
    eq(i.move, nil, "move")
    eq(i.posture, "stand", "posture")
    eq(i.gait, "walk", "gait")
  end)
end)

describe("following", function()
  it("approaches the player's tile when far", function()
    local i = following():decide(world({ px = 10.5, py = 0.5 }))
    eq(i.move, { kind = "approach", x = 10, y = 0, z = 0 })
  end)

  it("does not re-aim within the repath interval when the player stays put", function()
    local c = following()
    c:decide(world({ now = 0 }))
    eq(c:decide(world({ now = 500, walking = true })).move, nil)
  end)

  it("re-aims after the interval when the player moved to another tile", function()
    local c = following()
    c:decide(world({ now = 0, px = 10.5 }))
    eq(c:decide(world({ now = 1000, walking = true, px = 12.5 })).move,
       { kind = "approach", x = 12, y = 0, z = 0 })
  end)

  it("keeps walking without re-aiming when the player did not move", function()
    local c = following()
    c:decide(world({ now = 0 }))
    eq(c:decide(world({ now = 1000, walking = true })).move, nil)
  end)

  it("re-aims at the same tile if he stopped walking but is still far", function()
    local c = following()
    c:decide(world({ now = 0 }))
    eq(c:decide(world({ now = 1000, walking = false })).move,
       { kind = "approach", x = 10, y = 0, z = 0 })
  end)

  it("stops when close and still walking", function()
    local i = following():decide(world({ px = 2.0, walking = true }))
    eq(i.move, { kind = "stop" })
  end)

  it("does nothing when close and already standing", function()
    eq(following():decide(world({ px = 2.0 })).move, nil)
  end)

  it("follows to another floor even when close on the map", function()
    local i = following():decide(world({ px = 1.5, pz = 1 }))
    eq(i.move, { kind = "approach", x = 1, y = 0, z = 1 })
  end)

  it("runs when far behind, and walks again only once close", function()
    local c = following()
    eq(c:decide(world({ now = 0, px = 9.5 })).gait, "run", "at 9 tiles")
    eq(c:decide(world({ now = 100, px = 6.5, walking = true })).gait, "run", "at 6 tiles, still running")
    eq(c:decide(world({ now = 200, px = 3.5, walking = true })).gait, "walk", "at 3 tiles")
  end)

  it("walks at middle distances when not already running", function()
    eq(following():decide(world({ px = 6.5 })).gait, "walk")
  end)

  it("crouches when the player crouches, and stands when they stand", function()
    local c = following()
    eq(c:decide(world({ sneaking = true })).posture, "crouch", "player crouching")
    eq(c:decide(world({ now = 100, sneaking = false })).posture, "stand", "player standing")
  end)
end)

describe("staying", function()
  it("stops once, then stays put", function()
    local c = following()
    c:decide(world({ walking = true }))
    c:order({ kind = "stay" })
    eq(c:decide(world({ now = 100, walking = true })).move, { kind = "stop" }, "first")
    eq(c:decide(world({ now = 200 })).move, nil, "then")
  end)

  it("does not follow a far player", function()
    local c = Child.new()
    c:order({ kind = "stay" })
    c:decide(world())
    eq(c:decide(world({ now = 2000, px = 30.5 })).move, nil)
  end)

  it("ignores the player's crouch", function()
    local c = Child.new()
    c:order({ kind = "stay" })
    eq(c:decide(world({ sneaking = true })).posture, "stand")
  end)
end)

describe("sitting and hiding", function()
  it("sit stops him and sits him down", function()
    local c = following()
    c:order({ kind = "sit" })
    local i = c:decide(world({ walking = true }))
    eq(i.move, { kind = "stop" }, "move")
    eq(i.posture, "sit", "posture")
  end)

  it("hide stops him and crouches him", function()
    local c = following()
    c:order({ kind = "hide" })
    local i = c:decide(world({ walking = true }))
    eq(i.move, { kind = "stop" }, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("standing up from sitting keeps him in place", function()
    local c = Child.new()
    c:order({ kind = "sit" })
    c:decide(world())
    c:order({ kind = "stay" })
    local i = c:decide(world({ now = 100 }))
    eq(i.posture, "stand", "posture")
    eq(c:orders().kind, "stay", "orders")
  end)

  it("follow from sitting stands him up and follows", function()
    local c = Child.new()
    c:order({ kind = "sit" })
    c:decide(world())
    c:order({ kind = "follow" })
    local i = c:decide(world({ now = 100 }))
    eq(i.posture, "stand", "posture")
    eq(i.move, { kind = "approach", x = 10, y = 0, z = 0 }, "move")
  end)
end)

describe("going somewhere", function()
  it("sets off once, standing", function()
    local c = Child.new()
    c:order({ kind = "goto", x = 5, y = 6, z = 0 })
    local i = c:decide(world())
    eq(i.move, { kind = "goto", x = 5, y = 6, z = 0 }, "move")
    eq(i.posture, "stand", "posture")
    eq(c:decide(world({ now = 100, walking = true })).move, nil, "while walking")
  end)

  it("stays where he arrived when the walk ends", function()
    local c = Child.new()
    c:order({ kind = "goto", x = 5, y = 6, z = 0 })
    c:decide(world())
    c:decide(world({ now = 100, walking = true }))
    c:decide(world({ now = 200, walking = false }))
    eq(c:orders().kind, "stay")
  end)

  it("gives up and stays if he never starts walking (no path)", function()
    local c = Child.new()
    c:order({ kind = "goto", x = 5, y = 6, z = 0 })
    c:decide(world({ now = 0 }))
    c:decide(world({ now = 1000 }))
    eq(c:orders().kind, "goto", "still trying after 1 s")
    c:decide(world({ now = 2500 }))
    eq(c:orders().kind, "stay", "gave up after 2 s")
  end)
end)

describe("a dead child", function()
  it("intends nothing", function()
    local i = following():decide(world({ dead = true }))
    eq(i.move, nil, "move")
  end)
end)

describe("the basic child's stance", function()
  it("stays in whatever stance he was in: crouched", function()
    local c = following()
    c:decide(world({ sneaking = true }))               -- crouched, following the player
    c:order({ kind = "stay" })
    eq(c:decide(world({ now = 100, sneaking = false })).posture, "crouch")
  end)

  it("stays in whatever stance he was in: upright", function()
    local c = following()
    c:decide(world({ sneaking = false }))
    c:order({ kind = "stay" })
    eq(c:decide(world({ now = 100, sneaking = true })).posture, "stand")
  end)
end)

describe("behaviours", function()
  local Base = require "COA/domain/behaviors/Base"

  it("a behaviour overrides only what it changes", function()
    local Sitter = Base:extend({ name = "sitter" })
    function Sitter:posture() return "sit" end
    local c = Child.new({ template = Sitter })
    c:order({ kind = "follow" })
    local i = c:decide(world({ sneaking = true }))
    eq(i.posture, "sit", "its own posture")
    eq(i.move, { kind = "approach", x = 10, y = 0, z = 0 }, "the base's following")
  end)

  it("a behaviour's config overrides the base's", function()
    local Clingy = Base:extend({ name = "clingy", config = { followStart = 20 } })
    local c = Child.new({ template = Clingy })
    c:order({ kind = "follow" })
    eq(c:decide(world()).move, nil, "10 tiles is close enough for him")
  end)

  it("an extended behaviour can call the one it extends", function()
    local Loud = Base:extend({ name = "loud" })
    function Loud:decide(c, w)
      local intent = Base.decide(self, c, w)
      intent.say = "hi"
      return intent
    end
    local c = Child.new({ template = Loud })
    c:order({ kind = "follow" })
    local i = c:decide(world())
    eq(i.say, "hi", "own")
    eq(i.move.kind, "approach", "base")
  end)
end)

describe("orders survive a reload", function()
  it("restores follow, sit and hide as they were", function()
    for _, kind in ipairs({ "follow", "stay", "sit", "hide" }) do
      local c = Child.new()
      c:order({ kind = kind })
      eq(Child.new({ orders = c:orders() }):orders().kind, kind, kind)
    end
  end)

  it("turns an unfinished goto into stay", function()
    local c = Child.new()
    c:order({ kind = "goto", x = 1, y = 2, z = 0 })
    eq(Child.new({ orders = c:orders() }):orders().kind, "stay")
  end)
end)

describe("randomness", function()
  it("fails clearly at creation when there is no random function", function()
    local saved = math.random
    math.random = nil -- like Project Zomboid's Kahlua
    local ok, err = pcall(Child.new, {})
    math.random = saved
    falsy(ok, "creation should fail")
    truthy(tostring(err):find("random", 1, true), "the error names the missing random: " .. tostring(err))
  end)

  it("works without math.random when a random function is given", function()
    local saved = math.random
    math.random = nil
    local ok = pcall(Child.new, { random = function() return 0.5 end })
    math.random = saved
    truthy(ok)
  end)
end)
