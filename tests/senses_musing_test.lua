-- Domain spec: his own thoughts (COA/domain/senses/Musing): now and then, calm
-- and near the player, something crosses his mind. Small talk: it waits for
-- everything else, and while the player talks to him.
local Senses = require "COA/domain/Senses"
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local Musing = COA.Domain.SenseTypes.Musing
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.basic:configFor()
local RULE, EVERY = CFG.reactions.musing, CFG.musingEveryHours

local function setup(hours)
  local g = { s = Senses.new(), c = Child.new({ random = function() return 0 end }) }
  g.w = { now = 1000000, hours = hours or 0, zombies = {}, player = { x = 1, y = 0, z = 0, seen = true, wearing = {} },
          child = { x = 0, y = 0, z = 0, panic = 0 } }
  function g.look(ms)
    g.w.now = g.w.now + (ms or 0)
    return Senses.check(g.s, g.w, g.c)
  end
  function g.wait(h) g.w.hours = g.w.hours + h; return g.look() or g.look(RULE.quietMs) end
  g.look()
  return g
end

describe("senses: his own thoughts", function()
  it("one every musingEveryHours, small talk, with a line of his own", function()
    local g = setup()
    eq(g.wait(EVERY - 0.1), nil)
    local r = g.wait(0.1)
    eq({ r.type, r.data.tone, r.minor }, { "musing", "calm", true })
    eq(r.line, "musing_" .. r.data.about .. "_calm")
    eq(g.wait(EVERY - 0.1), nil)
    eq(g.wait(0.1).type, "musing")
  end)

  it("about something else each time, all of it in turn", function()
    local g = setup()
    for _, about in ipairs(Musing.variants) do eq(g.wait(EVERY).data.about, about) end
    eq(g.wait(EVERY).data.about, Musing.variants[1], "and over again")
  end)

  it("low in spirits, nothing silly; high, silly things most often", function()
    local function times(spirits)
      local g, n = setup(), {}
      g.w.child.spirits = spirits
      for _ = 1, 30 do
        local about = g.wait(EVERY).data.about
        n[about] = (n[about] or 0) + 1
      end
      return n
    end
    eq(times("low").silly, nil)
    eq(times("mid"), times(nil))
    local n = times("high")
    for _, about in ipairs(Musing.variants) do truthy(about == "silly" or (n[about] or 0) < n.silly, about) end
  end)

  it("a game loaded later starts with another", function()
    for i, about in ipairs(Musing.variants) do eq(setup(i - 0.5).wait(EVERY).data.about, about) end
  end)

  it("not when uneasy, nor alone; it waits for a while", function()
    local g = setup()
    g.w.child.panic = CFG.toneUneasy
    eq(g.wait(EVERY), nil)
    g.w.child.panic = 0
    eq(g.look().type, "musing")
    g.w.player.seen = false
    eq(g.wait(EVERY), nil)
  end)

  it("the game will not say the hour: none", function()
    local g = setup()
    g.w.hours = nil
    eq(g.look(RULE.quietMs), nil)
  end)

  it("while the player talks to him, small talk waits; what matters does not", function()
    local g = setup()
    Senses.talked(g.s, g.w.now + RULE.quietMs)
    eq(g.wait(EVERY), nil)
    g.w.player.wounds = { { part = "Head", bleeding = true } }
    g.look()
    eq(g.look(CFG.reactions.player_wounded.quietMs).type, "player_wounded")
    eq(g.look(RULE.cooldownMs - CFG.reactions.player_wounded.quietMs - 1), nil)
    eq(g.look(1).type, "musing")
  end)
end)

describe("ChildService: the player talks to him", function()
  it("he knows when", function()
    local function nothing() end
    local s = ChildService.new({
      world = { snapshot = function() return { now = 42, player = { x = 0, y = 0, z = 0 }, child = { x = 0, y = 0, z = 0 }, zombies = {} } end },
      body = { exists = function() return true end, apply = nothing, say = nothing },
      store = setmetatable({}, { __index = function() return nothing end }),
    }, { random = function() return 0 end })
    s:playerTalked()
    eq(s.senses.talkedAt, nil, "before his first look")
    s:tick()
    s:playerTalked()
    eq(s.senses.talkedAt, 42)
  end)
end)
