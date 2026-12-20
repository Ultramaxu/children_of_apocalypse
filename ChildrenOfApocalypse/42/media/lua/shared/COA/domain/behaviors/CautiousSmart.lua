-- COA/domain/behaviors/CautiousSmart.lua
-- cautious_smart: a cautious and smart child (docs/templates.md). Extends the
-- basic child and overrides only:
--   buildTree       reflexes above the orders: hurt-flight (a zombie injury may
--                   make him bolt), then fleeing a close zombie (stands,
--                   sprints, stays near his anchor)
--   beforeTree      injuries: each zombie hit ends a flight and rolls for one
--   posture         follows the player's lead on crouching (panic may break it);
--                   staying is hiding: crouched, or sitting as an activity
--   windowDecision  calm, only a safe window; panicked (80+), any
--   stay            hides near the point, by a wall; activities (wander, idle,
--                   sit); paths that leave the radius are rejected; no
--                   wandering while he perceives a zombie
--   hide            takes cover: the best cover near the point, then stays
--                   there crouched (no activities)

require "COA/domain/Geo"
require "COA/domain/bt/BT"
require "COA/domain/behaviors/Base"
local Geo = COA.Domain.Geo
local BT = COA.Domain.BT
local Base = COA.Domain.Behaviors.Base

local CautiousSmart = Base:extend({
  name = "cautious_smart",
  config = {
    panicThreshold = 80,     -- windows: at 80+ he does not check them
    crouchSlipChance = 0.05, -- panicked, the player crouching: chance he does not follow...
    crouchRollMs = 5000,     -- ...rolled again every 5 s
    fleeDistance = 4,        -- a zombie this close (tiles) sends him off...
    fleeSafeDistance = 6,    -- ...until it is this far
    fleeRadius = 10,         -- ...staying within this many tiles of his anchor
    fleeRepathMs = 1000,     -- ...re-aiming at most this often
    stayRadius = 3,          -- "stay here" keeps within this many tiles
    stayPathAttempts = 3,    -- ...rejecting at most this many paths that leave it
    sightRange = 15,         -- tiles: a zombie he sees within this is perceived
    flightChance = 0.05,     -- a zombie injury: chance he bolts...
    flightRadius = 30,       -- ...to a random tile within this many tiles...
    flightPanic = 80,        -- ...for as long as his panic stays at or above this
    defaultHearing = 3.5,    -- tiles, when the snapshot has no hearing range
    activityMinMs = 15000,   -- an activity lasts from this...
    activityMaxMs = 40000,   -- ...to this
    activityWeights = {      -- odds of each activity when staying
      { name = "wander", weight = 0.4 },
      { name = "idle", weight = 0.4 },
      { name = "sit", weight = 0.2 },
    },
  },
})

-- Sightings and damage raise his alert, and hardship wears him down.
CautiousSmart.MOOD_RULES = { sightings = true, damage = true, hardship = true }

function CautiousSmart:onOrder(c, o)
  Base.onOrder(self, c, o)
  c.fleeing = nil         -- { repathAt } while he runs from a zombie
  c.activity = nil        -- staying: "wander" | "idle" | "sit"
  c.nextActivityAt = nil
  c.pathCheck = nil       -- staying: the move whose path must stay inside the radius
  c.slip = nil            -- the latest crouch roll, while panicked
  c.inCover = nil         -- hide: he has been sent to his cover
end

-- Fleeing -------------------------------------------------------------------

-- Where he keeps close to: the player while following, else the point of his
-- orders (or the player, if they have none).
local function anchor(c, w)
  if c.ord.kind ~= "follow" and c.ord.x then return { x = c.ord.x, y = c.ord.y } end
  return { x = w.player.x, y = w.player.y }
end

-- Fleeing: a zombie within fleeDistance, until it is fleeSafeDistance away.
function CautiousSmart:inDanger(c, w)
  local _, d = Geo.nearestZombie(w)
  if not d then return false end
  if c.fleeing then return d < c.cfg.fleeSafeDistance end
  return d <= c.cfg.fleeDistance
end

-- Stand up and sprint away, re-aiming every fleeRepathMs while it is close.
function CautiousSmart:flee(c, w, intent)
  local cfg = c.cfg
  local z, d = Geo.nearestZombie(w)
  c.fleeing = c.fleeing or { repathAt = 0 }
  intent.gait, intent.posture = "sprint", "stand"
  if d <= cfg.fleeDistance and w.now >= c.fleeing.repathAt then
    c.fleeing.repathAt = w.now + cfg.fleeRepathMs
    local a = anchor(c, w)
    intent.move = { kind = "flee", x = math.floor(z.x), y = math.floor(z.y), z = math.floor(z.z),
                    anchorX = math.floor(a.x), anchorY = math.floor(a.y), radius = cfg.fleeRadius }
  end
end

-- Hurt-flight ------------------------------------------------------------------

-- Somewhere random within flightRadius of him.
function CautiousSmart:flightTarget(c, w)
  local r, ch = c.cfg.flightRadius, w.child
  for _ = 1, 10 do
    local dx, dy = (c.random() * 2 - 1) * r, (c.random() * 2 - 1) * r
    if dx * dx + dy * dy <= r * r then
      return { x = math.floor(ch.x + dx), y = math.floor(ch.y + dy), z = math.floor(ch.z) }
    end
  end
  return { x = math.floor(ch.x), y = math.floor(ch.y), z = math.floor(ch.z) }
end

-- Each zombie injury ends a flight, and rolls for a new one.
function CautiousSmart:beforeTree(c, w)
  for _, h in ipairs(w.child.hurt or {}) do
    if h.source == "zombie" then
      c.flight = nil
      if c.random() < c.cfg.flightChance then c.flight = self:flightTarget(c, w) end
    end
  end
end

-- Sprint to the flight's tile. Arrived (or never got going): the flight is
-- over and the action fails, so the next branch (his orders) runs this tick.
function CautiousSmart:bolt(c, w, intent, st)
  local f = c.flight
  intent.gait, intent.posture = "sprint", "stand"
  if st.flight ~= f then
    st.flight, st.started, st.issuedAt = f, false, w.now
    intent.move = { kind = "bolt", x = f.x, y = f.y, z = f.z }
    return BT.RUNNING
  end
  if w.child.walking then
    st.started = true
    return BT.RUNNING
  end
  if st.started or w.now - st.issuedAt >= c.cfg.gotoGiveUpMs then
    c.flight = nil
    return BT.FAILURE
  end
  return BT.RUNNING
end

-- Reflexes above the orders, most urgent first: hurt-flight, then fleeing.
function CautiousSmart:buildTree()
  local me = self
  return BT.priority(self.name, {
    BT.guard("bolting?", function(c, w) return c.flight ~= nil and me:panic(c, w) >= c.cfg.flightPanic end,
      BT.action("bolt",
        function(c, w, intent, st) return me:bolt(c, w, intent, st) end,
        function(c) c.flight = nil end)),
    BT.guard("a zombie close?", function(c, w) return me:inDanger(c, w) end,
      BT.action("flee",
        function(c, w, intent) me:flee(c, w, intent); return BT.RUNNING end,
        function(c) c.fleeing = nil end)),
    self:ordersNode(),
  })
end

-- Interrupted (by fleeing): staying and hiding start over from cover.
function CautiousSmart:onAbort(c, kind)
  Base.onAbort(self, c, kind)
  c.activity = nil
  c.nextActivityAt = nil
  c.pathCheck = nil
  c.inCover = nil
end

-- Posture ----------------------------------------------------------------------

-- Following: the player's lead. Panicked while the player crouches, a roll
-- every crouchRollMs may make him not follow it (crouchSlipChance).
function CautiousSmart:followLead(c, w)
  if not w.player.sneaking then
    c.slip = nil
    return "stand"
  end
  if not self:isPanicked(c, w) then
    c.slip = nil
    return "crouch"
  end
  if not c.slip or w.now >= c.slip.endsAt then
    c.slip = { standing = c.random() < c.cfg.crouchSlipChance, endsAt = w.now + c.cfg.crouchRollMs }
  end
  return c.slip.standing and "stand" or "crouch"
end

function CautiousSmart:posture(c, w)
  local kind = c.ord.kind
  if kind == "follow" then return self:followLead(c, w) end
  if kind == "stay" then return c.activity == "sit" and "sit" or "crouch" end
  return Base.posture(self, c, w)
end

-- Windows: calm, he checks; panicked, he does not.
function CautiousSmart:windowDecision(c, w, win)
  if self:isPanicked(c, w) then return "climb" end
  return win.safe and "climb" or "avoid"
end

-- Perception ------------------------------------------------------------------

-- Does he perceive a zombie? He hears one within his hearing range (vanilla
-- getDetectionRange: through walls, his floor only) or sees one within
-- sightRange (clear line of sight).
function CautiousSmart:perceivesZombie(c, w)
  local hearing = w.child.hearing or c.cfg.defaultHearing
  for _, z in ipairs(w.zombies or {}) do
    if math.floor(z.z) == math.floor(w.child.z) then
      local d = Geo.dist(z.x, z.y, w.child.x, w.child.y)
      if d <= hearing or (z.seen and d <= c.cfg.sightRange) then return true end
    end
  end
  return false
end

-- Staying: hiding and activities ------------------------------------------------

function CautiousSmart:activityPeriod(c)
  local cfg = c.cfg
  return cfg.activityMinMs + c.random() * (cfg.activityMaxMs - cfg.activityMinMs)
end

function CautiousSmart:pickActivity(c)
  local weights = c.cfg.activityWeights
  local r, sum = c.random(), 0
  for _, a in ipairs(weights) do
    sum = sum + a.weight
    if r < sum then return a.name end
  end
  return weights[#weights].name
end

-- A move (hide or wander) around the anchor. If he sets off from inside the
-- radius, its path is checked: it must not leave the radius.
function CautiousSmart:stayIssue(c, w, kind)
  local o, r = c.ord, c.cfg.stayRadius
  c.pathCheck = { kind = kind, avoid = {}, rejections = 0,
                  inside = Geo.dist(w.child.x, w.child.y, o.x + 0.5, o.y + 0.5) <= r + 0.5 }
  return { kind = kind, x = o.x, y = o.y, z = o.z, radius = r }
end

-- A path that leaves the radius is rejected; he tries another spot (avoiding
-- the rejected ones), and after stayPathAttempts gives up: a wander becomes
-- hiding, a hiding spot becomes staying put.
function CautiousSmart:stayPathCheck(c, w)
  local pc, o, cfg = c.pathCheck, c.ord, c.cfg
  local path = w.child.path
  if not pc or not pc.inside or not path or #path == 0 then return nil end
  local last = path[#path]
  local tx, ty = math.floor(last.x), math.floor(last.y)
  for _, a in ipairs(pc.avoid) do
    if a.x == tx and a.y == ty then return nil end -- the old path, still there
  end
  local limit = cfg.stayRadius + 0.5
  local leaves = false
  for _, n in ipairs(path) do
    if Geo.dist(n.x, n.y, o.x + 0.5, o.y + 0.5) > limit then leaves = true; break end
  end
  if not leaves then
    c.pathCheck = nil -- this way is fine
    return nil
  end
  table.insert(pc.avoid, { x = tx, y = ty })
  pc.rejections = pc.rejections + 1
  if pc.rejections >= cfg.stayPathAttempts then
    if pc.kind == "wander" then
      c.activity = "idle"
      return self:stayIssue(c, w, "hide")
    end
    c.pathCheck = nil
    return { kind = "stop" }
  end
  local avoid = {}
  for i, a in ipairs(pc.avoid) do avoid[i] = { x = a.x, y = a.y } end
  return { kind = pc.kind, x = o.x, y = o.y, z = o.z, radius = cfg.stayRadius, avoid = avoid }
end

-- Orders without a point are anchored on the tile he is on (kept in his
-- orders, so it survives a reload).
local function anchorOrders(c, w)
  local o = c.ord
  if not o.x then
    o.x, o.y, o.z = math.floor(w.child.x), math.floor(w.child.y), math.floor(w.child.z)
  end
end

-- "Hide": take cover near the point, and stay there.
function CautiousSmart:hide(c, w, intent)
  anchorOrders(c, w)
  if c.pendingStop or not c.inCover then
    c.pendingStop, c.inCover = false, true
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
  intent.move = self:stayPathCheck(c, w)
end

-- "Stay here": anchor, hide there, then an activity every so often.
function CautiousSmart:stay(c, w, intent)
  anchorOrders(c, w)
  if c.pendingStop or not c.nextActivityAt then
    c.pendingStop = false
    c.activity = "idle"
    c.nextActivityAt = w.now + self:activityPeriod(c)
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
  local alert = self:perceivesZombie(c, w)
  if alert and c.activity == "wander" then
    c.activity = "idle" -- a zombie about: back to hiding
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
  local retry = self:stayPathCheck(c, w)
  if retry then
    intent.move = retry
    return
  end
  if w.now < c.nextActivityAt then return end
  c.activity = self:pickActivity(c)
  if alert and c.activity == "wander" then c.activity = "idle" end -- not with a zombie about
  c.nextActivityAt = w.now + self:activityPeriod(c)
  -- idle and sit happen at the hiding spot
  intent.move = self:stayIssue(c, w, c.activity == "wander" and "wander" or "hide")
end

COA.Domain.Behaviors.CautiousSmart = CautiousSmart
return CautiousSmart
