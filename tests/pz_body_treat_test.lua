-- Spec: PZBody bandages the player with the game's own action, the child as
-- the doctor. With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local REACH = 3

-- Runs fn(game) with the game faked: the child treats the player's neck.
local function treating(from, fn)
  local before = {}
  local PARTS = { [0] = "hand", [3] = "neck" }
  local g = { queued = {}, asked = {}, back = {}, log = {}, cleared = 0, stopped = 0, cancelled = 0, dist = 1, z = 0, holds = true }
  g.item = { getDisplayName = function() return "Bandage" end }
  local player = {
    getBodyDamage = function() return { getBodyParts = function() return { get = function(_, i) return PARTS[i] end } end } end,
    getZ = function() return g.z end,
  }
  local him = {
    getZ = function() return 0 end,
    DistTo = function(_, other) return other == player and g.dist or nil end,
    getInventory = function() return { contains = function(_, what) return g.holds and what == g.item end } end,
  }
  local globals = {
    getSpecificPlayer = function() return player end,
    ISTimedActionQueue = { clear = function() g.cleared = g.cleared + 1 end, add = function(a) g.queued[#g.queued + 1] = a end },
    ISApplyBandage = {
      new = function(class, doctor, patient, what, part, on)
        return setmetatable({ doctor = doctor == him, patient = patient == player, item = what, part = part, on = on,
                              stopOnWalk = true, stopOnRun = true, stopOnAim = true }, { __index = class })
      end,
      isValid = function() return false end, -- the game's: not once the patient moved
      stop = function() g.stopped = g.stopped + 1 end,
      forceCancel = function() g.cancelled = g.cancelled + 1 end,
    },
  }
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(function()
    local body = (require "COA/adapters/PZBody").new(function(line) g.log[#g.log + 1] = line end)
    body.body = him
    body.toHand = function(id, whose) g.asked[#g.asked + 1] = id .. " " .. whose; return g.item end
    body.handBack = function(id) g.back[#g.back + 1] = id end
    function g.start() body:treat({ index = 3, id = 7, from = from, reach = REACH }) end
    fn(g)
  end)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

describe("PZBody: bandaging the player", function()
  it("takes the bandage in hand, and puts it on that part", function()
    treating("yours", function(g)
      g.start()
      eq(g.asked, { "7 yours" })
      eq(g.cleared, 1, "what he was doing")
      eq(#g.queued, 1)
      local a = g.queued[1]
      eq({ a.doctor, a.patient, a.item == g.item, a.part, a.on }, { true, true, true, "neck", true })
      eq(g.back, {})
    end)
  end)

  it("the bandage gone since: nothing (he tries again)", function()
    treating("yours", function(g)
      g.item = nil
      g.start()
      eq(#g.queued, 0)
    end)
  end)

  it("goes on while the player is within reach on that floor, moving or not, and he has the bandage", function()
    treating("yours", function(g)
      g.start()
      local a = g.queued[1]
      eq({ a.stopOnWalk, a.stopOnRun, a.stopOnAim }, { false, false, false })
      g.dist = REACH
      truthy(a:isValid(), "just within reach")
      g.dist = REACH + 0.1
      falsy(a:isValid(), "too far")
      g.dist, g.z = 1, 1
      falsy(a:isValid(), "another floor")
      g.z, g.holds = 0, false
      falsy(a:isValid(), "the bandage is gone")
    end)
  end)

  it("cut short or never begun: the player's bandage goes back, and the log says why", function()
    for _, how in ipairs({ "stop", "forceCancel" }) do
      treating("yours", function(g)
        g.start()
        g.dist = REACH + 1
        g.queued[1][how](g.queued[1])
        eq({ g.stopped, g.cancelled }, how == "stop" and { 1, 0 } or { 0, 1 }, "the game's own part")
        eq(g.back, { 7 })
        truthy(g.log[#g.log]:find("cut short: the player is out of reach", 1, true), g.log[#g.log])
      end)
    end
  end)

  it("cut short with his own bandage: he keeps it", function()
    treating("his", function(g)
      g.start()
      g.queued[1]:stop()
      eq(g.back, {})
      truthy(g.log[#g.log]:find("cut short: interrupted", 1, true), g.log[#g.log])
      g.holds = false
      g.queued[1]:stop()
      truthy(g.log[#g.log]:find("cut short: the bandage is gone", 1, true), g.log[#g.log])
    end)
  end)
end)
