-- COA/domain/Sight.lua
-- What he sees of the player (COA/domain/Senses, COA/domain/Wakeups). Pure Lua.
--   w.player.seen    a clear line between them
--   w.player.wounds  { { part = "Left Hand", bleeding, bitten, bandaged,
--                        covered }, ... }  -- covered: by whole clothes

require "COA/domain/Geo"
local Geo = COA.Domain.Geo

local Sight = {}

-- Close enough, on his floor, with nothing in between.
function Sight.seesPlayer(w, cfg)
  local p, ch = w.player, w.child
  return p.seen and math.floor(p.z) == math.floor(ch.z) and Geo.dist(p.x, p.y, ch.x, ch.y) <= cfg.noticeTiles
end

-- Can this wound be seen on the player?
function Sight.shows(wound)
  return not wound.bandaged and not wound.covered
end

COA.Domain.Sight = Sight
return Sight
