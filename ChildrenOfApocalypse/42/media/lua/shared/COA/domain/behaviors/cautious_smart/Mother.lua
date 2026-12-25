-- COA/domain/behaviors/cautious_smart/Mother.lua
-- cautious_smart, his mom: one zombie is her (w.mom, COA/app/MomService). The first time
-- he sees her he freezes: for a few seconds he only stands there, muttering, whatever
-- comes at him and whatever he is told. A wound, or a zombie almost on him, ends it.
-- Then he runs like from any other. Seeing her dead comes once too.
--   c.shock      { untilAt, mutterAt, x, y } while he is frozen; (x, y): where he saw her
--   c.momAliveAt when he last saw her walk
--   c.grieves    he is to cry, once it is safe (Crying)
-- News: met_mom {} (he has seen her: it is not to happen again), then, once he can speak,
-- saw_mom { seen = "turned" }; saw_mom { seen = "dead", how = "killed" | "found", by_player? }.
-- What it costs his hope is no part of a day's share (Hope.lose).

require "COA/domain/Geo"
require "COA/domain/Hope"
require "COA/domain/Lines"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Hope = COA.Domain.Hope
local Lines = COA.Domain.Lines
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Mother = {}

-- Each tick, before the tree.
function Mother:noticeMom(c, w)
  local mom, cfg = w.mom, c.cfg
  if not mom or not mom.seen or w.child.asleep then return end
  if Geo.dist(mom.x, mom.y, w.child.x, w.child.y) > cfg.momSightTiles then return end
  if mom.dead then
    if mom.mourned then return end
    c.shock, c.grieves = nil, true
    Hope.lose(c.moodData, cfg.hopeMomDead)
    local killed = c.momAliveAt ~= nil and w.now - c.momAliveAt <= cfg.momKilledMs
    self:news(c, "saw_mom", { seen = "dead", how = killed and "killed" or "found", by_player = mom.byPlayer or nil })
    return
  end
  c.momAliveAt = w.now
  if c.shock then c.shock.x, c.shock.y = mom.x, mom.y end
  if mom.met then return end
  c.shock = { untilAt = w.now + cfg.momFreezeMs, mutterAt = w.now, x = mom.x, y = mom.y }
  c.grieves = true
  Hope.lose(c.moodData, cfg.hopeMomTurned)
  self:news(c, "met_mom", {})
end

function Mother:frozenNode()
  local me = self
  return BT.guard("frozen?", function(c, w) return me:isFrozen(c, w) end,
    BT.action("freeze", function(c, w, intent) return me:freeze(c, w, intent) end))
end

function Mother:isFrozen(c, w)
  if not c.shock then return false end
  local _, d = Geo.nearestZombie(w)
  if w.now < c.shock.untilAt and #w.child.hurt == 0 and not (d and d <= c.cfg.momBreakTiles) then return true end
  c.shock = nil
  self:news(c, "saw_mom", { seen = "turned" })
  return false
end

function Mother:freeze(c, w, intent)
  local shock = c.shock
  intent.posture, intent.face = "stand", { x = shock.x, y = shock.y }
  if w.child.walking then intent.move = { kind = "stop" } end
  if w.now >= shock.mutterAt then
    shock.mutterAt = w.now + c.cfg.momMutterMs
    intent.say = Lines.pick(c, "momFrozen")
  end
  return BT.RUNNING
end

COA.Domain.Behaviors.CautiousSmartParts.Mother = Mother
return Mother
