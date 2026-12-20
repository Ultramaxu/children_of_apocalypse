-- COA/domain/behaviors/CautiousSmart.lua
-- cautious_smart: a cautious and smart child (docs/templates.md). Extends the
-- basic child and overrides only:
--   buildTree       reflexes above the orders: hurt-flight (a zombie injury may
--                   make him bolt); a fight episode while following (sprint
--                   away, re-assess: call for help and escape, or watch;
--                   when it is over, ask and follow again); otherwise
--                   fleeing a close zombie (stands, sprints, stays near his
--                   anchor)
--   beforeTree      injuries: each zombie hit ends a flight and rolls for one
--   posture         follows the player's lead on crouching (panic may break it);
--                   staying is hiding: crouched, or sitting as an activity
--   windowDecision  calm, only a safe window; panicked (80+), any
--   stay            hides near the point, by a wall; activities (wander, idle,
--                   sit); paths that leave the radius are rejected; no
--                   wandering while he perceives a zombie
--   hide            takes cover: the best cover near the point, then stays
--                   there crouched (no activities)
-- and adds: scared while staying or hiding, with home close enough, he runs
-- home (beforeTree); his wandering keeps out of areas to avoid.

require "COA/domain/Geo"
require "COA/domain/Lines"
require "COA/domain/Places"
require "COA/domain/bt/BT"
require "COA/domain/behaviors/Base"
local Geo = COA.Domain.Geo
local Places = COA.Domain.Places
local Lines = COA.Domain.Lines
local BT = COA.Domain.BT
local Base = COA.Domain.Behaviors.Base

local CautiousSmart = Base:extend({
  name = "cautious_smart",
  LINES = {
    scared = { "Ahh!", "Get away!", "No no no!", "Stay back!", "It's coming!" },
    help = { "Help!", "Help me!", "It's after me!", "Please, help!", "It sees me!" },
    fightOver = { "Is it over?", "Are they gone?", "Is it safe now?", "Can I come out?" },
    stuckFollowing = { "I can't get through!", "Wait for me!", "I'm stuck!", "Which way?" },
    stuckGoing = { "I can't get there.", "There's no way.", "It's blocked.", "I can't reach it." },
    unheard = { "Huh?", "Talking to yourself again?", "What?", "...Sure." },
    runHome = { "I'm going home!", "Home. I want to go home!", "I'm going back home!" },
    avoidArea = { "We said we'd stay away from {place}...", "Isn't this {place}? We said we wouldn't come here.",
                  "{place}... I don't like it here." },
  },
  config = {
    panicThreshold = 80,      -- windows: at 80+ he does not check them
    crouchSlipChance = 0.05,  -- panicked, the player crouching: chance he does not follow...
    crouchRollMs = 5000,      -- ...rolled again every 5 s
    fleeDistance = 6,         -- a zombie this close (tiles) sends him off...
    fleeSafeDistance = 10,    -- ...until it is this far
    fleeRadius = 10,          -- ...staying within this many tiles of his anchor
    fleeRepathMs = 1000,      -- ...re-aiming at most this often
    stayRadius = 3,           -- "stay here" keeps within this many tiles
    stayPathAttempts = 3,     -- ...rejecting at most this many paths that leave it
    sightRange = 15,          -- tiles: a zombie he sees within this is perceived
    flightChance = 0.05,      -- a zombie injury: chance he bolts...
    flightRadius = 30,        -- ...to a random tile within this many tiles...
    flightPanic = 80,         -- ...for as long as his panic stays at or above this
    fightRadius = 8,          -- a fight goes on while a zombie is this close to the player
    escapeSprintDistance = 10,-- targeted by a zombie this close: sprint elsewhere, else take cover
    watchCycleMs = 8000,      -- watching a fight, he looks behind him...
    lookBackMs = 2000,        -- ...for this long, every cycle
    fightOverWaitMs = 3000,   -- no zombies left: wait this long, then ask and follow
    scaredCooldownMs = 8000,  -- cries out at most this often
    defaultHearing = 3.5,     -- tiles, when the snapshot has no hearing range
    homeRunPanic = 80,        -- staying or hiding this scared, he runs home...
    homeRunDistance = 40,     -- ...if it is this close (tiles)...
    homeRunRetryMs = 60000,   -- ...trying again at most this often
    activityMinMs = 15000,    -- an activity lasts from this...
    activityMaxMs = 40000,    -- ...to this
    activityWeights = {       -- odds of each activity when staying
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
  c.fight = nil           -- a fight episode while following: { helped }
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

-- A fight while following ----------------------------------------------------------

local function zombiesOnFloor(w, z)
  local list = {}
  for _, zz in ipairs(w.zombies or {}) do
    if math.floor(zz.z) == math.floor(z) then list[#list + 1] = zz end
  end
  return list
end

-- A zombie within fleeDistance of him (no slack: in a fight he re-assesses).
function CautiousSmart:closeZombie(c, w)
  local zz, d = Geo.nearestZombie(w)
  return zz ~= nil and d <= c.cfg.fleeDistance
end

-- The nearest zombie targeting him, and its distance; nil when none.
local function targetingZombie(w)
  local best, bestD
  for _, zz in ipairs(w.zombies or {}) do
    if zz.targetsChild then
      local d = Geo.dist(zz.x, zz.y, w.child.x, w.child.y)
      if not bestD or d < bestD then best, bestD = zz, d end
    end
  end
  return best, bestD
end

-- The fight goes on while a zombie is within fightRadius of the player.
function CautiousSmart:fightGoesOn(c, w)
  for _, zz in ipairs(zombiesOnFloor(w, w.player.z)) do
    if Geo.dist(zz.x, zz.y, w.player.x, w.player.y) <= c.cfg.fightRadius then return true end
  end
  return false
end

local function behind(w)
  return { x = w.child.x + (w.child.x - w.player.x), y = w.child.y + (w.child.y - w.player.y) }
end

-- Sprint away from the zombie that came close (re-aiming every fleeRepathMs),
-- crying out as he sets off (at most every scaredCooldownMs).
function CautiousSmart:sprintAway(c, w, intent, st)
  intent.gait, intent.posture = "sprint", "stand"
  if not st.cried then
    st.cried = true
    if not c.scaredAt or w.now - c.scaredAt >= c.cfg.scaredCooldownMs then
      c.scaredAt = w.now
      intent.say = Lines.pick(c, "scared")
    end
  end
  if w.now >= (st.repathAt or 0) then
    st.repathAt = w.now + c.cfg.fleeRepathMs
    local zz = Geo.nearestZombie(w)
    intent.move = { kind = "flee", x = math.floor(zz.x), y = math.floor(zz.y), z = math.floor(zz.z),
                    anchorX = math.floor(w.player.x), anchorY = math.floor(w.player.y), radius = c.cfg.fleeRadius }
  end
  return BT.RUNNING
end

-- A zombie targets him: call for help (once a spell), then sprint elsewhere
-- if it is within escapeSprintDistance, else take cover where he is.
function CautiousSmart:escape(c, w, intent, st)
  local zz, d = targetingZombie(w)
  if not c.fight.helped then
    intent.say = Lines.pick(c, "help")
    c.fight.helped = true
  end
  st.mode = st.mode or (d <= c.cfg.escapeSprintDistance and "sprint" or "cover")
  if st.mode == "sprint" then
    intent.gait, intent.posture = "sprint", "stand"
    if w.now >= (st.repathAt or 0) then
      st.repathAt = w.now + c.cfg.fleeRepathMs
      intent.move = { kind = "flee", x = math.floor(zz.x), y = math.floor(zz.y), z = math.floor(zz.z),
                      anchorX = math.floor(w.player.x), anchorY = math.floor(w.player.y), radius = c.cfg.fleeRadius }
    end
  else
    intent.posture = "crouch"
    if not st.sent then
      st.sent = true
      intent.move = { kind = "hide", x = math.floor(w.child.x), y = math.floor(w.child.y),
                      z = math.floor(w.child.z), radius = c.cfg.stayRadius }
    end
  end
  return BT.RUNNING
end

-- Not targeted: watch the fight from where he is, crouched, facing the
-- player, looking behind him for lookBackMs every watchCycleMs.
function CautiousSmart:watch(c, w, intent, st)
  if not st.since then
    st.since = w.now
    intent.move = { kind = "stop" }
  end
  intent.posture = "crouch"
  local cycle = c.cfg.watchCycleMs
  local elapsed = w.now - st.since
  local t = elapsed - math.floor(elapsed / cycle) * cycle
  intent.face = t >= cycle - c.cfg.lookBackMs and behind(w) or { x = w.player.x, y = w.player.y }
  return BT.RUNNING
end

-- No zombies left around the player: wait, ask, and the episode is over (the
-- action fails, so his orders run this tick).
function CautiousSmart:fightOver(c, w, intent, st)
  intent.posture = "crouch"
  intent.face = { x = w.player.x, y = w.player.y }
  st.since = st.since or w.now
  if w.now - st.since < c.cfg.fightOverWaitMs then return BT.RUNNING end
  intent.say = Lines.pick(c, "fightOver")
  c.fight = nil
  return BT.FAILURE
end

function CautiousSmart:fightTree()
  local me = self
  local function act(name, fn, abort)
    return BT.action(name, function(c, w, intent, st) return fn(me, c, w, intent, st) end, abort)
  end
  return BT.priority("fight", {
    BT.guard("a zombie within reach?", function(c, w) return me:closeZombie(c, w) end,
      act("sprint away", CautiousSmart.sprintAway)),
    BT.guard("targeted?", function(c, w) return targetingZombie(w) ~= nil end,
      act("call for help and escape", CautiousSmart.escape,
        function(c) if c.fight then c.fight.helped = false end end)),
    BT.guard("the fight goes on?", function(c, w) return me:fightGoesOn(c, w) end,
      act("watch", CautiousSmart.watch)),
    act("is it over?", CautiousSmart.fightOver),
  })
end

-- Each zombie injury ends a flight, and rolls for a new one. Following, a
-- zombie within reach starts a fight episode.
function CautiousSmart:beforeTree(c, w)
  if c.ord.kind == "follow" and not c.fight and self:closeZombie(c, w) then c.fight = {} end
  self:maybeRunHome(c, w)
  for _, h in ipairs(w.child.hurt or {}) do
    if h.source == "zombie" then
      c.flight = nil
      if c.random() < c.cfg.flightChance then c.flight = self:flightTarget(c, w) end
    end
  end
end

-- Staying or hiding, scared, home close enough (and not tried just now): home.
function CautiousSmart:maybeRunHome(c, w)
  local kind, cfg = c.ord.kind, c.cfg
  if kind ~= "stay" and kind ~= "hide" then return end
  if self:panic(c, w) < cfg.homeRunPanic then return end
  local d = Places.homeDistance(w.places, w.child.x, w.child.y)
  if not d or d == 0 or d > cfg.homeRunDistance then return end
  if c.homeRunAt and w.now - c.homeRunAt < cfg.homeRunRetryMs then return end
  c.homeRunAt = w.now
  c.sayNext = Lines.pick(c, "runHome")
  c:order({ kind = "home", run = true })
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

-- Reflexes above the orders, most urgent first: hurt-flight, a fight while
-- following, then fleeing (when not following).
function CautiousSmart:buildTree()
  local me = self
  return BT.priority(self.name, {
    BT.guard("bolting?", function(c, w) return c.flight ~= nil and me:panic(c, w) >= c.cfg.flightPanic end,
      BT.action("bolt",
        function(c, w, intent, st) return me:bolt(c, w, intent, st) end,
        function(c) c.flight = nil end)),
    BT.guard("in a fight while following?", function(c) return c.ord.kind == "follow" and c.fight ~= nil end,
      self:fightTree()),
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
  -- An area to avoid counts as outside, unless he stays inside it anyway.
  local homeArea = Places.avoidAt(w.places, o.x + 0.5, o.y + 0.5)
  for _, n in ipairs(path) do
    if Geo.dist(n.x, n.y, o.x + 0.5, o.y + 0.5) > limit then leaves = true; break end
    local area = Places.avoidAt(w.places, n.x, n.y)
    if area and area ~= homeArea then leaves = true; break end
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
