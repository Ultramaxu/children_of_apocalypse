-- COA_Main.lua
-- Entry point. For now it says the mod loaded and checks the Java half.

COA = COA or {}
COA.VERSION = "0.0.1"

Events.OnGameStart.Add(function()
  print("[COA] Children of the Apocalypse " .. COA.VERSION .. " loaded")
  if coaJavaPing then
    print("[COA] Java: " .. tostring(coaJavaPing()))
  else
    print("[COA] Java half not loaded (is ZombieBuddy installed and enabled?)")
  end
end)
