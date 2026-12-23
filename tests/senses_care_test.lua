-- Domain spec: what he remarks on about first aid (COA/domain/senses/
-- TreatedPlayer, WasTreated), and what the service passes on.
local Senses = require "COA/domain/Senses"
local Child = require "COA/domain/Child"
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.basic:configFor()
local WAS = CFG.reactions.was_treated

local function wound(part, bandaged) return { part = part, bandaged = bandaged } end
local function world(now, wounds, panic)
  return { now = now, player = { x = 50, y = 0, z = 0 }, child = { x = 0, y = 0, z = 0, panic = panic or 0, wounds = wounds }, zombies = {} }
end

local function setup()
  local s, c = Senses.new(), Child.new({ random = function() return 0 end })
  return s, function(now, wounds, panic) return Senses.check(s, world(now, wounds, panic), c) end
end

describe("senses: how his first aid went", function()
  it("told at once, with the tone, even just after another remark", function()
    for tone, panic in pairs({ calm = 0, uneasy = CFG.toneUneasy, scared = CFG.toneScared, panicked = CFG.tonePanicked }) do
      local s, check = setup()
      Senses.spoke(s, 0)
      eq(check(0), nil)
      Senses.treated(s, { outcome = "done", where = "Neck" })
      local r = check(1, nil, panic)
      eq({ r.type, r.data, r.line, r.minor }, { "treated_player", { outcome = "done", where = "Neck", tone = tone }, "treatedPlayer_done_" .. tone, nil })
      eq(check(2), nil, "once")
    end
  end)

  it("he has a line for every outcome, in every tone", function()
    for _, outcome in ipairs({ "done", "no_bandage", "no_wound", "gave_up", "scared" }) do
      for _, tone in ipairs({ "calm", "uneasy", "scared", "panicked" }) do
        truthy(Templates.basic.LINES["treatedPlayer_" .. outcome .. "_" .. tone], outcome .. " " .. tone)
      end
    end
  end)
end)

describe("senses: a wound of his was bandaged", function()
  it("one he had open, now bandaged", function()
    local _, check = setup()
    check(0, { wound("Head", false), wound("Neck", false), wound("Left Hand", true) })
    local after = { wound("Head", true), wound("Neck", true), wound("Left Hand", true) }
    eq(check(1, after), nil, "not before it settles")
    local r = check(1 + WAS.quietMs, after)
    eq({ r.type, r.data, r.line }, { "was_treated", { where = { "Head", "Neck" }, tone = "calm" }, "wasTreated_calm" })
    eq(check(2 + WAS.quietMs, after), nil, "once")
  end)

  it("bandaged at his first look, or healed by itself: no news", function()
    local _, check = setup()
    check(0, { wound("Head", true), wound("Neck", false) })
    check(1, { wound("Head", true) })
    eq(check(1 + WAS.quietMs, { wound("Head", true) }), nil)
  end)

  it("taken off again before he said a word: no news, until it is back on", function()
    local _, check = setup()
    check(0, { wound("Head", false) })
    check(1, { wound("Head", true) })
    eq(check(1 + WAS.quietMs, { wound("Head", false) }), nil)
    check(2 + WAS.quietMs, { wound("Head", true) })
    eq(check(2 + 2 * WAS.quietMs, { wound("Head", true) }).type, "was_treated")
  end)

  it("another one meanwhile: he waits until you are done", function()
    local _, check = setup()
    check(0, { wound("Head", false), wound("Neck", false) })
    check(1, { wound("Head", true), wound("Neck", false) })
    eq(check(WAS.quietMs, { wound("Head", true), wound("Neck", true) }), nil)
    eq(check(1 + WAS.quietMs, { wound("Head", true), wound("Neck", true) }), nil)
    eq(check(2 * WAS.quietMs, { wound("Head", true), wound("Neck", true) }).data.where, { "Head", "Neck" })
  end)

  it("he has a line for each tone he may use", function()
    for tone in pairs(WAS.chance) do truthy(Templates.basic.LINES["wasTreated_" .. tone], tone) end
  end)
end)

describe("ChildService: first aid", function()
  local function nothing() end
  local function setupService(online, exists)
    local p = { sent = {}, said = {} }
    p.snap = { now = 0, player = { x = 1.5, y = 0.5, z = 0, seen = true, wounds = { { part = "Neck", index = 3, bleeding = true } } },
               child = { x = 0.5, y = 0.5, z = 0, panic = 0 }, firstAid = { his = {}, yours = {} }, zombies = {} }
    local s = ChildService.new({
      world = { snapshot = function() return p.snap end },
      body = { exists = function() return exists ~= false end, apply = nothing, say = function(_, t) table.insert(p.said, t) end },
      store = setmetatable({}, { __index = function() return nothing end }),
      events = { emit = function(_, type, data) if type ~= "orders_changed" then table.insert(p.sent, { type, data }) end end },
      mind = { online = function() return online end },
    }, { random = function() return 0 end })
    return s, p
  end

  it("the mind hears how it went; with none, he says so himself", function()
    local s, p = setupService(true)
    s:treatPlayer({ any = true })
    s:tick(); s:tick()
    eq(p.sent, { { "treated_player", { outcome = "no_bandage", where = "Neck", tone = "calm" } } })
    s, p = setupService(false)
    s:treatPlayer({ any = true })
    s:tick(); s:tick()
    eq(p.said, { Templates.basic.LINES.treatedPlayer_no_bandage_calm[1] })
  end)

  it("the mind knows his wounds, the player's while he sees them, and the bandages", function()
    local s, p = setupService(true)
    eq(s:firstAid(), nil, "not looked yet")
    p.snap.child.wounds = { { part = "Head", index = 1, bitten = true } }
    p.snap.firstAid.yours = { { id = 1, power = 1 } }
    s:tick()
    eq(s:firstAid(), { your_wounds = { "Head (bitten)" }, player_wounds = { "Neck (bleeding)" }, your_bandages = 0, player_bandages = 1 })
    p.snap.player.seen, p.snap.child.wounds = false, nil
    s:tick()
    eq(s:firstAid(), { your_wounds = {}, your_bandages = 0, player_bandages = 1 })
    p.snap.player.seen, p.snap.player.wounds = true, nil
    s:tick()
    eq(s:firstAid().player_wounds, {})
    s:forget()
    eq(s:firstAid(), nil, "the next child has not looked")
  end)

  it("no child: nobody to ask", function()
    local s = setupService(true, false)
    s:treatPlayer({})
    eq(s.child.treating, nil)
  end)
end)
