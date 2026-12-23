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
  -- (problem: what the transport found wrong with it)
  function t:give(cmd, ageMs, problem) table.insert(self.inbox, { json = type(cmd) == "string" and cmd or Json.encode(cmd), age = ageMs or 0, problem = problem }) end
  function t:nextCommand()
    local c = table.remove(self.inbox, 1)
    if not c then return nil end
    return c.json, c.age, c.problem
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
    mismatch = function(err) table.insert(applied, "mismatch " .. err) end,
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

  it("one that does not fit is not applied: the mind is told why, and the game that they do not match", function()
    local bridge, transport, _, applied = setup()
    transport:give({ session = "s1", id = 7, action = "say", args = { text = 5 } }, 0, "$.args.text: not text")
    bridge:tick()
    eq(applied, { "mismatch say does not fit its schema at $.args.text: not text" }, "applied")
    eq(events(transport, "command_failed")[1].data,
       { reply_to = 7, error = "say does not fit its schema at $.args.text: not text" }, "reply")
  end)

  it("one that does not fit, given again: not told again", function()
    local bridge, transport, _, applied = setup()
    for _ = 1, 2 do transport:give({ session = "s1", id = 7, action = "say" }, 0, "$: no") end
    bridge:tick()
    eq(#applied, 1)
  end)

  it("an unknown action, or no command at all: they do not match either. A handler that fails is no mismatch", function()
    local bridge, transport, _, applied = setup()
    transport:give({ session = "s1", id = 1, action = "fly" })
    transport:give("{")
    transport:give({ session = "s1", id = 2, action = "boom" })
    bridge:tick()
    eq(#applied, 2)
    eq(applied[1], "mismatch unknown action: fly")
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

describe("bridge: pauses do not make a command stale", function()
  -- A reply arrives at 0.5 s; the player pauses (Esc) from 1 s to 13 s.
  it("time the game was paused does not count, ticks or no ticks", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000 })
    clock.ms = 0; bridge:tick()
    clock.ms = 1000; clock.paused = true; bridge:tick()
    clock.ms = 7000; bridge:tick()
    clock.ms = 13000; clock.paused = false
    transport:give({ session = "s1", id = 1, action = "follow" }, 12500)
    bridge:tick()
    eq(applied, { "follow" })
  end)

  it("the game not ticking at all counts as a pause too", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000 })
    clock.ms = 0; bridge:tick()
    clock.ms = 13000
    transport:give({ session = "s1", id = 1, action = "follow" }, 12500)
    bridge:tick()
    eq(applied, { "follow" })
  end)

  it("waiting while the game runs still makes it stale", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000 })
    for t = 0, 13000, 500 do clock.ms = t; bridge:tick() end
    transport:give({ session = "s1", id = 1, action = "follow" }, 12500)
    bridge:tick()
    eq(applied, {})
  end)

  it("only the part of a pause after the command came counts", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000 })
    clock.ms = 0; clock.paused = true; bridge:tick()
    clock.ms = 5000; clock.paused = false; bridge:tick()       -- paused 0 to 5 s
    for t = 5500, 16000, 500 do clock.ms = t; bridge:tick() end
    transport:give({ session = "s1", id = 1, action = "follow" }, 12000) -- came at 4 s: 1 s of pause
    bridge:tick()
    eq(applied, {}, "11 s of running time")
  end)
end)

describe("bridge: pauses, exactly", function()
  it("a gap of exactly pauseGapMs between ticks is not a pause", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000, pauseGapMs = 1000 })
    for t = 0, 12000, 1000 do clock.ms = t; bridge:tick() end
    transport:give({ session = "s1", id = 1, action = "follow" }, 10500)
    bridge:tick()
    eq(applied, {})
  end)

  it("paused while the game still ticks often", function()
    local bridge, transport, clock, applied = setup({ staleMs = 10000 })
    clock.ms = 0; bridge:tick()
    clock.paused = true
    for t = 500, 12500, 500 do clock.ms = t; bridge:tick() end
    clock.ms = 13000; clock.paused = false
    transport:give({ session = "s1", id = 1, action = "follow" }, 12500)
    bridge:tick()
    eq(applied, { "follow" })
  end)

  it("counts only what overlaps, and nothing for pauses outside the wait", function()
    local bridge = setup()
    bridge:notePause(1000, 2000)
    bridge:notePause(5000, 9000)
    eq(bridge:pausedDuring(3000, 4000), 0)
    eq(bridge:pausedDuring(1500, 6000), 500 + 1000)
  end)

  it("remembers the last MAX_PAUSES pauses", function()
    local bridge = setup()
    for i = 1, COA.App.Bridge.MAX_PAUSES + 1 do bridge:notePause(i * 10, i * 10 + 5) end
    eq(#bridge.pauses, COA.App.Bridge.MAX_PAUSES)
    eq(bridge.pauses[1].from, 20, "the oldest dropped")
  end)
end)
