-- COA/domain/Senses.lua
-- What he notices, and whether he remarks on it. Pure Lua.
--
-- A sense (COA/domain/senses/*) tells what is different from what he last took
-- in: the player armed, dressed otherwise, bleeding, bloody or drunk; his own
-- things and needs; feeling sick; first aid, given or had; having slept; the weather; what is on the
-- TV or the radio; or a thought of his own. Dead bodies are nothing to him. Whether
-- he says something about it, and how, is up to his alert: his behaviour turns
-- it into a tone (Base:tone: "calm" | "uneasy" | "scared" | "panicked", or nil:
-- busy, not now), and his config has the rest, for each sense:
--   reactions = { <type> = {
--     quietMs,    -- it stays the same this long before he reacts (you are done changing)
--     cooldownMs, -- not this soon after his last remark, on whatever it was
--     keepMs,     -- when he may not speak yet: how long it stays worth a remark
--     chance = { calm = 0..1, ... }, -- by tone; none or 0: he waits to be calmer
--     minor } }   -- true: small talk, more or less of it with his spirits. What matters goes first, and does not wait
--                 -- out its cooldown; the mind keeps a call for it (budget.py)
--
-- Urgent things, said whatever his alert, are COA/domain/Wakeups.
--
-- A new sense: a file in COA/domain/senses/, in LIST below, a reaction in
-- Base.config, and an event for the mind (docs/protocol.md). It is a table:
--   type     the event's type, and its key in cfg.reactions
--   line     nil | the start of its LINES keys: <line>_<tone> (no mind online)
--   variant  nil | the field of its data that picks other lines, one of
--            variants: <line>_<variant>_<tone>
--   sight    he has to see the player for it
--   new()    -> what he has taken in (seen), at first
--   notice(seen, w, cfg) -> nil, or what is different (the event's data, a new
--            table) and a key that changes when it does. Called each tick
--            (with sight: while he sees them). What is there at the first
--            look is no news.
--   accept(seen, w)  he has taken it in: it is no longer different

require "COA/domain/Sight"
require "COA/domain/senses/TreatedPlayer"
require "COA/domain/senses/WasTreated"
require "COA/domain/senses/PlayerWounded"
require "COA/domain/senses/PlayerBloody"
require "COA/domain/senses/BelongingsChanged"
require "COA/domain/senses/PlayerDrunk"
require "COA/domain/senses/OwnNeeds"
require "COA/domain/senses/WokeUp"
require "COA/domain/senses/GotSupplies"
require "COA/domain/senses/FeelingSick"
require "COA/domain/senses/PlayerArmed"
require "COA/domain/senses/PlayerOutfit"
require "COA/domain/senses/Broadcast"
require "COA/domain/senses/Weather"
require "COA/domain/senses/Musing"
local Sight = COA.Domain.Sight
local All = COA.Domain.SenseTypes

local Senses = {}

-- In order: the first with something to say goes first, the minor ones last.
Senses.LIST = {
  All.TreatedPlayer, All.WasTreated, All.PlayerWounded, All.PlayerBloody, All.BelongingsChanged, All.PlayerDrunk, All.FeelingSick,
  All.OwnNeeds,
  All.WokeUp, All.GotSupplies, All.PlayerArmed, All.PlayerOutfit, All.Broadcast, All.Weather, All.Musing,
}

local NO_REACTION = { quietMs = 0, keepMs = 0, chance = {} }

function Senses.new()
  local s = {
    of = {},          -- by type: { seen, key, since, changedAt }
    spokeAt = nil,    -- his last remark (Senses.spoke)...
    spokeMinor = nil, -- ...and whether it was a small one
    talkedAt = nil,   -- the player last talked to him (Senses.talked)
    tone = nil,       -- the latest, to show
  }
  for _, sense in ipairs(Senses.LIST) do s.of[sense.type] = { seen = sense.new() } end
  return s
end

-- What there is to notice, once it has settled; nil when nothing (yet).
local function settled(sense, st, rule, w, cfg)
  local data, key
  if not sense.sight or Sight.seesPlayer(w, cfg) then data, key = sense.notice(st.seen, w, cfg) end
  if not data then
    st.key, st.since = nil, nil
    return nil
  end
  st.since = st.since or w.now
  if key ~= st.key then st.key, st.changedAt = key, w.now end
  return w.now - st.changedAt >= rule.quietMs and data or nil
end

-- The key of his LINES for it, in this tone.
local function lineOf(sense, data, tone)
  if not sense.line then return nil end
  if sense.variant then return sense.line .. "_" .. data[sense.variant] .. "_" .. tone end
  return sense.line .. "_" .. tone
end

-- His last remark was too recent for this one. A small one does not hold back
-- what matters, and waits while the player talks to him.
local function tooSoon(s, rule, now)
  if rule.minor and s.talkedAt and now - s.talkedAt < rule.cooldownMs then return true end
  if not s.spokeAt or (s.spokeMinor and not rule.minor) then return false end
  return now - s.spokeAt < rule.cooldownMs
end

-- One tick: the thing he remarks on now, or nil:
--   { type, data (with its tone), line = nil | a key of his LINES, minor = true | nil }
function Senses.check(s, w, c)
  local cfg, tone = c.cfg, c.behavior:tone(c, w)
  s.tone = tone
  local news = {}
  for _, sense in ipairs(Senses.LIST) do
    news[sense] = settled(sense, s.of[sense.type], cfg.reactions[sense.type] or NO_REACTION, w, cfg)
  end
  for _, minor in ipairs({ false, true }) do
    for _, sense in ipairs(Senses.LIST) do
      local st, rule, data = s.of[sense.type], cfg.reactions[sense.type] or NO_REACTION, news[sense]
      if data and (rule.minor or false) == minor then
        local chance = tone and rule.chance[tone] or 0
        if chance > 0 and not tooSoon(s, rule, w.now) then
          sense.accept(st.seen, w)
          if rule.minor then chance = chance * c.behavior:smallTalk(c, tone) end
          if c.random() < chance then
            data.tone = tone
            return { type = sense.type, data = data, line = lineOf(sense, data, tone), minor = rule.minor }
          end
        elseif w.now - st.since >= rule.keepMs then
          sense.accept(st.seen, w)
        end
      end
    end
  end
  return nil
end

-- He has just said something of his own (a remark, or on something urgent):
-- the next remark waits. minor: it was a small one.
function Senses.spoke(s, now, minor)
  s.spokeAt, s.spokeMinor = now, minor
end

-- The player has just said something to him.
function Senses.talked(s, now) s.talkedAt = now end

-- The player changed what he has on him (COA/domain/senses/BelongingsChanged).
function Senses.belongingsChanged(s, what, item)
  All.BelongingsChanged.changed(s.of.belongings.seen, what, item)
end

-- How treating the player went (COA/domain/senses/TreatedPlayer): { outcome, where? }.
function Senses.treated(s, data)
  s.of.treated_player.seen.news = data
end

-- He has just woken up by himself (COA/domain/senses/WokeUp): { hours, on }.
function Senses.wokeUp(s, data)
  s.of.woke_up.seen.news = data
end

-- He got himself something he needed (COA/domain/senses/GotSupplies).
function Senses.gotSupplies(s, data)
  s.of.got_supplies.seen.news = data
end

-- What he heard lately on a TV or a radio: { source, channel, lines }, or nil.
function Senses.heard(s, now, cfg)
  return All.Broadcast.lately(s.of.heard_broadcast.seen, now, cfg)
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
