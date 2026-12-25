-- Template spec: cautious_smart sees its mom, who has turned: it freezes, then knows it; and
-- sees her dead (COA/domain/behaviors/cautious_smart/Mother, COA/domain/Hope).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local CALM = { low = 0, mid = 0, high = 0 }

-- g.mom: her, in the world at y tiles from the child (nil: not there); g.others: other zombies.
-- g.tick(ms): on by that much, what the child does; what it told the game goes in g.news.
local function setup(o)
  o = o or {}
  local g = { news = {}, others = {}, mom = { id = "mom", x = 0.5, y = 9.5, z = 0, seen = true } }
  for k, v in pairs(o.mom or {}) do g.mom[k] = v end
  g.w = { now = 1000, hours = 30, hour = 12, player = { x = 1.5, y = 0.5, z = 0, seen = true, wounds = {} },
          child = { x = 0.5, y = 0.5, z = 0, panic = 0, walking = false, hurt = {}, path = {}, asleep = o.asleep }, places = Places.empty() }
  local config = { cryChance = CALM }
  for k, v in pairs(o.config or {}) do config[k] = v end
  g.c = Child.new({ template = Templates.cautious_smart, mood = { hope = o.hope or 90 }, config = config, random = function() return 0.99 end })
  g.c:order(o.orders or { kind = "stay", x = 0, y = 0, z = 0 })
  function g.tick(ms)
    g.w.now, g.w.mom, g.w.zombies = g.w.now + (ms or 0), g.mom, {}
    for i, z in ipairs(g.others) do g.w.zombies[i] = z end
    if g.mom and not g.mom.dead then table.insert(g.w.zombies, g.mom) end
    local intent = g.c:decide(g.w)
    for _, n in ipairs(g.c:takeNews()) do
      if n.type == "met_mom" then g.mom.met = true end -- (as MomService does)
      if n.type == "saw_mom" and n.data.seen == "dead" then g.mom.mourned = true end
      if n.type:find("mom") then table.insert(g.news, n) end
    end
    return intent
  end
  return g
end

local function has(list, v)
  for _, e in ipairs(list) do if e == v then return true end end
  return false
end

describe("mom: seen, turned", function()
  it("frozen for a few seconds, muttering, looking at her; then it tells", function()
    local g = setup()
    g.w.child.walking = true
    local i = g.tick()
    eq({ i.posture, i.move and i.move.kind, i.face }, { "stand", "stop", { x = 0.5, y = 9.5 } })
    truthy(has(Templates.cautious_smart.LINES.momFrozen, i.say), i.say)
    eq({ g.c:mood().hope, g.news }, { 90 - CFG.hopeMomTurned, { { type = "met_mom", data = {} } } })
    g.w.child.walking = false
    i = g.tick(CFG.momMutterMs - 1)
    eq({ i.say, i.move }, {})
    g.mom.y = 8.5
    i = g.tick(1)
    truthy(has(Templates.cautious_smart.LINES.momFrozen, i.say), i.say)
    eq(i.face, { x = 0.5, y = 8.5 })
    g.tick(CFG.momFreezeMs - CFG.momMutterMs - 1)
    eq(#g.news, 1, "still frozen")
    g.tick(1)
    eq(g.news[2], { type = "saw_mom", data = { seen = "turned" } })
    g.tick(60000)
    eq({ #g.news, g.c.shock }, { 2, nil }, "once")
  end)

  it("above fleeing, whatever its orders; a new order does not free it", function()
    for _, orders in ipairs({ { kind = "follow" }, { kind = "stay", x = 0, y = 0, z = 0 }, { kind = "none" } }) do
      local g = setup({ orders = orders, mom = { y = 0.5 + CFG.fleeDistance - 1 } })
      eq(g.tick().posture, "stand", orders.kind)
      g.c:order({ kind = "follow" })
      eq(g.tick(100).move, nil)
      truthy(g.c.shock)
      local i = g.tick(CFG.momFreezeMs)
      truthy(i.move, "now it runs")
    end
  end)

  it("hurt, or a zombie too close, ends it at once, whichever zombie", function()
    local g = setup()
    g.tick()
    g.w.child.hurt = { { source = "other" } }
    g.tick(100)
    eq({ #g.news, g.c.shock }, { 2, nil })
    g = setup()
    g.tick()
    g.others = { { id = "z", x = 0.5 + CFG.momBreakTiles, y = 0.5, z = 0, seen = true } }
    eq(g.tick(100).move.kind, "flee")
    eq(#g.news, 2)
    g = setup({ mom = { y = 0.5 + CFG.momBreakTiles } })
    eq(g.tick().move.kind, "flee", "no time to freeze")
    eq({ #g.news, g.c:mood().hope }, { 2, 90 - CFG.hopeMomTurned }, "but it knows")
  end)

  it("only seen by the child, awake, near enough to know her, and for the first time", function()
    for name, o in pairs({ unseen = { mom = { seen = false } }, asleep = { asleep = true }, met = { mom = { met = true } },
                           far = { mom = { y = 0.6 + CFG.momSightTiles } } }) do
      local g = setup(o)
      g.tick()
      eq({ g.news, g.c.shock }, { {}, nil }, name)
    end
    local g = setup({ mom = { y = 0.5 + CFG.momSightTiles } })
    g.tick()
    eq(#g.news, 1)
    g = setup()
    g.mom = nil
    g.tick()
    eq(g.news, {})
  end)

  it("frozen, it has no eye for anything else", function()
    local g = setup()
    truthy(g.c.behavior:tone(g.c, g.w))
    g.tick()
    eq(g.c.behavior:tone(g.c, g.w), nil)
  end)

  it("she turns a corner: it still stands there, looking that way", function()
    local g = setup()
    g.tick()
    g.mom = nil
    eq(g.tick(100).face, { x = 0.5, y = 9.5 })
  end)
end)

describe("mom: dead", function()
  it("killed before its eyes, or found; once, and whoever did it", function()
    local g = setup({ mom = { met = true } })
    g.tick()
    g.mom.dead, g.mom.byPlayer = true, true
    g.tick(CFG.momKilledMs)
    eq(g.news, { { type = "saw_mom", data = { seen = "dead", how = "killed", by_player = true } } })
    eq(g.c:mood().hope, 90 - CFG.hopeMomDead)
    g.tick(1000)
    eq({ #g.news, g.c:mood().hope }, { 1, 90 - CFG.hopeMomDead })

    g = setup({ mom = { met = true } })
    g.tick()
    g.mom.dead = true
    g.tick(CFG.momKilledMs + 1)
    eq(g.news[1].data, { seen = "dead", how = "found" })
    g = setup({ mom = { dead = true } })
    g.tick()
    eq({ g.news[1].data.how, #g.news, g.c:mood().hope }, { "found", 1, 90 - CFG.hopeMomDead }, "never seen turned: that is all of it")
  end)

  it("killed while it is frozen: only that is told", function()
    local g = setup()
    g.tick()
    g.mom.dead = true
    g.tick(1000)
    eq({ #g.news, g.news[2].data.how, g.c.shock }, { 2, "killed", nil })
    eq(g.c:mood().hope, 90 - CFG.hopeMomTurned - CFG.hopeMomDead)
  end)

  it("hope does not go below nothing", function()
    local g = setup({ hope = 10, mom = { dead = true } })
    g.tick()
    eq(g.c:mood().hope, 0)
  end)
end)

describe("mom: afterwards", function()
  it("in tears as soon as it is safe, with no odds, and not told as crying over nothing", function()
    for _, dead in ipairs({ false, true }) do
      local g = setup({ mom = { dead = dead, y = 5.5 } })
      g.tick()
      g.tick(CFG.momFreezeMs)
      falsy(g.c.crying and not dead, "not with her there")
      g.mom, g.others = nil, {}
      g.c.moodData.alert = 0
      g.tick(1000)
      truthy(g.c.crying, "crying")
      eq(g.c.grieves, nil)
      for _, n in ipairs(g.c:takeNews()) do truthy(n.type ~= "crying", "no news of it") end
    end
  end)
end)
