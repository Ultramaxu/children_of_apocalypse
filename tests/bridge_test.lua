-- Spec: the bridge to the mind (COA/app/Bridge.lua): events out, commands in,
-- with fake ports. In the game the transport is Java (BridgeServer).
local Bridge = require "COA/app/Bridge"
local Json = require "COA/lib/Json"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Fakes -------------------------------------------------------------------------

local function fakeTransport()
  local t = { sent = {}, inbox = {}, online = false }
  function t:push(json) table.insert(self.sent, Json.decode(json)) end
  -- queue a command (as JSON text) that has waited ageMs
  function t:give(cmd, ageMs) table.insert(self.inbox, { json = type(cmd) == "string" and cmd or Json.encode(cmd), age = ageMs or 0 }) end
  function t:nextCommand()
    local c = table.remove(self.inbox, 1)
    if not c then return nil end
    return c.json, c.age
  end
  function t:mindOnline() return self.online end
  return t
end

local function setup(o)
  o = o or {}
  local transport = fakeTransport()
  local clock = { ms = 0, paused = false }
  local applied = {}
  local bridge = Bridge.new({
    transport = transport,
    clock = { now = function() return clock.ms end, paused = function() return clock.paused end },
    handlers = {
      say = function(args) table.insert(applied, "say " .. tostring(args.text)) end,
      follow = function() table.insert(applied, "follow") end,
      boom = function() error("it broke") end,
    },
    status = function() return { orders = "follow" } end,
  }, o)
  return bridge, transport, clock, applied
end

local function events(transport, type)
  local list = {}
  for _, e in ipairs(transport.sent) do
    if not type or e.type == type then list[#list + 1] = e end
  end
  return list
end

-- Spec ---------------------------------------------------------------------------

describe("bridge: events out", function()
  it("numbers each event and stamps its time", function()
    local bridge, transport, clock = setup()
    clock.ms = 1234
    bridge:emit("ping", { n = 1 })
    bridge:emit("ping", { n = 2 })
    eq(transport.sent[1], { id = 1, t = 1234, type = "ping", data = { n = 1 } }, "first")
    eq(transport.sent[2].id, 2, "second")
  end)

  it("sends nothing while the game is paused", function()
    local bridge, transport, clock = setup()
    clock.paused = true
    falsy(bridge:emit("ping", {}), "not sent")
    eq(#transport.sent, 0)
  end)

  it("sends a heartbeat with the status now and then", function()
    local bridge, transport, clock = setup({ heartbeatMs = 10000 })
    bridge:tick()                         -- first tick: a heartbeat
    clock.ms = 5000; bridge:tick()        -- not yet
    clock.ms = 10000; bridge:tick()       -- the next one
    local beats = events(transport, "heartbeat")
    eq(#beats, 2, "two heartbeats")
    eq(beats[1].data, { orders = "follow" }, "with the status")
  end)
end)

describe("bridge: commands in", function()
  it("applies a command and reports it done", function()
    local bridge, transport, _, applied = setup()
    transport:give({ session = "s1", id = 1, action = "say", args = { text = "hi" } })
    bridge:tick()
    eq(applied, { "say hi" }, "applied")
    local done = events(transport, "command_done")[1]
    eq(done.data, { reply_to = 1, ok = true }, "reported")
  end)

  it("applies each command once", function()
    local bridge, transport, _, applied = setup()
    transport:give({ session = "s1", id = 1, action = "follow" })
    transport:give({ session = "s1", id = 1, action = "follow" })
    bridge:tick()
    eq(applied, { "follow" })
  end)

  it("a restarted sidecar (new session) may count from 1 again", function()
    local bridge, transport, _, applied = setup()
    transport:give({ session = "s1", id = 1, action = "follow" })
    transport:give({ session = "s2", id = 1, action = "say", args = { text = "again" } })
    bridge:tick()
    eq(applied, { "follow", "say again" })
  end)

  it("drops a command that waited too long (e.g. the game was paused)", function()
    local bridge, transport, _, applied = setup({ staleMs = 10000 })
    transport:give({ session = "s1", id = 1, action = "follow" }, 12000)
    bridge:tick()
    eq(applied, {}, "not applied")
    eq(events(transport, "command_dropped")[1].data, { reply_to = 1, reason = "stale" }, "reported")
  end)

  it("takes no commands while the game is paused", function()
    local bridge, transport, clock, applied = setup()
    transport:give({ session = "s1", id = 1, action = "follow" })
    clock.paused = true
    bridge:tick()
    eq(#transport.inbox, 1, "still waiting")
    clock.paused = false
    bridge:tick()
    eq(applied, { "follow" }, "applied after")
  end)

  it("reports an unknown action", function()
    local bridge, transport = setup()
    transport:give({ session = "s1", id = 3, action = "fly" })
    bridge:tick()
    local failed = events(transport, "command_failed")[1]
    eq(failed.data.reply_to, 3, "which")
    truthy(failed.data.error:find("unknown action", 1, true), failed.data.error)
  end)

  it("reports a handler that fails", function()
    local bridge, transport = setup()
    transport:give({ session = "s1", id = 4, action = "boom" })
    bridge:tick()
    local done = events(transport, "command_done")[1]
    eq(done.data.ok, false, "not ok")
    truthy(done.data.error:find("it broke", 1, true), done.data.error)
  end)

  it("reports malformed commands", function()
    local bridge, transport = setup()
    transport:give('{"id": 5, "action":')
    transport:give({ session = "s1", id = 6 })
    bridge:tick()
    local failed = events(transport, "command_failed")
    eq(#failed, 2, "both reported")
    eq(failed[2].data.reply_to, 6, "the second names its id")
  end)

  it("applies at most a few commands per tick", function()
    local bridge, transport, _, applied = setup({ commandsPerTick = 3 })
    for i = 1, 5 do transport:give({ session = "s1", id = i, action = "follow" }) end
    bridge:tick()
    eq(#applied, 3, "first tick")
    bridge:tick()
    eq(#applied, 5, "second tick")
  end)
end)

describe("bridge: the mind", function()
  it("says whether the mind is online", function()
    local bridge, transport = setup()
    falsy(bridge:mindOnline(), "offline")
    transport.online = true
    truthy(bridge:mindOnline(), "online")
  end)
end)

describe("bridge: edges", function()
  it("says whether an event went out", function()
    local bridge = setup()
    eq(bridge:emit("ping", {}), true)
  end)

  it("a command that waited exactly the stale time still runs", function()
    local bridge, transport, _, applied = setup({ staleMs = 10000 })
    transport:give({ session = "s1", id = 1, action = "follow" }, 10000)
    bridge:tick()
    eq(applied, { "follow" })
  end)
end)
