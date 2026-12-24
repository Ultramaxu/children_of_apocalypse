-- Spec: the senses about the player's state and the world around him: wounds,
-- blood, drink, weather, his own needs, bodies (COA/domain/senses/). And which
-- goes first (minor ones last). How a remark comes about: senses_test.lua.
local Senses = require "COA/domain/Senses"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()
local R = CFG.reactions

-- A child who has had his first look, in a world to change. before: changes it
-- ahead of that look.
local function setup(before)
  local g = { s = Senses.new() }
  g.c = Child.new({ template = Templates.basic, random = function() return 0 end })
  g.c.cfg.musingEveryHours = math.huge -- his own thoughts: senses_musing_test.lua
  g.w = { now = 1000000, hours = 100, hour = 12, zombies = {}, bodies = {}, weather = {},
          player = { x = 1.5, y = 0.5, z = 0, seen = true, wearing = {}, wounds = {}, blood = 0, drunk = 0 },
          child = { x = 0.5, y = 0.5, z = 0, panic = 0, hunger = 0, thirst = 0, pantry = { foods = {}, drinks = {} } } }
  function g.look(ms)
    g.w.now = g.w.now + (ms or 0)
    local r = Senses.check(g.s, g.w, g.c)
    if r then Senses.spoke(g.s, g.w.now, r.minor) end
    return r
  end
  -- What he says of it once settled, his last remark long ago: its data, without the tone.
  function g.told(type)
    g.s.spokeAt = nil
    local r = g.look() or g.look(R[type].quietMs)
    if not r then return nil end
    eq(r.type, type)
    r.data.tone = nil
    return r.data, r.line
  end
  if before then before(g.w) end
  g.look()
  return g
end

local function wound(part, o)
  o = o or {}
  return { part = part, bleeding = o.bleeding ~= false, bitten = o.bitten or false,
           bandaged = o.bandaged or false, covered = o.covered or false }
end

describe("senses: the player's wounds", function()
  it("bleeding, he sees where", function()
    local g = setup()
    g.w.player.wounds = { wound("Left Hand"), wound("Neck") }
    local data, line = g.told("player_wounded")
    eq(data, { where = { "Left Hand", "Neck" } })
    eq(line, "playerWounded_calm")
    eq(g.told("player_wounded"), nil, "said")
  end)

  it("not under a bandage, nor under clothes, nor a wound that does not bleed", function()
    local g = setup()
    g.w.player.wounds = { wound("Left Hand", { bandaged = true }), wound("Groin", { covered = true }),
                          wound("Head", { bleeding = false }) }
    eq(g.told("player_wounded"), nil)
    g.w.player.wounds[2].covered = false
    eq(g.told("player_wounded"), { where = { "Groin" } }, "undressed")
  end)

  it("those there when he first saw the player are no news; the next one is", function()
    local g = setup(function(w) w.player.wounds = { wound("Head") } end)
    eq(g.told("player_wounded"), nil)
    g.w.player.wounds = { wound("Head"), wound("Neck") }
    eq(g.told("player_wounded"), { where = { "Neck" } })
  end)

  it("one he knows, covered and seen again, is no news; closed and open again, it is", function()
    local g = setup(function(w) w.player.wounds = { wound("Head") } end)
    g.w.player.wounds = { wound("Head", { covered = true }) }
    g.look()
    g.w.player.wounds = { wound("Head") }
    eq(g.told("player_wounded"), nil, "the hat off again")
    g.w.player.wounds = { wound("Head", { bleeding = false }) }
    g.look()
    g.w.player.wounds = { wound("Head") }
    eq(g.told("player_wounded"), { where = { "Head" } }, "bleeding again")
  end)

  it("a bite is another matter (COA/domain/Wakeups)", function()
    local g = setup()
    g.w.player.wounds = { wound("Neck", { bitten = true }) }
    eq(g.told("player_wounded"), nil)
  end)

  it("another wound: it has to settle again", function()
    local g = setup()
    g.w.player.wounds = { wound("Head") }
    g.look()
    g.look(R.player_wounded.quietMs - 1)
    g.w.player.wounds = { wound("Head"), wound("Neck") }
    eq(g.look(1), nil)
    truthy(g.look(R.player_wounded.quietMs))
  end)
end)

describe("senses: blood on the player", function()
  local function step(n) return CFG.bloodMin + n * CFG.bloodStep end

  it("enough of it: some, or lots", function()
    local g = setup()
    g.w.player.blood = CFG.bloodMin - 0.01
    eq(g.told("player_bloody"), nil, "a few drops")
    g.w.player.blood = CFG.bloodMin
    eq(g.told("player_bloody"), { amount = "some" })
    g.w.player.blood = CFG.bloodLots
    eq(g.told("player_bloody"), { amount = "lots" })
  end)

  it("a little more than he knows of is no news", function()
    local g = setup(function(w) w.player.blood = step(0) end)
    eq(g.told("player_bloody"), nil, "there at first")
    g.w.player.blood = step(1) - 0.01
    eq(g.told("player_bloody"), nil)
    g.w.player.blood = step(1) + 0.01
    truthy(g.told("player_bloody"))
  end)

  it("washed, then bloody again: news", function()
    local g = setup(function(w) w.player.blood = CFG.bloodLots end)
    g.w.player.blood = 0
    g.look()
    g.w.player.blood = CFG.bloodMin
    eq(g.told("player_bloody"), { amount = "some" })
  end)
end)

describe("senses: the player drunk", function()
  it("tipsy, then drunk; not again on the way down, until sober", function()
    local g = setup()
    g.w.player.drunk = CFG.drunkTipsy - 1
    eq(g.told("player_drunk"), nil)
    g.w.player.drunk = CFG.drunkTipsy
    local data, line = g.told("player_drunk")
    eq({ data, line }, { { level = "tipsy" }, "playerDrunk_tipsy_calm" })
    g.w.player.drunk = CFG.drunkVery
    eq(g.told("player_drunk"), { level = "drunk" })
    g.w.player.drunk = CFG.drunkTipsy
    eq(g.told("player_drunk"), nil, "sobering up")
    g.w.player.drunk = CFG.drunkVery
    eq(g.told("player_drunk"), nil, "he knows")
    g.w.player.drunk = 0
    g.look()
    g.w.player.drunk = CFG.drunkTipsy
    eq(g.told("player_drunk"), { level = "tipsy" }, "another evening")
  end)

  it("drunk already when he first saw them: no news", function()
    local g = setup(function(w) w.player.drunk = CFG.drunkVery end)
    eq(g.told("player_drunk"), nil)
  end)
end)

describe("senses: what is on the player, he has to see", function()
  it("wounds, blood, drink: none of it out of sight", function()
    for type, change in pairs({
      player_wounded = function(p) p.wounds = { wound("Head") } end,
      player_bloody = function(p) p.blood = CFG.bloodLots end,
      player_drunk = function(p) p.drunk = CFG.drunkVery end,
    }) do
      local g = setup()
      change(g.w.player)
      g.w.player.seen = false
      eq(g.told(type), nil, type)
      g.w.player.seen = true
      truthy(g.told(type), type .. ", seen")
    end
  end)
end)

describe("senses: the weather", function()
  it("thunder: a clap is enough, for a while", function()
    local g = setup()
    g.w.weather = { thunder = 1 }
    eq(g.look(), nil, "just now")
    g.w.weather = { thunder = 0 }
    local r = g.look(R.weather.quietMs)
    eq({ r.data.what, r.line, r.minor }, { "thunder", "weather_thunder_calm", true })

    g = setup()
    g.w.weather = { thunder = 1 }
    g.look()
    g.w.weather = {}
    g.w.child.panic = CFG.tonePanicked
    g.look(CFG.thunderMemoryMs - 1)
    g.w.child.panic = 0
    truthy(g.look(), "still in his ears")

    g = setup()
    g.w.weather = { thunder = 1 }
    g.look()
    g.w.weather = {}
    eq(g.look(CFG.thunderMemoryMs), nil, "long gone")
  end)

  it("rain, and cold where he is", function()
    local g = setup()
    g.w.weather = { raining = true, temperature = CFG.coldBelow }
    eq(g.told("weather"), { what = "rain" })
    eq(g.told("weather"), nil, "just as cold")
    g.w.weather = { temperature = CFG.coldBelow - 0.1 }
    eq(g.told("weather"), { what = "cold" })
  end)

  it("the first look is no news; again only after hours without it", function()
    local g = setup(function(w) w.weather = { raining = true } end)
    eq(g.told("weather"), nil, "raining when he came")
    g.w.hours = g.w.hours + CFG.weatherAgainHours - 0.1
    eq(g.told("weather"), nil, "raining still, or again")
    g.w.weather = {}
    g.w.hours = g.w.hours + CFG.weatherAgainHours
    g.look()
    g.w.weather = { raining = true }
    eq(g.told("weather"), { what = "rain" })
  end)

  it("rain all day is one remark", function()
    local g = setup()
    g.w.weather = { raining = true }
    truthy(g.told("weather"))
    for _ = 1, 5 do
      g.w.hours = g.w.hours + CFG.weatherAgainHours - 1
      eq(g.told("weather"), nil)
    end
  end)
end)

describe("senses: his own needs", function()
  it("hungry or thirsty with nothing on him; with something, he just has it", function()
    local g = setup()
    g.w.child.hunger = CFG.eatAtHunger - 0.01
    g.w.child.thirst = CFG.drinkAtThirst - 0.01
    eq(g.told("own_needs"), nil, "not yet")
    g.w.child.hunger, g.w.child.thirst = CFG.eatAtHunger, CFG.drinkAtThirst
    g.w.child.pantry = { foods = { { id = 1, rotten = false } }, drinks = { { id = 2 } } }
    eq(g.told("own_needs"), nil, "he has some")
    g.w.child.pantry = { foods = { { id = 1, rotten = true } }, drinks = {} }
    local data, line = g.told("own_needs")
    eq({ data, line }, { { need = "thirsty" }, "ownNeeds_thirsty_calm" })
    eq(g.told("own_needs"), { need = "hungry" }, "the food is rotten")
    eq(g.told("own_needs"), nil, "both said")
  end)

  it("said again when it has lasted for hours, or when it comes back", function()
    local g = setup()
    g.w.child.hunger = CFG.eatAtHunger
    truthy(g.told("own_needs"))
    g.w.hours = g.w.hours + CFG.needAgainHours - 0.1
    eq(g.told("own_needs"), nil)
    g.w.hours = g.w.hours + 0.1
    truthy(g.told("own_needs"), "hours later")
    g.w.child.hunger = 0
    g.look()
    g.w.child.hunger = CFG.eatAtHunger
    truthy(g.told("own_needs"), "hungry again")
  end)

  it("tired: up late at night", function()
    for hour, need in pairs({ [CFG.tiredFromHour - 0.1] = "none", [CFG.tiredFromHour] = "tired",
                              [CFG.tiredToHour - 0.1] = "tired", [CFG.tiredToHour] = "none" }) do
      local g = setup()
      g.w.hour = hour
      eq((g.told("own_needs") or { need = "none" }).need, need, "at " .. hour)
    end
  end)

  it("nothing when the game does not say how hungry he is, what he carries, or the hour", function()
    local g = setup()
    g.w.child.hunger, g.w.child.thirst = nil, nil
    eq(g.told("own_needs"), nil)
    g.w.child.hunger, g.w.child.thirst, g.w.child.pantry, g.w.hour = 1, 1, nil, nil
    eq(g.told("own_needs"), nil)
    g.w.child.pantry, g.w.hours = { foods = {}, drinks = {} }, nil
    eq(g.told("own_needs"), nil)
  end)
end)

describe("senses: bodies", function()
  local function body(id, seen) return { id = id, x = 3, y = 3, z = 0, seen = seen ~= false } end

  it("those he had not seen before; he says how many lie there", function()
    local g = setup(function(w) w.bodies = { body("a") } end)
    eq(g.told("bodies_near"), nil, "there when he came")
    g.w.bodies = { body("a"), body("b", false) }
    eq(g.told("bodies_near"), nil, "behind a wall")
    g.w.bodies = { body("a"), body("b"), body("c") }
    local data, line = g.told("bodies_near")
    eq({ data, line }, { { count = 3 }, "bodiesNear_calm" })
    g.w.bodies = {}
    g.look()
    g.w.bodies = { body("a"), body("b") }
    eq(g.told("bodies_near"), nil, "seen before")
  end)

  it("more come in sight: it has to settle again", function()
    local g = setup()
    g.w.bodies = { body("a") }
    g.look()
    g.look(R.bodies_near.quietMs - 1)
    g.w.bodies = { body("a"), body("b") }
    eq(g.look(1), nil)
    eq(g.look(R.bodies_near.quietMs).data.count, 2)
  end)
end)

describe("senses: what matters goes before small things", function()
  local AXE = { name = "Axe", gun = false, damage = CFG.weaponMinDamage }
  local QUIET = math.max(R.player_armed.quietMs, R.bodies_near.quietMs, R.player_wounded.quietMs)
  local BODY = { id = "a", x = 3, y = 3, z = 0, seen = true }

  it("both at once: the one that matters", function()
    truthy(R.player_armed.minor)
    falsy(R.bodies_near.minor)
    local g = setup()
    g.w.player.weapon, g.w.bodies = AXE, { BODY }
    g.look()
    local r = g.look(QUIET)
    eq({ r.type, r.minor }, { "bodies_near", nil })
  end)

  it("whichever comes first in the list", function()
    local g = setup()
    local reactions = {}
    for k, v in pairs(R) do reactions[k] = v end
    reactions.player_armed = { quietMs = 0, cooldownMs = 0, keepMs = 0, chance = { calm = 1 } }
    reactions.bodies_near = { minor = true, quietMs = 0, cooldownMs = 0, keepMs = 0, chance = { calm = 1 } }
    g.c.cfg.reactions = reactions
    g.w.player.weapon, g.w.bodies = AXE, { BODY }
    eq(g.look().type, "player_armed")
    eq(g.look().type, "bodies_near")
  end)

  it("a small remark does not hold it back; one that mattered does", function()
    local g = setup()
    g.w.player.weapon = AXE
    g.look()
    local r = g.look(QUIET)
    eq({ r.type, r.minor }, { "player_armed", true })
    g.w.bodies = { BODY }
    g.look()
    eq(g.look(QUIET).type, "bodies_near", "right after")
    g.w.player.wounds = { wound("Head") }
    g.look()
    eq(g.look(QUIET), nil, "now he waits")
    truthy(g.look(R.player_wounded.cooldownMs - QUIET))
  end)

  it("a small one waits after either", function()
    for _, minor in ipairs({ true, false }) do
      local g = setup()
      Senses.spoke(g.s, g.w.now, minor)
      g.w.player.weapon = AXE
      g.look()
      eq(g.look(QUIET), nil)
    end
  end)
end)
