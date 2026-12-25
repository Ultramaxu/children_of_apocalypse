-- Application spec: the mind chooses what he does at home (doAtHome) and sends
-- him looking for things (lookFor); the service checks it can be done, opens
-- containers for him (the house port), and passes on how it went.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local FRIDGE = { id = "f", x = 6, y = 5, z = 0, spotX = 5, spotY = 5, what = "Fridge", room = "kitchen" }

local function nothing() end

local function setup(o)
  o = o or {}
  local g = { said = {}, sent = {}, opened = {}, asked = 0 }
  g.snap = { now = 0, hours = 100, hour = 12, player = { x = 100.5, y = 100.5, z = 0 }, zombies = {},
             child = { x = 5.5, y = 5.5, z = 0, walking = false, hurt = {}, room = "kitchen", path = {} } }
  g.s = ChildService.new({
    world = { snapshot = function() return g.snap end,
              homeLayout = function() return { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = {} } end },
    body = { exists = function() return not o.nobody end, adoptLoaded = function() return true end, apply = nothing,
             say = function(_, t) table.insert(g.said, t) end },
    store = setmetatable({ loadPlaces = function() return { home = HOME, avoid = {} } end,
                           loadOrders = function() return { kind = o.orders or "follow" } end },
                         { __index = function() return nothing end }),
    events = { emit = function(_, type, data) g.sent[#g.sent + 1] = { type, data } end },
    mind = { online = function() return o.online ~= false end },
    house = not o.noHouse and { spots = function() g.asked = g.asked + 1; return { FRIDGE } end,
              lookIn = function(_, id) table.insert(g.opened, id); return { { name = "Hammer", type = "Hammer", category = "Tool" } } end } or nil,
  }, { template = o.template or Templates.cautious_smart, random = function() return 0 end })
  g.s:adoptLoaded()
  function g.emitted(type)
    local out = {}
    for _, e in ipairs(g.sent) do if e[1] == type then out[#out + 1] = e[2] end end
    return out
  end
  return g
end

describe("ChildService: something to do at home", function()
  it("he stays, and does it", function()
    local g = setup()
    g.s:tick()
    eq(g.s:doAtHome({ activity = "read" }), true)
    eq(g.s:orders().kind, "stay")
    g.s:tick()
    eq(g.s:homeActivity(), "read")
  end)

  it("staying already: his orders are not given again", function()
    local g = setup({ orders = "stay" })
    g.s:tick()
    local before = #g.emitted("orders_changed")
    g.s:doAtHome({ activity = "read" })
    eq(#g.emitted("orders_changed"), before)
  end)

  it("not away from home, nor something he does not know, nor with no child", function()
    local g = setup()
    eq({ g.s:doAtHome({ activity = "read" }) }, { nil, "he is not in his home" }, "before his first look")
    g.s:tick()
    eq({ g.s:doAtHome({ activity = "juggling" }) }, { nil, "unknown activity: juggling" })
    for _, activity in ipairs({ "roam", "window", "sit", "read", "tv", "tv_off", "sleep", "see_player", "get_water", "get_food" }) do
      eq(setup({ orders = "stay" }).s:doAtHome({ activity = activity }), nil, "known, but not before his first look")
      eq(g.s:doAtHome({ activity = activity }), true, activity)
    end
    g.s:order({ kind = "follow" })
    g.snap.child.x = 50
    g.s:tick()
    eq({ g.s:doAtHome({ activity = "read" }) }, { nil, "he is not in his home" })
    eq(g.s:orders().kind, "follow")
    eq({ setup({ nobody = true }).s:doAtHome({ activity = "read" }) }, { nil, "there is no child" })
  end)

  it("what there is to do, for the mind", function()
    local g = setup()
    eq(g.s:homeChoices(), nil)
    g.s:tick()
    eq(g.s:homeChoices().activities, { "get_food", "read", "roam", "sit", "sleep" })
  end)

  it("with time to himself, he asks the mind, if there is one: small talk", function()
    local g = setup({ orders = "stay" })
    g.s:tick()
    eq(g.emitted("free_time"), { { minor = true } })
    eq({ g.s.senses.spokeAt, g.s.senses.spokeMinor }, { 0, true }, "and no other small talk right after")
    local alone = setup({ orders = "stay", online = false })
    alone.s:tick()
    eq({ #alone.emitted("free_time"), alone.said }, { 0, {} })
  end)
end)

describe("ChildService: looking for something", function()
  local function search(g)
    g.s:lookFor({ what = "a hammer", words = { "hammer" } })
    g.s:tick()                              -- beside the fridge: he looks
    g.snap.now = CFG.searchLookMs
    g.s:tick()
  end

  it("the containers are asked for once, opened one by one, and the mind hears how it went", function()
    local g = setup()
    g.s:tick()
    eq(g.asked, 0)
    search(g)
    eq({ g.asked, g.opened }, { 1, { "f" } })
    eq(g.emitted("search_over"), { { what = "a hammer", outcome = "found", items = { "Hammer" }, container = "Fridge", room = "kitchen", looked = 1 } })
    eq(g.s:searchState(), nil)
  end)

  it("with no mind, he says it himself, with where it is", function()
    local g = setup({ online = false })
    search(g)
    eq(#g.said, 1)
    truthy(g.said[1]:find("Fridge", 1, true), g.said[1])
    truthy(g.said[1]:find("Hammer", 1, true), g.said[1])
    local without = setup({ online = false, noHouse = true })
    without.s:lookFor({ what = "a hammer", words = { "hammer" } })
    without.s:tick()
    eq(#without.said, 1, "nor found, he says so too")
  end)

  it("no such port, or no child", function()
    local g = setup({ noHouse = true })
    g.s:lookFor({ what = "a hammer", words = { "hammer" } })
    g.s:tick()
    eq(g.emitted("search_over")[1].outcome, "not_inside")
    local none = setup({ nobody = true })
    none.s:lookFor({ what = "x", words = { "x" } })
    eq(none.s:searchState(), nil)
  end)
end)

describe("ChildService: what he heard", function()
  it("for the mind", function()
    local g = setup()
    eq(g.s:heard(), nil)
    g.snap.heard = { { text = "Hi.", x = 6, y = 5, z = 0, source = "tv", channel = "PawsTV" } }
    g.s:tick()
    eq(g.s:heard(), { source = "tv", channel = "PawsTV", lines = { "Hi." } })
  end)
end)
