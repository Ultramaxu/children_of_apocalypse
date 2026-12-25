-- COA_Child.lua
-- Wiring: the child's application service (COA/app/ChildService) with the
-- Project Zomboid adapters, hooked to game events. Decisions live in the
-- domain (COA/domain/Child), PZ details in the adapters (COA/adapters/*).
--
-- COA.Child is the API for the debug panel, and later the mind:
--   spawn("boy" | "girl") despawn() follow() stay() sit() hide() goTo(x, y, z) bring() say(text) nextTemplate()

require "COA/app/ChildService"
require "COA/app/MomService"
require "COA/app/Notices"
require "COA/domain/Templates"
require "COA/domain/Places"
require "COA/domain/Mom"
require "COA/domain/HouseRules"
require "COA/adapters/PZBody"
require "COA/adapters/PZWorld"
require "COA/adapters/PZStore"
require "COA/adapters/PZInventory"
require "COA/adapters/PZNotice"
require "COA/adapters/PZHouse"
require "COA/adapters/PZMom"
require "COA/domain/Belongings"

COA = COA or {}

local function log(msg) print("[COA-Child] " .. msg) end

local body = COA.Adapters.PZBody.new(log)
-- The child's personality (docs/templates.md). The debug panel can switch it.
local TEMPLATE_ORDER = { "cautious_smart", "basic" }
local TEMPLATE = COA.Domain.Templates[TEMPLATE_ORDER[1]]

local store = COA.Adapters.PZStore.new(log)

local world = COA.Adapters.PZWorld.new(body)
world:watchThunder()
world:watchDevices()
body.onConsumed = function() world:pantryChanged() end
local inventory = COA.Adapters.PZInventory.new(body)

body.toHand = function(id, from) return inventory:toHand(id, from) end
body.handBack = function(id) inventory:handBack(id) end
body.putAway = function(item) inventory:putAway(item) end

local house = COA.Adapters.PZHouse.new(body)
house.grab = function(item)
  inventory:grab(item)
  world:pantryChanged()
end

-- Is a mind there to react to what happens? (COA_Bridge, loaded later.)
local mind = { online = function() return COA.Bridge ~= nil and COA.Bridge.mindOnline() end }
-- Kahlua has no math.random: the domain gets PZ's generator.
local function random() return ZombRandFloat(0, 1) end

local moms = COA.Adapters.PZMom.new(body)
local mom = COA.App.MomService.new({
  moms = moms,
  store = store,
  events = { emit = function(_, type, data) COA.Bridge.emit(type, data) end },
  mind = mind,
  log = log,
}, { random = random })

local service = COA.App.ChildService.new({
  world = world,
  body = body,
  store = store,
  house = house,
  mom = mom,
  log = log,
  mind = mind,
}, { template = TEMPLATE, random = random })

local C = { service = service, mom = mom, body = body, inventory = inventory, lastError = nil }
COA.Child = C

-- What the player gives, takes, puts on and takes off (COA_Belongings, and
-- vanilla's own transfers).
inventory.onChange = function(what, item)
  world:pantryChanged()
  service:belongingsChanged(what, item)
end
inventory:watchTransfers()

-- A body is there (new, or back from the save).
local function arrived()
  if body:npc() then inventory:limitLoad() end
end

-- Run fn; if it throws, keep the error for the debug panel and the log.
local function try(label, fn)
  local ok, err = pcall(fn)
  if not ok then
    C.lastError = label .. ": " .. tostring(err)
    log("ERROR " .. C.lastError)
  end
  return ok
end

function C.spawn(sex) try("spawn", function() service:spawn(sex); arrived() end) end
function C.despawn() try("despawn", function() service:despawn() end) end
function C.follow() try("follow", function() service:order({ kind = "follow" }) end) end
function C.stay() try("stay", function() service:order({ kind = "stay" }) end) end
function C.sit() try("sit", function() service:order({ kind = "sit" }) end) end
function C.hide() try("hide", function() service:order({ kind = "hide" }) end) end
function C.goTo(x, y, z) try("goTo", function() service:order({ kind = "goto", x = x, y = y, z = z }) end) end
function C.say(text) try("say", function() service:say(text) end) end
function C.sayLine(key, vars) try("sayLine", function() service:sayLine(key, vars) end) end

-- Eat or drink now: "eat" | "drink" (the mind's eat / drink, or the player's
-- on the inventory window, who says which: the item's id).
function C.eatNow(kind, id) try("eatNow", function() service:eatNow(kind, id) end) end

-- Bandage a wound of the player's. part: that one, by its name (the mind's
-- treat_player); any: hidden ones too (the player asks, and shows him).
function C.treatPlayer(part, any)
  try("treatPlayer", function() service:treatPlayer({ part = part, any = any }) end)
end

-- Look for something in the building he is in (the mind's look_for): what, in
-- the player's words; words to know it by; room, if only there.
function C.lookFor(what, words, room)
  try("lookFor", function() service:lookFor({ what = what, words = words, room = room }) end)
end

-- Something to do at home (the mind's do_at_home). What he can't do is an
-- error, which goes back to the mind.
function C.doAtHome(o)
  local ok, err = service:doAtHome(o)
  if not ok then error("do at home: " .. err) end
end

-- To sleep, now, at home (the debug panel). What he can't do shows there.
function C.sleep() try("sleep", function() C.doAtHome({ activity = "sleep" }) end) end

-- What the mind makes of a talk for his hope (the mind's change_hope).
function C.rateHope(by) try("rateHope", function() service:rateHope(by) end) end

-- The player comforts him (COA_Comfort): "hug" | "pat" | "tears".
function C.comfort(how) try("comfort", function() service:comfort(how) end) end

-- He cries, now, if it is safe to (the debug panel).
function C.cry() try("cry", function() service:cry() end) end

-- His hope, 0..100, by hand (the debug panel).
function C.setHope(hope) try("setHope", function() service:setHope(hope) end) end

-- Who his mom is (the mind's set_mom; COA/domain/Mom: make).
function C.setMom(told) try("setMom", function() mom:set(told) end) end

-- His mom, about ten tiles from the player, now (the debug panel). What stands in the way shows there.
function C.spawnMom()
  try("spawnMom", function()
    if not moms:ready() then error("the Java half is missing, or older than this") end
    if not body:exists() then error("there is no child") end
    local at = moms.nearPlayer()
    if not at or not mom:spawnAt(at.x, at.y, at.z) then error("nowhere to put her near you") end
  end)
end

-- All his wounds gone (the debug panel).
function C.heal() try("heal", function() body:heal() end) end

-- The player talks to him (COA_Talk).
function C.playerTalked() try("playerTalked", function() service:playerTalked() end) end

-- The player points at (x, y, z) for him to look at (COA_Look). image: the
-- picture the Java half took of it (BridgeServer's GET /image), nil if none.
-- The mind sees it (look_at); with no mind, or no picture, he says a line.
function C.lookAt(x, y, z, image)
  try("lookAt", function()
    local npc = body:npc()
    if not npc then return end
    service:playerTalked()
    if not image or not (COA.Bridge and COA.Bridge.mindOnline()) then
      service:sayLine("lookAt")
      return
    end
    local distance = math.sqrt((npc:getX() - x) ^ 2 + (npc:getY() - y) ^ 2 + (npc:getZ() - z) ^ 2)
    COA.Bridge.emit("look_at", { image = image, distance = distance, state = C.status() })
  end)
end

-- What he wears and carries, by name, for the mind.
function C.carrying()
  local things = inventory:things()
  return things and COA.Domain.Belongings.forMind(things)
end

-- House rules (the mind's set_house_rule / drop_house_rule). A rule the
-- domain cannot follow is an error, which goes back to the mind.
function C.addHouseRule(rule)
  local _, err = service:addHouseRule(rule)
  if err then error("house rule: " .. err) end
end

function C.dropHouseRule(id)
  if not service:dropHouseRule(id) then error("no house rule " .. tostring(id)) end
end

-- His name: the mind tells it (set_name); kept in the save's identity
-- record and given to his body. "Child" until then.
function C.name()
  return store:identity().name or "Child"
end

function C.setName(name)
  name = tostring(name or "")
  if name == "" then return end
  local id = store:identity()
  id.name = name
  store:saveIdentity(id)
  local npc = body:npc()
  if npc then
    try("setName", function()
      npc:getDescriptor():setForename(name)
      npc:getDescriptor():setSurname("")
    end)
  end
end

-- Everything he says goes to the chat log, except the "..." he shows while
-- the mind thinks.
body.onSay = function(text)
  if text ~= "..." and COA.ChatLog then COA.ChatLog.add(C.name(), text) end
end

-- Switch to the next template (debug).
function C.nextTemplate()
  local current = service.template and service.template.name
  local nextName = TEMPLATE_ORDER[1]
  for i, name in ipairs(TEMPLATE_ORDER) do
    if name == current then nextName = TEMPLATE_ORDER[i % #TEMPLATE_ORDER + 1] end
  end
  try("template", function() service:setTemplate(COA.Domain.Templates[nextName]) end)
end

-- Every tick: snapshot, decide, apply. A failing tick is reported once per
-- distinct error and does not stop the next one.
local lastTickError
Events.OnTick.Add(function()
  local ok, err = pcall(function() service:tick() end)
  if not ok and tostring(err) ~= lastTickError then
    lastTickError = tostring(err)
    C.lastError = "tick: " .. lastTickError
    log("ERROR " .. C.lastError)
  end
end)

-- His mom: with him, or while he waits for the player to come back (she may be where they are).
local lastMomError
Events.OnTick.Add(function()
  if not moms:ready() or not (body:exists() or body:waiting()) then return end
  local ok, err = pcall(function()
    local p = getSpecificPlayer(0)
    mom:tick(getTimestampMs(), p:getX(), p:getY())
  end)
  if not ok and tostring(err) ~= lastMomError then
    lastMomError = tostring(err)
    C.lastError = "mom: " .. lastMomError
    log("ERROR " .. C.lastError)
  end
end)

-- The save's town: the spawn region nearest to where the player was the
-- first time we asked (worked out once per save, kept in the identity
-- record). Uses getSpawnRegionsAux: getSpawnRegions would announce
-- OnSpawnRegionsLoaded to every mod.
local function saveTown(id)
  if id.town == nil then
    local p = getSpecificPlayer(0)
    local ok, town = pcall(function()
      return COA.Domain.Places.nearestTown(SpawnRegionMgr.getSpawnRegionsAux(), p:getX(), p:getY())
    end)
    id.town = ok and town or false -- false: tried, unknown (not retried every hello)
    if not ok then log("town: " .. tostring(town)) end
    store:saveIdentity(id)
  end
  return id.town or nil
end

-- This save, for the mind (hello's context): its id and age (to keep the
-- mind's memories in step with the save), and what the persona needs.
function C.context()
  local id = store:identity()
  local context = { save_id = id.saveId, child_sex = id.sex } -- sex: nil until a child was spawned
  pcall(function()
    local d = getSpecificPlayer(0):getDescriptor()
    context.player_first_name = d:getForename()
    context.player_name = d:getForename() .. " " .. d:getSurname()
  end)
  pcall(function() context.world_hours = getGameTime():getWorldAgeHours() end)
  context.town = saveTown(id)
  return context
end

-- Zombies within range tiles of him, on his floor.
local function zombiesNear(npc, range)
  local n, list = 0, getCell():getZombieList()
  for i = 0, list:size() - 1 do
    local z = list:get(i)
    if not z:isDead() and math.floor(z:getZ()) == math.floor(npc:getZ())
        and math.abs(z:getX() - npc:getX()) <= range and math.abs(z:getY() - npc:getY()) <= range then
      n = n + 1
    end
  end
  return n
end

-- A short status for the mind (heartbeats, and what goes with each player line).
function C.status()
  local npc = body:npc()
  if not npc then return { present = false } end
  local m = service:mood()
  local status = {
    present = true,
    template = service.template and service.template.name,
    orders = service:orders(),
    pos = { x = npc:getX(), y = npc:getY(), z = npc:getZ() },
    alert = m.alert,
    hope = math.floor(m.hope + 0.5),
    spirits = service:spirits(),
    crying = service:crying() or nil,
  }
  -- The rest is nice to have: a failure must not cost the mind its status.
  pcall(function()
    local gt = getGameTime()
    status.time = { day = gt:getNightsSurvived() + 1, hour = gt:getHour(), minute = gt:getMinutes() }
    status.world_hours = gt:getWorldAgeHours() -- for the mind's memory (not shown to the model)
  end)
  pcall(function() status.mom = mom:lead(npc:getX(), npc:getY()) end) -- what he knows of her, no more
  pcall(function() -- his places, and the places the mind can pick from (COA_Places)
    if COA.Places then status.places = COA.Places.forMind() end
  end)
  pcall(function() -- home life: what he is doing, the house rules, the ones he broke unseen
    status.carrying = C.carrying()
    status.player_look = service:playerLook() -- as he last saw them
    status.first_aid = service:firstAid()
    status.player_clearing = service:playerClearing()
    status.home_activity = service:homeActivity()
    status.asleep = service:asleep() or nil
    status.asleep_on = service:asleepOn()
    status.sick = service:sickness()
    status.home = service:homeChoices()   -- what there is to do there; nil when he is not at home
    status.heard = service:heard()        -- on a TV or a radio, lately
    status.searching = service:searchState()
    local o = service:obedience() -- how willing he is to go along, 0..100 (none: the basic child)
    if o then status.willingness = math.floor(math.max(0, math.min(1, o)) * 100 + 0.5) end
    status.house_rules = COA.Domain.HouseRules.forMind(service:houseRules())
    local secrets = {}
    for i, s in ipairs(service:secrets()) do
      local h = s.hour or 0
      secrets[i] = { rule = s.rule, activity = s.activity,
                     at = string.format("%02d:%02d", math.floor(h), math.floor((h % 1) * 60)) }
    end
    if #secrets > 0 then status.secrets = secrets end
  end)
  pcall(function()
    local g = C.gauges()
    if g then status.health, status.food, status.water, status.energy = g.health, g.food, g.water, g.energy end
    local sq = npc:getCurrentSquare()
    status.outside = sq ~= nil and sq:isOutside()
    status.zombies_near = zombiesNear(npc, 15)
    status.bodies_near = service:bodiesInSight() -- dead bodies in his sight (8 tiles)
    local p = getSpecificPlayer(0)
    status.player_distance = math.sqrt((npc:getX() - p:getX()) ^ 2 + (npc:getY() - p:getY()) ^ 2)
  end)
  return status
end

-- The gauges for the child panel, 0..100 each; nil when there is no child.
-- Health, food and water are the game's; alert and hope his mood (alert as
-- he acts on it: his own or the game's panic, whichever is higher); energy, how
-- rested he is (COA/domain/Tiredness; a child who does not tire: always 100).
function C.gauges()
  local npc = body:npc()
  if not npc then return nil end
  local stats, m = npc:getStats(), service:mood()
  local ok, g = pcall(function()
    return {
      health = npc:getBodyDamage():getOverallBodyHealth(),
      food = (1 - stats:get(CharacterStat.HUNGER)) * 100,
      water = (1 - stats:get(CharacterStat.THIRST)) * 100,
      alert = math.max(m.alert, stats:get(CharacterStat.PANIC)),
      hope = m.hope,
      energy = 100 - (service:tiredness() or 0),
    }
  end)
  if not ok then
    C.lastError = "gauges: " .. tostring(g)
    return nil
  end
  return g
end

-- Status lines, for the debug panel.
function C.statusLines()
  local lines = {}
  local npc = body:npc()
  if not npc then
    lines[1] = "No child. Click Spawn."
  else
    local p = getSpecificPlayer(0)
    local dist = math.sqrt((npc:getX() - p:getX()) ^ 2 + (npc:getY() - p:getY()) ^ 2)
    local i = service.lastIntent or {}
    lines[#lines + 1] = string.format("pos %.1f, %.1f, %d   dist %.1f", npc:getX(), npc:getY(), math.floor(npc:getZ()), dist)
    lines[#lines + 1] = string.format("%s: orders %s   activity %s", tostring(service.template and service.template.name),
      tostring(service:orders().kind), service.child.treating and "first aid"
      or service.child.searching and "searching" or service:crying() and "crying" or tostring(service:homeActivity() or service.child.activity or "-"))
    lines[#lines + 1] = string.format("posture %s   gait %s", tostring(i.posture), tostring(i.gait))
    local m = service:mood()
    lines[#lines + 1] = string.format("health %.2f   state %s   tired %.0f%s", npc:getHealth(), npc:getActionStateName(),
      service:tiredness() or 0, service:asleep() and " (asleep)" or "")
    lines[#lines + 1] = string.format("alert %.1f (%s)   hope %.1f (%s)   hardship %.1f min (x%.2f)",
      m.alert, service.senses.tone or "busy", m.hope, service:spirits(), m.hardshipMs / 60000, m.efficiency)
    local day = m.hopeDay or { seen = 0, done = 0, up = 0, down = 0, held = 0 }
    lines[#lines + 1] = string.format("hope today: seen -%.1f   pastimes +%.1f   talk +%.1f -%.1f   comfort +%.1f",
      day.seen, day.done, day.up, day.down, day.held or 0)
    local look = world.look
    if look then
      lines[#lines + 1] = string.format("you: %s   blood %.2f   drunk %d   wounds %d   bodies %d", look.seen and "in sight" or "out of sight",
        look.blood, look.drunk, #look.wounds, #(world.dead or {}))
    end
    lines[#lines + 1] = moms:ready() and COA.Domain.Mom.debugLine(mom:record(), p:getX(), p:getY()) or "mom: needs the mod's new jar"
  end
  if C.lastError then lines[#lines + 1] = "ERROR " .. C.lastError end
  return lines
end

-- Save and load ---------------------------------------------------------------
-- The body is saved by Java (NpcStore); the orders by PZStore in ModData.

-- When that goes wrong, or the talk with the mind, the player is told
-- (COA/app/Notices).

local notices = COA.App.Notices.new({
  box = COA.Adapters.PZNotice.box,
  hint = COA.Adapters.PZNotice.hint,
  name = function() return store:identity().name end,
})

local function tellLoaded()
  try("notices", function()
    notices:loaded({
      java = coaNpcLoadAll ~= nil,
      savingOff = coaNpcSavingOff ~= nil and coaNpcSavingOff(),
      unbuilt = coaNpcUnbuiltCount and coaNpcUnbuiltCount() or 0,
    })
  end)
end

-- Next to the player, from wherever he is (the child panel).
function C.bring()
  if not try("bring", function()
    local how = service:bring()
    log("brought here: " .. how)
    if how == "new" then
      C.setName(store:identity().name)
      arrived()
    end
    notices:brought(how)
  end) then notices:brought("failed") end
end

-- Hair and skin (COA_Looks; o: see PZBody:changeLooks).
function C.changeLooks(o) try("changeLooks", function() body:changeLooks(o) end) end

-- "boy" | "girl"
function C.sex() return COA.Domain.ChildBody.sexOr(store:loadSex()) end

-- Is he out of the world, waiting for the player to come near?
function C.away() return body:waiting() end

-- A message to or from the mind was lost (COA_Bridge): "mismatch" | "error".
function C.tellMind(reason) try("notices", function() notices:mind(reason) end) end

-- The mind can't "read" or "save" the child's memories.
function C.tellMemory(what) try("notices", function() notices:memory(what) end) end

Events.OnSave.Add(function()
  if not coaNpcSaveAll then return end
  local count = coaNpcSaveAll()
  log("saved " .. tostring(count) .. " body(ies)")
  try("notices", function() notices:saved(count) end)
end)

Events.OnGameStart.Add(function()
  notices:newGame()
  if not coaNpcLoadAll then
    log("Java half missing: the child cannot be loaded")
    tellLoaded()
    return
  end
  log("loaded " .. tostring(coaNpcLoadAll()) .. " body(ies), pending " .. tostring(coaNpcPendingCount()))
  try("adopt", function() service:adoptLoaded(); arrived() end)
  tellLoaded()
end)

-- Each second: keep him if the game took him out of the world, and put a body
-- back (that one, or one from the save) once its square is loaded.
local nextPendingCheck = 0
Events.OnTick.Add(function()
  if not coaNpcPendingCount or getTimestampMs() < nextPendingCheck then return end
  nextPendingCheck = getTimestampMs() + 1000
  try("keep", function()
    if body:keepIfLost() then log("too far away: kept until you are near again") end
  end)
  if coaNpcPendingCount() == 0 then return end
  if coaNpcPlacePending() > 0 then try("adopt", function() service:adoptLoaded(); arrived() end) end
  tellLoaded()
end)
