-- Spec: asleep (cautious_smart). His eyes are shut: he sees nothing, and what is
-- on TV passes him by. What wakes him: a zombie he hears, a loud TV or radio near
-- him, the player hurt near him, being hurt, a word of the player's. Woken, he
-- comes to the player, if they are in the house, as when talked to.
local ChildService = require "COA/app/ChildService"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local Wakeups = require "COA/domain/Wakeups"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 40, y2 = 40 } }
local BED = { x = 16, y = 16, z = 0, room = "bedroom" }
local LOUD, QUIET = CFG.noiseVolume, CFG.noiseVolume - 0.01

local function said(o)
  local line = { text = "Hello.", x = 18, y = 16, z = 0, source = "tv", channel = "PawsTV", volume = LOUD }
  for k, v in pairs(o or {}) do line[k] = v end
  return line
end

-- A child asleep in his bed at night, 20 tiles from the player. g.tick(change)
-- is the next second; g.sent: what the mind was told.
local function sleeper(o)
  o = o or {}
  local g = { sent = {}, said = {}, now = 0, player = { x = 36.5, y = 16.5 } }
  local function nothing() end
  local function snapshot()
    local w = { now = g.now, hour = CFG.bedtimeHour + 1, hours = 100, zombies = {}, bodies = {}, weather = {},
                player = { x = g.player.x, y = g.player.y, z = 0, seen = true, sneaking = false, health = 100, wounds = {}, wearing = {} },
                child = { x = 16.5, y = 16.5, z = 0, walking = g.walking or false, dead = false, panic = 0, health = 100, hurt = {},
                          hearing = 3, room = "bedroom", path = {}, pantry = { foods = {}, drinks = {} } } }
    if g.change then g.change(w) end
    g.w = w
    return w
  end
  local layout = { rooms = {}, windows = {}, seats = {}, tvs = {}, beds = { BED } }
  g.s = ChildService.new({
    world = { snapshot = snapshot, homeLayout = function() return layout end },
    body = { exists = function() return true end, adoptLoaded = function() return true end, apply = function(_, i) g.intent = i end,
             say = function(_, t) g.said[#g.said + 1] = t end },
    store = setmetatable({ loadPlaces = function() return Places.withHome(Places.empty(), HOME) end,
                           loadOrders = function() return { kind = "stay", x = 5, y = 5, z = 0 } end },
                         { __index = function() return nothing end }),
    events = { emit = function(_, type, data) g.sent[#g.sent + 1] = { type = type, data = data } end },
    mind = { online = function() return not o.alone end },
  }, { template = Templates.cautious_smart, random = function() return 0 end })
  g.s:adoptLoaded()
  function g.tick(change, ms)
    g.now, g.change = g.now + (ms or 1000), change
    g.s:tick()
  end
  function g.told(type)
    local n = 0
    for _, e in ipairs(g.sent) do if e.type == type then n = n + 1 end end
    return n
  end
  g.tick()
  g.walking = true
  g.tick()
  g.walking = false
  g.tick()
  eq(g.intent.posture, "sleep")
  g.sent = {}
  return g
end

local function zombie(d, seen) return { id = "z", x = 16.5 + d, y = 16.5, z = 0, seen = seen ~= false } end

describe("asleep: his eyes are shut", function()
  it("a zombie in sight does not wake him, nor scare him; one he hears does", function()
    local g = sleeper()
    for _ = 1, 20 do g.tick(function(w) w.zombies = { zombie(5) } end) end
    eq({ g.intent.posture, g.s:mood().alert }, { "sleep", 0 })
    g.tick(function(w) w.zombies = { zombie(2.5, false) } end)
    truthy(g.intent.posture ~= "sleep")
  end)

  it("awake, he sees it", function()
    local g = sleeper()
    g.s:playerTalked()
    g.tick(function(w) w.zombies = { zombie(5) } end)
    eq(g.intent.move.kind, "flee")
  end)

  it("what the game holds of the zombies is left as it was", function()
    local g, z = sleeper(), zombie(5)
    g.tick(function(w) w.zombies = { z } end)
    eq(z.seen, true)
  end)

  it("a crowd, a bite, the player back after long: he hears of them when he is awake", function()
    local g = sleeper()
    local function crowd(w)
      for i = 1, CFG.manyZombies + 1 do w.zombies[i] = { id = i, x = 16.5 + CFG.manyZombiesRange - 1, y = 16.5, z = 0, seen = false } end
      w.player.x = 17.5
      w.player.wounds = { { part = "Neck", bitten = true } }
    end
    g.s.wakeups.bites = {}
    g.s.wakeups.awaySince = 100 - CFG.absenceHours
    g.tick(crowd)
    eq(#g.sent, 0)
    g.s:playerTalked()
    g.tick(crowd)
    eq({ g.told("zombies_many"), g.told("player_bitten"), g.told("player_back") }, { 1, 1, 1 })
  end)

  it("the player changes clothes: he has not seen it", function()
    local g = sleeper()
    local function dressed(w)
      w.player.x, w.player.wearing = 17.5, { { id = 1, name = "Hat", location = "base:hat" } }
    end
    g.tick(dressed)
    eq(g.s:playerLook(), nil)
    g.s:playerTalked()
    g.tick(dressed)
    eq(g.s:playerLook().wearing, { "Hat" })
  end)

  it("on TV: he did not hear it", function()
    local g = sleeper()
    g.tick(function(w) w.heard = { said({ volume = QUIET }) } end)
    eq({ g.intent.posture, g.s:heard() }, { "sleep", nil })
  end)
end)

describe("asleep: a loud TV or radio", function()
  it("near him wakes him, and he comes to the player to say so", function()
    local g = sleeper()
    g.tick(function(w) w.heard = { said() } end)
    eq(g.sent, { { type = "woken", data = { by = "tv", channel = "PawsTV" } } })
    eq({ g.intent.posture, g.intent.move.kind, g.s:homeActivity() }, { "stand", "approach", "talk" })
    truthy(g.s:heard(), "awake, he hears what is on")
    g.tick(nil, CFG.talkHoldMs)
    eq(g.intent.move, { kind = "goto", x = 16, y = 16, z = 0 }, "back to bed")
  end)

  it("with no mind he has a line for it", function()
    local g = sleeper({ alone = true })
    g.tick(function(w) w.heard = { said() } end)
    eq(g.said, { Templates.cautious_smart.LINES.tooLoud[1] })
  end)

  it("not a quiet one, nor one far off or on another floor, nor of unknown volume", function()
    local far = 16.5 + CFG.hearBroadcastTiles
    for name, o in pairs({ quiet = { volume = QUIET }, far = { x = far + 0.1, y = 16.5 }, floor = { z = 1 } }) do
      local g = sleeper()
      g.tick(function(w) w.heard = { said(o) } end)
      eq({ #g.sent, g.intent.posture }, { 0, "sleep" }, name)
    end
    local g = sleeper()
    g.tick(function(w) w.heard = { said() }; w.heard[1].volume = nil end)
    eq(#g.sent, 0, "unknown")
    g.tick(function(w) w.heard = { said({ volume = QUIET }), said({ x = far, y = 16.5 }) } end)
    eq(#g.sent, 1, "the second one, just near enough")
  end)

  it("still on, it wakes him again only after noiseAgainMs", function()
    local g = sleeper()
    local function loud(w) w.heard = { said() } end
    g.tick(loud)
    g.s.child.talk = nil
    g.tick()
    g.walking = true
    g.tick()
    g.walking = false
    g.tick()
    eq(g.intent.posture, "sleep")
    g.tick(loud, CFG.noiseAgainMs - 3001)
    eq(g.told("woken"), 1)
    g.tick(loud, 1)
    eq(g.told("woken"), 2)
  end)

  it("awake, it is only a loud TV", function()
    local s = Wakeups.new()
    eq(#Wakeups.check(s, { now = 0, player = { x = 0, y = 0, z = 0 }, child = { x = 16.5, y = 16.5, z = 0 }, heard = { said() } }, CFG), 0)
  end)
end)

describe("asleep: someone is hurt", function()
  local function hurt(g, health, x)
    g.player.x = x or g.player.x
    g.tick()
    g.sent = {}
    g.tick(function(w) w.player.health = health end)
  end

  it("the player, near him: he gets up and comes", function()
    local g = sleeper()
    hurt(g, 100 - CFG.hurtMinDrop, 16.5 + CFG.hurtWakesTiles)
    eq({ g.told("player_hurt"), g.intent.move.kind, g.s:homeActivity() }, { 1, "approach", "talk" })
  end)

  it("the player, farther off: he sleeps on, and says nothing", function()
    local g = sleeper()
    hurt(g, 100 - CFG.hurtMinDrop, 16.5 + CFG.hurtWakesTiles + 0.1)
    eq({ #g.sent, g.intent.posture }, { 0, "sleep" })
  end)

  it("he himself", function()
    local g = sleeper()
    g.tick(function(w) w.child.health = 100 - CFG.hurtMinDrop end)
    eq({ g.told("child_hurt"), g.s:homeActivity() }, { 1, "talk" })
  end)
end)

describe("asleep: or not", function()
  it("on his way to bed after a talk's last word he is awake; in it he sleeps", function()
    local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end })
    eq(c:asleep(0), false)
    c.sleeping = "bed"
    eq(c:asleep(0), true)
    c:talkedTo(0)
    eq(c:asleep(0), false)
    c.talk.toBed = true
    eq(c:asleep(0), true)
  end)
end)
