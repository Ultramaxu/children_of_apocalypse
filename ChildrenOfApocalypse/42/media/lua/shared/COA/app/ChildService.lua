-- COA/app/ChildService.lua
-- Application service: connects the child's domain logic (COA/domain/Child)
-- to its ports. Pure Lua like the domain; the game fills the ports with
-- Project Zomboid adapters (COA_Child.lua), the tests with fakes.
--
-- Ports:
--   world: snapshot()                          -> WorldPort snapshot (see Child.lua)
--   body:  exists(), spawnNearPlayer(), adoptLoaded() -> bool, despawn(),
--          release() (he died: let go of the body), apply(intent), say(text)
--   store: loadOrders() -> orders | nil, saveOrders(orders),
--          loadMood() -> mood | nil, saveMood(mood | nil),
--          loadPlaces() -> places | nil, savePlaces(places)  (COA/domain/Places)
--   events: emit(type, data)  (optional) what happens to him, for the mind:
--           child_spawned, child_despawned, child_died, orders_changed,
--           entered_avoid_area { name }, and the wakeups (COA/domain/Wakeups:
--           zombies_many, player_hurt, child_hurt, player_back; sent only
--           while a mind is online)
--   mind:  online() -> bool  (optional) is a mind there to react? If not, he
--          reacts with a line of his own
--   log:   function(message)

require "COA/domain/Child"
require "COA/domain/Lines"
require "COA/domain/Places"
require "COA/domain/Wakeups"
local Child = COA.Domain.Child -- by global: PZ's require may not return the module
local Lines = COA.Domain.Lines
local Places = COA.Domain.Places
local Wakeups = COA.Domain.Wakeups

COA.App = COA.App or {}

local ChildService = {}
ChildService.__index = ChildService

local function sameOrders(a, b)
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

-- opts: { template = a COA/domain/Templates entry for every child it makes,
--         random = function() -> [0, 1) }
function ChildService.new(ports, opts)
  opts = opts or {}
  local s = setmetatable({}, ChildService)
  s.world, s.body, s.store = ports.world, ports.body, ports.store
  s.log = ports.log or function() end
  s.events = ports.events or { emit = function() end }
  s.mind = ports.mind or { online = function() return false end }
  s.template, s.random = opts.template, opts.random
  s.child = s:newChild()
  s.placesData = nil  -- loaded on first use: at file load, the save's data may not be there yet
  s.insideAreas = nil -- the areas to avoid he is in (names, lower case); nil: not looked yet
  s.wakeups = Wakeups.new()
  return s
end

-- His places (COA/domain/Places): home and areas to avoid. They belong to the
-- save, not to one child: a new child keeps them.
function ChildService:places()
  if not self.placesData then
    self.placesData = Places.normalize(self.store.loadPlaces and self.store:loadPlaces() or nil)
  end
  return self.placesData
end

function ChildService:changePlaces(p)
  self.placesData = p
  if self.store.savePlaces then self.store:savePlaces(p) end
end

function ChildService:setHome(home)
  self:changePlaces(Places.withHome(self:places(), home))
  self.log("home: " .. tostring(home.name))
end

function ChildService:avoid(area)
  self:changePlaces(Places.withAvoid(self:places(), area))
  self.log("avoid: " .. tostring(area.name))
end

-- Returns whether there was such an area.
function ChildService:unavoid(name)
  local p, removed = Places.withoutAvoid(self:places(), name)
  if removed then self:changePlaces(p) end
  return removed
end

-- Has he just come into an area to avoid? Tell the mind, or say it himself.
function ChildService:checkAreas(snap)
  local x, y = snap.child.x, snap.child.y
  if self.insideAreas == nil then -- where he is at load is not news
    local _, inside = Places.crossings({}, self:places(), x, y)
    self.insideAreas = inside
    return
  end
  local entered
  entered, self.insideAreas = Places.crossings(self.insideAreas, self:places(), x, y)
  for _, a in ipairs(entered) do
    self.events:emit("entered_avoid_area", { name = a.name })
    if not self.mind.online() then self:sayLine("avoidArea", { place = a.name }) end
  end
end

-- Anything worth a thought? Tell the mind, or, with none online, say a line.
function ChildService:checkWakeups(snap)
  for _, e in ipairs(Wakeups.check(self.wakeups, snap, self.child.cfg)) do
    if self.mind.online() then
      self.events:emit(e.type, e.data)
    else
      self:sayLine(Wakeups.LINES[e.type])
    end
  end
end

-- Another personality for the child, keeping his orders (a stay point too)
-- and his mood.
function ChildService:setTemplate(template)
  self.template = template
  self.child = self:newChild(self.child:orders(), self.child:moodState())
  self.log("template: " .. tostring(template.name))
end

function ChildService:newChild(orders, mood)
  return Child.new({ template = self.template, random = self.random, orders = orders, mood = mood })
end

-- His mood, to show (see COA/domain/Mood).
function ChildService:mood()
  return self.child:mood()
end

function ChildService:saveOrders()
  local o = self.child:orders()
  self.store:saveOrders(o)
  self.savedOrders = o
  self.events:emit("orders_changed", o)
end

function ChildService:forget()
  self.child = self:newChild()
  self.store:saveOrders({ kind = "none" })
  self.store:saveMood(nil)
  self.savedOrders = nil
end

function ChildService:spawn()
  if self.body:exists() then self.log("already here"); return end
  if not self.body:spawnNearPlayer() then return end
  self.events:emit("child_spawned", {})
  self.child = self:newChild()
  self:order({ kind = "follow" })
end

-- A body came back from the save: give it its saved orders.
function ChildService:adoptLoaded()
  if not self.body:adoptLoaded() then return false end
  self.child = self:newChild(self.store:loadOrders(), self.store:loadMood())
  self.savedOrders = self.child:orders()
  self.log("back from the save, orders " .. tostring(self.savedOrders.kind))
  return true
end

function ChildService:despawn()
  if not self.body:exists() then return end
  self.body:despawn()
  self.events:emit("child_despawned", {})
  self:forget()
end

function ChildService:order(o)
  if not self.body:exists() then return end
  self.child:order(o)
  self:saveOrders()
  self.log("orders: " .. tostring(o.kind))
end

function ChildService:say(text)
  if not self.body:exists() then return end
  self.body:say(text)
end

-- A line for a moment (COA/domain/Lines), from his template's dictionary;
-- vars fill its {placeholders}.
function ChildService:sayLine(key, vars)
  if not self.body:exists() then return end
  local line = Lines.pick(self.child, key)
  if not line then return end
  line = line:gsub("{(%w+)}", function(k)
    if vars and vars[k] ~= nil then return tostring(vars[k]) end
  end)
  self.body:say(line)
end

function ChildService:orders()
  return self.child:orders()
end

function ChildService:tick()
  if not self.body:exists() then return end
  local snap = self.world:snapshot()
  if snap.child.dead then
    -- The game takes it from here: a corpse, and if infected, a zombie.
    self.log("he died")
    self.events:emit("child_died", {})
    self.body:release()
    self:forget()
    return
  end
  snap.places = self:places()
  self:checkAreas(snap)
  self:checkWakeups(snap)
  self.lastIntent = self.child:decide(snap)
  self.body:apply(self.lastIntent)
  local now = self.child:orders()
  if not self.savedOrders or not sameOrders(now, self.savedOrders) then self:saveOrders() end
  self.store:saveMood(self.child:moodState())
end

COA.App.ChildService = ChildService
return ChildService
