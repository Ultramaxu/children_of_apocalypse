-- COA_FirstAid.lua
-- First aid from the player's side: the child's health, in vanilla's own
-- health window (as for another player in multiplayer: right-click a wound to
-- treat it), and asking the child to treat you. The child holds still
-- meanwhile (COA/domain/behaviors/Care, PZWorld:cared).
-- From the child panel, and the right-click menu next to the child (COA_Feed).

require "TimedActions/ISMedicalCheckAction"
require "TimedActions/ISTimedActionQueue"
require "COA_Child"
require "COA_Belongings"

COA = COA or {}

local A = {}
COA.FirstAid = A

-- Vanilla's, but for a patient who may still be walking when you start: it
-- waits, and does not mind that they moved.
COACheckAction = ISMedicalCheckAction:derive("COACheckAction")

function COACheckAction:isValid()
  local npc = COA.Child.body:npc()
  return npc == self.otherPlayer and not npc:isDead() and COA.Belongings.near(self.character, npc)
end

function COACheckAction:waitToStart()
  self.character:faceThisObject(self.otherPlayer)
  return self.character:shouldBeTurning() or self.otherPlayer:getCharacterActions():size() > 0
end

-- Look at the child's wounds: walk up, check, and the window opens.
function A.check()
  local npc = COA.Child.body:npc()
  if npc and COA.Belongings.approach() then
    ISTimedActionQueue.add(COACheckAction:new(getSpecificPlayer(0), npc))
  end
end

-- The child bandages you: any wound, hidden ones too (you show it).
function A.treatMe()
  COA.Child.treatPlayer(nil, true)
end
