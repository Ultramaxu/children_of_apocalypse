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
  it("by the head on either side, and by the foot on his left: the game has no way in for the rest", function()
    local want = {
      S = { { 9.7, 20.5 }, { 11.3, 20.5 }, { 11.3, 21.5 }, foot = { 10, 21 } },
      N = { { 11.3, 20.5 }, { 9.7, 20.5 }, { 9.7, 19.5 }, foot = { 10, 19 } },
      W = { { 10.5, 19.7 }, { 10.5, 21.3 }, { 9.5, 21.3 }, foot = { 9, 20 } },
      E = { { 10.5, 21.3 }, { 10.5, 19.7 }, { 11.5, 19.7 }, foot = { 11, 20 } },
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
    eq({ from("S", 1), from("S", 2), from("S", 3) }, { { "HeadRight", 12.5, 20.5 }, { "HeadLeft", 8.5, 20.5 }, { "FootLeft", 8.5, 21.5 } })
    for _, facing in ipairs({ "N", "W", "E" }) do
      eq({ from(facing, 1)[1], from(facing, 2)[1], from(facing, 3)[1] }, { "HeadRight", "HeadLeft", "FootLeft" }, facing)
    end
    eq({ from("N", 1), from("W", 1), from("E", 1) }, { { "HeadRight", 8.5, 20.5 }, { "HeadRight", 10.5, 22.5 }, { "HeadRight", 10.5, 18.5 } })
  end)

  it("not exactly there: the nearer way", function()
    local function way(x, y) return (Bed.wayIn("S", 10, 20, x, y)) end
    eq({ way(11.3, 21), way(11.3, 21.1), way(9.7, 21.1) }, { "HeadLeft", "FootLeft", "HeadRight" })
    eq({ way(10.4, 20.5), way(10.5, 20.5) }, { "HeadRight", "HeadLeft" })
  end)

  it("then his feet go where it faces", function()
    eq({ { Bed.ahead("S", 5, 5) }, { Bed.ahead("N", 5, 5) }, { Bed.ahead("W", 5, 5) }, { Bed.ahead("E", 5, 5) } },
       { { 5, 7 }, { 5, 3 }, { 3, 5 }, { 7, 5 } })
  end)
end)

describe("bed: he stays on it", function()
  -- A double bed, upstairs, he was sent to the piece at 11,21 of; its head is at 11,20, and he gets in from 12.3,20.5.
  local function bed() return Bed.place(11, 21, 1, { col = 1, row = 1, cols = 2, rows = 2 }, { x = 11, y = 20 }, { { x = 12.3, y = 20.5 } }) end

  it("anywhere on it, and where he got in from: left alone", function()
    local b = bed()
    for _, at in ipairs({ { 12.3, 20.5 }, { 11.9, 21.9 }, { 10, 20 }, { 10.5, 21.5 }, { 11, 20.2 } }) do
      eq({ Bed.keepOn(b, at[1], at[2], 1) }, {}, at[1] .. "," .. at[2])
    end
  end)

  it("off it, through a wall or down a hole: back to where he last was on it", function()
    for _, at in ipairs({ { 9.99, 19.9, 1 }, { 13, 22, 1 }, { 10.3, 20.5, 0.98 } }) do
      local b = bed()
      Bed.keepOn(b, 11.5, 20.5, 1)
      Bed.keepOn(b, 10.4, 20.6, 1)
      eq({ Bed.keepOn(b, at[1], at[2], at[3]) }, { 10.4, 20.6, 1 }, at[1] .. "," .. at[2] .. "," .. at[3])
      eq({ Bed.keepOn(b, 10.3, 20.6, 1) }, {}, "and on from there")
    end
  end)

  it("pushed off as he gets in: back to where he got in from", function()
    local b = bed()
    Bed.keepOn(b, 12.3, 20.5, 1)
    eq({ Bed.keepOn(b, 13.1, 20.5, 1) }, { 12.3, 20.5, 1 })
  end)

  it("off it on one side only: he goes on along its edge", function()
    for _, c in ipairs({ { 9.99, 20.5, 10.4, 20.5 }, { 10.5, 19.9, 10.5, 20.6 }, { 10.5, 22, 10.5, 20.6 }, { 13, 20.5, 10.4, 20.5 } }) do
      local b = bed()
      Bed.keepOn(b, 10.4, 20.6, 1)
      eq({ Bed.keepOn(b, c[1], c[2], 1) }, { c[3], c[4], 1 }, c[1] .. "," .. c[2])
      eq({ Bed.keepOn(b, 0, 0, 1) }, { c[3], c[4], 1 }, "and that is where he last was")
    end
  end)

  it("round the corner, from beside its foot to its head: across first, then up", function()
    local b = Bed.place(10, 20, 1, { col = 0, row = 0, cols = 1, rows = 2 }, { x = 10, y = 20 }, { { x = 11.3, y = 21.5 } })
    Bed.keepOn(b, 11.1, 21.1, 1)
    eq({ Bed.keepOn(b, 11.05, 20.95, 1) }, { 11.05, 21.1, 1 })
    eq({ Bed.keepOn(b, 10.95, 20.95, 1) }, {})
  end)

  it("once in it, beside it or half off it won't do: he lies in the middle of its head half", function()
    for _, at in ipairs({ { 12.3, 20.5, 1 }, { 11.95, 20.5, 1 }, { 11.05, 20.5, 1 }, { 11.5, 20.95, 1 }, { 11.5, 20.05, 1 }, { 11.5, 20.5, 0.9 } }) do
      local b = bed()
      Bed.keepOn(b, 12.3, 20.5, 1)
      eq({ Bed.keepOn(b, at[1], at[2], at[3], true) }, { 11.5, 20.5, 1 }, at[1] .. "," .. at[2] .. "," .. at[3])
    end
    for _, at in ipairs({ { 11.5, 20.5 }, { 11.85, 20.2 }, { 11.875, 20.5 }, { 11.5, 20.125 } }) do
      eq({ Bed.keepOn(bed(), at[1], at[2], 1, true) }, {}, at[1] .. "," .. at[2] .. ": near enough")
    end
  end)

  it("never seen on it: nowhere to put him back", function()
    eq({ Bed.keepOn(bed(), 5, 5, 1) }, {})
  end)
end)
