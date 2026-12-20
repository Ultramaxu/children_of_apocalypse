-- COA/domain/Child.lua
-- The child's decision logic. Pure Lua: it never calls Project Zomboid, so it
-- runs (and is tested) outside the game too: lua5.1 tests/run.lua
--
-- Hexagonal layout:
--   in:  orders (follow, stay, sit, hide, goto) from the player or the mind,
--        and a world snapshot each tick (the WorldPort contract below)
--   out: an intent (the BodyPort contract below) for the body adapter to carry out
--
-- WorldPort snapshot (plain tables, no game objects):
--   { now = ms,
--     player = { x, y, z, sneaking },
--     child  = { x, y, z, walking, dead } }
--
-- BodyPort intent:
--   { move    = nil                                  -- keep doing what he does
--             | { kind = "approach", x, y, z }       -- walk next to that tile
--             | { kind = "goto", x, y, z }           -- walk to that tile
--             | { kind = "stop" },
--     gait    = "walk" | "run",
--     posture = "stand" | "sit" | "crouch" }

COA = COA or {}
COA.Domain = COA.Domain or {}

local Child = {}
Child.__index = Child

Child.DEFAULTS = {
  followStart = 3,     -- tiles: start walking after the player beyond this
  followStop = 2,      -- tiles: stop when this close
  runStart = 8,        -- tiles: run when farther than this
  runStop = 4,         -- tiles: walk again when closer than this
  repathMs = 1000,     -- follow: re-aim at most this often
  gotoGiveUpMs = 2000, -- goto: stay if he has not started walking by then
}

local STAY_KINDS = { stay = true, sit = true, hide = true }

local function copy(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

local function tileOf(p)
  return { x = math.floor(p.x), y = math.floor(p.y), z = math.floor(p.z) }
end

local function sameTile(a, b)
  return a ~= nil and b ~= nil and a.x == b.x and a.y == b.y and a.z == b.z
end

-- opts: { config = {overrides of Child.DEFAULTS}, orders = saved orders }
function Child.new(opts)
  opts = opts or {}
  local c = setmetatable({}, Child)
  c.cfg = copy(Child.DEFAULTS)
  for k, v in pairs(opts.config or {}) do c.cfg[k] = v end
  c.postureRules = {}  -- added rules, newest first
  c.running = false
  c:order(Child.restoreOrders(opts.orders))
  return c
end

-- Saved orders back to live ones: an unfinished goto becomes stay.
function Child.restoreOrders(saved)
  if not saved or not saved.kind then return { kind = "none" } end
  if saved.kind == "goto" then return { kind = "stay" } end
  return copy(saved)
end

function Child:order(o)
  self.ord = copy(o)
  self.pendingStop = STAY_KINDS[o.kind] == true
  self.pendingGoto = o.kind == "goto"
  self.gotoStartedWalking = false
  self.lastTarget = nil
  self.repathAt = 0
end

-- The current orders, as a plain table (safe to save).
function Child:orders()
  return copy(self.ord)
end

-- A posture rule: fn(world, orders) returns "stand" | "sit" | "crouch", or
-- nil for no opinion. Rules added later are asked first, then the built-ins.
function Child:addPostureRule(name, fn)
  table.insert(self.postureRules, 1, { name = name, fn = fn })
end

local BUILTIN_POSTURE_RULES = {
  { name = "sit when told to", fn = function(_, o) if o.kind == "sit" then return "sit" end end },
  { name = "crouch when told to hide", fn = function(_, o) if o.kind == "hide" then return "crouch" end end },
  { name = "copy the player's crouch while following", fn = function(w, o)
      if o.kind == "follow" and w.player.sneaking then return "crouch" end
    end },
}

function Child:posture(w)
  for _, rule in ipairs(self.postureRules) do
    local p = rule.fn(w, self.ord)
    if p then return p end
  end
  for _, rule in ipairs(BUILTIN_POSTURE_RULES) do
    local p = rule.fn(w, self.ord)
    if p then return p end
  end
  return "stand"
end

function Child:followMove(w, dist, otherFloor)
  local cfg = self.cfg
  if dist > cfg.followStart or otherFloor then
    if w.now < self.repathAt then return nil end
    self.repathAt = w.now + cfg.repathMs
    local target = tileOf(w.player)
    if sameTile(target, self.lastTarget) and w.child.walking then return nil end
    self.lastTarget = target
    return { kind = "approach", x = target.x, y = target.y, z = target.z }
  end
  if dist <= cfg.followStop and w.child.walking then return { kind = "stop" } end
  return nil
end

function Child:followGait(dist)
  if dist > self.cfg.runStart then
    self.running = true
  elseif dist < self.cfg.runStop then
    self.running = false
  end
  return self.running and "run" or "walk"
end

function Child:gotoMove(w)
  if self.pendingGoto then
    self.pendingGoto = false
    self.gotoIssuedAt = w.now
    return { kind = "goto", x = self.ord.x, y = self.ord.y, z = self.ord.z }
  end
  if w.child.walking then
    self.gotoStartedWalking = true
  elseif self.gotoStartedWalking or w.now - self.gotoIssuedAt >= self.cfg.gotoGiveUpMs then
    self:order({ kind = "stay" })
    self.pendingStop = false -- he is already standing still
  end
  return nil
end

-- One tick: what does he intend to do, given the world snapshot?
function Child:decide(w)
  local intent = { gait = "walk", posture = "stand" }
  if w.child.dead then return intent end

  local kind = self.ord.kind
  if kind == "follow" then
    local dx, dy = w.player.x - w.child.x, w.player.y - w.child.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local otherFloor = math.floor(w.player.z) ~= math.floor(w.child.z)
    intent.move = self:followMove(w, dist, otherFloor)
    intent.gait = self:followGait(dist)
  else
    self.running = false
    if STAY_KINDS[kind] and self.pendingStop then
      self.pendingStop = false
      intent.move = { kind = "stop" }
    elseif kind == "goto" then
      intent.move = self:gotoMove(w)
    end
  end
  intent.posture = self:posture(w)
  return intent
end

COA.Domain.Child = Child
return Child
