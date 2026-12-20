-- COA/domain/Lines.lua
-- Voice lines: each behaviour's LINES maps a moment (scared, help, ...) to a
-- line or a list of lines. A template without a moment falls back to the one
-- it extends (see Base:extend). Pure Lua; random comes from the child.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Lines = {}

-- A line for the moment, or nil when there is none. From a list: at random,
-- never the one he said last for that moment.
function Lines.pick(c, key)
  local entry = c.behavior.LINES[key]
  if type(entry) == "string" then return entry end
  if type(entry) ~= "table" or #entry == 0 then return nil end
  local n = #entry
  local i = math.min(n, math.floor(c.random() * n) + 1)
  c.lastLine = c.lastLine or {}
  if n > 1 and entry[i] == c.lastLine[key] then i = i % n + 1 end
  c.lastLine[key] = entry[i]
  return entry[i]
end

COA.Domain.Lines = Lines
return Lines
