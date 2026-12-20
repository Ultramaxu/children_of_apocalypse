-- COA_ChatLog.lua
-- The conversation with the child, on the right side of the screen: what the
-- player said (the talk box) and everything he said. Shown from the first
-- line on; closed with its X, reopened from the child panel. Not saved.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISRichTextPanel"

COA = COA or {}

COAChatLogWindow = ISCollapsableWindow:derive("COAChatLogWindow")

local WIDTH, HEIGHT, MAX_LINES = 340, 260, 60
local COLORS = { You = "0.75,0.85,1.0" }  -- the player; the child gets CHILD_COLOR
local CHILD_COLOR = "1.0,0.85,0.4"         -- as his speech bubbles

local lines = {}

-- Rich text tags start with "<": keep what people say from being read as one.
local function plain(text)
  return (tostring(text):gsub("<", "("):gsub(">", ")"))
end

function COAChatLogWindow:createChildren()
  ISCollapsableWindow.createChildren(self)
  local top = self:titleBarHeight()
  local text = ISRichTextPanel:new(0, top, self.width, self.height - top)
  text:initialise()
  text.background = false
  text.clip = true
  text.autosetheight = false
  text.marginLeft, text.marginRight = 8, 8
  text:addScrollBars()
  self:addChild(text)
  self.text = text
end

function COAChatLogWindow:refresh()
  local parts = {}
  for _, l in ipairs(lines) do
    parts[#parts + 1] = "<RGB:" .. (COLORS[l.who] or CHILD_COLOR) .. "> " .. plain(l.who) .. ": <RGB:1,1,1> " .. plain(l.text)
  end
  self.text.text = table.concat(parts, " <LINE> ")
  self.text:paginate()
  self.text:setYScroll(-100000) -- to the newest line
end

function COAChatLogWindow:new()
  local x = getCore():getScreenWidth() - WIDTH - 20
  local y = (getCore():getScreenHeight() - HEIGHT) / 2
  local o = ISCollapsableWindow.new(self, x, y, WIDTH, HEIGHT)
  o.title = "Conversation"
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.6 }
  return o
end

local L = {}
COA.ChatLog = L

local function window()
  local w = COAChatLogWindow.instance
  if not w then
    w = COAChatLogWindow:new()
    w:initialise()
    w:addToUIManager()
    w:setVisible(false) -- shown by the first line, or the child panel's button
    COAChatLogWindow.instance = w
  end
  return w
end

-- A line: who said it, and what. Opens the log the first time.
function L.add(who, text)
  lines[#lines + 1] = { who = who, text = text }
  while #lines > MAX_LINES do table.remove(lines, 1) end
  local w = window()
  if not L.everShown then
    L.everShown = true
    w:setVisible(true)
  end
  w:refresh()
end

function L.toggle()
  local w = window()
  w:setVisible(not w:isVisible())
  if w:isVisible() then w:refresh() end
end
