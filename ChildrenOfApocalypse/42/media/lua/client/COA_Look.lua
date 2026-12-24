-- COA_Look.lua
-- "Look at this" (the child panel): the next click in the world picks what
-- the child should look at. The Java half takes a picture of the screen
-- around it (LookCapture: SIZE x SIZE pixels, the world without the UI),
-- and COA.Child.lookAt tells the mind (look_at). Right-click or Esc: never
-- mind. The panel steps aside while you pick, and comes back after.
--
-- TO VERIFY in Build 42: that OnMouseDown's x, y are the framebuffer's
-- pixels (LookCapture reads those), and screenToIsoX / screenToIsoY.

COA = COA or {}

local L = { picking = false, SIZE = 800, HINT = "Click what he should look at (right-click: never mind)" }
COA.Look = L

local function panelShown() return COAChildPanel ~= nil and COAChildPanel.isShown() end

function L.start()
  if not COA.Child.body:npc() then return end
  L.picking = true
  L.panelWasShown = panelShown()
  if L.panelWasShown then COAChildPanel.toggle() end
end

local function stop()
  L.picking = false
  -- Back after the next frame, which the picture is taken from.
  L.panelBackIn = L.panelWasShown and 2 or nil
  L.panelWasShown = nil
end

Events.OnMouseDown.Add(function(x, y)
  if not L.picking then return end
  stop()
  local p = getSpecificPlayer(0)
  if not p then return end
  local z = math.floor(p:getZ())
  local wx, wy = screenToIsoX(0, x, y, z), screenToIsoY(0, x, y, z)
  local image = coaLookCapture and coaLookCapture(x, y, L.SIZE) or nil
  COA.Child.lookAt(wx, wy, z, image)
end)

Events.OnRightMouseDown.Add(function()
  if L.picking then stop() end
end)

Events.OnKeyPressed.Add(function(key)
  if L.picking and key == Keyboard.KEY_ESCAPE then stop() end
end)

Events.OnTick.Add(function()
  if not L.panelBackIn then return end
  L.panelBackIn = L.panelBackIn - 1
  if L.panelBackIn > 0 then return end
  L.panelBackIn = nil
  if not panelShown() then COAChildPanel.toggle() end
end)

Events.OnPostUIDraw.Add(function()
  if not L.picking then return end
  getTextManager():DrawString(UIFont.Medium, getMouseX() + 24, getMouseY() + 8, L.HINT, 1, 1, 1, 1)
end)
