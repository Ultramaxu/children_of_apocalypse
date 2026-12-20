-- Spec: voice lines from the template's dictionary (COA/domain/Lines.lua).
local Lines = require "COA/domain/Lines"
local Templates = require "COA/domain/Templates"
local Base = require "COA/domain/behaviors/Base"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function rolls(...)
  local values, i = { ... }, 0
  return function() i = math.min(i + 1, #values); return values[i] end
end

local function child(behavior, random)
  return { behavior = behavior, random = random or function() return 0.0 end }
end

describe("voice lines", function()
  it("picks one of the template's lines for the moment, at random", function()
    local B = Base:extend({ name = "b", LINES = { scared = { "Ahh!", "Get away!", "No no no" } } })
    eq(Lines.pick(child(B, rolls(0.0)), "scared"), "Ahh!", "first")
    eq(Lines.pick(child(B, rolls(0.5)), "scared"), "Get away!", "middle")
    eq(Lines.pick(child(B, rolls(0.99)), "scared"), "No no no", "last")
  end)

  it("never says the same line twice in a row", function()
    local B = Base:extend({ name = "b", LINES = { scared = { "Ahh!", "Get away!" } } })
    local c = child(B, rolls(0.0, 0.0, 0.0))
    eq(Lines.pick(c, "scared"), "Ahh!", "first")
    eq(Lines.pick(c, "scared"), "Get away!", "not Ahh! again")
  end)

  it("a single string is fine", function()
    local B = Base:extend({ name = "b", LINES = { help = "Help!" } })
    eq(Lines.pick(child(B), "help"), "Help!")
  end)

  it("falls back to the basic child's lines", function()
    local B = Base:extend({ name = "b", LINES = {} })
    truthy(Lines.pick(child(B), "stuckFollowing"), "has a line")
  end)

  it("says nothing for a moment without lines", function()
    eq(Lines.pick(child(Base), "nothing here"), nil)
  end)

  it("cautious_smart has several lines for each of its moments", function()
    for _, key in ipairs({ "scared", "help", "fightOver", "stuckFollowing", "stuckGoing" }) do
      local list = Templates.cautious_smart.LINES[key]
      truthy(type(list) == "table" and #list >= 3, key .. ": at least 3 lines")
    end
  end)
end)

describe("voice lines: small lists", function()
  it("a list of one line gives that line, every time", function()
    local B = Base:extend({ name = "b", LINES = { scared = { "Ahh!" } } })
    local c = child(B, rolls(0.0, 0.99))
    eq(Lines.pick(c, "scared"), "Ahh!")
    eq(Lines.pick(c, "scared"), "Ahh!", "again: there is no other")
  end)
end)
