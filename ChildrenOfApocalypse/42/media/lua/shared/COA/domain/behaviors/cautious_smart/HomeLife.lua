-- COA/domain/behaviors/cautious_smart/HomeLife.lua
-- cautious_smart, home life: staying inside his home (its layout known, w.home),
-- he lives there (the "at home?" branch of stay, CautiousSmart.lua):
--   a zombie about   hides in the house, crouched           (hideAtHome)
--   night            sleeps by the nearest bed               (sleepTime, sleep)
--   otherwise        one activity after another: roam to another room, look
--                    out of a window, sit, read, watch TV   (homeActivityTick)
-- House rules (COA/domain/HouseRules) forbid or favour activities and set
-- his bedtime; whether he keeps them is Obedience's.

require "COA/domain/Geo"
require "COA/domain/Places"
require "COA/domain/HouseRules"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Places = COA.Domain.Places
local HouseRules = COA.Domain.HouseRules
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local HomeLife = {}

function HomeLife:livesHere(c, w)
  return w.home ~= nil and Places.atHome(w.places, w.child.x, w.child.y)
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
    BT.guard("night?", function(c, w) return me:sleepTime(c, w) end,
      act("sleep", "sleep", "endActivity")),
    act("an activity", "homeActivityTick", "endActivity"),
  })
end

local function tileOf(w)
  return math.floor(w.child.x), math.floor(w.child.y), math.floor(w.child.z)
end

function HomeLife:hideAtHome(c, w, intent, st)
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

-- Up past a bedtime rule? The rule, or nil.
function HomeLife:stayingUpLate(c, w)
  local l = c.late
  return l and l.rule and w.hour ~= nil and l.hours > 0 and l or nil
end

-- What he could do, with the odds: { name, target?, weight, breaking? }.
-- A target: { x, y, z, room?, face?, device? }; none: where he is.
function HomeLife:homeOptions(c, w)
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
function HomeLife:doing(c, w, intent, st)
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

function HomeLife:homeActivityTick(c, w, intent, st)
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
function HomeLife:sleep(c, w, intent, st)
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

COA.Domain.Behaviors.CautiousSmartParts.HomeLife = HomeLife
return HomeLife
