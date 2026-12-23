-- COA/domain/senses/WasTreated.lua
-- A sense (COA/domain/Senses): the player bandaged wounds of his.
--   data: { where = the body parts' names }

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local WasTreated = { type = "was_treated", line = "wasTreated" }

-- open: by body part, his wounds seen without a bandage.
function WasTreated.new() return { open = {}, showing = {} } end

function WasTreated.notice(seen, w)
  local open, where = {}, {}
  for _, wound in ipairs(w.child.wounds or {}) do
    if not wound.bandaged then
      open[wound.part] = true
    elseif seen.open[wound.part] then
      open[wound.part] = true -- until he has taken it in
      where[#where + 1] = wound.part
    end
  end
  seen.open, seen.showing = open, where
  if #where == 0 then return nil end
  return { where = where }, table.concat(where, ",")
end

function WasTreated.accept(seen)
  for _, part in ipairs(seen.showing) do seen.open[part] = nil end
end

COA.Domain.SenseTypes.WasTreated = WasTreated
return WasTreated
