-- Application spec: a new child is a new child. What the service kept about
-- the last one, who died or was sent away, is not theirs: secrets, where they
-- were, what had just happened to them. The home, the areas to avoid and the
-- house rules stay: they belong to the save.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()
local MALL = { name = "the mall", x = 50, y = 0, z = 0, radius = 10 }
local NO_TV = { kind = "forbid", text = "no TV", activity = "tv" }

local function setup()
  local p = { events = {}, present = true }
  p.snap = { now = 0, hours = 100, hour = 12, player = { x = 0.5, y = 0.5, z = 0, health = 100 }, zombies = {} }
  function p.child(x) p.snap.child = { x = x, y = 0.5, z = 0, walking = false, dead = false, health = 100, hurt = {} } end
  p.child(0.5)
  local body = { exists = function() return p.present end, waiting = function() return false end, apply = function() end, say = function() end,
                 release = function() p.present = false end, despawn = function() p.present = false end,
                 spawnNearPlayer = function() p.present = true; return true end }
  local store = setmetatable({}, { __index = function() return function() end end })
  local s = ChildService.new({ world = { snapshot = function() return p.snap end }, body = body, store = store,
                               events = { emit = function(_, type, data) table.insert(p.events, { type = type, data = data }) end },
                               mind = { online = function() return true end } },
                             { random = function() return 0 end })
  return s, p
end

local function heard(p, type)
  local out = {}
  for _, e in ipairs(p.events) do if e.type == type then out[#out + 1] = e.data end end
  return out
end

-- The ways a child goes.
local GONE = {
  died = function(s, p) p.snap.child.dead = true; s:tick() end,
  ["was sent away"] = function(s) s:despawn() end,
}

for how, go in pairs(GONE) do
  describe("ChildService: a new child, after the last one " .. how, function()
    -- The next one, spawned at x.
    local function another(s, p, x)
      go(s, p)
      p.child(x or 0.5)
      p.events = {}
      s:spawn("girl")
      s:tick()
    end

    it("does not know their secrets", function()
      local s, p = setup()
      s.child.news = { { type = "rule_secret", data = { rule = "no TV", activity = "tv" } } }
      s:tick()
      eq(#s:secrets(), 1)
      another(s, p)
      eq(s:secrets(), {})
    end)

    it("keeps the save's home, areas to avoid and house rules", function()
      local s, p = setup()
      s:setHome({ name = "home", x = 5, y = 5, z = 0 })
      s:avoid(MALL)
      s:addHouseRule(NO_TV)
      another(s, p)
      eq({ s:places().home.name, #s:places().avoid, #s:houseRules().rules }, { "home", 1, 1 })
    end)

    it("starting in an area to avoid is no news; coming into the one the last was in is", function()
      local s, p = setup()
      s:avoid(MALL)
      s:tick()
      another(s, p, 50.5)
      eq(#heard(p, "entered_avoid_area"), 0, "starts in it")
      another(s, p, 0.5)
      p.snap.child.x = 50.5
      s:tick()
      eq(#heard(p, "entered_avoid_area"), 1, "comes into it")
    end)

    it("the player was away from the last one, not from this one", function()
      local s, p = setup()
      p.snap.player.x = 0.5 + CFG.absenceTiles + 1
      s:tick()
      p.snap.hours = 100 + CFG.absenceHours
      another(s, p, p.snap.player.x)
      eq(#heard(p, "player_back"), 0)
    end)

    it("the first time they are hurt is told, however lately the last one was", function()
      local s, p = setup()
      s:tick()
      p.snap.child.health = 100 - CFG.hurtMinDrop
      s:tick()
      eq(#heard(p, "child_hurt"), 1, "the last one")
      another(s, p)
      p.snap.child.health = 100 - CFG.hurtMinDrop
      s:tick()
      eq(#heard(p, "child_hurt"), 1, "the new one")
    end)
  end)
end
