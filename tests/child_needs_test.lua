-- Domain spec: eating and drinking (every child). Hungry or thirsty enough,
-- with food or drink on him, he eats or drinks some, at most every
-- consumeCooldownMs for each; nothing that is bad for him (he says so); not while
-- panicked. Told to (the mind's eat / drink), he does it now, or says he has
-- nothing. The game's hunger and thirst are 0..1 (0: full).
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()

local CRACKERS = { id = 11, name = "Crackers" }
local OLD_BREAD = { id = 12, name = "Bread", bad = "rotten" }
local WATER = { id = 21, name = "Water Bottle" }

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = 10.5, y = 0.5, z = 0, sneaking = false },
    child = { x = 0.5, y = 0.5, z = 0, walking = false, dead = false, panic = o.panic or 0,
              hunger = o.hunger or 0, thirst = o.thirst or 0,
              pantry = o.pantry or { foods = o.foods or {}, drinks = o.drinks or {} } },
    zombies = {},
  }
end

local function child(template)
  local c = Child.new({ template = template, random = function() return 0 end })
  c:order({ kind = "stay" })
  return c
end

describe("needs: eating", function()
  it("hungry enough, with food on him, he eats some", function()
    local i = child():decide(world({ hunger = CFG.eatAtHunger, foods = { CRACKERS } }))
    eq(i.consume, { kind = "eat", id = 11, portion = CFG.eatPortion })
  end)

  it("not hungry enough: he keeps it", function()
    eq(child():decide(world({ hunger = CFG.eatAtHunger - 0.01, foods = { CRACKERS } })).consume, nil)
  end)

  it("at most once every consumeCooldownMs", function()
    local c = child()
    c:decide(world({ now = 0, hunger = 0.5, foods = { CRACKERS } }))
    eq(c:decide(world({ now = CFG.consumeCooldownMs - 1, hunger = 0.5, foods = { CRACKERS } })).consume, nil)
    eq(c:decide(world({ now = CFG.consumeCooldownMs, hunger = 0.5, foods = { CRACKERS } })).consume.id, 11)
  end)

  it("never rotten food: he takes a fresh one, or says it is rotten", function()
    eq(child():decide(world({ hunger = 0.5, foods = { OLD_BREAD, CRACKERS } })).consume.id, 11)
    local c = child()
    local i = c:decide(world({ hunger = 0.5, foods = { OLD_BREAD } }))
    eq(i.consume, nil)
    truthy(i.say, "says so")
    eq(c:decide(world({ now = 1, hunger = 0.5, foods = { OLD_BREAD } })).say, nil, "not every tick")
  end)

  it("nothing else that would make him sick, or can't be eaten: he says why, once for each", function()
    for _, bad in ipairs({ "rotten", "raw", "closed", "frozen", "burnt", "poison", "tainted", "inedible" }) do
      local c = child()
      local w = world({ hunger = 0.5, foods = { { id = 1, name = "Steak", bad = bad } } })
      local i = c:decide(w)
      eq({ i.consume, i.say }, { nil, Templates.basic.LINES["bad_" .. bad][1] }, bad)
      w.now = CFG.consumeCooldownMs
      eq(c:decide(w).say, nil, "he said it")
      w.now = 2 * CFG.consumeCooldownMs
      w.child.pantry.foods[2] = { id = 2, name = "Bread", bad = "rotten" }
      truthy(c:decide(w).say, "another one")
      w.now = w.now + 1
      c:eatNow("eat")
      truthy(c:decide(w).say, "told to: he says it again")
    end
  end)

  it("not while panicked", function()
    eq(child():decide(world({ hunger = 0.5, panic = 100, foods = { CRACKERS } })).consume, nil)
  end)

  it("nothing about his pantry in the snapshot: nothing happens", function()
    local w = world({ hunger = 0.5 })
    w.child.pantry = nil
    eq(child():decide(w).consume, nil)
  end)
end)

describe("needs: drinking", function()
  it("thirsty enough, with a drink on him, he drinks some", function()
    eq(child():decide(world({ thirst = CFG.drinkAtThirst, drinks = { WATER } })).consume,
       { kind = "drink", id = 21, portion = CFG.drinkPortion })
    eq(child():decide(world({ thirst = CFG.drinkAtThirst - 0.01, drinks = { WATER } })).consume, nil)
  end)

  it("no tainted water: another drink, or he says so", function()
    local PUDDLE = { id = 22, name = "Water Bottle", bad = "tainted" }
    eq(child():decide(world({ thirst = 0.5, drinks = { PUDDLE, WATER } })).consume.id, WATER.id)
    local i = child():decide(world({ thirst = 0.5, drinks = { PUDDLE } }))
    eq({ i.consume, i.say }, { nil, Templates.basic.LINES.bad_tainted[1] })
  end)

  it("hungry and thirsty: a drink first, then food once the drink's cooldown is not in the way", function()
    local c = child()
    local both = { hunger = 0.5, thirst = 0.5, foods = { CRACKERS }, drinks = { WATER } }
    eq(c:decide(world(both)).consume.kind, "drink")
    both.now = 1
    eq(c:decide(world(both)).consume.kind, "eat", "each has its own cooldown")
  end)
end)

describe("needs: told to eat or drink", function()
  it("eats now, hungry or not", function()
    local c = child()
    c:eatNow("eat")
    eq(c:decide(world({ hunger = 0, foods = { CRACKERS } })).consume.kind, "eat")
    eq(c:decide(world({ now = 1, hunger = 0, foods = { CRACKERS } })).consume, nil, "once")
  end)

  it("drinks now", function()
    local c = child()
    c:eatNow("drink")
    eq(c:decide(world({ drinks = { WATER } })).consume.kind, "drink")
  end)

  it("with nothing to eat or drink, he says so", function()
    local c = child()
    c:eatNow("eat")
    local i = c:decide(world({}))
    eq(i.consume, nil)
    eq(i.say, Templates.basic.LINES.noFood[1])
    c:eatNow("drink")
    eq(c:decide(world({ now = 1 })).say, Templates.basic.LINES.noDrink[1])
  end)

  it("only rotten food: he says it is rotten", function()
    local c = child()
    c:eatNow("eat")
    eq(c:decide(world({ foods = { OLD_BREAD } })).say, Templates.basic.LINES.bad_rotten[1])
  end)
end)

describe("needs: every template", function()
  it("cautious_smart eats too", function()
    local i = child(Templates.cautious_smart):decide(world({ hunger = 0.5, foods = { CRACKERS } }))
    eq(i.consume.kind, "eat")
  end)
end)

describe("needs: edges", function()
  it("told to eat a particular one: that one, or nothing if it is gone or went bad", function()
    local APPLE = { id = 13, name = "Apple" }
    local c = child()
    c:eatNow("eat", APPLE.id)
    eq(c:decide(world({ foods = { CRACKERS, APPLE } })).consume.id, APPLE.id)
    c:eatNow("eat", 99)
    local i = c:decide(world({ now = 1, foods = { CRACKERS } }))
    eq({ i.consume, i.say }, { nil, Templates.basic.LINES.noFood[1] })
    c:eatNow("eat", OLD_BREAD.id)
    i = c:decide(world({ now = 2, foods = { CRACKERS, OLD_BREAD } }))
    eq({ i.consume, i.say }, { nil, Templates.basic.LINES.bad_rotten[1] })
    c:eatNow("eat")
    eq(c:decide(world({ now = 3, foods = { CRACKERS, APPLE } })).consume.id, CRACKERS.id, "any, next time")
  end)

  it("no hunger or thirst reading: as if full", function()
    local w = world({ foods = { CRACKERS }, drinks = { WATER } })
    w.child.hunger, w.child.thirst = nil, nil
    eq(child():decide(w).consume, nil)
  end)

  it("thirsty with nothing to drink, hungry with food: he still eats", function()
    eq(child():decide(world({ thirst = 0.5, hunger = 0.5, foods = { CRACKERS } })).consume.kind, "eat")
  end)
end)
