-- Domain spec: first aid (COA/domain/FirstAid): which wound he bandages, with
-- what, and what the mind knows about it.
local FirstAid = require "COA/domain/FirstAid"
local describe, it, eq = T.describe, T.it, T.eq

local function wound(part, o)
  local w = { part = part, index = #part, bleeding = false, bitten = false, bandaged = false, covered = false }
  for k, v in pairs(o or {}) do w[k] = v end
  return w
end
local SCRATCH, BITE = wound("Left Hand"), wound("Neck", { bitten = true })
local CUT, HIDDEN = wound("Head", { bleeding = true }), wound("Groin", { bleeding = true, covered = true })
local DONE = wound("Left Foot", { bleeding = true, bandaged = true })

describe("first aid: which wound", function()
  it("what bleeds first, then a bite, then the rest", function()
    eq(FirstAid.pick({ SCRATCH, BITE, CUT }, {}), CUT)
    eq(FirstAid.pick({ SCRATCH, BITE }, {}), BITE)
    eq(FirstAid.pick({ SCRATCH }, {}), SCRATCH)
    eq(FirstAid.pick({ CUT, wound("Right Hand", { bleeding = true }) }, {}), CUT, "of two alike, the first")
  end)

  it("not one that is bandaged already; none: nil", function()
    eq(FirstAid.pick({ DONE, SCRATCH }, {}), SCRATCH)
    eq(FirstAid.pick({ DONE }, {}), nil)
    eq(FirstAid.pick({}, {}), nil)
    eq(FirstAid.pick(nil, {}), nil)
  end)

  it("one he cannot see only when shown it: by its name, or all of them", function()
    eq(FirstAid.pick({ HIDDEN, SCRATCH }, {}), SCRATCH)
    eq(FirstAid.pick({ HIDDEN, SCRATCH }, { any = true }), HIDDEN)
    eq(FirstAid.pick({ SCRATCH, HIDDEN }, { part = "groin" }), HIDDEN)
  end)

  it("by name: that one, bandaged or not there: none", function()
    eq(FirstAid.pick({ CUT, SCRATCH }, { part = "Left Hand" }), SCRATCH)
    eq(FirstAid.pick({ CUT, DONE }, { part = "Left Foot" }), nil)
    eq(FirstAid.pick({ CUT }, { part = "Tail" }), nil)
  end)
end)

describe("first aid: with what", function()
  local RAG, GAUZE = { id = 1, name = "Ripped Sheets", power = 1 }, { id = 2, name = "Bandage", power = 3 }

  it("his own first, the best of them; else the player's", function()
    eq({ FirstAid.bandage({ his = { RAG }, yours = { GAUZE } }) }, { RAG, "his" })
    eq({ FirstAid.bandage({ his = { RAG, GAUZE }, yours = {} }) }, { GAUZE, "his" })
    eq({ FirstAid.bandage({ his = {}, yours = { GAUZE, RAG } }) }, { GAUZE, "yours" })
    eq(FirstAid.bandage({ his = { RAG, { id = 3, name = "Ripped Sheets", power = 1 } }, yours = {} }).id, 1, "of two alike, the first")
  end)

  it("nothing to bandage with", function()
    eq(FirstAid.bandage({ his = {}, yours = {} }), nil)
    eq(FirstAid.bandage(nil), nil)
  end)
end)

describe("first aid: what the mind knows", function()
  it("his wounds, the player's he can see, and the bandages there are", function()
    eq(FirstAid.forMind({ CUT, SCRATCH }, { BITE, HIDDEN, DONE }, { his = { {} }, yours = { {}, {} } }),
       { your_wounds = { "Head (bleeding)", "Left Hand" }, player_wounds = { "Neck (bitten)", "Left Foot (bandaged)" },
         your_bandages = 1, player_bandages = 2 })
  end)

  it("a bite that bleeds is both", function()
    eq(FirstAid.forMind({ wound("Neck", { bleeding = true, bitten = true }) }, {}, nil),
       { your_wounds = { "Neck (bitten, bleeding)" }, player_wounds = {}, your_bandages = 0, player_bandages = 0 })
  end)

  it("the player out of sight: nothing on their wounds", function()
    eq(FirstAid.forMind({}, nil, nil).player_wounds, nil)
  end)
end)
