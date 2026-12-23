-- Application spec: ChildService keeps his places (home, areas to avoid),
-- saves them, shows them to his domain, and tells the mind when he comes into
-- an area to avoid (or says it himself when no mind is there).
local ChildService = require "COA/app/ChildService"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local MALL = { name = "the mall", x = 50, y = 0, z = 0, radius = 10 }

local function setup(o)
  o = o or {}
  local snap = { now = 0, player = { x = 0.5, y = 0.5, z = 0, sneaking = false },
                 child = { x = o.cx or 0.5, y = 0.5, z = 0, walking = false, dead = false } }
  local world = { snapshot = function() return snap end }
  local body = { present = true, said = {}, applied = {} }
  function body:exists() return self.present end
  function body:apply(i) table.insert(self.applied, i) end
  function body:say(t) table.insert(self.said, t) end
  local store = { places = o.saved, placeSaves = 0 }
  function store:loadOrders() return { kind = "stay" } end
  function store:saveOrders() end
  function store:loadMood() return nil end
  function store:saveMood() end
  function store:saveSex() end
  function store:loadSex() end
  function store:loadPlaces() return self.places end
  function store:savePlaces(p) self.places = p; self.placeSaves = self.placeSaves + 1 end
  local events = { list = {} }
  function events:emit(type, data) table.insert(self.list, { type = type, data = data }) end
  local online = o.online
  local s = ChildService.new({ world = world, body = body, store = store, events = events, log = function() end,
                               mind = { online = function() return online end } },
                             { random = function() return 0 end })
  return s, { snap = snap, body = body, store = store, events = events }
end

local function emitted(p, type)
  local out = {}
  for _, e in ipairs(p.events.list) do if e.type == type then out[#out + 1] = e.data end end
  return out
end

describe("ChildService: places", function()
  it("starts with the saved places, or none", function()
    eq(setup():places(), { avoid = {} })
    eq(setup({ saved = { home = { name = "h", x = 1, y = 2, z = 0 } } }):places().home.name, "h")
  end)

  it("sets a home and saves it", function()
    local s, p = setup()
    s:setHome({ name = "the yellow house", x = 10, y = 10, z = 0 })
    eq(p.store.places.home.name, "the yellow house")
  end)

  it("adds and forgets areas to avoid, saving each change", function()
    local s, p = setup()
    s:avoid(MALL)
    eq(p.store.places.avoid[1].name, "the mall")
    truthy(s:unavoid("The Mall"), "it was there")
    eq(p.store.places.avoid, {})
    falsy(s:unavoid("the mall"), "not any more")
  end)

  it("shows them to his domain in the snapshot", function()
    local s, p = setup({ saved = { home = { name = "h", x = 1, y = 2, z = 0 } } })
    s:tick()
    eq(p.snap.places.home.name, "h")
  end)

  it("tells the mind when he comes into an area to avoid", function()
    local s, p = setup({ online = true })
    s:avoid(MALL)
    s:tick()
    eq(#emitted(p, "entered_avoid_area"), 0, "not there yet")
    p.snap.child.x = 45.5
    s:tick()
    eq(emitted(p, "entered_avoid_area"), { { name = "the mall" } })
    eq(p.body.said, {}, "the mind will say something")
    s:tick()
    eq(#emitted(p, "entered_avoid_area"), 1, "once")
  end)

  it("with no mind online, he says it himself, with the area's name", function()
    local s, p = setup({ online = false })
    s:avoid(MALL)
    s:tick()
    p.snap.child.x = 45.5
    s:tick()
    eq(#p.body.said, 1)
    truthy(p.body.said[1]:find("the mall", 1, true), p.body.said[1])
  end)

  it("being in an area already when the game loads is not news", function()
    local s, p = setup({ cx = 50.5, saved = { avoid = { MALL } } })
    s:tick()
    eq(#emitted(p, "entered_avoid_area"), 0)
  end)
end)
