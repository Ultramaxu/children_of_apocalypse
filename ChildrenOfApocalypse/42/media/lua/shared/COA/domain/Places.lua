-- COA/domain/Places.lua
-- Places in the world. Pure Lua: data comes from the adapters.
--
-- His places (saved as a ChildPlaces record, PZStore):
--   { home = nil | { name, x, y, z,                 -- the spot he goes to
--                    bounds = nil | { x1, y1, x2, y2 } }, -- the building (any floor)
--     avoid = { { name, x, y, z, radius }, ... } }  -- areas to stay out of
-- The functions that change places return new tables: the old ones stay as
-- they were (they may be saved, or in a snapshot).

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

Places.HOME_RADIUS = 6     -- a home without bounds: tiles around its spot
Places.MAX_AVOID = 20      -- areas to avoid kept (the oldest dropped)
Places.LEAVE_SLACK = 5     -- tiles past the radius before he has left an area

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

local function dist(ax, ay, bx, by)
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

function Places.empty()
  return { avoid = {} }
end

-- Saved or missing places, in shape.
function Places.normalize(p)
  p = copy(p or {})
  p.avoid = p.avoid or {}
  return p
end

function Places.withHome(p, home)
  local n = Places.normalize(p)
  n.home = copy(home)
  return n
end

function Places.atHome(p, x, y)
  local h = p and p.home
  if not h then return false end
  local b = h.bounds
  if b then return x >= b.x1 and x <= b.x2 + 1 and y >= b.y1 and y <= b.y2 + 1 end
  return dist(x, y, h.x + 0.5, h.y + 0.5) <= Places.HOME_RADIUS
end

-- Tiles to home: 0 at home, nil without one.
function Places.homeDistance(p, x, y)
  local h = p and p.home
  if not h then return nil end
  if Places.atHome(p, x, y) then return 0 end
  return dist(x, y, h.x + 0.5, h.y + 0.5)
end

-- Tiles past his home's edge: 0 at home, nil without one.
function Places.pastHome(p, x, y)
  local d = Places.homeDistance(p, x, y)
  local b = p and p.home and p.home.bounds
  if not b then return d end
  return dist(x, y, math.min(math.max(x, b.x1), b.x2 + 1), math.min(math.max(y, b.y1), b.y2 + 1))
end

local function sameName(a, b)
  return string.lower(tostring(a)) == string.lower(tostring(b))
end

function Places.withAvoid(p, area)
  local n = Places.normalize(p)
  local kept = {}
  for _, a in ipairs(n.avoid) do
    if not sameName(a.name, area.name) then kept[#kept + 1] = a end
  end
  kept[#kept + 1] = copy(area)
  while #kept > Places.MAX_AVOID do table.remove(kept, 1) end
  n.avoid = kept
  return n
end

-- Returns the new places, and whether there was such an area.
function Places.withoutAvoid(p, name)
  local n = Places.normalize(p)
  local kept, removed = {}, false
  for _, a in ipairs(n.avoid) do
    if sameName(a.name, name) then removed = true else kept[#kept + 1] = a end
  end
  n.avoid = kept
  return n, removed
end

-- The area to avoid at (x, y), within its radius plus slack; nil if none.
function Places.avoidAt(p, x, y, slack)
  for _, a in ipairs((p and p.avoid) or {}) do
    if dist(x, y, a.x + 0.5, a.y + 0.5) <= a.radius + (slack or 0) then return a end
  end
  return nil
end

-- Has he just come into an area to avoid? inside: the names (lower case) of
-- the areas he was in. Returns the areas entered, and the new inside. He
-- leaves an area only past its radius plus leaveSlack (no back and forth on
-- the edge).
function Places.crossings(inside, p, x, y, leaveSlack)
  leaveSlack = leaveSlack or Places.LEAVE_SLACK
  local entered, now = {}, {}
  for _, a in ipairs((p and p.avoid) or {}) do
    local key = string.lower(tostring(a.name))
    local d = dist(x, y, a.x + 0.5, a.y + 0.5)
    if inside[key] then
      if d <= a.radius + leaveSlack then now[key] = true end
    elseif d <= a.radius then
      now[key] = true
      entered[#entered + 1] = copy(a)
    end
  end
  return entered, now
end

-- Compass direction from (ax, ay) to (bx, by): y grows to the south. No
-- trigonometry (Kahlua's math library is thin): slopes against tan(22.5).
local TAN_22_5 = 0.4142
function Places.direction(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  if dx == 0 and dy == 0 then return nil end
  local ns = dy < 0 and "north" or "south"
  local ew = dx > 0 and "east" or "west"
  if math.abs(dy) <= math.abs(dx) * TAN_22_5 then return ew end
  if math.abs(dx) <= math.abs(dy) * TAN_22_5 then return ns end
  return ns .. "-" .. ew
end

local function roomList(rooms)
  if not rooms or #rooms == 0 then return nil end
  return table.concat(rooms, ", ")
end

-- The places the mind can pick from (to set home, or an area to avoid), from
-- the player's point of view at (px, py, pz). raw = {
--   here = nil | building,                 -- the building the player is in
--   recent = { building, ... },            -- buildings they were in lately
--   notes = { { text, x, y }, ... } }      -- the notes on their map
-- building = { id, x, y, z, bounds, rooms = { name, ... } }
-- Returns { { id, what, rooms?, x, y, z, distance, direction? }, ... }:
-- here first, then recent buildings, then the nearest notes.
function Places.known(raw, px, py, pz, opts)
  local maxNotes = (opts and opts.maxNotes) or 15
  local list = {}
  local function add(e)
    if e.id == "here" then
      e.distance = 0
    else
      e.distance = math.floor(dist(px, py, e.x, e.y) + 0.5)
      if e.distance > 0 then e.direction = Places.direction(px, py, e.x, e.y) end
    end
    list[#list + 1] = e
  end
  local here = raw.here
  if here then
    add({ id = "here", what = "the building you are in", rooms = roomList(here.rooms),
          x = math.floor(px), y = math.floor(py), z = math.floor(pz) })
  else
    add({ id = "here", what = "where you are (outside)", x = math.floor(px), y = math.floor(py), z = math.floor(pz) })
  end
  for _, b in ipairs(raw.recent or {}) do
    if not (here and here.id == b.id) then
      add({ id = "building:" .. tostring(b.id), what = "a building you were in", rooms = roomList(b.rooms),
            x = b.x, y = b.y, z = b.z })
    end
  end
  local notes = {}
  for i, n in ipairs(raw.notes or {}) do
    notes[#notes + 1] = { i = i, n = n, d = dist(px, py, n.x, n.y) }
  end
  table.sort(notes, function(a, b) return a.d < b.d end)
  for k = 1, math.min(maxNotes, #notes) do
    local n = notes[k].n
    add({ id = "note:" .. notes[k].i, what = 'your map note "' .. tostring(n.text) .. '"',
          x = math.floor(n.x), y = math.floor(n.y), z = 0 })
  end
  return list
end

COA.Domain.Places = Places
return Places
