-- Application spec: the child's mom in the game (COA/app/MomService): asking the mind who
-- she is, finding her a house, making her once it is loaded, and following her.
local MomService = require "COA/app/MomService"
local Mom = require "COA/domain/Mom"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local NEAR, FAR = { x = 200, y = 0, x2 = 210, y2 = 10 }, { x = 700, y = 0, x2 = 710, y2 = 10 }

-- g.tick(ms): on by that much. g.where: what the game finds of her; g.spot: where she can stand in her house.
local function setup(o)
  o = o or {}
  local g = { now = 0, online = o.online, saved = o.saved, sent = {}, made = {}, removed = {}, asked = {}, canMake = true, homes = o.homes or { [150] = { NEAR } } }
  g.s = MomService.new({
    moms = {
      houses = function(_, x, y, min, max) g.asked[#g.asked + 1] = max; return g.homes[min] and (g.homes[min]) or {} end,
      spot = function() return g.spot end,
      make = function(_, mark, look, x, y, z) if g.canMake then g.made[#g.made + 1] = { mark, look.hair, x, y, z } end return g.canMake end,
      find = function(_, mark) g.findMark = mark; return g.where end,
      remove = function(_, mark) g.removed[#g.removed + 1] = mark end,
    },
    store = { loadMom = function() g.loads = (g.loads or 0) + 1; return g.saved end, saveMom = function(_, m) g.saved = m; g.saves = (g.saves or 0) + 1 end },
    events = { emit = function(_, type, data) g.sent[#g.sent + 1] = { type, data } end },
    mind = { online = function() return g.online end },
  }, { random = function() return o.random or 0 end })
  function g.tick(ms)
    g.now = g.now + (ms or MomService.EVERY_MS)
    g.s:tick(g.now, 0, 0)
  end
  return g
end

local function known(more)
  local m = Mom.make({ name = "Dana" }, function() return 0 end, "m1")
  m.house = NEAR
  for k, v in pairs(more or {}) do m[k] = v end
  return m
end

describe("MomService: who she is", function()
  it("a new child, no mind online: the dice say", function()
    local g = setup()
    g.tick()
    eq(g.saved, nil, "a child from before: his mind may know her")
    g.s:newChild()
    g.tick()
    eq({ g.saved.name, g.sent }, { Mom.NAMES[1], {} })
  end)

  it("a mind online is asked: three times, a minute apart", function()
    local g = setup({ online = true })
    g.tick(0)
    eq(#g.sent, 1, "at once")
    g.tick(MomService.ASK_MS - MomService.EVERY_MS)
    eq(#g.sent, 1)
    g.tick(MomService.EVERY_MS)
    eq(#g.sent, 2)
    for _ = 1, 10 do g.tick(MomService.ASK_MS) end
    eq(g.sent, { { "mom_wanted", {} }, { "mom_wanted", {} }, { "mom_wanted", {} } })
    eq(g.saved, nil)
    g.s:newChild()
    g.tick()
    truthy(g.saved, "no answer, and a new child: the dice")
  end)

  it("a new child is given time for the answer; then who she is stays", function()
    local g = setup({ online = true })
    g.s:newChild()
    g.tick()
    eq({ #g.sent, g.saved }, { 1, nil })
    g.s:set({ name = "Dana" })
    eq(g.saved.name, "Dana")
    g.s:set({ name = "Laura" })
    eq(g.saved.name, "Dana")
    g.tick(MomService.ASK_MS)
    eq(#g.sent, 1)
  end)

  it("two moms never have the same id", function()
    local g = setup()
    g.now = 5
    g.s:tick(5, 0, 0)
    g.s:set({})
    local first = g.saved.id
    g.s:forget()
    eq({ g.saved, g.s:record() }, { nil, nil })
    g.tick()
    g.s:set({})
    falsy(g.saved.id == first)
  end)
end)

describe("MomService: her house", function()
  it("one of the homes near enough; none, farther away; none, again later", function()
    local g = setup()
    g.s:set({})
    g.tick()
    eq({ g.saved.house, g.asked }, { NEAR, { MomService.HOUSE_MAX } })
    g = setup({ homes = { [MomService.HOUSE_MAX] = { FAR } } })
    g.s:set({})
    g.tick()
    eq({ g.saved.house, g.asked }, { FAR, { MomService.HOUSE_MAX, MomService.HOUSE_FAR } })
    g = setup({ homes = {} })
    g.s:set({})
    g.tick()
    eq(g.saved.house, nil)
    g.homes = { [MomService.HOUSE_MIN] = { NEAR } }
    g.tick()
    eq(g.saved.house, NEAR)
    local all = { FAR, NEAR, FAR }
    g = setup({ homes = { [MomService.HOUSE_MIN] = all }, random = 0.5 })
    g.s:set({})
    g.tick()
    eq(g.saved.house, all[2], "any of them")
    g = setup({ homes = { [MomService.HOUSE_MIN] = all }, random = 0.999 })
    g.s:set({})
    g.tick()
    eq(g.saved.house, all[3])
  end)

  it("she is made there once it is loaded, once", function()
    local g = setup({ saved = known() })
    g.tick()
    g.tick()
    eq({ g.made, g.saved.placed, g.asked, g.loads }, { {}, nil, {}, 1 })
    g.spot, g.canMake = { x = 205, y = 5, z = 1 }, false
    g.tick()
    eq(g.saved.placed, nil, "nowhere to stand")
    g.canMake = true
    g.tick()
    eq(g.made, { { Mom.mark(known()), known().look.hair, 205, 5, 1 } })
    eq({ g.saved.placed, g.saved.last }, { true, { x = 205, y = 5, z = 1 } })
    g.where = { x = 205, y = 5, z = 1, dead = false }
    g.tick()
    eq(#g.made, 1)
  end)
end)

describe("MomService: following her", function()
  local LAST = { x = 1, y = 2, z = 0 }

  it("where she is, dead or not, kept in the save", function()
    local g = setup({ saved = known({ placed = true, last = LAST }) })
    g.where = { x = 8.5, y = 9.5, z = 0, dead = false, seen = true }
    g.tick()
    eq({ g.saved.last, g.saved.dead, g.saved.away }, { { x = 8.5, y = 9.5, z = 0 }, nil, nil })
    eq(g.findMark, Mom.mark(g.saved))
    local saves = g.saves
    g.where.x = 7
    g.tick(MomService.EVERY_MS - 1)
    eq(g.saved.last.x, 8.5, "not yet time to look")
    g.where.x = 8.5
    g.tick()
    eq({ g.loads, g.asked }, { 1, {} }, "read from the save once; and no house is looked for: she is out there")
    eq(g.saves, saves, "nothing new, nothing saved")
    g.where = { x = 8.5, y = 9.5, z = 0, away = true }
    g.tick()
    eq(g.saved.away, true)
    g.where = { x = 8.5, y = 9.5, z = 0, dead = true }
    g.tick()
    eq({ g.saved.dead, g.saved.away }, { true, nil })
    g.where = nil
    g.tick()
    eq({ g.saved.dead, g.saved.lost }, { true, nil }, "her corpse is out of sight, or buried")
  end)

  it("found nowhere, she is lost, until she turns up", function()
    local g = setup({ saved = known({ placed = true, last = LAST }) })
    g.tick()
    eq({ g.saved.lost, g.made }, { true, {} })
    g.where = { x = 1, y = 2, z = 0, dead = false }
    g.tick()
    eq(g.saved.lost, nil)
  end)

  it("for the child: her, now, and what he has seen of her", function()
    local g = setup({ saved = known({ placed = true, last = LAST }) })
    eq(g.s:now(), nil, "not looked yet")
    g.where = { x = 8, y = 9, z = 0, dead = false, seen = true }
    g.tick()
    eq(g.s:now(), { x = 8, y = 9, z = 0, dead = false, seen = true })
    g.s:witnessed("turned")
    eq({ g.saved.met, g.s:now().met }, { true, true })
    g.s:witnessed("dead")
    eq({ g.saved.mourned, g.s:now().mourned }, { true, true })
    g.where = { x = 8, y = 9, z = 0, away = true }
    g.tick()
    eq(g.s:now(), nil, "out of the world")
  end)

  it("what the child knows, for the mind", function()
    local g = setup()
    eq(g.s:lead(0, 0), nil)
    g.s:set({ name = "Dana" })
    eq(g.s:lead(0, 0).name, "Dana")
  end)

  it("the game cannot find her (an error in it): no harm done", function()
    local g = setup({ saved = known({ placed = true, last = LAST }) })
    g.s.moms.find = function() error("changed") end
    truthy(not pcall(g.tick), "told by the wiring (COA_Child)")
    eq(g.saved.last, LAST)
  end)
end)

describe("MomService: brought here (the debug panel)", function()
  it("nobody yet: she is made, whatever the mind would have said", function()
    local g = setup({ online = true })
    truthy(g.s:spawnAt(10, 11, 0))
    eq({ #g.made, g.saved.placed, g.saved.last, g.saved.body }, { 1, true, { x = 10, y = 11, z = 0 }, 1 })
    g.s:spawnAt(12, 11, 0)
    eq(g.saved.body, 2)
  end)

  it("she exists: moved; dead: back, and the child has seen nothing yet", function()
    local g = setup({ saved = known({ placed = true, dead = true, met = true, mourned = true, lost = true, away = true, last = LAST }) })
    local old = Mom.mark(g.saved)
    truthy(g.s:spawnAt(10, 11, 0))
    eq(g.removed, { old })
    falsy(Mom.mark(g.saved) == old, "her corpse is not her any more")
    eq(g.made[1][1], Mom.mark(g.saved))
    eq({ g.saved.dead, g.saved.met, g.saved.mourned, g.saved.lost, g.saved.away, g.saved.name }, { nil, nil, nil, nil, nil, "Dana" })
  end)

  it("nowhere to stand there: false, and she stays as she was", function()
    local g = setup({ saved = known({ placed = true, met = true, last = { x = 1, y = 2, z = 0 } }) })
    g.canMake = false
    falsy(g.s:spawnAt(10, 11, 0))
    eq({ g.removed, g.saved.met, g.saved.last }, { {}, true, { x = 1, y = 2, z = 0 } })
  end)
end)
