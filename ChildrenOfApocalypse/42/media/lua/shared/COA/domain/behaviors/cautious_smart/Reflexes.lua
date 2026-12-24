-- COA/domain/behaviors/cautious_smart/Reflexes.lua
-- cautious_smart, his reflexes: what he does about danger whatever his orders.
--   perceivesZombie  he hears one (through walls, his floor) or sees one
--   inDanger, flee   a zombie too close: he stands and sprints away, keeping
--                    near his anchor (the player following, else his spot)
--   flightTarget,    hurt by a zombie, he may bolt (hurt-flight): sprint to a
--   bolt             random tile nearby while his panic stays high
--   maybeRunHome     scared while staying or hiding, home close enough: home
-- The tree (CautiousSmart.lua) puts these above his orders.

require "COA/domain/Geo"
require "COA/domain/Lines"
require "COA/domain/Places"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Lines = COA.Domain.Lines
local Places = COA.Domain.Places
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Reflexes = {}

-- Fleeing -------------------------------------------------------------------

-- Where he keeps close to: the player while following, else the point of his
-- orders (or the player, if they have none).
local function anchor(c, w)
  if c.ord.kind ~= "follow" and c.ord.x then return { x = c.ord.x, y = c.ord.y } end
  return { x = w.player.x, y = w.player.y }
end

-- Fleeing: a zombie within fleeDistance, until it is fleeSafeDistance away. Asleep,
-- only one he hears.
function Reflexes:inDanger(c, w)
  local _, d = Geo.nearestZombie(w)
  if not d or (w.child.asleep and not self:perceivesZombie(c, w)) then return false end
  if c.fleeing then return d < c.cfg.fleeSafeDistance end
  return d <= c.cfg.fleeDistance
end

-- Stand up and get away (at evadeGait), re-aiming every fleeRepathMs while it
-- is close, to a spot out of its reach (fleeSafeDistance) near his anchor.
function Reflexes:flee(c, w, intent)
  local cfg = c.cfg
  local z, d = Geo.nearestZombie(w)
  c.fleeing = c.fleeing or { repathAt = 0, startedAt = w.now, most = 0 }
  c.fleeing.lastNow = w.now
  c.fleeing.most = math.max(c.fleeing.most, #(w.zombies or {}))
  intent.gait, intent.posture = cfg.evadeGait, "stand"
  if d <= cfg.fleeDistance and w.now >= c.fleeing.repathAt then
    c.fleeing.repathAt = w.now + cfg.fleeRepathMs
    local a = anchor(c, w)
    intent.move = { kind = "flee", x = math.floor(z.x), y = math.floor(z.y), z = math.floor(z.z),
                    anchorX = math.floor(a.x), anchorY = math.floor(a.y), radius = cfg.fleeRadius,
                    safe = cfg.fleeSafeDistance }
  end
end

-- Fleeing over (safe, or something more urgent took over): the encounter is over.
function Reflexes:fleeOver(c)
  local f = c.fleeing
  c.fleeing = nil
  if f then self:encounterOver(c, f.startedAt, f.lastNow, f.most) end
end

-- Hurt-flight ------------------------------------------------------------------

-- Somewhere random within flightRadius of him.
function Reflexes:flightTarget(c, w)
  local r, ch = c.cfg.flightRadius, w.child
  for _ = 1, 10 do
    local dx, dy = (c.random() * 2 - 1) * r, (c.random() * 2 - 1) * r
    if dx * dx + dy * dy <= r * r then
      return { x = math.floor(ch.x + dx), y = math.floor(ch.y + dy), z = math.floor(ch.z) }
    end
  end
  return { x = math.floor(ch.x), y = math.floor(ch.y), z = math.floor(ch.z) }
end

-- Staying or hiding, scared, home close enough (and not tried just now): home.
function Reflexes:maybeRunHome(c, w)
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
function Reflexes:bolt(c, w, intent, st)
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

-- Perception ------------------------------------------------------------------

-- Does he perceive a zombie? He hears one within his hearing range (vanilla
-- getDetectionRange: through walls, his floor only) or sees one within
-- sightRange (clear line of sight).
function Reflexes:perceivesZombie(c, w)
  local hearing = w.child.hearing or c.cfg.defaultHearing
  for _, z in ipairs(w.zombies or {}) do
    if math.floor(z.z) == math.floor(w.child.z) then
      local d = Geo.dist(z.x, z.y, w.child.x, w.child.y)
      if d <= hearing or (z.seen and d <= c.cfg.sightRange) then return true end
    end
  end
  return false
end

COA.Domain.Behaviors.CautiousSmartParts.Reflexes = Reflexes
return Reflexes
