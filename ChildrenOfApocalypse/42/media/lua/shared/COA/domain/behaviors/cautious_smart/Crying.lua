-- COA/domain/behaviors/cautious_smart/Crying.lua
-- cautious_smart, crying: now and then, with nothing wrong, what he has been through
-- catches up with him. Every game hour a chance of it, by his spirits (cfg.cryChance:
-- low, often; mid, seldom; high, never). In the tree it is below danger, first aid
-- and errands, and above his orders.
--   c.crying = { untilAt, sobAt, on }  on: the seat he was on when it began
--   c.grieves    he saw his mom (Mother): as soon as it is safe, whatever the odds
--   c.toCry      he is to cry now, whatever the odds (Child:cry)
--   c.cryRollAt  game hours: the next chance is an hour after this
-- He stops after a while, or comforted (Child:comfort); at once in danger, with new
-- orders, or when the player he follows walks on.

require "COA/domain/Geo"
require "COA/domain/Lines"
require "COA/domain/bt/BT"
local Geo = COA.Domain.Geo
local Lines = COA.Domain.Lines
local BT = COA.Domain.BT

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Crying = {}

function Crying:cryingNode()
  local me = self
  return BT.guard("crying?", function(c, w) return me:cries(c, w) end,
    BT.action("cry", function(c, w, intent) return me:cryTick(c, w, intent) end))
end

local CRY_ORDERS = { none = true, follow = true, stay = true, sit = true }

-- Safe enough to cry, and nowhere to go.
local function mayCry(me, c, w)
  local tone = me:tone(c, w)
  if tone ~= "calm" and tone ~= "uneasy" or me:perceivesZombie(c, w) or not CRY_ORDERS[c.ord.kind] then return false end
  if c.ord.kind ~= "follow" then return true end
  local p, ch = w.player, w.child
  return math.floor(p.z) == math.floor(ch.z) and Geo.dist(p.x, p.y, ch.x, ch.y) <= c.cfg.followStart
end

-- Does it start now? The hour's chance waits until he has nothing else to do.
local function starts(me, c, w)
  local told = c.toCry
  c.toCry = nil
  if told or c.grieves then return mayCry(me, c, w) end
  if not w.hours then return false end
  c.cryRollAt = c.cryRollAt or w.hours
  if w.hours - c.cryRollAt < 1 then return false end
  if w.child.walking or c.wish or c:talking(w.now) or me:tone(c, w) ~= "calm" or not mayCry(me, c, w) then return false end
  c.cryRollAt = w.hours
  return c.random() < c.cfg.cryChance[me:spirits(c)]
end

function Crying:cries(c, w)
  if c.crying then
    if w.now < c.crying.untilAt and mayCry(self, c, w) then return true end
    self:cryOver(c, w)
    return false
  end
  if not starts(self, c, w) then return false end
  local cfg = c.cfg
  c.crying = { untilAt = w.now + cfg.cryMinMs + c.random() * (cfg.cryMaxMs - cfg.cryMinMs), sobAt = w.now,
               on = c.posturedAs == "sit" and c.posturedOn or nil }
  if not c.grieves then self:news(c, "crying", {}) end -- (what he saw is told already)
  c.grieves = nil
  return true
end

function Crying:cryOver(c, w)
  c.crying = nil
  if w.hours then c.cryRollAt = w.hours + c.cfg.cryAgainHours - 1 end
end

function Crying:cryTick(c, w, intent)
  local cry = c.crying
  intent.anim = "cry"
  if c.ord.kind == "follow" then intent.posture = "stand" else intent.posture, intent.on = "sit", cry.on end
  if w.child.walking then intent.move = { kind = "stop" } end
  if w.now >= cry.sobAt then
    cry.sobAt = w.now + c.cfg.crySobMs
    intent.say = intent.say or Lines.pick(c, "sob")
  end
  return BT.RUNNING
end

COA.Domain.Behaviors.CautiousSmartParts.Crying = Crying
return Crying
