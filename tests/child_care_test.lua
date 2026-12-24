-- Domain spec: first aid between him and the player (every child). Asked to
-- treat the player he goes to them, bandages a wound, and tells how it went;
-- while the player looks after him he holds still. Danger comes first.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.basic:configFor()
local SMART = Templates.cautious_smart:configFor()
local BANDAGE = { id = 7, name = "Bandage", power = 3 }
local NEAR, FAR = CFG.treatTiles, CFG.treatTiles + 5

local function cut(o)
  local w = { part = "Left Hand", index = 0, bleeding = true, bitten = false, bandaged = false, covered = false }
  for k, v in pairs(o or {}) do w[k] = v end
  return w
end

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = 0.5 + (o.dist or NEAR), y = 0.5, z = o.z or 0, seen = o.seen ~= false, wounds = o.wounds or { cut() } },
    child = { x = 0.5, y = 0.5, z = 0, walking = o.walking or false, dead = false, panic = o.panic or 0,
              cared = o.cared, hurt = {}, path = {} },
    firstAid = o.kit or { his = { BANDAGE }, yours = {} },
    zombies = o.zombies or {},
  }
end

local function child(template, orders)
  local c = Child.new({ template = template, random = function() return 0.99 end })
  c:order(orders or { kind = "follow" })
  return c
end

local function asked(o, template, orders)
  local c = child(template, orders)
  c:treatPlayer(o)
  return c
end

local function outcome(c)
  local n = c:takeNews()
  eq(#n, 1, "one piece of news")
  eq(n[1].type, "treated_player")
  return n[1].data
end

describe("care: he treats the player", function()
  it("beside them, he bandages the wound, standing", function()
    for _, template in pairs(Templates) do
      local i = asked({}, template):decide(world())
      eq(i.treat, { index = 0, id = 7, from = "his", reach = template:configFor().treatReachTiles }, template.name)
      eq(i.posture, "stand")
      eq(i.move, nil)
    end
  end)

  it("he goes on a little farther than he starts from: the player may shift about", function()
    for _, template in pairs(Templates) do
      local cfg = template:configFor()
      truthy(cfg.treatReachTiles > cfg.treatTiles, template.name)
    end
  end)

  it("not asked: he does not", function() eq(child():decide(world()).treat, nil) end)

  it("with the player's own bandage when he has none", function()
    eq(asked({}):decide(world({ kit = { his = {}, yours = { BANDAGE } } })).treat.from, "yours")
  end)

  it("too far, on another floor or behind a wall: he goes to them first", function()
    for what, o in pairs({ far = { dist = NEAR + 0.1 }, floor = { z = 1 }, wall = { seen = false } }) do
      local i = asked({}):decide(world(o))
      eq({ i.treat, i.move.kind, i.move.x, i.move.z }, { nil, "approach", math.floor(0.5 + (o.dist or NEAR)), o.z or 0 }, what)
    end
  end)

  it("the player moves on: he re-aims, at most every repathMs; not for the same spot", function()
    local c = asked({})
    c:decide(world({ dist = FAR }))
    eq(c:decide(world({ now = CFG.repathMs - 1, dist = FAR + 3, walking = true })).move, nil)
    eq(c:decide(world({ now = CFG.repathMs, dist = FAR, walking = true })).move, nil, "on his way there")
    eq(c:decide(world({ now = CFG.repathMs, dist = FAR + 3, walking = true })).move.x, math.floor(0.5 + FAR + 3))
    eq(c:decide(world({ now = CFG.repathMs * 2, dist = FAR + 3 })).move.kind, "approach", "stopped short")
  end)

  it("stuck on the way, he tries other squares, then gives up", function()
    local c = asked({})
    c:decide(world({ dist = FAR }))
    for attempt = 1, CFG.stuckAttempts do
      local i = c:decide(world({ now = attempt * CFG.stuckMs, dist = FAR, walking = true }))
      eq({ i.move.kind, i.move.attempt }, { "approach", attempt })
    end
    local i = c:decide(world({ now = (CFG.stuckAttempts + 1) * CFG.stuckMs, dist = FAR, walking = true }))
    eq(i.move.kind, "stop")
    eq(outcome(c), { outcome = "gave_up", where = "Left Hand" })
  end)

  it("there, still walking: he stops, then bandages", function()
    local c = asked({})
    local i = c:decide(world({ walking = true }))
    eq({ i.move.kind, i.treat }, { "stop", nil })
    eq(c:decide(world({ now = 1 })).treat.index, 0)
  end)

  it("asked once, he does it once; bandaged, he tells so and goes on with his orders", function()
    local c = asked({})
    c:decide(world())
    local i = c:decide(world({ now = 1, walking = true }))
    eq({ i.treat, i.move }, { nil, nil }, "he is at it")
    c:decide(world({ now = 2, wounds = { cut({ bandaged = true }) } }))
    eq(outcome(c), { outcome = "done", where = "Left Hand" })
    eq(c:decide(world({ now = CFG.repathMs, dist = FAR })).move.kind, "approach", "following again")
    eq(c:takeNews(), {})
  end)

  it("the wound gone while he is at it: done too", function()
    local c = asked({})
    c:decide(world())
    c:decide(world({ now = 1, wounds = {} }))
    eq(outcome(c).outcome, "done")
  end)

  it("cut short (the player moved), he tries again, treatTries times in all", function()
    local c, now = asked({}), 0
    for try = 1, CFG.treatTries do
      eq(c:decide(world({ now = now })).treat.index, 0, "try " .. try)
      eq(c:decide(world({ now = now + 1, walking = true })).treat, nil)
      eq(c:decide(world({ now = now + 2 })).treat, nil)
      eq(c:decide(world({ now = now + 1 + CFG.treatSettleMs })).treat, nil, "it may just be done")
      eq(c:takeNews(), {})
      now = now + 2 + CFG.treatSettleMs
    end
    eq(c:decide(world({ now = now })).treat, nil)
    eq(outcome(c), { outcome = "gave_up", where = "Left Hand" })
  end)

  it("a pause between two stretches of work is no end of it", function()
    local c = asked({})
    c:decide(world())
    c:decide(world({ now = 1 }))
    c:decide(world({ now = 2, walking = true }))
    eq(c:decide(world({ now = CFG.treatSettleMs + 1 })).treat, nil)
    eq(c:decide(world({ now = 2 * CFG.treatSettleMs + 1 })).treat.index, 0)
  end)

  it("not there after treatGiveUpMs: he gives up", function()
    local c = asked({})
    c:decide(world({ now = 5, dist = FAR }))
    c:decide(world({ now = 4 + CFG.treatGiveUpMs, dist = FAR }))
    eq(c:takeNews(), {})
    c:decide(world({ now = 5 + CFG.treatGiveUpMs, dist = FAR }))
    eq(outcome(c), { outcome = "gave_up", where = "Left Hand" })
  end)

  it("no wound he knows of, nothing to bandage with, or too scared: he tells", function()
    for want, o in pairs({ no_wound = { wounds = { cut({ covered = true }) } }, no_bandage = { kit = { his = {}, yours = {} } },
                           scared = { panic = CFG.panicThreshold } }) do
      local c = asked({})
      eq(c:decide(world(o)).treat, nil, want)
      eq(outcome(c).outcome, want)
    end
  end)

  it("shown a hidden wound, or told which: that one", function()
    local w = world({ wounds = { cut(), cut({ part = "Groin", index = 9, covered = true }) } })
    eq(asked({ part = "Groin" }):decide(w).treat.index, 9)
    eq(asked({ any = true }):decide(world({ wounds = { cut({ covered = true }) } })).treat.index, 0)
  end)

  it("orders that take him elsewhere end it; follow and stay do not", function()
    for kind, goesOn in pairs({ follow = true, stay = true, sit = false, hide = false, home = false, ["goto"] = false }) do
      local c = asked({})
      c:order({ kind = kind, x = 1, y = 1, z = 0 })
      eq(c:decide(world()).treat ~= nil, goesOn, kind)
    end
  end)
end)

describe("care: danger first (cautious_smart)", function()
  local ZOMBIE = { id = "z", x = 1.5, y = 0.5, z = 0, seen = true, targetsChild = true }

  it("a zombie close: he flees; safe again he starts over", function()
    local c = asked({}, Templates.cautious_smart, { kind = "stay" })
    eq(c:decide(world()).treat.index, 0)
    local i = c:decide(world({ now = 1, walking = true, zombies = { ZOMBIE } }))
    eq({ i.treat, i.move.kind }, { nil, "flee" })
    local later = SMART.treatGiveUpMs * 2
    eq(c:decide(world({ now = later })).treat.index, 0, "the time away does not count")
    for _, n in ipairs(c:takeNews()) do truthy(n.type ~= "treated_player", "no news of it yet") end
  end)

  it("he does not hold still for it either", function()
    local c = child(Templates.cautious_smart, { kind = "stay" })
    eq(c:decide(world({ cared = true, zombies = { ZOMBIE } })).move.kind, "flee")
  end)
end)

describe("care: the player looks after him", function()
  it("he stops and stands still, whatever his orders", function()
    for _, template in pairs(Templates) do
      for _, kind in ipairs({ "follow", "stay", "hide", "sit" }) do
        local c = child(template, { kind = kind })
        local i = c:decide(world({ cared = true, dist = FAR, walking = true }))
        eq({ i.move.kind, i.posture }, { "stop", "stand" }, template.name .. " " .. kind)
        eq(c:decide(world({ now = 1, cared = true, dist = FAR })).move, nil)
      end
    end
  end)

  it("after it, he goes on", function()
    local c = child()
    c:decide(world({ cared = true, dist = FAR }))
    eq(c:decide(world({ now = 1, dist = FAR })).move.kind, "approach")
  end)

  it("his turn to treat comes after", function()
    local c = asked({})
    eq(c:decide(world({ cared = true })).treat, nil)
    eq(c:decide(world({ now = 1 })).treat.index, 0)
  end)
end)
