-- COA/domain/senses/Musing.lua
-- A sense (COA/domain/Senses) of nothing outside: now and then a thought of
-- his own crosses his mind, or a question, the way children have them. Here
-- only when, and what about; the words are the mind's.
-- Every cfg.musingEveryHours game hours, with the player in sight.
--   data: { about = one of ABOUT }

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

-- world: why it is the way it is; before: life before; player: who they are;
-- future: what becomes of them; here: something around him; silly: a game.
local ABOUT = { "world", "before", "player", "future", "here", "silly" }

local Musing = { type = "musing", line = "musing", variant = "about", variants = ABOUT, sight = true }

-- count: which one is next, in turn; since: game hours of the last (or his first look).
function Musing.new() return { count = nil, since = nil } end

function Musing.notice(seen, w, cfg)
  if not w.hours then return nil end
  if not seen.since then seen.since, seen.count = w.hours, math.floor(w.hours) end
  if w.hours - seen.since < cfg.musingEveryHours then return nil end
  return { about = ABOUT[seen.count % #ABOUT + 1] }, seen.count
end

function Musing.accept(seen, w)
  seen.since, seen.count = w.hours, seen.count + 1
end

COA.Domain.SenseTypes.Musing = Musing
return Musing
