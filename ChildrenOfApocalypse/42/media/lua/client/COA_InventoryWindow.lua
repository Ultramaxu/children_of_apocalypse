-- COA_InventoryWindow.lua
-- The child's inventory, a window: on the left what the child wears, by slot;
-- on the right what the child carries, food and drink first. Below, the load.
--   Drag your things onto the left to put them on the child, onto the right
--   to give them. Double-click a row for the usual thing (take, wear, take
--   off), right-click for all of them (COA/domain/Belongings.actions).
-- Opened from the child panel, or by right-clicking next to the child.
-- Shows COA.Child.inventory, acts through COA.Belongings.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISContextMenu"
require "ISUI/ISToolTipInv"
require "ISUI/ISMouseDrag"
require "ISUI/ISInventoryPane"
require "ISUI/ISInventoryItem"
require "COA/domain/Belongings"
require "COA_Belongings"

COA = COA or {}

local ACTIONS = { -- what the menu calls them
  takeOff = "Take off", wear = "Put on", take = "Take", takeAll = "Take all", eat = "Eat this now",
  drink = "Drink this now", toBag = "Put in the bag", toPockets = "Move to the pockets",
}

local PAD, GAP, BAR_H = 10, 8, 12
local FONT = UIFont.Small
local FONT_H = getTextManager():getFontHeight(FONT)
local ROW_H = math.max(FONT_H + 8, 26)
local ICON = ROW_H - 6
local LABEL_W = getTextManager():MeasureStringX(FONT, "Hands") + 12 -- the longest slot
local WIDTH, HEIGHT = 560, 380
local REFRESH_MS = 250

-- A list of rows: { header } or { slot, label, item, ids } --------------------

COAThingsList = ISScrollingListBox:derive("COAThingsList")

-- onDrop(items): the player's dragged items were let go on this list.
function COAThingsList:new(x, y, w, h, onDrop)
  local o = ISScrollingListBox.new(self, x, y, w, h)
  o.onDrop = onDrop
  o.drawBorder = true
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.5 }
  return o
end

local function weightText(row)
  local i = row.item
  return string.format("%.1f", (i.worn and i.wornWeight or i.weight) * #row.ids)
end

local function notes(i)
  local out = {}
  if i.bad then out[#out + 1] = COA.Domain.Pantry.BAD[i.bad] end
  if i.broken then out[#out + 1] = "torn" end
  if i.inBag then out[#out + 1] = "in bag" end
  return table.concat(out, ", ")
end

local function shorten(text, width)
  local tm = getTextManager()
  if tm:MeasureStringX(FONT, text) <= width then return text end
  while #text > 1 and tm:MeasureStringX(FONT, text .. "...") > width do text = text:sub(1, -2) end
  return text .. "..."
end

function COAThingsList:doDrawItem(y, entry, alt)
  local row = entry.item
  local textY = y + (ROW_H - FONT_H) / 2
  local right = self:getWidth() - (self:isVScrollBarVisible() and 20 or 8)
  if row.header then
    self:drawRect(0, y, self:getWidth(), ROW_H, 0.35, 0.3, 0.3, 0.3)
    self:drawText(row.header, 8, textY, 1, 1, 1, 0.9, FONT)
    return y + ROW_H
  end
  local x = 8
  if row.label then
    self:drawText(row.label, x, textY, 0.6, 0.6, 0.6, 1, FONT)
    x = x + LABEL_W
  end
  if not row.item then
    self:drawText("-", x, textY, 0.4, 0.4, 0.4, 1, FONT)
    return y + ROW_H
  end
  if self.mouseoverselected == entry.index and self:isMouseOver() then
    self:drawMouseOverHighlight(0, y, self:getWidth(), ROW_H - 1)
  end
  local i = row.item
  if row.gameItem then ISInventoryItem.renderItemIcon(self, row.gameItem, x, y + 3, 1, ICON, ICON) end
  x = x + ICON + 6
  local weight, note = weightText(row), notes(i)
  self:drawTextRight(weight, right, textY, 0.6, 0.6, 0.6, 1, FONT)
  local nameEnd = right - getTextManager():MeasureStringX(FONT, weight) - 10
  if note ~= "" then
    self:drawTextRight(note, nameEnd, textY, 0.75, i.bad and 0.45 or 0.65, 0.35, 1, FONT)
    nameEnd = nameEnd - getTextManager():MeasureStringX(FONT, note) - 10
  end
  local name = #row.ids > 1 and (i.name .. " (" .. #row.ids .. ")") or i.name
  self:drawText(shorten(name, nameEnd - x), x, textY, 0.9, 0.9, 0.9, 1, FONT)
  return y + ROW_H
end

function COAThingsList:rowUnderMouse()
  if self:isMouseOverScrollBar() then return nil end
  local entry = self.items[self:rowAt(self:getMouseX(), self:getMouseY())]
  return entry and entry.item.item and entry.item or nil
end

-- Let go of dragged items here: ours to handle, then end the drag as vanilla
-- does (ISInventoryPage:dropItemsInContainer).
function COAThingsList:onMouseUp(x, y)
  ISScrollingListBox.onMouseUp(self, x, y)
  if not ISMouseDrag.dragging then return end
  local items = ISInventoryPane.getActualItems(ISMouseDrag.dragging)
  if ISMouseDrag.draggingFocus then ISMouseDrag.draggingFocus:onMouseUp(0, 0) end
  ISMouseDrag.draggingFocus = nil
  ISMouseDrag.dragging = nil
  self.onDrop(items)
end

function COAThingsList:onMouseDoubleClick(x, y)
  local row = self:rowUnderMouse()
  if not row then return end
  local usual = COA.Domain.Belongings.actions(row, self.parent.things)[1]
  if usual then COA.Belongings.act(usual, row) end
end

function COAThingsList:onRightMouseUp(x, y)
  local row = self:rowUnderMouse()
  if not row then return end
  local context = ISContextMenu.get(0, getMouseX(), getMouseY())
  local actions = COA.Domain.Belongings.actions(row, self.parent.things)
  for _, action in ipairs(actions) do
    context:addOption(ACTIONS[action], action, COA.Belongings.act, row)
  end
  if #actions == 0 then context:addOption("Put on something else to change it").notAvailable = true end
end

-- The window --------------------------------------------------------------------

COAInventoryWindow = ISCollapsableWindow:derive("COAInventoryWindow")

function COAInventoryWindow:new(x, y)
  local o = ISCollapsableWindow.new(self, x, y, WIDTH, HEIGHT)
  o.resizable = false
  o.nextRefresh = 0
  return o
end

function COAInventoryWindow:createChildren()
  ISCollapsableWindow.createChildren(self)
  local top = self:titleBarHeight() + PAD
  self.footerY = self.height - PAD - FONT_H * 2 - 4
  local h, w = self.footerY - GAP - top, (self.width - PAD * 2 - GAP) / 2
  self.wearing = COAThingsList:new(PAD, top, w, h, function(items) COA.Belongings.wear(items) end)
  self.carrying = COAThingsList:new(PAD + w + GAP, top, w, h, function(items) COA.Belongings.give(items) end)
  for _, list in ipairs({ self.wearing, self.carrying }) do
    list:initialise()
    list:instantiate()
    list:setFont(FONT, (ROW_H - FONT_H) / 2)
    list.itemheight = ROW_H
    self:addChild(list)
  end
end

-- Fill a list, keeping its scroll position.
local function fill(list, rows)
  local scroll = list:getYScroll()
  list:clear()
  list:setScrollHeight(0)
  for _, row in ipairs(rows) do
    if row.item then row.gameItem = COA.Child.inventory:find(row.item.id) end -- for its icon
    list:addItem(row.item and row.item.name or row.header or "", row)
  end
  list:setYScroll(math.min(0, math.max(scroll, list:getHeight() - list:getScrollHeight())))
end

function COAInventoryWindow:refresh()
  self.title = COA.Child.name() .. "'s things"
  self.things = COA.Child.inventory:things()
  local wearing, carrying = {}, {}
  if self.things then
    local s = COA.Domain.Belongings.sections(self.things)
    wearing[1] = { header = "Wearing" }
    for _, row in ipairs(s.wearing) do wearing[#wearing + 1] = row end
    local function section(title, rows, none)
      carrying[#carrying + 1] = { header = #rows > 0 and title or none }
      for _, row in ipairs(rows) do carrying[#carrying + 1] = row end
    end
    section("Food and drink", s.supplies, "No food or drink")
    section("Other things", s.others, "Nothing else")
  end
  fill(self.wearing, wearing)
  fill(self.carrying, carrying)
end

function COAInventoryWindow:prerender()
  local now = getTimestampMs()
  if now >= self.nextRefresh then
    self.nextRefresh = now + REFRESH_MS
    self:refresh()
  end
  ISCollapsableWindow.prerender(self)
end

function COAInventoryWindow:render()
  ISCollapsableWindow.render(self)
  self:showTooltip()
  if self.isCollapsed then return end
  local t, y = self.things, self.footerY
  if not t then
    self:drawText("No child with you.", PAD, y, 1, 1, 1, 1, FONT)
    return
  end
  local text = string.format("Carries %.1f / %.1f", t.load, t.maxLoad)
  local barX = PAD + getTextManager():MeasureStringX(FONT, "Carries 00.0 / 00.0") + 8
  local barW, full = self.width - PAD - barX, math.min(1, t.load / t.maxLoad)
  local over = t.load > t.maxLoad
  self:drawText(text, PAD, y, 1, over and 0.5 or 1, over and 0.4 or 1, 1, FONT)
  self:drawRect(barX, y + 2, barW, BAR_H, 0.6, 0.1, 0.1, 0.1)
  self:drawRect(barX, y + 2, barW * full, BAR_H, 0.9, over and 0.8 or 0.45, over and 0.25 or 0.6, 0.3)
  self:drawRectBorder(barX, y + 2, barW, BAR_H, 0.8, 0.5, 0.5, 0.5)
  self:drawText("Drag things here to dress (left) or give (right). Right-click a thing for more.",
                PAD, y + FONT_H + 4, 0.6, 0.6, 0.6, 1, FONT)
end

-- Vanilla's item tooltip, for the row under the mouse.
function COAInventoryWindow:showTooltip()
  local row
  if not self.isCollapsed and not ISMouseDrag.dragging and self:isMouseOver() then
    for _, list in ipairs({ self.wearing, self.carrying }) do
      if list:isMouseOver() then row = list:rowUnderMouse() end
    end
  end
  local item = row and COA.Child.inventory:find(row.item.id)
  if item then
    if not self.tooltip then
      self.tooltip = ISToolTipInv:new(item)
      self.tooltip:initialise()
      self.tooltip:setOwner(self)
      self.tooltip:setCharacter(getSpecificPlayer(0))
      self.tooltip.followMouse = true
    end
    self.tooltip:setItem(item)
    if not self.tooltip:getIsVisible() or not self.tooltipShown then
      self.tooltip:setVisible(true)
      self.tooltip:addToUIManager()
      self.tooltipShown = true
    end
    self.tooltip:bringToTop()
  elseif self.tooltipShown then
    self:hideTooltip()
  end
end

function COAInventoryWindow:hideTooltip()
  if not self.tooltipShown then return end
  self.tooltip:setVisible(false)
  self.tooltip:removeFromUIManager()
  self.tooltipShown = false
end

function COAInventoryWindow:close()
  self:hideTooltip()
  ISCollapsableWindow.close(self)
end

function COAInventoryWindow.open()
  local w = COAInventoryWindow.instance
  if not w then
    local core = getCore()
    w = COAInventoryWindow:new((core:getScreenWidth() - WIDTH) / 2, (core:getScreenHeight() - HEIGHT) / 2)
    w:initialise()
    w:addToUIManager()
    COAInventoryWindow.instance = w
  end
  w.nextRefresh = 0
  w:setVisible(true)
  w:bringToTop()
end

function COAInventoryWindow.toggle()
  local w = COAInventoryWindow.instance
  if w and w:isVisible() then w:close() else COAInventoryWindow.open() end
end
