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

-- Home and areas to avoid ---------------------------------------------------------

local HOME = { name = "the yellow house", x = 100, y = 200, z = 0, bounds = { x1 = 95, y1 = 195, x2 = 110, y2 = 210 } }
local MALL = { name = "the mall", x = 300, y = 300, z = 0, radius = 20 }

describe("places: home", function()
  it("he is at home inside the building's bounds, on any floor", function()
    local p = Places.withHome(Places.empty(), HOME)
    truthy(Places.atHome(p, 96.5, 209.5), "a corner")
    falsy(Places.atHome(p, 111.5, 200.5), "just outside")
  end)

  it("a home without bounds is the few tiles around its spot", function()
    local p = Places.withHome(Places.empty(), { name = "camp", x = 10, y = 10, z = 0 })
    truthy(Places.atHome(p, 14.5, 10.5))
    falsy(Places.atHome(p, 30.5, 10.5))
  end)

  it("knows how far home is (0 at home), and nothing without one", function()
    local p = Places.withHome(Places.empty(), HOME)
    eq(Places.homeDistance(p, 100.5, 200.5), 0)
    eq(math.floor(Places.homeDistance(p, 130.5, 200.5)), 30)
    eq(Places.homeDistance(Places.empty(), 1, 1), nil)
  end)

  it("a new home replaces the old one", function()
    local p = Places.withHome(Places.withHome(Places.empty(), HOME), { name = "camp", x = 1, y = 1, z = 0 })
    eq(p.home.name, "camp")
  end)
end)

describe("places: areas to avoid", function()
  it("an area is the tiles within its radius", function()
    local p = Places.withAvoid(Places.empty(), MALL)
    eq(Places.avoidAt(p, 310.5, 300.5).name, "the mall")
    eq(Places.avoidAt(p, 330.5, 300.5), nil)
  end)

  it("the same name again replaces it (any case)", function()
    local p = Places.withAvoid(Places.withAvoid(Places.empty(), MALL), { name = "The Mall", x = 0, y = 0, z = 0, radius = 5 })
    eq(#p.avoid, 1)
    eq(p.avoid[1].x, 0)
  end)

  it("can be forgotten by name", function()
    local p, removed = Places.withoutAvoid(Places.withAvoid(Places.empty(), MALL), "THE MALL")
    truthy(removed)
    eq(#p.avoid, 0)
    local _, again = Places.withoutAvoid(p, "the mall")
    falsy(again)
  end)

  it("keeps at most 20, dropping the oldest", function()
    local p = Places.empty()
    for i = 1, 21 do p = Places.withAvoid(p, { name = "a" .. i, x = i, y = 0, z = 0, radius = 1 }) end
    eq(#p.avoid, 20)
    eq(p.avoid[1].name, "a2")
  end)

  it("changing places never changes the ones given", function()
    local before = Places.empty()
    Places.withAvoid(before, MALL)
    Places.withHome(before, HOME)
    eq(before, { avoid = {} })
  end)
end)

describe("places: crossing into an area to avoid", function()
  it("reports entering once, and again only after really leaving", function()
    local p = Places.withAvoid(Places.empty(), MALL)
    local entered, inside = Places.crossings({}, p, 290.5, 300.5)   -- 10 tiles in
    eq(#entered, 1)
    eq(entered[1].name, "the mall")
    entered, inside = Places.crossings(inside, p, 295.5, 300.5)
    eq(#entered, 0, "still in")
    entered, inside = Places.crossings(inside, p, 278.5, 300.5)     -- 22: just out, within the slack
    eq(#entered, 0)
    entered, inside = Places.crossings(inside, p, 270.5, 300.5, 5)  -- 30: out
    entered, inside = Places.crossings(inside, p, 290.5, 300.5)
    eq(#entered, 1, "back in")
  end)

  it("an area forgotten while inside is left", function()
    local p = Places.withAvoid(Places.empty(), MALL)
    local _, inside = Places.crossings({}, p, 300.5, 300.5)
    local _, after = Places.crossings(inside, Places.empty(), 300.5, 300.5)
    eq(after, {})
  end)
end)
