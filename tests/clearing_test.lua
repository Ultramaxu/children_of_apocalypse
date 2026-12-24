-- Domain spec: the player clears zombies out (COA/domain/Clearing). The child
-- follows their kills, and gets used to it, one time after another.
local Clearing = require "COA/domain/Clearing"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq = T.describe, T.it, T.eq

local CFG = Templates.cautious_smart:configFor()
local GAP, ENOUGH, USED = CFG.clearingGapMs, CFG.clearingKills, CFG.clearingUsedTo

local function see(s, now, kills) Clearing.update(s, { now = now, player = { kills = kills } }, CFG) end

describe("Clearing: the player kills zombies", function()
  it("kills from before he looked, or none, are nothing", function()
    local s = Clearing.new()
    see(s, 0, 40)
    see(s, 1, 40)
    see(s, 2, nil)
    eq(Clearing.now(s, 2, CFG), nil)
  end)

  it("one zombie is not clearing them out: how many, no more", function()
    local s = Clearing.new()
    see(s, 0, 40)
    see(s, 1, 40 + ENOUGH - 1)
    eq(Clearing.now(s, 1, CFG), { kills = ENOUGH - 1 })
    eq(Clearing.state(s), nil, "nothing to save")
  end)

  it("enough of them, one after the other: the first time, told until it has been quiet a while", function()
    local s = Clearing.new()
    see(s, 0, 0)
    for i = 1, ENOUGH + 1 do see(s, i * GAP, i) end
    local last = (ENOUGH + 1) * GAP
    local first = { kills = ENOUGH + 1, times = 1, habit = "first" }
    eq(Clearing.now(s, last + GAP, CFG), first)
    eq(Clearing.now(s, last + GAP + 1, CFG), nil)
    eq(Clearing.state(s), 1)
  end)

  it("a quiet while in between: another time, its kills counted afresh", function()
    local s = Clearing.new()
    see(s, 0, 0)
    see(s, 1, ENOUGH)
    see(s, 2 + GAP, ENOUGH + 1)
    eq(Clearing.now(s, 2 + GAP, CFG), { kills = 1 })
    see(s, 3 + GAP, 2 * ENOUGH)
    eq(Clearing.now(s, 3 + GAP, CFG), { kills = ENOUGH, times = 2, habit = "again" })
  end)

  it("time after time he gets used to it; saved, he still is", function()
    for times, habit in pairs({ [USED - 1] = "again", [USED] = "used_to_it", [USED + 1] = "used_to_it" }) do
      local s = Clearing.new(times - 1)
      see(s, 0, 7)
      see(s, 1, 7 + ENOUGH)
      eq(Clearing.now(s, 1, CFG).habit, habit, tostring(times))
      eq(Clearing.state(s), times)
    end
  end)

  it("another character of the player's, with fewer kills: counted from there", function()
    local s = Clearing.new()
    see(s, 0, 50)
    see(s, 1, 0)
    see(s, 2, 1)
    eq(Clearing.now(s, 2, CFG), { kills = 1 })
  end)
end)

describe("Clearing: a child follows it", function()
  local function world(now, kills)
    return { now = now, hours = 1, hour = 12, zombies = {}, player = { x = 1.5, y = 0.5, z = 0, kills = kills, seen = true },
             child = { x = 0.5, y = 0.5, z = 0, walking = false, dead = false, panic = 0, hurt = {}, path = {} } }
  end
  local function child(mood) return Child.new({ template = Templates.cautious_smart, mood = mood, random = function() return 0.99 end }) end

  it("each tick; it is saved with his mood, and tells how the encounter went", function()
    local c = child()
    c:decide(world(0, 0))
    c:decide(world(1, ENOUGH))
    eq(c:moodState().clearings, 1)
    c:takeNews()
    c.behavior:encounterOver(c, 0, 1, 3)
    local d = c:takeNews()[1].data
    eq({ d.zombies, d.kills, d.times, d.habit }, { 3, ENOUGH, 1, "first" })

    local again = child(c:moodState())
    again:decide(world(0, ENOUGH))
    again:decide(world(1, 2 * ENOUGH))
    eq(again:playerClearing(1), { kills = ENOUGH, times = 2, habit = "again" })
  end)

  it("no kills: nothing of it", function()
    local c = child()
    c:decide(world(0, 5))
    eq({ c:playerClearing(0), c:moodState().clearings }, {})
  end)
end)
