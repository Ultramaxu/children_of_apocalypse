-- COA/domain/behaviors/cautious_smart/Following.lua
-- cautious_smart, following the player.
--   followLead       the player's lead on crouching (panic may break it)
--   windowDecision   after the player through a window: calm, only a safe
--                    one; panicked (80+), any
--   fightTree        a zombie within reach while following starts a fight
--                    episode: sprint away; targeted, call for help and
--                    escape; while the fight goes on, watch it (looking
--                    behind him now and then); when it is over, ask and
--                    follow again

require "COA/domain/Geo"
require "COA/domain/Lines"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Lines = COA.Domain.Lines
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Following = {}

-- A fight while following ----------------------------------------------------------

local function zombiesOnFloor(w, z)
  local list = {}
  for _, zz in ipairs(w.zombies or {}) do
    if math.floor(zz.z) == math.floor(z) then list[#list + 1] = zz end
  end
  return list
end

-- A zombie within fleeDistance of him (no slack: in a fight he re-assesses).
function Following:closeZombie(c, w)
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
function Following:fightGoesOn(c, w)
  for _, zz in ipairs(zombiesOnFloor(w, w.player.z)) do
    if Geo.dist(zz.x, zz.y, w.player.x, w.player.y) <= c.cfg.fightRadius then return true end
  end
  return false
end

local function behind(w)
  return { x = w.child.x + (w.child.x - w.player.x), y = w.child.y + (w.child.y - w.player.y) }
end

-- Get away from the zombie that came close (at evadeGait, re-aiming every
-- fleeRepathMs, to a spot out of its reach near the player); with evadeCries,
-- crying out as he sets off (at most every scaredCooldownMs).
function Following:sprintAway(c, w, intent, st)
  intent.gait, intent.posture = c.cfg.evadeGait, "stand"
  if not st.cried and c.cfg.evadeCries then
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
                    anchorX = math.floor(w.player.x), anchorY = math.floor(w.player.y), radius = c.cfg.fleeRadius,
                    safe = c.cfg.fleeSafeDistance }
  end
  return BT.RUNNING
end

-- A zombie targets him: with evadeCries, call for help (once a spell); then
-- get away elsewhere if it is within escapeSprintDistance, else take cover
-- where he is.
function Following:escape(c, w, intent, st)
  local zz, d = targetingZombie(w)
  if not c.fight.helped then
    if c.cfg.evadeCries then intent.say = Lines.pick(c, "help") end
    c.fight.helped = true
  end
  st.mode = st.mode or (d <= c.cfg.escapeSprintDistance and "sprint" or "cover")
  if st.mode == "sprint" then
    intent.gait, intent.posture = c.cfg.evadeGait, "stand"
    if w.now >= (st.repathAt or 0) then
      st.repathAt = w.now + c.cfg.fleeRepathMs
      intent.move = { kind = "flee", x = math.floor(zz.x), y = math.floor(zz.y), z = math.floor(zz.z),
                      anchorX = math.floor(w.player.x), anchorY = math.floor(w.player.y), radius = c.cfg.fleeRadius,
                      safe = c.cfg.fleeSafeDistance }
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
function Following:watch(c, w, intent, st)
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

-- No zombies left around the player: wait, and the episode is over (the
-- action fails, so his orders run this tick).
function Following:fightOver(c, w, intent, st)
  intent.posture = "crouch"
  intent.face = { x = w.player.x, y = w.player.y }
  st.since = st.since or w.now
  if w.now - st.since < c.cfg.fightOverWaitMs then return BT.RUNNING end
  self:encounterOver(c, c.fight.startedAt, w.now, c.fight.most)
  c.fight = nil
  return BT.FAILURE
end

-- Safe again: news for the game (the mind may say something about it; with
-- none online, he may remark on it himself: remark, rolled here), and what
-- of it was the player's doing (Child:playerClearing).
function Following:encounterOver(c, startedAt, now, most)
  local data = c:playerClearing(now) or {}
  data.seconds = math.floor((now - (startedAt or now)) / 1000 + 0.5)
  data.zombies, data.remark = most or 0, c.random() < c.cfg.encounterLineChance
  self:news(c, "encounter_over", data)
end

function Following:fightTree()
  local me = self
  local function act(name, fn, abort)
    return BT.action(name, function(c, w, intent, st) return fn(me, c, w, intent, st) end, abort)
  end
  return BT.priority("fight", {
    BT.guard("a zombie within reach?", function(c, w) return me:closeZombie(c, w) end,
      act("sprint away", Following.sprintAway)),
    BT.guard("targeted?", function(c, w) return targetingZombie(w) ~= nil end,
      act("call for help and escape", Following.escape,
        function(c) if c.fight then c.fight.helped = false end end)),
    BT.guard("the fight goes on?", function(c, w) return me:fightGoesOn(c, w) end,
      act("watch", Following.watch)),
    act("is it over?", Following.fightOver),
  })
end

-- Posture ----------------------------------------------------------------------

-- Following: the player's lead. Panicked while the player crouches, a roll
-- every crouchRollMs may make him not follow it (crouchSlipChance).
function Following:followLead(c, w)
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

-- Windows: calm, he checks; panicked, he does not.
function Following:windowDecision(c, w, win)
  if self:isPanicked(c, w) then return "climb" end
  return win.safe and "climb" or "avoid"
end

COA.Domain.Behaviors.CautiousSmartParts.Following = Following
return Following
