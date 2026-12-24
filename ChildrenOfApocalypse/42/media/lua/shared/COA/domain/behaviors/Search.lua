-- COA/domain/behaviors/Search.lua
-- Looking for something in the building he is in: a part of every behaviour
-- (Base mixes it in). A branch above his orders and below his reflexes and
-- first aid. Asked to (Child:lookFor), he goes from one container to the next,
-- the nearest first, and looks inside, until he finds it (COA/domain/Finding):
--   c.searching = {
--     what, words, room?,  -- what the player wants, the words for it, and where to look
--     spots,               -- what there is to look in (w.house), once he started
--     looked,              -- how many he looked in
--     going,               -- on his way: { spot, issuedAt, started }
--     looking,             -- at it: { spot, at, items } }
-- He tells how it went, once, as news: search_over { what, outcome = "found" |
-- "not_found" | "not_inside" | "scared", looked, items?, container?, room? }.

require "COA/domain/Geo"
require "COA/domain/Finding"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Finding = COA.Domain.Finding
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}

local Search = {}

local BESIDE = 1.5       -- tiles from a container's spot: he can look in it
local FLOOR_TILES = 1000 -- another floor is as far as this: his own first

function Search:searchNode()
  local me = self
  return BT.guard("looking for something?", function(c) return c.searching ~= nil end,
    BT.action("search",
      function(c, w, intent) return me:search(c, w, intent) end,
      function(c) me:searchLater(c) end))
end

-- Interrupted (danger): he goes on after it, without those he has looked in.
function Search:searchLater(c)
  local s = c.searching
  if s then s.going, s.looking = nil, nil end
end

local function over(c, outcome, found)
  local s = c.searching
  c.searching = nil
  local data = found or {}
  data.what, data.outcome, data.looked = s.what, outcome, s.looked
  c.news = c.news or {}
  table.insert(c.news, { type = "search_over", data = data })
  return BT.SUCCESS
end

-- Only those in the room he was told, if there are any.
local function spotsFor(s, house)
  local all, there = {}, {}
  for _, spot in ipairs(house.spots) do
    all[#all + 1] = spot
    if s.room and string.lower(spot.room):find(string.lower(s.room), 1, true) then there[#there + 1] = spot end
  end
  return #there > 0 and there or all
end

local function away(spot, ch)
  local d = Geo.dist(spot.spotX + 0.5, spot.spotY + 0.5, ch.x, ch.y)
  return spot.z == math.floor(ch.z) and d or d + FLOOR_TILES
end

-- Done with that one, whether he looked in it or not.
local function drop(s, spot)
  for i, other in ipairs(s.spots) do
    if other == spot then table.remove(s.spots, i) end
  end
  s.going, s.looking = nil, nil
end

function Search:search(c, w, intent)
  local s, cfg = c.searching, c.cfg
  intent.posture = "stand"
  if self:isPanicked(c, w) then return over(c, "scared") end
  if not s.spots then
    if not w.house then return over(c, "not_inside") end
    s.spots = spotsFor(s, w.house)
  end
  if s.looking then
    local spot, items = s.looking.spot, nil
    intent.face = { x = spot.x + 0.5, y = spot.y + 0.5 }
    if w.looked and w.looked.id == spot.id then s.looking.items = w.looked.items end
    if w.now - s.looking.at < cfg.searchLookMs then return BT.RUNNING end
    items = Finding.matching(s.looking.items or {}, s.words)
    s.looked = s.looked + 1
    drop(s, spot)
    if #items > 0 then return over(c, "found", { items = items, container = spot.what, room = spot.room }) end
  elseif s.going then
    if not self:stillGoing(c, w, intent) then return BT.RUNNING end
  end
  return self:searchNext(c, w, intent)
end

-- On his way to one. True: he can't get there, and is to go to the next.
function Search:stillGoing(c, w, intent)
  local s = c.searching
  local going = s.going
  local spot = going.spot
  if w.child.walking then
    going.started = true
    local move, gaveUp = self:unstuck(c, w, { kind = "goto", x = spot.spotX, y = spot.spotY, z = spot.z })
    if gaveUp then
      drop(s, spot)
      return true
    end
    intent.move = move
  elseif away(spot, w.child) <= BESIDE then
    self:lookInside(c, w, intent, spot)
  elseif going.started or w.now - going.issuedAt >= c.cfg.gotoGiveUpMs then
    drop(s, spot)
    return true
  end
  return false
end

function Search:lookInside(c, w, intent, spot)
  c.searching.going, c.searching.looking = nil, { spot = spot, at = w.now }
  intent.look = spot.id
  intent.face = { x = spot.x + 0.5, y = spot.y + 0.5 }
end

-- The nearest one left; none: he did not find it.
function Search:searchNext(c, w, intent)
  local s = c.searching
  local best, bestD
  for _, spot in ipairs(s.spots) do
    local d = away(spot, w.child)
    if not bestD or d < bestD then best, bestD = spot, d end
  end
  if not best then return over(c, "not_found") end
  if bestD <= BESIDE and not w.child.walking then
    self:lookInside(c, w, intent, best)
    return BT.RUNNING
  end
  s.going = { spot = best, issuedAt = w.now, started = false }
  c.attempt = 0
  self:startedMoving(c, w)
  intent.move = { kind = "goto", x = best.spotX, y = best.spotY, z = best.z }
  return BT.RUNNING
end

COA.Domain.Behaviors.Search = Search
return Search
