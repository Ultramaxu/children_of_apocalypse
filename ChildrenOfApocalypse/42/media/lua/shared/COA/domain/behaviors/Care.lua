-- COA/domain/behaviors/Care.lua
-- First aid between him and the player: a part of every behaviour (Base mixes
-- it in). Two branches, above his orders and below his reflexes:
--   cared for   the player checks or treats him (w.child.cared): he stands still; "hug":
--               and hugs back
--   treating    asked to (Child:treatPlayer), he goes to the player and
--               bandages a wound (COA/domain/FirstAid): c.treating = {
--                 part?, any?,   -- which wound (FirstAid.pick)
--                 since,         -- set off at; nil: starts (over) next tick
--                 repathAt, target, -- on his way
--                 wound, idleAt, -- at it; idleAt: his hands stopped
--                 tries }
-- He tells how it went, once, as news: treated_player { outcome = "done" |
-- "no_wound" | "no_bandage" | "scared" | "gave_up", where? = the body part }.

require "COA/domain/Geo"
require "COA/domain/FirstAid"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local FirstAid = COA.Domain.FirstAid
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}

local Care = {}

function Care:careNode()
  local me = self
  return BT.priority("care", {
    BT.guard("cared for?", function(_, w) return w.child.cared end,
      BT.action("hold still", function(_, w, intent)
        intent.posture = "stand"
        if w.child.cared == "hug" then intent.anim = "hug" end
        if w.child.walking then intent.move = { kind = "stop" } end
        return BT.RUNNING
      end)),
    BT.guard("treating?", function(c) return c.treating ~= nil end,
      BT.action("treat",
        function(c, w, intent) return me:treat(c, w, intent) end,
        function(c) me:treatLater(c) end)),
  })
end

-- Interrupted (danger, or the player treats him): he starts over after it.
function Care:treatLater(c)
  local t = c.treating
  if t then c.treating = { part = t.part, any = t.any, tries = t.tries } end
end

local function treated(c, outcome, where)
  c.treating = nil
  c.news = c.news or {}
  table.insert(c.news, { type = "treated_player", data = { outcome = outcome, where = where } })
  return BT.SUCCESS
end

local function besidePlayer(c, w)
  local p, ch = w.player, w.child
  return p.seen and math.floor(p.z) == math.floor(ch.z) and Geo.dist(p.x, p.y, ch.x, ch.y) <= c.cfg.treatTiles
end

-- Is he still at it? The game's action ends a little before the bandage shows.
local function busy(t, w, cfg)
  if w.child.walking then -- any action of his, not just walking
    t.idleAt = nil
    return true
  end
  t.idleAt = t.idleAt or w.now
  return w.now - t.idleAt < cfg.treatSettleMs
end

function Care:treat(c, w, intent)
  local t, cfg = c.treating, c.cfg
  intent.posture = "stand"
  if not t.since then
    t.since, t.repathAt = w.now, 0
    c.attempt, c.progress = 0, nil
  end
  if t.wound then
    local now = FirstAid.at(w.player.wounds, t.wound.index)
    if not now or now.bandaged then return treated(c, "done", t.wound.part) end
    if busy(t, w, cfg) then return BT.RUNNING end
    t.wound, t.idleAt, t.tries = nil, nil, t.tries + 1
    if t.tries >= cfg.treatTries then return treated(c, "gave_up", now.part) end
  end
  if self:isPanicked(c, w) then return treated(c, "scared") end
  local wound = FirstAid.pick(w.player.wounds, t)
  if not wound then return treated(c, "no_wound") end
  local bandage, from = FirstAid.bandage(w.firstAid)
  if not bandage then return treated(c, "no_bandage", wound.part) end
  if w.now - t.since >= cfg.treatGiveUpMs then return treated(c, "gave_up", wound.part) end
  if not besidePlayer(c, w) then return self:goTreat(c, w, intent, wound) end
  if w.child.walking then
    intent.move = { kind = "stop" }
  else
    intent.treat = { index = wound.index, id = bandage.id, from = from, reach = cfg.treatReachTiles }
    t.wound = wound
  end
  return BT.RUNNING
end

-- Walk up to the player, as when following.
function Care:goTreat(c, w, intent, wound)
  local t, target = c.treating, Geo.tileOf(w.player)
  local move, gaveUp = self:unstuck(c, w, { kind = "approach", x = target.x, y = target.y, z = target.z })
  intent.move = move
  if gaveUp then return treated(c, "gave_up", wound.part) end
  if move or w.now < t.repathAt or (w.child.walking and Geo.sameTile(target, t.target)) then return BT.RUNNING end
  t.repathAt, t.target = w.now + c.cfg.repathMs, target
  self:startedMoving(c, w)
  intent.move = { kind = "approach", x = target.x, y = target.y, z = target.z }
  return BT.RUNNING
end

COA.Domain.Behaviors.Care = Care
return Care
