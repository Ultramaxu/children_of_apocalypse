-- COA/adapters/PZBody.lua
-- BodyPort adapter: the child's body in Project Zomboid, an IsoPlayer marked
-- as NPC (see docs/spike-body.md). Carries out the domain's intents; makes no
-- decisions of its own.
--
-- How PZ needs things done:
-- - Walking goes through vanilla timed actions (ISWalkToTimedAction). They run
--   the pathfinder inside the NPC's own update, where root motion is applied.
-- - Running is vanilla's AI flag (Java: coaNpcSetRunning).
-- - Sitting is the EventSitOnGround event; getting up is forceGetUp.
-- - Speech goes straight to his own chat element: Say() on an IsoPlayer is
--   routed through the chat by player and showed over the real player.
-- - Java (Npcs.java, NpcStore.java) draws the body and saves it.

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
  self.gait, self.posture = nil, nil
end

function PZBody:take(npc)
  npc:setNpc(true)
  npc:setSceneCulled(false)
  if coaNpcRegister then coaNpcRegister(npc) end
  self.body = npc
  forgetState(self)
end

function PZBody:spawnNearPlayer()
  local psq = getPlayer():getCurrentSquare()
  local sq = self:freeSquareNear(psq) or psq
  local npc = IsoPlayer.new(getCell(), SurvivorFactory.CreateSurvivor(), sq:getX(), sq:getY(), sq:getZ())
  self:take(npc)
  self.log(string.format("spawned %s at %d,%d,%d", tostring(npc), sq:getX(), sq:getY(), sq:getZ()))
  return true
end

-- A body NpcStore rebuilt from the save (the first registered NPC).
function PZBody:adoptLoaded()
  if self.body or not coaNpcGet then return self.body ~= nil end
  local npc = coaNpcGet(0)
  if not npc then return false end
  self.body = npc
  forgetState(self)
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

-- He died: the game owns the corpse now.
function PZBody:release()
  if coaNpcUnregister then coaNpcUnregister(self.body) end
  self.body = nil
end

function PZBody:walkTo(sq)
  local npc = self.body
  ISTimedActionQueue.clear(npc)
  ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, sq))
end

local function isSitting(npc)
  return npc:isSitOnGround() or npc:isCurrentState(PlayerSitOnGroundState.instance())
end

function PZBody:setPosture(posture)
  local npc = self.body
  if posture == "sit" then
    npc:setSneaking(false)
    if not isSitting(npc) then npc:reportEvent("EventSitOnGround") end
  else
    if isSitting(npc) then npc:setVariable("forceGetUp", true) end
    npc:setSneaking(posture == "crouch")
  end
end

function PZBody:move(m)
  local npc = self.body
  if m.kind == "stop" then
    stopWalking(npc)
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

-- Carry out one intent (see COA/domain/Child.lua). Posture first, so he gets
-- up before walking off.
function PZBody:apply(intent)
  local npc = self.body
  if intent.posture ~= self.posture then
    self:setPosture(intent.posture)
    self.posture = intent.posture
  end
  if intent.gait ~= self.gait then
    if coaNpcSetRunning then coaNpcSetRunning(npc, intent.gait == "run") end
    self.gait = intent.gait
  end
  if intent.move then self:move(intent.move) end
  if intent.say then self:say(intent.say) end
end

function PZBody:say(text)
  self.body:addLineChatElement(tostring(text), SPEECH_COLOR[1], SPEECH_COLOR[2], SPEECH_COLOR[3])
end

COA.Adapters.PZBody = PZBody
return PZBody
