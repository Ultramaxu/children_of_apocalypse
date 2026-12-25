-- COA/domain/behaviors/cautious_smart/HomeLife.lua
-- cautious_smart, home life: staying inside his home (its layout known, w.home),
-- he lives there (the "at home?" branch of stay, CautiousSmart.lua):
--   a zombie about   hides in the house, crouched           (hideAtHome)
--   talked to        comes to the player, and stays beside them   (converse)
--   night, or too tired to stay up
--                    sleeps in the nearest bed, or with none
--                    on the nearest chair or couch           (sleepTime, needsNap, sleep)
--   otherwise        one activity after another: roam to another room, look
--                    out of a window, sit, read, watch TV, see what the
--                    player is up to                        (homeActivityTick)
-- To the player he also goes out, near the house (playerNear); c.out: he did, so
-- out there it is still home life, and it takes him back in.
-- Which activity: what his mind chose (c.wish, Child:wishFor: the player asked,
-- or he felt like it), else the dice. A wish lasts longer, keeps him up at
-- night, and is taken up again after danger. Now and then, before the dice, he
-- has time to himself: news free_time, for his mind to choose.
-- Before the dice too: what he needs himself, water and food (Supplies).
-- A talk (Child:talkedTo) only pauses what he does: after it he goes back to it.
-- He sits on the house's seats and sleeps in its beds, else on a seat with a back
-- (intent.on); with none, on the ground.
-- House rules (COA/domain/HouseRules) forbid or favour activities and set
-- his bedtime; whether he keeps them is Obedience's. The odds change with his
-- spirits (Spirits).

require "COA/domain/Geo"
require "COA/domain/Places"
require "COA/domain/HouseRules"
require "COA/domain/Hours"
require "COA/domain/Lines"
require "COA/domain/Television"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Places = COA.Domain.Places
local HouseRules = COA.Domain.HouseRules
local since = COA.Domain.Hours.since
local Lines = COA.Domain.Lines
local Television = COA.Domain.Television
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local HomeLife = {}

local function inside(w) return Places.atHome(w.places, w.child.x, w.child.y) end

function HomeLife:livesHere(c, w)
  return w.home ~= nil and w.places.home ~= nil and (c.out or inside(w))
end

function HomeLife:homeLifeTree()
  local me = self
  -- An action by method names (methods of any part, looked up on the behaviour).
  local function act(name, tick, abort)
    return BT.action(name, function(c, w, intent, st) return me[tick](me, c, w, intent, st) end,
      function(c, st) if abort then me[abort](me, c, st) end end)
  end
  return BT.priority("home life", {
    BT.guard("a zombie about?", function(c, w) return me:perceivesZombie(c, w) or me:isPanicked(c, w) end,
      act("hide in the house", "hideAtHome")),
    BT.guard("talking?", function(c, w) return me:inTalk(c, w) end, act("talk", "converse")),
    BT.guard("time to sleep?", function(c, w) return (me:sleepTime(c, w) or me:needsNap(c, w)) and not me:upForWish(c) end,
      act("sleep", "sleep", "endActivity")),
    act("an activity", "homeActivityTick", "leaveActivity"),
  })
end

local function tileOf(w)
  return math.floor(w.child.x), math.floor(w.child.y), math.floor(w.child.z)
end

function HomeLife:hideAtHome(c, w, intent, st)
  c.homeActivity = "hide"
  if not inside(w) then -- out with the player: home first
    intent.gait, intent.posture = "run", "stand"
    if not st.homeAt or (not w.child.walking and w.now - st.homeAt >= c.cfg.gotoGiveUpMs) then
      local h = w.places.home
      st.homeAt = w.now
      intent.move = { kind = "goto", x = h.x, y = h.y, z = h.z }
    end
    return BT.RUNNING
  end
  intent.posture = "crouch"
  if not st.hiding then
    st.hiding = true
    local x, y, z = tileOf(w)
    intent.move = { kind = "hide", x = x, y = y, z = z, radius = c.cfg.stayRadius }
  end
  return BT.RUNNING
end

-- Is the player where he may go to them: in the house, or by day near it?
function HomeLife:playerNear(c, w)
  local p = w.player
  if Places.atHome(w.places, p.x, p.y) then return true end
  return Places.pastHome(w.places, p.x, p.y) <= c.cfg.seePlayerTiles
    and not Places.avoidAt(w.places, p.x, p.y) and not self:sleepTime(c, w)
end

-- One tick beside the player: to them if they are away (as when following), and
-- there, facing them. Returns the move, or nil.
function HomeLife:besidePlayer(c, w, intent, st)
  local p, ch = w.player, w.child
  local first = not st.beside
  if first then
    st.beside = true
    c.lastTarget, c.repathAt, c.pauseUntil, c.progress = nil, 0, 0, nil
  end
  if not Places.atHome(w.places, p.x, p.y) then
    c.out = true
    local o, h = c.ord, w.places.home
    if not o.x then o.x, o.y, o.z = h.x, h.y, h.z end -- saved: he comes back, whatever happens
  end
  local dist = p.seen and Geo.dist(p.x, p.y, ch.x, ch.y) or math.huge -- behind a wall is not beside
  local target = c.lastTarget or Geo.tileOf(p)
  local move, gaveUp = self:unstuck(c, w, { kind = "approach", x = target.x, y = target.y, z = target.z })
  if gaveUp then c.pauseUntil, c.lastTarget = w.now + c.cfg.stuckPauseMs, nil end
  move = move or self:followMove(c, w, dist, math.floor(p.z) ~= math.floor(ch.z))
  if first and not move and ch.walking then move = { kind = "stop" } end
  intent.move, intent.face = move, { x = p.x, y = p.y }
  intent.posture = p.sneaking and "crouch" or "stand"
  return move
end

-- The player talks to him, near enough. Not when he was told, in this talk, to do
-- something: he is at that, or in bed. Told to keep in (no see_player), he does not go out.
function HomeLife:inTalk(c, w)
  if not c:talking(w.now) or c.talk.toBed or (c.wish and c.talk.wish == c.wish) or not self:playerNear(c, w) then
    return false
  end
  return Places.atHome(w.places, w.player.x, w.player.y)
    or not HouseRules.forbidding(w.houseRules, "see_player", nil, w.hour)
end

-- One tick of a talk: beside the player. If he sat there already, in front of the
-- TV or with a book, he stays seated, until they walk off.
function HomeLife:converse(c, w, intent, st)
  c.pausing = nil
  if not st.beside then
    c.pausing = { at = w.now, x = w.child.x, y = w.child.y, z = w.child.z } -- for leaveActivity, this tick
    st.sitting, st.on = c.posturedAs == "sit", c.posturedOn
  end
  local move = self:besidePlayer(c, w, intent, st)
  if move and move.kind == "approach" then st.sitting = false end
  if st.sitting then intent.posture, intent.on = "sit", st.on end
  c.homeActivity = st.sitting and c.paused and c.paused.st.name or "talk"
  return BT.RUNNING
end

-- Interrupted: by a talk, he keeps it for after (resume); by anything else, it is over.
function HomeLife:leaveActivity(c, st)
  st.filling = nil -- at the tap (Supplies): he does it over
  if st.food then st.food.at = nil end -- and opens the container again
  if c.pausing then
    c.paused = { st = st, from = c.pausing }
  else
    self:endActivity(c, st)
  end
end

-- Night: from bedtime to wake time. A bedtime rule he breaks (rolled once a
-- night) keeps him up a while longer (c.late).
function HomeLife:sleepTime(c, w)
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

-- Too tired to stay up, though it is not night (after a bad one, say): until he is
-- rested. Not while he stays up past his bedtime.
function HomeLife:needsNap(c, w)
  local tired = c:tiredness() or 0
  if tired >= c.cfg.napAt then c.napping = true elseif tired <= c.cfg.napUntil then c.napping = nil end
  return c.napping and not c.late
end

-- Something his mind chose keeps him up.
function HomeLife:upForWish(c)
  return c.wish ~= nil and c.wish.name ~= "sleep"
end

-- Up past a bedtime rule? The rule, or nil.
function HomeLife:stayingUpLate(c, w)
  local l = c.late
  return l and l.rule and w.hour ~= nil and l.hours > 0 and l or nil
end

local HERE = { sit = true, read = true, sleep = true, get_food = true } -- these he can do, or start, where he is

-- The seat to watch that TV from: in its room, in front of it, near enough, and
-- not looking away; the nearest. nil: none.
local function tvSeat(c, seats, tv)
  local fx, fy = (tv.spotX or tv.x) - tv.x, (tv.spotY or tv.y) - tv.y -- where it looks
  local best, bestD
  for _, s in ipairs(seats or {}) do
    local dx, dy = s.x - tv.x, s.y - tv.y
    local d = Geo.dist(s.x, s.y, tv.x, tv.y)
    local looksAtIt = not s.faceX or s.faceX * dx + s.faceY * dy < 0
    if s.room == tv.room and s.z == tv.z and d <= c.cfg.tvSeatTiles and dx * fx + dy * fy > 0 and looksAtIt
      and (not bestD or d < bestD) then
      best, bestD = s, d
    end
  end
  return best
end

-- The seats he can sleep on: with a back.
local function toSleepOn(seats)
  local out = {}
  for _, s in ipairs(seats or {}) do if s.back then out[#out + 1] = s end end
  return out
end

-- Where he can do each activity: name -> { target, ... }.
-- A target: { x, y, z, room?, on?, face?, device?, playing? }; or the player,
-- { player = true }. tap: where the water is. on: "seat" or "bed", what stands there to get on.
function HomeLife:homeTargets(c, w)
  local h = w.home
  local function spots(list, f)
    local out = {}
    for _, e in ipairs(list or {}) do out[#out + 1] = f(e) end
    return out
  end
  local function furniture(kind)
    return function(e) return { x = e.x, y = e.y, z = e.z, room = e.room, on = kind } end
  end
  local seats = spots(h.seats, furniture("seat"))
  local targets = {
    roam = {}, tv = {}, tv_off = {}, get_food = {}, sit = seats, read = seats, sleep = spots(h.beds, furniture("bed")),
    see_player = self:playerNear(c, w) and { { player = true, room = "" } } or {}, -- in no room of the house
    window = spots(h.windows, function(e)
      return { x = e.x, y = e.y, z = e.z, room = e.room, face = { x = e.faceX, y = e.faceY } } end),
  }
  targets.get_water = spots(h.water, function(e)
    return { x = e.spotX, y = e.spotY, z = e.z, room = e.room, tap = { x = e.x, y = e.y, z = e.z } } end)
  for _, s in ipairs(spots(toSleepOn(h.seats), furniture("seat"))) do targets.sleep[#targets.sleep + 1] = s end
  for _, r in ipairs(h.rooms or {}) do
    if r.name ~= w.child.room then targets.roam[#targets.roam + 1] = { x = r.x, y = r.y, z = r.z, room = r.name } end
  end
  for _, tv in ipairs(h.tvs or {}) do
    local function at(x, y, on)
      return { x = x, y = y, z = tv.z, room = tv.room, on = on, playing = tv.on,
               face = { x = tv.x + 0.5, y = tv.y + 0.5 }, device = { kind = "tv", x = tv.x, y = tv.y, z = tv.z } }
    end
    local spot, seat = at(tv.spotX or tv.x, tv.spotY or tv.y), tvSeat(c, h.seats, tv)
    if tv.powered ~= false then targets.tv[#targets.tv + 1] = seat and at(seat.x, seat.y, "seat") or spot end
    if tv.on then targets.tv_off[#targets.tv_off + 1] = spot end
  end
  return targets
end

-- What there is to do, for the mind (Child:homeChoices); nil: not at home.
function HomeLife:homeChoices(c, w)
  if not self:livesHere(c, w) then return nil end
  local targets, tvs = self:homeTargets(c, w), {}
  local out = { activities = {}, rooms = {} }
  for _, name in ipairs({ "get_food", "get_water", "read", "roam", "see_player", "sit", "sleep", "tv", "window" }) do
    if HERE[name] or name == "roam" or #targets[name] > 0 then out.activities[#out.activities + 1] = name end
  end
  local seen = {}
  for _, r in ipairs(w.home.rooms) do
    if not seen[r.name] then
      seen[r.name] = true
      out.rooms[#out.rooms + 1] = r.name
    end
  end
  table.sort(out.rooms)
  for _, tv in ipairs(w.home.tvs) do if tv.powered ~= false then tvs[#tvs + 1] = tv end end
  out.tvs = Television.forMind(tvs)
  return out
end

-- The nearest target on his floor (any, else); nil: there is none.
function HomeLife:nearestTo(w, list)
  local best, bestD
  for _, t in ipairs(list) do
    local d = Geo.dist(t.x, t.y, w.child.x, w.child.y) + (t.z == math.floor(w.child.z) and 0 or 1000)
    if not bestD or d < bestD then best, bestD = t, d end
  end
  return best
end

local function anyOf(c, list)
  return list[math.min(#list, math.floor(c.random() * #list) + 1)]
end

-- What his mind chose, as an option (homeOptions'); nil: there is no place for it.
-- In the room he is to do it in, if it has one; the TV that is on, if one is; to
-- sleep, a bed before a seat; for water, the nearest tap, not in a room he is to keep
-- out of.
function HomeLife:wishOption(c, w)
  local wish = c.wish
  local list = self:homeTargets(c, w)[wish.name]
  local function only(keep)
    local some = {}
    for _, t in ipairs(list) do if keep(t) then some[#some + 1] = t end end
    if #some > 0 then list = some end
    return #some > 0
  end
  local found = wish.room and only(function(t) return string.lower(t.room):find(string.lower(wish.room), 1, true) end)
  if wish.name == "roam" and wish.room and not found then list = {} end -- he is there
  only(function(t) return t.playing or t.on == "bed" end)
  local supply = self:isSupply(wish.name)
  if supply then only(function(t) return not HouseRules.forbidding(w.houseRules, nil, t.room, w.hour) end) end
  local target = supply and self:nearestTo(w, list) or anyOf(c, list)
  if not target and not HERE[wish.name] and wish.name ~= "roam" then return nil end
  local room = target and target.room or w.child.room
  return { name = wish.name, target = target, breaking = HouseRules.forbidding(w.houseRules, wish.name, room, w.hour) }
end

-- What he could do, with the odds: { name, target?, weight, breaking? }.
-- No target: where he is.
function HomeLife:homeOptions(c, w)
  local hour, rules = w.hour, w.houseRules
  local targets = self:homeTargets(c, w)
  local options = {}
  for _, a in ipairs(c.cfg.homeActivities) do
    local target = anyOf(c, targets[a.name] or {})
    if target or HERE[a.name] then
      local room = target and target.room or w.child.room
      local rule = HouseRules.forbidding(rules, a.name, room, hour)
      if not rule or not self:keeps(c, rule) then
        local weight = a.weight * (HouseRules.prefers(rules, a.name, hour) and c.cfg.preferBoost or self:oddsOf(c, a.name))
        options[#options + 1] = { name = a.name, target = target, weight = weight, breaking = rule }
      end
    end
  end
  return options
end

function HomeLife:pickHome(c, w)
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
  tv_off = { posture = "stand" },
  see_player = { posture = "stand" },
  get_water = { posture = "stand" },
  get_food = { posture = "stand" },
  sleep = { posture = "sleep" },
}

-- Off to its target. Returns the move.
function HomeLife:setOff(st, w)
  st.phase, st.issuedAt, st.started = "going", w.now, false
  return { kind = "goto", x = st.target.x, y = st.target.y, z = st.target.z }
end

-- Start an activity: walk to its target, if any; out of the house with none, home.
function HomeLife:begin(st, w, option)
  st.name, st.target, st.breaking = option.name, option.target, option.breaking
  if not st.target and not inside(w) then
    local h = w.places.home
    st.target = { x = h.x, y = h.y, z = h.z }
  end
  if st.target and not st.target.player then return self:setOff(st, w) end
  st.phase = "arrived"
  return w.child.walking and { kind = "stop" } or nil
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

-- How he works the TV he is at: on, channel, volume (left out: as it is).
local function work(st, how)
  local d = st.target.device
  how.kind, how.x, how.y, how.z = d.kind, d.x, d.y, d.z
  return how
end

-- Turn on the TV, and find something on: the channel his mind asked for, else
-- what is on now, else any with something on. One that was on already is
-- someone else's: he leaves it as it is, unless his mind chose to watch.
function HomeLife:tuneTv(c, w, st, tv)
  local wish = st.wish or {}
  local on = not tv.on
  st.turnedOn = st.turnedOn or on
  if on then c.myTv = st.target.device end -- his to turn off, at bedtime at the latest
  st.asked = wish.channel and Television.named(tv, wish.channel)
  st.mine = (st.turnedOn or st.wish ~= nil) and not st.asked and not tv.tape
  local current, channel = Television.current(tv), st.asked
  if st.mine and not (current and current.showing) then channel = Television.somethingOn(tv, c.random()) end
  if channel == current then channel = nil end
  if on or channel or wish.volume then
    return work(st, { on = on or nil, channel = channel and channel.channel, volume = Television.VOLUMES[wish.volume or ""] })
  end
  return nil
end

-- One tick of watching TV. True: he is done with it (nothing on anywhere, or
-- someone turned it off).
function HomeLife:watchTv(c, w, intent, st)
  local tv = Television.at(w.home.tvs, st.target.device) or {}
  if not st.zapAt then
    intent.device = self:tuneTv(c, w, st, tv)
    st.zapAt = w.now + c.cfg.tvZapMs
    return false
  end
  if w.now < st.zapAt then return false end
  st.zapAt = w.now + c.cfg.tvZapMs
  if tv.on == false then
    st.turnedOn, c.myTv = false, nil
    return true
  end
  local current = Television.current(tv)
  if not st.mine or not current or current.showing then return false end
  local other = Television.somethingOn(tv, c.random())
  if other then
    intent.device = work(st, { channel = other.channel })
    return false
  end
  intent.say = Lines.pick(c, "nothingOn")
  return true
end

-- Going from the TV: off, if it was he who turned it on, and the player is not
-- there watching.
function HomeLife:leaveTv(c, w, intent, st)
  if st.turnedOn and not self:playerSees(c, w) then
    intent.device = work(st, { on = false })
    c.myTv = nil
  end
end

-- His posture for that activity, and what he is on.
local function settle(c, intent, st)
  local how, t = DOING[st.name] or DOING.idle, st.target
  intent.posture = how.posture
  if t and t.on then intent.on = { kind = t.on, x = t.x, y = t.y, z = t.z } end
  c.homePosture, c.homeOn = intent.posture, intent.on
  return how
end

-- One tick of doing it: posture, face, the TV; seen breaking a rule? True: he
-- is done with it before its time.
function HomeLife:doing(c, w, intent, st)
  intent.anim = settle(c, intent, st).anim
  local t = st.target
  if t and t.face then intent.face = { x = t.face.x, y = t.face.y } end
  self:watchCaught(c, w, st, st.breaking, st.name)
  if st.name == "see_player" then
    self:besidePlayer(c, w, intent, st)
    return not self:playerNear(c, w)
  end
  if st.name == "tv" then return self:watchTv(c, w, intent, st) end
  if st.name == "get_water" then return self:getWater(c, w, intent, st) end
  if st.name == "get_food" then return self:getFood(c, w, intent, st) end
  if st.name == "tv_off" then
    intent.device = work(st, { on = false })
    return true
  end
  return false
end

-- How long it lasts, from now: longer when his mind chose it.
function HomeLife:lasting(c, w, st)
  local cfg = c.cfg
  if self:isSupply(st.name) then return math.huge end -- that ends by itself
  local min, max = cfg.homeActivityMinMs, cfg.homeActivityMaxMs
  if st.wish then min, max = cfg.chosenMinMs, cfg.chosenMaxMs end
  return w.now + min + c.random() * (max - min)
end

-- His mind chose something new: he drops what he is doing for it. Watching TV,
-- and it is TV: he goes on, on the channel he wants now.
function HomeLife:takeUpWish(c, w, intent, st)
  local wish = c.wish
  if wish.name == "tv" and st.name == "tv" and st.phase == "doing" and not wish.room then
    st.wish, st.zapAt = wish, nil
    st.untilT = self:lasting(c, w, st)
    return
  end
  if wish.name ~= "tv_off" then self:leaveTv(c, w, intent, st) end
  self:endActivity(c, st)
  for k in pairs(st) do st[k] = nil end
end

-- Time to himself: what he does next is his mind's to choose, if it will; the
-- dice choose meanwhile. Not as he gets up (c.sleeping: until just now): that is news
-- of its own, woke_up.
function HomeLife:freeTime(c, w)
  if c.sleeping then return end
  if not w.hours or (c.freeAt and w.hours - c.freeAt < c.cfg.freeTimeEveryHours) then return end
  c.freeAt = w.hours
  self:news(c, "free_time", {})
end

-- The next activity: his mind's, else by the dice.
function HomeLife:nextActivity(c, w, st)
  local option = c.wish and self:wishOption(c, w)
  if not option then
    c.wish = nil -- none, or the house has no place for it
    option = self:pickHome(c, w)
    self:freeTime(c, w)
  end
  st.wish = c.wish
  c.homeActivity = option.name
  return self:begin(st, w, option)
end

-- After a talk: back to what he was doing, for the time it had left. Returns the
-- move there, if he left the place.
function HomeLife:resume(c, w, st)
  local from = c.paused.from
  for k, v in pairs(c.paused.st) do st[k] = v end
  c.paused = nil
  st.left = st.untilT and st.untilT - from.at
  if st.phase == "doing" and Geo.sameTile(Geo.tileOf(w.child), Geo.tileOf(from)) then
    st.untilT = w.now + st.left
    return nil
  end
  return self:begin(st, w, st)
end

function HomeLife:homeActivityTick(c, w, intent, st)
  c.pausing = nil
  if c.paused then intent.move = self:resume(c, w, st) end
  local late = self:stayingUpLate(c, w)
  if late then self:watchCaught(c, w, late, late.rule, "sleep") end
  self:seeToNeeds(c, w)
  if st.name and c.wish and st.wish ~= c.wish then self:takeUpWish(c, w, intent, st) end
  if not st.name then
    intent.move = self:nextActivity(c, w, st)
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
    st.untilT = st.left and w.now + st.left or self:lasting(c, w, st)
  end
  local done = w.now >= st.untilT
  if done then
    settle(c, intent, st)
  else
    done = self:doing(c, w, intent, st)
  end
  if not done then return BT.RUNNING end
  if st.name == "tv" then self:leaveTv(c, w, intent, st) end
  if st.wish then
    if c.talk and c.talk.wish == st.wish then c.talk = nil end -- told to in a talk: that ended it
    c.wish = nil
  end
  self:endActivity(c, st)
  return BT.SUCCESS
end

-- The TV he turned on and left on, for him to turn off before bed; nil: none, or the
-- player is watching it.
function HomeLife:tvToTurnOff(c, w)
  local tv, p = c.myTv and Television.at(w.home.tvs, c.myTv), w.player
  c.myTv = nil
  if not tv or not tv.on then return nil end
  local watched = math.floor(p.z) == tv.z and Geo.dist(p.x, p.y, tv.x, tv.y) <= c.cfg.tvSeatTiles
  return not watched and tv or nil
end

-- The nearest of these, to get on as kind; nil: there is none.
function HomeLife:furnitureFor(w, list, kind)
  local best = self:nearestTo(w, list or {})
  return best and { x = best.x, y = best.y, z = best.z, on = kind }
end

-- Night, or a nap: to a bed, and sleep there; with none, on a seat with a back; with
-- none either, where he is.
function HomeLife:sleep(c, w, intent, st)
  c.homeActivity = "sleep"
  if c.wish then -- it was to sleep (upForWish)
    if c.talk and c.talk.wish == c.wish then c.talk.toBed = true end
    c.wish = nil
  end
  if c.paused then -- what he was at when a talk came: not for tomorrow
    self:endActivity(c, c.paused.st)
    c.paused = nil
  end
  local tv = self:tvToTurnOff(c, w)
  if tv then
    c.wish = { name = "tv_off", room = tv.room } -- that first (upForWish)
    intent.posture = "stand"
    return BT.RUNNING
  end
  local late = c.late
  if late and late.rule and not late.caught and not late.told then -- he stayed up, unseen
    late.told = true
    self:news(c, "rule_secret", { id = late.rule.id, rule = late.rule.text, activity = "sleep" })
  end
  if not st.name then
    local target = self:furnitureFor(w, w.home.beds, "bed") or self:furnitureFor(w, toSleepOn(w.home.seats), "seat")
    intent.move = self:begin(st, w, { name = "sleep", target = target })
  end
  if st.phase == "going" then
    intent.posture = "stand"
    if not going(c, w, st) then return BT.RUNNING end
    st.phase = "doing"
  end
  settle(c, intent, st)
  return BT.RUNNING
end

COA.Domain.Behaviors.CautiousSmartParts.HomeLife = HomeLife
return HomeLife
