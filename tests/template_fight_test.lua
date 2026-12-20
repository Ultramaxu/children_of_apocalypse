-- Template spec: cautious_smart in a fight while following (docs/templates.md).
-- A zombie within 4 tiles starts a fight episode: sprint away; then re-assess:
-- targeted -> "Help!" and escape (sprint elsewhere if it is within 6 tiles,
-- else take cover); not targeted -> watch the fight from where he is,
-- checking behind him now and then; no zombies left around the player ->
-- wait 3 s, "Is it over?", follow again.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Distances come from the template, so tuning it does not break the specs.
local CFG = Templates.cautious_smart.config

-- Is the line one of the template's lines for that moment?
local function oneOf(line, key)
  for _, l in ipairs(Templates.cautious_smart.LINES[key]) do
    if l == line then return true end
  end
  return false
end

-- Child at (0.5, 0.5), player at (10.5, 0.5).
local function world(now, o)
  o = o or {}
  return {
    now = now,
    player = { x = o.px or 10.5, y = 0.5, z = 0, sneaking = false },
    child = { x = o.cx or 0.5, y = 0.5, z = 0, walking = o.walking or false, dead = false, panic = 0 },
    zombies = o.zombies or {},
  }
end

local function z(x, targets) return { id = "z" .. x, x = x, y = 0.5, z = 0, seen = true, targetsChild = targets or false } end

local function following(template)
  local c = Child.new({ template = template or Templates.cautious_smart, random = function() return 0.5 end })
  c:order({ kind = "follow" })
  return c
end

-- In the fight: he sprinted from a zombie at 3 tiles; it is now near the player.
local function inFight()
  local c = following()
  c:decide(world(0, { zombies = { z(3.5) } }))
  return c
end

local NEAR_PLAYER = { z(9.5) } -- 9 tiles from him, 1 from the player: not targeting him

describe("cautious_smart: a fight while following", function()
  it("a zombie within 4 tiles: he cries out and sprints away, standing", function()
    local i = following():decide(world(0, { zombies = { z(3.5) } }))
    eq(i.move.kind, "flee", "move")
    eq(i.gait, "sprint", "gait")
    eq(i.posture, "stand", "posture")
    truthy(oneOf(i.say, "scared"), "a scared line: " .. tostring(i.say))
  end)

  it("cries out at most once every 8 s", function()
    local c = inFight()
    c:decide(world(1000, { zombies = NEAR_PLAYER }))                   -- watching
    eq(c:decide(world(3000, { zombies = { z(2.5) } })).say, nil, "close again at 3 s: no cry")
    c:decide(world(5000, { zombies = NEAR_PLAYER }))
    truthy(oneOf(c:decide(world(9000, { zombies = { z(2.5) } })).say, "scared"), "at 9 s: a cry")
  end)

  it("then, not targeted, he watches the fight: stops, crouched, facing the player", function()
    local c = inFight()
    local i = c:decide(world(1000, { zombies = NEAR_PLAYER }))
    eq(i.move, { kind = "stop" }, "move")
    eq(i.posture, "crouch", "posture")
    eq(i.face, { x = 10.5, y = 0.5 }, "face")
  end)

  it("does not walk back to the player while the fight goes on", function()
    local c = inFight()
    c:decide(world(1000, { zombies = NEAR_PLAYER }))
    for t = 2000, 20000, 1000 do
      local i = c:decide(world(t, { zombies = NEAR_PLAYER }))
      if i.move then error("moved at " .. t .. ": " .. T.show(i.move)) end
    end
  end)

  it("checks behind him now and then while watching", function()
    local c = inFight()
    c:decide(world(1000, { zombies = NEAR_PLAYER }))                 -- starts watching
    eq(c:decide(world(5000, { zombies = NEAR_PLAYER })).face, { x = 10.5, y = 0.5 }, "watching at 4 s")
    eq(c:decide(world(8000, { zombies = NEAR_PLAYER })).face, { x = -9.5, y = 0.5 }, "looking behind at 7 s")
    eq(c:decide(world(10000, { zombies = NEAR_PLAYER })).face, { x = 10.5, y = 0.5 }, "watching again at 9 s")
  end)

  it("targeted by a zombie beyond the escape-sprint distance: calls for help and takes cover", function()
    local c = inFight()
    local i = c:decide(world(1000, { zombies = { z(0.5 + CFG.escapeSprintDistance + 1, true) } }))
    truthy(oneOf(i.say, "help"), "calls for help: " .. tostring(i.say))
    eq(i.move, { kind = "hide", x = 0, y = 0, z = 0, radius = 3 }, "move")
    eq(i.posture, "crouch", "posture")
  end)

  it("targeted by a zombie within the escape-sprint distance: calls for help and sprints elsewhere", function()
    local c = inFight()
    local d = (CFG.fleeDistance + CFG.escapeSprintDistance) / 2  -- beyond reach, within sprint range
    local i = c:decide(world(1000, { zombies = { z(0.5 + d, true) } }))
    truthy(oneOf(i.say, "help"), "calls for help: " .. tostring(i.say))
    eq(i.move.kind, "flee", "move")
    eq(i.gait, "sprint", "gait")
  end)

  it("calls for help once while it keeps targeting him", function()
    local c = inFight()
    local far = 0.5 + CFG.escapeSprintDistance + 1
    c:decide(world(1000, { zombies = { z(far, true) } }))
    eq(c:decide(world(2000, { zombies = { z(far, true) } })).say, nil)
  end)

  it("a zombie close again: back to sprinting", function()
    local c = inFight()
    c:decide(world(1000, { zombies = NEAR_PLAYER }))
    eq(c:decide(world(2000, { zombies = { z(2.5) } })).move.kind, "flee")
  end)

  it("no zombies left around the player: waits 3 s, asks, follows again", function()
    local c = inFight()
    c:decide(world(1000, { zombies = NEAR_PLAYER }))
    local quiet = c:decide(world(2000))
    eq(quiet.move, nil, "waits")
    eq(c:decide(world(4000)).say, nil, "still waiting at 2 s")
    local i = c:decide(world(5000))
    truthy(oneOf(i.say, "fightOver"), "asks: " .. tostring(i.say))
    eq(i.move, { kind = "approach", x = 10, y = 0, z = 0 }, "and follows")
  end)

  it("zombies far from the player do not keep the fight going", function()
    local c = inFight()
    c:decide(world(1000, { zombies = { z(-15.5) } }))   -- 16 tiles behind him, 26 from the player
    c:decide(world(2000, { zombies = { z(-15.5) } }))
    truthy(oneOf(c:decide(world(5000, { zombies = { z(-15.5) } })).say, "fightOver"))
  end)

  it("the basic child never does any of this", function()
    eq(following(Templates.basic):decide(world(0, { zombies = { z(3.5) } })).move.kind, "approach")
  end)
end)
