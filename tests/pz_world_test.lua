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
  local function part(i, bleeding, bitten, bandaged)
    return { getType = function() return i end, getIndex = function() return i end, bleeding = function() return bleeding end,
             bitten = function() return bitten end, bandaged = function() return bandaged end }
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

  it("what bleeds or is bitten, bandaged or not", function()
    eq(read(player({ part(HAND, true, false, true), part(NECK, false, true, false), part(HEAD, false, false, false) }, {}, {})).wounds,
       { { part = "Left Hand", bleeding = true, bitten = false, bandaged = true, covered = false },
         { part = "Neck", bleeding = false, bitten = true, bandaged = false, covered = false } })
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
