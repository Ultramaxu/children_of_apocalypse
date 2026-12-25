-- Spec: PZMom, the child's mom in the game: what the child sees of her, and the spot the debug
-- panel puts her on. Runs with a fake Java half and a fake map.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq = T.describe, T.it, T.eq

local GLOBALS = { "coaMomFind", "getSpecificPlayer", "getCell" }

local function with(fn)
  local kept = {}
  for _, name in ipairs(GLOBALS) do kept[name] = _G[name] end
  package.loaded["COA/adapters/PZMom"] = nil
  local ok, err = pcall(fn, require "COA/adapters/PZMom")
  for _, name in ipairs(GLOBALS) do _G[name] = kept[name] end
  if not ok then error(err, 0) end
end

local function child(sees)
  return { npc = function() return { getX = function() return 100 end, getY = function() return 100 end, CanSee = function() return sees end } end }
end

describe("PZMom: what the child sees of her", function()
  it("a clear line to her, near enough; with the name the snapshot gives zombies", function()
    with(function(PZMom)
      local her = setmetatable({}, { __tostring = function() return "zombie 7" end })
      local at
      coaMomFind = function(mark, x, y, z) eq({ mark, x, y, z }, { "m#0", 1, 2, 0 }); return at end
      local function find(body, x)
        at = { x = x, y = 100, z = 0, dead = false, body = her }
        return PZMom.new(body):find("m#0", { x = 1, y = 2, z = 0 })
      end
      eq(find(child(true), 116), { x = 116, y = 100, z = 0, dead = false, id = "zombie 7", seen = true })
      eq(find(child(false), 116).seen, false)
      eq(find(child(true), 116.5).seen, false, "too far")
      eq(find({ npc = function() end }, 100).seen, false, "no child")
      at = { x = 1, y = 2, z = 0, away = true }
      eq(PZMom.new(child(true)):find("m#0", { x = 1, y = 2, z = 0 }), { x = 1, y = 2, z = 0, away = true })
      at = nil
      eq(PZMom.new(child(true)):find("m#0", { x = 1, y = 2, z = 0 }), nil)
    end)
  end)
end)

describe("PZMom: near the player", function()
  local function spot(free, inSight)
    local found
    with(function(PZMom)
      getSpecificPlayer = function() return { getX = function() return 50.5 end, getY = function() return 60.5 end, getZ = function() return 0 end } end
      getCell = function()
        return { getGridSquare = function(_, x, y, z)
          return { getX = function() return x end, getY = function() return y end, getZ = function() return z end,
                   isFree = function() return free(x, y) end, isCanSee = function() return inSight(x, y) end }
        end }
      end
      found = PZMom.nearPlayer()
    end)
    return found
  end
  local function yes() return true end
  local function no() return false end

  it("ten tiles away, in sight if there is such a spot, free in any case", function()
    eq(spot(yes, yes), { x = 60, y = 60, z = 0 })
    eq(spot(yes, function(x) return x < 45 end).x < 45, true)
    eq(spot(yes, no), { x = 60, y = 60, z = 0 })
    eq(spot(no, yes), nil)
  end)
end)
