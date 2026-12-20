-- Application spec: ChildService tells the mind what is worth a thought
-- (COA/domain/Wakeups), or, with no mind online, says a line of his own. And
-- the mind can ask him for one of his lines (when its budget says no).
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()

local function setup(o)
  o = o or {}
  local snap = { now = 0, hours = 100, player = { x = 0.5, y = 0.5, z = 0, sneaking = false, health = 100 },
                 child = { x = 0.5, y = 0.5, z = 0, walking = false, dead = false, health = 100, hurt = {} },
                 zombies = {} }
  local world = { snapshot = function() return snap end }
  local body = { present = true, said = {} }
  function body:exists() return self.present end
  function body:apply() end
  function body:say(t) table.insert(self.said, t) end
  local store = {}
  function store:loadOrders() return { kind = "stay" } end
  function store:saveOrders() end
  function store:loadMood() return nil end
  function store:saveMood() end
  local events = { list = {} }
  function events:emit(type, data) table.insert(self.list, { type = type, data = data }) end
  local s = ChildService.new({ world = world, body = body, store = store, events = events, log = function() end,
                               mind = { online = function() return o.online end } },
                             { random = function() return 0 end })
  return s, { snap = snap, body = body, events = events }
end

local function emitted(p, type)
  local out = {}
  for _, e in ipairs(p.events.list) do if e.type == type then out[#out + 1] = e.data end end
  return out
end

describe("ChildService: wakeups", function()
  it("tells the mind, which will say something", function()
    local s, p = setup({ online = true })
    s:tick()
    p.snap.player.health = 100 - CFG.hurtMinDrop
    s:tick()
    eq(emitted(p, "player_hurt"), { {} })
    eq(p.body.said, {})
  end)

  it("with no mind online, he says a line of his own and the mind hears nothing", function()
    local s, p = setup({ online = false })
    s:tick()
    p.snap.player.health = 100 - CFG.hurtMinDrop
    s:tick()
    eq(#emitted(p, "player_hurt"), 0)
    eq(p.body.said, { Templates.basic.LINES.playerHurt[1] })
  end)

  it("nothing while there is no child", function()
    local s, p = setup({ online = true })
    s:tick()
    p.body.present = false
    p.snap.player.health = 10
    s:tick()
    eq(#emitted(p, "player_hurt"), 0)
  end)
end)

describe("ChildService: a line asked for", function()
  it("says the template's line, filling its placeholders", function()
    local s, p = setup()
    s:sayLine("avoidArea", { place = "the mall" })
    eq(p.body.said, { "We said we'd stay away from the mall." })
  end)

  it("an unknown line is nothing", function()
    local s, p = setup()
    s:sayLine("noSuchMoment")
    eq(p.body.said, {})
  end)
end)

describe("ChildService: without a mind port", function()
  it("counts the mind as offline: he says his own line", function()
    local s, p = setup({ online = false })
    s.mind = ChildService.new({ world = {}, body = p.body, store = {} }).mind
    s:tick()
    p.snap.player.health = 100 - CFG.hurtMinDrop
    s:tick()
    eq(#p.body.said, 1)
  end)
end)

describe("ChildService: safe again after an encounter", function()
  local OVER = { type = "encounter_over", data = { seconds = 12, zombies = 3, remark = true } }

  it("tells the mind how it went (it may say something)", function()
    local s, p = setup({ online = true })
    s.child.news = { OVER }
    s:passNews(p.snap)
    eq(p.events.list, { { type = "encounter_over", data = { seconds = 12, zombies = 3 } } })
    eq(p.body.said, {})
  end)

  it("with no mind online, he remarks on it himself when the dice said so", function()
    local s, p = setup({ online = false })
    s.child.news = { OVER }
    s:passNews(p.snap)
    eq(#p.body.said, 1)
    s.child.news = { { type = "encounter_over", data = { seconds = 12, zombies = 3, remark = false } } }
    s:passNews(p.snap)
    eq(#p.body.said, 1, "not this time")
  end)
end)
