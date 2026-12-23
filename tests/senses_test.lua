-- Spec: his senses (COA/domain/Senses.lua): what he notices about the player
-- and himself, whether he remarks on it, and in which tone. His alert decides
-- both. The senses themselves: COA/domain/senses/.
local Senses = require "COA/domain/Senses"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()
local ARMED, OUTFIT, GIVEN = CFG.reactions.player_armed, CFG.reactions.player_outfit, CFG.reactions.belongings

local AXE = { name = "Axe", gun = false, damage = CFG.weaponMinDamage }
local PISTOL = { name = "Pistol", gun = true, damage = CFG.weaponMinDamage + 1 }
local PEN = { name = "Pen", gun = false, damage = CFG.weaponMinDamage - 0.1 }

local nextId = 0
local function worn(name, location, type)
  nextId = nextId + 1
  return { id = nextId, name = name, location = location, type = type }
end
local SHIRT, JEANS = worn("Shirt", "base:shirt"), worn("Jeans", "base:pants")
local CAP, HELMET = worn("Cap", "base:hat"), worn("Helmet", "base:fullhat")
local JACKET, PACK = worn("Jacket", "base:jacket"), worn("Backpack", "base:back")

-- A child, his senses, and a world to change between looks. o: { template, roll }
local function setup(o)
  o = o or {}
  local g = { s = Senses.new(), roll = o.roll or 0 }
  g.c = Child.new({ template = o.template or Templates.basic, random = function() return g.roll end })
  g.w = { now = 1000000, zombies = {},
          player = { x = 1.5, y = 0.5, z = 0, seen = true, wearing = { SHIRT, JEANS } },
          child = { x = 0.5, y = 0.5, z = 0, panic = 0 } }
  -- He looks, ms later; what he remarks on (and counts as said, as the service does).
  function g.look(ms)
    g.w.now = g.w.now + (ms or 0)
    local r = Senses.check(g.s, g.w, g.c)
    if r then Senses.spoke(g.s, g.w.now, r.minor) end
    return r
  end
  -- The same, waited out: a first look, then again once it has settled.
  function g.settle(rule)
    local first = g.look()
    if first then return first end
    return g.look(rule.quietMs)
  end
  g.look()
  return g
end

describe("tone: his alert, in words", function()
  local function tone(c, panic, w)
    return c.behavior:tone(c, w or { child = { panic = panic } })
  end

  it("calm, uneasy, scared, panicked, each from its threshold", function()
    local c = Child.new({ random = function() return 0 end })
    eq(tone(c, 0), "calm")
    eq(tone(c, CFG.toneUneasy - 1), "calm")
    eq(tone(c, CFG.toneUneasy), "uneasy")
    eq(tone(c, CFG.toneScared - 1), "uneasy")
    eq(tone(c, CFG.toneScared), "scared")
    eq(tone(c, CFG.tonePanicked - 1), "scared")
    eq(tone(c, CFG.tonePanicked), "panicked")
  end)

  it("his own alert counts, not only the game's panic", function()
    local c = Child.new({ random = function() return 0 end, mood = { alert = CFG.toneScared } })
    eq(tone(c, 0), "scared")
  end)

  it("cautious_smart: none (not now) in a fight, fleeing, bolting or asleep", function()
    for _, state in ipairs({ { "fight", {} }, { "fleeing", {} }, { "flight", {} }, { "homeActivity", "sleep" } }) do
      local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end })
      eq(tone(c, 0), "calm", "before")
      c[state[1]] = state[2]
      eq(tone(c, 0), nil, state[1])
    end
    local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end })
    c.homeActivity = "read"
    eq(tone(c, 0), "calm", "reading")
  end)
end)

describe("senses: whether he remarks on it, and in which tone", function()
  it("calm: he does, once it has settled, and only once", function()
    local g = setup()
    g.w.player.weapon = AXE
    eq(g.look(), nil, "just now")
    eq(g.look(ARMED.quietMs - 1), nil, "not settled")
    eq(g.look(1), { type = "player_armed", line = "playerArmed_calm", minor = true,
                    data = { weapon = "Axe", kind = "melee", tone = "calm" } })
    eq(g.look(ARMED.cooldownMs), nil, "said")
  end)

  it("uneasy, the tone is another", function()
    local g = setup()
    g.w.player.weapon, g.w.child.panic = AXE, CFG.toneUneasy
    local r = g.settle(ARMED)
    eq({ r.data.tone, r.line }, { "uneasy", "playerArmed_uneasy" })
  end)

  it("too scared for small things: he waits, and says it when he is calmer", function()
    local g = setup()
    g.w.player.wearing, g.w.child.panic = { SHIRT, JEANS, CAP }, CFG.tonePanicked
    eq(g.settle(OUTFIT), nil)
    g.w.child.panic = 0
    eq(g.look(1).data, { put_on = { "Cap" }, tone = "calm" })
  end)

  it("still too scared when it is old news: he lets it go", function()
    local g = setup()
    g.w.player.wearing, g.w.child.panic = { SHIRT, JEANS, CAP }, CFG.tonePanicked
    g.look()
    g.look(OUTFIT.keepMs - 1)
    g.w.child.panic = 0
    truthy(g.look(0), "just in time")

    g = setup()
    g.w.player.wearing, g.w.child.panic = { SHIRT, JEANS, CAP }, CFG.tonePanicked
    g.look()
    g.look(OUTFIT.keepMs)
    g.w.child.panic = 0
    eq(g.look(OUTFIT.quietMs), nil)
  end)

  it("no tone (busy with zombies, asleep): he waits too", function()
    local g = setup({ template = Templates.cautious_smart })
    g.w.player.weapon, g.c.fight = AXE, {}
    eq(g.settle(ARMED), nil)
    g.c.fight = nil
    truthy(g.look(1))
  end)

  it("the dice may say no: then it is no longer news", function()
    local g = setup({ roll = ARMED.chance.calm })
    g.w.player.weapon = AXE
    eq(g.settle(ARMED), nil)
    g.roll = 0
    eq(g.look(ARMED.quietMs), nil)
  end)

  it("not one remark after another: he waits out the cooldown", function()
    local g = setup()
    g.c.cfg.reactions = { player_armed = { quietMs = 10, cooldownMs = 1000, keepMs = 5000, chance = { calm = 1 } } }
    g.w.player.weapon = AXE
    truthy(g.settle({ quietMs = 10 }), "the first")
    g.w.player.weapon = PISTOL
    g.look()
    eq(g.look(999), nil, "too soon")
    truthy(g.look(1), "now")
  end)

  it("something else changed: it has to settle again", function()
    local g = setup()
    g.w.player.wearing = { SHIRT, JEANS, CAP }
    g.look()
    g.look(OUTFIT.quietMs - 1)
    g.w.player.wearing = { SHIRT, JEANS, CAP, JACKET }
    eq(g.look(1), nil)
    eq(g.look(OUTFIT.quietMs - 1), nil)
    eq(g.look(1).data.put_on, { "Cap", "Jacket" })
  end)

  it("two things at once: one remark at a time", function()
    local g = setup()
    Senses.belongingsChanged(g.s, "given", { id = 900, name = "Apple" })
    g.w.player.weapon = AXE
    g.look()
    eq(g.look(math.max(GIVEN.quietMs, ARMED.quietMs)).type, "belongings")
    eq(g.look(1), nil, "the axe waits")
  end)

  it("a template with no such reaction: he takes it in, and says nothing", function()
    local g = setup()
    g.c.cfg.reactions = {}
    g.w.player.weapon = AXE
    eq(g.look(), nil)
    eq(g.look(), nil)
    g.c.cfg.reactions = CFG.reactions
    eq(g.settle(ARMED), nil, "he knows it by now")
  end)

  it("keeps the tone he is in, to show", function()
    local g = setup()
    g.w.child.panic = CFG.toneScared
    g.look()
    eq(g.s.tone, "scared")
  end)
end)

describe("senses: he has to see the player", function()
  local function unseen(change)
    local g = setup()
    g.w.player.weapon = AXE
    change(g.w)
    eq(g.settle(ARMED), nil)
    eq(g.look(ARMED.keepMs), nil)
    g.w.player.seen, g.w.player.z, g.w.player.x = true, 0, 0.5
    eq(g.look(1), nil, "seen again: it has to settle first")
    truthy(g.look(ARMED.quietMs), "then he notices")
  end

  it("not through walls", function() unseen(function(w) w.player.seen = false end) end)
  it("not on another floor", function() unseen(function(w) w.player.z = 1 end) end)
  it("not from afar", function() unseen(function(w) w.player.x = w.child.x + CFG.noticeTiles + 0.1 end) end)

  it("at the edge of noticing, and halfway up the stairs, he does", function()
    local g = setup()
    g.w.player.weapon = AXE
    g.w.player.x, g.w.player.z = g.w.child.x + CFG.noticeTiles, 0.6
    truthy(g.settle(ARMED))
  end)

  it("what is done to himself, he need not see", function()
    local g = setup()
    g.w.player.seen = false
    Senses.belongingsChanged(g.s, "put_on", { id = 901, name = "Hat" })
    eq(g.settle(GIVEN).data, { put_on = { "Hat" }, given = nil, tone = "calm" })
  end)
end)

describe("senses: the player armed", function()
  it("a gun is a gun", function()
    local g = setup()
    g.w.player.weapon = PISTOL
    eq(g.settle(ARMED).data, { weapon = "Pistol", kind = "gun", tone = "calm" })
  end)

  it("what the player held when he first saw them is no news", function()
    local g = setup()
    g.s = Senses.new()
    g.w.player.weapon = AXE
    eq(g.settle(ARMED), nil)
    g.w.player.weapon = PISTOL
    truthy(g.settle(ARMED), "another one is")
  end)

  it("a pen is no weapon", function()
    local g = setup()
    g.w.player.weapon = PEN
    eq(g.settle(ARMED), nil)
    eq(Senses.playerLook(g.s).holding, nil)
  end)

  it("one he knows is no news, until he has not seen it for long", function()
    local g = setup()
    g.w.player.weapon = AXE
    truthy(g.settle(ARMED))
    g.look(CFG.weaponFamiliarMs - 1) -- still in hand
    g.w.player.weapon = nil
    g.look(1)
    g.look(CFG.weaponFamiliarMs - 3)
    g.w.player.weapon = AXE
    eq(g.look(1), nil, "seen not so long ago")
    eq(g.look(ARMED.quietMs), nil)
    g.w.player.weapon = nil
    g.look()
    g.w.player.weapon = AXE
    eq(g.look(CFG.weaponFamiliarMs), nil, "settling")
    truthy(g.look(ARMED.quietMs), "news again")
  end)
end)

describe("senses: what the player wears", function()
  local function change(before, after)
    local g = setup()
    g.s = Senses.new()
    g.w.player.wearing = before
    g.look()
    g.w.player.wearing = after
    local r = g.settle(OUTFIT)
    if r then r.data.tone = nil end
    return r and r.data
  end

  it("put on, and taken off", function()
    eq(change({ SHIRT }, { SHIRT, CAP, PACK }), { put_on = { "Cap", "Backpack" } })
    eq(change({ SHIRT, CAP, PACK }, { SHIRT }), { took_off = { "Cap", "Backpack" } })
    eq(change({ SHIRT, CAP }, { SHIRT, JACKET }), { put_on = { "Jacket" }, took_off = { "Cap" } })
  end)

  it("one hat for another: only the new one", function()
    eq(change({ CAP }, { HELMET }), { put_on = { "Helmet" } })
  end)

  it("undressing is not his business", function()
    eq(change({ SHIRT, JEANS, JACKET }, {}), nil)
  end)

  it("underwear, wounds and small things he does not notice", function()
    eq(change({}, { worn("Boxers", "base:underwearbottom"), worn("Negligee", "base:dress", "Base.Dress_SatinNegligee"),
                    worn("Bandage", "base:bandage"), worn("Ring", "base:left_ringfinger"), worn("Socks", "base:socks"),
                    worn("Earrings", "base:ears"), worn("Locket", "base:necklace") }), nil)
    for _, location in ipairs({ "nose", "eartop", "lefteye", "righteye", "necklace_long", "beltextra", "handsleft" }) do
      eq(change({}, { worn("Something", "base:" .. location) }), nil, location)
    end
    eq(change({}, { worn("Scarf", "base:scarf"), worn("Boots", "base:shoes"), worn("Gas Mask", "base:maskeyes"), JEANS }),
       { put_on = { "Scarf", "Boots", "Gas Mask", "Jeans" } })
  end)

  it("back as it was before he said a word: no news", function()
    local g = setup()
    g.w.player.wearing = { SHIRT, JEANS, CAP }
    g.look()
    g.w.player.wearing = { JEANS, SHIRT }
    eq(g.settle(OUTFIT), nil)
  end)

  it("the same clothes in another order: nothing changed since he last looked", function()
    local g = setup()
    g.w.player.wearing = { SHIRT, JEANS, CAP, JACKET }
    g.look()
    g.w.player.wearing = { JACKET, CAP, JEANS, SHIRT }
    truthy(g.look(OUTFIT.quietMs))
  end)
end)

describe("senses: how the player looks, for the mind", function()
  it("nothing before he saw them", function()
    eq(Senses.playerLook(Senses.new()), nil)
  end)

  it("as he last saw them, underwear left out", function()
    local g = setup()
    g.w.player.wearing = { SHIRT, worn("Boxers", "base:underwearbottom"), CAP, worn("Wound", "base:wound"), worn("Watch", "base:leftwrist") }
    g.w.player.weapon = AXE
    g.look()
    eq(Senses.playerLook(g.s), { wearing = { "Shirt", "Cap", "Watch" }, holding = "Axe" })
    g.w.player.seen, g.w.player.weapon, g.w.player.wearing = false, PISTOL, {}
    g.look()
    eq(Senses.playerLook(g.s), { wearing = { "Shirt", "Cap", "Watch" }, holding = "Axe" }, "out of sight")
    g.w.player.seen = true
    g.w.player.weapon = nil
    g.look()
    eq(Senses.playerLook(g.s), { wearing = {}, holding = nil }, "seen again")
  end)
end)

describe("senses: the templates' settings", function()
  it("every tone he may remark in has a line, where the reaction has lines", function()
    for name, template in pairs(Templates) do
      local cfg = template:configFor()
      for _, sense in ipairs(Senses.LIST) do
        for tone, chance in pairs(cfg.reactions[sense.type].chance) do
          for _, variant in ipairs(sense.variants or { "" }) do
            local key = tostring(sense.line) .. (variant ~= "" and "_" .. variant or "") .. "_" .. tone
            if sense.line and chance > 0 then truthy(template.LINES[key], name .. ": " .. key) end
          end
        end
      end
    end
  end)
end)
