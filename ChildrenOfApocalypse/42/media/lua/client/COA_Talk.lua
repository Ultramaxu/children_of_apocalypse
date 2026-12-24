-- COA_Talk.lua
-- Talking to the child: a small box at the bottom of the screen, opened with
-- the chat key (T by default; single player has no chat of its own). Enter
-- sends, Esc closes. What the player says shows over the player; it goes to
-- the mind as a player_said event (docs/protocol.md) and the child shows
-- "..." while it thinks. With no mind online he answers with a line of his
-- own (the template's "unheard" moment).

require "ISUI/ISPanel"
require "ISUI/ISTextEntryBox"

COA = COA or {}

COATalkBox = ISPanel:derive("COATalkBox")

local WIDTH, HEIGHT, PAD = 520, 34, 6

function COATalkBox:createChildren()
  ISPanel.createChildren(self)
  local entry = ISTextEntryBox:new("", PAD, PAD, self.width - PAD * 2, self.height - PAD * 2)
  entry:initialise()
  entry:instantiate()
  entry.onCommandEntered = function(box) COATalkBox.send(box:getText()) end
  entry.onOtherKey = function(_, key)
    if key == Keyboard.KEY_ESCAPE then COATalkBox.close() end
  end
  self:addChild(entry)
  self.entry = entry
end

function COATalkBox:new()
  local x = (getCore():getScreenWidth() - WIDTH) / 2
  local y = getCore():getScreenHeight() - HEIGHT - 120
  local o = ISPanel.new(self, x, y, WIDTH, HEIGHT)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.7 }
  return o
end

function COATalkBox.isOpen()
  return COATalkBox.instance ~= nil and COATalkBox.instance:isVisible()
end

function COATalkBox.open()
  local box = COATalkBox.instance
  if not box then
    box = COATalkBox:new()
    box:initialise()
    box:addToUIManager()
    COATalkBox.instance = box
  end
  box:setVisible(true)
  box:bringToTop()
  box.entry:setText("")
  box.entry:focus()
  box.entry:ignoreFirstInput() -- the key that opened it is not typed
end

-- Like vanilla's chat: right after the box closes, Lua key events are held
-- off for a few ticks, so the Enter or Esc that closed it does not reach the
-- game (Esc would open the menu). They MUST be switched back on: doKeyPress
-- (false) stops every Lua hotkey, the talk key included.
local KEYS_OFF_TICKS = 20
local keysOffFor = 0

local function holdKeysBriefly()
  doKeyPress(false)
  keysOffFor = KEYS_OFF_TICKS
end

Events.OnTick.Add(function()
  if keysOffFor > 0 then
    keysOffFor = keysOffFor - 1
    if keysOffFor == 0 then doKeyPress(true) end
  end
end)

function COATalkBox.close()
  local box = COATalkBox.instance
  if not box or not box:isVisible() then return end
  box.entry:unfocus()
  box.entry:setText("")
  box:setVisible(false)
  holdKeysBriefly()
end

function COATalkBox.send(text)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  COATalkBox.close()
  if text == "" then return end
  getSpecificPlayer(0):Say(text)
  if COA.ChatLog then COA.ChatLog.add("You", text) end
  local status = COA.Child.status()
  if not status.present then return end
  COA.Child.playerTalked()
  if COA.Bridge and COA.Bridge.mindOnline() then
    COA.Bridge.emit("player_said", { text = text, state = status })
    COA.Child.say("...")
  else
    COA.Child.sayLine("unheard")
  end
end

Events.OnKeyPressed.Add(function(key)
  if COATalkBox.isOpen() then return end
  if getCore():isKey(KeybindId.TOGGLE_CHAT, key) then COATalkBox.open() end
end)
