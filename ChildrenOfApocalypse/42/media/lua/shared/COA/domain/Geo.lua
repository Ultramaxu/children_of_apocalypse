-- COA/domain/Geo.lua
-- Small pure helpers on snapshot positions (tiles, distances, window sides).

COA = COA or {}
COA.Domain = COA.Domain or {}

local Geo = {}

function Geo.copy(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

function Geo.tileOf(p)
  return { x = math.floor(p.x), y = math.floor(p.y), z = math.floor(p.z) }
end

function Geo.sameTile(a, b)
  return a ~= nil and b ~= nil and a.x == b.x and a.y == b.y and a.z == b.z
end

function Geo.dist(ax, ay, bx, by)
  local dx, dy = ax - bx, ay - by
  return math.sqrt(dx * dx + dy * dy)
end

-- The nearest zombie on the child's floor, and its distance; nil when none.
function Geo.nearestZombie(w)
  local best, bestD
  for _, z in ipairs(w.zombies or {}) do
    if math.floor(z.z) == math.floor(w.child.z) then
      local d = Geo.dist(z.x, z.y, w.child.x, w.child.y)
      if not bestD or d < bestD then best, bestD = z, d end
    end
  end
  return best, bestD
end

-- Which side of a window a point is on (see the lastWindow snapshot field).
function Geo.sideOf(win, p)
  if win.north then return p.y < win.y and "north" or "south" end
  return p.x < win.x and "west" or "east"
end

-- One climb of the player through a window (the same window used again later
-- is another climb).
function Geo.windowKey(win)
  return win.x .. "," .. win.y .. "," .. win.z .. "@" .. tostring(win.at)
end

COA.Domain.Geo = Geo
return Geo
