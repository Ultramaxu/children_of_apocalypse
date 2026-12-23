-- Spec: PZBody bandages the player with the game's own action, the child as
-- the doctor. With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq = T.describe, T.it, T.eq

describe("PZBody: bandaging the player", function()
  local function treat(item)
    local before = {}
    local queued, asked, cleared = {}, {}, 0
    local PARTS = { [0] = "hand", [3] = "neck" }
    local player = { getBodyDamage = function() return { getBodyParts = function() return { get = function(_, i) return PARTS[i] end } end } end }
    local globals = {
      getPlayer = function() return player end,
      ISTimedActionQueue = { clear = function() cleared = cleared + 1 end, add = function(a) queued[#queued + 1] = a end },
      ISApplyBandage = { new = function(_, doctor, patient, what, part, on)
        return { doctor = doctor, mine = patient == player, item = what, part = part, on = on }
      end },
    }
    for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
    local ok, err = pcall(function()
      local body = (require "COA/adapters/PZBody").new(function() end)
      body.body = "him"
      body.toHand = function(id, from) asked[#asked + 1] = id .. " " .. from; return item end
      body:treat({ index = 3, id = 7, from = "yours" })
    end)
    for k, v in pairs(before) do _G[k] = v or nil end
    if not ok then error(err, 0) end
    return queued, asked, cleared
  end

  it("takes the bandage in hand, and puts it on that part", function()
    local gauze = { getDisplayName = function() return "Bandage" end }
    local queued, asked, cleared = treat(gauze)
    eq(asked, { "7 yours" })
    eq(cleared, 1, "what he was doing")
    eq(#queued, 1)
    eq({ queued[1].doctor, queued[1].mine, queued[1].item == gauze, queued[1].part, queued[1].on }, { "him", true, true, "neck", true })
  end)

  it("the bandage gone since: nothing (he tries again)", function() eq(#treat(nil), 0) end)
end)
