-- COA/domain/behaviors/cautious_smart/Staying.lua
-- cautious_smart, staying and hiding (away from home: at home, HomeLife).
--   stay   hides near the point, by a wall, then now and then an activity
--          (wander, idle, sit); no wandering while he perceives a zombie.
--          Late at night, very tired, he falls asleep there (sleepsRough)
--   hide   takes cover: the best cover near the point, then stays there
--          crouched (no activities)
-- A path that leaves the radius (or crosses an area to avoid) is rejected
-- and another spot tried (stayPathCheck).

require "COA/domain/Geo"
require "COA/domain/Places"
require "COA/domain/HouseRules"
local Geo = COA.Domain.Geo
local Places = COA.Domain.Places
local HouseRules = COA.Domain.HouseRules

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Staying = {}

-- Staying: hiding and activities ------------------------------------------------

function Staying:activityPeriod(c)
  local cfg = c.cfg
  return cfg.activityMinMs + c.random() * (cfg.activityMaxMs - cfg.activityMinMs)
end

function Staying:pickActivity(c)
  local weights = c.cfg.activityWeights
  local total, sum = 0, 0
  for _, a in ipairs(weights) do total = total + a.weight * self:oddsOf(c, a.name) end
  local r = c.random() * total
  for _, a in ipairs(weights) do
    sum = sum + a.weight * self:oddsOf(c, a.name)
    if r < sum then return a.name end
  end
  return weights[#weights].name
end

-- A move (hide or wander) around the anchor. If he sets off from inside the
-- radius, its path is checked: it must not leave the radius.
function Staying:stayIssue(c, w, kind)
  local o, r = c.ord, c.cfg.stayRadius
  c.pathCheck = { kind = kind, avoid = {}, rejections = 0,
                  inside = Geo.dist(w.child.x, w.child.y, o.x + 0.5, o.y + 0.5) <= r + 0.5 }
  return { kind = kind, x = o.x, y = o.y, z = o.z, radius = r }
end

-- A path that leaves the radius is rejected; he tries another spot (avoiding
-- the rejected ones), and after stayPathAttempts gives up: a wander becomes
-- hiding, a hiding spot becomes staying put.
function Staying:stayPathCheck(c, w)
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
function Staying:hide(c, w, intent)
  anchorOrders(c, w)
  if c.pendingStop or not c.inCover then
    c.pendingStop, c.inCover = false, true
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
  intent.move = self:stayPathCheck(c, w)
end

-- Asleep where he stays, now? At night, when he is very tired; till morning.
-- A zombie about, a scare or a talk wakes him: then he needs less to go back to it.
function Staying:sleepsRough(c, w, alert)
  local cfg = c.cfg
  if not w.hour or not HouseRules.holds({ from = cfg.bedtimeHour, to = cfg.wakeHour }, w.hour) then
    c.sleptRough = nil
    return false
  end
  if alert or self:isPanicked(c, w) or c:talking(w.now) then return false end
  return c.activity == "sleep" or (c:tiredness() or 0) >= (c.sleptRough and cfg.napUntil or cfg.roughSleepAt)
end

-- "Stay here": anchor, hide there, then an activity every so often.
function Staying:stay(c, w, intent)
  anchorOrders(c, w)
  if c.pendingStop or not c.nextActivityAt then
    c.pendingStop = false
    c.activity = "idle"
    c.nextActivityAt = w.now + self:activityPeriod(c)
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
  local alert = self:perceivesZombie(c, w)
  if c.activity == "sleep" then
    if self:sleepsRough(c, w, alert) then return end
    c.activity = "idle"
    c.nextActivityAt = w.now + self:activityPeriod(c)
    intent.move = self:stayIssue(c, w, "hide")
    return
  end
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
  if not w.child.walking and self:sleepsRough(c, w, alert) then
    c.activity, c.sleptRough = "sleep", true
    return
  end
  c.activity = self:pickActivity(c)
  if alert and c.activity == "wander" then c.activity = "idle" end -- not with a zombie about
  c.nextActivityAt = w.now + self:activityPeriod(c)
  -- idle and sit happen at the hiding spot
  intent.move = self:stayIssue(c, w, c.activity == "wander" and "wander" or "hide")
end

COA.Domain.Behaviors.CautiousSmartParts.Staying = Staying
return Staying
