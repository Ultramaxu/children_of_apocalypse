-- Spec: places (COA/domain/Places.lua): which town a position is in, from the
-- game's own spawn regions (their spawn points).
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Regions as SpawnRegionMgr gives them: { name, points = { profession = { {posX, posY}, ... } } }
local REGIONS = {
  { name = "Muldraugh, KY", points = { all = { { posX = 10700, posY = 9800 }, { posX = 10900, posY = 10100 } } } },
  { name = "Riverside, KY", points = { all = { { posX = 6400, posY = 5400 } } } },
  { name = "Rosewood, KY", points = { police = { { posX = 8100, posY = 11700 } }, unemployed = { { posX = 8000, posY = 11600 } } } },
}

describe("places: the town a position is in", function()
  it("is the region with the nearest spawn point, without the state", function()
    eq(Places.nearestTown(REGIONS, 10800, 10000), "Muldraugh", "Muldraugh")
    eq(Places.nearestTown(REGIONS, 8040, 11560), "Rosewood", "Rosewood (any profession's points)")
  end)

  it("reads old-style points too: cell (worldX, worldY) plus position in the cell", function()
    local old = { { name = "Oldtown, KY", points = { all = { { worldX = 21, worldY = 18, posX = 100, posY = 50 } } } } }
    eq(Places.nearestTown(old, 21 * 300 + 100, 18 * 300 + 50), "Oldtown")
  end)

  it("knows no town without regions", function()
    eq(Places.nearestTown({}, 10800, 10000), nil)
  end)
end)
