-- COA_Main.lua
-- Entry point. For now it only says the mod loaded.

COA = COA or {}
COA.VERSION = "0.0.1"

Events.OnGameStart.Add(function()
  print("[COA] Children of the Apocalypse " .. COA.VERSION .. " loaded")
end)
