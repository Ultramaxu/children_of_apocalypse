-- Spec: the child's water in the game: which of his things he can fill (PZWorld),
-- and filling them at a tap with the game's own action (PZBody). With fakes of
-- the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local PZWorld = require "COA/adapters/PZWorld"
local PZBody = require "COA/adapters/PZBody"
local describe, it, eq = T.describe, T.it, T.eq

local function always(v) return function() return v end end
local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end

local function with(globals, fn)
  local before = {}
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(fn)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

-- A thing that holds liquid. o: { filled, capacity, water = all of it is, takes = it lets water in, tainted, poison }
local function vessel(id, o)
  local fc = { isEmpty = always(o.filled == 0), getFilledRatio = always(o.filled), getCapacity = always(o.capacity or 1),
               getPrimaryFluid = always(o.filled > 0 and { isCategory = always(true) } or nil),
               isAllCategory = always(o.water ~= false), canAddFluid = always(o.takes ~= false), isTainted = always(o.tainted or false),
               isPoisonous = always(o.poison or false) }
  return { getID = always(id), getDisplayName = always("Bottle " .. id), getFluidContainer = always(fc) }
end

describe("PZWorld: what he can fill with water", function()
  it("empty, or with water in it; not other drinks, bad water, big cans, nor what takes no water", function()
    local things = { vessel(1, { filled = 0 }), vessel(2, { filled = 0.5 }), vessel(3, { filled = 0.5, water = false }),
                     vessel(4, { filled = 0.5, tainted = true }), vessel(5, { filled = 0, capacity = 10 }), vessel(6, { filled = 0, takes = false }),
                     vessel(7, { filled = 0.5, poison = true }), { getFluidContainer = always(nil) } }
    local npc = { getInventory = always({ getAllEvalRecurse = function(_, keep)
      local kept = {}
      for _, thing in ipairs(things) do if keep(thing) then kept[#kept + 1] = thing end end
      return list(kept)
    end }) }
    with({ instanceof = always(false), FluidCategory = { Beverage = "drink", Water = "water" }, Fluid = { Water = "water" } }, function()
      local p = PZWorld.new():pantry(npc, 0)
      eq(p.bottles, { { id = 1, name = "Bottle 1", filled = 0 }, { id = 2, name = "Bottle 2", filled = 0.5 } })
      local bad = {}
      for i, d in ipairs(p.drinks) do bad[i] = d.id .. " " .. tostring(d.bad) end
      eq(bad, { "2 nil", "3 nil", "4 tainted", "7 poison" }, "those with something in them are drinks, not all good")
      eq(p.foods, {})
    end)
  end)
end)

describe("PZWorld: what is bad for him", function()
  local function food(o)
    return { food = true, getHungChange = always(o.hunger or -0.2), isRotten = always(o.rotten or false), isBurnt = always(o.burnt or false),
             isFrozen = always(o.frozen or false), isTainted = always(o.tainted or false), poison = o.poison, getOpeningRecipe = always(o.opens),
             isbDangerousUncooked = always(o.meat or false), isCooked = always(o.cooked or false),
             getScriptItem = always({ isCantEat = always(o.cantEat or false) }) }
  end
  local npc = { isKnownPoison = function(_, item) return item.poison == true end }
  local function bad(o)
    local out
    with({ instanceof = function(i, class) return class == "Food" and i.food == true end }, function() out = PZWorld.badness(food(o), npc) end)
    return out
  end

  it("food: why he would not eat it as it is, the plainest reason first", function()
    eq({ bad({}), bad({ meat = true, cooked = true }) }, {})
    eq({ bad({ rotten = true, meat = true }), bad({ cantEat = true, opens = "OpenCannedFood" }), bad({ cantEat = true }), bad({ meat = true, frozen = true }),
         bad({ meat = true, burnt = true }), bad({ frozen = true }), bad({ poison = true }), bad({ tainted = true }), bad({ hunger = 0 }) },
       { "rotten", "closed", "inedible", "raw", "burnt", "frozen", "poison", "tainted", "inedible" })
  end)
end)

describe("PZBody: at the tap", function()
  -- Runs fn(g): what he queued, put away, and whether his pantry was read again.
  local function filling(o, fn)
    local g = { queue = {}, away = {}, read = 0, log = {}, cleared = 0 }
    local tap = { hasWater = always(o.dry ~= true), isTaintedWater = always(false), getProperties = always(nil),
                  canTransferFluidTo = function(_, fc) return fc ~= "no water" end }
    local npc = {}
    local things = { [1] = { getFluidContainer = always("a bottle") }, [2] = { getFluidContainer = always("no water") }, [3] = { getFluidContainer = always("a flask") } }
    with({ getCell = always({ getGridSquare = always(not o.gone and { getObjects = always(list({ { hasWater = always(false) }, tap })) } or nil) }),
           ISTimedActionQueue = { clear = function() g.cleared = g.cleared + 1 end, add = function(a) g.queue[#g.queue + 1] = a end },
           ISTakeWaterAction = {
             new = function(class, who, item, from)
               return setmetatable({ item = item or "drinks", right = who == npc and from == tap }, { __index = class })
             end,
             perform = function(a) a.performed = true end } },
      function()
        local body = PZBody.new(function(line) g.log[#g.log + 1] = line end)
        body.body = npc
        body.toHand = function(id, from) return from == "his" and things[id] or nil end
        body.putAway = function(item) g.away[#g.away + 1] = item end
        body.onConsumed = function() g.read = g.read + 1 end
        body:fill({ x = 1, y = 2, z = 0, ids = o.ids, drink = o.drink or false })
        fn(g, things)
      end)
  end

  it("he drinks first, then fills each that takes water; each goes back in his bag, full", function()
    filling({ ids = { 1, 2, 3, 9 }, drink = true }, function(g, things)
      eq(#g.queue, 3)
      eq(g.queue[1].item, "drinks")
      eq({ g.queue[2].item == things[1], g.queue[3].item == things[3] }, { true, true })
      for _, a in ipairs(g.queue) do
        eq(a.right, true, "he, at that tap")
        a:perform()
        eq(a.performed, true, "the game's own part")
      end
      eq({ #g.away, g.away[1] == things[1], g.read }, { 2, true, 3 })
      eq(g.cleared, 1, "what he was doing")
    end)
  end)

  it("not thirsty: he only fills", function()
    filling({ ids = { 1 } }, function(g) eq(#g.queue, 1) end)
  end)

  it("the tap is dry, or gone: nothing", function()
    filling({ ids = { 1 }, drink = true, dry = true }, function(g) eq(#g.queue, 0) end)
    filling({ ids = { 1 }, drink = true, gone = true }, function(g) eq(#g.queue, 0) end)
  end)
end)
