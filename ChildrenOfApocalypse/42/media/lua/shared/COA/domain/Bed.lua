-- COA/domain/Bed.lua
-- How a bed lies, and how to get into it: where to stand, which way to turn. The game
-- has this too (ISWorldObjectContextMenu.onGetOnBed, ISGetOnBedAction), but never uses
-- it, and goes by the side one sits on: wrong for most beds, and an error for some.
-- The distances and the names of the ways in are the game's. Of its five we use three:
-- "Foot" has no animation, and "FootRight" leaves him lying half a bed too low.
-- While he gets in, lies and gets out, the game lets him through walls, wherever the
-- animation takes him: keepOn holds him on the bed. Pure Lua.
--   facing: "N" | "S" | "W" | "E", where the feet go (the tile's own Facing)
--   hx, hy: the tile with the head of the bed

COA = COA or {}
COA.Domain = COA.Domain or {}

local Bed = {}

local AHEAD = { N = { 0, -1 }, S = { 0, 1 }, W = { -1, 0 }, E = { 1, 0 } }
local BESIDE = 0.8  -- from the middle of a half of it, to stand beside it
local OFF = 0.375   -- lying further than this from the middle, he is half off it
local LOOK = 2      -- how far off what he looks at is

-- half: { col, row, cols, rows }, which piece of the bed a tile has. Returns dx, dy
-- from there to the tile with the head; nil if it faces nowhere.
function Bed.toHead(facing, half)
  local f = AHEAD[facing]
  if not f then return nil end
  local col = f[1] < 0 and half.cols - 1 or f[1] > 0 and 0 or half.col
  local row = f[2] < 0 and half.rows - 1 or f[2] > 0 and 0 or half.row
  return col - half.col, row - half.row
end

-- The point so far towards the feet, and to the right of him who lies in it.
local function point(facing, hx, hy, ahead, right)
  local fx, fy = AHEAD[facing][1], AHEAD[facing][2]
  return hx + 0.5 + fx * ahead - fy * right, hy + 0.5 + fy * ahead + fx * right
end

-- Where one could stand to get in: { { x, y, bx, by }, ... }; bx, by: the bed's tile it is next to.
function Bed.spots(facing, hx, hy)
  local out, f = {}, AHEAD[facing]
  for i, at in ipairs({ { 0, BESIDE }, { 0, -BESIDE }, { 1, -BESIDE } }) do
    local x, y = point(facing, hx, hy, at[1], at[2])
    out[i] = { x = x, y = y, bx = hx + at[1] * f[1], by = hy + at[1] * f[2] }
  end
  return out
end

-- Standing at x, y: the game's name for that way in, and the point to look at first.
function Bed.wayIn(facing, hx, hy, x, y)
  local f = AHEAD[facing]
  local dx, dy = x - hx - 0.5, y - hy - 0.5
  local ahead, right = dx * f[1] + dy * f[2], dy * f[1] - dx * f[2]
  if right > 0 then return "HeadRight", point(facing, hx, hy, 0, -LOOK) end
  if ahead > 0.5 then return "FootLeft", point(facing, hx, hy, 1, LOOK) end
  return "HeadLeft", point(facing, hx, hy, 0, LOOK)
end

-- Once in: the point his feet go to, from x, y.
function Bed.ahead(facing, x, y) return x + AHEAD[facing][1] * LOOK, y + AHEAD[facing][2] * LOOK end

local function tile(x, y) return math.floor(x) .. "," .. math.floor(y) end

-- The bed he is getting into, for keepOn. x, y, z: one of its tiles, and half, which
-- piece of it is there (toHead); head: { x, y }, the tile with its head; spots: where he
-- may get in from.
function Bed.place(x, y, z, half, head, spots)
  local on = {}
  for col = 0, half.cols - 1 do
    for row = 0, half.rows - 1 do on[tile(x + col - half.col, y + row - half.row)] = true end
  end
  for _, s in ipairs(spots) do on[tile(s.x, s.y)] = true end
  return { on = on, z = z, lie = { head.x + 0.5, head.y + 0.5 }, last = nil }
end

-- He is at x, y, z. Still on the bed (or where he got in from): nothing. Else x, y, z to
-- put him back at: along its edge if he can go on there, or where he last was on it.
-- lying: he is in it, no longer getting in or out, so he belongs in the middle of its
-- head half.
function Bed.keepOn(bed, x, y, z, lying)
  if lying then
    local lx, ly = bed.lie[1], bed.lie[2]
    if math.abs(x - lx) > OFF or math.abs(y - ly) > OFF or z < bed.z then return lx, ly, bed.z end
    return
  end
  if bed.on[tile(x, y)] and z >= bed.z then
    bed.last = { x, y }
    return
  end
  local last = bed.last
  if not last then return end
  if z >= bed.z then
    if bed.on[tile(x, last[2])] then
      last[1] = x
    elseif bed.on[tile(last[1], y)] then
      last[2] = y
    end
  end
  return last[1], last[2], bed.z
end

COA.Domain.Bed = Bed
return Bed
