-- Domain spec: how a bed lies, and how to get in: where to stand, and which way to
-- turn. The distances are the game's own (ISWorldObjectContextMenu.onGetOnBed,
-- ISGetOnBedAction), here for a bed whose head is on the tile 10,20.
local Bed = require "COA/domain/Bed"
local describe, it, eq = T.describe, T.it, T.eq

local function round(v) return math.floor(v * 100 + 0.5) / 100 end

describe("bed: where its head is", function()
  it("at the far end from where it faces, whatever half he was sent to", function()
    local function head(facing, col, row) return { Bed.toHead(facing, { col = col, row = row, cols = 2, rows = 2 }) } end
    eq({ head("S", 0, 0), head("S", 0, 1) }, { { 0, 0 }, { 0, -1 } })
    eq({ head("N", 1, 1), head("N", 1, 0) }, { { 0, 0 }, { 0, 1 } })
    eq({ head("E", 0, 1), head("E", 1, 1) }, { { 0, 0 }, { -1, 0 } })
    eq({ head("W", 1, 0), head("W", 0, 0) }, { { 0, 0 }, { 1, 0 } })
  end)

  it("a direction it does not know: nil", function()
    eq(Bed.toHead(nil, { col = 0, row = 0, cols = 1, rows = 2 }), nil)
  end)
end)

describe("bed: where to stand to get in", function()
  it("by the head and the foot on either side, and at its foot", function()
    local want = {
      S = { { 9.7, 20.5 }, { 11.3, 20.5 }, { 9.7, 21.5 }, { 11.3, 21.5 }, { 10.5, 22.3 }, foot = { 10, 21 } },
      N = { { 11.3, 20.5 }, { 9.7, 20.5 }, { 11.3, 19.5 }, { 9.7, 19.5 }, { 10.5, 18.7 }, foot = { 10, 19 } },
      W = { { 10.5, 19.7 }, { 10.5, 21.3 }, { 9.5, 19.7 }, { 9.5, 21.3 }, { 8.7, 20.5 }, foot = { 9, 20 } },
      E = { { 10.5, 21.3 }, { 10.5, 19.7 }, { 11.5, 21.3 }, { 11.5, 19.7 }, { 12.3, 20.5 }, foot = { 11, 20 } },
    }
    for facing, spots in pairs(want) do
      local got = { foot = spots.foot }
      for i, s in ipairs(Bed.spots(facing, 10, 20)) do
        got[i] = { round(s.x), round(s.y) }
        eq({ s.bx, s.by }, i <= 2 and { 10, 20 } or spots.foot, facing .. ": the half it is next to")
      end
      eq(got, spots, facing)
    end
  end)
end)

describe("bed: getting in", function()
  -- Standing at spot n: the name of the way in, and where he looks first.
  local function from(facing, n)
    local s = Bed.spots(facing, 10, 20)[n]
    local way, x, y = Bed.wayIn(facing, 10, 20, s.x, s.y)
    return { way, round(x), round(y) }
  end

  it("from his right or left as he will lie, looking across the bed", function()
    eq({ from("S", 1), from("S", 2) }, { { "HeadRight", 12.5, 20.5 }, { "HeadLeft", 8.5, 20.5 } })
    eq({ from("S", 3), from("S", 4) }, { { "FootRight", 12.5, 21.5 }, { "FootLeft", 8.5, 21.5 } })
    for _, facing in ipairs({ "N", "W", "E" }) do
      eq({ from(facing, 1)[1], from(facing, 2)[1], from(facing, 3)[1], from(facing, 4)[1] },
         { "HeadRight", "HeadLeft", "FootRight", "FootLeft" }, facing)
    end
    eq({ from("N", 1), from("W", 1), from("E", 1) }, { { "HeadRight", 8.5, 20.5 }, { "HeadRight", 10.5, 22.5 }, { "HeadRight", 10.5, 18.5 } })
  end)

  it("from its foot, his back to it", function()
    eq({ from("S", 5), from("N", 5), from("W", 5), from("E", 5) },
       { { "Foot", 10.5, 23 }, { "Foot", 10.5, 18 }, { "Foot", 8, 20.5 }, { "Foot", 13, 20.5 } })
  end)

  it("not exactly there: the nearer way", function()
    local function way(x, y) return (Bed.wayIn("S", 10, 20, x, y)) end
    eq({ way(9.7, 21), way(9.7, 21.1), way(9.7, 22), way(9.7, 22.1) }, { "HeadRight", "FootRight", "FootRight", "Foot" })
    eq({ way(10.4, 20.5), way(10.5, 20.5) }, { "HeadRight", "HeadLeft" })
  end)

  it("then his feet go where it faces", function()
    eq({ { Bed.ahead("S", 5, 5) }, { Bed.ahead("N", 5, 5) }, { Bed.ahead("W", 5, 5) }, { Bed.ahead("E", 5, 5) } },
       { { 5, 7 }, { 5, 3 }, { 3, 5 }, { 7, 5 } })
  end)
end)
