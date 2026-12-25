-- Spec: PZWorld reads how the player looks to the child from the game (the
-- part of the snapshot COA/domain/Senses needs), the weather and the bodies near. With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function thing(o)
  return { class = o.class, getID = function() return o.id end, getDisplayName = function() return o.name end,
           getFullType = function() return o.type end, isRanged = function() return o.gun end,
           getMaxDamage = function() return o.damage end }
end

local AXE = thing({ class = "HandWeapon", name = "Axe", gun = false, damage = 1.5 })
local TORCH = thing({ class = "Flashlight", name = "Torch" })
local CAP = thing({ id = 4, name = "Cap", type = "Base.Hat_Cap" })

local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end

-- Runs fn with these globals of the game in place, and no printing.
local function with(globals, fn)
  local before = {}
  globals.instanceof = globals.instanceof or function(o, class) return o ~= nil and o.class == class end
  globals.print = globals.print or function() end
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

local function look(world, hands, now)
  local before, say = instanceof, print
  print = function() end -- it can't read the wounds of so simple a player, and says so
  instanceof = function(o, class) return o ~= nil and o.class == class end
  local p = { getPrimaryHandItem = function() return hands[1] end, getSecondaryHandItem = function() return hands[2] end,
              getWornItems = function()
                return { size = function() return 1 end, get = function()
                  return { getItem = function() return CAP end, getLocation = function() return "base:hat" end }
                end }
              end }
  local ok, r = pcall(function() return world:lookAt(p, { CanSee = function(_, who) return who == p end }, now) end)
  instanceof, print = before, say
  if not ok then error(r, 0) end
  return r
end

describe("PZWorld: how the player looks", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  it("clothes, and the weapon in either hand", function()
    local wearing = { { id = 4, name = "Cap", type = "Base.Hat_Cap", location = "base:hat" } }
    local axe = { name = "Axe", gun = false, damage = 1.5 }
    local seen = look(PZWorld.new(), { AXE, AXE }, 0)
    eq({ seen.seen, seen.wearing, seen.weapon }, { true, wearing, axe })
    eq(look(PZWorld.new(), { TORCH, AXE }, 0).weapon, axe, "the other hand")
    eq(look(PZWorld.new(), { TORCH }, 0).weapon, nil, "no weapon")
    eq(look(PZWorld.new(), {}, 0).weapon, nil, "empty hands")
  end)

  it("not read again every tick", function()
    local world = PZWorld.new()
    look(world, {}, 1000)
    eq(look(world, { AXE }, 1001).weapon, nil)
    eq(look(world, { AXE }, 2000).weapon.name, "Axe")
  end)
end)

describe("PZWorld: the player's wounds, blood and drink", function()
  local PZWorld = (require "COA/adapters/PZWorld")
  local HAND, NECK, HEAD = 0, 1, 2
  local NAMES = { [HAND] = "Left Hand", [NECK] = "Neck", [HEAD] = "Head" }
  local PARTS = {}
  for i = 0, 3 do PARTS[i] = { index = function() return i end } end
  local GAME = {
    BodyPartType = { getDisplayName = function(type) return NAMES[type] end },
    BloodBodyPartType = { MAX = PARTS[3], FromIndex = function(i) return PARTS[i] end },
    CharacterStat = { INTOXICATION = "intoxication" },
  }
  local function no() return false end
  local function part(i, bleeding, bitten, bandaged, other)
    local p = { scratched = no, isCut = no, deepWounded = no, isBurnt = no, getType = function() return i end, getIndex = function() return i end, bleeding = function() return bleeding end,
             bitten = function() return bitten end, bandaged = function() return bandaged end }
    if other then p[other] = function() return true end end
    return p
  end
  -- Clothes over a part, with a hole or not, and that much blood on all of it.
  local function clothes(location, over, hole, blood, o)
    o = o or {}
    local item = { class = o.class or "Clothing", getID = function() return 1 end, getDisplayName = function() return "It" end,
                   getFullType = function() return "Base.It" end, getCoveredParts = function() return list({ PARTS[over] }) end,
                   getVisual = function() return not o.noVisual and { getHole = function() return hole end } or nil end,
                   getBlood = function() return blood end }
    return { getItem = function() return item end, getLocation = function() return location end }
  end
  local function player(parts, worn, skin)
    return { getPrimaryHandItem = function() end, getSecondaryHandItem = function() end, getWornItems = function() return list(worn) end,
             getBodyDamage = function() return { getBodyParts = function() return list(parts) end } end,
             getHumanVisual = function() return { getBlood = function(_, p) return skin[p:index()] or 0 end } end,
             getStats = function() return { get = function(_, stat) return stat == "intoxication" and 35 or nil end } end }
  end
  local function read(p)
    local r
    with(GAME, function() r = PZWorld.new():lookAt(p, { CanSee = function() return true end }, 0) end)
    return r
  end

  it("a scratch, a cut, a deep wound or a burn too", function()
    for _, kind in ipairs({ "scratched", "isCut", "deepWounded", "isBurnt" }) do
      eq(read(player({ part(HAND, false, false, false, kind) }, {}, {})).wounds,
         { { part = "Left Hand", index = HAND, bleeding = false, bitten = false, bandaged = false, covered = false } }, kind)
    end
  end)

  it("his own wounds, read again at most every half second", function()
    local world, wounds = PZWorld.new(), nil
    with(GAME, function()
      wounds = world:ownWounds(player({ part(NECK, true, false, false) }, {}, {}), 0)
      eq(world:ownWounds(player({}, {}, {}), 499), wounds)
      eq(world:ownWounds(player({}, {}, {}), 500), {})
    end)
    eq({ wounds[1].part, wounds[1].index }, { "Neck", NECK })
  end)

  it("what bleeds or is bitten, bandaged or not", function()
    eq(read(player({ part(HAND, true, false, true), part(NECK, false, true, false), part(HEAD, false, false, false) }, {}, {})).wounds,
       { { part = "Left Hand", index = HAND, bleeding = true, bitten = false, bandaged = true, covered = false },
         { part = "Neck", index = NECK, bleeding = false, bitten = true, bandaged = false, covered = false } })
  end)

  it("covered by clothes, unless there is a hole; bandages and wounds are not clothes", function()
    local function covered(...)
      return read(player({ part(NECK, true, false, false) }, { ... }, {})).wounds[1].covered
    end
    eq(covered(clothes("base:scarf", NECK, 0, 0)), true)
    eq(covered(clothes("base:scarf", NECK, 0, 0, { noVisual = true })), true, "no visual to tell of a hole")
    eq(covered(clothes("base:scarf", NECK, 1, 0)), false, "a hole")
    eq(covered(clothes("base:scarf", NECK, 1, 0), clothes("base:jacket", NECK, 0, 0)), true, "a whole one over it")
    eq(covered(clothes("base:scarf", HEAD, 0, 0)), false, "elsewhere")
    eq(covered(clothes("base:wound", NECK, 0, 0)), false)
    eq(covered(clothes("base:back", NECK, 0, 0, { class = "InventoryContainer" })), false, "a bag")
  end)

  it("blood: the bloodiest of skin and clothes, over the whole body", function()
    local near = function(a, b) if math.abs(a - b) > 1e-9 then error("expected " .. b .. ", got " .. a, 2) end end
    near(read(player({}, {}, { [HAND] = 0.6, [HEAD] = 0.3 })).blood, 0.3)
    near(read(player({}, { clothes("base:hat", HEAD, 0, 0.5), clothes("base:back", HEAD, 0, 0.2) }, { [HAND] = 0.8 })).blood, 0.6)
  end)

  it("how drunk they are", function() eq(read(player({}, {}, {})).drunk, 35) end)

  it("what the game will not say is left out, and said once in the log", function()
    local said, world = {}, PZWorld.new()
    local p = player({}, {}, {})
    p.getBodyDamage = nil
    with({ BloodBodyPartType = GAME.BloodBodyPartType, CharacterStat = GAME.CharacterStat, print = function(t) said[#said + 1] = t end }, function()
      for now = 0, 5000, 1000 do
        eq(world:lookAt(p, { CanSee = function() return true end }, now).wounds, {})
      end
    end)
    eq(#said, 1)
    truthy(said[1]:find("the player's wounds", 1, true), said[1])
    eq(world.look.drunk, 35, "the rest is read")
  end)
end)

describe("PZWorld: the weather", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  it("claps of thunder since the last snapshot: heard, not only seen", function()
    local clap
    local world = PZWorld.new()
    with({ Events = { OnThunderEvent = { Add = function(f) clap = f end } },
           getClimateManager = function()
             return { isRaining = function() return false end, isSnowing = function() return false end, getAirTemperatureForCharacter = function() return 12 end }
           end }, function()
      world:watchThunder()
      clap(0, 0, true, true, false)
      clap(0, 0, false, false, true)
      clap(0, 0, false, true, false) -- lightning, far off
      eq(world:weather({}, 0), { thunder = 2, raining = false, temperature = 12 })
      eq(world:weather({}, 1).thunder, 0)
    end)
  end)

  it("rain, not snow; read again after a while", function()
    local rain, snow, world = true, false, PZWorld.new()
    with({ getClimateManager = function()
      return { isRaining = function() return rain end, isSnowing = function() return snow end, getAirTemperatureForCharacter = function() return 1 end }
    end }, function()
      eq(world:weather({}, 0).raining, true)
      snow = true
      eq(world:weather({}, 1).raining, true, "not every tick")
      eq(world:weather({}, 5000).raining, false)
    end)
  end)
end)

describe("PZWorld: the zombies near him", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  it("not the dead, nor a corpse the player drags (the game makes it a zombie again), nor one playing dead", function()
    local npc = { getX = function() return 10 end, getY = function() return 10 end, CanSee = function() return true end }
    local function zombie(x, o)
      o = o or {}
      return { getX = function() return x end, getY = function() return 10 end, getZ = function() return 0 end, getTarget = function() return o.target end,
               isDead = function() return o.dead or false end, isFakeDead = function() return o.fake or false end,
               isReanimatedForGrappleOnly = function() return o.dragged or false end }
    end
    local all = { zombie(11, { target = npc }), zombie(12, { dead = true }), zombie(13, { dragged = true }), zombie(14, { fake = true }),
                  zombie(29), zombie(31) }
    with({ getCell = function() return { getZombieList = function() return list(all) end } end }, function()
      local near = PZWorld.new():zombies(npc)
      eq({ #near, near[1].x, near[1].seen, near[1].targetsChild }, { 2, 11, true, true })
      eq({ near[2].x, near[2].seen, near[2].targetsChild }, { 29, false, false }, "far: not looked at")
    end)
  end)
end)

describe("PZWorld: dead bodies", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  it("those near him, seen or not, no animals; read again after a while", function()
    local function body(o) return { isAnimal = function() return o.animal or false end, getX = function() return o.x end, getY = function() return o.y end, seen = o.seen } end
    local at = { ["10,20,0"] = { body({ x = 10.5, y = 20.5, seen = true }), body({ x = 10.2, y = 20.2, animal = true }) },
                 ["15,21,0"] = { body({ x = 15.5, y = 21.5, seen = false }) }, ["40,20,0"] = { body({ x = 40, y = 20, seen = true }) } }
    local npc = { getX = function() return 11.7 end, getY = function() return 20.1 end, getZ = function() return 0 end,
                  CanSee = function(_, b) return b.seen end }
    local world = PZWorld.new()
    with({ getCell = function()
      return { getGridSquare = function(_, x, y, z)
        local dead = at[x .. "," .. y .. "," .. z]
        if x == 12 then return nil end -- not loaded
        return { getDeadBodys = function() return dead and list(dead) or nil end }
      end }
    end }, function()
      local both = { { id = "10,20,0,0", x = 10.5, y = 20.5, z = 0, seen = true }, { id = "15,21,0,0", x = 15.5, y = 21.5, z = 0, seen = false } }
      eq(world:bodies(npc, 0), both)
      at = {}
      eq(world:bodies(npc, 1), both)
      eq(world:bodies(npc, 5000), {})
    end)
  end)
end)

describe("PZWorld: first aid", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  local function bandage(id, power, o)
    o = o or {}
    return { getID = function() return id end, getDisplayName = function() return "Bandage" end, getBandagePower = function() return power end,
             getType = function() return o.type or "Bandage" end, isFavorite = function() return o.favorite == true end,
             isEquipped = function() return o.equipped == true end }
  end
  local function carrying(...)
    local items = { ... }
    return { getInventory = function()
      return { getAllEvalRecurse = function(_, fn)
        local out = {}
        for _, i in ipairs(items) do if fn(i) then out[#out + 1] = i end end
        return list(out)
      end }
    end }
  end

  it("the clean bandages on him and on the player; not favorites, nor what is worn", function()
    local him = carrying(bandage(1, 2), bandage(2, 0), bandage(3, 2, { type = "RippedSheetsDirty" }))
    local you = carrying(bandage(4, 3), bandage(5, 3, { favorite = true }), bandage(6, 1, { equipped = true }))
    with({}, function()
      local world = PZWorld.new()
      local kit = { his = { { id = 1, name = "Bandage", power = 2 } }, yours = { { id = 4, name = "Bandage", power = 3 } } }
      eq(world:firstAid(him, you, 0), kit)
      eq(world:firstAid(carrying(), carrying(), 999), kit, "not read again every tick")
      eq(world:firstAid(carrying(), carrying(), 1000), { his = {}, yours = {} })
    end)
  end)

  it("cared for: while his health window is open, or an action of the player's is on him", function()
    local npc, player, window, queue = {}, {}, nil, {}
    local function cared()
      local r
      with({ getSpecificPlayer = function() return player end,
             ISMedicalCheckAction = { getHealthWindowForPlayer = function(who) return who == npc and window or nil end },
             ISTimedActionQueue = { queues = { [player] = { queue = queue } } } }, function() r = PZWorld.new():cared(npc) end)
      return r
    end
    eq(cared(), false)
    queue[1], queue[2] = { otherPlayer = player }, { otherPlayer = npc }
    eq(cared(), true, "queued")
    for how, holds in pairs({ hug = true, pat = false, tears = false }) do
      queue[2] = { otherPlayer = npc, comfort = how }
      eq(cared(), holds, how .. ", on your way")
      queue[2].begun = true
      eq(cared(), holds and "hug", how)
    end
    queue[2] = nil
    eq(cared(), false, "on someone else")
    local open = true
    window = { getIsVisible = function() return open end, nested = { otherPlayer = player } }
    eq(cared(), true, "the window")
    window.nested.otherPlayer = nil
    eq(cared(), false, "vanilla took it down: one of you moved")
    window.nested.otherPlayer, open = player, false
    eq(cared(), false, "closed")
  end)

  it("the player has done nothing yet: no queue", function()
    with({ getSpecificPlayer = function() return {} end, ISMedicalCheckAction = { getHealthWindowForPlayer = function() end },
           ISTimedActionQueue = { queues = {} } }, function() eq(PZWorld.new():cared({}), false) end)
  end)
end)

describe("PZWorld: whose snapshot it is", function()
  local PZWorld = require "COA/adapters/PZWorld"
  it("yours, even while the game takes the child for the current player", function()
    local function somebody(x, kills)
      return { getX = function() return x end, getY = function() return 0 end, getZ = function() return 0 end,
               isSneaking = function() return false end, isDead = function() return false end,
               getZombieKills = function() return kills end,
               getStats = function() return { get = function() return 0 end } end }
    end
    local you, child = somebody(5, 10), somebody(9, 0)
    with({ getSpecificPlayer = function(i) return i == 0 and you or nil end, getPlayer = function() return child end,
           getTimestampMs = function() return 0 end, CharacterStat = {},
           getGameTime = function() return { getWorldAgeHours = function() return 1 end, getTimeOfDay = function() return 1 end } end },
      function()
        local world = PZWorld.new({ npc = function() return child end, walking = function() return false end,
                                    currentPath = function() return {} end })
        for _, part in ipairs({ "watchPlayerWindow", "hurtThisTick", "pantry", "ownWounds", "cared", "firstAid", "zombies",
                                "weather", "bodies", "takeHeard" }) do world[part] = function() end end
        world.lookAt = function() return {} end
        local w = world:snapshot()
        eq({ w.player.x, w.player.kills, w.child.x }, { 5, 10, 9 })
      end)
  end)
end)

describe("PZWorld: how sick he is", function()
  local PZWorld = require "COA/adapters/PZWorld"
  local function npc(o)
    return { getX = function() return 0 end, getY = function() return 0 end,
             getMoodles = function() return { getMoodleLevel = function(_, what) return what == "sick" and o.level or 0 end } end,
             getBodyDamage = function() return { getOverallBodyHealth = function() return o.health end, getNumPartsBleeding = function() return o.bleeding or 0 end } end,
             getAttackedBy = function() return o.zombie end }
  end

  it("as the game's own mood for it", function()
    with({ MoodleType = { SICK = "sick" } }, function() eq(PZWorld.sickOf(npc({ level = 3 })), 3) end)
  end)

  -- What the game takes for poison, at most, in one tick at normal speed (BodyDamage.Update).
  local POISON = 0.0035 * 3

  it("the little health it costs is the sickness; more, by a zombie, or while he bleeds, is not", function()
    local zombie = { getX = function() return 1 end, getY = function() return 1 end }
    local speed = 1
    with({ MoodleType = { SICK = "sick" }, instanceof = function(o, class) return o == zombie and class == "IsoZombie" end,
           getGameTime = function() return { getMultiplier = function() return speed end } end }, function()
      local function lost(drop, level, by, bleeding)
        local world = PZWorld.new()
        world:hurtThisTick(npc({ level = level, health = 100 }))
        local hurt = world:hurtThisTick(npc({ level = level, health = 100 - drop, zombie = by, bleeding = bleeding }))
        return hurt[1] and hurt[1].source
      end
      eq({ lost(POISON, 1), lost(POISON / 3, 1), lost(3, 1), lost(0.02, 0), lost(0.02, 1, nil, 1), lost(0.02, 1, zombie) },
         { "sickness", "sickness", "other", "other", "other", "zombie" })
      eq({ lost(0, 1), lost(POISON / 3, 0) }, {}, "none, or too little to tell")
      speed = 40
      eq({ lost(40 * POISON, 1), lost(3, 1) }, { "sickness", "other" }, "time runs faster")
    end)
  end)
end)
