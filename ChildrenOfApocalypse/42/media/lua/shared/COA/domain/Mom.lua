-- COA/domain/Mom.lua
-- The child's mom: who she is, and what the child knows of her. She is one zombie of
-- the game's, always the same (COA/app/MomService). Pure Lua.
--
-- Mom = {
--   id, body,                  -- body: how many times she was made again (the debug panel)
--   name, looks,               -- "Dana", "curly brown hair, a green jacket"
--   look = { hair, hairColor = { r, g, b }, clothes = { { type, color? }, ... } }, -- for the game
--   house = nil | { x, y, x2, y2 },  -- her home; nil: none found for her yet
--   placed,                    -- she has been put in the world
--   last = { x, y, z },        -- where she was last
--   away, lost, dead,          -- out of the world; found nowhere; killed
--   met, mourned }             -- the child has seen her: turned; dead

require "COA/domain/Places"

COA = COA or {}
COA.Domain = COA.Domain or {}
local Places = COA.Domain.Places

local Mom = {}

Mom.MAX_NAME = 30
Mom.NAMES = { "Laura", "Susan", "Karen", "Linda", "Denise", "Teresa", "Angela", "Michelle", "Carol", "Diane" }

-- What can be told of her, as words (the mind's set_mom has the same: Command.v1.json),
-- and what the game has for each.
Mom.HAIR = { short = "Bob", ["short curly"] = "ShortCurly", curly = "RachelCurly", long = "Long2",
             ["long curly"] = "Longcurly", braided = "Braids" }
Mom.HAIR_COLORS = {
  brown = { r = 0.32, g = 0.2, b = 0.12 }, black = { r = 0.08, g = 0.07, b = 0.07 },
  blonde = { r = 0.83, g = 0.67, b = 0.4 }, red = { r = 0.55, g = 0.22, b = 0.1 },
  grey = { r = 0.6, g = 0.6, b = 0.6 },
}
Mom.TOPS = { jacket = "Base.Jacket_WhiteTINT", hoodie = "Base.HoodieDOWN_WhiteTINT", sweater = "Base.Jumper_RoundNeck",
             shirt = "Base.Shirt_FormalTINT", ["t-shirt"] = "Base.Tshirt_DefaultTEXTURE_TINT", dress = "Base.Dress_Knees" }
Mom.COLORS = {
  red = { r = 0.7, g = 0.12, b = 0.12 }, orange = { r = 0.85, g = 0.42, b = 0.1 }, yellow = { r = 0.88, g = 0.76, b = 0.25 },
  green = { r = 0.16, g = 0.45, b = 0.2 }, blue = { r = 0.17, g = 0.3, b = 0.65 }, purple = { r = 0.42, g = 0.2, b = 0.55 },
  pink = { r = 0.88, g = 0.52, b = 0.65 }, brown = { r = 0.4, g = 0.27, b = 0.16 }, black = { r = 0.12, g = 0.12, b = 0.12 },
  white = { r = 0.93, g = 0.93, b = 0.93 }, grey = { r = 0.5, g = 0.5, b = 0.5 },
}

local OVER = { jacket = true, hoodie = true, sweater = true } -- worn over a t-shirt
local TSHIRT = Mom.TOPS["t-shirt"]

local function trimmed(v)
  return type(v) == "string" and v:gsub("^%s+", ""):gsub("%s+$", "") or ""
end

local function anyOf(list, random) return list[math.min(#list, math.floor(random() * #list) + 1)] end

-- v, if it is one of the keys of of; else any of them.
local function oneOf(of, v, random)
  v = string.lower(trimmed(v))
  if of[v] then return v end
  local all = {}
  for k in pairs(of) do all[#all + 1] = k end
  table.sort(all) -- pairs has no order: the same dice, the same mom
  return anyOf(all, random)
end

-- told: what is known of her, { name?, hair?, hair_color?, top?, top_color? }, each a word of
-- the lists above. The rest is up to random() -> [0, 1).
function Mom.make(told, random, id)
  local name = trimmed(told.name):sub(1, Mom.MAX_NAME)
  local hair, hairColor = oneOf(Mom.HAIR, told.hair, random), oneOf(Mom.HAIR_COLORS, told.hair_color, random)
  local top, color = oneOf(Mom.TOPS, told.top, random), oneOf(Mom.COLORS, told.top_color, random)
  local clothes = { { type = "Base.Bra_Straps_White" }, { type = "Base.Underpants_White" }, { type = "Base.Socks_Ankle" },
                    { type = "Base.Shoes_BlueTrainers" } }
  if top ~= "dress" then clothes[#clothes + 1] = { type = "Base.Trousers_Denim" } end
  if OVER[top] then clothes[#clothes + 1] = { type = TSHIRT, color = Mom.COLORS.white } end
  clothes[#clothes + 1] = { type = Mom.TOPS[top], color = Mom.COLORS[color] }
  return {
    id = id,
    name = name ~= "" and name or anyOf(Mom.NAMES, random),
    looks = string.format("%s %s hair, %s %s %s", hair, hairColor, color:find("^[aeiou]") and "an" or "a", color, top),
    look = { hair = Mom.HAIR[hair], hairColor = Mom.HAIR_COLORS[hairColor], clothes = clothes },
  }
end

-- What is written on the zombie that is her. Made again she has another: an older corpse
-- of hers is nobody any more.
function Mom.mark(m) return m.id .. "#" .. tostring(m.body or 0) end

local function away(x, y, to)
  local dx, dy = to.x - x, to.y - y
  return math.sqrt(dx * dx + dy * dy), Places.direction(x, y, to.x, to.y)
end

local function middle(house) return { x = (house.x + house.x2) / 2, y = (house.y + house.y2) / 2 } end

-- Tiles from there, in a child's words.
local FAR = { { 60, "very close" }, { 200, "a few streets away" }, { 500, "a long walk" } }

local function howFar(d)
  for _, f in ipairs(FAR) do
    if d < f[1] then return f[2] end
  end
  return "very far"
end

local function lead(house, x, y)
  if x >= house.x and x <= house.x2 and y >= house.y and y <= house.y2 then return { how_far = "you are in it" } end
  local d, direction = away(x, y, middle(house))
  return { direction = direction, how_far = howFar(d) }
end

-- What the child, at (x, y), knows of her, for the mind. That she has turned, or died, only
-- once the child has seen it; before that, not even that there is something to know.
function Mom.lead(m, x, y)
  local out = { name = m.name, looks = m.looks }
  if m.met or m.mourned then
    out.seen = m.mourned and "dead" or "turned"
  elseif m.house then
    out.house = lead(m.house, x, y)
  end
  return out
end

local function whereabouts(x, y, to)
  local d, direction = away(math.floor(x), math.floor(y), { x = math.floor(to.x), y = math.floor(to.y) })
  local tiles = math.floor(d + 0.5)
  return tiles == 0 and "(here)" or string.format("(%d tiles %s)", tiles, direction)
end

-- For the debug panel, from (x, y): where she really is.
function Mom.debugLine(m, x, y)
  if not m then return "mom: none yet" end
  local line = "mom: " .. m.name .. ", "
  if not m.placed then
    if not m.house then return line .. "no house found for her yet" end
    local at = middle(m.house)
    return line .. string.format("not placed yet; her house %d,%d %s", math.floor(at.x), math.floor(at.y), whereabouts(x, y, at))
  end
  local state = m.dead and "dead at" or m.lost and "lost, last at" or m.away and "walking (not loaded) at" or "walking at"
  local at = m.last
  line = line .. string.format("%s %d,%d,%d %s", state, math.floor(at.x), math.floor(at.y), math.floor(at.z), whereabouts(x, y, at))
  local seen = {}
  if m.met then seen[#seen + 1] = "turned" end
  if m.mourned then seen[#seen + 1] = "dead" end
  return #seen == 0 and line or line .. "   the child saw her: " .. table.concat(seen, ", ")
end

COA.Domain.Mom = Mom
return Mom
