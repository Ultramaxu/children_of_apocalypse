-- COA/domain/behaviors/cautious_smart/Obedience.lua
-- cautious_smart, keeping house rules (COA/domain/HouseRules).
--   obedience, keeps   each time a rule matters he keeps it with his
--                      obedience (less with low hope); the mind sees it too,
--                      as his willingness (Child:obedience)
--   watchCaught        the player sees him break one: news, broke_rule
--   endActivity        done (or interrupted) breaking one unseen: news,
--                      rule_secret (his secret)
--   news               what the game hears of (Child:takeNews)

require "COA/domain/Geo"
local Geo = COA.Domain.Geo

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Obedience = {}

function Obedience:news(c, type, data)
  c.news = c.news or {}
  c.news[#c.news + 1] = { type = type, data = data }
end

function Obedience:obedience(c)
  local cfg = c.cfg
  local o = cfg.obedience
  if c.moodData.hope < cfg.lowHope then o = o - cfg.lowHopeObedienceDrop end
  return o
end

-- Does he keep this rule, this time?
function Obedience:keeps(c, rule)
  return c.random() < self:obedience(c)
end

function Obedience:playerSees(c, w)
  return math.floor(w.player.z) == math.floor(w.child.z)
    and Geo.dist(w.player.x, w.player.y, w.child.x, w.child.y) <= c.cfg.caughtDistance
end

function Obedience:watchCaught(c, w, st, rule, activity)
  if rule and not st.caught and self:playerSees(c, w) then
    st.caught = true
    self:news(c, "broke_rule", { id = rule.id, rule = rule.text, activity = activity, caught = true })
  end
end

-- Done (or interrupted): a rule broken unseen is his secret.
function Obedience:endActivity(c, st)
  if st.breaking and not st.caught then
    self:news(c, "rule_secret", { id = st.breaking.id, rule = st.breaking.text, activity = st.name })
  end
end

COA.Domain.Behaviors.CautiousSmartParts.Obedience = Obedience
return Obedience
