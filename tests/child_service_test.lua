-- Application spec: ChildService wires the domain to its ports. Tested with
-- fake ports; in the game, PZ adapters fill them (COA_Child.lua).
local ChildService = require "COA/app/ChildService"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Fake ports ---------------------------------------------------------------

local function fakeWorld(snap)
  local w = { snap = snap }
  function w:snapshot() return self.snap end
  return w
end

local function snapshot(o)
  o = o or {}
  return {
    now = o.now or 0,
    player = { x = o.px or 10.5, y = 0.5, z = 0, sneaking = o.sneaking or false },
    child = { x = 0.5, y = 0.5, z = 0, walking = o.walking or false, dead = o.dead or false },
  }
end

local function fakeBody(o)
  o = o or {}
  local b = { present = o.present or false, loaded = o.loaded or false, applied = {}, said = {}, calls = {} }
  function b:exists() return self.present end
  function b:waiting() return false end
  function b:spawnNearPlayer(sex)
    table.insert(self.calls, "spawn")
    if o.noRoom then return false end
    self.present, self.sex = true, sex
    return true
  end
  function b:adoptLoaded(sex)
    table.insert(self.calls, "adopt")
    self.sex = sex
    if self.loaded then self.present = true end
    return self.loaded
  end
  function b:despawn() table.insert(self.calls, "despawn"); self.present = false end
  function b:release() table.insert(self.calls, "release"); self.present = false end
  function b:apply(intent) table.insert(self.applied, intent) end
  function b:say(text) table.insert(self.said, text) end
  return b
end

local function fakeStore(saved, mood)
  local s = { orders = saved, mood = mood, saves = 0 }
  function s:loadOrders() return self.orders end
  function s:saveOrders(o) self.orders = o; self.saves = self.saves + 1 end
  function s:loadMood() return self.mood end
  function s:saveMood(m) self.mood = m end
  function s:saveSex(sex) self.sex = sex end
  function s:loadSex() return self.sex end
  return s
end

local function service(o)
  o = o or {}
  local ports = {
    world = o.world or fakeWorld(snapshot()),
    body = o.body or fakeBody(),
    store = o.store or fakeStore(),
    log = function() end,
  }
  return ChildService.new(ports), ports
end

-- Spec -----------------------------------------------------------------------

describe("ChildService", function()
  it("does nothing on tick while there is no child", function()
    local s, p = service()
    s:tick()
    eq(#p.body.applied, 0)
  end)

  it("spawns the son or daughter the player asked for, and keeps which", function()
    for _, sex in ipairs({ "boy", "girl" }) do
      local sent = {}
      local s, p = service()
      s.events = { emit = function(_, type, data) sent[type] = data end }
      s:spawn(sex)
      eq(p.body.sex, sex, "the body")
      eq(p.store.sex, sex, "the save")
      eq(sent.child_spawned, { child_sex = sex }, "the mind is told")
    end
  end)

  it("spawns the default child when not told which", function()
    local s, p = service()
    s:spawn()
    eq(p.body.sex, require("COA/domain/ChildBody").DEFAULT_SEX)
  end)

  it("keeps the save's child when the body could not be made", function()
    local s, p = service({ body = fakeBody({ noRoom = true }) })
    s:spawn("girl")
    eq(p.store.sex, nil)
  end)

  it("spawns a child that follows the player", function()
    local s, p = service()
    s:spawn()
    s:tick()
    eq(p.body.calls[1], "spawn", "spawned")
    eq(p.store.orders, { kind = "follow" }, "orders saved")
    eq(p.body.applied[1].move, { kind = "approach", x = 10, y = 0, z = 0 }, "applied")
  end)

  it("does not spawn a second child", function()
    local s, p = service({ body = fakeBody({ present = true }) })
    s:spawn()
    eq(#p.body.calls, 0)
  end)

  it("saves orders when told, and applies them on the next tick", function()
    local s, p = service({ body = fakeBody({ present = true }) })
    s:order({ kind = "sit" })
    eq(p.store.orders, { kind = "sit" }, "saved")
    s:tick()
    eq(p.body.applied[1].posture, "sit", "applied")
  end)

  it("saves orders the domain changed by itself (goto ends in stay)", function()
    local world = fakeWorld(snapshot({ now = 0 }))
    local s, p = service({ world = world, body = fakeBody({ present = true }) })
    s:order({ kind = "goto", x = 1, y = 2, z = 0 })
    s:tick()
    world.snap = snapshot({ now = 100, walking = true }); s:tick()
    world.snap = snapshot({ now = 200, walking = false }); s:tick()
    eq(p.store.orders, { kind = "stay" })
  end)

  it("adopts a body loaded from the save with the saved orders", function()
    local s, p = service({ body = fakeBody({ loaded = true }), store = fakeStore({ kind = "hide" }) })
    truthy(s:adoptLoaded(), "adopted")
    s:tick()
    eq(p.body.applied[1].posture, "crouch")
  end)

  it("gives a loaded body the look of the child that was saved", function()
    local store = fakeStore()
    store:saveSex("girl")
    local s, p = service({ store = store, body = fakeBody({ loaded = true }) })
    s:adoptLoaded()
    eq(p.body.sex, "girl")
  end)

  it("takes a loaded child from before the choice for the default", function()
    local s, p = service({ body = fakeBody({ loaded = true }) })
    s:adoptLoaded()
    eq(p.body.sex, require("COA/domain/ChildBody").DEFAULT_SEX)
  end)

  it("reports false when there is no body to adopt", function()
    local s = service()
    falsy(s:adoptLoaded())
  end)

  it("lets go of the body when he dies, and forgets his orders", function()
    local world = fakeWorld(snapshot())
    local s, p = service({ world = world, body = fakeBody({ present = true }) })
    s:order({ kind = "follow" })
    world.snap = snapshot({ dead = true })
    s:tick()
    eq(p.body.calls[#p.body.calls], "release", "released")
    eq(p.store.orders, { kind = "none" }, "orders")
    falsy(p.body:exists(), "no body")
  end)

  it("despawns on request and forgets his orders", function()
    local s, p = service({ body = fakeBody({ present = true }) })
    s:order({ kind = "follow" })
    s:despawn()
    eq(p.body.calls[1], "despawn")
    eq(p.store.orders, { kind = "none" })
  end)

  it("speaks through the body", function()
    local s, p = service({ body = fakeBody({ present = true }) })
    s:say("hi")
    eq(p.body.said, { "hi" })
  end)

  it("gives spawned and loaded children the service's template", function()
    local Templates = require "COA/domain/Templates"
    local body = fakeBody()
    local s = ChildService.new({ world = fakeWorld(snapshot({ sneaking = true })), body = body, store = fakeStore() },
                               { template = Templates.cautious_smart })
    s:spawn()
    s:tick()
    eq(body.applied[1].posture, "crouch", "spawned child follows the player's crouch")
    local loaded = fakeBody({ loaded = true })
    local s2 = ChildService.new({ world = fakeWorld(snapshot()), body = loaded, store = fakeStore({ kind = "stay" }) },
                                { template = Templates.cautious_smart })
    s2:adoptLoaded()
    s2:tick()
    eq(loaded.applied[1].posture, "crouch", "loaded child hides crouched while staying")
  end)

  it("switches template, keeping his orders", function()
    local Templates = require "COA/domain/Templates"
    local body = fakeBody({ present = true })
    local s = ChildService.new({ world = fakeWorld(snapshot()), body = body, store = fakeStore() },
                               { template = Templates.basic })
    s:order({ kind = "stay" })
    s:setTemplate(Templates.cautious_smart)
    s:tick()
    eq(s:orders().kind, "stay", "orders kept")
    eq(body.applied[1].move.kind, "hide", "staying the cautious way")
    eq(s.child.template.name, "cautious_smart", "template")
  end)

  it("saves his mood each tick, and restores it with a loaded body", function()
    local Templates = require "COA/domain/Templates"
    local store = fakeStore({ kind = "stay" }, { alert = 60, hope = 50, hardshipMs = 99 })
    local s = ChildService.new({ world = fakeWorld(snapshot()), body = fakeBody({ loaded = true }), store = store },
                               { template = Templates.cautious_smart, random = function() return 0.5 end })
    s:adoptLoaded()
    eq(s:mood().alert, 60, "restored")
    s:tick()
    eq(store.mood.hardshipMs, 99, "saved")
  end)

  it("keeps his mood when switching template", function()
    local Templates = require "COA/domain/Templates"
    local store = fakeStore({ kind = "stay" }, { alert = 70, hope = 50, hardshipMs = 0 })
    local s = ChildService.new({ world = fakeWorld(snapshot()), body = fakeBody({ loaded = true }), store = store },
                               { template = Templates.basic, random = function() return 0.5 end })
    s:adoptLoaded()
    s:setTemplate(Templates.cautious_smart)
    eq(s:mood().alert, 70)
  end)

  it("tells his senses how his spirits are", function()
    local snap = snapshot()
    local s = ChildService.new({ world = fakeWorld(snap), body = fakeBody({ loaded = true }),
                                 store = fakeStore({ kind = "stay" }, { alert = 0, hope = 10, hardshipMs = 0 }) })
    s:adoptLoaded()
    s:tick()
    eq({ snap.child.spirits, s:spirits() }, { "low", "low" })
  end)

  it("forgets his mood when he dies", function()
    local world = fakeWorld(snapshot())
    local store = fakeStore({ kind = "stay" }, { alert = 70, hope = 50, hardshipMs = 5 })
    local s = ChildService.new({ world = world, body = fakeBody({ loaded = true }), store = store })
    s:adoptLoaded()
    world.snap = snapshot({ dead = true })
    s:tick()
    eq(store.mood, nil)
  end)

  it("tells the events port about his life: spawned, orders, died", function()
    local sent = {}
    local world = fakeWorld(snapshot())
    local s = ChildService.new({ world = world, body = fakeBody(), store = fakeStore(),
      events = { emit = function(_, type, data) table.insert(sent, { type = type, data = data }) end } })
    s:spawn()
    s:order({ kind = "stay" })
    world.snap = snapshot({ dead = true })
    s:tick()
    local types = {}
    for i, e in ipairs(sent) do types[i] = e.type end
    eq(types, { "child_spawned", "orders_changed", "orders_changed", "child_died" })
    eq(sent[3].data, { kind = "stay" }, "the new orders")
  end)

  it("says a line for a moment from his template's dictionary", function()
    local Templates = require "COA/domain/Templates"
    local body = fakeBody({ present = true })
    local s = ChildService.new({ world = fakeWorld(snapshot()), body = body, store = fakeStore() },
                               { template = Templates.cautious_smart, random = function() return 0.0 end })
    s:sayLine("unheard")
    eq(body.said, { Templates.cautious_smart.LINES.unheard[1] })
  end)

  it("ignores orders and speech while there is no child", function()
    local s, p = service()
    s:order({ kind = "follow" })
    s:say("hi")
    s:sayLine("unheard")
    eq(p.store.saves, 0, "no save")
    eq(#p.body.said, 0, "no speech")
  end)
end)
