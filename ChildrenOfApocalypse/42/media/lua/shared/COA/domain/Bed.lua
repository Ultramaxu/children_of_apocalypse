-- COA/domain/Bed.lua
-- How a bed lies, and how to get into it: where to stand, which way to turn. The game
-- has this too (ISWorldObjectContextMenu.onGetOnBed, ISGetOnBedAction), but never uses
-- it, and goes by the side one sits on: wrong for most beds, and an error for some.
-- The distances and the names of the ways in are the game's. Pure Lua.
--   facing: "N" | "S" | "W" | "E", where the feet go (the tile's own Facing)
--   hx, hy: the tile with the head of the bed

COA = COA or {}
COA.Domain = COA.Domain or {}

local Bed = {}

local AHEAD = { N = { 0, -1 }, S = { 0, 1 }, W = { -1, 0 }, E = { 1, 0 } }
local BESIDE = 0.8  -- from the middle of a half of it, to stand beside it...
local BEYOND = 1.8  -- ...and from the head, to stand at its foot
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
  for i, at in ipairs({ { 0, BESIDE }, { 0, -BESIDE }, { 1, BESIDE }, { 1, -BESIDE }, { BEYOND, 0 } }) do
    local x, y = point(facing, hx, hy, at[1], at[2])
    local foot = i > 2 and 1 or 0
    out[i] = { x = x, y = y, bx = hx + foot * f[1], by = hy + foot * f[2] }
  end
  return out
end

-- Standing at x, y: the game's name for that way in, and the point to look at first.
function Bed.wayIn(facing, hx, hy, x, y)
  local f = AHEAD[facing]
  local dx, dy = x - hx - 0.5, y - hy - 0.5
  local ahead, right = dx * f[1] + dy * f[2], dy * f[1] - dx * f[2]
  if ahead > 1.5 then return "Foot", point(facing, hx, hy, 2.5, 0) end
  local half = ahead > 0.5 and 1 or 0
  local onRight = right > 0
  return (half == 1 and "Foot" or "Head") .. (onRight and "Right" or "Left"), point(facing, hx, hy, half, onRight and -LOOK or LOOK)
end

-- Once in: the point his feet go to, from x, y.
function Bed.ahead(facing, x, y) return x + AHEAD[facing][1] * LOOK, y + AHEAD[facing][2] * LOOK end

COA.Domain.Bed = Bed
return Bed
