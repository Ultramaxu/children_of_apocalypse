-- COA/domain/Asleep.lua
-- The world as a sleeping child takes it in: with his eyes shut, and deaf to
-- what is on TV. He still hears zombies close by (Reflexes: perceivesZombie), and
-- what wakes him is in COA/domain/Wakeups. Pure Lua.

require "COA/domain/Geo"
local Geo = COA.Domain.Geo

local Asleep = {}

-- Changes the snapshot: he sees nothing, and hears no broadcast.
function Asleep.shut(w)
  w.player.seen = false
  w.heard = nil
  local unseen = {}
  for i, z in ipairs(w.zombies or {}) do -- copies: the game's side may keep its own
    unseen[i] = Geo.copy(z)
    unseen[i].seen = false
  end
  w.zombies = unseen
end

COA.Domain.Asleep = Asleep
return Asleep
