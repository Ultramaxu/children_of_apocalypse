-- COA_Body.lua
-- The child's body: an IsoPlayer marked as NPC (see docs/spike-body.md).
--
-- Lua is the body and reflexes: following, going places, staying put.
-- Java (ZombieBuddy) draws the body (Npcs.java) and saves it with the game's
-- own IsoPlayer.save (NpcStore.java). The mode (follow, stay) lives in
-- ModData so it survives a reload too.
--
-- Movement always goes through vanilla timed actions (ISWalkToTimedAction):
-- they run the pathfinder inside the NPC's own update, where root motion is
-- applied. Calling PathFindBehavior2:update() from OnTick leaves the NPC
-- walking on the spot.

COA = COA or {}

local B = {
  npc = nil,          -- the IsoPlayer, while he exists in the world
  mode = "none",      -- none | follow | stay | goto | dead
  posture = "stand",  -- stand | sit | hide (while not walking)
  goal = nil,         -- {x, y, z} of the current walk
  result = "-",       -- how the last walk went
  lastError = nil,
  repathAt = 0,       -- follow: earliest time (ms) to pick a new goal
  logAt = 0,
}
COA.Body = B

-- Follow distances, in tiles.
B.FOLLOW_START = 3    -- start walking when farther than this
B.FOLLOW_STOP = 2     -- stop when this close
B.RUN_START = 8       -- run when farther than this
B.RUN_STOP = 4        -- back to walking when this close
B.REPATH_MS = 1000

local function log(msg) print("[COA-Body] " .. msg) end
local function now() return getTimestampMs() end

-- Run fn; if it throws, keep the error for the debug panel and the log.
local function try(label, fn)
  local ok, err = pcall(fn)
  if not ok then
    B.lastError = label .. ": " .. tostring(err)
    log("ERROR " .. B.lastError)
  end
  return ok
end

local function modData()
  return ModData.getOrCreate("COA_Body")
end

local function setMode(mode)
  B.mode = mode
  modData().mode = mode
end

local function distToPlayer()
  local p, n = getPlayer(), B.npc
  return math.sqrt((n:getX() - p:getX()) ^ 2 + (n:getY() - p:getY()) ^ 2), p:getZ() ~= n:getZ()
end

local function isWalking()
  return B.npc:getCharacterActions():size() > 0
end

local function setRunning(on)
  if coaNpcSetRunning then coaNpcSetRunning(B.npc, on) end
  B.running = on
end

local function walkTo(sq)
  ISTimedActionQueue.clear(B.npc)
  local action = ISWalkToTimedAction:new(B.npc, sq)
  action:setOnComplete(function() B.result = "arrived" end)
  ISTimedActionQueue.add(action)
  B.goal = { sq:getX(), sq:getY(), sq:getZ() }
  B.result = "walking"
end

local function stopWalking()
  ISTimedActionQueue.clear(B.npc)
  B.npc:getPathFindBehavior2():cancel()
  B.npc:setPath2(nil)
  setRunning(false)
  B.goal = nil
end

-- The free square next to sq that is closest to the child, so he stops on
-- his side of the player instead of walking around them.
local function freeSquareNear(sq)
  local cell, best, bestD = getCell(), nil, nil
  for dx = -1, 1 do
    for dy = -1, 1 do
      if dx ~= 0 or dy ~= 0 then
        local s = cell:getGridSquare(sq:getX() + dx, sq:getY() + dy, sq:getZ())
        if s and s:isFree(false) then
          local d = B.npc and ((s:getX() - B.npc:getX()) ^ 2 + (s:getY() - B.npc:getY()) ^ 2) or 0
          if not bestD or d < bestD then best, bestD = s, d end
        end
      end
    end
  end
  return best
end

-- Posture: how he holds himself while not walking. "stand", "sit" (on the
-- ground) or "hide" (crouched). Kept in ModData so it survives a reload.

local function isSitting()
  return B.npc:isSitOnGround() or B.npc:isCurrentState(PlayerSitOnGroundState.instance())
end

local function applyPosture(posture)
  local npc = B.npc
  if posture == "sit" then
    npc:setSneaking(false)
    if not isSitting() then npc:reportEvent("EventSitOnGround") end
  elseif posture == "hide" then
    if isSitting() then npc:setVariable("forceGetUp", true) end
    npc:setSneaking(true)
  else
    if isSitting() then npc:setVariable("forceGetUp", true) end
    npc:setSneaking(false)
  end
end

local function setPosture(posture)
  B.posture = posture
  modData().posture = posture
  try("posture " .. posture, function() applyPosture(posture) end)
end

-- Actions -----------------------------------------------------------------

function B.exists() return B.npc ~= nil and not B.npc:isDead() end

function B.spawn()
  if B.npc then log("already here"); return end
  local psq = getPlayer():getCurrentSquare()
  local sq = freeSquareNear(psq) or psq
  try("spawn", function()
    local npc = IsoPlayer.new(getCell(), SurvivorFactory.CreateSurvivor(), sq:getX(), sq:getY(), sq:getZ())
    npc:setNpc(true)
    npc:setSceneCulled(false)
    if coaNpcRegister then coaNpcRegister(npc) end
    B.npc = npc
    B.lastError = nil
    setMode("follow")
    setPosture("stand")
    log(string.format("spawned %s at %d,%d,%d", tostring(npc), sq:getX(), sq:getY(), sq:getZ()))
  end)
end

function B.follow()
  if not B.exists() then return end
  setPosture("stand")
  setMode("follow")
  B.repathAt = 0
  log("following")
end

function B.stay()
  if not B.exists() then return end
  try("stay", stopWalking)
  setMode("stay")
  log("staying")
end

-- Sit on the ground where he is (and stay).
function B.sit()
  if not B.exists() then return end
  try("sit", stopWalking)
  setMode("stay")
  setPosture("sit")
  log("sitting")
end

-- Crouch where he is (and stay). Later: look for cover first.
function B.hide()
  if not B.exists() then return end
  try("hide", stopWalking)
  setMode("stay")
  setPosture("hide")
  log("hiding")
end

-- Stand up, if sitting or crouched, and stay.
function B.standUp()
  if not B.exists() then return end
  setPosture("stand")
  log("standing")
end

-- A speech bubble over his head.
function B.say(text)
  if not B.exists() then return end
  try("say", function() B.npc:Say(tostring(text)) end)
  log("says: " .. tostring(text))
end

function B.goTo(x, y, z)
  if not B.exists() then return end
  local sq = getCell():getGridSquare(x, y, z)
  if not sq then log("goTo: square not loaded"); return end
  setPosture("stand")
  try("goTo", function() walkTo(sq) end)
  setMode("goto")
  log(string.format("going to %d,%d,%d", x, y, z))
end

function B.despawn()
  if not B.npc then return end
  try("despawn", function()
    stopWalking()
    if coaNpcUnregister then coaNpcUnregister(B.npc) end
    B.npc:removeFromSquare()
    B.npc:removeFromWorld()
  end)
  log("despawned")
  B.npc = nil
  setMode("none")
end

-- Behaviour, every tick -----------------------------------------------------

local function updateFollow()
  local dist, otherFloor = distToPlayer()
  local walking = isWalking()
  if (dist > B.FOLLOW_START or otherFloor) and now() >= B.repathAt then
    -- Re-aim at the player now and then; the walk action follows the path.
    local psq = getPlayer():getCurrentSquare()
    local sq = psq and (freeSquareNear(psq) or psq)
    local moved = not B.goal or not sq or sq:getX() ~= B.goal[1] or sq:getY() ~= B.goal[2] or sq:getZ() ~= B.goal[3]
    if sq and (moved or not walking) then try("follow", function() walkTo(sq) end) end
    B.repathAt = now() + B.REPATH_MS
  elseif dist <= B.FOLLOW_STOP and not otherFloor and walking then
    try("follow stop", stopWalking)
    B.result = "close"
  end
  if walking or dist > B.FOLLOW_START then
    if not B.running and dist > B.RUN_START then setRunning(true)
    elseif B.running and dist < B.RUN_STOP then setRunning(false) end
  end
end

local function tick()
  local npc = B.npc
  if not npc then return end
  if npc:isDead() then
    -- Vanilla takes it from here: a corpse, and if he was infected, a zombie.
    log("he died")
    if coaNpcUnregister then coaNpcUnregister(npc) end
    B.npc = nil
    B.goal = nil
    setMode("dead")
    return
  end
  if B.mode == "follow" then
    updateFollow()
  elseif B.mode == "goto" and not isWalking() then
    log("goTo finished: " .. tostring(B.result))
    setRunning(false)
    setMode("stay")
  end
end

Events.OnTick.Add(tick)

-- Status, for the debug panel ---------------------------------------------

function B.statusLines()
  local lines = {}
  local npc = B.npc
  if not npc then
    lines[1] = "No child. Click Spawn."
  else
    local dist = distToPlayer()
    lines[#lines + 1] = string.format("pos %.1f, %.1f, %d   dist %.1f", npc:getX(), npc:getY(), math.floor(npc:getZ()), dist)
    lines[#lines + 1] = string.format("mode %s   posture %s   walk %s   run %s", B.mode, B.posture, tostring(B.result), tostring(B.running or false))
    lines[#lines + 1] = string.format("health %.2f   state %s", npc:getHealth(), npc:getActionStateName())
    if B.goal then lines[#lines + 1] = string.format("goal %d, %d, %d", B.goal[1], B.goal[2], B.goal[3]) end
  end
  if B.lastError then lines[#lines + 1] = "ERROR " .. B.lastError end
  return lines
end

-- Save and load -------------------------------------------------------------

Events.OnSave.Add(function()
  if coaNpcSaveAll then log("saved " .. tostring(coaNpcSaveAll()) .. " body(ies)") end
end)

local function adoptLoaded()
  if B.npc or not coaNpcGet then return end
  local npc = coaNpcGet(0)
  if not npc then return end
  B.npc = npc
  local saved = modData().mode
  B.mode = (saved == "goto" or saved == nil or saved == "none") and "stay" or saved
  setPosture(B.mode == "follow" and "stand" or (modData().posture or "stand"))
  log("back from the save: " .. tostring(npc) .. ", mode " .. B.mode .. ", posture " .. B.posture)
end

Events.OnGameStart.Add(function()
  if not coaNpcLoadAll then
    log("Java half missing: the child cannot be loaded")
    return
  end
  log("loaded " .. tostring(coaNpcLoadAll()) .. " body(ies), pending " .. tostring(coaNpcPendingCount()))
  adoptLoaded()
end)

-- Bodies whose square was not loaded at game start: try again each second.
local nextPendingCheck = 0
Events.OnTick.Add(function()
  if not coaNpcPendingCount or coaNpcPendingCount() == 0 then return end
  if now() < nextPendingCheck then return end
  nextPendingCheck = now() + 1000
  if coaNpcPlacePending() > 0 then adoptLoaded() end
end)
