-- COA_DebugPanel.lua
-- A small debug window for the NPC spike. Open it from the right-click menu
-- in the world: "COA debug panel".

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"

COA = COA or {}

COADebugPanel = ISCollapsableWindow:derive("COADebugPanel")

local BUTTONS = {
  { "Spawn NPC next to me",   function() COA.Spike.spawn() end },
  { "Mark this spot",         function() COA.Spike.markSpot() end },
  { "Walk to mark",           function() COA.Spike.walkToMark() end },
  { "Follow me",              function() COA.Spike.follow() end },
  { "Stop",                   function() COA.Spike.stop() end },
  { "Despawn",                function() COA.Spike.despawn() end },
}

local PAD, BTN_H, GAP, LINE_H, STATUS_LINES = 10, 24, 4, 18, 6

function COADebugPanel:createChildren()
  ISCollapsableWindow.createChildren(self)
  local y = self:titleBarHeight() + PAD
  for _, b in ipairs(BUTTONS) do
    local btn = ISButton:new(PAD, y, self.width - PAD * 2, BTN_H, b[1], self, function() b[2]() end)
    btn:initialise()
    btn:instantiate()
    self:addChild(btn)
    y = y + BTN_H + GAP
  end
  self.statusY = y + PAD
  self:setHeight(self.statusY + STATUS_LINES * LINE_H + PAD)
end

function COADebugPanel:render()
  ISCollapsableWindow.render(self)
  if self.isCollapsed then return end
  local y = self.statusY
  for _, line in ipairs(COA.Spike.statusLines()) do
    local isError = line:sub(1, 5) == "ERROR"
    self:drawText(line, PAD, y, 1, isError and 0.4 or 1, isError and 0.4 or 1, 1, UIFont.Small)
    y = y + LINE_H
  end
end

function COADebugPanel:close()
  ISCollapsableWindow.close(self)
  self:removeFromUIManager()
  COADebugPanel.instance = nil
end

function COADebugPanel:new(x, y)
  local o = ISCollapsableWindow.new(self, x, y, 320, 300)
  o.title = "COA debug"
  o.resizable = false
  return o
end

function COADebugPanel.toggle()
  if COADebugPanel.instance then
    COADebugPanel.instance:close()
    return
  end
  local panel = COADebugPanel:new(100, 200)
  panel:initialise()
  panel:addToUIManager()
  COADebugPanel.instance = panel
end

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldObjects, test)
  if test then return end
  context:addOption("COA debug panel", nil, COADebugPanel.toggle)
end)
