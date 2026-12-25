-- COA_ChildPanel.lua
-- The player's view of the child: a button in the left sidebar (below the
-- vanilla ones) toggles a panel with his gauges (health, food, water,
-- energy, alert, hope), his basic orders (follow, stay here, hide, go home), bringing him
-- next to you, setting home where you stand, giving him food or drink (COA_Feed), his inventory
-- (COA_InventoryWindow), first aid both ways (COA_FirstAid), hair and skin
-- (COA_Looks), showing him
-- something (COA_Look), Talk and the chat log. Reads and orders through
-- COA.Child and COA.Places only.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISEquippedItem"

COA = COA or {}

COAChildPanel = ISCollapsableWindow:derive("COAChildPanel")

local GAUGES = {
  { key = "health", label = "Health", color = { 0.80, 0.25, 0.25 } },
  { key = "food",   label = "Food",   color = { 0.85, 0.55, 0.20 } },
  { key = "water",  label = "Water",  color = { 0.30, 0.55, 0.90 } },
  { key = "energy", label = "Energy", color = { 0.65, 0.50, 0.90 } },
  { key = "alert",  label = "Alert",  color = { 0.95, 0.80, 0.20 } },
  { key = "hope",   label = "Hope",   color = { 0.40, 0.80, 0.40 } },
}

local ORDERS = {
  { "Follow me", function() COA.Child.follow() end },
  { "Stay here", function() COA.Child.stay() end },
  { "Hide",      function() COA.Child.hide() end },
  { "Go home",   function() if COA.Places then COA.Places.goHome() end end },
  { "Bring here", function() COA.Child.bring() end },
  { "Set home here", function()
      local p = getSpecificPlayer(0)
      if p and COA.Places then
        COA.Places.setHome("Home", math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ()))
      end
    end },
  { "Inventory", function() if COAInventoryWindow then COAInventoryWindow.toggle() end end },
  { "Give...",   function() if COA.Feed then COA.Feed.openMenu() end end },
  { "Health",    function() if COA.FirstAid then COA.FirstAid.check() end end },
  { "Treat me",  function() if COA.FirstAid then COA.FirstAid.treatMe() end end },
  { "Comfort...", function() if COA.Comfort then COA.Comfort.openMenu() end end },
  { "Look at this", function() if COA.Look then COA.Look.start() end end },
  { "Looks...",  function() if COA.Looks then COA.Looks.openMenu() end end },
  { "Talk (T)",  function() if COATalkBox then COATalkBox.open() end end },
  { "Chat log",  function() if COA.ChatLog then COA.ChatLog.toggle() end end },
}

local PAD, ROW_H, BAR_H, LABEL_W, BTN_H, GAP = 10, 22, 12, 60, 24, 4
local WIDTH = 260

function COAChildPanel:createChildren()
  ISCollapsableWindow.createChildren(self)
  self.gaugesY = self:titleBarHeight() + PAD
  local y = self.gaugesY + #GAUGES * ROW_H + PAD
  local btnW = (self.width - PAD * 2 - GAP) / 2
  for i, o in ipairs(ORDERS) do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    local btn = ISButton:new(PAD + col * (btnW + GAP), y + row * (BTN_H + GAP), btnW, BTN_H, o[1], self,
                             function() o[2]() end)
    btn:initialise()
    btn:instantiate()
    self:addChild(btn)
  end
  local rows = math.ceil(#ORDERS / 2)
  self:setHeight(y + rows * (BTN_H + GAP) + PAD)
end

function COAChildPanel:render()
  ISCollapsableWindow.render(self)
  if self.isCollapsed then return end
  local g = COA.Child.gauges()
  if not g then
    self:drawText(COA.Child.away() and COA.Child.name() .. " is too far away." or "No child with you.", PAD, self.gaugesY, 1, 1, 1, 1, UIFont.Small)
    self:drawText("Bring here: next to you, wherever they are.", PAD, self.gaugesY + ROW_H, 1, 1, 1, 1, UIFont.Small)
    return
  end
  local barX, barW = PAD + LABEL_W, self.width - PAD * 2 - LABEL_W - 40
  for i, gauge in ipairs(GAUGES) do
    local y = self.gaugesY + (i - 1) * ROW_H
    local v = math.max(0, math.min(100, g[gauge.key] or 0))
    local c = gauge.color
    self:drawText(gauge.label, PAD, y, 1, 1, 1, 1, UIFont.Small)
    self:drawRect(barX, y + 3, barW, BAR_H, 0.6, 0.1, 0.1, 0.1)
    self:drawRect(barX, y + 3, barW * v / 100, BAR_H, 0.9, c[1], c[2], c[3])
    self:drawRectBorder(barX, y + 3, barW, BAR_H, 0.8, 0.5, 0.5, 0.5)
    self:drawText(string.format("%d%%", math.floor(v + 0.5)), barX + barW + 6, y, 1, 1, 1, 1, UIFont.Small)
  end
end

function COAChildPanel:close()
  ISCollapsableWindow.close(self)
  self:setVisible(false)
  COAChildPanel.refreshButton()
end

function COAChildPanel:new(x, y)
  local o = ISCollapsableWindow.new(self, x, y, WIDTH, 200)
  o.title = "Child"
  o.resizable = false
  return o
end

-- The sidebar button --------------------------------------------------------

local function iconFor(on)
  local size = TEXTURE_WIDTH or 48 -- vanilla's sidebar icon size (a global in ISEquippedItem)
  return getTexture("media/ui/COA/Child_" .. (on and "On" or "Off") .. "_" .. size .. ".png")
end

function COAChildPanel.isShown()
  return COAChildPanel.instance ~= nil and COAChildPanel.instance:isVisible()
end

function COAChildPanel.refreshButton()
  local btn = COAChildPanel.button
  if btn then btn:setImage(iconFor(COAChildPanel.isShown())) end
end

function COAChildPanel.toggle()
  local panel = COAChildPanel.instance
  if not panel then
    local sidebar = ISEquippedItem.instance
    local x = sidebar and (sidebar:getRight() + 10) or 80
    local y = COAChildPanel.button and (sidebar:getY() + COAChildPanel.button:getY()) or 200
    panel = COAChildPanel:new(x, y)
    panel:initialise()
    panel:addToUIManager()
    COAChildPanel.instance = panel
  else
    panel:setVisible(not panel:isVisible())
  end
  COAChildPanel.refreshButton()
end

-- Add our button at the bottom of the vanilla sidebar.
local function addButton(sidebar)
  local w, h = TEXTURE_WIDTH or 48, TEXTURE_HEIGHT or 36
  local bottom = 0
  for _, child in pairs(sidebar:getChildren()) do
    if child.Type == "ISButton" and child:isVisible() then bottom = math.max(bottom, child:getBottom()) end
  end
  local btn = ISButton:new(0, bottom + (UI_BORDER_SPACING or 10) + 5, w, h, "", sidebar,
                           function() COAChildPanel.toggle() end)
  btn:setImage(iconFor(false))
  btn.internal = "COA_CHILD"
  btn:initialise()
  btn:instantiate()
  btn:setDisplayBackground(false)
  btn:ignoreWidthChange()
  btn:ignoreHeightChange()
  sidebar:addChild(btn)
  sidebar:addMouseOverToolTipItem(btn, "Child")
  sidebar:shrinkWrap()
  COAChildPanel.button = btn
end

local vanillaInitialise = ISEquippedItem.initialise
function ISEquippedItem:initialise()
  vanillaInitialise(self)
  if self.playerNum ~= 0 then return end -- the child goes with player 1
  local ok, err = pcall(addButton, self)
  if not ok then print("[COA] child panel button failed: " .. tostring(err)) end
end
