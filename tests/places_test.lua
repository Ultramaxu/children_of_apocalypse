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

-- What the mind can pick from -------------------------------------------------------

describe("places: the known places, for the mind to pick from", function()
  local function building(id, x, y, rooms)
    return { id = id, x = x, y = y, z = 0, bounds = { x1 = x - 5, y1 = y - 5, x2 = x + 5, y2 = y + 5 }, rooms = rooms }
  end

  it("lists where you are, recent buildings, and map notes, with distance and direction", function()
    local known = Places.known({
      here = building(7, 100, 100, { "kitchen", "bedroom" }),
      recent = { building(7, 100, 100, { "kitchen" }), building(8, 100, 40, { "grocery", "storage" }) },
      notes = { { text = "gated houses", x = 150, y = 100 } },
    }, 100, 100, 0)
    eq(known[1], { id = "here", what = "the building you are in", rooms = "kitchen, bedroom",
                   x = 100, y = 100, z = 0, distance = 0 })
    eq(known[2].id, "building:8", "the one you are in is not listed twice")
    eq({ known[2].what, known[2].rooms, known[2].distance, known[2].direction },
       { "a building you were in", "grocery, storage", 60, "north" })
    eq({ known[3].id, known[3].what, known[3].direction }, { "note:1", 'your map note "gated houses"', "east" })
  end)

  it("outside, here is where you stand", function()
    local known = Places.known({ recent = {}, notes = {} }, 10.7, 20.2, 0)
    eq(known[1], { id = "here", what = "where you are (outside)", x = 10, y = 20, z = 0, distance = 0 })
  end)

  it("lists the nearest notes only", function()
    local notes = {}
    for i = 1, 30 do notes[i] = { text = "n" .. i, x = i * 100, y = 0 } end
    local known = Places.known({ recent = {}, notes = notes }, 0, 0, 0, { maxNotes = 3 })
    eq(#known, 4)
    eq(known[4].what, 'your map note "n3"')
  end)

  it("directions: y grows to the south", function()
    eq(Places.direction(0, 0, 0, 10), "south")
    eq(Places.direction(0, 0, 10, -10), "north-east")
    eq(Places.direction(0, 0, -10, 0), "west")
  end)
end)

describe("places: edges", function()
  it("old-style points: cell times 300, plus the position in the cell (0 without)", function()
    local regions = {
      { name = "Old, KY", points = { all = { { worldX = 21, worldY = 18, posX = 100, posY = 50 } } } },
      { name = "Near, KY", points = { all = { { posX = 6410, posY = 5460 } } } },
    }
    eq(Places.nearestTown(regions, 21 * 300 + 100, 18 * 300 + 50), "Old")
    local bare = {
      { name = "Bare, KY", points = { all = { { worldX = 21, worldY = 18 } } } },
      { name = "Next, KY", points = { all = { { posX = 6300.8, posY = 5400 } } } }, -- 0.8 away: nearer than 1
    }
    eq(Places.nearestTown(bare, 6300, 5400), "Bare")
  end)

  it("skips a point without a position", function()
    local regions = { { name = "Half, KY", points = { all = { { posX = 5 } } } },
                      { name = "Whole, KY", points = { all = { { posX = 900, posY = 900 } } } } }
    eq(Places.nearestTown(regions, 0, 0), "Whole")
  end)

  it("no home: not at home", function()
    eq(Places.atHome(Places.empty(), 0, 0), false)
  end)

  it("home's bounds take in their edge tiles whole, and no more", function()
    local p = Places.withHome(Places.empty(), HOME) -- bounds 95..110, 195..210
    truthy(Places.atHome(p, 95, 200), "x1")
    truthy(Places.atHome(p, 111, 200), "the far side of tile x2")
    falsy(Places.atHome(p, 111.01, 200))
    falsy(Places.atHome(p, 94.99, 200))
    truthy(Places.atHome(p, 100, 195), "y1")
    truthy(Places.atHome(p, 100, 211), "the far side of tile y2")
    falsy(Places.atHome(p, 100, 211.01))
    falsy(Places.atHome(p, 100, 194.99))
  end)

  it("a home without bounds reaches HOME_RADIUS from the middle of its tile, every way", function()
    local p = Places.withHome(Places.empty(), { name = "camp", x = 10, y = 10, z = 0 })
    local r = Places.HOME_RADIUS
    truthy(Places.atHome(p, 10.5 + r, 10.5), "east")
    truthy(Places.atHome(p, 10.5 - r, 10.5), "west")
    truthy(Places.atHome(p, 10.5, 10.5 + r), "south")
    truthy(Places.atHome(p, 10.5, 10.5 - r), "north")
    falsy(Places.atHome(p, 10.5 + r + 0.01, 10.5))
    eq(Places.homeDistance(p, 30.5, 10.5), 20, "from the middle of its tile")
    eq(Places.homeDistance(p, 10.5, 30.5), 20)
  end)

  it("forgetting one area keeps the others, in order", function()
    local p = Places.empty()
    for _, n in ipairs({ "a", "b", "c" }) do p = Places.withAvoid(p, { name = n, x = 0, y = 0, z = 0, radius = 5 }) end
    p = Places.withoutAvoid(p, "b")
    eq({ p.avoid[1].name, p.avoid[2].name, #p.avoid }, { "a", "c", 2 })
  end)

  it("the area at a point: within its radius of the middle of its tile, plus slack", function()
    local p = Places.withAvoid(Places.empty(), MALL) -- (300, 300), radius 20
    eq(Places.avoidAt(p, 320.5, 300.5).name, "the mall", "east edge")
    eq(Places.avoidAt(p, 280.5, 300.5).name, "the mall", "west edge")
    eq(Places.avoidAt(p, 300.5, 280.5).name, "the mall", "north edge")
    eq(Places.avoidAt(p, 300.5, 320.5).name, "the mall", "south edge")
    eq(Places.avoidAt(p, 320.6, 300.5), nil)
    eq(Places.avoidAt(p, 325.5, 300.5, 5).name, "the mall", "with slack")
    eq(Places.avoidAt(p, 325.6, 300.5, 5), nil)
  end)

  it("crossing: in at exactly the radius, out only past radius plus slack", function()
    local p = Places.withAvoid(Places.empty(), MALL)
    local entered, inside = Places.crossings({}, p, 320.5, 300.5)
    eq(#entered, 1, "at the edge")
    eq(inside, { ["the mall"] = true })
    entered, inside = Places.crossings(inside, p, 300.5, 300.5 - 20 - Places.LEAVE_SLACK)
    eq(inside, { ["the mall"] = true }, "at radius plus slack: still in")
    _, inside = Places.crossings(inside, p, 300.5, 300.5 - 20 - Places.LEAVE_SLACK - 0.01)
    eq(inside, {}, "out")
    entered = Places.crossings({}, p, 280.5, 300.5)
    eq(#entered, 1, "the west edge too")
  end)

  it("directions: pure ones up to the 22.5 degree line, both ways", function()
    eq(Places.direction(0, 0, 0, 0), nil, "no direction to where you are")
    eq(Places.direction(0, 0, 1, 0), "east")
    eq(Places.direction(0, 0, 0, 1), "south")
    eq(Places.direction(0, 0, 100, 100 * 0.4142), "east", "on the line")
    eq(Places.direction(0, 0, 100 * 0.4142, 100), "south", "on the line")
    eq(Places.direction(0, 0, 1, 0.5), "south-east")
    eq(Places.direction(0, 0, 0.5, 1), "south-east")
  end)

  it("rooms: one is listed, none is nothing", function()
    local known = Places.known({ here = { id = 1, rooms = { "kitchen" } }, recent = { { id = 2, x = 50, y = 0, z = 0, rooms = {} } } },
                               0, 0, 0)
    eq(known[1].rooms, "kitchen")
    eq(known[2].rooms, nil)
  end)

  it("15 notes at most by default, each on the ground floor, with a direction only when away", function()
    local notes = { { text = "here", x = 0.3, y = 0 }, { text = "next door", x = 1, y = 0 } }
    for i = 3, 20 do notes[i] = { text = "n" .. i, x = i * 10, y = 0 } end
    local known = Places.known({ recent = {}, notes = notes }, 0, 0, 3)
    eq(#known, 1 + 15)
    eq({ known[2].distance, known[2].direction, known[2].z }, { 0, nil, 0 }, "a note where you stand")
    eq({ known[3].distance, known[3].direction }, { 1, "east" })
    local close = Places.known({ recent = {}, notes = { { text = "x", x = 0, y = 0 } } }, 0.3, 0, 0)
    eq({ close[2].distance, close[2].direction }, { 0, nil }, "under half a tile away: no direction")
  end)
end)
