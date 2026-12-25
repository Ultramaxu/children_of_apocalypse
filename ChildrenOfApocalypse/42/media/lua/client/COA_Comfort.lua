-- COA_Comfort.lua
-- Comforting the child: a hug, a pat on the head, a hand to wipe the tears. From the
-- right-click menu next to the child (COA_Feed) and the child panel. What it does is
-- the domain's (COA/domain/Child:comfort); hugged, the child stands still and hugs
-- back (COA/domain/behaviors/Care, PZWorld:cared).
-- The clips are ours (media/anims_X/Bob/Bob_COA_*.x, tools/make_comfort_clips.py), played
-- by media/AnimSets/player/actions/COA*.xml, on the upper body only.
-- Untested in the game.

require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "ISUI/ISContextMenu"
require "COA_Child"
require "COA_Belongings"

COA = COA or {}

local M = {}
COA.Comfort = M

-- anim: standing; time: how long (50 is about a second); gap: how close, in tiles.
local WAYS = {
  hug = { anim = "COAHug", time = 220, gap = 0.30 },
  pat = { anim = "COAPat", time = 120, gap = 0.50 },
  tears = { anim = "COATears", time = 150, gap = 0.50 },
}
local STEP = 0.03          -- the child comes that close by this much each time (tiles)
local GET_UP_MS = 6000     -- not up by then: hugged as they are

local function seated(npc) return npc:isSittingOnFurniture() or npc:isSitOnGround() or npc:isOnBed() end

COAComfortAction = ISBaseTimedAction:derive("COAComfortAction")

function COAComfortAction:isValid()
  local npc = COA.Child.body:npc()
  return npc == self.otherPlayer and not npc:isDead() and COA.Belongings.near(self.character, npc)
end

-- Facing the child, who has stopped, and got up for a hug.
function COAComfortAction:waitToStart()
  local npc = self.otherPlayer
  self.since = self.since or getTimestampMs()
  self.character:faceThisObject(npc)
  if self.character:shouldBeTurning() then return true end
  return self.comfort == "hug" and seated(npc) and getTimestampMs() - self.since < GET_UP_MS
end

function COAComfortAction:start()
  self.begun = true
  if self.comfort ~= "hug" and seated(self.otherPlayer) then
    self:setActionAnim("Loot") -- down to where they sit
    self:setAnimVariable("LootPosition", "Low")
  else
    self:setActionAnim(WAYS[self.comfort].anim)
  end
  self:setOverrideHandModels(nil, nil)
end

function COAComfortAction:update()
  local player, npc = self.character, self.otherPlayer
  player:faceThisObject(npc)
  if not COA.Belongings.beside(player, npc) then return self:forceStop() end -- the child ran
  if seated(npc) then return end
  npc:faceThisObject(player)
  local dx, dy = player:getX() - npc:getX(), player:getY() - npc:getY()
  local away = math.sqrt(dx * dx + dy * dy)
  local step = math.min(STEP, away - WAYS[self.comfort].gap)
  if step > 0 then
    npc:setX(npc:getX() + dx / away * step)
    npc:setY(npc:getY() + dy / away * step)
  end
end

function COAComfortAction:perform()
  COA.Child.comfort(self.comfort)
  ISBaseTimedAction.perform(self)
end

function COAComfortAction:new(player, npc, how)
  local o = ISBaseTimedAction.new(self, player)
  o.otherPlayer, o.comfort = npc, how
  o.maxTime = player:isTimedActionInstant() and 1 or WAYS[how].time
  return o
end

-- how: "hug" | "pat" | "tears". Walks up first.
function M.give(how)
  local npc = COA.Child.body:npc()
  if npc and COA.Belongings.approach() then
    ISTimedActionQueue.add(COAComfortAction:new(getSpecificPlayer(0), npc, how))
  end
end

-- The options, under a "Comfort <name>" entry of context. Asleep, the child is left alone.
function M.addOptions(context)
  local parent = context:addOption("Comfort " .. COA.Child.name())
  if COA.Child.service:asleep() then
    parent.notAvailable = true
    return
  end
  local sub = ISContextMenu:getNew(context)
  context:addSubMenu(parent, sub)
  sub:addOption("Hug", "hug", M.give)
  sub:addOption("Pat on the head", "pat", M.give)
  if COA.Child.service:crying() then sub:addOption("Wipe the tears", "tears", M.give) end
end

-- The child panel's Comfort button: the same, at the mouse.
function M.openMenu()
  local player = getSpecificPlayer(0)
  if not player or not COA.Child.body:npc() then return end
  M.addOptions(ISContextMenu.get(player:getPlayerNum(), getMouseX(), getMouseY()))
end
