-- COA/domain/Finding.lua
-- Which items are meant by the words someone looks for ("hammer", "duct
-- tape", "food"). Pure Lua. Looking for them: COA/domain/behaviors/Search.
--   item = { name, type, category }   -- type: the game's, in English whatever
--                                     -- its language ("ClubHammer")

COA = COA or {}
COA.Domain = COA.Domain or {}

local Finding = {}

-- The words of a text, lower case; "ClubHammer" is two.
local function wordsOf(text)
  local out = {}
  for word in text:gsub("(%l)(%u)", "%1 %2"):gmatch("[^%s%p]+") do out[#out + 1] = string.lower(word) end
  return out
end

-- The same word, or one of them in the plural.
local function same(a, b)
  return a == b or a .. "s" == b or b .. "s" == a or a .. "es" == b or b .. "es" == a
end

-- All the words wanted among those of the text?
local function has(text, wanted)
  local own = wordsOf(text)
  for _, want in ipairs(wanted) do
    local found = false
    for _, word in ipairs(own) do found = found or same(word, want) end
    if not found then return false end
  end
  return true
end

local function meant(item, words)
  for _, phrase in ipairs(words) do
    local wanted = wordsOf(phrase)
    if #wanted > 0 and (has(item.name, wanted) or has(item.type, wanted) or has(item.category, wanted)) then return true end
  end
  return false
end

-- The names of the items meant by any of the words, each once.
function Finding.matching(items, words)
  local out, seen = {}, {}
  for _, item in ipairs(items) do
    if not seen[item.name] and meant(item, words) then
      seen[item.name] = true
      out[#out + 1] = item.name
    end
  end
  return out
end

COA.Domain.Finding = Finding
return Finding
