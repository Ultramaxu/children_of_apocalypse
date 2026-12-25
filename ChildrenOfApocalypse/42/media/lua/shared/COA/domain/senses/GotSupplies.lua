-- COA/domain/senses/GotSupplies.lua
-- A sense (COA/domain/Senses): he got himself something he needed, of his own accord
-- (COA/domain/behaviors/cautious_smart/Supplies). Told by the service, not seen.
--   data: { what = "water" | "food", outcome = "got", room?, container?, items? }

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local GotSupplies = { type = "got_supplies", line = "gotSupplies", variant = "outcome", variants = { "got" } }

function GotSupplies.new() return { news = nil } end

function GotSupplies.notice(seen)
  local n = seen.news
  if not n then return nil end
  local data = {}
  for k, v in pairs(n) do data[k] = v end
  return data, n.what
end

function GotSupplies.accept(seen) seen.news = nil end

COA.Domain.SenseTypes.GotSupplies = GotSupplies
return GotSupplies
