-- COA/domain/behaviors/cautious_smart/Spirits.lua
-- cautious_smart, his spirits (COA/domain/Hope):
--   pastime  what lifts them: reading, and a show on TV (or a tape). Not the news:
--            what that does to him is for the mind to say (Child:rateHope)
--   oddsOf   what he does by himself. Low, he sits around and looks out of the window,
--            and no longer reads or watches TV: someone has to get him to. High, he is
--            up and about, and after the player

require "COA/domain/Geo"
require "COA/domain/Television"
local Geo = COA.Domain.Geo
local Television = COA.Domain.Television

COA.Domain.Behaviors = COA.Domain.Behaviors or {}
COA.Domain.Behaviors.CautiousSmartParts = COA.Domain.Behaviors.CautiousSmartParts or {}

local Spirits = {}

-- The TV he is watching: the nearest that is on, on his floor.
local function watched(w)
  local best, bestD
  for _, tv in ipairs(w.home.tvs) do
    local d = Geo.dist(tv.x, tv.y, w.child.x, w.child.y)
    if tv.on and tv.z == math.floor(w.child.z) and (not bestD or d < bestD) then best, bestD = tv, d end
  end
  return best
end

local function isNews(c, name)
  for _, news in ipairs(c.cfg.newsChannels) do
    if name == news then return true end
  end
  return false
end

-- intent: what he does this tick. On his way to it he is not sitting yet.
function Spirits:pastime(c, w, intent)
  if intent.posture ~= "sit" then return false end
  if c.homeActivity == "read" then return true end
  local tv = c.homeActivity == "tv" and watched(w)
  if not tv then return false end
  if tv.tape then return true end
  local channel = Television.current(tv)
  return channel ~= nil and channel.showing and not isNews(c, channel.name)
end

-- The odds of an activity, times this.
function Spirits:oddsOf(c, name)
  return c.cfg.hopeOdds[self:spirits(c)][name] or 1
end

COA.Domain.Behaviors.CautiousSmartParts.Spirits = Spirits
return Spirits
