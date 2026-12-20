-- Domain spec: getting unstuck. While walking, the child tracks his progress;
-- no progress for a while means stuck: retry with another square near the
-- target, and after a few tries say so (and give up a goto).
local Child = require "COA/domain/Child"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function world(o)
  return {
    now = o.now or 0,
    player = { x = o.px or 10.5, y = o.py or 0.5, z = 0, sneaking = false },
    child = { x = o.cx or 0.5, y = o.cy or 0.5, z = 0, walking = o.walking ~= false, dead = false },
  }
end

local function followingFrom(now)
  local c = Child.new()
  c:order({ kind = "follow" })
  c:decide(world({ now = now or 0, walking = false })) -- sets off
  return c
end

describe("getting unstuck while following", function()
  it("does nothing while he makes progress", function()
    local c = followingFrom(0)
    eq(c:decide(world({ now = 2000, cx = 1.5 })).move, nil, "moved a tile by 2 s")
    eq(c:decide(world({ now = 4000, cx = 2.5 })).move, nil, "moved again by 4 s")
  end)

  it("retries with the next square when he has not moved for 3 s", function()
    local c = followingFrom(0)
    eq(c:decide(world({ now = 2000 })).move, nil, "not yet stuck")
    eq(c:decide(world({ now = 3000 })).move, { kind = "approach", x = 10, y = 0, z = 0, attempt = 1 })
  end)

  it("counts small shuffles as no progress", function()
    local c = followingFrom(0)
    eq(c:decide(world({ now = 3000, cx = 0.8 })).move.attempt, 1)
  end)

  it("tries again with later squares while still stuck", function()
    local c = followingFrom(0)
    eq(c:decide(world({ now = 3000 })).move.attempt, 1, "first retry")
    eq(c:decide(world({ now = 6000 })).move.attempt, 2, "second retry")
    eq(c:decide(world({ now = 9000 })).move.attempt, 3, "third retry")
  end)

  it("after three retries says so and waits before trying again", function()
    local c = followingFrom(0)
    c:decide(world({ now = 3000 }))
    c:decide(world({ now = 6000 }))
    c:decide(world({ now = 9000 }))
    local i = c:decide(world({ now = 12000 }))
    eq(i.move, { kind = "stop" }, "stops")
    truthy(i.say, "says something")
    eq(c:decide(world({ now = 14000, walking = false })).move, nil, "waits")
    eq(c:decide(world({ now = 17000, walking = false })).move,
       { kind = "approach", x = 10, y = 0, z = 0 }, "tries again after 5 s, from the best square")
  end)

  it("starts counting again after he made progress", function()
    local c = followingFrom(0)
    c:decide(world({ now = 3000 }))                       -- attempt 1
    c:decide(world({ now = 4000, cx = 2.5 }))             -- progress
    eq(c:decide(world({ now = 7000, cx = 2.5 })).move.attempt, 1, "back to attempt 1")
  end)

  it("does not count time while he is not walking", function()
    local c = followingFrom(0)
    c:decide(world({ now = 500, px = 2.0, walking = false })) -- arrived, close
    eq(c:decide(world({ now = 10000, px = 2.0, walking = false })).move, nil)
  end)
end)

describe("getting unstuck on the way somewhere", function()
  local function goingFrom(now)
    local c = Child.new()
    c:order({ kind = "goto", x = 5, y = 6, z = 0 })
    c:decide(world({ now = now, walking = false }))       -- sets off
    c:decide(world({ now = now + 100 }))                  -- walking
    return c
  end

  it("retries a stuck goto with squares around the target", function()
    local c = goingFrom(0)
    eq(c:decide(world({ now = 3100 })).move, { kind = "goto", x = 5, y = 6, z = 0, attempt = 1 })
  end)

  it("gives up after three retries: says so and stays", function()
    local c = goingFrom(0)
    c:decide(world({ now = 3100 }))
    c:decide(world({ now = 6100 }))
    c:decide(world({ now = 9100 }))
    local i = c:decide(world({ now = 12100 }))
    eq(i.move, { kind = "stop" }, "stops")
    truthy(i.say, "says something")
    eq(c:orders().kind, "stay", "orders")
  end)
end)
