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
--     player = { x, y, z, sneaking,
--                lastWindow = nil | { x, y, z, north, safe, at } },
--     child  = { x, y, z, walking, dead, panic,
--                path = { { x, y, z }, ... } },     -- his current path (empty: none yet)
--     zombies = { { x, y, z }, ... } }               -- living zombies near him
--   lastWindow: the last window the player climbed through. (x, y) is the
--   window's tile; north = on the tile's north edge (between y-1 and y), else
--   on its west edge (between x-1 and x). safe = no broken glass. at = when.
--   panic: 0..100.
--
-- BodyPort intent:
--   { move    = nil                                  -- keep doing what he does
--             | { kind = "approach", x, y, z [, attempt] } -- walk next to that tile
--             | { kind = "goto", x, y, z [, attempt] }     -- walk to that tile
--             | { kind = "climbWindow", x, y, z, north }  -- climb through that window
--             | { kind = "flee", x, y, z, anchorX, anchorY, radius } -- away from
--                 the zombie at (x, y, z), staying within radius of the anchor
--             | { kind = "hide", x, y, z, radius [, avoid] }   -- a hiding spot near the
--                 point: by a wall or some cover if possible
--             | { kind = "wander", x, y, z, radius [, avoid] } -- some free spot near it
--   avoid = { { x, y }, ... }: target tiles already rejected (their path left
--   the radius): pick another.
--             | { kind = "stop" },
--     gait    = "walk" | "run" | "sprint",
--     posture = "stand" | "sit" | "crouch",
--     say     = nil | text }                         -- a speech bubble
--   attempt (1, 2, 3) means "the last try got stuck": use the attempt-th best
--   free square near the target instead of the best one.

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
  stuckMs = 3000,      -- walking without progress this long means stuck
  stuckMinMove = 0.5,  -- tiles: less than this is no progress
  stuckAttempts = 3,   -- retries with other squares before giving up
  stuckPauseMs = 5000, -- follow: after giving up, wait this long, then start over
  windowMemoryMs = 15000,      -- follow through a window the player used this recently
  windowClimbTimeoutMs = 10000, -- not through by then: give up on that window
  panicThreshold = 50, -- panic at or above this counts as panicked
  crouchSlipChance = 0, -- crouch-lead templates: chance, panicked, he does not follow the lead
  crouchRollMs = 5000,  -- how often that chance is rolled again
  fleeDistance = 4,     -- templates that flee: a zombie this close (tiles) sends him off
  fleeSafeDistance = 6, -- ...and he stops fleeing once it is this far
  fleeRadius = 10,      -- ...staying within this many tiles of his anchor
  fleeRepathMs = 1000,  -- ...re-aiming at most this often
  stayRadius = 3,       -- templates that hide: "stay here" keeps within this many tiles
  stayPathAttempts = 3, -- ...rejecting at most this many paths that leave the radius
  activityMinMs = 15000, -- an activity lasts from this...
  activityMaxMs = 40000, -- ...to this
  activityWeights = {   -- odds of each activity when not following
    { name = "wander", weight = 0.4 },
    { name = "idle", weight = 0.4 },
    { name = "sit", weight = 0.2 },
  },
}

Child.LINES = {
  stuckFollowing = "I can't get through!",
  stuckGoing = "I can't get there.",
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

-- opts: { template = a COA/domain/Templates entry (default: plain),
--         config = overrides of Child.DEFAULTS (on top of the template's),
--         orders = saved orders,
--         random = function() -> [0, 1) (default math.random, which PZ's Kahlua
--                  does not have: the game injects ZombRandFloat; tests fix it) }
function Child.new(opts)
  opts = opts or {}
  local c = setmetatable({}, Child)
  c.template = opts.template or { name = "plain", config = {} }
  c.random = opts.random or math.random
  if not c.random then error("Child.new needs opts.random: there is no math.random here", 2) end
  c.cfg = copy(Child.DEFAULTS)
  for k, v in pairs(c.template.config or {}) do c.cfg[k] = v end
  for k, v in pairs(opts.config or {}) do c.cfg[k] = v end
  c.postureRules = {}  -- added rules, newest first
  c.windowRules = {}   -- added rules, newest first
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
  self.attempt = 0
  self.pauseUntil = 0
  self.progress = nil
  self.climbing = nil       -- the window he is climbing through after the player
  self.avoidedWindow = nil  -- the window climb he decided against
  self.fleeing = nil        -- { repathAt } while he runs from a zombie
  self.activity = nil       -- staying: "wander" | "idle" | "sit"
  self.nextActivityAt = nil
  self.backToHiding = false -- staying: go back to the hiding spot (after fleeing)
  self.pathCheck = nil      -- staying: the move whose path must stay inside the radius
end

-- How long the next activity lasts.
function Child:activityPeriod()
  local cfg = self.cfg
  return cfg.activityMinMs + self.random() * (cfg.activityMaxMs - cfg.activityMinMs)
end

function Child:pickActivity()
  local r, sum = self.random(), 0
  for _, a in ipairs(self.cfg.activityWeights) do
    sum = sum + a.weight
    if r < sum then return a.name end
  end
  return self.cfg.activityWeights[#self.cfg.activityWeights].name
end

-- A stay move (hide or wander) around the anchor. If he sets off from inside
-- the radius, its path is checked: it must not leave the radius.
function Child:stayIssue(w, kind)
  local o, r = self.ord, self.cfg.stayRadius
  local dx, dy = w.child.x - (o.x + 0.5), w.child.y - (o.y + 0.5)
  self.pathCheck = { kind = kind, avoid = {}, rejections = 0,
                     inside = math.sqrt(dx * dx + dy * dy) <= r + 0.5 }
  return { kind = kind, x = o.x, y = o.y, z = o.z, radius = r }
end

-- While staying: a path that leaves the radius is rejected; he tries another
-- spot (avoiding the rejected ones), and after stayPathAttempts gives up:
-- a wander becomes hiding, a hiding spot becomes staying put.
function Child:stayPathCheck(w)
  local pc, o, cfg = self.pathCheck, self.ord, self.cfg
  local path = w.child.path
  if not pc or not pc.inside or not path or #path == 0 then return nil end
  local last = path[#path]
  local tx, ty = math.floor(last.x), math.floor(last.y)
  for _, a in ipairs(pc.avoid) do
    if a.x == tx and a.y == ty then return nil end -- the old path, still there
  end
  local cx, cy, limit = o.x + 0.5, o.y + 0.5, cfg.stayRadius + 0.5
  local leaves = false
  for _, n in ipairs(path) do
    local dx, dy = n.x - cx, n.y - cy
    if math.sqrt(dx * dx + dy * dy) > limit then leaves = true; break end
  end
  if not leaves then
    self.pathCheck = nil -- this way is fine
    return nil
  end
  table.insert(pc.avoid, { x = tx, y = ty })
  pc.rejections = pc.rejections + 1
  if pc.rejections >= cfg.stayPathAttempts then
    if pc.kind == "wander" then
      self.activity = "idle"
      return self:stayIssue(w, "hide")
    end
    self.pathCheck = nil
    return { kind = "stop" }
  end
  local avoid = {}
  for i, a in ipairs(pc.avoid) do avoid[i] = { x = a.x, y = a.y } end
  return { kind = pc.kind, x = o.x, y = o.y, z = o.z, radius = cfg.stayRadius, avoid = avoid }
end

-- "Stay here" for templates that hide: anchor (the tile he is on, if the
-- orders have no point), hide there, then an activity every so often.
function Child:stayMove(w)
  local o = self.ord
  if not o.x then
    o.x, o.y, o.z = math.floor(w.child.x), math.floor(w.child.y), math.floor(w.child.z)
  end
  if self.pendingStop or self.backToHiding or not self.nextActivityAt then
    self.pendingStop, self.backToHiding = false, false
    self.activity = "idle"
    self.nextActivityAt = w.now + self:activityPeriod()
    return self:stayIssue(w, "hide")
  end
  local retry = self:stayPathCheck(w)
  if retry then return retry end
  if w.now < self.nextActivityAt then return nil end
  self.activity = self:pickActivity()
  self.nextActivityAt = w.now + self:activityPeriod()
  -- idle and sit happen at the hiding spot
  return self:stayIssue(w, self.activity == "wander" and "wander" or "hide")
end

-- The nearest zombie on his floor, and its distance; nil when there is none.
local function nearestZombie(w)
  local best, bestD
  for _, z in ipairs(w.zombies or {}) do
    if math.floor(z.z) == math.floor(w.child.z) then
      local dx, dy = z.x - w.child.x, z.y - w.child.y
      local d = math.sqrt(dx * dx + dy * dy)
      if not bestD or d < bestD then best, bestD = z, d end
    end
  end
  return best, bestD
end

-- Where he keeps close to: the player while following, else the point of
-- his orders (or the player, if they have none).
function Child:anchor(w)
  if self.ord.kind ~= "follow" and self.ord.x then return { x = self.ord.x, y = self.ord.y } end
  return { x = w.player.x, y = w.player.y }
end

-- Templates that flee: a move (or nil) and whether he is fleeing at all.
function Child:fleeMove(w)
  local cfg = self.cfg
  local z, d = nearestZombie(w)
  if self.fleeing and (not z or d >= cfg.fleeSafeDistance) then
    self.fleeing = nil
    self.backToHiding = true
    self.lastTarget = nil -- whatever he was doing starts over
    self.repathAt = 0
    self.progress = nil
    return nil, false
  end
  if not self.fleeing and not (z and d <= cfg.fleeDistance) then return nil, false end
  self.fleeing = self.fleeing or { repathAt = 0 }
  if d > cfg.fleeDistance or w.now < self.fleeing.repathAt then return nil, true end
  self.fleeing.repathAt = w.now + cfg.fleeRepathMs
  local a = self:anchor(w)
  return { kind = "flee", x = math.floor(z.x), y = math.floor(z.y), z = math.floor(z.z),
           anchorX = math.floor(a.x), anchorY = math.floor(a.y), radius = cfg.fleeRadius }, true
end

function Child:isPanicked(w)
  return (w.child.panic or 0) >= self.cfg.panicThreshold
end

-- The current orders, as a plain table (safe to save).
function Child:orders()
  return copy(self.ord)
end

-- A posture rule: fn(world, orders, child) returns "stand" | "sit" | "crouch", or
-- nil for no opinion. Rules added later are asked first, then the built-ins.
function Child:addPostureRule(name, fn)
  table.insert(self.postureRules, 1, { name = name, fn = fn })
end

-- A window rule: fn(world, window, child) returns "climb" | "avoid", or nil
-- for no opinion. Rules added later are asked first, then the built-ins.
function Child:addWindowRule(name, fn)
  table.insert(self.windowRules, 1, { name = name, fn = fn })
end

local BUILTIN_WINDOW_RULES = {
  { name = "panicked: no time to check the window", fn = function(w, _, child)
      if child:isPanicked(w) then return "climb" end
    end },
  { name = "calm: only through a safe window", fn = function(_, win)
      return win.safe and "climb" or "avoid"
    end },
}

local function sideOf(win, p)
  if win.north then return p.y < win.y and "north" or "south" end
  return p.x < win.x and "west" or "east"
end

local function windowKey(win)
  return win.x .. "," .. win.y .. "," .. win.z .. "@" .. tostring(win.at)
end

function Child:windowDecision(w, win)
  for _, rule in ipairs(self.windowRules) do
    local d = rule.fn(w, win, self)
    if d then return d end
  end
  for _, rule in ipairs(BUILTIN_WINDOW_RULES) do
    local d = rule.fn(w, win, self)
    if d then return d end
  end
  return "avoid"
end

-- Following through a window the player climbed. Returns the move (or nil),
-- and true while a climb is under way (nothing else moves him then).
function Child:windowMove(w)
  local climbing = self.climbing
  if climbing then
    local through = sideOf(climbing, w.child) == climbing.toSide
    if through or w.now - climbing.startedAt >= self.cfg.windowClimbTimeoutMs then
      if not through then self.avoidedWindow = climbing.key end
      self.climbing = nil
      self.lastTarget = nil
      self.repathAt = 0
      return nil, false
    end
    return nil, true
  end
  local win = w.player.lastWindow
  if not win or w.now - win.at > self.cfg.windowMemoryMs then return nil, false end
  if math.floor(w.child.z) ~= win.z or math.floor(w.player.z) ~= win.z then return nil, false end
  local toSide = sideOf(win, w.player)
  if sideOf(win, w.child) == toSide then return nil, false end
  local key = windowKey(win)
  if self.avoidedWindow == key then return nil, false end
  if self:windowDecision(w, win) ~= "climb" then
    self.avoidedWindow = key
    return nil, false
  end
  self.climbing = { x = win.x, y = win.y, z = win.z, north = win.north, key = key,
                    toSide = toSide, startedAt = w.now }
  self:startedMoving(w)
  return { kind = "climbWindow", x = win.x, y = win.y, z = win.z, north = win.north }, true
end

-- Templates that follow the player's lead on crouching: while following he
-- crouches when the player does. Panicked while the player crouches, a roll
-- every crouchRollMs may make him not follow (crouchSlipChance). Staying is
-- hiding: crouched.
function Child:templateCrouch(w)
  if not self.template.crouchLead then return nil end
  local kind = self.ord.kind
  if kind == "stay" then return self.activity == "sit" and "sit" or "crouch" end
  if kind ~= "follow" then return nil end
  if not w.player.sneaking then
    self.slip = nil
    return "stand"
  end
  if not self:isPanicked(w) then
    self.slip = nil
    return "crouch"
  end
  if not self.slip or w.now >= self.slip.endsAt then
    self.slip = { standing = self.random() < self.cfg.crouchSlipChance, endsAt = w.now + self.cfg.crouchRollMs }
  end
  return self.slip.standing and "stand" or "crouch"
end

local BUILTIN_POSTURE_RULES = {
  { name = "sit when told to", fn = function(_, o) if o.kind == "sit" then return "sit" end end },
  { name = "crouch when told to hide", fn = function(_, o) if o.kind == "hide" then return "crouch" end end },
  { name = "the template's crouching", fn = function(w, _, c) return c:templateCrouch(w) end },
  { name = "copy the player's crouch while following", fn = function(w, o)
      if o.kind == "follow" and w.player.sneaking then return "crouch" end
    end },
}

function Child:posture(w)
  for _, rule in ipairs(self.postureRules) do
    local p = rule.fn(w, self.ord, self)
    if p then return p end
  end
  for _, rule in ipairs(BUILTIN_POSTURE_RULES) do
    local p = rule.fn(w, self.ord, self)
    if p then return p end
  end
  return "stand"
end

-- A move that sets off somewhere: progress is measured from here.
function Child:startedMoving(w)
  self.progress = { x = w.child.x, y = w.child.y, at = w.now }
end

-- Stuck handling, while walking. Returns a move (retry or stop) and a line to
-- say, or nil when he is making progress (or not stuck long enough yet).
function Child:unstuck(w, target)
  local cfg, c = self.cfg, w.child
  if not c.walking or not self.progress then
    self.progress = { x = c.x, y = c.y, at = w.now } -- time only counts while walking
    return nil
  end
  local dx, dy = c.x - self.progress.x, c.y - self.progress.y
  if math.sqrt(dx * dx + dy * dy) >= cfg.stuckMinMove then
    self.attempt = 0
    self.progress = { x = c.x, y = c.y, at = w.now }
    return nil
  end
  if w.now - self.progress.at < cfg.stuckMs then return nil end
  if self.attempt < cfg.stuckAttempts then
    self.attempt = self.attempt + 1
    self:startedMoving(w)
    return { kind = target.kind, x = target.x, y = target.y, z = target.z, attempt = self.attempt }
  end
  self.attempt = 0
  self.progress = nil
  return { kind = "stop" }, true
end

function Child:followMove(w, dist, otherFloor)
  local cfg = self.cfg
  if w.now < self.pauseUntil then return nil end
  if dist > cfg.followStart or otherFloor then
    if w.now < self.repathAt then return nil end
    self.repathAt = w.now + cfg.repathMs
    local target = tileOf(w.player)
    if sameTile(target, self.lastTarget) and w.child.walking then return nil end
    self.lastTarget = target
    self.attempt = 0
    self:startedMoving(w)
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
    self:startedMoving(w)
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

  if self.template.flees then
    local move, fleeing = self:fleeMove(w)
    if fleeing then
      intent.move, intent.gait, intent.posture = move, "sprint", "stand"
      return intent
    end
  end

  local kind = self.ord.kind
  if kind == "follow" then
    local dx, dy = w.player.x - w.child.x, w.player.y - w.child.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local otherFloor = math.floor(w.player.z) ~= math.floor(w.child.z)
    intent.gait = self:followGait(dist)
    local windowMove, climbing = self:windowMove(w)
    if climbing then
      intent.move = windowMove
    else
      local target = self.lastTarget or tileOf(w.player)
      local move, gaveUp = self:unstuck(w, { kind = "approach", x = target.x, y = target.y, z = target.z })
      if gaveUp then
        intent.say = Child.LINES.stuckFollowing
        self.pauseUntil = w.now + self.cfg.stuckPauseMs
        self.lastTarget = nil
        self.repathAt = 0
      end
      intent.move = move or self:followMove(w, dist, otherFloor)
    end
  elseif kind == "goto" then
    self.running = false
    local move, gaveUp = self:unstuck(w, { kind = "goto", x = self.ord.x, y = self.ord.y, z = self.ord.z })
    if gaveUp then
      intent.say = Child.LINES.stuckGoing
      self:order({ kind = "stay" })
      self.pendingStop = false -- the stop goes out now
    end
    intent.move = move or self:gotoMove(w)
  elseif kind == "stay" and self.template.hides then
    self.running = false
    intent.move = self:stayMove(w)
  else
    self.running = false
    if STAY_KINDS[kind] and self.pendingStop then
      self.pendingStop = false
      intent.move = { kind = "stop" }
    end
  end
  intent.posture = self:posture(w)
  return intent
end

COA.Domain.Child = Child
return Child
