-- Spec: the child's body (COA/domain/ChildBody.lua): proportions, which Java
-- (Proportions) scales the bones by, and a look for a son and a daughter.
-- Values are tuned by hand; these are the rules any tuning must keep.
local ChildBody = require "COA/domain/ChildBody"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function positive(v) return type(v) == "number" and v > 0 end

describe("child body proportions", function()
  it("has an on/off switch", function()
    eq(type(ChildBody.enabled), "boolean", "enabled")
  end)

  it("is smaller than an adult", function()
    truthy(positive(ChildBody.size) and ChildBody.size < 1, "size " .. tostring(ChildBody.size))
  end)

  it("gives every named bone a factor above 0", function()
    for bone, f in pairs(ChildBody.bones) do
      truthy(positive(f), bone .. " = " .. tostring(f))
    end
  end)

  it("knows how high a seat and a bed are: below a standing grown-up's hips, the bed no lower", function()
    truthy(positive(ChildBody.seatHeight) and ChildBody.seatHeight <= ChildBody.bedHeight, "seat")
    truthy(ChildBody.bedHeight < 0.505, "bed")
  end)
end)

describe("a son or a daughter", function()
  it("knows both, and nothing else", function()
    eq(ChildBody.sexOr("boy"), "boy")
    eq(ChildBody.sexOr("girl"), "girl")
    eq(ChildBody.sexOr("dragon"), ChildBody.DEFAULT_SEX, "unknown")
    eq(ChildBody.sexOr(nil), ChildBody.DEFAULT_SEX, "a save from before the choice")
    truthy(ChildBody.looks[ChildBody.DEFAULT_SEX], "the default has a look")
  end)

  for _, sex in ipairs({ "boy", "girl" }) do
    local look = ChildBody.looks[sex]
    it("a " .. sex .. " has hair, a voice and a skin", function()
      truthy(#look.hair > 0, "hair")
      truthy(look.voice, "voice")
      truthy(look.skin, "skin")
    end)

    it("a " .. sex .. "'s own body mesh, if there is one, comes with the mod", function()
      if not look.mesh then return end -- the game's own male body
      local path = "ChildrenOfApocalypse/42/media/models_X/" .. look.mesh .. ".x"
      local file = io.open(path)
      truthy(file, path)
      file:close()
    end)

    it("a " .. sex .. " always starts out dressed", function()
      truthy(#look.clothes > 0, "clothes")
      for i, options in ipairs(look.clothes) do truthy(#options > 0, "piece " .. i .. " has an option") end
    end)
  end
end)

describe("ChildBody.pick", function()
  it("picks each entry of a list, over the whole random range", function()
    local list = { "a", "b", "c" }
    eq(ChildBody.pick(list, function() return 0 end), "a")
    eq(ChildBody.pick(list, function() return 0.5 end), "b")
    eq(ChildBody.pick(list, function() return 0.99 end), "c")
    eq(ChildBody.pick(list, function() return 1 end), "c", "a generator that includes 1")
  end)
end)
