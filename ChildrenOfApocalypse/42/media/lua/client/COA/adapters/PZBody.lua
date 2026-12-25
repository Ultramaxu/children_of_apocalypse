-- COA/adapters/PZBody.lua
-- BodyPort adapter: the child's body in Project Zomboid, an IsoPlayer marked
-- as NPC (see docs/spike-body.md). Carries out the domain's intents; makes no
-- decisions of its own.
--
-- How PZ needs things done:
-- - Walking goes through vanilla timed actions (ISWalkToTimedAction). They run
--   the pathfinder inside the NPC's own update, where root motion is applied.
-- - Running is vanilla's AI flag (Java: coaNpcSetRunning); sprinting adds
--   setSprinting.
-- - Sitting on the ground is the EventSitOnGround event; getting up, from
--   anything, is forceGetUp.
-- - Sitting on furniture is what "Rest" does: ISPathFindAction to where the seat
--   is sat on from, then ISRestAction. Lying in a bed is ISGetOnBedAction, which
--   the game has with its animations but never uses; where from, and which way
--   round, is ours (COA/domain/Bed). He walks off only once he is up (getUp).
-- - Reading is an action of ours: the game's reading animation, and its book's
--   model in his hands. There is no real book. So are crying and hugging back, with
--   clips of our own (tools/make_comfort_clips.py; untested in the game).
-- - Climbing through a window: vanilla's walkAdjWindowOrDoor + ISClimbThroughWindow.
-- - Bandaging the player is vanilla's ISApplyBandage, with him as the doctor. It
--   ends by itself when the player moves, and when he is made to walk.
-- - Speech goes straight to his own chat element: Say() on an IsoPlayer is
--   routed through the chat by player and showed over the real player.
-- - Java (Npcs.java, NpcStore.java) draws the body and saves it.
-- - A child's size (COA/domain/ChildBody.lua) goes to Java
--   (coaNpcSetProportions), which scales the skeleton each frame.
-- - The look goes on the descriptor before the body is made (IsoPlayer.new
--   copies it); clothes are real items, worn, so they save with the body.

require "COA/domain/Bed"
require "COA/domain/ChildBody"
require "COA/adapters/PZWorld"

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZBody = {}
PZBody.__index = PZBody

local SPEECH_COLOR = { 1.0, 0.85, 0.4 }

-- log: function(message)
function PZBody.new(log)
  return setmetatable({ log = log or function() end, body = nil, gait = nil, posture = nil }, PZBody)
end

function PZBody:npc() return self.body end
function PZBody:exists() return self.body ~= nil end

-- Free squares around sq (ring 1, then ring 2), closest to the child first,
-- so he stops on his side of the player instead of walking around them.
-- includeCenter: sq itself first, if free (for goto).
function PZBody:freeSquaresNear(sq, includeCenter)
  local cell, npc, found = getCell(), self.body, {}
  local function add(s, ring)
    if s and s:isFree(false) then
      local d = npc and ((s:getX() - npc:getX()) ^ 2 + (s:getY() - npc:getY()) ^ 2) or 0
      found[#found + 1] = { sq = s, ring = ring, d = d }
    end
  end
  if includeCenter then add(sq, 0) end
  for ring = 1, 2 do
    for dx = -ring, ring do
      for dy = -ring, ring do
        if math.max(math.abs(dx), math.abs(dy)) == ring then
          add(cell:getGridSquare(sq:getX() + dx, sq:getY() + dy, sq:getZ()), ring)
        end
      end
    end
  end
  table.sort(found, function(a, b)
    if a.ring ~= b.ring then return a.ring < b.ring end
    return a.d < b.d
  end)
  local squares = {}
  for i, f in ipairs(found) do squares[i] = f.sq end
  return squares
end

function PZBody:freeSquareNear(sq)
  return self:freeSquaresNear(sq, false)[1]
end

local function forgetState(self)
  self.gait, self.posture, self.on = nil, nil, nil
  self.seating, self.toGround, self.gesturing = nil, nil, nil
end

-- Child proportions on or off, as COA/domain/ChildBody.lua says. bed: the one he gets
-- into, if any, to lie on top of.
local function giveProportions(self, npc, bed)
  if not coaNpcSetProportions then return end -- the Java half isn't loaded
  local ChildBody = COA.Domain.ChildBody
  if not ChildBody.enabled then
    coaNpcClearProportions(npc)
  elseif not coaNpcSetProportions(npc, bed and ChildBody.onBed(bed:getSprite():getName()) or ChildBody) then
    self.log("child proportions refused, see console.txt")
  end
end

-- The look's own body mesh; without one (or without Java), the game's male body.
-- Callers reset the model afterwards.
local function giveMesh(self, npc, look)
  if look.mesh and coaNpcSetBodyMesh and not coaNpcSetBodyMesh(npc, look.mesh) then
    self.log("body mesh not loaded, see console.txt: " .. look.mesh)
  end
end

function PZBody:take(npc)
  npc:setNpc(true)
  npc:setSceneCulled(false)
  if coaNpcRegister then coaNpcRegister(npc) end
  self.body = npc
  forgetState(self)
  giveProportions(self, npc)
end

local function random() return ZombRandFloat(0, 1) end

-- A new child's descriptor: the male body for both (see ChildBody), and the
-- look of a son or a daughter.
local function describeChild(sex, look)
  local desc = SurvivorFactory.CreateSurvivor(SurvivorType.Neutral, false)
  desc:setVoicePrefix(look.voice)
  local visual = desc:getHumanVisual()
  visual:setSkinTextureName(COA.Domain.ChildBody.skin(sex, ZombRand(COA.Domain.ChildBody.skinTones) + 1))
  visual:setHairModel(COA.Domain.ChildBody.pick(look.hair, random))
  visual:setBeardModel("") -- none; Java keeps it from growing (Patches.NoBeardGrowth)
  visual:setBodyHairIndex(-1)
  return desc
end

-- A piece that cannot be worn is logged and left out.
local function dress(self, npc, look)
  for _, options in ipairs(look.clothes) do
    local name = COA.Domain.ChildBody.pick(options, random)
    local item = npc:getInventory():AddItem(name)
    if item then
      npc:setWornItem(item:getBodyLocation(), item)
    else
      self.log("no such clothes: " .. name)
    end
  end
  npc:resetModel()
end

-- sex: "boy" | "girl".
function PZBody:spawnNearPlayer(sex)
  local look = COA.Domain.ChildBody.looks[sex]
  local psq = getSpecificPlayer(0):getCurrentSquare()
  local sq = self:freeSquareNear(psq) or psq
  local npc = IsoPlayer.new(getCell(), describeChild(sex, look), sq:getX(), sq:getY(), sq:getZ())
  self:take(npc)
  giveMesh(self, npc, look)
  dress(self, npc, look)
  self.log(string.format("spawned a %s, %s at %d,%d,%d", sex, tostring(npc), sq:getX(), sq:getY(), sq:getZ()))
  return true
end

-- The hairstyles to choose from, by name: { { id, name }, ... }. The male body's, which
-- both have (ChildBody).
function PZBody:hairStyles()
  local all, styles = getHairStylesInstance():getAllMaleStyles(), {}
  for i = 0, all:size() - 1 do
    local id = all:get(i):getName()
    if id ~= "" and not all:get(i):isNoChoose() and not COA.Domain.ChildBody.notForChildren[id] then
      styles[#styles + 1] = { id = id, name = getText("IGUI_Hair_" .. id) }
    end
  end
  table.sort(styles, function(a, b) return a.name < b.name end)
  return styles
end

-- The hair colors of the game's own characters (ImmutableColor).
function PZBody:hairColors()
  local all, colors = self.body:getDescriptor():getCommonHairColor(), {}
  for i = 0, all:size() - 1 do colors[i + 1] = all:get(i) end
  return colors
end

-- o: hair (a style's id), color (one of hairColors), skin (ChildBody.skin); each if it changes.
function PZBody:changeLooks(o)
  if not self.body then return end
  local visual = self.body:getHumanVisual()
  if o.hair then
    visual:setHairModel(o.hair)
    visual:setNonAttachedHair(nil) -- what a ponytail comes undone to: the last style's
  end
  if o.color then
    visual:setHairColor(o.color)
    visual:setNaturalHairColor(o.color)
  end
  if o.skin then visual:setSkinTextureName(o.skin) end
  self.body:resetModel()
end

-- The seat or bed standing there, or nil.
local function furnitureAt(on)
  local PZWorld = COA.Adapters.PZWorld
  local sq = getCell():getGridSquare(on.x, on.y, on.z)
  local objects = sq and sq:getObjects()
  for i = 0, (objects and objects:size() or 0) - 1 do
    local name = PZWorld.prop(objects:get(i), "CustomName") or ""
    local kind = name == "Bed" and "bed" or PZWorld.SEAT_NAMES[name] and "seat"
    if kind == on.kind then return objects:get(i) end
  end
  return nil
end

-- The piece of a bed standing there, or nil.
local function bedPieceAt(x, y, z)
  local sq = getCell():getGridSquare(x, y, z)
  local objects = sq and sq:getObjects()
  for i = 0, (objects and objects:size() or 0) - 1 do
    local props = objects:get(i):getProperties()
    if props and props:has(IsoFlagType.bed) then return objects:get(i) end
  end
  return nil
end

-- Of the places to get in from, those he can stand at with no wall between it and the
-- bed.
local function openSpots(spots, z)
  local out, cell = {}, getCell()
  for _, s in ipairs(spots) do
    local sq, bed = cell:getGridSquare(math.floor(s.x), math.floor(s.y), z), cell:getGridSquare(s.bx, s.by, z)
    if sq and bed and sq:isFree(false) and not sq:isBlockedTo(bed) then
      out[#out + 1] = s
    end
  end
  return out
end

-- How the bed with that piece lies: { facing, hx, hy, z, head, half, spots }, as COA/domain/Bed
-- has them; head: its piece there, spots: the open ones. Nil: half of it is gone, it faces
-- nowhere, or it is of a single piece.
local function bedLayout(piece)
  local Bed = COA.Domain.Bed
  local facing, sprite = COA.Adapters.PZWorld.prop(piece, "Facing"), piece:getSprite()
  local grid = sprite:getSpriteGrid()
  if not grid then return nil end
  local half = { col = grid:getSpriteGridPosX(sprite), row = grid:getSpriteGridPosY(sprite),
                 cols = grid:getWidth(), rows = grid:getHeight() }
  local dx, dy = Bed.toHead(facing, half)
  if not dx then return nil end
  local hx, hy, z = piece:getX() + dx, piece:getY() + dy, piece:getZ()
  local head = bedPieceAt(hx, hy, z)
  if not head then return nil end
  return { facing = facing, hx = hx, hy = hy, z = z, head = head, half = half,
           spots = openSpots(Bed.spots(facing, hx, hy), z) }
end

-- The square to step off to, from sq: beside the bed, where one gets in, or else next to sq.
local function squareBeside(sq)
  local x, y, z = sq:getX(), sq:getY(), sq:getZ()
  local piece = furnitureAt({ kind = "bed", x = x, y = y, z = z })
  local bed = piece and bedLayout(piece)
  local spot = bed and bed.spots[1]
  if spot then return getCell():getGridSquare(math.floor(spot.x), math.floor(spot.y), z) end
  for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
    local n = getCell():getGridSquare(x + d[1], y + d[2], z)
    if n and n:isFree(false) and not sq:isBlockedTo(n) then return n end
  end
  return nil
end

-- Saved on a chair or in a bed, he is back standing inside it: next to it, then. Left
-- inside, he did not get back into bed, and slept on the ground in the middle of it.
local function stepOff(self, npc)
  local sq = npc:getCurrentSquare()
  if not sq or sq:isFree(false) then return end
  local to = squareBeside(sq)
  if not to then
    self.log(string.format("no room to step off what he was on at %d,%d,%d", sq:getX(), sq:getY(), sq:getZ()))
    return
  end
  npc:setX(to:getX() + 0.5)
  npc:setY(to:getY() + 0.5)
end

-- A body NpcStore rebuilt from the save (the first registered NPC).
-- sex: "boy" | "girl", as saved.
function PZBody:adoptLoaded(sex)
  if self.body or not coaNpcGet then return self.body ~= nil end
  local npc = coaNpcGet(0)
  if not npc then return false end
  self.body = npc
  forgetState(self)
  stepOff(self, npc)
  giveProportions(self, npc)
  giveMesh(self, npc, COA.Domain.ChildBody.looks[sex])
  npc:getHumanVisual():setBeardModel("") -- a child from before looks may have one
  npc:resetModel()
  return true
end

local function stopWalking(npc)
  ISTimedActionQueue.clear(npc)
  npc:getPathFindBehavior2():cancel()
  npc:setPath2(nil)
end

function PZBody:despawn()
  local npc = self.body
  stopWalking(npc)
  if coaNpcUnregister then coaNpcUnregister(npc) end
  npc:removeFromSquare()
  npc:removeFromWorld()
  self.body = nil
  self.log("despawned")
end

-- Is he kept whole by Java (NpcStore), out of the world, until the player is near?
function PZBody:waiting() return coaNpcPendingCount ~= nil and coaNpcPendingCount() > 0 end

-- Is there no body of his left: not here, not waiting, not in the save's file?
-- Without Java, or with a file it can't read, nobody knows: no.
function PZBody:gone()
  return not self.body and coaNpcPendingCount ~= nil and not self:waiting()
    and coaNpcUnbuiltCount() == 0 and not coaNpcSavingOff()
end

-- Out of the world, kept whole to be put back in it. False if he could not be
-- saved: then he is left as he is.
function PZBody:keep()
  local npc = self.body
  stopWalking(npc)
  if not coaNpcKeep(npc) then return false end
  if coaNpcInWorld(npc) then
    npc:removeFromSquare()
    npc:removeFromWorld()
  end
  self.body = nil
  return true
end

-- The game took him out of the world, with the area he is in (the player went
-- far): keep him, or he is lost. Returns whether it did.
function PZBody:keepIfLost()
  if not self.body or not coaNpcKeep or coaNpcInWorld(self.body) then return false end
  return self:keep()
end

-- A free square beside sq, with no wall between; sq itself if there is none.
local function beside(sq)
  for dx = -1, 1 do
    for dy = -1, 1 do
      local n = getCell():getGridSquare(sq:getX() + dx, sq:getY() + dy, sq:getZ())
      if (dx ~= 0 or dy ~= 0) and n and n:isFree(false) and not sq:isBlockedTo(n) then return n end
    end
  end
  return sq
end

-- Next to the player, from wherever he is: rebuilt there, as when a save is
-- loaded, so whatever he was stuck in is over. Then adoptLoaded. False: no body
-- of his, or it failed (he is where he was, or waits).
function PZBody:bringNearPlayer()
  if not coaNpcKeep then return false end
  local psq = getSpecificPlayer(0):getCurrentSquare()
  if not psq or self.body and not self:keep() then return false end
  local sq = beside(psq)
  return coaNpcPlaceWaiting(sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ())
end

-- He died: the game owns the corpse now.
function PZBody:release()
  if coaNpcUnregister then coaNpcUnregister(self.body) end
  self.body = nil
end

-- On a chair or in a bed? "seat", "bed" or nil. Hit while in a bed, the game
-- leaves him marked as in it, and unable to turn or walk: Java undoes that.
local function onFurniture(npc)
  if npc:isOnBed() then
    local state = npc:getCurrentActionContextStateName()
    if state == "onbed" or state == "getup" then return "bed" end
    if coaNpcOffBed then coaNpcOffBed(npc) end
  end
  return npc:isSittingOnFurniture() and "seat" or nil
end

local function onGround(npc)
  return npc:isSitOnGround() or npc:isCurrentState(PlayerSitOnGroundState.instance())
end

local GET_UP_MS = 5000 -- not up by then: he tries to go anyway

-- Queue getting up. The game's own action does not count lying in a bed.
local function getUp(npc)
  local action, since = ISWaitWhileGettingUp:new(npc), nil
  function action.start()
    since = getTimestampMs()
    npc:setVariable("forceGetUp", true)
  end
  function action.update(a)
    if not onFurniture(npc) and not onGround(npc) or getTimestampMs() - since >= GET_UP_MS then a:forceComplete() end
  end
  ISTimedActionQueue.add(action)
end

function PZBody:walkTo(sq)
  local npc = self.body
  ISTimedActionQueue.clear(npc)
  if onFurniture(npc) then getUp(npc) end
  ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, sq))
  self.walkTarget = { x = sq:getX(), y = sq:getY() }
end

-- Is he on his way somewhere, or at work? Getting on a seat, and reading or crying, are not that.
function PZBody:walking()
  return not self.seating and not self.gesturing and self.body:getCharacterActions():size() > 0
end

-- His planned path (Java: coaNpcPath), as { { x, y, z }, ... }. Until the
-- path for the latest walk arrives the pathfinder still holds the previous
-- one, so only a path ending at the latest walk target counts.
function PZBody:currentPath()
  local t = self.walkTarget
  if not coaNpcPath or not t then return {} end
  local path = coaNpcPath(self.body)
  local n = #path
  if n == 0 then return {} end
  local last = path[n]
  if math.abs(last.x - (t.x + 0.5)) > 1.5 or math.abs(last.y - (t.y + 0.5)) > 1.5 then return {} end
  local copy = {}
  for i = 1, n do copy[i] = { x = path[i].x, y = path[i].y, z = path[i].z } end
  return copy
end

-- A new posture, or something else to be on. Getting down is settle's, tick by tick.
function PZBody:setPosture(posture, on)
  local npc = self.body
  if self.seating or self.gesturing then ISTimedActionQueue.clear(npc) end
  self.seating, self.toGround, self.gesturing = nil, nil, nil
  npc:setSneaking(posture == "crouch")
  npc:setVariable("COAAsleep", posture == "sleep") -- on the ground: AnimSets/.../COA_sit_asleep.xml
  if posture == "sit" or posture == "sleep" then
    if on then self.seating = { on = on, lying = posture == "sleep" } else self.toGround = true end
  elseif onGround(npc) then
    npc:setVariable("forceGetUp", true)
  end
end

-- { x, y, z, x, y, z, ... }, as the game's pathfinder wants it.
local function flat(spots, z)
  local out = {}
  for _, s in ipairs(spots) do
    out[#out + 1] = s.x
    out[#out + 1] = s.y
    out[#out + 1] = z
  end
  return out
end

local STEADY_MS = 200 -- so long turned to the bed before he gets in, as the game waits before a chair

-- Up to that bed and into it, with the game's own action but our directions
-- (COA/domain/Bed). Returns the bed to keep him on (Bed.place), or nil: half of it is
-- gone, it faces nowhere, or there is no room to stand by it.
local function getInBed(self, npc, piece)
  local Bed, bed = COA.Domain.Bed, bedLayout(piece)
  if not bed or #bed.spots == 0 then return nil end
  local facing, hx, hy, z, head = bed.facing, bed.hx, bed.hy, bed.z, bed.head
  local action = ISGetOnBedAction:new(npc, head)
  function action.setBeforeSitDirection()
    local way, x, y = Bed.wayIn(facing, hx, hy, npc:getX(), npc:getY())
    npc:setVariable("OnBedDirection", way)
    npc:faceLocationF(x, y)
  end
  function action.setWhileSittingDirection() npc:faceLocationF(Bed.ahead(facing, npc:getX(), npc:getY())) end
  -- The game asks if he is still turning before he has begun to, and so lets him in as he
  -- came; and the animation then carries him that way, off the bed.
  local steadyAt
  function action.waitToStart(a)
    npc:setSitOnFurnitureObject(head)
    a:setBeforeSitDirection()
    local now = getTimestampMs()
    if npc:shouldBeTurning() then steadyAt = nil else steadyAt = steadyAt or now end
    if not steadyAt or now - steadyAt < STEADY_MS then return true end
    local px, py = npc:getX(), npc:getY()
    local _, x, y = Bed.wayIn(facing, hx, hy, px, py)
    npc:setTargetAndCurrentDirection(x - px, y - py)
    giveProportions(self, npc, head)
    return false
  end
  ISTimedActionQueue.add(ISPathFindAction:pathToNearest(npc, flat(bed.spots, z)))
  ISTimedActionQueue.add(action)
  return Bed.place(piece:getX(), piece:getY(), z, bed.half, { x = hx, y = hy }, bed.spots)
end

-- Up to that seat or bed, and on it: in a bed he can't lie in, sitting. False: it is
-- gone, taken, or the game has no way onto it.
function PZBody:getOn(on, lying)
  local npc = self.body
  local thing = furnitureAt(on)
  if not thing or thing:isFurnitureOccupied(npc) then return false end
  ISTimedActionQueue.clear(npc)
  if onFurniture(npc) or onGround(npc) then getUp(npc) end
  if lying and on.kind == "bed" and thing:getSprite():getSpriteGrid() then -- a couch has a grid too
    self.bed = getInBed(self, npc, thing)
    if self.bed then return true end
  end
  if SeatingManager.getInstance():getTilePositionCount(thing) == 0 then return false end
  local path = ISPathFindAction:pathToSitOnFurniture(npc, thing, true)
  path:setOnComplete(function()
    if not path.goalFurnitureObject then return end -- settle gives up on it
    local rest = ISRestAction:new(npc, path.goalFurnitureObject, true)
    rest.forceProgressBar = false
    ISTimedActionQueue.add(rest)
  end)
  ISTimedActionQueue.add(path)
  return true
end

local BETWEEN_MS = 1500     -- between two actions the queue is empty for a moment: that is not failing
local GET_ON_MS = 30000     -- not on it by then: he gives up

-- In a bed, getting in or out: the game would let him through a wall, and here he falls.
function PZBody:stayOnBed()
  local npc, bed = self.body, self.bed
  if not bed or not npc:isOnBed() then return end
  local px, py, pz = npc:getX(), npc:getY(), npc:getZ()
  local lying = npc:getCurrentActionContextStateName() == "onbed" and npc:getVariableBoolean("OnBedStarted")
  local x, y, z = COA.Domain.Bed.keepOn(bed, px, py, pz, lying)
  if not x then return end
  if not bed.slipped then
    bed.slipped = true
    self.log(string.format("off the bed at %.2f,%.2f,%.2f (%s): back to %.2f,%.2f,%d", px, py, pz,
      tostring(npc:getVariableString("OnBedDirection")), x, y, z))
  end
  npc:setX(x)
  npc:setY(y)
  npc:setZ(z)
end

-- One tick of getting down, and staying down: on the seat or bed he was told, or
-- on the ground if that fails; up from furniture he is not to be on.
function PZBody:settle(now)
  self:stayOnBed()
  local npc, s = self.body, self.seating
  local kind = onFurniture(npc)
  if s then
    local failed = false
    if not s.since then
      s.since, s.busyAt = now, now
      failed = not self:getOn(s.on, s.lying)
    elseif kind then
      s.there, s.busyAt = true, now
      if kind == "bed" and s.lying and npc:getVariableBoolean("OnBedStarted")
        and npc:getVariableString("OnBedAnim") ~= "Asleep" then
        npc:setVariable("OnBedAnim", "Asleep")
      end
    else
      if npc:getCharacterActions():size() > 0 then s.busyAt = now end
      failed = now - s.busyAt >= BETWEEN_MS or (not s.there and now - s.since >= GET_ON_MS)
    end
    if not failed then return end
    self.log("cannot stay on the " .. s.on.kind .. " at " .. s.on.x .. "," .. s.on.y .. "," .. s.on.z .. ": on the ground")
    ISTimedActionQueue.clear(npc)
    self.seating, self.toGround = nil, true
  end
  if kind then
    npc:setVariable("forceGetUp", true)
  elseif self.toGround then
    self.toGround = nil
    if not onGround(npc) then npc:reportEvent("EventSitOnGround") end
  end
end

-- What he does with his hands (intent.anim): the game's reading, with its book, or our
-- clips (media/AnimSets/player/actions).
local GESTURES = {
  read = function(a)
    a:setAnimVariable("ReadType", "book")
    a:setActionAnim(CharacterActionAnims.Read)
    a:setOverrideHandModelsString(nil, "Book")
  end,
  cry = function(a)
    a:setActionAnim("COACry")
    a:setOverrideHandModels(nil, nil)
  end,
  hug = function(a)
    a:setActionAnim("COAHugBack")
    a:setOverrideHandModels(nil, nil)
  end,
}

-- That, or nothing (nil), once he is down, or up, and has nothing else to do; until told otherwise.
function PZBody:gesture(wanted, posture)
  local npc = self.body
  if self.gesturing and self.gesturing ~= wanted then
    ISTimedActionQueue.clear(npc)
    self.gesturing = nil
  end
  if not wanted or npc:getCharacterActions():size() > 0 then return end
  if (posture == "sit") ~= (onFurniture(npc) ~= nil or onGround(npc)) then return end
  local action = ISBaseTimedAction:new(npc)
  action.stopOnWalk, action.stopOnRun, action.stopOnAim, action.useProgressBar = false, false, false, false
  function action.isValid() return true end
  action.start = GESTURES[wanted]
  self.gesturing = wanted
  ISTimedActionQueue.add(action)
end

-- The window (or frame, or built window) on the north or west edge of sq.
local function windowOn(sq, north)
  local objects = sq:getObjects()
  for i = 0, objects:size() - 1 do
    local o = objects:get(i)
    local isWindow = instanceof(o, "IsoWindow") or instanceof(o, "IsoWindowFrame")
      or (instanceof(o, "IsoThumpable") and o:isWindow())
    if isWindow and o:getNorth() == north then return o end
  end
  return nil
end

function PZBody:climbWindow(m)
  local npc = self.body
  local sq = getCell():getGridSquare(m.x, m.y, m.z)
  local win = sq and windowOn(sq, m.north)
  if not win then self.log("climbWindow: no window at " .. m.x .. "," .. m.y .. "," .. m.z); return end
  if luautils.walkAdjWindowOrDoor(npc, sq, win) then
    ISTimedActionQueue.add(ISClimbThroughWindow:new(npc, win, 0))
    self.log("climbing through the window at " .. m.x .. "," .. m.y .. "," .. m.z)
  else
    self.log("climbWindow: cannot reach the window")
  end
end

-- 16 directions around a circle (no trigonometry needed at run time).
local DIRECTIONS = {
  { 1, 0 }, { 0.92, 0.38 }, { 0.71, 0.71 }, { 0.38, 0.92 },
  { 0, 1 }, { -0.38, 0.92 }, { -0.71, 0.71 }, { -0.92, 0.38 },
  { -1, 0 }, { -0.92, -0.38 }, { -0.71, -0.71 }, { -0.38, -0.92 },
  { 0, -1 }, { 0.38, -0.92 }, { 0.71, -0.71 }, { 0.92, -0.38 },
}

-- Where to flee: free squares within radius of the anchor, sampled in rings
-- around him and around the anchor. Of those at least m.safe from the zombie,
-- the one nearest the anchor (he keeps near the player); if none is that far,
-- the one farthest from the zombie. Untested in the game.
function PZBody:fleeSquare(m)
  local npc, cell = self.body, getCell()
  local z = math.floor(npc:getZ())
  local safe2 = (m.safe or 0) ^ 2
  local bestSafe, bestSafeD, bestFar, bestFarD
  local function consider(x, y)
    if (x - m.anchorX) ^ 2 + (y - m.anchorY) ^ 2 > m.radius ^ 2 then return end
    local sq = cell:getGridSquare(x, y, z)
    if not sq or not sq:isFree(false) then return end
    local fromZombie = (x - m.x) ^ 2 + (y - m.y) ^ 2
    if m.safe and fromZombie >= safe2 then
      local fromAnchor = (x - m.anchorX) ^ 2 + (y - m.anchorY) ^ 2
      if not bestSafeD or fromAnchor < bestSafeD then bestSafe, bestSafeD = sq, fromAnchor end
    elseif not bestFarD or fromZombie > bestFarD then
      bestFar, bestFarD = sq, fromZombie
    end
  end
  for _, centre in ipairs({ { npc:getX(), npc:getY() }, { m.anchorX + 0.5, m.anchorY + 0.5 } }) do
    for _, r in ipairs({ 2, 4, 6, 8, 10 }) do
      for _, dir in ipairs(DIRECTIONS) do
        consider(math.floor(centre[1] + r * dir[1]), math.floor(centre[2] + r * dir[2]))
      end
    end
  end
  return bestSafe or bestFar
end

-- Free squares within radius of (x, y, z), on that floor, except the tiles
-- in avoid ({ { x, y }, ... }: already rejected).
local function freeSquaresAround(x, y, z, radius, avoid)
  local cell, list, skip = getCell(), {}, {}
  for _, a in ipairs(avoid or {}) do skip[a.x .. "," .. a.y] = true end
  for dx = -radius, radius do
    for dy = -radius, radius do
      if dx * dx + dy * dy <= radius * radius and not skip[(x + dx) .. "," .. (y + dy)] then
        local sq = cell:getGridSquare(x + dx, y + dy, z)
        if sq and sq:isFree(false) then list[#list + 1] = sq end
      end
    end
  end
  return list
end

-- How much cover a square has: a wall on an edge counts 2 (a window is no
-- cover), furniture or anything solid next to it counts 1.
local function coverOf(sq)
  local cell, cover = getCell(), 0
  for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    local n = cell:getGridSquare(sq:getX() + d[1], sq:getY() + d[2], sq:getZ())
    if n then
      if sq:isWallTo(n) and not sq:isWindowTo(n) then
        cover = cover + 2
      elseif not n:isFree(false) then
        cover = cover + 1
      end
    end
  end
  return cover
end

-- The way out of a square's cover: each covered side (a wall edge, or a
-- blocked neighbour) pushes away from it. nil when nothing covers it.
local FACINGS = {
  { 0, -1, "N" }, { 1, -1, "NE" }, { 1, 0, "E" }, { 1, 1, "SE" },
  { 0, 1, "S" }, { -1, 1, "SW" }, { -1, 0, "W" }, { -1, -1, "NW" },
}
local function faceOutOf(sq)
  local cell, vx, vy = getCell(), 0, 0
  for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    local n = cell:getGridSquare(sq:getX() + d[1], sq:getY() + d[2], sq:getZ())
    local covered = n and ((sq:isWallTo(n) and not sq:isWindowTo(n)) or not n:isFree(false))
    if covered then vx, vy = vx - d[1], vy - d[2] end
  end
  if vx == 0 and vy == 0 then return nil end
  local best, bestDot
  for _, f in ipairs(FACINGS) do
    local dot = (f[1] * vx + f[2] * vy) / math.sqrt(f[1] * f[1] + f[2] * f[2])
    if not bestDot or dot > bestDot then best, bestDot = f[3], dot end
  end
  return IsoDirections[best]
end

-- Once he is at his hiding spot, he faces out of his cover, not at the wall.
function PZBody:faceOutWhenHidden()
  if not self.facePending then return end
  local npc = self.body
  if npc:getCharacterActions():size() > 0 then return end -- still on his way
  self.facePending = false
  local sq = npc:getCurrentSquare()
  local dir = sq and faceOutOf(sq)
  if dir then npc:faceDirection(dir) end
end

-- A hiding spot near the point: the most cover, then the nearest to him.
function PZBody:hideSquare(m)
  local npc, best, bestCover, bestD = self.body, nil, -1, nil
  for _, sq in ipairs(freeSquaresAround(m.x, m.y, m.z, m.radius, m.avoid)) do
    local cover = coverOf(sq)
    local d = (sq:getX() - npc:getX()) ^ 2 + (sq:getY() - npc:getY()) ^ 2
    if cover > bestCover or (cover == bestCover and d < bestD) then
      best, bestCover, bestD = sq, cover, d
    end
  end
  return best
end

-- Somewhere else near the point, at random.
function PZBody:wanderSquare(m)
  local npc, options = self.body, {}
  for _, sq in ipairs(freeSquaresAround(m.x, m.y, m.z, m.radius, m.avoid)) do
    if sq ~= npc:getCurrentSquare() then options[#options + 1] = sq end
  end
  if #options == 0 then return nil end
  return options[ZombRand(#options) + 1]
end

-- The free square nearest to (x, y, z), searching up to 4 tiles around it.
local function nearestFree(x, y, z)
  local cell = getCell()
  for r = 0, 4 do
    for dx = -r, r do
      for dy = -r, r do
        if math.max(math.abs(dx), math.abs(dy)) == r then
          local sq = cell:getGridSquare(x + dx, y + dy, z)
          if sq and sq:isFree(false) then return sq end
        end
      end
    end
  end
  return nil
end

function PZBody:move(m)
  local npc = self.body
  if m.kind == "bolt" then
    local sq = nearestFree(m.x, m.y, m.z)
    if sq then
      self.log("bolting to " .. sq:getX() .. "," .. sq:getY())
      self:walkTo(sq)
    else
      self.log("bolt: nowhere free near " .. m.x .. "," .. m.y)
    end
    return
  end
  if m.kind == "hide" or m.kind == "wander" then
    local sq = m.kind == "hide" and self:hideSquare(m) or self:wanderSquare(m)
    if m.avoid then self.log(m.kind .. ": path left the radius, trying another spot") end
    if sq then self:walkTo(sq) else self.log(m.kind .. ": no free square near " .. m.x .. "," .. m.y) end
    self.facePending = m.kind == "hide"
    return
  end
  if m.kind == "flee" then
    local sq = self:fleeSquare(m)
    if sq then self:walkTo(sq) else self.log("flee: nowhere to go") end
    return
  end
  if m.kind == "stop" then
    stopWalking(npc)
  elseif m.kind == "climbWindow" then
    self:climbWindow(m)
  else
    local sq = getCell():getGridSquare(m.x, m.y, m.z)
    if not sq then self.log("move: square not loaded " .. m.x .. "," .. m.y .. "," .. m.z); return end
    -- attempt n (after getting stuck): the n-th best square instead of the best.
    local options = self:freeSquaresNear(sq, m.kind == "goto")
    local pick = options[(m.attempt or 0) + 1] or options[#options] or sq
    if m.attempt then self.log("stuck, attempt " .. m.attempt) end
    self:walkTo(pick)
  end
end

-- As good as new (the debug panel): wounds, sickness, hunger and thirst, all gone.
function PZBody:heal()
  if self.body then self.body:getBodyDamage():RestoreToFullHealth() end
end

-- Carry out one intent (see COA/domain/Child.lua). Posture first, so he gets
-- up before walking off.
-- The game keeps two people 0.48 tile apart, pushing both a little each frame. In a hug
-- they are closer, and would slide away together: he is not solid then (nothing else
-- in the game looks at that), until there is room between them again.
local ROOM = 0.5
function PZBody:letClose(hugged)
  local npc = self.body
  if hugged then
    if not self.close then npc:setSolid(false) end
    self.close = true
  elseif self.close then
    local player = getSpecificPlayer(0)
    if player then
      local dx, dy = player:getX() - npc:getX(), player:getY() - npc:getY()
      if dx * dx + dy * dy < ROOM * ROOM - 1e-6 then return end
    end
    npc:setSolid(true)
    self.close = nil
  end
end

function PZBody:apply(intent)
  local npc = self.body
  local on = intent.on and string.format("%s %d,%d,%d", intent.on.kind, intent.on.x, intent.on.y, intent.on.z)
  if intent.posture ~= self.posture or on ~= self.on then
    self:setPosture(intent.posture, intent.on)
    self.posture, self.on = intent.posture, on
  end
  self:settle(getTimestampMs())
  self:gesture(intent.anim, intent.posture)
  self:letClose(intent.anim == "hug")
  if intent.gait ~= self.gait then
    if coaNpcSetRunning then coaNpcSetRunning(npc, intent.gait ~= "walk") end
    npc:setSprinting(intent.gait == "sprint")
    self.gait = intent.gait
  end
  if intent.move then
    self.facePending = false -- any new move; a hide sets it again
    self:move(intent.move)
  else
    self:faceOutWhenHidden()
  end
  -- Look towards a point (watching a fight, checking behind him). Only when
  -- he is not walking (the walk turns him its own way), nor on furniture (he
  -- looks where it does).
  if intent.face and not self.seating and npc:getCharacterActions():size() == 0 then
    npc:faceLocationF(intent.face.x, intent.face.y)
  end
  if intent.device then self:useDevice(intent.device) end
  if intent.consume then self:consume(intent.consume) end
  if intent.fill then self:fill(intent.fill) end
  if intent.treat then self:treat(intent.treat) end
  if intent.say then self:say(intent.say) end
end

-- Eat or drink that item of his (instantly, for now: the vanilla timed
-- actions, with their animation, are to try on him later). onConsumed, if
-- set, is told (the world adapter reads his pantry again).
function PZBody:consume(c)
  local npc = self.body
  local item = npc:getInventory():getItemWithIDRecursiv(c.id) -- in his bag too; nil if it is gone
  if not item then return end
  if c.kind == "eat" then npc:Eat(item, c.portion) else npc:DrinkFluid(item, c.portion) end
  self.log(c.kind .. ": " .. tostring(item:getDisplayName()))
  if self.onConsumed then self.onConsumed() end
end

-- At a tap: f = { x, y, z, ids, drink } (COA/domain/Child). He drinks from it, then
-- fills those items of his, with the game's own action. To set (PZInventory):
-- toHand, as for a bandage, and putAway(item), back in his bag. Untested in the game.
function PZBody:fill(f)
  local npc, tap = self.body, COA.Adapters.PZWorld.tapAt(f.x, f.y, f.z)
  if not tap then return end
  ISTimedActionQueue.clear(npc)
  local function take(item)
    local action = ISTakeWaterAction:new(npc, item, tap, false)
    function action.perform(a)
      ISTakeWaterAction.perform(a)
      if item then self.putAway(item) end
      if self.onConsumed then self.onConsumed() end
    end
    ISTimedActionQueue.add(action)
  end
  if f.drink then take(nil) end -- nil: the game's way to say from the tap
  for _, id in ipairs(f.ids) do
    local item = self.toHand(id, "his")
    if item and tap:canTransferFluidTo(item:getFluidContainer()) then take(item) end
  end
  self.log("at the tap: " .. #f.ids .. " to fill")
end

-- Bandage the player: t = { index, id, from, reach } (COA/domain/Child). To
-- set (PZInventory): toHand(id, from), that item in his pockets, or nil when
-- it is gone; handBack(id), back to the player.
-- The game's own action stops as soon as the patient moves at all: his goes
-- on while the player is within reach. Cut short, the player's bandage goes
-- back to them.
function PZBody:treat(t)
  local npc, player = self.body, getSpecificPlayer(0)
  ISTimedActionQueue.clear(npc) -- first: ending a bandaging may hand this one back
  local item = self.toHand(t.id, t.from)
  if not item then return end
  local part = player:getBodyDamage():getBodyParts():get(t.index)
  local action = ISApplyBandage:new(npc, player, item, part, true)
  action.stopOnWalk, action.stopOnRun, action.stopOnAim = false, false, false -- Care stops him

  local function problem()
    if not npc:getInventory():contains(item) then return "the bandage is gone" end
    if npc:DistTo(player) > t.reach or math.floor(npc:getZ()) ~= math.floor(player:getZ()) then
      return "the player is out of reach"
    end
    return nil
  end
  function action.isValid() return problem() == nil end
  for _, ending in ipairs({ "stop", "forceCancel" }) do -- under way, or not begun yet
    action[ending] = function(a)
      self.log("bandaging cut short: " .. (problem() or "interrupted"))
      ISApplyBandage[ending](a)
      if t.from == "yours" then self.handBack(t.id) end
    end
  end

  ISTimedActionQueue.add(action)
  self.log("bandaging the player with " .. tostring(item:getDisplayName()))
end

-- Work a TV, with its sounds (vanilla ISRadioAction): on or off (only with
-- power), another channel, that loud. What is left out stays as it is.
-- Changing channels and the volume is untested in the game.
function PZBody:useDevice(d)
  local ok, err = pcall(function()
    local tv = COA.Adapters.PZWorld.tvAt(d.x, d.y, d.z)
    if not tv then return end
    local data = tv:getDeviceData()
    if d.on ~= nil and d.on ~= data:getIsTurnedOn() and (not d.on or data:canBePoweredHere()) then
      data:playSoundSend(d.on and "TelevisionOn" or "TelevisionOff", false)
      data:setIsTurnedOn(d.on)
      self.log("TV " .. (d.on and "on" or "off"))
    end
    if d.volume then data:setDeviceVolume(d.volume) end
    if d.channel then
      data:playSoundSend("TelevisionZap", false)
      data:setChannel(d.channel)
      self.log("TV channel " .. d.channel)
    end
  end)
  if not ok then self.log("device: " .. tostring(err)) end
end

-- onSay(text), optional: told about everything he says (the chat log).
function PZBody:say(text)
  text = tostring(text)
  self.body:addLineChatElement(text, SPEECH_COLOR[1], SPEECH_COLOR[2], SPEECH_COLOR[3])
  if self.onSay then self.onSay(text) end
end

COA.Adapters.PZBody = PZBody
return PZBody
