-- COA_Places.lua
-- His places in the game: what the mind can pick from (the building you are
-- in, the ones you were in lately, your map notes), setting home and areas to
-- avoid (kept by ChildService, COA/domain/Places), and their marks on your
-- map (Java MapMarks: a house for home, an X for each area to avoid).

require "COA/domain/Places"

COA = COA or {}
local Places = COA.Domain.Places

local function log(msg) print("[COA-Places] " .. msg) end

local P = { recent = {} }
COA.Places = P

local RECENT_MAX = 6        -- buildings you were in, kept (this game session)
local RECENT_CHECK_MS = 2000
local MAX_ROOMS = 8

local HOME_MARK = { symbol = "House", r = 0.1, g = 0.45, b = 0.1 }
local AVOID_MARK = { symbol = "X", r = 0.75, g = 0.1, b = 0.1 }

local function service() return COA.Child and COA.Child.service end

-- A building, as Places wants it: { id, x, y, z, bounds, rooms }. (x, y, z)
-- is the square given: somewhere inside you can stand.
local function buildingAt(sq)
  local b = sq and sq:getBuilding()
  local def = b and b:getDef()
  if not def then return nil end
  local rooms, seen = {}, {}
  local list = def:getRooms()
  for i = 0, list:size() - 1 do
    local name = list:get(i):getName()
    if name and name ~= "" and not seen[name] and #rooms < MAX_ROOMS then
      seen[name] = true
      rooms[#rooms + 1] = name
    end
  end
  return {
    id = string.format("%d", def:getID()),
    x = sq:getX(), y = sq:getY(), z = sq:getZ(),
    bounds = { x1 = def:getX(), y1 = def:getY(), x2 = def:getX2(), y2 = def:getY2() },
    rooms = rooms,
  }
end

-- The buildings you were in lately: checked every couple of seconds.
local nextRecentCheck = 0
Events.OnTick.Add(function()
  local now = getTimestampMs()
  if now < nextRecentCheck then return end
  nextRecentCheck = now + RECENT_CHECK_MS
  local ok, err = pcall(function()
    local p = getSpecificPlayer(0)
    local b = p and buildingAt(p:getCurrentSquare())
    if not b or (P.recent[1] and P.recent[1].id == b.id) then return end
    for i = #P.recent, 1, -1 do
      if P.recent[i].id == b.id then table.remove(P.recent, i) end
    end
    table.insert(P.recent, 1, b)
    while #P.recent > RECENT_MAX do table.remove(P.recent) end
  end)
  if not ok then log("recent: " .. tostring(err)) end
end)

Events.OnGameStart.Add(function() P.recent = {} end)

local function notes()
  local list = {}
  if not coaMapNotes then return list end
  for _, n in ipairs(coaMapNotes()) do list[#list + 1] = { text = n.text, x = n.x, y = n.y } end
  return list
end

-- What the mind sees of places (its game state): home and the areas to avoid
-- (with distance and direction from you), and the places it can pick from.
function P.forMind()
  local s = service()
  local p = getSpecificPlayer(0)
  if not s or not p then return nil end
  local px, py, pz = p:getX(), p:getY(), p:getZ()
  local places = s:places()
  local function where(e)
    local d = math.floor(math.sqrt((e.x - px) ^ 2 + (e.y - py) ^ 2) + 0.5)
    return d, d > 0 and Places.direction(px, py, e.x, e.y) or nil
  end
  local out = { avoid = {} }
  if places.home then
    local d, dir = where(places.home)
    if Places.atHome(places, px, py) then d, dir = 0, nil end
    out.home = { name = places.home.name, distance = d, direction = dir }
  end
  for _, a in ipairs(places.avoid) do
    local d, dir = where(a)
    out.avoid[#out.avoid + 1] = { name = a.name, radius = a.radius, distance = d, direction = dir }
  end
  out.known = Places.known({ here = buildingAt(p:getCurrentSquare()), recent = P.recent, notes = notes() },
                           px, py, pz)
  return out
end

-- The building at (x, y, z): its square if loaded, else a recent one around it.
local function buildingNear(x, y, z)
  local sq = getCell():getGridSquare(x, y, z) -- nil when that part of the map is not loaded
  local b = sq and buildingAt(sq)
  if b then return b end
  for _, r in ipairs(P.recent) do
    local bb = r.bounds
    if x >= bb.x1 and x <= bb.x2 and y >= bb.y1 and y <= bb.y2 then return r end
  end
  return nil
end

local function mark(m, name, x, y)
  if coaMapMarkAdd then coaMapMarkAdd(m.symbol, name, x + 0.5, y + 0.5, m.r, m.g, m.b) end
end

local function unmark(m, name, x, y)
  if coaMapMarkRemove then coaMapMarkRemove(m.symbol, name, x + 0.5, y + 0.5) end
end

-- Home: the building at (x, y, z) (any floor), or the spot itself outside.
function P.setHome(name, x, y, z)
  local s = service()
  if not s then return end
  name = (name and name ~= "") and name or "Home"
  local old = s:places().home
  if old then unmark(HOME_MARK, old.name, old.x, old.y) end
  local b = buildingNear(x, y, z)
  s:setHome({ name = name, x = x, y = y, z = z, bounds = b and b.bounds or nil })
  mark(HOME_MARK, name, x, y)
end

function P.avoid(name, x, y, z, radius)
  local s = service()
  if not s or not name or name == "" then return end
  radius = math.max(3, math.min(tonumber(radius) or 30, 300))
  for _, a in ipairs(s:places().avoid) do
    if string.lower(a.name) == string.lower(name) then unmark(AVOID_MARK, a.name, a.x, a.y) end
  end
  s:avoid({ name = name, x = x, y = y, z = z or 0, radius = radius })
  mark(AVOID_MARK, name, x, y)
end

function P.unavoid(name)
  local s = service()
  if not s then return false end
  for _, a in ipairs(s:places().avoid) do
    if string.lower(a.name) == string.lower(tostring(name)) then unmark(AVOID_MARK, a.name, a.x, a.y) end
  end
  return s:unavoid(name)
end

function P.goHome()
  local s = service()
  if s then s:order({ kind = "home" }) end
end
