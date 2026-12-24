-- COA/domain/HouseRules.lua
-- House rules: what the player told him about life at home, as the mind
-- understood it ("no TV after 10 pm"). Home life checks them; whether he
-- keeps them is up to him (his template's obedience). Pure Lua.
--
-- Saved as a HouseRules record (PZStore):
--   { rules = { rule, ... }, nextId }
--   rule = { id, text,                        -- id: "r1", ...; text: the rule in words
--            kind = "forbid"                  -- not this activity and/or not in this room
--                 | "prefer"                  -- this activity, more often
--                 | "bedtime",                -- in bed by `at`
--            activity?, room?,                -- room: a room name, any case ("bedroom")
--            from?, to?,                      -- hours of the day it holds (to may be past
--                                             -- midnight: 22 to 7); none: always
--            at? }                            -- bedtime: hour of the day (21.5 = 9:30 pm)
-- The functions that change rules return new tables.

COA = COA or {}
COA.Domain = COA.Domain or {}

local HouseRules = {}

-- What he does at home (COA/domain/behaviors/CautiousSmart home life), and
-- what a rule may name.
HouseRules.ACTIVITIES = { roam = true, window = true, sit = true, read = true, tv = true, see_player = true, harmonica = true,
                          get_water = true, get_food = true }
-- What his mind may choose for him to do at home (Child:wishFor).
HouseRules.CHOICES = { roam = true, window = true, sit = true, read = true, tv = true, tv_off = true, sleep = true,
                       see_player = true, get_water = true, get_food = true }
HouseRules.KINDS = { forbid = true, prefer = true, bedtime = true }
HouseRules.MAX = 30

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

local function isHour(h) return type(h) == "number" and h >= 0 and h < 24 end

function HouseRules.normalize(r)
  r = copy(r or {})
  r.rules = r.rules or {}
  r.nextId = r.nextId or 1
  return r
end

-- Why a rule cannot be followed, or nil.
function HouseRules.problem(rule)
  if type(rule) ~= "table" then return "not a rule" end
  if not HouseRules.KINDS[rule.kind] then return "unknown kind: " .. tostring(rule.kind) end
  if rule.activity ~= nil and not HouseRules.ACTIVITIES[rule.activity] then
    return "unknown activity: " .. tostring(rule.activity)
  end
  if (rule.from == nil) ~= (rule.to == nil) then return "from and to go together" end
  if rule.from ~= nil and not (isHour(rule.from) and isHour(rule.to)) then return "from and to are hours, 0 to 24" end
  if rule.kind == "forbid" and rule.activity == nil and (rule.room == nil or rule.room == "") then
    return "a forbid needs an activity or a room"
  end
  if rule.kind == "prefer" and rule.activity == nil then return "a prefer needs an activity" end
  if rule.kind == "bedtime" and not isHour(rule.at) then return "bedtime needs at, an hour, 0 to 24" end
  return nil
end

-- A new rule (a bedtime replaces the old one). Returns the rules, the rule as
-- kept, and nil; or the rules unchanged, nil and why not.
function HouseRules.with(r, rule)
  local n = HouseRules.normalize(r)
  local err = HouseRules.problem(rule)
  if err then return n, nil, err end
  local kept = copy(rule)
  kept.id = "r" .. n.nextId
  kept.text = tostring(kept.text or kept.kind)
  if kept.room then kept.room = string.lower(kept.room) end
  n.nextId = n.nextId + 1
  if kept.kind == "bedtime" then
    for i = #n.rules, 1, -1 do
      if n.rules[i].kind == "bedtime" then table.remove(n.rules, i) end
    end
  end
  n.rules[#n.rules + 1] = kept
  while #n.rules > HouseRules.MAX do table.remove(n.rules, 1) end
  return n, kept, nil
end

-- Without the rule of that id. Returns the rules, and whether there was one.
function HouseRules.without(r, id)
  local n = HouseRules.normalize(r)
  for i, rule in ipairs(n.rules) do
    if rule.id == id then
      table.remove(n.rules, i)
      return n, true
    end
  end
  return n, false
end

-- Does the rule hold at this hour of the day?
function HouseRules.holds(rule, hour)
  if rule.from == nil or hour == nil then return true end
  if rule.from <= rule.to then return hour >= rule.from and hour < rule.to end
  return hour >= rule.from or hour < rule.to -- across midnight
end

-- The first rule forbidding this activity (in this room, at this hour), or nil.
function HouseRules.forbidding(r, activity, room, hour)
  room = room and string.lower(room)
  for _, rule in ipairs(r and r.rules or {}) do
    if rule.kind == "forbid" and HouseRules.holds(rule, hour)
        and (rule.activity == nil or rule.activity == activity)
        and (rule.room == nil or rule.room == room) then
      return rule
    end
  end
  return nil
end

function HouseRules.prefers(r, activity, hour)
  for _, rule in ipairs(r and r.rules or {}) do
    if rule.kind == "prefer" and rule.activity == activity and HouseRules.holds(rule, hour) then return true end
  end
  return false
end

-- The bedtime rule, or nil.
function HouseRules.bedtime(r)
  for _, rule in ipairs(r and r.rules or {}) do
    if rule.kind == "bedtime" then return rule end
  end
  return nil
end

function HouseRules.forMind(r)
  local out = {}
  for i, rule in ipairs(r and r.rules or {}) do out[i] = { id = rule.id, text = rule.text } end
  return out
end

COA.Domain.HouseRules = HouseRules
return HouseRules
