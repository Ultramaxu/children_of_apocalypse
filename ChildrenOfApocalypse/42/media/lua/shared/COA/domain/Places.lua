-- COA/domain/Places.lua
-- Places in the world. Pure Lua: data comes from the adapters.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Places = {}

local CELL = 300 -- tiles per cell (old-style spawn points)

local function pointXY(p)
  if p.worldX then return p.worldX * CELL + (p.posX or 0), p.worldY * CELL + (p.posY or 0) end
  return p.posX, p.posY
end

-- The town a position is in: the spawn region (as SpawnRegionMgr gives them:
-- { name, points = { profession = { point, ... } } }) with the nearest spawn
-- point. "Muldraugh, KY" -> "Muldraugh". nil without regions.
function Places.nearestTown(regions, x, y)
  local best, bestD
  for _, region in ipairs(regions or {}) do
    for _, list in pairs(region.points or {}) do
      for _, p in ipairs(list) do
        local px, py = pointXY(p)
        if px and py then
          local d = (px - x) ^ 2 + (py - y) ^ 2
          if not bestD or d < bestD then best, bestD = region.name, d end
        end
      end
    end
  end
  if not best then return nil end
  return (tostring(best):gsub(",.*$", ""))
end

COA.Domain.Places = Places
return Places
