-- Spec: PZHouse (the containers of the building he is in, and looking inside
-- one) and what PZWorld reads of TVs and of what they say. With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local PZWorld = (require "COA/adapters/PZWorld")
local PZHouse = (require "COA/adapters/PZHouse")
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end
local function always(v) return function() return v end end

local function with(globals, fn)
  local before = {}
  globals.instanceof = function(o, class) return o ~= nil and o.class == class end
  globals.print = globals.print or function() end
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

local function item(name, category, inside)
  return { class = inside and "InventoryContainer" or "InventoryItem", getDisplayName = always(name), getType = always(name),
           getDisplayCategory = always(category), getInventory = always(inside and { getItems = always(list(inside)) }) }
end

-- A container of the game; filled when first opened.
local function container(type, loot, o)
  o = o or {}
  local c = { items = {}, explored = o.explored or false }
  if c.explored then c.items = loot end
  c.getType, c.getCustomName = always(type), always(o.name)
  c.isExplored = function() return c.explored end
  c.setExplored = function(_, v) c.explored = v end
  c.getItems = function() return list(c.items) end
  c.fill = function() c.items = loot end
  return c
end

local function object(...)
  local containers = { ... }
  return { getContainerCount = always(#containers), getContainerByIndex = function(_, i) return containers[i + 1] end,
           isLockedToCharacter = always(false) }
end

describe("PZHouse: the containers", function()
  local function game(squares, fn)
    local building = { getDef = always({ getX = always(0), getY = always(0), getX2 = always(3), getY2 = always(1), getMinLevel = always(-1), getMaxLevel = always(0) }) }
    local at = {}
    for x = 0, 3 do for y = 0, 1 do
      local s = squares[x .. "," .. y] or {}
      local own = s.building == nil and building or s.building
      at[x .. "," .. y .. ",0"] = { getX = always(x), getY = always(y), getZ = always(0), getBuilding = always(own),
        isFree = always(not s.objects), getRoom = always(s.room ~= false and { getName = always(s.room or "Kitchen") } or nil),
        getObjects = always(list(s.objects or {})), getWorldObjects = always(list(s.floor or {})) }
    end end
    with({ getCell = always({ getGridSquare = function(_, x, y, z) return at[x .. "," .. y .. "," .. z] end }),
           getTextOrNull = function(key) return key == "IGUI_ContainerTitle_fridge" and "Fridge" or nil end,
           getSpecificPlayer = always({}), ItemPicker = { fillContainer = function(c) c.fill() end } }, function()
      fn(PZHouse.new({ npc = always({ getCurrentSquare = always(at["1,1,0"]) }) }))
    end)
  end

  it("each with its name, its room and where to stand; none of the neighbours'", function()
    game({ ["0,0"] = { objects = { object(container("fridge", {}), container("cellar", {})) } },
           ["3,0"] = { objects = { object(container("crate", {}, { name = "Mum's box" })) }, building = {} } }, function(house)
      local spots = house:spots()
      eq(#spots, 2)
      eq({ spots[1].what, spots[1].room, spots[1].x, spots[1].y, spots[1].z }, { "Fridge", "kitchen", 0, 0, 0 })
      truthy(math.abs(spots[1].spotX) <= 1 and spots[1].spotY == 1 or spots[1].spotX == 1, "beside it")
      eq(spots[2].what, "cellar", "the game has no name for it")
      truthy(spots[1].id ~= spots[2].id)
    end)
  end)

  it("locked ones are left out; a name the player gave is used", function()
    local locked = object(container("crate", {}))
    locked.class, locked.isLockedToCharacter = "IsoThumpable", always(true)
    game({ ["0,0"] = { objects = { locked, object(container("crate", {}, { name = "Mum's box" })) } } }, function(house)
      local spots = house:spots()
      eq({ #spots, spots[1].what }, { 1, "Mum's box" })
    end)
  end)

  it("looking inside fills it the first time, as opening it does; bags in it too", function()
    local fridge = container("fridge", { item("Apple", "Food"), item("Lunch Bag", "Container", { item("Sandwich", "Food") }) })
    game({ ["0,0"] = { objects = { object(fridge) } } }, function(house)
      local id = house:spots()[1].id
      eq(house:lookIn(id), { { name = "Apple", type = "Apple", category = "Food" }, { name = "Lunch Bag", type = "Lunch Bag", category = "Container" },
                             { name = "Sandwich", type = "Sandwich", category = "Food" } })
      eq(fridge.explored, true)
      fridge.fill = function() error("filled twice") end
      eq(#house:lookIn(id), 3)
      eq(house:lookIn("nothing"), {})
    end)
  end)

  it("what he can eat as it is has its id: as the game's own double click would, and not frozen", function()
    local function eaten(o)
      local i = item("Stew", "Food")
      i.class, i.getID = "Food", always(7)
      i.getHungChange, i.isFrozen, i.isRotten, i.isBurnt = always(o.hunger or -0.1), always(o.frozen or false), always(o.rotten or false), always(o.burnt or false)
      i.isTainted, i.getOpeningRecipe = always(o.tainted or false), always(nil)
      i.getScriptItem = always({ isCantEat = always(o.closed or false) })
      i.isbDangerousUncooked, i.isCooked = always(o.raw or o.cooked or false), always(o.cooked or false)
      i.poison = o.poison
      local id
      game({ ["0,0"] = { objects = { object(container("fridge", { i })) } } }, function(house)
        local npc = house.body:npc()
        npc.isKnownPoison = function(_, what) return what.poison == true end
        id = house:lookIn(house:spots()[1].id)[1].food
      end)
      return id
    end
    eq({ eaten({}), eaten({ cooked = true }) }, { 7, 7 })
    for _, bad in ipairs({ "frozen", "rotten", "burnt", "closed", "raw", "poison", "tainted" }) do eq(eaten({ [bad] = true }), nil, bad) end
    eq(eaten({ hunger = 0 }), nil, "a spice")
  end)

  it("taking: those of its items, if they are still there", function()
    local apple, pear = item("Apple", "Food"), item("Pear", "Food")
    apple.getID, pear.getID = always(1), always(2)
    local lunch = item("Lunch Bag", "Container", { pear })
    lunch.getID = always(3)
    game({ ["0,0"] = { objects = { object(container("fridge", { apple, lunch })) } } }, function(house)
      local taken = {}
      house.grab = function(what) taken[#taken + 1] = what:getDisplayName() end
      local id = house:spots()[1].id
      house:lookIn(id)
      house:take(id, { 2, 1, 9 })
      eq(taken, { "Apple", "Pear" })
      house:take("nothing", { 1 })
      house.grab = function() error("no") end
      house:take(id, { 1 })
      eq(#taken, 2, "he is not stopped")
    end)
  end)

  it("what lies on a room's floor is a place to look, once a room", function()
    local function lying(name) return { getItem = always(item(name, "Tool")) } end
    game({ ["1,0"] = { floor = { lying("Hammer") } }, ["2,0"] = { floor = { lying("Saw") } } }, function(house)
      local spots = house:spots()
      eq({ #spots, spots[1].what, spots[1].room }, { 1, "floor", "kitchen" })
      eq(#house:lookIn(spots[1].id), 2)
    end)
  end)

  it("what the game will not have read: none, and nothing in it; he is not stopped", function()
    with({}, function()
      local house = PZHouse.new({ npc = function() error("gone") end })
      eq(house:spots(), nil)
      house.open.x = function() error("gone") end
      eq(house:lookIn("x"), {})
    end)
  end)

  it("in no building: none", function()
    with({}, function()
      eq(PZHouse.new({ npc = always({ getCurrentSquare = always({ getBuilding = always(nil) }) }) }):spots(), nil)
    end)
  end)
end)

describe("PZWorld: TVs", function()
  local function channel(name, number, o)
    local show = o.lines and { getStartStamp = always(720), getEndStamp = always(o.ends or 1080), getID = always("s1"),
                               getLines = always(list(o.lines)) }
    return { IsTv = always(true), GetName = always(name), GetFrequency = always(number), getAiringBroadcast = always(o.airing),
             getLastBroadcastID = always(o.last), getCurrentScript = always({ getStartDayStamp = always(0), getCurrentBroadcast = always(show) }) }
  end
  local function preset(name, number) return { getName = always(name), getFrequency = always(number) } end
  local LINE = { "a line" }

  local function read(channels, presets, device)
    local d = { getIsTurnedOn = always(true), canBePoweredHere = always(true), getChannel = always(203), isPlayingMedia = always(false),
                getDevicePresets = always({ getPresets = always(list(presets)) }) }
    for k, v in pairs(device or {}) do d[k] = v end
    local set = { class = "IsoTelevision", getDeviceData = always(d) }
    local tvs = { { x = 1, y = 2, z = 0 } }
    with({ getCell = always({ getGridSquare = always({ getObjects = always(list({ {}, set })) }) }),
           getZomboidRadio = always({ getScriptManager = always({ getCurrentTimeStamp = always(980), getChannelsList = always(list(channels)) }) }) },
         function() PZWorld.new():tvStates(tvs, 0) end)
    return tvs[1]
  end

  it("on, its channel, and which channels have something on: airing, or to start once he watches", function()
    local tv = read({ channel("A", 1, { airing = {} }), channel("B", 2, { lines = LINE }), channel("C", 3, { lines = LINE, last = "s1" }),
                      channel("D", 4, { lines = {} }), channel("E", 5, { lines = LINE, ends = 980 }), channel("F", 6, {}) },
                    { preset("A", 1), preset("B", 2), preset("C", 3), preset("D", 4), preset("E", 5), preset("F", 6), preset("G", 7) })
    eq({ tv.on, tv.powered, tv.tape, tv.channel }, { true, true, false, 203 })
    local on = {}
    for _, ch in ipairs(tv.channels) do on[ch.name] = ch.showing end
    eq(on, { A = true, B = true, C = false, D = false, E = false, F = false, G = false })
  end)

  it("what a TV or a radio says, since the last look; the player's own radio is where they are", function()
    local say
    local world = PZWorld.new()
    local function device(tv) return { getDeviceData = always({ getIsTelevision = always(tv), getChannel = always(203), getDeviceVolume = always(0.4) }) } end
    with({ Events = { OnDeviceText = { Add = function(f) say = f end } }, getZomboidRadio = always({ getChannelName = always("PawsTV") }),
           getSpecificPlayer = always({ getX = always(7), getY = always(8), getZ = always(0) }) }, function()
      world:watchDevices()
      say("g", "", 1.5, 2.5, 0, "Hello.", device(true))
      say("g", "", -1, -1, -1, "Over.", device(false))
      say("g", "", 1, 1, 0, nil, device(true))
      eq(world:takeHeard(), { { text = "Hello.", x = 1.5, y = 2.5, z = 0, source = "tv", channel = "PawsTV", volume = 0.4 },
                              { text = "Over.", x = 7, y = 8, z = 0, source = "radio", channel = "PawsTV", volume = 0.4 } })
      eq(world:takeHeard(), {})
    end)
  end)
end)

describe("PZWorld: the seats and beds of his house", function()
  it("each seat, which way it looks, if the game says, and whether it has a back; a bed once, not each of its halves; the taps", function()
    local function thing(name, facing, water)
      return { getProperties = always({ get = function(_, k) return ({ CustomName = name, Facing = facing })[k] end }),
               hasWater = always(water ~= nil), isTaintedWater = always(water == "tainted") }
    end
    local THINGS = { ["0,0"] = thing("Chair", "N"), ["1,0"] = thing("Couch", "E"), ["2,0"] = thing("Stool"),
                     ["0,2"] = thing("Bed", "S"), ["0,3"] = thing("Bed", "S"), ["2,2"] = thing("Fridge", "S"),
                     ["3,0"] = thing("Sink", "S", "clean"), ["3,3"] = thing("Toilet", "S", "clean"), ["3,2"] = thing("Rain Barrel", "S", "tainted"),
                     ["3,1"] = thing("Sink", "S") }
    local cell = { getGridSquare = function(_, x, y, z)
      if z > 0 then return nil end
      return { getX = always(x), getY = always(y), getZ = always(z), isFree = always(true),
               getRoom = always({ getName = always("Den") }), getObjects = always(list({ THINGS[x .. "," .. y] })) }
    end }
    with({ getCell = always(cell), getTimestampMs = always(0),
           getZomboidRadio = always({ getScriptManager = always({ getCurrentTimeStamp = always(0), getChannelsList = always(list({})) }) }) },
      function()
        local layout = PZWorld.new():homeLayout({ bounds = { x1 = 0, y1 = 0, x2 = 3, y2 = 3 } })
        eq(layout.seats, { { x = 0, y = 0, z = 0, room = "den", faceX = 0, faceY = -1, back = true },
                           { x = 1, y = 0, z = 0, room = "den", faceX = 1, faceY = 0, back = true }, { x = 2, y = 0, z = 0, room = "den" } })
        eq(layout.beds, { { x = 0, y = 2, z = 0, room = "den" } })
        eq(#layout.water, 1, "a tap that runs, with clean water; not the toilet")
        local tap = layout.water[1]
        eq({ tap.x, tap.y, tap.z, tap.room }, { 3, 0, 0, "den" })
        eq(math.max(math.abs(tap.spotX - 3), math.abs(tap.spotY)), 1, "where to stand")
      end)
  end)
end)
