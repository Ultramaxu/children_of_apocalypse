-- COA/app/MomService.lua
-- Application service: the child's mom in the game (COA/domain/Mom). Who she is, the mind
-- says, from what the child has told of her; with none, the dice. Then she gets a home
-- nobody has been in, is made there once the player comes near enough for the game to load
-- it, and is followed from then on. She belongs to the child: another one has another mom.
-- Pure Lua, like ChildService.
--
-- Ports:
--   moms:   houses(x, y, min, max) -> { { x, y, x2, y2 }, ... }  homes nobody has been in,
--                                              that many tiles away
--           spot(house) -> { x, y, z } | nil   somewhere to stand in it, once it is loaded
--           make(mark, look, x, y, z) -> bool  false: nowhere to stand there
--           find(mark, last) -> { x, y, z, dead?, away?, seen?, id?, byPlayer? } | nil
--                                              away: out of the world; seen: by the child
--           remove(mark)                       (a corpse stays)
--   store:  loadMom() -> mom | nil, saveMom(mom | nil)
--   events: emit(type, data): mom_wanted {}: who is she? The mind answers with set_mom
--   mind:   online() -> bool
--   log:    function(message)  (optional)

require "COA/domain/Mom"
local Mom = COA.Domain.Mom

COA.App = COA.App or {}

local MomService = {}
MomService.__index = MomService

MomService.EVERY_MS = 500     -- how often it looks
MomService.ASK_MS = 60000     -- the mind has this long to say who she is...
MomService.ASKS = 3           -- ...each time it is asked, this many times
MomService.HOUSE_MIN = 150    -- tiles from the player to her house, from this...
MomService.HOUSE_MAX = 400    -- ...to this...
MomService.HOUSE_FAR = 1500   -- ...or to this, with none nearer

-- opts: { random = function() -> [0, 1) }
function MomService.new(ports, opts)
  local s = setmetatable({}, MomService)
  s.moms, s.store, s.events, s.mind = ports.moms, ports.store, ports.events, ports.mind
  s.log = ports.log or function() end
  s.random = opts.random
  s.now_ = 0
  s:startAfresh()
  return s
end

function MomService:startAfresh()
  self.asked, self.askAgainAt = 0, 0
  self.fresh = false   -- a new child: there is nothing the mind could know of her yet
  self.found = nil     -- where she is, as last looked; nil: not in the world
end

-- Her, or nil: nobody knows who she is yet. Loaded on first use: at file load, the save's
-- data may not be there yet.
function MomService:record()
  if not self.loaded then self.mom, self.loaded = self.store:loadMom(), true end
  return self.mom
end

function MomService:keep(mom)
  self.mom, self.loaded = mom, true
  self.store:saveMom(mom)
end

-- The child is a new one.
function MomService:newChild() self.fresh = true end

-- The child is gone, and she with them: if she walks, she is a zombie like any other.
function MomService:forget()
  self:keep(nil)
  self:startAfresh()
end

local function newMom(self, told)
  return Mom.make(told, self.random, string.format("m%.0f", self.now_)) -- no two in the same millisecond
end

-- Who she is, as the mind says (Mom.make). Who she is already, she stays.
function MomService:set(told)
  if self:record() then return end
  self:keep(newMom(self, told))
  self.log("mom: " .. self.mom.name .. ", " .. self.mom.looks)
end

local function askWho(self)
  if self.mind.online() then
    if self.now_ < self.askAgainAt then return end
    if self.asked < MomService.ASKS then
      self.asked, self.askAgainAt = self.asked + 1, self.now_ + MomService.ASK_MS
      self.events:emit("mom_wanted", {})
      return
    end
  end
  if self.fresh then self:set({}) end -- else the child may have told of her: wait for a mind that knows
end

local function findHouse(self, mom, x, y)
  local homes = self.moms:houses(x, y, MomService.HOUSE_MIN, MomService.HOUSE_MAX)
  if #homes == 0 then homes = self.moms:houses(x, y, MomService.HOUSE_MAX, MomService.HOUSE_FAR) end
  if #homes == 0 then return end
  mom.house = homes[math.min(#homes, math.floor(self.random() * #homes) + 1)]
  self:keep(mom)
end

local function placeAt(self, mom, at)
  if not self.moms:make(Mom.mark(mom), mom.look, at.x, at.y, at.z) then return false end
  mom.placed, mom.last = true, { x = at.x, y = at.y, z = at.z }
  self:keep(mom)
  self.log(string.format("mom: made at %d, %d, %d", at.x, at.y, at.z))
  return true
end

local function follow(self, mom)
  local at = self.moms:find(Mom.mark(mom), mom.last)
  self.found = at and not at.away and at or nil
  local last, dead = at and { x = at.x, y = at.y, z = at.z } or mom.last, mom.dead or at and at.dead or nil
  local away, lost = at and at.away or nil, not at and not dead or nil
  if last.x == mom.last.x and last.y == mom.last.y and last.z == mom.last.z
      and dead == mom.dead and away == mom.away and lost == mom.lost then return end
  mom.last, mom.dead, mom.away, mom.lost = last, dead, away, lost
  self:keep(mom)
end

-- now: ms; the player at (x, y).
function MomService:tick(now, x, y)
  self.now_ = now
  if self.nextAt and now < self.nextAt then return end
  self.nextAt = now + MomService.EVERY_MS
  local mom = self:record()
  if not mom then return askWho(self) end
  if not mom.house and not mom.placed then findHouse(self, mom, x, y) end
  if mom.placed then return follow(self, mom) end
  local spot = mom.house and self.moms:spot(mom.house)
  if spot then placeAt(self, mom, spot) end
end

-- Her, for the snapshot (Child.lua: mom), or nil: not in the world.
function MomService:now()
  local at, mom = self.found, self:record()
  if not at or not mom then return nil end
  return { id = at.id, x = at.x, y = at.y, z = at.z, dead = at.dead, seen = at.seen, byPlayer = at.byPlayer, met = mom.met, mourned = mom.mourned }
end

-- The child has seen her: "turned" | "dead".
function MomService:witnessed(what)
  local mom = self:record()
  if not mom then return end
  if what == "dead" then mom.mourned = true else mom.met = true end
  self:keep(mom)
end

-- What the child, at (x, y), knows of her, for the mind (Mom.lead), or nil.
function MomService:lead(x, y)
  local mom = self:record()
  return mom and Mom.lead(mom, x, y) or nil
end

-- Here, now (the debug panel): made if she never was, moved if she walks, back if she is
-- dead, and then the child has not seen her yet. Returns false: nowhere to stand there.
function MomService:spawnAt(x, y, z)
  local mom = self:record() or newMom(self, {})
  local old = mom.placed and Mom.mark(mom) or nil
  local body, dead = mom.body, mom.dead
  mom.body = (body or 0) + 1
  if not placeAt(self, mom, { x = x, y = y, z = z }) then
    mom.body = body
    return false
  end
  if old then self.moms:remove(old) end
  mom.away, mom.lost, mom.dead = nil, nil, nil
  if dead then mom.met, mom.mourned = nil, nil end
  self:keep(mom)
  return true
end

COA.App.MomService = MomService
return MomService
