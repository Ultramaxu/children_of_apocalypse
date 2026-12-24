-- Application spec: what he notices (COA/domain/Senses) goes to the mind with
-- its tone, or, with none online, he says a line of his own in that tone.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq = T.describe, T.it, T.eq

local CFG = Templates.basic:configFor()
local ARMED, GIVEN = CFG.reactions.player_armed, CFG.reactions.belongings
local AXE = { name = "Axe", gun = false, damage = CFG.weaponMinDamage }

local function nothing() end

local function setup(online)
  local snap = { now = 0, player = { x = 0.5, y = 0.5, z = 0, seen = true, wearing = {} },
                 child = { x = 0.5, y = 0.5, z = 0, panic = 0 }, zombies = {} }
  local p = { snap = snap, said = {}, sent = {} }
  local s = ChildService.new({
    world = { snapshot = function() return snap end },
    body = { exists = function() return true end, apply = nothing, despawn = nothing,
             say = function(_, text) table.insert(p.said, text) end },
    store = setmetatable({}, { __index = function() return nothing end }),
    events = { emit = function(_, type, data)
      if type ~= "orders_changed" and type ~= "child_despawned" then table.insert(p.sent, { type, data }) end
    end },
    mind = { online = function() return online end },
  }, { random = function() return 0 end })
  function p.draw(weapon)
    snap.player.weapon = weapon
    s:tick()
    snap.now = snap.now + ARMED.quietMs
    s:tick()
  end
  s:tick()
  return s, p
end

describe("ChildService: what he notices", function()
  it("the mind hears it, with the tone", function()
    local s, p = setup(true)
    p.snap.child.panic = CFG.toneUneasy
    p.draw(AXE)
    eq(p.sent, { { "player_armed", { weapon = "Axe", kind = "melee", tone = "uneasy", minor = true } } })
    eq(p.said, {})
  end)

  it("with no mind online he says a line in that tone", function()
    for tone, panic in pairs({ calm = 0, uneasy = CFG.toneUneasy, scared = CFG.toneScared }) do
      local s, p = setup(false)
      p.snap.child.panic = panic
      p.draw(AXE)
      eq(p.said, { (Templates.basic.LINES["playerArmed_" .. tone][1]:gsub("{weapon}", "Axe")) }, tone)
      eq(p.sent, {})
    end
  end)

  it("panicked: not a word, to anyone", function()
    for _, online in ipairs({ true, false }) do
      local s, p = setup(online)
      p.snap.child.panic = CFG.tonePanicked
      p.draw(AXE)
      eq({ p.said, p.sent }, { {}, {} })
    end
  end)

  it("a remark starts the cooldown; news he has no words for does not", function()
    for _, case in ipairs({ { online = true, armed = 0 }, { online = false, armed = 1 } }) do
      local s, p = setup(case.online)
      s:belongingsChanged("given", { id = 1, name = "Apple" })
      s:tick()
      p.snap.now = GIVEN.quietMs
      s:tick()
      p.sent = {}
      p.draw(AXE)
      eq(#p.sent + #p.said, case.armed, case.online and "with a mind" or "without")
    end
  end)

  it("something urgent, and small remarks wait", function()
    for _, online in ipairs({ true, false }) do
      local s, p = setup(online)
      p.snap.player.health = 100
      s:tick()
      p.snap.player.health = 0
      s:tick()
      eq(#p.sent + #p.said, 1, "player_hurt")
      p.draw(AXE)
      eq(#p.sent + #p.said, 1)
    end
  end)

  it("how the player looks to him, for the mind; the next child has yet to look", function()
    local s, p = setup(true)
    p.draw(AXE)
    eq(s:playerLook(), { wearing = {}, holding = "Axe" })
    s:despawn()
    eq(s:playerLook(), nil)
  end)

  it("how many dead bodies he sees, for the mind; the next child has yet to look", function()
    local s, p = setup(true)
    p.snap.bodies = { { id = "a", seen = true }, { id = "b", seen = false }, { id = "c", seen = true } }
    s:tick()
    eq(s:bodiesInSight(), 2, "those in his sight")
    p.snap.bodies = nil
    s:tick()
    eq(s:bodiesInSight(), 0, "none about")
    p.snap.bodies = { { id = "a", seen = true } }
    s:tick()
    s:despawn()
    eq(s:bodiesInSight(), 0)
  end)
end)
