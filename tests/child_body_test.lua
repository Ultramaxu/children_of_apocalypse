-- Spec: the child's body proportions (COA/domain/ChildBody.lua), the config
-- Java (Proportions) scales his bones by. Values are tuned by hand; these
-- are the rules any tuning must keep.
local ChildBody = require "COA/domain/ChildBody"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function positive(v) return type(v) == "number" and v > 0 end

describe("child body proportions", function()
  it("has an on/off switch", function()
    eq(type(ChildBody.enabled), "boolean", "enabled")
  end)

  it("has a default factor above 0 for bones it does not name", function()
    truthy(positive(ChildBody.default), "default " .. tostring(ChildBody.default))
  end)

  it("gives every named bone a factor above 0", function()
    for bone, f in pairs(ChildBody.bones) do
      truthy(positive(f), bone .. " = " .. tostring(f))
    end
  end)

  it("leaves the root-motion bone alone: its offset is distance walked, not a length", function()
    eq(ChildBody.bones.Translation_Data, 1, "Translation_Data")
  end)
end)
