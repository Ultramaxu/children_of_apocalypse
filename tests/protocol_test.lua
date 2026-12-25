-- Contract: what the game really sends the mind, and does with what the mind
-- sends (docs/protocol.md). The game's own wiring (COA_Bridge, COA_Child,
-- COA_Places) and everything below it run here on a faked engine.
--   sidecar/tests/examples/events.jsonl    made here, an event of every type:
--       the sidecar's tests check them against its schema and give them to the
--       mind. After a change on purpose: COA_WRITE_EXAMPLES=1 lua5.1 tests/run.lua
--   sidecar/tests/examples/commands.jsonl  made by the sidecar's tests, a
--       command of every kind: applied here.
local Json = require "COA/lib/Json"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local EXAMPLES = "sidecar/tests/examples/"
local SCHEMAS = "sidecar/src/coa_sidecar/schemas/"

local function readFile(path)
  local f = io.open(path)
  if not f then return "" end
  local text = f:read("*a")
  f:close()
  return text
end

local function lines(text)
  local out = {}
  for line in text:gmatch("[^\n]+") do out[#out + 1] = line end
  return out
end

-- The types (or actions) a schema knows: its if/then list.
local function schemaKinds(file, key)
  local kinds = {}
  for _, rule in ipairs(Json.decode(readFile(SCHEMAS .. file)).allOf) do
    kinds[#kinds + 1] = rule["if"].properties[key].const
  end
  table.sort(kinds)
  return kinds
end

local function keys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- The faked engine ---------------------------------------------------------------

local function nothing() end

local FAKED = { "COA", "Events", "getSpecificPlayer", "getTimestampMs", "getGameTime", "getCell", "SpawnRegionMgr", "CharacterStat",
                "ZombRandFloat", "isGamePaused", "coaBridgeStart", "coaBridgePush", "coaBridgeNextCommand",
                "coaBridgeMindOnline", "coaMapNotes", "coaMapMark", "print" }
local MODULES = { "COA/adapters/PZBody", "COA/adapters/PZWorld", "COA/adapters/PZStore", "COA/adapters/PZInventory",
                  "COA/adapters/PZNotice", "COA/adapters/PZHouse", "COA/adapters/PZMom", "COA_Child", "COA_Bridge", "COA_Places" }

local function noList() return { size = function() return 0 end } end

-- Runs fn(game) with the mod's client files loaded on it, then puts everything back.
local function inGame(fn)
  local globals, loaded, path = {}, {}, package.path
  for _, name in ipairs(FAKED) do globals[name] = _G[name] end
  for _, name in ipairs(MODULES) do loaded[name] = package.loaded[name] end
  package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. path

  local game = { sent = {}, inbox = {}, hints = {}, boxes = {}, said = {}, now = 1000, present = false, identity = { saveId = "1797-000001" } }
  local hooks = {}
  Events = setmetatable({}, { __index = function(_, name)
    return { Add = function(f) hooks[name] = hooks[name] or {}; table.insert(hooks[name], f) end }
  end })
  function game.fire(name) for _, f in ipairs(hooks[name] or {}) do f() end end

  local person = { getX = function() return 12.5 end, getY = function() return 20.25 end, getZ = function() return 0 end }
  local npc = setmetatable({
    getCurrentSquare = function() return { isOutside = function() return false end } end,
    getStats = function() return { get = function() return 0.25 end } end,
    getBodyDamage = function() return { getOverallBodyHealth = function() return 97.5 end } end,
    getDescriptor = function() return { setForename = nothing, setSurname = nothing } end,
  }, { __index = person })
  local player = setmetatable({
    getX = function() return 14.5 end,
    getCurrentSquare = function() return nil end, -- outside
    getDescriptor = function()
      return { getForename = function() return "Bob" end, getSurname = function() return "Smith" end }
    end,
  }, { __index = person })
  getSpecificPlayer = function() return player end
  getTimestampMs = function() return game.now end
  getGameTime = function()
    return { getNightsSurvived = function() return 1 end, getHour = function() return 13 end,
             getMinutes = function() return 5 end, getWorldAgeHours = function() return 30.5 end }
  end
  getCell = function() return { getZombieList = noList, getGridSquare = nothing } end
  SpawnRegionMgr = { getSpawnRegionsAux = function()
    return { { name = "Muldraugh, KY", points = { all = { { posX = 10, posY = 10 } } } } }
  end }
  CharacterStat = { HUNGER = "hunger", THIRST = "thirst", PANIC = "panic" }
  ZombRandFloat = function() return 0 end
  isGamePaused = function() return false end
  print = nothing
  coaMapNotes = function() return { { text = "food here", x = 30, y = 40 } } end
  coaBridgeStart = function() return "g1" end
  coaBridgePush = function(_, json)
    json = json:gsub('"error":"[^"]-%.lua:%d+: ', '"error":"') -- where in the code: changes with every edit
    table.insert(game.sent, json)
  end
  coaBridgeMindOnline = function() return true end
  coaBridgeNextCommand = function()
    local c = table.remove(game.inbox, 1)
    return c and { json = c.json, age = 0, problem = c.problem } or nil
  end

  local store = setmetatable({
    identity = function() return game.identity end,
    saveIdentity = function(_, id) game.identity = id end,
    saveSex = function(_, sex) game.identity.sex = sex end,
    loadPlaces = function() return game.places end,
    loadHouseRules = function() return game.rules end,
  }, { __index = function() return nothing end })
  local things = { items = {
    { id = 1, name = "Red T-shirt", kind = "clothes", worn = true, location = "base:tshirt" },
    { id = 2, name = "Apple", kind = "food" }, { id = 3, name = "Old Apple", kind = "food", bad = "rotten" },
    { id = 4, name = "Nails", kind = "other" }, { id = 5, name = "Nails", kind = "other" },
    { id = 6, name = "School Bag", kind = "bag", worn = true, location = "base:back" } }, bag = { id = 6, name = "School Bag" } }
  COA = setmetatable({ Adapters = {
    PZBody = { new = function()
      return { npc = function() return game.present and npc or nil end, exists = function() return game.present end,
               waiting = function() return false end, keepIfLost = function() return false end,
               spawnNearPlayer = function() game.present = true; return true end, adoptLoaded = nothing, apply = nothing,
               despawn = function() game.present = false end, release = function() game.present = false end,
               say = function(_, text) table.insert(game.said, text) end }
    end },
    PZWorld = { new = function() return { pantryChanged = nothing, watchThunder = nothing, watchDevices = nothing, homeLayout = function() return game.layout end, snapshot = function() return game.snap end } end },
    PZStore = { new = function() return store end },
    PZInventory = { new = function()
      return { watchTransfers = nothing, limitLoad = nothing, things = function() return things end }
    end },
    PZHouse = { new = function() return { spots = nothing } end },
    PZMom = { new = function()
      return { ready = function() return true end, houses = function() return { { x = 10, y = 300, x2 = 20, y2 = 310 } } end, spot = nothing }
    end },
    PZNotice = { box = function(text) table.insert(game.boxes, text) end, hint = function(text) table.insert(game.hints, text) end },
  } }, { __index = globals.COA })
  for _, name in ipairs(MODULES) do package.loaded[name] = name:find("adapters", 1, true) and true or nil end

  local ok, err = pcall(function()
    require "COA_Child"
    require "COA_Places"
    require "COA_Bridge"
    game.fire("OnGameStart")
    fn(game)
  end)
  for _, name in ipairs(FAKED) do _G[name] = globals[name] end
  for _, name in ipairs(MODULES) do package.loaded[name] = loaded[name] end
  package.path = path
  if not ok then error(err, 0) end
end

-- The next command, as the sidecar posts it. problem: what Java found wrong with it.
local function command(game, action, args, problem)
  game.commandId = (game.commandId or 0) + 1
  table.insert(game.inbox, { problem = problem, json = Json.encode({ session = "s1", id = game.commandId, action = action, args = args or {} }) })
  COA.Bridge.bridge:tick()
end

local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local HOUSE = { rooms = { { name = "livingroom", x = 5, y = 5, z = 0 } }, windows = {}, seats = {}, beds = {},
                tvs = { { x = 12, y = 8, z = 0, room = "livingroom", on = true, powered = true, tape = false, channel = 205,
                          channels = { { name = "PawsTV", channel = 205, showing = true }, { name = "TURBO", channel = 204, showing = false } } } } }

-- Every event ----------------------------------------------------------------------

local function everyEvent(game)
  local C, B = COA.Child, COA.Bridge
  local service = C.service
  game.fire("OnTick")                              -- hello and a heartbeat, with no child yet
  C.spawn("girl")                                  -- child_spawned, orders_changed
  B.helloSent, B.bridge.nextHeartbeatAt = false, nil
  B.bridge:tick()                                  -- a heartbeat with lists still empty
  service:setHome({ name = "the yellow house", x = 5, y = 5, z = 0 })
  service:avoid({ name = "the mall", x = 100, y = 20, z = 0, radius = 40 })
  local rule = service:addHouseRule({ kind = "forbid", text = "no TV", activity = "tv" })
  service.secretList = { { rule = "no TV", activity = "tv", hour = 22.5 } }
  service.child.homeActivity = "read"
  B.emit("hello", { game_session = B.session, child = C.status(), context = C.context() })
  B.emit("ping", { from = "debug panel" })
  B.emit("player_said", { text = 'Are you "ok"?', state = C.status() })
  C.goTo(7, 8, 0)                                  -- orders_changed, with a place

  local snap = { now = 0, hours = 100, hour = 12, zombies = {},
                 player = { x = 500, y = 5, z = 0, health = 100 }, child = { x = 5, y = 5, z = 0, health = 100, hurt = {} } }
  service:checkAreas(snap)
  service:checkWakeups(snap)
  local cfg = service.child.cfg
  snap.now, snap.hours = 1000, 100 + cfg.absenceHours
  snap.player = { x = 100, y = 20, z = 0, health = 100 - cfg.hurtMinDrop }
  snap.child = { x = 100, y = 20, z = 0, health = 100 - cfg.hurtMinDrop, hurt = { { source = "zombie" } } }
  for i = 1, cfg.manyZombies + 1 do snap.zombies[i] = { x = 101, y = 20 } end
  service:checkAreas(snap)                         -- entered_avoid_area
  service:checkWakeups(snap)                       -- zombies_many, player_hurt, child_hurt, player_back
  snap.now, snap.child.health, snap.child.hurt = snap.now + cfg.hurtCooldownMs, 100 - 2 * cfg.hurtMinDrop, { { source = "sickness" } }
  service:checkWakeups(snap)                       -- sickness_hurts
  service:belongingsChanged("given", { id = 1, name = "Apple" })
  service:belongingsChanged("taken", { id = 2, name = "Nails" })
  service:belongingsChanged("put_on", { id = 3, name = "Cap" })
  service:belongingsChanged("took_off", { id = 4, name = "Gloves" })
  local function settle(type)                      -- he looks, and again once it has settled
    local rule = cfg.reactions[type]
    snap.now = snap.now + rule.cooldownMs
    service:checkSenses(snap)
    snap.now = snap.now + rule.quietMs
    service:checkSenses(snap)
  end
  snap.child.asleep = true
  snap.heard = { { text = "Hi.", x = snap.child.x, y = snap.child.y, z = snap.child.z, source = "tv", channel = "PawsTV", volume = cfg.noiseVolume } }
  service:checkWakeups(snap)                       -- woken
  snap.heard, snap.child.asleep, service.child.talk = nil, nil, nil
  settle("belongings")                             -- belongings
  snap.player.seen, snap.player.wearing = true, {}
  service:checkSenses(snap)                        -- his first look at the player
  service:checkWakeups(snap)                       -- ...and for bites
  snap.player.weapon = { name = "Axe", gun = false, damage = cfg.weaponMinDamage }
  settle("player_armed")                           -- player_armed
  snap.player.wearing = { { id = 7, name = "Gas Mask", location = "base:maskeyes" } }
  settle("player_outfit")                          -- player_outfit, put on...
  snap.player.wearing = {}
  settle("player_outfit")                          -- ...and taken off
  snap.player.wounds = { { part = "Left Hand", bleeding = true }, { part = "Neck", bleeding = true, bitten = true } }
  service:checkWakeups(snap)                       -- his first look for bites was with none: player_bitten
  settle("player_wounded")                         -- player_wounded
  snap.child.wounds = { { part = "Head", index = 1, bleeding = true } }
  service:checkSenses(snap)
  snap.child.wounds[1].bandaged = true
  settle("was_treated")                            -- was_treated
  snap.firstAid = { his = {}, yours = {} }
  snap.zombies, snap.child.hurt = {}, {}           -- (or he would run)
  service:treatPlayer({})
  service.child:decide(snap)
  service:passNews(snap)
  service:checkSenses(snap)                        -- treated_player
  service.child.news = { { type = "crying", data = {} } }
  service:passNews(snap)                           -- crying
  C.mom:tick(1000, 14, 20)                         -- mom_wanted
  C.setMom({ name = "Dana", hair = "curly", hair_color = "brown", top = "jacket", top_color = "green" })
  C.mom:tick(2000, 14, 20)                         -- (a house for her, in the next status)
  service.child.news = { { type = "saw_mom", data = { seen = "turned" } } }
  service:passNews(snap)                           -- saw_mom, turned
  service.child.news = { { type = "saw_mom", data = { seen = "dead", how = "killed", by_player = true } } }
  service.lastSnap = snap                          -- (first_aid in the next status)
  service.child.crying = { untilAt = math.huge }
  B.emit("heartbeat", C.status())                  -- in tears, and knowing where mom's house is
  service:passNews(snap)                           -- saw_mom, dead
  service:comfort("hug")                           -- comforted: he stops
  service.child.crying = nil
  service:comfort("pat")
  snap.now = snap.now + cfg.comfortLineMs
  service:comfort("pat")                           -- ...and with nothing the matter
  snap.player.blood = cfg.bloodLots
  settle("player_bloody")                          -- player_bloody
  snap.player.drunk = cfg.drunkVery
  settle("player_drunk")                           -- player_drunk
  snap.child.pantry, snap.child.hunger = { foods = {}, drinks = {} }, 1
  settle("own_needs")                              -- own_needs
  service.child.lastMeal, snap.child.sick = { name = "Stew", hours = snap.hours }, 1
  snap.child.sickness = service.child:feeling(snap)
  settle("feeling_sick")                           -- feeling_sick (and in the next status)
  snap.bodies = { { id = "b1", seen = true } }
  snap.weather = { raining = true }
  settle("weather")                                -- weather
  snap.hours = snap.hours + cfg.musingEveryHours
  settle("musing")                                 -- musing
  service.child.news = { { type = "woke_up", data = { hours = 8.5, on = "seat" } } }
  service:passNews(snap)
  settle("woke_up")                                -- woke_up
  service.child.news = { { type = "got_supplies", data = { what = "water", outcome = "got", room = "kitchen", asked = false } },
                         { type = "got_supplies", data = { what = "water", outcome = "none", asked = true } },
                         { type = "got_supplies", data = { what = "food", outcome = "got", room = "kitchen", container = "Fridge", items = { "Apple" }, asked = true } } }
  service:passNews(snap)
  settle("got_supplies")                           -- got_supplies: told to, and of his own accord
  B.emit("heartbeat", C.status())                  -- with how the player looks
  local child = service.child
  child.behavior:watchCaught(child, snap, {}, rule, "tv")
  child.behavior:encounterOver(child, 0, 12000, 3)
  snap.player.kills = 0
  child:decide(snap)
  snap.player.kills = cfg.clearingKills
  child:decide(snap)
  child.behavior:encounterOver(child, 0, 12000, 3)
  service:passNews(snap)                           -- broke_rule, encounter_over, and one the player ended
  B.emit("heartbeat", C.status())                  -- with the player clearing them out
  snap.heard = {}
  for i = 1, cfg.broadcastLines do
    snap.heard[i] = { text = "Line " .. i, x = snap.child.x, y = snap.child.y, z = 0, source = "tv", channel = "PawsTV" }
  end
  settle("heard_broadcast")                        -- heard_broadcast
  snap.heard = nil
  child.freeAt = nil
  child.behavior:freeTime(child, snap)
  child:lookFor({ what = "a hammer", words = { "hammer" } })
  child.searching.spots = { { id = "f", x = 100, y = 20, z = 0, spotX = 100, spotY = 20, what = "Fridge", room = "kitchen" } }
  snap.home, snap.places, snap.child.x, snap.child.y = HOUSE, service:places(), 5.5, 5.5
  service:changePlaces(COA.Domain.Places.withHome(service:places(), HOME))
  snap.places = service:places()
  child.sleeping, child.tired.level, child.moodData.hope = "bed", 60, 20
  B.emit("heartbeat", C.status())                  -- at home, with the TV just heard, searching, asleep, and low on hope
  child.sleeping, child.moodData.hope = nil, 50
  child:lookFor({ what = "a hammer", words = { "hammer" } })
  snap.child.panic, child.moodData.alert = 0, 0
  child:decide(snap)                               -- in no building the faked engine knows
  service:passNews(snap)                           -- free_time, search_over
  child:lookFor({ what = "a hammer", words = { "hammer" } })
  child.searching.spots = { { id = "f", x = 6, y = 5, z = 0, spotX = 5, spotY = 5, what = "Fridge", room = "kitchen" } }
  child:decide(snap)
  snap.now = snap.now + cfg.searchLookMs
  snap.looked = { id = "f", items = { { name = "Hammer", type = "Hammer", category = "Tool" } } }
  child:decide(snap)
  service:passNews(snap)                           -- search_over, found
  snap.looked = nil
  C.lookAt(15.5, 24.25, 0, 7)                      -- look_at: the player points, the picture is image 7

  command(game, "follow")                          -- command_done
  command(game, "drop_house_rule", { id = "r9" })  -- command_done, not ok
  command(game, "fly")                             -- command_failed
  table.insert(game.inbox, { json = "{" })         -- command_failed, for no command in particular
  B.bridge.cfg.staleMs = -1
  command(game, "follow")                          -- command_dropped
  game.snap = { child = { dead = true } }
  service:tick()                                   -- child_died
  C.spawn("boy")
  C.despawn()                                      -- child_despawned
end

describe("protocol: events", function()
  it("the examples are what the game sends, an event of every type the schema knows", function()
    inGame(function(game)
      everyEvent(game)
      local types = {}
      for _, json in ipairs(game.sent) do types[Json.decode(json).type] = true end
      eq(keys(types), schemaKinds("Event.v1.json", "type"), "types")
      local now = table.concat(game.sent, "\n") .. "\n"
      if os.getenv("COA_WRITE_EXAMPLES") then
        local f = assert(io.open(EXAMPLES .. "events.jsonl", "w"))
        f:write(now)
        f:close()
      end
      local kept = lines(readFile(EXAMPLES .. "events.jsonl"))
      for i, json in ipairs(game.sent) do eq(json, kept[i], "event " .. i .. " (see the top of this file)") end
      eq(#game.sent, #kept, "how many")
    end)
  end)
end)

describe("protocol: what the player points at", function()
  local LINES = require("COA/domain/Templates").cautious_smart.LINES.lookAt

  it("with no mind to see it, or no picture of it, he says a line of his own", function()
    inGame(function(game)
      COA.Child.spawn("girl")
      game.sent = {}
      COA.Child.lookAt(15, 20, 0, nil)
      coaBridgeMindOnline = function() return false end
      COA.Child.lookAt(15, 20, 0, 7)
      eq(#game.said, 2)
      for _, line in ipairs(game.said) do truthy(line == LINES[1] or line == LINES[2] or line == LINES[3], line) end
      for _, json in ipairs(game.sent) do truthy(Json.decode(json).type ~= "look_at", "no look_at") end
    end)
  end)

  it("no child: nobody to look", function()
    inGame(function(game)
      COA.Child.lookAt(15, 20, 0, 7)
      eq(game.said, {})
      for _, json in ipairs(game.sent) do truthy(Json.decode(json).type ~= "look_at", "no look_at") end
    end)
  end)
end)

describe("protocol: commands", function()
  it("the game has a handler for every action the schema knows, and no other", function()
    inGame(function()
      eq(keys(COA.Bridge.bridge.handlers), schemaKinds("Command.v1.json", "action"))
    end)
  end)

  it("the mind's commands are applied, every one", function()
    inGame(function(game)
      COA.Child.spawn("girl")
      COA.Child.addHouseRule({ kind = "forbid", text = "no TV", activity = "tv" })
      local all = lines(readFile(EXAMPLES .. "commands.jsonl"))
      truthy(#all > 0, "examples")
      for _, json in ipairs(all) do
        game.sent = {}
        table.insert(game.inbox, { json = json })
        local service = COA.Child.service -- he is in his home, whatever the last command did
        local places = COA.Domain.Places.withHome(service:places(), HOME)
        service.lastSnap = { now = 0, home = HOUSE, places = places, child = { x = 5, y = 5, z = 0 }, player = { x = 5, y = 5, z = 0 } }
        COA.Bridge.bridge:tick()
        local replies = {}
        for _, e in ipairs(game.sent) do
          local event = Json.decode(e)
          if event.type:find("^command_") then replies[#replies + 1] = event.type .. " " .. tostring(event.data.ok) .. tostring(event.data.error or "") end
        end
        eq(replies, { "command_done true" }, json)
      end
    end)
  end)

  it("who the mom is, in the words the game knows", function()
    local Mom = require "COA/domain/Mom"
    local args = Json.decode(readFile(SCHEMAS .. "Command.v1.json"))["$defs"].set_mom.properties
    local function sorted(list) table.sort(list); return list end
    eq(args.name.maxLength, Mom.MAX_NAME)
    for key, known in pairs({ hair = Mom.HAIR, hair_color = Mom.HAIR_COLORS, top = Mom.TOPS, top_color = Mom.COLORS }) do
      eq(sorted(args[key].enum), keys(known), key)
    end
  end)

  it("every line the mind may ask him for is one he has", function()
    local asked = 0
    for _, json in ipairs(lines(readFile(EXAMPLES .. "commands.jsonl"))) do
      local c = Json.decode(json)
      if c.action == "say_line" then
        asked = asked + 1
        truthy(COA.Domain.Templates.basic.LINES[c.args.key], c.args.key)
      end
    end
    truthy(asked > 0, "examples")
  end)

  it("one Java found wrong is not applied: said where, and the player is told once", function()
    inGame(function(game)
      COA.Child.spawn("girl")
      game.identity.name = "Maya"
      command(game, "say", { text = 5 }, "$.args.text: not text")
      command(game, "say", { text = 6 }, "$.args.text: not text")
      eq(game.said, {}, "said")
      eq(#game.hints, 1, "hints")
      truthy(game.hints[1]:find("Maya's mind", 1, true), game.hints[1])
    end)
  end)

  it("memories the mind can't read, or save: the player is told", function()
    inGame(function(game)
      game.identity.name = "Maya"
      game.boxes = {} -- there was one at the start: no Java half here
      command(game, "memory_trouble", { what = "read", error = "$.facts: no" })
      command(game, "memory_trouble", { what = "save", error = "disk full" })
      eq({ #game.boxes, #game.hints }, { 1, 1 })
      truthy(game.boxes[1]:find("Maya's memories", 1, true), game.boxes[1])
    end)
  end)

  it("an event the mind could not take: the player is told, once for each reason", function()
    inGame(function(game)
      for _ = 1, 2 do
        command(game, "event_refused", { event = "heartbeat", reason = "mismatch", error = "$.data: no" })
        command(game, "event_refused", { event = "player_said", reason = "error", error = "KeyError" })
      end
      eq(#game.hints, 2)
      truthy(game.hints[1] ~= game.hints[2], "two texts")
    end)
  end)
end)

describe("protocol: his hope", function()
  it("the mind's rating of a talk changes it, and the debug panel sets it", function()
    inGame(function(game)
      command(game, "change_hope", { by = 4 }) -- no child: nothing, and no error
      COA.Child.setHope(100)
      COA.Child.spawn("girl")
      command(game, "change_hope", { by = 4 }) -- before his first tick
      eq({ COA.Child.service:mood().hope, COA.Child.lastError }, { 50, nil })
      COA.Child.service.lastSnap = { now = 0, hours = 30 }
      command(game, "change_hope", { by = 4 })
      eq(COA.Child.status().hope, 54)
      eq(COA.Child.status().spirits, "mid")
      COA.Child.setHope(0)
      eq({ COA.Child.status().hope, COA.Child.status().spirits }, { 0, "low" })
      COA.Child.setHope(100)
      eq({ COA.Child.status().hope, COA.Child.status().spirits }, { 100, "high" })
    end)
  end)
end)

describe("protocol: crying and comfort, from the panels", function()
  it("the debug panel makes him cry, the player's hug reaches him, and the status says so", function()
    inGame(function(game)
      local C = COA.Child
      C.comfort("hug") -- no child: nothing, and no error
      C.cry()
      C.spawn("girl")
      C.comfort("hug") -- before his first tick
      eq(C.lastError, nil)
      eq({ C.status().crying, C.service:mood().hope }, { nil, 50 })
      C.service.child.crying = { untilAt = math.huge }
      eq(C.status().crying, true)
      C.service.lastSnap = { now = 0, hours = 30 }
      C.comfort("hug")
      eq({ C.status().crying, C.service:mood().hope }, { nil, 50 + C.service.child.cfg.comforts.hug.hope })
      C.cry()
      eq(C.service.child.toCry, true)
    end)
  end)
end)

describe("the debug panel's Sleep", function()
  it("sends him to sleep as the mind does; when he can't, the panel shows why", function()
    inGame(function()
      local C, asked, no = COA.Child, {}, nil
      function C.service.doAtHome(_, o)
        asked[#asked + 1] = o
        if no then return nil, no end
        return true
      end
      C.sleep()
      eq({ asked, C.lastError }, { { { activity = "sleep" } }, nil })
      no = "he is not in his home"
      C.sleep()
      truthy(C.lastError:find("^sleep: .*he is not in his home$"), C.lastError)
    end)
  end)
end)
