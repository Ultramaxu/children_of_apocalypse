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
-- home (beforeTree); his wandering keeps out of areas to avoid; and home life:
-- staying inside his home (its layout known), he lives there (orderAction):
--   a zombie about   hides in the house, crouched
--   night            sleeps in a bed (bedtime from a house rule, or his own)
--   otherwise        one activity after another: roam to another room, look out
--                    of a window, sit, read, watch TV (homeActivities)
--   House rules (COA/domain/HouseRules) forbid or favour activities and set his
--   bedtime. He keeps each, each time it matters, with his obedience (less
--   with low hope). Breaking one is news (c.news): broke_rule when the player
--   sees him, else rule_secret when he is done.

require "COA/domain/Geo"
require "COA/domain/Lines"
require "COA/domain/Places"
require "COA/domain/HouseRules"
require "COA/domain/bt/BT"
require "COA/domain/behaviors/Base"
local Geo = COA.Domain.Geo
local Places = COA.Domain.Places
local HouseRules = COA.Domain.HouseRules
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
    -- Home life
    wakeHour = 7,             -- up at this hour of the day...
    bedtimeHour = 21,         -- ...in bed from this one (a house rule may say otherwise)
    lateMaxMinutes = 60,      -- breaking a bedtime rule, he stays up at most this much longer
    homeActivityMinMs = 60000,  -- an activity at home lasts from this...
    homeActivityMaxMs = 180000, -- ...to this
    homeActivities = {        -- odds of each activity at home (by day)
      { name = "roam", weight = 0.25 },
      { name = "window", weight = 0.2 },
      { name = "sit", weight = 0.2 },
      { name = "read", weight = 0.2 },
      { name = "tv", weight = 0.15 },
    },
    preferBoost = 3,          -- an activity a house rule favours: odds times this
    obedience = 0.85,         -- chance he keeps a house rule, each time it matters...
    lowHope = 30,             -- ...less, with hope below this...
    lowHopeObedienceDrop = 0.2, -- ...by this much
    caughtDistance = 6,       -- the player this close (same floor) sees him break a rule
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
  c.homeActivity = nil -- home life sets it, each tick it runs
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

-- Home life ---------------------------------------------------------------------

-- Staying inside his home, its layout known: he lives there. Otherwise, the
-- stay above.
function CautiousSmart:orderAction(kind)
  local action = Base.orderAction(self, kind)
  if kind ~= "stay" then return action end
  local me = self
  return BT.priority("stay", {
    BT.guard("at home?", function(c, w) return me:livesHere(c, w) end, self:homeLifeTree()),
    action,
  })
end

function CautiousSmart:livesHere(c, w)
  return w.home ~= nil and Places.atHome(w.places, w.child.x, w.child.y)
end

function CautiousSmart:homeLifeTree()
  local me = self
  local function act(name, fn, abort)
    return BT.action(name, function(c, w, intent, st) return fn(me, c, w, intent, st) end,
      function(c, st) if abort then abort(me, c, st) end end)
  end
  return BT.priority("home life", {
    BT.guard("a zombie about?", function(c, w) return me:perceivesZombie(c, w) or me:isPanicked(c, w) end,
      act("hide in the house", CautiousSmart.hideAtHome)),
    BT.guard("night?", function(c, w) return me:sleepTime(c, w) end,
      act("sleep", CautiousSmart.sleep, CautiousSmart.endActivity)),
    act("an activity", CautiousSmart.homeActivityTick, CautiousSmart.endActivity),
  })
end

local function tileOf(w)
  return math.floor(w.child.x), math.floor(w.child.y), math.floor(w.child.z)
end

function CautiousSmart:news(c, type, data)
  c.news = c.news or {}
  c.news[#c.news + 1] = { type = type, data = data }
end

function CautiousSmart:obedience(c)
  local cfg = c.cfg
  local o = cfg.obedience
  if c.moodData.hope < cfg.lowHope then o = o - cfg.lowHopeObedienceDrop end
  return o
end

-- Does he keep this rule, this time?
function CautiousSmart:keeps(c, rule)
  return c.random() < self:obedience(c)
end

function CautiousSmart:playerSees(c, w)
  return math.floor(w.player.z) == math.floor(w.child.z)
    and Geo.dist(w.player.x, w.player.y, w.child.x, w.child.y) <= c.cfg.caughtDistance
end

function CautiousSmart:hideAtHome(c, w, intent, st)
  c.homeActivity = "hide"
  intent.posture = "crouch"
  if not st.hiding then
    st.hiding = true
    local x, y, z = tileOf(w)
    intent.move = { kind = "hide", x = x, y = y, z = z, radius = c.cfg.stayRadius }
  end
  return BT.RUNNING
end

-- Hours since `from`, around the clock.
local function since(hour, from)
  return (hour - from) % 24
end

-- Night: from bedtime to wake time. A bedtime rule he breaks (rolled once a
-- night) keeps him up a while longer (c.late).
function CautiousSmart:sleepTime(c, w)
  local hour, cfg = w.hour, c.cfg
  if hour == nil then return false end
  local rule = HouseRules.bedtime(w.houseRules)
  local bed = rule and rule.at or cfg.bedtimeHour
  if since(hour, bed) >= since(cfg.wakeHour, bed) then -- daytime
    c.late = nil
    return false
  end
  if not c.late then
    if rule and not self:keeps(c, rule) then
      c.late = { rule = rule, hours = c.random() * cfg.lateMaxMinutes / 60 }
    else
      c.late = { hours = 0 }
    end
  end
  return since(hour, bed) >= c.late.hours
end

-- Up past a bedtime rule? The rule, or nil.
function CautiousSmart:stayingUpLate(c, w)
  local l = c.late
  return l and l.rule and w.hour ~= nil and l.hours > 0 and l or nil
end

-- What he could do, with the odds: { name, target?, weight, breaking? }.
-- A target: { x, y, z, room?, face?, device? }; none: where he is.
function CautiousSmart:homeOptions(c, w)
  local h, hour, rules = w.home, w.hour, w.houseRules
  local function spots(list, f)
    local out = {}
    for _, e in ipairs(list or {}) do out[#out + 1] = f(e) end
    return out
  end
  local seats = spots(h.seats, function(s) return { x = s.x, y = s.y, z = s.z, room = s.room } end)
  local targets = {
    roam = {},
    window = spots(h.windows, function(e)
      return { x = e.x, y = e.y, z = e.z, room = e.room, face = { x = e.faceX, y = e.faceY } } end),
    sit = seats,
    read = seats,
    tv = spots(h.tvs, function(e)
      return { x = e.spotX or e.x, y = e.spotY or e.y, z = e.z, room = e.room,
               face = { x = e.x + 0.5, y = e.y + 0.5 }, device = { kind = "tv", x = e.x, y = e.y, z = e.z } } end),
  }
  for _, r in ipairs(h.rooms or {}) do
    if r.name ~= w.child.room then targets.roam[#targets.roam + 1] = { x = r.x, y = r.y, z = r.z, room = r.name } end
  end
  local here = { sit = true, read = true } -- these he can do where he is
  local options = {}
  for _, a in ipairs(c.cfg.homeActivities) do
    local list = targets[a.name] or {}
    local target
    if #list > 0 then
      target = list[math.min(#list, math.floor(c.random() * #list) + 1)]
    end
    if target or here[a.name] then
      local room = target and target.room or w.child.room
      local rule = HouseRules.forbidding(rules, a.name, room, hour)
      if not rule or not self:keeps(c, rule) then
        local weight = a.weight * (HouseRules.prefers(rules, a.name, hour) and c.cfg.preferBoost or 1)
        options[#options + 1] = { name = a.name, target = target, weight = weight, breaking = rule }
      end
    end
  end
  return options
end

function CautiousSmart:pickHome(c, w)
  local options = self:homeOptions(c, w)
  local total = 0
  for _, o in ipairs(options) do total = total + o.weight end
  if total <= 0 then return { name = "idle" } end
  local r, sum = c.random() * total, 0
  for _, o in ipairs(options) do
    sum = sum + o.weight
    if r < sum then return o end
  end
  return options[#options]
end

-- How he does an activity, once there.
local DOING = {
  idle = { posture = "stand" },
  roam = { posture = "stand" },
  window = { posture = "stand" },
  sit = { posture = "sit" },
  read = { posture = "sit", anim = "read" },
  tv = { posture = "sit" },
  sleep = { posture = "sleep" },
}

-- Start an activity: walk to its target, if any.
local function begin(st, w, option)
  st.name, st.target, st.breaking = option.name, option.target, option.breaking
  st.issuedAt, st.started = w.now, false
  if st.target then
    st.phase = "going"
    return { kind = "goto", x = st.target.x, y = st.target.y, z = st.target.z }
  end
  st.phase = "arrived"
  return nil
end

-- Walking there: arrived when he stops after walking, or gave up (never set
-- off). Either way the activity happens where he is.
local function going(c, w, st)
  if w.child.walking then
    st.started = true
    return false
  end
  return st.started or w.now - st.issuedAt >= c.cfg.gotoGiveUpMs
end

-- One tick of doing it: posture, face, the device; seen breaking a rule?
function CautiousSmart:doing(c, w, intent, st)
  local how = DOING[st.name] or DOING.idle
  intent.posture, intent.anim = how.posture, how.anim
  local t = st.target
  if t and t.face then intent.face = { x = t.face.x, y = t.face.y } end
  if t and t.device and not st.deviceOn then
    st.deviceOn = true
    intent.device = { kind = t.device.kind, x = t.device.x, y = t.device.y, z = t.device.z, on = true }
  end
  self:watchCaught(c, w, st, st.breaking, st.name)
end

function CautiousSmart:watchCaught(c, w, st, rule, activity)
  if rule and not st.caught and self:playerSees(c, w) then
    st.caught = true
    self:news(c, "broke_rule", { id = rule.id, rule = rule.text, activity = activity, caught = true })
  end
end

-- Done (or interrupted): a rule broken unseen is his secret.
function CautiousSmart:endActivity(c, st)
  if st.breaking and not st.caught then
    self:news(c, "rule_secret", { id = st.breaking.id, rule = st.breaking.text, activity = st.name })
  end
end

function CautiousSmart:homeActivityTick(c, w, intent, st)
  local late = self:stayingUpLate(c, w)
  if late then self:watchCaught(c, w, late, late.rule, "sleep") end
  if not st.name then
    local option = self:pickHome(c, w)
    c.homeActivity = option.name
    intent.move = begin(st, w, option)
    if st.phase == "going" then
      intent.posture = "stand"
      return BT.RUNNING
    end
  end
  c.homeActivity = st.name
  if st.phase == "going" then
    intent.posture = "stand"
    if not going(c, w, st) then return BT.RUNNING end
    st.phase = "arrived"
  end
  if st.phase == "arrived" then
    st.phase = "doing"
    st.untilT = w.now + c.cfg.homeActivityMinMs
      + c.random() * (c.cfg.homeActivityMaxMs - c.cfg.homeActivityMinMs)
  end
  if w.now >= st.untilT then
    if st.deviceOn then
      local d = st.target.device
      intent.device = { kind = d.kind, x = d.x, y = d.y, z = d.z, on = false }
    end
    intent.posture = DOING[st.name] and DOING[st.name].posture or "stand"
    self:endActivity(c, st)
    return BT.SUCCESS
  end
  self:doing(c, w, intent, st)
  return BT.RUNNING
end

-- Night: to the nearest bed on his floor (any, else), and sleep there; no
-- bed, where he is.
function CautiousSmart:sleep(c, w, intent, st)
  c.homeActivity = "sleep"
  local late = c.late
  if late and late.rule and not late.caught and not late.told then -- he stayed up, unseen
    late.told = true
    self:news(c, "rule_secret", { id = late.rule.id, rule = late.rule.text, activity = "sleep" })
  end
  if not st.name then
    local best, bestD
    for _, b in ipairs(w.home.beds or {}) do
      local d = Geo.dist(b.x, b.y, w.child.x, w.child.y) + (b.z == math.floor(w.child.z) and 0 or 1000)
      if not bestD or d < bestD then best, bestD = b, d end
    end
    intent.move = begin(st, w, { name = "sleep", target = best and { x = best.x, y = best.y, z = best.z } })
  end
  if st.phase == "going" then
    intent.posture = "stand"
    if not going(c, w, st) then return BT.RUNNING end
    st.phase = "doing"
  end
  intent.posture = "sleep"
  return BT.RUNNING
end

COA.Domain.Behaviors.CautiousSmart = CautiousSmart
return CautiousSmart
