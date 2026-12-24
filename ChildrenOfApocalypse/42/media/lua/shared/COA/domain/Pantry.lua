-- COA/domain/Pantry.lua
-- The food and drink he carries (w.child.pantry), and what of it he will not have.
-- Each: { id, name, bad = nil | why he would not eat or drink it as it is }. Pure Lua.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Pantry = {}

-- By reason, a word for it: for the mind and the windows.
Pantry.BAD = {
  rotten = "rotten", raw = "raw", closed = "closed", frozen = "frozen", burnt = "burnt",
  poison = "poisonous", tainted = "tainted water", inedible = "can't be eaten like this",
}

-- Those of a list he would have.
function Pantry.good(list)
  local out = {}
  for _, item in ipairs(list or {}) do if not item.bad then out[#out + 1] = item end end
  return out
end

COA.Domain.Pantry = Pantry
return Pantry
