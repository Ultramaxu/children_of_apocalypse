-- COA/adapters/PZWorld.lua
-- WorldPort adapter: reads Project Zomboid into the plain snapshot the domain
-- understands (see COA/domain/Child.lua). The only place the domain's view of
-- the world comes from. Add fields here as rules need them.

require "COA/domain/Belongings"

COA = COA or {}
COA.Adapters = COA.Adapters or {}
local Belongings = COA.Domain.Belongings

local PZWorld = {}
PZWorld.__index = PZWorld

-- body: the PZBody adapter, to find the child's IsoPlayer.
function PZWorld.new(body)
  return setmetatable({ body = body, playerSquare = nil, lastWindow = nil, claps = 0, said = {}, broken = {} }, PZWorld)
end

-- Something he can do without: read it, or, when the game will not have it
-- (after an update), leave it at that value from then on. Said once: the game
-- logs every error with its stack, and this runs all the time.
function PZWorld:optional(what, without, read, ...)
  if self.broken[what] then return without end
  local ok, v = pcall(read, ...)
  if ok then return v end
  self.broken[what] = true
  print("[COA-World] can't read " .. what .. ": " .. tostring(v))
  return without
end

-- The window object between two neighbouring squares, if any.
local function windowBetween(from, to)
  return from:getWindowTo(to) or from:getWindowFrameTo(to) or from:getWindowThumpableTo(to)
end

-- Safe = no broken glass left to cut him (frames and built windows have none).
local function isSafe(win)
  if instanceof(win, "IsoWindow") then return not (win:isSmashed() and not win:isGlassRemoved()) end
  return true
end

-- Notice the player climbing through a window: their square changes across
-- a window edge.
function PZWorld:watchPlayerWindow(p, now)
  local sq = p:getCurrentSquare()
  local prev = self.playerSquare
  self.playerSquare = sq
  if not sq or not prev or sq == prev then return end
  local win = windowBetween(prev, sq)
  if not win then return end
  local wsq = win:getSquare()
  self.lastWindow = {
    x = wsq:getX(), y = wsq:getY(), z = wsq:getZ(),
    north = win:getNorth(), safe = isSafe(win), at = now,
  }
end

local ZOMBIE_RANGE = 20 -- tiles: zombies farther from the child are left out
local SIGHT_TEST_RANGE = 16 -- tiles: line of sight is only tested this close (it costs)

-- Dead, to the eye: dead, playing dead, or a corpse being dragged (the game makes
-- it a zombie again for that, with health).
local function looksDead(z)
  return z:isDead() or z:isFakeDead() or z:isReanimatedForGrappleOnly()
end

-- Living zombies near the child, as plain positions. seen: a clear line of
-- sight from him (CanSee is LosUtil.lineClear: geometry only, no player view).
function PZWorld:zombies(npc)
  local list, zombies = {}, getCell():getZombieList()
  local cx, cy = npc:getX(), npc:getY()
  for i = 0, zombies:size() - 1 do
    local z = zombies:get(i)
    local dx, dy = math.abs(z:getX() - cx), math.abs(z:getY() - cy)
    if not looksDead(z) and dx <= ZOMBIE_RANGE and dy <= ZOMBIE_RANGE then
      local seen = dx <= SIGHT_TEST_RANGE and dy <= SIGHT_TEST_RANGE and npc:CanSee(z)
      -- id: tells zombies apart for as long as they exist
      list[#list + 1] = { id = tostring(z), x = z:getX(), y = z:getY(), z = z:getZ(), seen = seen,
                          targetsChild = z:getTarget() == npc }
    end
  end
  return list
end

-- How far he hears through walls: vanilla getDetectionRange (3.5 tiles,
-- adjusted by hearing traits, helmets, fatigue, drunkenness).
local function hearingOf(npc)
  local ok, v = pcall(function() return npc:getDetectionRange() end)
  return ok and v or nil
end

-- How sick he feels, 0..4: the game's own mood for it.
function PZWorld.sickOf(npc) return npc:getMoodles():getMoodleLevel(MoodleType.SICK) end

-- Being sick takes less than this in a tick (of 100) at normal speed: the game takes at
-- most 0.0105 for poison (BodyDamage.Update). More at once is something else.
local SICKNESS_DROP = 0.05

-- Is it being sick that cost him this much? Not while he bleeds: that takes as little.
local function isSickness(npc, lost)
  return PZWorld.sickOf(npc) > 0 and npc:getBodyDamage():getNumPartsBleeding() == 0
    and lost < SICKNESS_DROP * getGameTime():getMultiplier()
end

-- Damage this tick: his overall body health dropped. From a zombie if the
-- one that attacked him last is a zombie still within reach; from "sickness" if he is sick
-- and it is little (however little: it adds up); else "other".
function PZWorld:hurtThisTick(npc)
  local health = npc:getBodyDamage():getOverallBodyHealth()
  local before = self.health
  self.health = health
  if not before or health >= before then return {} end
  local lost = before - health
  local attacker = npc:getAttackedBy()
  local byZombie = attacker and instanceof(attacker, "IsoZombie")
    and math.abs(attacker:getX() - npc:getX()) <= 3 and math.abs(attacker:getY() - npc:getY()) <= 3
  if byZombie and lost > 0.01 then return { { source = "zombie" } } end
  if self:optional("what being sick costs him", false, isSickness, npc, lost) then return { { source = "sickness" } } end
  return lost > 0.01 and { { source = "other" } } or {}
end

local function panicOf(npc)
  local ok, v = pcall(function() return npc:getStats():get(CharacterStat.PANIC) end)
  return ok and v or 0
end

-- Overall body health, 0..100 (nil if the game will not say).
local function healthOf(chr)
  local ok, v = pcall(function() return chr:getBodyDamage():getOverallBodyHealth() end)
  return ok and v or nil
end

-- The game's world age in hours (nil if the game will not say).
local function worldHours()
  local ok, v = pcall(function() return getGameTime():getWorldAgeHours() end)
  return ok and v or nil
end

-- The hour of the day, 0..24 (nil if the game will not say).
local function timeOfDay()
  local ok, v = pcall(function() return getGameTime():getTimeOfDay() end)
  return ok and v or nil
end

-- The name of the room a character is in, lower case (nil outside).
local function roomOf(chr)
  local ok, v = pcall(function()
    local sq = chr:getCurrentSquare()
    local room = sq and sq:getRoom()
    return room and string.lower(room:getName()) or nil
  end)
  return ok and v or nil
end

-- What he can eat and drink: the food on him (his bag included), and containers
-- holding a beverage (water, juice, ...), as the vanilla Drink menu tells
-- them. Read at most every PANTRY_MS.
local PANTRY_MS = 1000

local function isDrink(item)
  local fc = item:getFluidContainer()
  if not fc or fc:isEmpty() then return false end
  local fluid = fc:getPrimaryFluid()
  return fluid ~= nil and fluid:isCategory(FluidCategory.Beverage)
end

-- Why he would not have that food or drink as it is, or nil (COA/domain/Pantry): what
-- the game's own double click leaves alone (ISInventoryPane), frozen food and tainted
-- water. The plainest reason first. npc: who would know a poison when he sees it.
function PZWorld.badness(item, npc)
  if not instanceof(item, "Food") then
    local fc = item:getFluidContainer()
    return fc:isTainted() and "tainted" or fc:isPoisonous() and "poison" or nil
  end
  if item:isRotten() then return "rotten" end
  if item:getScriptItem():isCantEat() then return item:getOpeningRecipe() and "closed" or "inedible" end
  if item:isBurnt() then return "burnt" end
  if item:isbDangerousUncooked() and not item:isCooked() then return "raw" end
  if item:isFrozen() then return "frozen" end
  if npc and npc:isKnownPoison(item) then return "poison" end
  if item:isTainted() then return "tainted" end
  return item:getHungChange() >= 0 and "inedible" or nil
end

-- To carry water in: empty, or with nothing but clean water in it, and not too big for
-- a child (a bucket, a petrol can).
local BOTTLE_LITRES = 3

local function isBottle(item)
  local fc = item:getFluidContainer()
  if not fc or fc:getCapacity() > BOTTLE_LITRES or not fc:canAddFluid(Fluid.Water) then return false end
  return fc:isEmpty() or (fc:isAllCategory(FluidCategory.Water) and not fc:isTainted() and not fc:isPoisonous())
end

local function pantryOf(npc)
  local foods, drinks, bottles = {}, {}, {}
  local items = npc:getInventory():getAllEvalRecurse(function(item)
    return instanceof(item, "Food") or isDrink(item) or isBottle(item)
  end)
  for i = 0, items:size() - 1 do
    local item = items:get(i)
    if instanceof(item, "Food") then
      foods[#foods + 1] = { id = item:getID(), name = item:getDisplayName(), bad = PZWorld.badness(item, npc) }
    elseif isDrink(item) then
      drinks[#drinks + 1] = { id = item:getID(), name = item:getDisplayName(), bad = PZWorld.badness(item, npc) }
    end
    if not instanceof(item, "Food") and isBottle(item) then
      bottles[#bottles + 1] = { id = item:getID(), name = item:getDisplayName(), filled = item:getFluidContainer():getFilledRatio() }
    end
  end
  return { foods = foods, drinks = drinks, bottles = bottles }
end

PZWorld.isDrink = isDrink

function PZWorld:pantry(npc, now)
  if not self.pantryData or now >= (self.pantryAt or 0) then
    self.pantryData, self.pantryAt = pantryOf(npc), now + PANTRY_MS
  end
  return self.pantryData
end

-- After he ate or drank, or was given or lost something: read his pantry again next tick.
function PZWorld:pantryChanged()
  self.pantryAt = 0
end

-- How the player looks to him (COA/domain/Senses). Read at most every LOOK_MS.
-- seen: a clear line between them (CanSee, as for zombies: whichever way he faces).
local LOOK_MS = 500

-- What someone wears, as COA/domain/Belongings' items (the few fields a look needs).
local function wearingOf(chr)
  local out, worn = {}, chr:getWornItems()
  for i = 0, worn:size() - 1 do
    local w = worn:get(i)
    local item = w:getItem()
    out[#out + 1] = { id = item:getID(), name = item:getDisplayName(), type = item:getFullType(),
                      location = tostring(w:getLocation()) }
  end
  return out
end

-- The weapon in their hands, or nil: what the game counts as one (pens too).
local function weaponOf(chr)
  local item = chr:getPrimaryHandItem()
  if not instanceof(item, "HandWeapon") then item = chr:getSecondaryHandItem() end
  if not instanceof(item, "HandWeapon") then return nil end
  return { name = item:getDisplayName(), gun = item:isRanged(), damage = item:getMaxDamage() }
end

-- The body parts whole clothes hide, by index. A hole (a bite makes one) shows
-- the skin; the bandages and wounds the game draws as clothes do not count.
local function coveredParts(chr)
  local covered, worn = {}, chr:getWornItems()
  for i = 0, worn:size() - 1 do
    local item = worn:get(i):getItem()
    if instanceof(item, "Clothing") and Belongings.slotOf(tostring(worn:get(i):getLocation())) then
      local parts, visual = item:getCoveredParts(), item:getVisual()
      for j = 0, parts:size() - 1 do
        local part = parts:get(j)
        if not visual or visual:getHole(part) == 0 then covered[part:index()] = true end
      end
    end
  end
  return covered
end

-- What a bandage is for (a fracture is not).
local function isWound(part)
  return part:bleeding() or part:bitten() or part:scratched() or part:isCut() or part:deepWounded() or part:isBurnt()
end

-- Their wounds (COA/domain/FirstAid). BodyPartType and BloodBodyPartType have
-- the same parts at the same index.
local function woundsOf(chr)
  local out, parts = {}, chr:getBodyDamage():getBodyParts()
  local covered -- only looked up for a wound
  for i = 0, parts:size() - 1 do
    local part = parts:get(i)
    if isWound(part) then
      covered = covered or coveredParts(chr)
      out[#out + 1] = { part = BodyPartType.getDisplayName(part:getType()), index = part:getIndex(), bleeding = part:bleeding(), bitten = part:bitten(),
                        bandaged = part:bandaged(), covered = covered[part:getIndex()] or false }
    end
  end
  return out
end

-- The blood on them, 0..1: over all body parts, the bloodiest of skin and clothes.
local function bloodOn(chr)
  local skin, worn, total = chr:getHumanVisual(), chr:getWornItems(), 0
  local n = BloodBodyPartType.MAX:index()
  for i = 0, n - 1 do
    local part = BloodBodyPartType.FromIndex(i)
    local most = skin:getBlood(part)
    for j = 0, worn:size() - 1 do most = math.max(most, worn:get(j):getItem():getBlood(part)) end
    total = total + most
  end
  return total / n
end

local function drunkOf(chr) return chr:getStats():get(CharacterStat.INTOXICATION) end

function PZWorld:lookAt(p, npc, now)
  if not self.look or now >= self.lookAgainAt then
    self.look = {
      seen = npc:CanSee(p), wearing = wearingOf(p), weapon = weaponOf(p),
      wounds = self:optional("the player's wounds", {}, woundsOf, p),
      blood = self:optional("the blood on the player", 0, bloodOn, p),
      drunk = self:optional("how drunk the player is", 0, drunkOf, p),
    }
    self.lookAgainAt = now + LOOK_MS
  end
  return self.look
end

-- First aid (COA/domain/FirstAid, COA/domain/behaviors/Care) ------------------

function PZWorld:ownWounds(npc, now)
  if not self.wounds or now >= self.woundsAgainAt then
    self.wounds = self:optional("his wounds", {}, woundsOf, npc)
    self.woundsAgainAt = now + LOOK_MS
  end
  return self.wounds
end

-- The clean bandages someone has on them, bags too. Not what they wear or
-- hold, nor their favorites (the game never lets those go).
local KIT_MS = 1000

local function bandagesOf(chr)
  local out = {}
  local items = chr:getInventory():getAllEvalRecurse(function(item)
    return item:getBandagePower() > 0 and not item:getType():find("Dirty", 1, true)
      and not item:isFavorite() and not item:isEquipped()
  end)
  for i = 0, items:size() - 1 do
    local item = items:get(i)
    out[#out + 1] = { id = item:getID(), name = item:getDisplayName(), power = item:getBandagePower() }
  end
  return out
end

function PZWorld:firstAid(npc, p, now)
  if not self.kit or now >= self.kitAgainAt then
    self.kit = { his = self:optional("his bandages", {}, bandagesOf, npc),
                 yours = self:optional("the player's bandages", {}, bandagesOf, p) }
    self.kitAgainAt = now + KIT_MS
  end
  return self.kit
end

-- Is the player checking or treating him: his health window open, or an
-- action on him under way (vanilla's have the patient in otherPlayer)? The
-- window stays known once taken down: then it has no otherPlayer any more. Comforting
-- him (COA_Comfort) counts only for a hug: "hug", once it has begun.
local function caredFor(npc)
  local window = ISMedicalCheckAction.getHealthWindowForPlayer(npc)
  if window and window:getIsVisible() and window.nested.otherPlayer then return true end
  local mine = ISTimedActionQueue.queues[getSpecificPlayer(0)]
  for _, action in ipairs(mine and mine.queue or {}) do
    if action.otherPlayer == npc and (not action.comfort or action.comfort == "hug") then
      return action.comfort and action.begun and "hug" or true
    end
  end
  return false
end

function PZWorld:cared(npc)
  return self:optional("whether the player treats him", false, caredFor, npc)
end

-- The weather (COA/domain/senses/Weather, COA/domain/Mood). A clap of thunder
-- is an event of the game: counted here until the next snapshot.
local WEATHER_MS = 1000

function PZWorld:watchThunder()
  Events.OnThunderEvent.Add(function(_, _, strike, _, rumble)
    if strike or rumble then self.claps = self.claps + 1 end
  end)
end

local function weatherAt(npc)
  local climate = getClimateManager()
  return { raining = climate:isRaining() and not climate:isSnowing(), temperature = climate:getAirTemperatureForCharacter(npc, false) }
end

function PZWorld:weather(npc, now)
  if not self.sky or now >= self.skyAgainAt then
    self.sky = self:optional("the weather", {}, weatherAt, npc)
    self.skyAgainAt = now + WEATHER_MS
  end
  local claps = self.claps
  self.claps = 0
  return { thunder = claps, raining = self.sky.raining, temperature = self.sky.temperature }
end

-- The dead bodies near him, people's (zombies' too). id: where it lies, as
-- the game makes new objects for them on every load.
local BODIES_MS = 1000
local BODY_RANGE = 8 -- tiles

local function bodiesNear(npc)
  local out, cell = {}, getCell()
  local cx, cy, z = math.floor(npc:getX()), math.floor(npc:getY()), math.floor(npc:getZ())
  for x = cx - BODY_RANGE, cx + BODY_RANGE do
    for y = cy - BODY_RANGE, cy + BODY_RANGE do
      local sq = cell:getGridSquare(x, y, z)
      local list = sq and sq:getDeadBodys()
      for i = 0, (list and list:size() or 0) - 1 do
        local b = list:get(i)
        if not b:isAnimal() then
          out[#out + 1] = { id = string.format("%d,%d,%d,%d", x, y, z, i), x = b:getX(), y = b:getY(), z = z, seen = npc:CanSee(b) }
        end
      end
    end
  end
  return out
end

function PZWorld:bodies(npc, now)
  if not self.dead or now >= self.deadAgainAt then
    self.dead = self:optional("the bodies near him", {}, bodiesNear, npc)
    self.deadAgainAt = now + BODIES_MS
  end
  return self.dead
end

-- What the TVs and radios say (COA/domain/senses/Broadcast): kept here until
-- the next snapshot. The game only plays them with the player around.
local function broadcastFrom(x, y, z, line, device)
  local data = device:getDeviceData()
  if z == -1 then -- a radio someone carries has no place of its own
    local p = getSpecificPlayer(0)
    x, y, z = p:getX(), p:getY(), p:getZ()
  end
  return { text = line, x = x, y = y, z = z, source = data:getIsTelevision() and "tv" or "radio",
           channel = getZomboidRadio():getChannelName(data:getChannel()), volume = data:getDeviceVolume() }
end

function PZWorld:watchDevices()
  Events.OnDeviceText.Add(function(_, _, x, y, z, line, device)
    if not line or not device then return end
    local said = self:optional("what the TV says", nil, broadcastFrom, x, y, z, line, device)
    if said then self.said[#self.said + 1] = said end
  end)
end

function PZWorld:takeHeard()
  local said = self.said
  self.said = {}
  return said
end

local function statOf(npc, stat)
  return npc:getStats():get(stat)
end

-- His home's layout, for home life -------------------------------------------
-- { rooms = { { name, x, y, z } }, windows = { { x, y, z, faceX, faceY, room } },
--   seats, beds = { { x, y, z, room } }, tvs = { ... } }  -- COA/domain/Television
-- Read from the squares inside the home's bounds (every floor), at most every
-- LAYOUT_MS. A bed or a seat by the tile's CustomName ("Bed"; "Chair",
-- "Couch", ...): BedType will not do, chairs and couches have one too (you
-- can sleep on anything in PZ). Seen in a B42 house: Bed/goodBed,
-- Chair/badBed, Couch/averageBed.

local LAYOUT_MS = 30000
local MAX_FLOORS = 8
local SEAT_NAMES = { Chair = true, Chairs = true, Couch = true, Sofa = true, Armchair = true, Stool = true,
                     Bench = true, Ottoman = true }
local NO_BACK = { Stool = true, Bench = true, Ottoman = true } -- not to sleep on

-- A tile property (B42: get, nil if the tile has none). No pcall here: the
-- game logs every error a pcall catches, with its stack, and this runs for
-- every object in the house.
local function prop(o, key)
  local props = o:getProperties()
  if not props then return nil end
  return props:get(key)
end
PZWorld.prop, PZWorld.SEAT_NAMES = prop, SEAT_NAMES

local function roomName(sq)
  local room = sq and sq:getRoom()
  return room and string.lower(room:getName()) or nil
end
PZWorld.roomName = roomName

local function farFromAll(list, x, y, z, d)
  for _, e in ipairs(list) do
    if e.z == z and math.abs(e.x - x) < d and math.abs(e.y - y) < d then return false end
  end
  return true
end

-- A free square of the same room, `want` tiles from (x, y), else nearer.
local function spotNear(cell, x, y, z, room, want)
  for r = want, 1, -1 do
    for dx = -r, r do
      for dy = -r, r do
        if math.max(math.abs(dx), math.abs(dy)) == r then
          local sq = cell:getGridSquare(x + dx, y + dy, z)
          if sq and sq:isFree(false) and roomName(sq) == room then return sq:getX(), sq:getY() end
        end
      end
    end
  end
  return x, y
end
PZWorld.spotNear = spotNear

-- Where to watch a TV from: in front of it, two tiles away if there is room.
local FRONT = { N = { 0, -1 }, S = { 0, 1 }, W = { -1, 0 }, E = { 1, 0 } }

local function tvSpot(cell, tv, x, y, z, room)
  local front = FRONT[prop(tv, "Facing") or ""]
  if front then
    for _, d in ipairs({ 2, 3, 1 }) do
      for _, side in ipairs({ 0, -1, 1 }) do
        local sq = cell:getGridSquare(x + front[1] * d + front[2] * side, y + front[2] * d + front[1] * side, z)
        if sq and sq:isFree(false) and roomName(sq) == room then return sq:getX(), sq:getY() end
      end
    end
  end
  return spotNear(cell, x, y, z, room, 2)
end

-- The window's inside square and the point outside it to look at.
local function windowSpot(cell, sq, win)
  local x, y, z = sq:getX(), sq:getY(), sq:getZ()
  local ox, oy = x, y
  if win:getNorth() then oy = y - 1 else ox = x - 1 end
  local other = cell:getGridSquare(ox, oy, z)
  if roomName(sq) then
    return { x = x, y = y, z = z, faceX = ox + 0.5, faceY = oy + 0.5, room = roomName(sq) }
  elseif roomName(other) then
    return { x = ox, y = oy, z = z, faceX = x + 0.5, faceY = y + 0.5, room = roomName(other) }
  end
  return nil
end

-- Clean water runs from it. Not from a toilet, whatever the game says.
local function isTap(o)
  return o:hasWater() and not o:isTaintedWater() and prop(o, "CustomName") ~= "Toilet"
end

-- The tap there, or nil: gone, or dry by now.
function PZWorld.tapAt(x, y, z)
  local sq = getCell():getGridSquare(x, y, z)
  local objects = sq and sq:getObjects()
  for i = 0, (objects and objects:size() or 0) - 1 do
    if isTap(objects:get(i)) then return objects:get(i) end
  end
  return nil
end

local function scanLayout(b)
  local cell = getCell()
  local out = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {}, water = {} }
  local roomSquares = {}
  for z = 0, MAX_FLOORS - 1 do
    local any = false
    for x = b.x1, b.x2 do
      for y = b.y1, b.y2 do
        local sq = cell:getGridSquare(x, y, z) -- nil when not loaded, or nothing there
        local room = roomName(sq)
        if room then
          any = true
          if sq:isFree(false) then
            local key = room .. "@" .. z
            roomSquares[key] = roomSquares[key] or { name = room, z = z, list = {} }
            table.insert(roomSquares[key].list, sq)
          end
          local objects = sq:getObjects()
          for i = 0, objects:size() - 1 do
            local o = objects:get(i)
            if instanceof(o, "IsoWindow") then
              local w = windowSpot(cell, sq, o)
              if w then out.windows[#out.windows + 1] = w end
            elseif instanceof(o, "IsoTelevision") then
              local sx, sy = tvSpot(cell, o, x, y, z, room)
              out.tvs[#out.tvs + 1] = { x = x, y = y, z = z, spotX = sx, spotY = sy, room = room }
            else
              local name = prop(o, "CustomName")
              if name == "Bed" then
                if farFromAll(out.beds, x, y, z, 2) then out.beds[#out.beds + 1] = { x = x, y = y, z = z, room = room } end
              elseif SEAT_NAMES[name] then
                local looks = FRONT[prop(o, "Facing") or ""] or {}
                out.seats[#out.seats + 1] = { x = x, y = y, z = z, room = room, faceX = looks[1], faceY = looks[2],
                                              back = not NO_BACK[name] or nil }
              elseif isTap(o) then
                local sx, sy = spotNear(cell, x, y, z, room, 1)
                out.water[#out.water + 1] = { x = x, y = y, z = z, spotX = sx, spotY = sy, room = room }
              end
            end
          end
        end
      end
    end
    if not any and z > 0 then break end
  end
  -- Each room's spot: its free square nearest its middle.
  for _, r in pairs(roomSquares) do
    local sx, sy = 0, 0
    for _, sq in ipairs(r.list) do sx, sy = sx + sq:getX(), sy + sq:getY() end
    local mx, my = sx / #r.list, sy / #r.list
    local best, bestD
    for _, sq in ipairs(r.list) do
      local d = (sq:getX() - mx) ^ 2 + (sq:getY() - my) ^ 2
      if not bestD or d < bestD then best, bestD = sq, d end
    end
    out.rooms[#out.rooms + 1] = { name = r.name, x = best:getX(), y = best:getY(), z = r.z }
  end
  return out
end

-- The TVs as they are now: on, powered, tape, channel, channels (COA/domain/
-- Television), read into the layout's, at most every TV_MS.
local TV_MS = 1000

-- Is something on there? A show starts, once in its hours, when someone tunes
-- in: it is on while it airs, and before that; not once it has been seen.
local function showing(ch, stamp)
  if ch:getAiringBroadcast() then return true end
  local script = ch:getCurrentScript()
  local show = script and script:getCurrentBroadcast()
  if not show or show:getLines():size() == 0 or show:getID() == ch:getLastBroadcastID() then return false end
  local at = stamp - script:getStartDayStamp()
  return at >= show:getStartStamp() and at < show:getEndStamp()
end

local function readTvs(tvs)
  local manager = getZomboidRadio():getScriptManager()
  local stamp, list, on = manager:getCurrentTimeStamp(), manager:getChannelsList(), {}
  for i = 0, list:size() - 1 do
    local ch = list:get(i)
    if ch:IsTv() then on[ch:GetFrequency()] = showing(ch, stamp) end
  end
  for _, tv in ipairs(tvs) do
    local set = PZWorld.tvAt(tv.x, tv.y, tv.z)
    tv.powered = set ~= nil -- gone, or not loaded: no use to him
    if set then
      local d = set:getDeviceData()
      tv.on, tv.powered, tv.tape, tv.channel = d:getIsTurnedOn(), d:canBePoweredHere(), d:isPlayingMedia(), d:getChannel()
      local presets = d:getDevicePresets():getPresets()
      tv.channels = {}
      for i = 0, presets:size() - 1 do
        local p = presets:get(i)
        tv.channels[i + 1] = { name = p:getName(), channel = p:getFrequency(), showing = on[p:getFrequency()] or false }
      end
    end
  end
end

-- The television standing there, or nil.
function PZWorld.tvAt(x, y, z)
  local sq = getCell():getGridSquare(x, y, z)
  local objects = sq and sq:getObjects()
  for i = 0, (objects and objects:size() or 0) - 1 do
    if instanceof(objects:get(i), "IsoTelevision") then return objects:get(i) end
  end
  return nil
end

function PZWorld:tvStates(tvs, now)
  if now < (self.tvsAgainAt or 0) and self.tvs == tvs then return end
  self.tvs, self.tvsAgainAt = tvs, now + TV_MS
  self:optional("the TVs", nil, readTvs, tvs)
end

-- The layout of his home (nil without bounds: a spot outdoors has none).
function PZWorld:homeLayout(home)
  local b = home and home.bounds
  if not b then return nil end
  local key = string.format("%d,%d,%d,%d", b.x1, b.y1, b.x2, b.y2)
  local now = getTimestampMs()
  if self.layoutKey ~= key or now >= (self.layoutAt or 0) then
    local ok, layout = pcall(scanLayout, b)
    if not ok then print("[COA-World] home layout: " .. tostring(layout)) end
    self.layout = ok and layout or nil
    self.layoutKey, self.layoutAt = key, now + LAYOUT_MS
  end
  if self.layout then self:tvStates(self.layout.tvs, now) end
  return self.layout
end

function PZWorld:snapshot()
  local p = getSpecificPlayer(0) -- not getPlayer(): that is whoever the game updated last, him too (README)
  local npc = self.body:npc()
  local now = getTimestampMs()
  self:watchPlayerWindow(p, now)
  local hurt = self:hurtThisTick(npc) -- also keeps self.health
  local look = self:lookAt(p, npc, now)
  return {
    now = now,
    hours = worldHours(),
    hour = timeOfDay(),
    player = {
      x = p:getX(), y = p:getY(), z = p:getZ(),
      sneaking = p:isSneaking(),
      lastWindow = self.lastWindow,
      health = healthOf(p),
      kills = p:getZombieKills(),
      seen = look.seen, wearing = look.wearing, weapon = look.weapon,
      wounds = look.wounds, blood = look.blood, drunk = look.drunk,
    },
    child = {
      x = npc:getX(), y = npc:getY(), z = npc:getZ(),
      walking = self.body:walking(),
      dead = npc:isDead(),
      panic = panicOf(npc),
      hearing = hearingOf(npc),
      hurt = hurt,
      health = self.health,
      room = roomOf(npc),
      hunger = statOf(npc, CharacterStat.HUNGER),
      thirst = statOf(npc, CharacterStat.THIRST),
      sick = self:optional("how sick he is", nil, PZWorld.sickOf, npc),
      stench = self:optional("the stench", nil, function() return npc:getCorpseSicknessRate() > 0 end),
      pantry = self:pantry(npc, now),
      path = self.body:currentPath(),
      wounds = self:ownWounds(npc, now),
      cared = self:cared(npc),
    },
    firstAid = self:firstAid(npc, p, now),
    zombies = self:zombies(npc),
    weather = self:weather(npc, now),
    bodies = self:bodies(npc, now),
    heard = self:takeHeard(),
  }
end

COA.Adapters.PZWorld = PZWorld
return PZWorld
