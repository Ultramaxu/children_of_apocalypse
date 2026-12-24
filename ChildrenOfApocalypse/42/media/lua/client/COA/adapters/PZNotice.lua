-- COA/adapters/PZNotice.lua
-- Tells the player something, in Project Zomboid (the ports of COA/app/Notices).

require "luautils"

COA = COA or {}
COA.Adapters = COA.Adapters or {}

local PZNotice = {}

-- Vanilla's OK dialog, with the game paused: it can come up in the middle of
-- a fight. Closing it sets the game back to normal speed (ISModalDialog:destroy).
function PZNotice.box(text)
  setGameSpeed(0)
  UIManager.setShowPausedMessage(false) -- it would be drawn over the dialog
  luautils.okModal(text, true)
end

-- Text over the player's head, red, that fades.
function PZNotice.hint(text)
  local player = getSpecificPlayer(0)
  if player then HaloTextHelper.addBadText(player, text) end
end

COA.Adapters.PZNotice = PZNotice
return PZNotice
