-- Spec: house rules (COA/domain/HouseRules.lua). The mind turns what the
-- player says ("no TV after 10 pm") into rules; home life checks them.
local HouseRules = require "COA/domain/HouseRules"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local NO_TV_LATE = { kind = "forbid", text = "no TV after 10 pm", activity = "tv", from = 22, to = 7 }

describe("house rules: keeping them", function()
  it("starts with none", function()
    eq(HouseRules.normalize(nil), { rules = {}, nextId = 1 })
  end)

  it("gives each new rule an id, and leaves the old table as it was", function()
    local r0 = HouseRules.normalize(nil)
    local r1, rule = HouseRules.with(r0, NO_TV_LATE)
    eq(rule.id, "r1")
    eq(r1.rules[1].text, "no TV after 10 pm")
    eq(#r0.rules, 0)
    local r2, second = HouseRules.with(r1, { kind = "forbid", text = "no harmonica", activity = "harmonica" })
    eq(second.id, "r2")
    eq(#r2.rules, 2)
  end)

  it("drops a rule by id", function()
    local r = HouseRules.with(HouseRules.normalize(nil), NO_TV_LATE)
    local r2, dropped = HouseRules.without(r, "r1")
    truthy(dropped)
    eq(r2.rules, {})
    local _, again = HouseRules.without(r2, "r1")
    falsy(again)
  end)

  it("a new bedtime replaces the old one", function()
    local r = HouseRules.with(HouseRules.normalize(nil), { kind = "bedtime", text = "bed by 9", at = 21 })
    r = HouseRules.with(r, { kind = "bedtime", text = "bed by half past nine", at = 21.5 })
    eq(#r.rules, 1)
    eq(HouseRules.bedtime(r).at, 21.5)
  end)

  it("refuses rules it cannot follow", function()
    local r = HouseRules.normalize(nil)
    local _, _, err = HouseRules.with(r, { kind = "forbid", text = "be good" })
    truthy(err, "a forbid needs an activity or a room")
    _, _, err = HouseRules.with(r, { kind = "forbid", text = "x", activity = "juggling" })
    truthy(err, "an unknown activity")
    _, _, err = HouseRules.with(r, { kind = "bedtime", text = "x", at = 30 })
    truthy(err, "an hour of the day")
    _, _, err = HouseRules.with(r, { kind = "sometimes", text = "x" })
    truthy(err, "an unknown kind")
  end)
end)

describe("house rules: what they forbid", function()
  local r = HouseRules.with(HouseRules.normalize(nil), NO_TV_LATE)
  r = HouseRules.with(r, { kind = "forbid", text = "stay out of the basement", room = "Basement" })

  it("an activity within its hours, across midnight", function()
    eq(HouseRules.forbidding(r, "tv", nil, 23).text, "no TV after 10 pm")
    eq(HouseRules.forbidding(r, "tv", nil, 2).text, "no TV after 10 pm")
    eq(HouseRules.forbidding(r, "tv", nil, 21.9), nil, "before")
    eq(HouseRules.forbidding(r, "tv", nil, 7), nil, "after")
    eq(HouseRules.forbidding(r, "read", nil, 23), nil, "another activity")
  end)

  it("a room, at any hour and for anything, whatever the case", function()
    eq(HouseRules.forbidding(r, "roam", "basement", 12).text, "stay out of the basement")
    eq(HouseRules.forbidding(r, "read", "kitchen", 12), nil)
  end)

  it("an activity in a room only there", function()
    local r2 = HouseRules.with(HouseRules.normalize(nil),
                               { kind = "forbid", text = "no reading in bed", activity = "read", room = "bedroom" })
    truthy(HouseRules.forbidding(r2, "read", "bedroom", 12))
    eq(HouseRules.forbidding(r2, "read", "livingroom", 12), nil)
  end)

  it("prefers an activity within its hours", function()
    local r2 = HouseRules.with(HouseRules.normalize(nil),
                               { kind = "prefer", text = "read in the afternoon", activity = "read", from = 14, to = 17 })
    truthy(HouseRules.prefers(r2, "read", 15))
    falsy(HouseRules.prefers(r2, "read", 18))
    falsy(HouseRules.prefers(r2, "tv", 15))
  end)
end)

describe("house rules: for the mind", function()
  it("lists them by id and text", function()
    local r = HouseRules.with(HouseRules.normalize(nil), NO_TV_LATE)
    eq(HouseRules.forMind(r), { { id = "r1", text = "no TV after 10 pm" } })
  end)
end)
