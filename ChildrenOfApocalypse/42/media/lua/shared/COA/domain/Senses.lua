-- COA/domain/Senses.lua
-- What he notices, and whether he remarks on it. Pure Lua.
--
-- A sense (COA/domain/senses/*) tells what is different from what he last took
-- in: the player armed, or dressed otherwise, his own things changed. Whether
-- he says something about it, and how, is up to his alert: his behaviour turns
-- it into a tone (Base:tone: "calm" | "uneasy" | "scared" | "panicked", or nil:
-- busy, not now), and his config has the rest, for each sense:
--   reactions = { <type> = {
--     quietMs,    -- it stays the same this long before he reacts (you are done changing)
--     cooldownMs, -- not this soon after his last remark, on whatever it was
--     keepMs,     -- when he may not speak yet: how long it stays worth a remark
--     chance = { calm = 0..1, ... } } }  -- by tone; none or 0: he waits to be calmer
--
-- Urgent things, said whatever his alert, are COA/domain/Wakeups.
--
-- A new sense: a file in COA/domain/senses/, in LIST below, a reaction in
-- Base.config, and an event for the mind (docs/protocol.md). It is a table:
--   type     the event's type, and its key in cfg.reactions
--   line     nil | the start of its LINES keys: <line>_<tone> (no mind online)
--   sight    he has to see the player for it
--   new()    -> what he has taken in (seen), at first
--   notice(seen, w, cfg) -> nil, or what is different (the event's data, a new
--            table) and a key that changes when it does. Called each tick
--            (with sight: while he sees them). The first look is no news.
--   accept(seen, w)  he has taken it in: it is no longer different

require "COA/domain/Geo"
require "COA/domain/senses/BelongingsChanged"
require "COA/domain/senses/PlayerArmed"
require "COA/domain/senses/PlayerOutfit"
local Geo = COA.Domain.Geo
local All = COA.Domain.SenseTypes

local Senses = {}

-- In order: the first with something to say goes first.
Senses.LIST = { All.BelongingsChanged, All.PlayerArmed, All.PlayerOutfit }

local NO_REACTION = { quietMs = 0, keepMs = 0, chance = {} }

function Senses.new()
  local s = {
    of = {},       -- by type: { seen, key, since, changedAt }
    spokeAt = nil, -- his last remark (set by whoever says it)
    tone = nil,    -- the latest, to show
  }
  for _, sense in ipairs(Senses.LIST) do s.of[sense.type] = { seen = sense.new() } end
  return s
end

local function seesPlayer(w, cfg)
  local p, ch = w.player, w.child
  return p.seen and math.floor(p.z) == math.floor(ch.z) and Geo.dist(p.x, p.y, ch.x, ch.y) <= cfg.noticeTiles
end

-- What there is to notice, once it has settled; nil when nothing (yet).
local function settled(sense, st, rule, w, cfg)
  local data, key
  if not sense.sight or seesPlayer(w, cfg) then data, key = sense.notice(st.seen, w, cfg) end
  if not data then
    st.key, st.since = nil, nil
    return nil
  end
  st.since = st.since or w.now
  if key ~= st.key then st.key, st.changedAt = key, w.now end
  return w.now - st.changedAt >= rule.quietMs and data or nil
end

-- One tick: the thing he remarks on now, or nil:
--   { type, data (with its tone), line = nil | a key of his LINES }
function Senses.check(s, w, c)
  local cfg, tone = c.cfg, c.behavior:tone(c, w)
  local remark
  s.tone = tone
  for _, sense in ipairs(Senses.LIST) do
    local st, rule = s.of[sense.type], cfg.reactions[sense.type] or NO_REACTION
    local data = settled(sense, st, rule, w, cfg)
    if data and not remark then
      local chance = tone and rule.chance[tone] or 0
      if chance > 0 and (not s.spokeAt or w.now - s.spokeAt >= rule.cooldownMs) then
        sense.accept(st.seen, w)
        if c.random() < chance then
          data.tone = tone
          remark = { type = sense.type, data = data, line = sense.line and (sense.line .. "_" .. tone) }
        end
      elseif w.now - st.since >= rule.keepMs then
        sense.accept(st.seen, w)
      end
    end
  end
  return remark
end

-- The player changed what he has on him (COA/domain/senses/BelongingsChanged).
function Senses.belongingsChanged(s, what, item)
  All.BelongingsChanged.changed(s.of.belongings.seen, what, item)
end

-- How the player looked when he last saw them: { wearing = names, holding =
-- nil | a weapon's name }; nil before that.
function Senses.playerLook(s)
  local wearing = s.of.player_outfit.seen.wearing
  if not wearing then return nil end
  return { wearing = wearing, holding = s.of.player_armed.seen.holding }
end

COA.Domain.Senses = Senses
return Senses
