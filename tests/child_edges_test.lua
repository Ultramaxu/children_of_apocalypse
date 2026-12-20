-- Domain spec: the basic child at the edges of his settings (found by
-- mutation testing, tools/mutate_lua.py): what happens exactly at each
-- distance and time, and what he does not do again.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()
local T0 = 100000 -- start late, so "since" and "until" differ from plain times

local function world(o)
  o = o or {}
  return {
    now = o.now or T0,
    player = { x = o.px or 10.5, y = o.py or 0.5, z = o.pz or 0, sneaking = false, lastWindow = o.window },
    child = { x = o.cx or 0.5, y = o.cy or 0.5, z = o.cz or 0, walking = o.walking or false, dead = false },
  }
end

local function child(order)
  local c = Child.new({ random = function() return 0 end })
  c:order(order or { kind = "follow" })
  return c
end

describe("basic child edges: following", function()
  it("exactly followStart away he does not set off; past it, he does", function()
    eq(child():decide(world({ px = 0.5 + CFG.followStart })).move, nil)
    eq(child():decide(world({ px = 0.5 + CFG.followStart + 0.01 })).move.kind, "approach")
  end)

  it("re-aims at most every repathMs", function()
    local c = child()
    c:decide(world({ now = T0, px = 10.5 }))
    eq(c:decide(world({ now = T0 + CFG.repathMs - 1, px = 14.5, cx = 0.5 })).move, nil, "not yet")
    eq(c:decide(world({ now = T0 + CFG.repathMs, px = 14.5, cx = 0.5 })).move.x, 14, "now")
  end)

  it("stops at exactly followStop", function()
    local c = child()
    eq(c:decide(world({ px = 0.5 + CFG.followStop, walking = true })).move, { kind = "stop" })
  end)

  it("runs only past runStart, and walks again only under runStop", function()
    local c = child()
    eq(c:decide(world({ px = 0.5 + CFG.runStart })).gait, "walk", "at runStart")
    eq(c:decide(world({ px = 0.5 + CFG.runStart + 0.01 })).gait, "run")
    eq(c:decide(world({ px = 0.5 + CFG.runStop })).gait, "run", "at runStop: still running")
    eq(c:decide(world({ px = 0.5 + CFG.runStop - 0.01 })).gait, "walk")
  end)
end)

describe("basic child edges: getting unstuck", function()
  it("moving exactly stuckMinMove is progress", function()
    local c = child()
    c:decide(world({ now = T0 }))                                   -- sets off
    c:decide(world({ now = T0 + 1, walking = true }))               -- walking: progress from here
    eq(c:decide(world({ now = T0 + CFG.stuckMs + 1, walking = true, cx = 0.5 + CFG.stuckMinMove })).move, nil)
  end)

  it("stuck after stuckMs without progress, counted from when he set off", function()
    local c = child()
    c:decide(world({ now = T0 }))
    c:decide(world({ now = T0 + 1, walking = true }))
    eq(c:decide(world({ now = T0 + CFG.stuckMs - 1, walking = true })).move, nil, "not yet")
    eq(c:decide(world({ now = T0 + CFG.stuckMs, walking = true })).move.attempt, 1)
  end)
end)

describe("basic child edges: going somewhere", function()
  it("gives up a goto he never started at exactly gotoGiveUpMs, and stays without another stop", function()
    local c = child({ kind = "goto", x = 20, y = 0, z = 0 })
    c:decide(world({ now = T0 }))
    c:decide(world({ now = T0 + CFG.gotoGiveUpMs - 1 }))
    eq(c:orders().kind, "goto", "not yet")
    c:decide(world({ now = T0 + CFG.gotoGiveUpMs }))
    eq(c:orders().kind, "stay")
    eq(c:decide(world({ now = T0 + CFG.gotoGiveUpMs + 1 })).move, nil, "already standing: no stop")
  end)

  it("stuck for good on a goto: he stays, and the stop goes out once", function()
    local c = child({ kind = "goto", x = 20, y = 0, z = 0 })
    c:decide(world({ now = T0 }))
    local now = T0 + 1
    c:decide(world({ now = now, walking = true }))
    local gaveUp
    for _ = 1, CFG.stuckAttempts + 1 do
      now = now + CFG.stuckMs + 1
      gaveUp = c:decide(world({ now = now, walking = true }))
    end
    eq(gaveUp.move, { kind = "stop" })
    eq(c:orders().kind, "stay")
    eq(c:decide(world({ now = now + 1 })).move, nil, "no second stop")
  end)
end)

describe("basic child edges: windows", function()
  -- A window on the north edge of tile (5, 5); the player went south through it.
  local function win(at, z) return { x = 5, y = 5, z = z or 0, north = true, safe = true, at = at } end
  local function w(o)
    return world({ now = o.now, px = 5.5, py = 7.5, pz = o.pz, cx = 5.5, cy = o.cy or 3.5, cz = o.cz,
                   window = o.window, walking = o.walking })
  end

  it("follows through a window used exactly windowMemoryMs ago; not after", function()
    eq(child():decide(w({ now = T0 + CFG.windowMemoryMs, window = win(T0) })).move.kind, "climbWindow")
    eq(child():decide(w({ now = T0 + CFG.windowMemoryMs + 1, window = win(T0) })).move.kind, "approach")
  end)

  it("a window on another floor than his or the player's: he just follows", function()
    eq(child():decide(w({ now = T0, window = win(T0), cz = 1 })).move.kind, "approach", "his floor")
    eq(child():decide(w({ now = T0, window = win(T0), pz = 1 })).move.kind, "approach", "the player's floor")
  end)

  it("already on the player's side: he just follows", function()
    eq(child():decide(w({ now = T0, window = win(T0), cy = 6.5 })).move, nil, "close: nothing to do")
    eq(child():decide(w({ now = T0, window = win(T0), cy = 12.5 })).move.kind, "approach")
  end)

  it("a climb that times out: given up, that window is not tried again", function()
    local c = child()
    c:decide(w({ now = T0, window = win(T0) }))
    eq(c:decide(w({ now = T0 + CFG.windowClimbTimeoutMs - 1, window = win(T0) })).move, nil, "still trying")
    eq(c:decide(w({ now = T0 + CFG.windowClimbTimeoutMs, window = win(T0) })).move.kind, "approach", "gave up")
    local after = c:decide(w({ now = T0 + CFG.windowClimbTimeoutMs + 1, window = win(T0) })).move
    falsy(after and after.kind == "climbWindow", "not that window again")
    eq(c:decide(w({ now = T0 + CFG.windowClimbTimeoutMs + CFG.repathMs, window = win(T0) })).move.kind, "approach",
       "he follows on, the other way round")
  end)
end)

describe("basic child edges: mood", function()
  it("nothing raises the basic child's alert: not sightings, not damage", function()
    local c = Child.new({ random = function() return 0 end })
    local ww = world({ now = 0 })
    ww.zombies = { { id = "z", x = 30.5, y = 0.5, z = 0, seen = true } }
    ww.child.hurt = { { source = "zombie" } }
    c:decide(ww)
    ww.now = 60000
    c:decide(ww)
    eq(c:mood().alert, 0)
  end)

  it("no hardship for the basic child, even very scared", function()
    local c = Child.new({ random = function() return 0 end, mood = { alert = 90 } })
    c:decide(world({ now = 0 }))
    c:decide(world({ now = 1000 }))
    eq(c:mood().hardshipMs, 0)
  end)
end)
