-- Spec: events that wake the mind (COA/domain/Wakeups.lua). Each tick the game
-- looks at the snapshot and notices what is worth a thought: many zombies
-- around him, the player or he getting hurt, the player back after a long
-- time away. Each comes once, and not again until it has calmed down.
local Wakeups = require "COA/domain/Wakeups"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()

local function zombies(n, dist)
  local list = {}
  for i = 1, n do list[i] = { id = "z" .. i, x = 0.5 + (dist or 5), y = 0.5, z = 0, seen = true } end
  return list
end

local function world(o)
  o = o or {}
  return {
    now = o.now or 0,
    hours = o.hours or 100,
    player = { x = o.px or 0.5, y = 0.5, z = 0, health = o.playerHealth or 100 },
    child = { x = 0.5, y = 0.5, z = 0, health = o.childHealth or 100, hurt = o.hurt or {} },
    zombies = o.zombies or {},
  }
end

local function types(list)
  local out = {}
  for i, e in ipairs(list) do out[i] = e.type end
  return out
end

describe("wakeups: many zombies", function()
  it("wakes the mind when more than the limit are near him", function()
    local s = Wakeups.new()
    eq(Wakeups.check(s, world({ zombies = zombies(CFG.manyZombies) }), CFG), {}, "not more than the limit")
    eq(Wakeups.check(s, world({ zombies = zombies(CFG.manyZombies + 1) }), CFG),
       { { type = "zombies_many", data = { count = CFG.manyZombies + 1 } } })
  end)

  it("only counts those within range", function()
    local s = Wakeups.new()
    eq(Wakeups.check(s, world({ zombies = zombies(CFG.manyZombies + 1, CFG.manyZombiesRange + 1) }), CFG), {})
  end)

  it("comes once, and again only after they thinned out", function()
    local s = Wakeups.new()
    local many = zombies(CFG.manyZombies + 1)
    Wakeups.check(s, world({ zombies = many }), CFG)
    eq(Wakeups.check(s, world({ zombies = many }), CFG), {}, "still there")
    eq(Wakeups.check(s, world({ zombies = zombies(CFG.manyZombiesRearm + 1) }), CFG), {}, "not thin enough")
    eq(Wakeups.check(s, world({ zombies = many }), CFG), {}, "back up: not again")
    Wakeups.check(s, world({ zombies = zombies(CFG.manyZombiesRearm) }), CFG)
    eq(types(Wakeups.check(s, world({ zombies = many }), CFG)), { "zombies_many" }, "after thinning out")
  end)
end)

describe("wakeups: hurt", function()
  it("wakes the mind when the player loses enough health", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ playerHealth = 100 }), CFG)
    eq(Wakeups.check(s, world({ playerHealth = 100 - CFG.hurtMinDrop + 1 }), CFG), {}, "a scratch")
    eq(Wakeups.check(s, world({ playerHealth = 100 - CFG.hurtMinDrop }), CFG),
       { { type = "player_hurt", data = {} } })
  end)

  it("adds up small losses, like bleeding", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ playerHealth = 100 }), CFG)
    local h = 100
    local got = {}
    for _ = 1, CFG.hurtMinDrop do
      h = h - 1
      for _, e in ipairs(Wakeups.check(s, world({ playerHealth = h }), CFG)) do got[#got + 1] = e.type end
    end
    eq(got, { "player_hurt" })
  end)

  it("not again before the cooldown, however much more is lost", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ now = 0, playerHealth = 100 }), CFG)
    Wakeups.check(s, world({ now = 1, playerHealth = 100 - CFG.hurtMinDrop }), CFG)
    eq(Wakeups.check(s, world({ now = CFG.hurtCooldownMs, playerHealth = 100 - 3 * CFG.hurtMinDrop }), CFG), {})
    eq(types(Wakeups.check(s, world({ now = CFG.hurtCooldownMs + 2, playerHealth = 100 - 3 * CFG.hurtMinDrop }), CFG)),
       { "player_hurt" }, "what was lost meanwhile still counts")
  end)

  it("healing raises the mark the next loss counts from", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ playerHealth = 80 }), CFG)
    Wakeups.check(s, world({ playerHealth = 90 }), CFG)
    eq(types(Wakeups.check(s, world({ playerHealth = 90 - CFG.hurtMinDrop }), CFG)), { "player_hurt" })
  end)

  it("the child's own hurt, and by what", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ childHealth = 100 }), CFG)
    eq(Wakeups.check(s, world({ childHealth = 100 - CFG.hurtMinDrop, hurt = { { source = "zombie" } } }), CFG),
       { { type = "child_hurt", data = { by = "zombie" } } })
  end)

  it("the child and the player each have their own cooldown", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({}), CFG)
    local both = Wakeups.check(s, world({ now = 1, playerHealth = 100 - CFG.hurtMinDrop,
                                          childHealth = 100 - CFG.hurtMinDrop }), CFG)
    eq(types(both), { "player_hurt", "child_hurt" })
  end)
end)

describe("wakeups: the player back after a long time away", function()
  local far = CFG.absenceTiles + 1

  it("wakes the mind when the player comes back close", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ hours = 100, px = far }), CFG)
    eq(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours, px = far }), CFG), {}, "still away")
    eq(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours + 1.4, px = CFG.backTiles - 1 }), CFG),
       { { type = "player_back", data = { hours = 3 } } }, "rounded hours")
  end)

  it("a short time away is nothing", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ hours = 100, px = far }), CFG)
    eq(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours * 0.5, px = 0.5 }), CFG), {})
    eq(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours * 2, px = 0.5 }), CFG), {}, "the clock started over")
  end)

  it("in between, coming nearer is not coming back", function()
    local s = Wakeups.new()
    Wakeups.check(s, world({ hours = 100, px = far }), CFG)
    eq(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours + 1, px = CFG.backTiles + 1 }), CFG), {})
    eq(types(Wakeups.check(s, world({ hours = 100 + CFG.absenceHours + 2, px = 0.5 }), CFG)), { "player_back" })
  end)
end)

describe("wakeups: his own line when no mind answers", function()
  it("has a line for each", function()
    eq(Wakeups.LINES, { zombies_many = "zombiesMany", player_hurt = "playerHurt", child_hurt = "childHurt",
                        player_bitten = "playerBitten", player_back = "playerBack", woken = "tooLoud",
                        sickness_hurts = "sicknessHurts" })
    for _, key in pairs(Wakeups.LINES) do truthy(Templates.basic.LINES[key], key) end
  end)
end)

describe("wakeups: distances, exactly", function()
  -- The child away from the origin, so sums and differences tell apart.
  local function at(o)
    local ww = world(o)
    ww.child.x, ww.child.y = 100.5, 200.5
    ww.player.x, ww.player.y = 100.5 + (o.pdx or 0), 200.5 + (o.pdy or 0)
    return ww
  end
  local function ring(n, dx, dy)
    local list = {}
    for i = 1, n do list[i] = { id = "z" .. i, x = 100.5 + dx, y = 200.5 + dy, z = 0 } end
    return list
  end

  it("zombies exactly at the range count; diagonally past it, not", function()
    local r = CFG.manyZombiesRange
    eq(#Wakeups.check(Wakeups.new(), at({ zombies = ring(CFG.manyZombies + 1, 0, r) }), CFG), 1, "straight north")
    eq(#Wakeups.check(Wakeups.new(), at({ zombies = ring(CFG.manyZombies + 1, -r, 0) }), CFG), 1, "straight west")
    eq(Wakeups.check(Wakeups.new(), at({ zombies = ring(CFG.manyZombies + 1, r * 0.75, r * 0.75) }), CFG), {},
       "diagonal, farther than the range")
  end)

  it("exactly absenceTiles away is not away yet", function()
    local s = Wakeups.new()
    Wakeups.check(s, at({ hours = 100, pdx = CFG.absenceTiles }), CFG)
    eq(Wakeups.check(s, at({ hours = 100 + CFG.absenceHours + 1, pdx = 0 }), CFG), {})
  end)

  it("away along y counts too", function()
    local s = Wakeups.new()
    Wakeups.check(s, at({ hours = 100, pdy = CFG.absenceTiles + 1 }), CFG)
    eq(types(Wakeups.check(s, at({ hours = 100 + CFG.absenceHours, pdy = 0 }), CFG)), { "player_back" })
  end)

  it("back at exactly backTiles, after exactly absenceHours", function()
    local s = Wakeups.new()
    Wakeups.check(s, at({ hours = 100, pdx = CFG.absenceTiles + 1 }), CFG)
    eq(Wakeups.check(s, at({ hours = 100 + CFG.absenceHours, pdx = CFG.backTiles }), CFG),
       { { type = "player_back", data = { hours = CFG.absenceHours } } })
  end)
end)

describe("wakeups: a bite on the player", function()
  local function look(s, wounds, o)
    local w = world()
    w.player.seen, w.player.wounds = true, wounds
    for k, v in pairs(o or {}) do w.player[k] = v end
    return Wakeups.check(s, w, CFG)
  end
  local function bite(part, o)
    local b = { part = part, bitten = true, bleeding = true, bandaged = false, covered = false }
    for k, v in pairs(o or {}) do b[k] = v end
    return b
  end

  it("wakes the mind once he sees it, and only once", function()
    local s = Wakeups.new()
    eq(look(s, {}), {})
    eq(look(s, { bite("Neck") }), { { type = "player_bitten", data = { where = { "Neck" } } } })
    eq(look(s, { bite("Neck") }), {})
    eq(look(s, { bite("Neck"), bite("Left Hand"), bite("Head", { bitten = false }) }),
       { { type = "player_bitten", data = { where = { "Left Hand" } } } })
  end)

  it("hidden, he does not know: under a bandage, under clothes, out of sight, on another floor", function()
    local s = Wakeups.new()
    look(s, {})
    eq(look(s, { bite("Neck", { bandaged = true }) }), {})
    eq(look(s, { bite("Neck", { covered = true }) }), {})
    eq(look(s, { bite("Neck") }, { seen = false }), {})
    eq(look(s, { bite("Neck") }, { z = 1 }), {})
    eq(look(s, { bite("Neck") }, { x = 0.5 + CFG.noticeTiles + 0.1 }), {})
    eq(#look(s, { bite("Neck") }), 1, "in plain sight")
  end)

  it("one he sees at his first look at the player is no news", function()
    local s = Wakeups.new()
    eq(look(s, { bite("Neck") }, { seen = false }), {}, "not a look yet")
    eq(look(s, { bite("Neck") }), {})
    eq(look(s, { bite("Neck") }), {})
  end)

  it("he has a line for it", function()
    truthy(Templates.basic.LINES[Wakeups.LINES.player_bitten])
  end)
end)
