-- COA/domain/senses/BelongingsChanged.lua
-- A sense (COA/domain/Senses): what the player gave him, took from him, put on
-- him and took off him since he last remarked on it (COA/domain/Belongings).
-- He has no lines of his own for it: those words are the mind's.
--   data: { given?, taken?, put_on?, took_off? = names }

require "COA/domain/Belongings"
local Belongings = COA.Domain.Belongings

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local BelongingsChanged = { type = "belongings" }

function BelongingsChanged.new()
  return { news = Belongings.newNews(), changes = 0 }
end

-- what: "given" | "taken" | "put_on" | "took_off"; item: { id, name }.
function BelongingsChanged.changed(seen, what, item)
  Belongings.note(seen.news, what, item)
  seen.changes = seen.changes + 1
end

function BelongingsChanged.notice(seen)
  return Belongings.eventOf(seen.news), seen.changes
end

function BelongingsChanged.accept(seen)
  seen.news = Belongings.newNews()
end

COA.Domain.SenseTypes.BelongingsChanged = BelongingsChanged
return BelongingsChanged
