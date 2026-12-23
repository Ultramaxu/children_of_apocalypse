-- Spec: PZWorld reads how the player looks to the child from the game (the
-- part of the snapshot COA/domain/Senses needs). With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq = T.describe, T.it, T.eq

local function thing(o)
  return { class = o.class, getID = function() return o.id end, getDisplayName = function() return o.name end,
           getFullType = function() return o.type end, isRanged = function() return o.gun end,
           getMaxDamage = function() return o.damage end }
end

local AXE = thing({ class = "HandWeapon", name = "Axe", gun = false, damage = 1.5 })
local TORCH = thing({ class = "Flashlight", name = "Torch" })
local CAP = thing({ id = 4, name = "Cap", type = "Base.Hat_Cap" })

local function look(world, hands, now)
  local before = instanceof
  instanceof = function(o, class) return o ~= nil and o.class == class end
  local p = { getPrimaryHandItem = function() return hands[1] end, getSecondaryHandItem = function() return hands[2] end,
              getWornItems = function()
                return { size = function() return 1 end, get = function()
                  return { getItem = function() return CAP end, getLocation = function() return "base:hat" end }
                end }
              end }
  local ok, r = pcall(function() return world:lookAt(p, { CanSee = function(_, who) return who == p end }, now) end)
  instanceof = before
  if not ok then error(r, 0) end
  return r
end

describe("PZWorld: how the player looks", function()
  local PZWorld = (require "COA/adapters/PZWorld")

  it("clothes, and the weapon in either hand", function()
    local wearing = { { id = 4, name = "Cap", type = "Base.Hat_Cap", location = "base:hat" } }
    local axe = { name = "Axe", gun = false, damage = 1.5 }
    eq(look(PZWorld.new(), { AXE, AXE }, 0), { seen = true, wearing = wearing, weapon = axe })
    eq(look(PZWorld.new(), { TORCH, AXE }, 0).weapon, axe, "the other hand")
    eq(look(PZWorld.new(), { TORCH }, 0).weapon, nil, "no weapon")
    eq(look(PZWorld.new(), {}, 0).weapon, nil, "empty hands")
  end)

  it("not read again every tick", function()
    local world = PZWorld.new()
    look(world, {}, 1000)
    eq(look(world, { AXE }, 1001).weapon, nil)
    eq(look(world, { AXE }, 2000).weapon.name, "Axe")
  end)
end)
