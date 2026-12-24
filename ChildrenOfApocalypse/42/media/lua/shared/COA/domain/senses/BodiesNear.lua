-- COA/domain/senses/BodiesNear.lua
-- A sense (COA/domain/Senses): dead bodies in sight that he had not seen
-- before. They do not raise his alert (COA/domain/Mood); the mind also has
-- how many he sees in every status (ChildService:bodiesInSight).
--   w.bodies = { { id, x, y, z, seen }, ... }  -- near him; seen: in his line of sight
--   data: { count = how many he sees now }

COA = COA or {}
COA.Domain = COA.Domain or {}
COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local BodiesNear = { type = "bodies_near", line = "bodiesNear" }

-- known: by id, those he has taken in; nil: he has not looked yet.
function BodiesNear.new()
  return { known = nil }
end

function BodiesNear.notice(seen, w)
  if not seen.known then
    seen.known = {}
    BodiesNear.accept(seen, w)
    return nil
  end
  local count, new = 0, 0
  for _, b in ipairs(w.bodies or {}) do
    if b.seen then
      count = count + 1
      if not seen.known[b.id] then new = new + 1 end
    end
  end
  if new == 0 then return nil end
  return { count = count }, new
end

function BodiesNear.accept(seen, w)
  for _, b in ipairs(w.bodies or {}) do
    if b.seen then seen.known[b.id] = true end
  end
end

COA.Domain.SenseTypes.BodiesNear = BodiesNear
return BodiesNear
