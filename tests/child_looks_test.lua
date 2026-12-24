-- Spec: the child's hair and skin, changed by the player ("Looks..." on the child
-- panel, COA_Looks). With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local ChildBody = require "COA/domain/ChildBody"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function always(v) return function() return v end end
local function list(t) return { size = always(#t), get = function(_, i) return t[i + 1] end } end

local BROWN, RED = { name = "brown" }, { name = "red" }

-- Runs fn(body, him): him.hair, .natural, .color, .skin, .tied; him.reset counts the model's.
local function dressing(fn)
  local him = { hair = "PonyTail", color = BROWN, natural = BROWN, skin = "FemaleBody02", tied = "Long", reset = 0 }
  local visual = {
    getHairModel = function() return him.hair end, setHairModel = function(_, v) him.hair = v end,
    getHairColor = function() return him.color end, setHairColor = function(_, v) him.color = v end,
    setNaturalHairColor = function(_, v) him.natural = v end,
    getSkinTexture = function() return him.skin end, setSkinTextureName = function(_, v) him.skin = v end,
    setNonAttachedHair = function(_, v) him.tied = v end,
  }
  local function style(name, noChoose) return { getName = always(name), isNoChoose = always(noChoose or false) } end
  local globals = {
    getHairStylesInstance = always({ getAllMaleStyles = always(list({ style("Short"), style("Hat", true), style("Recede"), style("Picard"), style("Baldspot"), style(""),
                                                                      style("Braids") })) }),
    getText = function(key) return ({ IGUI_Hair_Short = "Short", IGUI_Hair_Braids = "Braids" })[key] or key end,
  }
  local before = {}
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(function()
    local body = (require "COA/adapters/PZBody").new()
    body.body = { getHumanVisual = always(visual), resetModel = function() him.reset = him.reset + 1 end,
                  getDescriptor = always({ getCommonHairColor = always(list({ BROWN, RED })) }) }
    fn(body, him)
  end)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

describe("the child's looks", function()
  it("to choose from: the body's styles, by name, but for a balding man's; the game's colors", function()
    dressing(function(body)
      eq(body:hairStyles(), { { id = "Braids", name = "Braids" }, { id = "Short", name = "Short" } })
      eq({ #body:hairColors(), body:hairColors()[2].name }, { 2, "red" })
    end)
  end)

  it("a haircut: that style, nothing else, and it shows", function()
    dressing(function(body, him)
      body:changeLooks({ hair = "Braids" })
      eq({ him.hair, him.tied, him.color.name, him.skin, him.reset }, { "Braids", nil, "brown", "FemaleBody02", 1 })
    end)
  end)

  it("a color: it is their own from now on", function()
    dressing(function(body, him)
      body:changeLooks({ color = RED })
      eq({ him.hair, him.tied, him.color.name, him.natural.name, him.reset }, { "PonyTail", "Long", "red", "red", 1 })
    end)
  end)

  it("a skin tone: of a son's or a daughter's body", function()
    dressing(function(body, him)
      for sex, texture in pairs({ girl = "FemaleBody04", boy = "MaleBody04" }) do
        body:changeLooks({ skin = ChildBody.skin(sex, 4) })
        eq(him.skin, texture)
      end
    end)
  end)

  it("no child: nothing", function()
    dressing(function(body, him)
      body.body = nil
      body:changeLooks({ hair = "Braids" })
      eq(him.reset, 0)
    end)
  end)

  it("every style a new child can have is one the player can choose", function()
    for _, look in pairs(ChildBody.looks) do
      for _, hair in ipairs(look.hair) do truthy(not ChildBody.notForChildren[hair], hair) end
    end
  end)
end)
