-- COA/domain/behaviors/Base.lua
-- The basic child: the default behaviour, and the one every template extends.
-- Deliberately simple:
--   follow  follows the player (mirroring their stance), through any window
--           they used, without checking it
--   stay    stops where he is, in whatever stance he is in
--   sit, hide (crouch), goto
--   home    walks to his home's spot (w.places.home), then stays there
--   no care for zombies, noise or cover
-- Plus the mechanics every child needs: re-aiming while following, running to
-- catch up, getting unstuck, climbing through a window.
--
-- Each tick runs the behaviour's tree (COA/domain/bt/BT.lua). The basic tree:
--   priority { care (behaviors/Care), search (behaviors/Search), orders: switch on the kind of orders -> follow | stay | sit | hide | goto }
-- A template extends it and overrides only what it changes:
--   local Mine = Base:extend({ name = "mine", config = { ... } })
--   function Mine:buildTree() ... end       -- e.g. a danger branch above the orders
--   function Mine:posture(c, w) ... end     -- may call Base.posture(self, c, w)
-- Hooks: buildTree, follow, stay, sit, hide, goto (the order actions),
-- onAbort (an order action was interrupted), posture, windowDecision,
-- onOrder, decide, beforeTree, tone, MOOD_RULES / updateMood (COA/domain/Mood). A behaviour keeps no state of its own: the state lives on
-- the child (c), so one behaviour serves any number of children.
--
-- The snapshot (w) and intent formats are described in COA/domain/Child.lua.

require "COA/domain/Geo"
require "COA/domain/Mood"
require "COA/domain/Hope"
require "COA/domain/Tiredness"
require "COA/domain/Lines"
require "COA/domain/bt/BT"
require "COA/domain/behaviors/Care"
require "COA/domain/behaviors/Search"
local Geo = COA.Domain.Geo
local Mood = COA.Domain.Mood
local Hope = COA.Domain.Hope
local Tiredness = COA.Domain.Tiredness
local Lines = COA.Domain.Lines
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}

local Base = { name = "basic" }
for k, v in pairs(COA.Domain.Behaviors.Care) do Base[k] = v end -- first aid
for k, v in pairs(COA.Domain.Behaviors.Search) do Base[k] = v end -- looking for something

Base.config = {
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
  windowMemoryMs = 15000,       -- follow through a window the player used this recently
  windowClimbTimeoutMs = 10000, -- not through by then: give up on that window
  panicThreshold = 50, -- panic at or above this counts as panicked
  -- Eating and drinking (the game's hunger and thirst: 0..1, 0 is full)
  eatAtHunger = 0.25,       -- this hungry (the game's "Hungry"), with food on him, he eats...
  drinkAtThirst = 0.2,      -- ...this thirsty, with a drink, he drinks...
  eatPortion = 1,           -- ...this much of the food (1: all of it)...
  drinkPortion = 0.5,       -- ...this much of the container...
  consumeCooldownMs = 60000,-- ...at most this often, each
  sickFromMealHours = 6,    -- feeling sick, he blames what he ate up to this many game hours before
  -- First aid (COA/domain/behaviors/Care)
  treatTiles = 2.2,         -- he bandages the player from this close...
  treatReachTiles = 3.5,    -- ...goes on while they stay within this...
  treatTries = 3,           -- ...at most this many times, when it is cut short (the player left)...
  treatSettleMs = 1500,     -- ...which he knows this long after his hands stopped...
  treatGiveUpMs = 30000,    -- ...and gives up when he is not there by then
  -- Looking for something in the house (COA/domain/behaviors/Search)
  searchLookMs = 2500,      -- he looks into each container this long
  -- Events that wake the mind (COA/domain/Wakeups)
  manyZombies = 10,         -- more zombies than this...
  manyZombiesRange = 20,    -- ...within this many tiles of him...
  manyZombiesRearm = 5,     -- ...and again only once they are down to this
  hurtMinDrop = 5,          -- health lost (of 100) that counts as hurt...
  hurtCooldownMs = 60000,   -- ...told at most this often (the player and he, each)
  noiseVolume = 0.7,        -- asleep, a TV or a radio this loud (0..1) within hearBroadcastTiles wakes him...
  noiseAgainMs = 300000,    -- ...at most this often...
  hurtWakesTiles = 15,      -- ...and so does the player, hurt this close
  absenceTiles = 40,        -- the player farther than this...
  absenceHours = 2,         -- ...for this many game hours is a long time away...
  backTiles = 10,           -- ...until they are this close again
  -- The player clears zombies out (COA/domain/Clearing)
  clearingKills = 3,        -- this many killed...
  clearingGapMs = 60000,    -- ...with no longer than this between two, is one time
  clearingUsedTo = 4,       -- from this many times on, he is used to it
  -- His alert as a tone (Base:tone): calm below toneUneasy, then...
  toneUneasy = 15,
  toneScared = 50,
  tonePanicked = 80,
  -- What he notices, and when he remarks on it (COA/domain/Senses)
  noticeTiles = 10,         -- he sees how the player looks from this close
  weaponMinDamage = 0.6,    -- a weapon does this much (a pen: 0.1, a knife: 0.6 and up, an axe: 1.5)
  weaponFamiliarMs = 1800000, -- a weapon is news again when he has not seen it this long
  bloodMin = 0.15,          -- blood on the player (0..1, over the whole body) that he notices...
  bloodStep = 0.15,         -- ...and this much more is news again...
  bloodLots = 0.5,          -- ...from this on, it is a lot
  drunkTipsy = 30,          -- the player's intoxication (0..100) that shows (the game's "Inebriated")...
  drunkVery = 50,           -- ...and that he calls drunk ("Plastered")
  thunderMemoryMs = 20000,  -- a clap of thunder is worth a remark this long
  coldBelow = 3,            -- degrees C where he is: cold
  weatherAgainHours = 6,    -- thunder, rain or cold is news again after this many game hours without
  -- How tired he is, 0..100, where the template's MOOD_RULES have it (COA/domain/Tiredness)
  wakeHour = 7,             -- up at this hour of the day
  tiredPerHour = 5,         -- each game hour awake tires him this much...
  restPerHourBed = 8,       -- ...and each one asleep takes this much off, in a bed...
  restPerHourSeat = 6,      -- ...on a chair or a couch...
  restPerHourGround = 5,    -- ...or on the ground
  tiredAt = 70,             -- from this on he says he is tired
  needAgainHours = 4,       -- hungry, thirsty or tired still: said again after this many game hours
  wokeUpMinHours = 0.5,     -- waking up by himself is worth a word after this many game hours asleep
  musingEveryHours = 3,     -- a thought of his own crosses his mind this often (game hours)
  hearBroadcastTiles = 8,   -- he follows what a TV or a radio says from this close...
  broadcastLines = 5,       -- ...and may remark on it every this many lines
  broadcastKeepLines = 8,   -- the last lines he heard, kept for the mind...
  broadcastKeepMs = 180000, -- ...this long
  -- What raises his alert, where the template's MOOD_RULES have it (COA/domain/Mood)
  thunderAlert = 6,         -- a clap of thunder: this much...
  thunderAlertMax = 45,     -- ...up to this
  -- His hope, 0..100 (COA/domain/Hope): what wears it down, where the template's MOOD_RULES have it...
  hopeZombiesPerHour = 2,   -- with zombies in sight, this much a game hour...
  hopeBodiesPerHour = 1,    -- ...with dead bodies in sight, this much more...
  hopeSeenPerDay = 10,      -- ...both together this much a day at most (24 game hours)
  hopePastimePerHour = 2,   -- ...and what brings it back: reading or a show on TV, this much a game hour...
  hopePastimePerDay = 10,   -- ...this much a day at most
  hopeRatingMin = -5,       -- what his mind makes of a talk, or of what he hears on TV: from this...
  hopeRatingMax = 10,       -- ...to this...
  hopeTalkMs = 120000,      -- ...for all of a talk (quiet this long, the next is another)...
  hopeRatingsPerDay = 20,   -- ...and this much a day at most, up, and as much down
  comforts = {              -- what the player can do to comfort him: the hope it gives, and the chance it stops his crying
    hug = { hope = 4, calms = 1 },
    tears = { hope = 3, calms = 0.7 },
    pat = { hope = 2, calms = 0.4 },
  },
  hopeComfortPerDay = 10,   -- ...this much hope a day at most
  comfortLineMs = 20000,    -- he (or his mind) has something to say to it at most this often
  lowHope = 30,             -- his spirits (Hope.spirits): low below this...
  highHope = 60,            -- ...high from this on, mid between
  hopeSmallTalk = { low = 0.3, mid = 1, high = 1.5 }, -- the odds of small talk (the minor reactions), times this
  reactions = {
    treated_player = { quietMs = 0, cooldownMs = 0, keepMs = 60000, -- you asked: he answers
                       chance = { calm = 1, uneasy = 1, scared = 1, panicked = 1 } },
    was_treated = { quietMs = 3000, cooldownMs = 90000, keepMs = 300000,
                    chance = { calm = 1, uneasy = 1, scared = 0.6 } },
    player_wounded = { quietMs = 2000, cooldownMs = 90000, keepMs = 300000,
                       chance = { calm = 1, uneasy = 1, scared = 0.6 } },
    player_bloody = { quietMs = 3000, cooldownMs = 90000, keepMs = 300000,
                      chance = { calm = 0.9, uneasy = 0.8, scared = 0.3 } },
    player_drunk = { quietMs = 3000, cooldownMs = 90000, keepMs = 300000,
                     chance = { calm = 0.9, uneasy = 0.7 } },
    own_needs = { quietMs = 5000, cooldownMs = 90000, keepMs = 600000,
                  chance = { calm = 1, uneasy = 0.8 } },
    feeling_sick = { quietMs = 5000, cooldownMs = 90000, keepMs = 600000,
                     chance = { calm = 1, uneasy = 1, scared = 0.6 } },
    weather = { minor = true, quietMs = 1500, cooldownMs = 90000, keepMs = 60000,
                chance = { calm = 0.5, uneasy = 0.6, scared = 0.3 } },
    musing = { minor = true, quietMs = 5000, cooldownMs = 90000, keepMs = 600000,
               chance = { calm = 0.7 } },
    woke_up = { minor = true, quietMs = 3000, cooldownMs = 90000, keepMs = 300000,
                chance = { calm = 1, uneasy = 0.5 } },
    got_supplies = { minor = true, quietMs = 3000, cooldownMs = 90000, keepMs = 60000,
                     chance = { calm = 0.5, uneasy = 0.2 } },
    heard_broadcast = { minor = true, quietMs = 0, cooldownMs = 90000, keepMs = 60000,
                        chance = { calm = 0.6, uneasy = 0.4 } },
    belongings = { quietMs = 3000, cooldownMs = 0, keepMs = 300000,
                   chance = { calm = 1, uneasy = 1 } },
    player_armed = { minor = true, quietMs = 2000, cooldownMs = 90000, keepMs = 60000,
                     chance = { calm = 0.6, uneasy = 0.8, scared = 0.3 } },
    player_outfit = { minor = true, quietMs = 4000, cooldownMs = 90000, keepMs = 60000,
                      chance = { calm = 0.7, uneasy = 0.3 } },
  },
}

-- What he says, by moment: a line or a list to pick from (COA/domain/Lines).
Base.LINES = {
  stuckFollowing = { "I can't get through!", "Wait, I'm stuck!" },
  stuckGoing = { "I can't get there.", "There's no way through." },
  unheard = { "Huh?", "What?", "...", "Did you say something?" },  -- talked to, but no mind to answer
  lookAt = { "Hm? What is it?", "What am I looking at?", "I don't see anything." }, -- shown something, no mind to see it
  noHome = { "We don't have a home.", "Home? What home?" },
  avoidArea = { "We said we'd stay away from {place}.", "Isn't this {place}?" }, -- {place}: the area's name
  -- Events that wake the mind, when no mind answers (COA/domain/Wakeups)
  zombiesMany = { "There's so many of them...", "That's a lot of zombies." },
  playerHurt = { "Are you okay?!", "You're bleeding!" },
  childHurt = { "Ow! It hurts!", "Ow..." },
  sawMom_turned = { "That was my mom...", "She didn't know me. She didn't even know me." },
  sawMom_dead = { "Mom... Mom!", "No. No, no, no. Mom..." },
  sicknessHurts = { "I feel really bad...", "I don't feel good at all." }, -- being sick costs him health
  playerBitten = { "Is that... a bite?", "Did one of them bite you?!" },
  playerBack = { "You came back!", "You were gone so long." },
  fightOver = { "Is it over?", "Are they gone?" }, -- safe again after zombies
  fightOver_first = { "Did you... kill them all?", "Whoa. You got them." }, -- ...the player cleared them out
  fightOver_again = { "You're clearing them out again?", "Again? Did you get them all?" },
  fightOver_used_to_it = { "Clearing them out again. Okay.", "Oh, you're at it again. How many this time?" },
  tooLoud = { "It's too loud! I was sleeping.", "Can you turn that down? I can't sleep." }, -- a TV or a radio woke him
  noFood = { "I don't have anything to eat.", "There's nothing to eat." },
  noDrink = { "I don't have anything to drink.", "I've got nothing to drink." },
  -- What he carries, and will not have (COA/domain/Pantry)
  bad_rotten = { "Ew, it's gone bad.", "I'm not eating that, it's rotten." },
  bad_raw = { "This is raw!", "I can't eat that raw. Can you cook it?" },
  bad_closed = { "I can't open this.", "Can you open this for me?" },
  bad_frozen = { "It's frozen solid.", "It's like a rock. It has to thaw first." },
  bad_burnt = { "It's all burnt.", "I'm not eating that, it's black." },
  bad_poison = { "That's poison!", "I'm not touching that. It's poison." },
  bad_tainted = { "This water's gross.", "I'm not drinking that. It'd make me sick." },
  bad_inedible = { "You can't eat that like this.", "I can't just eat that." },
  caught = { "I wasn't doing anything!", "Uh... it's not what it looks like.", "Just five more minutes?" },
  nothingOn = { "There's nothing on.", "Every channel is boring.", "Ugh. Nothing on TV." },
  -- He looked for something for the player, and no mind to tell it ({item}, {container})
  searchOver_found = { "Found it! {item}, in the {container}.", "There's {item} in the {container}!" },
  searchOver_not_found = { "I looked everywhere. It's not here.", "I can't find any." },
  searchOver_not_inside = { "Look where? There's nothing here.", "Where am I supposed to look?" },
  searchOver_scared = { "I don't want to go looking now!", "No! What if there's one in there?" },
  -- What he notices, by tone, when no mind answers (COA/domain/Senses)
  playerArmed_calm = { "Whoa. Where'd you get that?", "Do you know how to use that?", "{weapon}. Cool." },
  playerArmed_uneasy = { "Are we going to need that?", "Is something out there?" },
  playerArmed_scared = { "Stay close to me, okay?", "Please don't miss." },
  playerOutfit_calm = { "You look different.", "Did you change?", "That looks kind of funny on you." },
  playerOutfit_uneasy = { "Oh. It's just you.", "I almost didn't recognize you." },
  wasTreated_calm = { "Thanks.", "That feels better.", "Ow. Thanks." },
  wasTreated_uneasy = { "Thanks. Can we go now?", "It still hurts a little." },
  wasTreated_scared = { "Am I going to be okay?", "It hurts..." },
  playerWounded_calm = { "You're bleeding.", "Does it hurt?", "You should put something on that." },
  playerWounded_uneasy = { "You're bleeding...", "That looks bad." },
  playerWounded_scared = { "You're bleeding!", "Please don't die." },
  playerBloody_calm = { "Is that your blood?", "You've got blood on you.", "Eww. You need to wash." },
  playerBloody_uneasy = { "Is that... yours?", "There's blood on you." },
  playerBloody_scared = { "There's so much blood...", "Whose blood is that?" },
  playerDrunk_tipsy_calm = { "You smell funny.", "Have you been drinking?" },
  playerDrunk_tipsy_uneasy = { "Don't drink that stuff now.", "Are you okay to walk?" },
  playerDrunk_drunk_calm = { "You're drunk.", "Why are you talking like that?" },
  playerDrunk_drunk_uneasy = { "Stop drinking. Please.", "I don't like it when you're like this." },
  ownNeeds_thirsty_calm = { "I'm thirsty.", "Is there anything to drink?" },
  ownNeeds_thirsty_uneasy = { "I'm really thirsty.", "My mouth's all dry." },
  ownNeeds_hungry_calm = { "I'm hungry.", "Is there anything to eat?" },
  ownNeeds_hungry_uneasy = { "My tummy hurts. I'm hungry.", "When do we eat?" },
  ownNeeds_tired_calm = { "I'm tired.", "Can we sleep soon?" },
  ownNeeds_tired_uneasy = { "Can we stop somewhere? I'm tired.", "I can't keep my eyes open..." },
  feelingSick_queasy_calm = { "My tummy feels funny.", "I don't feel so good." },
  feelingSick_queasy_uneasy = { "I feel a bit sick.", "My stomach hurts." },
  feelingSick_queasy_scared = { "I feel sick...", "My tummy..." },
  feelingSick_sick_calm = { "I think I'm going to throw up.", "I feel sick. Can we sit down?" },
  feelingSick_sick_uneasy = { "I'm really sick.", "Can we stop? I'm sick." },
  feelingSick_sick_scared = { "I'm sick... don't leave me.", "I'm going to throw up." },
  feelingSick_awful_calm = { "I feel awful.", "Everything hurts. I'm so sick." },
  feelingSick_awful_uneasy = { "I need help. I'm so sick.", "I can't... I feel awful." },
  feelingSick_awful_scared = { "Am I dying?", "Help me..." },
  wokeUp_bed_calm = { "Mmh... I'm up.", "I had a weird dream.", "Is there breakfast?" },
  wokeUp_bed_uneasy = { "Did I miss anything?", "Is everything okay?" },
  wokeUp_seat_calm = { "Ow. My neck.", "I slept sitting up." },
  wokeUp_seat_uneasy = { "How long was I asleep?", "I didn't mean to fall asleep." },
  wokeUp_ground_calm = { "The floor is so hard.", "My back hurts." },
  wokeUp_ground_uneasy = { "Are we still safe here?", "I'm cold. Did you sleep?" },
  gotSupplies_got = { "I got some.", "Okay, I've got some now." }, -- told to see to his water himself...
  gotSupplies_none = { "There isn't any.", "There's nothing left." },
  gotSupplies_got_calm = { "I helped myself.", "There. All set." }, -- ...or of his own accord
  gotSupplies_got_uneasy = { "I took some. Just in case.", "We should save some." },
  heardBroadcast_tv_calm = { "I like this one.", "Is this a rerun?" },
  heardBroadcast_tv_uneasy = { "Can they hear the TV from outside?", "Maybe turn it down a little." },
  heardBroadcast_radio_calm = { "Who's that talking?", "Do you think they can hear us too?" },
  heardBroadcast_radio_uneasy = { "Turn it down, they'll hear.", "I don't like how they sound." },
  weather_thunder_calm = { "I don't like thunder.", "Did you hear that?" },
  weather_thunder_uneasy = { "That was close...", "I hate thunder." },
  weather_thunder_scared = { "Make it stop!", "Can we go inside? Please?" },
  weather_rain_calm = { "It's raining.", "We're going to get wet." },
  weather_rain_uneasy = { "I can't hear anything with this rain.", "Great. Rain." },
  weather_rain_scared = { "I can't hear them in the rain...", "Let's get inside." },
  weather_cold_calm = { "I'm cold.", "Brrr." },
  weather_cold_uneasy = { "It's freezing out here.", "Can we go somewhere warm?" },
  weather_cold_scared = { "I'm c-cold...", "I'm shivering." },
  comforted_hug = { "...Thanks.", "Don't let go yet.", "You're squishing me." },
  comforted_tears = { "I'm okay. I'm okay.", "Sorry.", "It's nothing." },
  comforted_pat = { "Hey, my hair!", "I'm not a dog.", "Heh." },
  musing_world_calm = { "Do you think they know they're dead?", "Why did it have to happen here?" },
  musing_before_calm = { "I miss pizza.", "I never thought I'd miss school." },
  musing_player_calm = { "What did you want to be when you were little?", "Were you ever scared of the dark?" },
  musing_future_calm = { "When it's over, I want a dog.", "Do you think other kids are out there?" },
  musing_here_calm = { "I wonder who used to live around here.", "It's so quiet without cars." },
  musing_silly_calm = { "Zombies would be terrible at hide and seek.", "If I had a tank, I'd drive it to the beach." },
}

-- How treating the player went: the same words in every tone.
for outcome, said in pairs({
  done = { "There. All done.", "Is it better now?", "I did it! Don't move it too much." },
  no_wound = { "Where does it hurt?", "I don't see anything to bandage." },
  no_bandage = { "We don't have any bandages.", "I need something to bandage it with." },
  scared = { "I can't! Not now!", "My hands are shaking..." },
  gave_up = { "You have to hold still!", "I can't do it like this." },
}) do
  for _, tone in ipairs({ "calm", "uneasy", "scared", "panicked" }) do
    Base.LINES["treatedPlayer_" .. outcome .. "_" .. tone] = said
  end
end

-- A new behaviour based on this one: spec = { name, config, LINES, ... }.
-- Its config and LINES add to (and override) this one's.
function Base:extend(spec)
  spec = spec or {}
  spec.super = self
  spec.config = spec.config or {}
  spec.LINES = setmetatable(spec.LINES or {}, { __index = self.LINES })
  return setmetatable(spec, { __index = self })
end

-- The settings for a child: base first, then each extension down to this one.
function Base:configFor()
  local cfg = self.super and self.super:configFor() or {}
  for k, v in pairs(self.config) do cfg[k] = v end -- extend() gives each its own config
  return cfg
end

-- Orders changed: reset what the old orders were doing.
function Base:onOrder(c, o)
  c.pendingStop = o.kind == "stay" or o.kind == "sit" or o.kind == "hide"
  c.pendingGoto = o.kind == "goto"
  c.gotoStartedWalking = false
  c.lastTarget = nil
  c.repathAt = 0
  c.attempt = 0
  c.pauseUntil = 0
  c.progress = nil
  c.climbing = nil      -- the window he is climbing through after the player
  c.avoidedWindow = nil -- the window climb he decided against
  if o.kind ~= "follow" and o.kind ~= "stay" then c.treating = nil end -- he is to go elsewhere
  c.searching = nil
end

-- How panicked he is, for decisions: his own alert or the game's panic,
-- whichever is higher.
function Base:panic(c, w)
  return math.max(c.moodData.alert, w.child.panic or 0)
end

function Base:isPanicked(c, w)
  return self:panic(c, w) >= c.cfg.panicThreshold
end

-- His alert as a tone of voice, for what he remarks on (COA/domain/Senses):
-- "calm" | "uneasy" | "scared" | "panicked"; nil: busy, no remarks now.
function Base:tone(c, w)
  local alert, cfg = self:panic(c, w), c.cfg
  if alert >= cfg.tonePanicked then return "panicked" end
  if alert >= cfg.toneScared then return "scared" end
  return alert >= cfg.toneUneasy and "uneasy" or "calm"
end

-- Before the tree each tick, after the mood: react to what just happened
-- (e.g. injuries). The basic child does not.
function Base:beforeTree(c, w) end

-- After the tree each tick: what came of it (e.g. he has just woken up). The basic
-- child has nothing to tell.
function Base:afterTree(c, w) end

-- Which mood rules apply. The basic child: none rise his alert (it only decays),
-- and he does not tire (he never sleeps).
Base.MOOD_RULES = { sightings = false, damage = false, hardship = false, thunder = false, tires = false, hope = false }

function Base:updateMood(c, w)
  Mood.update(c.moodData, w, self.MOOD_RULES, c.cfg)
  if self.MOOD_RULES.tires then Tiredness.update(c.tired, w, c.sleeping, c.cfg) end
end

-- Is he doing something that lifts his spirits? The basic child has no pastimes.
function Base:pastime(c, w, intent) return false end

-- "low", "mid" or "high" (COA/domain/Hope).
function Base:spirits(c) return Hope.spirits(c.moodData, c.cfg) end

-- The odds of small talk in that tone, times this. High spirits show only when he is calm.
function Base:smallTalk(c, tone)
  local spirits = self:spirits(c)
  if spirits == "high" and tone ~= "calm" then spirits = "mid" end
  return c.cfg.hopeSmallTalk[spirits]
end

-- The orders a behaviour handles, each by the method of the same name.
Base.ORDERS = { "follow", "stay", "sit", "hide", "goto", "home" }

-- The tree, built once per behaviour (a template has its own), keyed by the
-- behaviour table itself.
local trees = {}
function Base:tree()
  local t = trees[self]
  if not t then
    t = self:buildTree()
    trees[self] = t
  end
  return t
end

-- The basic child has no reflexes: just first aid, errands and his orders.
function Base:buildTree()
  return BT.priority(self.name, { self:careNode(), self:searchNode(), self:ordersNode() })
end

-- One action per kind of orders, switched on the child's current orders.
function Base:ordersNode()
  local branches = {}
  for _, kind in ipairs(self.ORDERS) do branches[kind] = self:orderAction(kind) end
  return BT.switch("orders", function(c) return c.ord.kind end, branches)
end

-- An order action runs as long as the orders stand. When something more
-- urgent interrupts it, onAbort lets it start cleanly when it comes back.
function Base:orderAction(kind)
  local behavior = self
  return BT.action(kind,
    function(c, w, intent)
      behavior[kind](behavior, c, w, intent)
      return BT.RUNNING
    end,
    function(c) behavior:onAbort(c, kind) end)
end

-- An order action was interrupted: what it was doing starts over.
function Base:onAbort(c, kind)
  c.lastTarget = nil
  c.repathAt = 0
  c.progress = nil
  c.running = false
  c.climbing = nil
end

-- One tick: what does he intend to do? Nodes fill in the intent; a posture
-- they did not set comes from posture().
function Base:decide(c, w)
  if w.child.dead then return { gait = "walk", posture = "stand" } end
  self:updateMood(c, w)
  self:beforeTree(c, w)
  local intent = { gait = "walk", say = c.sayNext }
  c.sayNext = nil
  c.running = c.running and c.ord.kind == "follow"
  BT.run(self:tree(), c, w, intent)
  if not intent.posture then intent.posture = self:posture(c, w) end
  if intent.posture ~= "sit" and intent.posture ~= "sleep" then c.stance = intent.posture else c.stance = "stand" end
  c.sleeping = intent.posture == "sleep" and (intent.on and intent.on.kind or "ground") or nil -- what he sleeps on
  if self.MOOD_RULES.hope then Hope.update(c.moodData, w, self:pastime(c, w, intent), c.cfg) end
  self:afterTree(c, w)
  self:needs(c, w, intent)
  return intent
end

-- Eating and drinking. w.child.pantry = { foods = { { id, name, bad } },
-- drinks = { { id, name, bad } } } (what he carries). Thirst first; one at a time;
-- each at most every consumeCooldownMs. Told to (Child:eatNow), now (that
-- one, if told which), or he says he has nothing. Never
-- what is bad for him (COA/domain/Pantry): he says why, unasked once for each.
-- Not while panicked (unless told).
function Base:needs(c, w, intent)
  local want, wantItem = c.wantNow, c.wantItem
  c.wantNow, c.wantItem = nil, nil
  local p = w.child.pantry
  if not p then return end
  if not want and self:isPanicked(c, w) then return end
  c.nextConsume, c.refused = c.nextConsume or {}, c.refused or {}
  local cfg = c.cfg
  local function try(kind, list, level, at, portion, none)
    local told = want == kind
    if not told and ((level or 0) < at or w.now < (c.nextConsume[kind] or 0)) then return false end
    local pick, no
    for _, item in ipairs(list or {}) do
      if told and wantItem and item.id ~= wantItem then -- told to have another one
      elseif not item.bad then pick = pick or item
      elseif told or not c.refused[item.id] then no = no or item end
    end
    c.nextConsume[kind] = w.now + cfg.consumeCooldownMs
    if pick then
      intent.consume = { kind = kind, id = pick.id, portion = portion }
      if kind == "eat" then c.lastMeal = { name = pick.name, hours = w.hours } end
      return true
    end
    if no then c.refused[no.id] = true end
    if no or told then intent.say = intent.say or Lines.pick(c, no and "bad_" .. no.bad or none) end
    return false
  end
  if try("drink", p.drinks, w.child.thirst, cfg.drinkAtThirst, cfg.drinkPortion, "noDrink") then return end
  try("eat", p.foods, w.child.hunger, cfg.eatAtHunger, cfg.eatPortion, "noFood")
end

-- Is that something he does for his own needs (cautious_smart: Supplies)? The basic
-- child does nothing for them by himself.
function Base:isSupply(name) return false end

-- Posture. Following: the player's stance. Staying: whatever he was in.
function Base:posture(c, w)
  local kind = c.ord.kind
  if kind == "sit" then return "sit" end
  if kind == "hide" then return "crouch" end
  if kind == "follow" then return w.player.sneaking and "crouch" or "stand" end
  return c.stance or "stand"
end

-- Climb after the player through this window? "climb" | "avoid". The basic
-- child does not check.
function Base:windowDecision(c, w, win)
  return "climb"
end

-- Orders -------------------------------------------------------------------

local function stopOnce(c, intent)
  if c.pendingStop then
    c.pendingStop = false
    intent.move = { kind = "stop" }
  end
end

function Base:stay(c, w, intent) stopOnce(c, intent) end
function Base:sit(c, w, intent) stopOnce(c, intent) end
function Base:hide(c, w, intent) stopOnce(c, intent) end

function Base:follow(c, w, intent)
  local dist = Geo.dist(w.player.x, w.player.y, w.child.x, w.child.y)
  local otherFloor = math.floor(w.player.z) ~= math.floor(w.child.z)
  intent.gait = self:followGait(c, dist)
  local windowMove, climbing = self:windowMove(c, w)
  if climbing then
    intent.move = windowMove
    return
  end
  local target = c.lastTarget or Geo.tileOf(w.player)
  local move, gaveUp = self:unstuck(c, w, { kind = "approach", x = target.x, y = target.y, z = target.z })
  if gaveUp then
    intent.say = Lines.pick(c, "stuckFollowing")
    c.pauseUntil = w.now + c.cfg.stuckPauseMs
    c.lastTarget = nil
    c.repathAt = 0
  end
  intent.move = move or self:followMove(c, w, dist, otherFloor)
end

-- "goto" is a Lua keyword, so the handler is looked up by name.
Base["goto"] = function(self, c, w, intent)
  local o = c.ord
  local move, gaveUp = self:unstuck(c, w, { kind = "goto", x = o.x, y = o.y, z = o.z })
  if gaveUp then
    intent.say = Lines.pick(c, "stuckGoing")
    c:order({ kind = "stay" })
    c.pendingStop = false -- the stop goes out now
  end
  intent.move = move or self:gotoMove(c, w)
  if o.run then intent.gait = "run" end
end

-- "Home": a goto to his home's spot (it ends in staying there). Without a
-- home he says so and stays. run: in a hurry.
function Base:home(c, w, intent)
  local h = w.places and w.places.home
  if not h then
    intent.say = Lines.pick(c, "noHome")
    c:order({ kind = "stay" })
    return
  end
  c:order({ kind = "goto", x = h.x, y = h.y, z = h.z, run = c.ord.run })
end

-- Mechanics ------------------------------------------------------------------

-- A move that sets off somewhere: progress is measured from here.
function Base:startedMoving(c, w)
  c.progress = { x = w.child.x, y = w.child.y, at = w.now }
end

-- While walking: no progress for stuckMs means stuck. Retry with the next
-- square (attempt 1..stuckAttempts), then give up. Returns a move (or nil),
-- and true when he gave up.
function Base:unstuck(c, w, target)
  local cfg, ch = c.cfg, w.child
  if not ch.walking or not c.progress then
    c.progress = { x = ch.x, y = ch.y, at = w.now } -- time only counts while walking
    return nil
  end
  if Geo.dist(ch.x, ch.y, c.progress.x, c.progress.y) >= cfg.stuckMinMove then
    c.attempt = 0
    c.progress = { x = ch.x, y = ch.y, at = w.now }
    return nil
  end
  if w.now - c.progress.at < cfg.stuckMs then return nil end
  if c.attempt < cfg.stuckAttempts then
    c.attempt = c.attempt + 1
    self:startedMoving(c, w)
    return { kind = target.kind, x = target.x, y = target.y, z = target.z, attempt = c.attempt }
  end
  c.attempt = 0
  c.progress = nil
  return { kind = "stop" }, true
end

function Base:followMove(c, w, dist, otherFloor)
  local cfg = c.cfg
  if w.now < c.pauseUntil then return nil end
  if dist > cfg.followStart or otherFloor then
    if w.now < c.repathAt then return nil end
    c.repathAt = w.now + cfg.repathMs
    local target = Geo.tileOf(w.player)
    if Geo.sameTile(target, c.lastTarget) and w.child.walking then return nil end
    c.lastTarget = target
    c.attempt = 0
    self:startedMoving(c, w)
    return { kind = "approach", x = target.x, y = target.y, z = target.z }
  end
  if dist <= cfg.followStop and w.child.walking then return { kind = "stop" } end
  return nil
end

-- Running to catch up, with some slack so he does not flip every step.
function Base:followGait(c, dist)
  if dist > c.cfg.runStart then
    c.running = true
  elseif dist < c.cfg.runStop then
    c.running = false
  end
  return c.running and "run" or "walk"
end

function Base:gotoMove(c, w)
  local o = c.ord
  if c.pendingGoto then
    c.pendingGoto = false
    c.gotoIssuedAt = w.now
    self:startedMoving(c, w)
    return { kind = "goto", x = o.x, y = o.y, z = o.z }
  end
  if w.child.walking then
    c.gotoStartedWalking = true
  elseif c.gotoStartedWalking or w.now - c.gotoIssuedAt >= c.cfg.gotoGiveUpMs then
    c:order({ kind = "stay" })
    c.pendingStop = false -- he is already standing still
  end
  return nil
end

-- Following through a window the player climbed. Returns the move (or nil),
-- and true while a climb is under way (nothing else moves him then).
function Base:windowMove(c, w)
  local climbing = c.climbing
  if climbing then
    local through = Geo.sideOf(climbing, w.child) == climbing.toSide
    if through or w.now - climbing.startedAt >= c.cfg.windowClimbTimeoutMs then
      if not through then c.avoidedWindow = climbing.key end
      c.climbing = nil
      c.lastTarget = nil
      c.repathAt = 0
      return nil, false
    end
    return nil, true
  end
  local win = w.player.lastWindow
  if not win or w.now - win.at > c.cfg.windowMemoryMs then return nil, false end
  if math.floor(w.child.z) ~= win.z or math.floor(w.player.z) ~= win.z then return nil, false end
  local toSide = Geo.sideOf(win, w.player)
  if Geo.sideOf(win, w.child) == toSide then return nil, false end
  local key = Geo.windowKey(win)
  if c.avoidedWindow == key then return nil, false end
  if self:windowDecision(c, w, win) ~= "climb" then
    c.avoidedWindow = key
    return nil, false
  end
  c.climbing = { x = win.x, y = win.y, z = win.z, north = win.north, key = key,
                 toSide = toSide, startedAt = w.now }
  self:startedMoving(c, w)
  return { kind = "climbWindow", x = win.x, y = win.y, z = win.z, north = win.north }, true
end

COA.Domain.Behaviors.Base = Base
return Base
