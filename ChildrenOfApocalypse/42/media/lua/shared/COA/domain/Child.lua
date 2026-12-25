-- COA/domain/Child.lua
-- A child: his orders and state. What he does with them is up to his
-- behaviour (COA/domain/behaviors/*): Base, the basic child, unless a template
-- says otherwise (COA/domain/Templates). Pure Lua: it never calls Project
-- Zomboid, so it runs (and is tested) outside the game: lua5.1 tests/run.lua
--
-- Hexagonal layout:
--   in:  orders (follow, stay, sit, hide, goto, home) from the player or the mind,
--        and a world snapshot each tick (the WorldPort contract below)
--   out: an intent (the BodyPort contract below) for the body adapter to carry out
--
-- WorldPort snapshot (plain tables, no game objects):
--   { now = ms,
--     hours,                                         -- the game's world age in hours
--     hour,                                          -- the hour of the day, 0..24
--     player = { x, y, z, sneaking, health,          -- health: 0..100
--                seen,                              -- in his line of sight
--                wearing = { { id, name, location, type } },  -- as COA/domain/Belongings' items
--                weapon = nil | { name, gun, damage },  -- in hand (the game's max damage)
--                wounds = { { part, index, bleeding, bitten, bandaged, covered } }, -- COA/domain/FirstAid
--                blood,                             -- on skin and clothes, 0..1
--                drunk,                             -- the game's intoxication, 0..100
--                kills,                             -- zombies, ever
--                lastWindow = nil | { x, y, z, north, safe, at } },
--     child  = { x, y, z, walking, dead, panic,      -- panic: the game's (vanilla) panic
--                hearing,                           -- tiles he hears through walls
--                health,                            -- 0..100
--                wounds,                            -- his, like the player's
--                cared,                             -- the player checks or treats him now; "hug": hugs him
--                room,                              -- the room he is in (lower case), nil outside
--                hunger, thirst,                    -- the game's, 0..1 (0: full)
--                pantry = nil | { foods = { { id, name, bad } }, drinks = { { id, name, bad } }, -- bad: COA/domain/Pantry
--                                 bottles = { { id, name, filled } } }, -- to carry water in; filled: 0..1
--                sick = nil | 0..4, stench,         -- COA/domain/Sickness
--                sickness = nil | { how, ate },     -- how sick he feels (Child:feeling)
--                spirits,                           -- how his hope shows (Child:spirits)
--                getting = nil | "get_water" | "get_food",      -- what he needs and sees to now (Child:getting)
--                lookedFor = { thirsty, hungry },           -- true: he went for it in vain
--                hurt = { { source }, ... },        -- damage this tick: "zombie" | "other"
--                path = { { x, y, z }, ... } },     -- his current path (empty: none yet)
--     firstAid = { his, yours },                      -- bandages (COA/domain/FirstAid)
--     weather = { thunder, raining, temperature },    -- claps since the last tick; degrees C where he is
--     bodies = { { id, x, y, z, seen }, ... },        -- the dead near him; seen: in his line of sight
--     places = { home, avoid },                       -- his places (COA/domain/Places)
--     houseRules = { rules, nextId },                 -- COA/domain/HouseRules
--     home = nil | { rooms = { { name, x, y, z } },   -- his home's layout (home life)
--                    windows = { { x, y, z, faceX, faceY, room } }, -- inside square, and outside
--                    seats = { { x, y, z, room, faceX?, faceY?, back? } }, -- where it looks, as (1, 0);
--                                                    -- back = true: it has one (he can sleep on it)
--                    beds = { { x, y, z, room } },
--                    water = { { x, y, z, spotX, spotY, room } }, -- taps that run, and where to stand
--                    tvs = { ... } },                -- COA/domain/Television
--     house = nil | { spots = { { id, x, y, z, spotX, spotY, what, room } } }, -- while he looks for
--                                                    -- something: the containers of the building he is in,
--                                                    -- and where to stand for each; what: "Fridge"
--     looked = nil | { id, items },                  -- in the container of the last intent.look (COA/domain/Finding)
--     heard = { { text, x, y, z, source, channel, volume } }, -- on a TV or a radio (COA/domain/senses/Broadcast)
--     mom = nil | { id, x, y, z, dead, seen, byPlayer, met, mourned }, -- his mom, in the world (COA/app/MomService):
--                                                    -- alive she is one of the zombies too, with that id; seen: in
--                                                    -- his line of sight; byPlayer: the player killed her;
--                                                    -- met, mourned: he has seen her turned, dead, before
--     zombies = { { id, x, y, z, seen, targetsChild }, ... } } -- living zombies near
--                                                    -- him; seen: in his line of sight;
--                                                    -- targetsChild: it is after him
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
--             | { kind = "flee", x, y, z, anchorX, anchorY, radius, safe? } -- away
--                 from the zombie at (x, y, z), staying within radius of the anchor:
--                 the spot nearest the anchor at least safe tiles from it
--             | { kind = "hide", x, y, z, radius [, avoid] }   -- a hiding spot near the
--                 point: by a wall or some cover if possible, facing out of it
--             | { kind = "wander", x, y, z, radius [, avoid] } -- some free spot near it
--             | { kind = "bolt", x, y, z }            -- run for it: the free spot
--                 nearest to that tile
--             | { kind = "stop" },
--     gait    = "walk" | "run" | "sprint",
--     posture = "stand" | "sit" | "crouch" | "sleep",
--     on      = nil | { kind = "seat" | "bed", x, y, z }, -- sitting or sleeping: on the
--                 furniture standing there; nil: on the ground
--     face    = nil | { x, y },                      -- look towards that point
--     anim    = nil | "read" | "cry" | "hug",        -- something to do with his hands
--     device  = nil | { kind = "tv", x, y, z, on?, channel?, volume? }, -- work it: on or off (true or
--                                                    -- false), that channel, that loud (0..1)
--     look    = nil | id,                            -- open that container (of w.house)
--     take    = nil | { id, items },                 -- those of what he saw in it (item.food)
--     consume = nil | { kind = "eat" | "drink", id, portion }, -- that item of his, that much
--     fill    = nil | { x, y, z, ids, drink },       -- at the tap there: fill those items of his,
--                                                    -- drink = true: after he drank from it
--     treat   = nil | { index, id, from, reach },    -- bandage that wound of the player's with
--                                                    -- that item, from = "his" | "yours",
--                                                    -- while they are within reach (tiles)
--     say     = nil | text }                         -- a speech bubble
--   attempt (1, 2, 3) means "the last try got stuck": use the attempt-th best
--   free square near the target instead of the best one.
--   avoid = { { x, y }, ... }: target tiles already rejected: pick another.

require "COA/domain/Geo"
require "COA/domain/Mood"
require "COA/domain/Hope"
require "COA/domain/Tiredness"
require "COA/domain/Clearing"
require "COA/domain/Sickness"
require "COA/domain/behaviors/Base"
local Geo = COA.Domain.Geo
local Mood = COA.Domain.Mood
local Hope = COA.Domain.Hope
local Tiredness = COA.Domain.Tiredness
local Clearing = COA.Domain.Clearing
local Sickness = COA.Domain.Sickness
local Base = COA.Domain.Behaviors.Base

local Child = {}
Child.__index = Child

-- opts: { template = a behaviour (COA/domain/Templates; default: the basic child),
--         config = overrides of the behaviour's settings,
--         orders = saved orders,
--         mood = saved mood (moodState()),
--         random = function() -> [0, 1) (default math.random, which PZ's Kahlua
--                  does not have: the game injects ZombRandFloat; tests fix it) }
function Child.new(opts)
  opts = opts or {}
  local c = setmetatable({}, Child)
  c.behavior = opts.template or Base
  c.template = c.behavior -- its name shows in the debug panel
  c.random = opts.random or math.random
  if not c.random then error("Child.new needs opts.random: there is no math.random here", 2) end
  c.cfg = c.behavior:configFor()
  for k, v in pairs(opts.config or {}) do c.cfg[k] = v end
  c.running = false
  c.stance = "stand"
  c.moodData = Mood.new(opts.mood)
  c.clearing = Clearing.new(opts.mood and opts.mood.clearings)
  c.tired = Tiredness.new(opts.mood and opts.mood.tired)
  c.wentFor, c.lookedFor = {}, {} -- at home, for his own needs (cautious_smart: Supplies)
  c.sleeping = nil -- what he sleeps on, "bed" | "seat" | "ground"; nil: awake
  c:order(Child.restoreOrders(opts.orders))
  return c
end

-- His mood, to show: { alert, hope, hopeDay?, efficiency, hardshipMs }.
function Child:mood()
  local m = self.moodData
  return { alert = m.alert, hope = m.hope, hopeDay = m.hopeDay, hardshipMs = m.hardshipMs,
           efficiency = Mood.efficiency(m.hardshipMs) }
end

-- What the mind makes of a talk, or of what is on TV: his hope, by that much (COA/domain/Hope).
-- w: the world now (now, hours). Returns how much of it counted.
function Child:rateHope(by, w) return Hope.rate(self.moodData, by, w.now, w.hours, self.cfg) end

-- His hope, by hand (the debug panel).
function Child:setHope(hope) Hope.set(self.moodData, hope) end

-- The player comforts him: how = one of cfg.comforts. It gives him hope, and may stop his
-- crying. Returns how much hope of it counted.
function Child:comfort(how, w)
  local does = self.cfg.comforts[how]
  if self.crying and self.random() < does.calms then self.behavior:cryOver(self, w) end
  return Hope.comfort(self.moodData, does.hope, w.hours, self.cfg)
end

-- Cry now, if he can at all, and it is safe to (the debug panel).
function Child:cry() self.toCry = true end

-- How his hope shows: "low", "mid" or "high" (Base:spirits).
function Child:spirits() return self.behavior:spirits(self) end

-- How tired he is, 0..100 (COA/domain/Tiredness); nil: not known, or he does not tire.
function Child:tiredness() return self.tired.level end

-- How sick he feels, with the world as it is now: { how, ate } (COA/domain/Sickness), or nil.
function Child:feeling(w)
  self.sickness = Sickness.feeling(self.sickness, w, self.lastMeal, self.cfg)
  return self.sickness
end

-- His mood, to save, with how often he has seen the player clear zombies out,
-- and how tired he is.
function Child:moodState()
  local state = Mood.state(self.moodData)
  state.clearings = Clearing.state(self.clearing)
  state.tired = self.tired.level
  return state
end

-- The player clearing zombies out now, or just before (Clearing.now), or nil.
function Child:playerClearing(now)
  return Clearing.now(self.clearing, now, self.cfg)
end

-- Saved orders back to live ones: an unfinished goto becomes stay.
function Child.restoreOrders(saved)
  if not saved or not saved.kind then return { kind = "none" } end
  if saved.kind == "goto" then return { kind = "stay" } end
  return Geo.copy(saved)
end

-- New orders end a talk: he follows them at once; the next word is a new talk.
function Child:order(o)
  self.talk = nil
  self.ord = Geo.copy(o)
  self.behavior:onOrder(self, self.ord)
end

-- The current orders, as a plain table (safe to save).
function Child:orders()
  return Geo.copy(self.ord)
end

-- Eat ("eat") or drink ("drink") now, hungry or not (the mind's eat / drink).
-- id: that one of his foods or drinks (none: whichever).
function Child:eatNow(kind, id)
  self.wantNow, self.wantItem = kind, id
end

-- Bandage a wound of the player's (COA/domain/behaviors/Care). opts: { part =
-- that one, by its name; any = true: hidden ones too, the player shows him }.
function Child:treatPlayer(opts)
  self.treating = { part = opts.part, any = opts.any, tries = 0 }
end

-- Look for something in the building he is in (COA/domain/behaviors/Search).
-- o: { what = in the player's words, words = to know it by, room? = where to look }.
function Child:lookFor(o)
  self.searching = { what = o.what, words = o.words, room = o.room, looked = 0 }
end

-- What he is looking for, for the mind: { what, looked, left = containers to go }, or nil.
function Child:searchState()
  local s = self.searching
  return s and { what = s.what, looked = s.looked, left = s.spots and #s.spots } or nil
end

-- Do that at home, instead of what the dice say (cautious_smart's home life).
-- o: { name = an activity (HouseRules.CHOICES), room?, channel?, volume? }.
function Child:wishFor(o)
  self.wish = Geo.copy(o)
  if self.talk then self.talk.wish = self.wish end
end

-- Is he to be told what containers there are here (w.house), next tick?
function Child:wantsHouse()
  return self.wantHouse == true or self.searching ~= nil and not self.searching.spots
end

-- What he needs and is seeing to now ("get_water", "get_food"), or nil.
function Child:getting()
  local wish = self.wish
  return wish and self.behavior:isSupply(wish.name) and wish.name or nil
end

-- The player says something to him. At home, he comes and stays beside them until
-- neither has said anything for cfg.talkHoldMs (cautious_smart's home life):
--   talk = { at = the last word, wish? = what he was told to do meanwhile (wishFor),
--            toBed? = that was to sleep, and he went }
-- What he is told to do ends it, once done (or new orders: Child:order).
function Child:talkedTo(now)
  if self:talking(now) then self.talk.at = now else self.talk = { at = now } end
end

-- He says something: the talk goes on, if there is one.
function Child:talkGoesOn(now)
  if self:talking(now) then self.talk.at = now end
end

function Child:talking(now)
  return self.talk ~= nil and now - self.talk.at < (self.cfg.talkHoldMs or 0)
end

-- Asleep, and no talk to wake him (one in which he went to bed does not).
function Child:asleep(now)
  return self.sleeping ~= nil and (not self:talking(now) or self.talk.toBed == true)
end

-- Something woke him: he gets up as for a talk, and comes to the player if they are near.
function Child:wake(now)
  self.talk = { at = now }
end

-- What there is to do for him at home, for the mind, or nil: not at home, or
-- his behaviour has no home life.
function Child:homeChoices(w)
  if not self.behavior.homeChoices then return nil end
  return self.behavior:homeChoices(self, w)
end

-- How likely he is to keep a house rule right now (0..1), or nil when his
-- behaviour has no such thing (the basic child). The mind sees it too, as
-- how willing he is to go along with what he is told.
function Child:obedience()
  if not self.behavior.obedience then return nil end
  return self.behavior:obedience(self)
end

-- What happened to him that the game should hear of (e.g. he broke a house
-- rule: { type, data }), since it last asked.
function Child:takeNews()
  local n = self.news or {}
  self.news = {}
  return n
end

-- One tick: what does he intend to do, given the world snapshot?
function Child:decide(w)
  Clearing.update(self.clearing, w, self.cfg)
  self.wantHouse = nil
  return self.behavior:decide(self, w)
end

COA.Domain.Child = Child
return Child
