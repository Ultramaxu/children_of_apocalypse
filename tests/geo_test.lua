-- Spec: plain geometry (COA/domain/Geo.lua).
local Geo = require "COA/domain/Geo"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

describe("geo: which side of a window a point is on", function()
  it("a window on a north edge: north above it, south from its row on", function()
    local win = { x = 10, y = 20, north = true }
    eq(Geo.sideOf(win, { x = 10.5, y = 19.5 }), "north")
    eq(Geo.sideOf(win, { x = 10.5, y = 20 }), "south", "on the edge: its own tile's side")
    eq(Geo.sideOf(win, { x = 10.5, y = 20.5 }), "south")
  end)

  it("a window on a west edge: west of it, east from its column on", function()
    local win = { x = 10, y = 20, north = false }
    eq(Geo.sideOf(win, { x = 9.5, y = 20.5 }), "west")
    eq(Geo.sideOf(win, { x = 10, y = 20.5 }), "east", "on the edge: its own tile's side")
    eq(Geo.sideOf(win, { x = 10.5, y = 20.5 }), "east")
  end)
end)
