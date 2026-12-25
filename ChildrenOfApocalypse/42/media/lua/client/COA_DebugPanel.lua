-- COA_DebugPanel.lua
-- A small debug window over COA.Child (COA_Child.lua). Open it from the
-- right-click menu in the world: "COA debug panel".

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"

COA = COA or {}

COADebugPanel = ISCollapsableWindow:derive("COADebugPanel")

local mark = nil -- a spot for "Go to mark", set with "Mark this spot"

local BUTTONS = {
  { "Spawn a son next to me",      function() COA.Child.spawn("boy") end },
  { "Spawn a daughter next to me", function() COA.Child.spawn("girl") end },
  { "Follow me",              function() COA.Child.follow() end },
  { "Stay here",              function() COA.Child.stay() end },
  { "Mark this spot",         function()
      local p = getSpecificPlayer(0)
      mark = { math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ()) }
    end },
  { "Go to mark",             function() if mark then COA.Child.goTo(mark[1], mark[2], mark[3]) end end },
  { "Sit",                    function() COA.Child.sit() end },
  { "Sleep (at home)",        function() COA.Child.sleep() end },
  { "Heal",                   function() COA.Child.heal() end },
  { "Hope: max",              function() COA.Child.setHope(100) end },
  { "Hope: zero",             function() COA.Child.setHope(0) end },
  { "Cry",                    function() COA.Child.cry() end },
  { "Spawn mom (10 tiles away)", function() COA.Child.spawnMom() end },
  { "Hide (crouch)",          function() COA.Child.hide() end },
  { "Say hello",              function() COA.Child.say("Hi! I'm right here.") end },
  { "Switch template",        function() COA.Child.nextTemplate() end },
  { "Ping mind",              function() if COA.Bridge then COA.Bridge.emit("ping", { from = "debug panel" }) end end },
  { "Despawn",                function() COA.Child.despawn() end },
}

local PAD, BTN_H, GAP, LINE_H, STATUS_LINES = 10, 24, 4, 18, 13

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
  local lines = COA.Child.statusLines()
  lines[#lines + 1] = "mind: " .. ((COA.Bridge and COA.Bridge.mindOnline()) and "online" or "offline")
  local b = COA.Bridge and COA.Bridge.mindStatus
  if b then
    lines[#lines + 1] = string.format("llm: events %s/%s, remarks %s/%s this game hour, calls %s/%s today",
      tostring(b.events_this_hour), tostring(b.events_per_game_hour),
      tostring(b.remarks_this_hour), tostring(b.remarks_per_game_hour), tostring(b.calls_today), tostring(b.calls_per_day or "unlimited"))
    lines[#lines + 1] = string.format("llm cost: $%.4f today, $%.4f this session",
      tonumber(b.cost_today_usd) or 0, tonumber(b.cost_session_usd) or 0)
  end
  if mark then lines[#lines + 1] = string.format("mark %d, %d, %d", mark[1], mark[2], mark[3]) end
  for _, line in ipairs(lines) do
    local isError = line:sub(1, 5) == "ERROR"
    self:setWidth(math.max(self.width, getTextManager():MeasureStringX(UIFont.Small, line) + PAD * 2))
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
