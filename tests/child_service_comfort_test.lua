-- Application spec: that he cries, and the player's comfort, go to the mind; with none
-- online he sobs, or says a line of his own.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()

local function nothing() end

local function setup(online)
  local snap = { now = 0, hours = 30, player = { x = 1, y = 0.5, z = 0, seen = true, wearing = {} },
                 child = { x = 0.5, y = 0.5, z = 0, panic = 0 }, zombies = {} }
  local g = { said = {}, sent = {}, snap = snap, here = true, roll = 0 }
  g.s = ChildService.new({
    world = { snapshot = function() return snap end },
    body = { exists = function() return g.here end, apply = nothing, say = function(_, text) table.insert(g.said, text) end },
    store = setmetatable({}, { __index = function() return nothing end }),
    events = { emit = function(_, type, data)
      if type == "crying" or type == "comforted" then table.insert(g.sent, { type, data }) end
    end },
    mind = { online = function() return online end },
  }, { template = Templates.cautious_smart, random = function() return g.roll end })
  return g
end

describe("ChildService: crying, and comfort", function()
  it("the mind hears that he cries, and small talk waits; with none, he only sobs", function()
    for _, online in ipairs({ true, false }) do
      local g = setup(online)
      g.s:tick()
      eq(g.s:crying(), false)
      g.s:cry()
      g.snap.now = 1
      g.s:tick()
      eq(g.s:crying(), true)
      eq(g.sent, online and { { "crying", { minor = true } } } or {})
      eq({ g.s.senses.spokeAt, g.s.senses.spokeMinor }, online and { 1, true } or {})
    end
  end)

  it("the mind hears of a hug, and whether it stopped the crying", function()
    local g = setup(true)
    g.s:tick()
    g.s:comfort("hug")
    eq(g.sent, { { "comforted", { how = "hug" } } })
    eq(g.s:mood().hope, 50 + CFG.comforts.hug.hope)
    g.s:cry()
    g.s:tick()
    g.sent, g.snap.now, g.roll = {}, CFG.comfortLineMs, 0.99
    g.s:comfort("pat")
    eq(g.sent, { { "comforted", { how = "pat", crying = true } } })
    eq(g.s.senses.talkedAt, CFG.comfortLineMs, "small talk waits")
    g.s:comfort("hug")
    eq(g.sent[2], { "comforted", { how = "hug", crying = true, calmed = true } }, "soon after, but it helped")
  end)

  it("with no mind he says a line of his own; one for several in a row", function()
    for how in pairs(CFG.comforts) do
      local g = setup(false)
      g.s:tick()
      g.s:comfort(how)
      eq(#g.said, 1, how)
      truthy(table.concat(Templates.cautious_smart.LINES["comforted_" .. how], "\n"):find(g.said[1], 1, true), g.said[1])
      g.snap.now = CFG.comfortLineMs - 1
      g.s:comfort(how)
      eq(#g.said, 1, how .. ", again")
      g.snap.now = CFG.comfortLineMs
      g.s:comfort(how)
      eq(#g.said, 2, how .. ", later")
    end
  end)

  it("no child, or before his first tick: nothing", function()
    local g = setup(true)
    g.s:comfort("hug")
    g.s:tick()
    g.here = false
    g.s:cry()
    g.s:comfort("hug")
    g.here = true
    g.s:tick()
    eq({ g.sent, g.s:crying() }, { {}, false })
  end)
end)
