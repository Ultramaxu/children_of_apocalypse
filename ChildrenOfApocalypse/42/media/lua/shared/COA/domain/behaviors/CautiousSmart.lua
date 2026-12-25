-- COA/domain/behaviors/CautiousSmart.lua
-- cautious_smart: a cautious and smart child (docs/templates.md). Extends the
-- basic child. This file holds his settings, voice lines and tree; what each
-- branch does is in its part (cautious_smart/), mixed into this behaviour:
--   Reflexes    danger whatever the orders: fleeing, hurt-flight, running home
--   Following   the player's lead on crouching, windows, fight episodes
--   Staying     stay and hide away from home: hiding spots, activities, sleep
--   HomeLife    staying at home: activities, sleep, hiding in the house
--   Supplies    at home: filling his bottles, getting food
--   Obedience   keeping house rules, being caught, secrets
--   Spirits     what lifts his spirits, and what he does by himself with them
--
-- His tree (buildTree), most urgent first:
--   priority
--   ├─ bolting?               → bolt                (Reflexes: hurt-flight)
--   ├─ fight while following? → fightTree           (Following)
--   ├─ a zombie close?        → flee                (Reflexes)
--   ├─ first aid              → careNode            (Base: behaviors/Care)
--   ├─ looking for something? → searchNode          (Base: behaviors/Search)
--   ├─ crying?                → cryingNode          (Crying)
--   └─ orders (Base:ordersNode)
--      ├─ stay → at home?  → homeLifeTree           (HomeLife)
--      │         otherwise → stay                   (Staying)
--      ├─ hide → hide                               (Staying)
--      └─ follow, sit, goto, home                   (Base)
-- Hooks here: beforeTree (injuries, a fight starting, running home), tone,
-- onOrder, onAbort and posture, which reset or read the parts' state on the child.

require "COA/domain/bt/BT"
require "COA/domain/behaviors/Base"
require "COA/domain/Slept"
require "COA/domain/behaviors/cautious_smart/Reflexes"
require "COA/domain/behaviors/cautious_smart/Following"
require "COA/domain/behaviors/cautious_smart/Staying"
require "COA/domain/behaviors/cautious_smart/HomeLife"
require "COA/domain/behaviors/cautious_smart/Supplies"
require "COA/domain/behaviors/cautious_smart/Obedience"
require "COA/domain/behaviors/cautious_smart/Spirits"
require "COA/domain/behaviors/cautious_smart/Crying"
require "COA/domain/behaviors/cautious_smart/Mother"
local BT = COA.Domain.BT
local Slept = COA.Domain.Slept
local Base = COA.Domain.Behaviors.Base
local Parts = COA.Domain.Behaviors.CautiousSmartParts

local CautiousSmart = Base:extend({
  name = "cautious_smart",
  LINES = {
    scared = { "Ahh!", "Get away!", "No no no!", "Stay back!", "It's coming!" },
    sob = { "*sob*", "*sniff*", "*sniff* ...I'm fine.", "*sob* ...it's nothing." },
    momFrozen = { "No... no, it's not possible.", "Mom...?", "That's not her. That's not her.", "She was fine. She was fine." },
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
    evadeGait = "run",        -- getting away from zombies: "walk" | "run" | "sprint" (hurt-flight always sprints)
    evadeCries = false,       -- ...crying out ("scared", "help") as he goes
    encounterLineChance = 0.5,-- safe again with no mind online: chance he remarks on it himself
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
    roughSleepAt = 85,        -- told to stay out at night, this tired (0..100) he falls asleep there
    -- Home life
    bedtimeHour = 21,         -- in bed from this hour of the day (a house rule may say otherwise) to wakeHour
    napAt = 75,               -- this tired, he goes to bed at any hour...
    napUntil = 40,            -- ...and sleeps until he is down to this
    lateMaxMinutes = 60,      -- breaking a bedtime rule, he stays up at most this much longer
    homeActivityMinMs = 60000,  -- an activity at home lasts from this...
    homeActivityMaxMs = 180000, -- ...to this
    chosenMinMs = 180000,     -- one his mind chose, or the player asked for: from this...
    chosenMaxMs = 360000,     -- ...to this
    talkHoldMs = 30000,       -- talked to, he stays beside the player until nobody has spoken for this long
    seePlayerTiles = 15,      -- to see the player, or talk with them, he goes out to this far from the house
    freeTimeEveryHours = 2,   -- he asks his mind what to do at most this often (game hours)
    tvZapMs = 20000,          -- watching TV with nothing on: he looks for another channel this often
    tvSeatTiles = 6,          -- ...from a seat at most this far from it, else from the ground
    homeActivities = {        -- odds of each activity at home (by day)
      { name = "roam", weight = 0.25 },
      { name = "window", weight = 0.2 },
      { name = "sit", weight = 0.2 },
      { name = "read", weight = 0.2 },
      { name = "tv", weight = 0.15 },
      { name = "see_player", weight = 0.2 }, -- what is the player up to?
    },
    refillBelow = 0.3,        -- all he can carry water in is this empty (0..1): he goes and fills it...
    fillReachTiles = 2,       -- ...from the tap no farther than this...
    fillSettleMs = 1500,      -- ...is done this long after his hands stopped...
    fillGiveUpMs = 60000,     -- ...or gives up after this long at the tap
    foodToTake = 2,           -- hungry, with nothing on him: he takes this many things to eat
    supplyAgainHours = 2,     -- he goes for water, or for food, by himself at most this often (game hours)
    preferBoost = 3,          -- an activity a house rule favours: odds times this
    obedience = 0.85,         -- chance he keeps a house rule, each time it matters...
    lowHopeObedienceDrop = 0.2, -- ...less by this much in low spirits (hope below lowHope)
    hopeOdds = {              -- by his spirits: the odds of what he does by himself, times this (else 1)
      low = { sit = 3, window = 3, roam = 0.3, see_player = 0.3, wander = 0.3,
              read = 0, tv = 0 }, -- only told to, or by a house rule that favours it
      mid = {},
      high = { roam = 1.5, see_player = 2, wander = 1.5, sit = 0.5, window = 0.5, idle = 0.5 },
    },
    cryChance = { low = 0.35, mid = 0.04, high = 0 }, -- by his spirits: the chance, each game hour, that he cries...
    cryAgainHours = 3,        -- ...not this soon after the last time (game hours)
    cryMinMs = 20000,         -- it lasts from this...
    cryMaxMs = 45000,         -- ...to this...
    crySobMs = 9000,          -- ...with a sob this often
    -- His mom, turned (Mother)
    momSightTiles = 12,       -- he knows her from this close
    momFreezeMs = 5000,       -- the first time, he stands there this long...
    momMutterMs = 1800,       -- ...muttering this often...
    momBreakTiles = 3,        -- ...or until he is hurt, or a zombie is this close
    momKilledMs = 5000,       -- seen walking this shortly before she is dead: killed before his eyes
    hopeMomTurned = 30,       -- the hope it takes, once, to see her so...
    hopeMomDead = 50,         -- ...and, once, to see her dead
    newsChannels = { "Triple-N", "WBLN News" }, -- on TV, these do not lift his spirits
    caughtDistance = 6,       -- the player this close (same floor) sees him break a rule
  },
})

-- Its parts' methods. A method in two parts (or one of the above) is a mistake.
for _, partName in ipairs({ "Reflexes", "Following", "Staying", "HomeLife", "Supplies", "Obedience", "Spirits", "Crying", "Mother" }) do
  for k, v in pairs(Parts[partName]) do
    if rawget(CautiousSmart, k) ~= nil then error("cautious_smart: " .. k .. " is defined twice") end
    CautiousSmart[k] = v
  end
end

-- The tree --------------------------------------------------------------------

-- Reflexes above the orders, most urgent first: hurt-flight, freezing at the sight of
-- his mom, a fight while following, then fleeing (when not following).
function CautiousSmart:buildTree()
  local me = self
  return BT.priority(self.name, {
    BT.guard("bolting?", function(c, w) return c.flight ~= nil and me:panic(c, w) >= c.cfg.flightPanic end,
      BT.action("bolt",
        function(c, w, intent, st) return me:bolt(c, w, intent, st) end,
        function(c) c.flight = nil end)),
    self:frozenNode(),
    BT.guard("in a fight while following?", function(c) return c.ord.kind == "follow" and c.fight ~= nil end,
      self:fightTree()),
    BT.guard("a zombie close?", function(c, w) return me:inDanger(c, w) end,
      BT.action("flee",
        function(c, w, intent) me:flee(c, w, intent); return BT.RUNNING end,
        function(c) me:fleeOver(c) end)),
    self:careNode(),
    self:searchNode(),
    self:cryingNode(),
    self:ordersNode(),
  })
end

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

-- Hooks: his state across the parts --------------------------------------------

-- With zombies on him he keeps quiet, however low his alert still is; and
-- asleep he says nothing.
function CautiousSmart:tone(c, w)
  if c.fight or c.fleeing or c.flight or c.shock or c.homeActivity == "sleep" or c.sleeping then return nil end
  return Base.tone(self, c, w)
end

-- Sightings, damage and thunder raise his alert, hardship wears him down, and
-- being up tires him. What he sees and does changes his hope.
-- Dead bodies raise no alert: they are nothing to him, he would say (the mind has their
-- number, in the status). They only wear down his hope.
CautiousSmart.MOOD_RULES = { sightings = true, damage = true, hardship = true, thunder = true, tires = true, hope = true }

function CautiousSmart:onOrder(c, o)
  Base.onOrder(self, c, o)
  c.fleeing = nil         -- { repathAt } while he runs from a zombie
  c.wish = nil            -- at home: what his mind chose to do (Child:wishFor)
  c.out = nil             -- at home: he went out to the player, and is to come back in
  c.paused = nil          -- at home: what he was doing before a talk (HomeLife:converse)
  c.activity = nil        -- staying: "wander" | "idle" | "sit" | "sleep"
  c.sleptRough = nil      -- staying: he fell asleep there tonight
  c.napping = nil         -- at home: too tired to stay up, until he is rested
  c.slept = Slept.new()   -- how long he has been asleep
  c.nextActivityAt = nil
  c.pathCheck = nil       -- staying: the move whose path must stay inside the radius
  c.slip = nil            -- the latest crouch roll, while panicked
  c.inCover = nil         -- hide: he has been sent to his cover
  c.crying = nil          -- { untilAt, sobAt, on } while he cries (Crying)
  c.fight = nil           -- a fight episode while following: { helped }
end

-- Each zombie injury ends a flight, and rolls for a new one. Following, a
-- zombie within reach starts a fight episode.
function CautiousSmart:beforeTree(c, w)
  c.homeActivity = nil -- home life sets it, each tick it runs
  c.homePosture, c.posturedAs = nil, c.homePosture -- now, and in the last tick
  c.homeOn, c.posturedOn = nil, c.homeOn
  if c.ord.kind == "follow" and not c.fight and self:closeZombie(c, w) then
    c.fight = { startedAt = w.now, most = 0 }
  end
  if c.fight then c.fight.most = math.max(c.fight.most or 0, #(w.zombies or {})) end
  self:noticeMom(c, w)
  self:maybeRunHome(c, w)
  for _, h in ipairs(w.child.hurt or {}) do
    if h.source == "zombie" then
      c.flight = nil
      if c.random() < c.cfg.flightChance then c.flight = self:flightTarget(c, w) end
    end
  end
end

-- Waking up by himself is news, and he is not also asked what to do with his time
-- (HomeLife:freeTime). A talk, a zombie, a scare or a wound to bandage woke him: it
-- is not; nor are new orders (onOrder). The talk that sent him to bed does not wake him.
function CautiousSmart:afterTree(c, w)
  local woke = Slept.update(c.slept, w.hours, {
    sleeping = c.sleeping, toBed = c.homeActivity == "sleep",
    woken = c:talking(w.now) and not c.talk.toBed or c.treating ~= nil or self:perceivesZombie(c, w) or self:isPanicked(c, w),
  }, c.cfg)
  if woke then
    c.freeAt = w.hours
    self:news(c, "woke_up", woke)
  end
end

-- Interrupted (by fleeing): staying and hiding start over from cover.
function CautiousSmart:onAbort(c, kind)
  Base.onAbort(self, c, kind)
  c.activity = nil
  c.nextActivityAt = nil
  c.pathCheck = nil
  c.inCover = nil
end

-- Following: the player's lead (Following). Staying: hiding, crouched, or
-- sitting or sleeping as an activity (Staying). At home, home life sets his posture itself.
function CautiousSmart:posture(c, w)
  local kind = c.ord.kind
  if kind == "follow" then return self:followLead(c, w) end
  if kind == "stay" then return (c.activity == "sit" or c.activity == "sleep") and c.activity or "crouch" end
  return Base.posture(self, c, w)
end

COA.Domain.Behaviors.CautiousSmart = CautiousSmart
return CautiousSmart
