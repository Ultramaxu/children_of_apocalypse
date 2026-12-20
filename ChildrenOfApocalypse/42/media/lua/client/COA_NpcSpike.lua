-- COA_NpcSpike.lua
-- Phase 1 spike, option B: an IsoPlayer marked as NPC. Spawn it, send it
-- walking with the game's own pathfinder, and report what it does.
-- Driven from the debug panel (COA_DebugPanel.lua). Not for real play.

COA = COA or {}
local S = {
  npc = nil,        -- the IsoPlayer, while spawned
  mode = "none",    -- none | idle | walk | follow
  mark = nil,       -- {x, y, z}: a spot to walk to
  result = "-",     -- last PathFindBehavior2 result
  lastError = nil,
  lastPos = nil,    -- for "is it actually moving?"
  logAt = 0,        -- next time (ms) to log status while moving
  repathAt = 0,     -- next time (ms) follow mode re-paths
}
COA.Spike = S

local function log(msg) print("[COA-NPC] " .. msg) end

-- Run fn, and if it throws, keep the error for the panel and the log.
local function try(label, fn)
  local ok, err = pcall(fn)
  if not ok then
    S.lastError = label .. ": " .. tostring(err)
    log("ERROR " .. S.lastError)
  end
  return ok
end

local function now() return getTimestampMs() end

local function freeSquareNear(sq)
  local cell = getCell()
  for dx = -1, 1 do
    for dy = -1, 1 do
      if dx ~= 0 or dy ~= 0 then
        local s = cell:getGridSquare(sq:getX() + dx, sq:getY() + dy, sq:getZ())
        if s and s:isFree(false) then return s end
      end
    end
  end
  return sq
end

-- Movement goes through vanilla timed actions (ISWalkToTimedAction). They
-- run the pathfinder inside the NPC's own update, right after its animation,
-- which is where root motion gets applied. Calling PathFindBehavior2:update()
-- from OnTick instead leaves the NPC walking on the spot.
local function walkTo(x, y, z)
  local sq = getCell():getGridSquare(x, y, z)
  if not sq then return false end
  ISTimedActionQueue.clear(S.npc)
  local action = ISWalkToTimedAction:new(S.npc, sq)
  action:setOnComplete(function() S.result = "arrived" end)
  ISTimedActionQueue.add(action)
  S.result = "walking"
  return true
end

local function isWalking()
  return S.npc:getCharacterActions():size() > 0
end

local function stopPath()
  ISTimedActionQueue.clear(S.npc)
  S.npc:getPathFindBehavior2():cancel()
  S.npc:setPath2(nil)
end

-- A free square next to the player (the player's own square is taken).
local function squareNearPlayer()
  local p = getPlayer()
  local sq = p:getCurrentSquare()
  if not sq then return nil end
  return freeSquareNear(sq)
end

function S.spawn()
  if S.npc then log("already spawned"); return end
  local sq = freeSquareNear(getPlayer():getCurrentSquare())
  try("spawn", function()
    local desc = SurvivorFactory.CreateSurvivor()
    local npc = IsoPlayer.new(getCell(), desc, sq:getX(), sq:getY(), sq:getZ())
    npc:setNpc(true)
    npc:setSceneCulled(false)
    if coaNpcRegister then coaNpcRegister(npc) end -- Java draws it (see Npcs.java)
    S.npc = npc
    S.mode = "idle"
    S.lastError = nil
    log(string.format("spawned %s at %d,%d,%d (active players: %s)",
      tostring(npc), sq:getX(), sq:getY(), sq:getZ(), tostring(getNumActivePlayers())))
  end)
end

function S.markSpot()
  local p = getPlayer()
  S.mark = { math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ()) }
  log(string.format("mark set at %d,%d,%d", S.mark[1], S.mark[2], S.mark[3]))
end

function S.walkToMark()
  if not S.npc or not S.mark then return end
  try("walkToMark", function()
    walkTo(S.mark[1], S.mark[2], S.mark[3])
    S.mode = "walk"
    log(string.format("walking to mark %d,%d,%d", S.mark[1], S.mark[2], S.mark[3]))
  end)
end

function S.follow()
  if not S.npc then return end
  S.mode = "follow"
  S.repathAt = 0
  log("following the player")
end

function S.stop()
  if not S.npc then return end
  try("stop", stopPath)
  S.mode = "idle"
  log("stopped")
end

function S.despawn()
  if not S.npc then return end
  try("despawn", function()
    stopPath()
    if coaNpcUnregister then coaNpcUnregister(S.npc) end
    S.npc:removeFromSquare()
    S.npc:removeFromWorld()
  end)
  log("despawned")
  S.npc = nil
  S.mode = "none"
  S.result = "-"
end

-- One line per fact, for the panel and the log.
function S.statusLines()
  local lines = {}
  local npc = S.npc
  if not npc then
    lines[1] = "No NPC. Click Spawn."
  else
    local p = getPlayer()
    local dist = math.sqrt((npc:getX() - p:getX()) ^ 2 + (npc:getY() - p:getY()) ^ 2)
    local state = npc:getCurrentState()
    lines[#lines + 1] = string.format("pos %.1f, %.1f, %d   dist %.1f", npc:getX(), npc:getY(), math.floor(npc:getZ()), dist)
    lines[#lines + 1] = "mode " .. S.mode .. "   path " .. tostring(S.result)
    lines[#lines + 1] = "state " .. tostring(state)
    lines[#lines + 1] = string.format("npc %s  dead %s  moving %s",
      tostring(npc:isNpc()), tostring(npc:isDead()), tostring(npc:getPathFindBehavior2():isMovingUsingPathFind()))
  end
  if S.mark then lines[#lines + 1] = string.format("mark %d, %d, %d", S.mark[1], S.mark[2], S.mark[3]) end
  if S.lastError then lines[#lines + 1] = "ERROR " .. S.lastError end
  return lines
end

local function tick()
  local npc = S.npc
  if not npc then return end
  if npc:isDead() then
    if S.mode ~= "dead" then log("the NPC died"); S.mode = "dead" end
    return
  end
  if S.mode == "follow" then
    local p = getPlayer()
    local dist = math.sqrt((npc:getX() - p:getX()) ^ 2 + (npc:getY() - p:getY()) ^ 2)
    if dist > 3 and now() >= S.repathAt then
      -- Re-aim at the player now and then; the walk action follows the path.
      local sq = squareNearPlayer()
      if sq then try("follow", function() walkTo(sq:getX(), sq:getY(), sq:getZ()) end) end
      S.repathAt = now() + 1500
    elseif dist <= 2 and isWalking() then
      try("follow stop", stopPath)
      S.result = "close"
    end
  elseif S.mode == "walk" and not isWalking() then
    log("walk finished: " .. tostring(S.result))
    S.mode = "idle"
  end
  -- While it should be moving, log once a second, so console.txt shows the trail.
  if S.mode == "walk" or S.mode == "follow" then
    if now() >= S.logAt then
      S.logAt = now() + 1000
      local pos = string.format("%.1f,%.1f", npc:getX(), npc:getY())
      log(table.concat(S.statusLines(), " | ") .. (pos == S.lastPos and "  (NOT MOVING)" or ""))
      S.lastPos = pos
    end
  end
end

Events.OnTick.Add(tick)

-- Persistence (Java NpcStore): bodies are saved with the game's own
-- IsoPlayer.save into coa_npcs.bin in the save folder, and rebuilt on load.
Events.OnSave.Add(function()
  if coaNpcSaveAll then
    log("saved " .. tostring(coaNpcSaveAll()) .. " NPC(s)")
  end
end)

local function adoptLoaded()
  if not S.npc and coaNpcGet then
    local npc = coaNpcGet(0)
    if npc then
      S.npc = npc
      S.mode = "idle"
      log("NPC back from the save: " .. tostring(npc))
    end
  end
end

Events.OnGameStart.Add(function()
  if not coaNpcLoadAll then return end
  log("loaded " .. tostring(coaNpcLoadAll()) .. " NPC(s), pending " .. tostring(coaNpcPendingCount()))
  adoptLoaded()
end)

-- NPCs whose square was not loaded yet at game start: try again each second.
local nextPendingCheck = 0
Events.OnTick.Add(function()
  if not coaNpcPendingCount or coaNpcPendingCount() == 0 then return end
  if now() < nextPendingCheck then return end
  nextPendingCheck = now() + 1000
  if coaNpcPlacePending() > 0 then adoptLoaded() end
end)
