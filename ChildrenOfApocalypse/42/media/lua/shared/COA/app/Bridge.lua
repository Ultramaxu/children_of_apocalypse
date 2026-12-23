-- COA/app/Bridge.lua
-- The bridge to the mind (the sidecar): events out, commands in. Pure Lua;
-- the game fills the ports (COA_Bridge.lua, with Java BridgeServer as the
-- transport), the tests use fakes. Wire format: docs/protocol.md.
--
-- Ports:
--   transport: push(json, id)              an event, as JSON text, and its id
--              nextCommand() -> json, ageMs, problem | nil   a command, how long it waited,
--                                          and where it does not fit its schema (nil: it does)
--              mindOnline() -> bool        is the sidecar polling?
--   clock:     now() -> ms, paused() -> bool
--   handlers:  action -> function(args)    errors are reported back
--   status:    function() -> table         the heartbeat's data
--   log:       function(message)
--   mismatch:  function(error)          a command this game cannot take: the mind and
--                                       the mod are not made for each other
--
-- Events:   { id, t, type, data }          id counts up from 1 per game
-- Commands: { session, id, action, args }  id counts up per sidecar session
-- Replies (events): command_done { reply_to, ok [, error] },
--                   command_failed { reply_to?, error },
--                   command_dropped { reply_to, reason }

require "COA/lib/Json"
local Json = COA.Lib.Json

COA.App = COA.App or {}

local Bridge = {}
Bridge.__index = Bridge

Bridge.DEFAULTS = {
  heartbeatMs = 10000,  -- a heartbeat this often
  staleMs = 10000,      -- a command that waited longer is dropped
  commandsPerTick = 10, -- at most this many commands applied per tick
  pauseGapMs = 1000,    -- no tick for longer than this: the game was paused
}

Bridge.MAX_PAUSES = 20  -- pauses remembered, to tell a command's waiting time

function Bridge.new(ports, opts)
  local b = setmetatable({}, Bridge)
  b.transport, b.clock, b.handlers = ports.transport, ports.clock, ports.handlers or {}
  b.status = ports.status or function() return {} end
  b.log = ports.log or function() end
  b.mismatch = ports.mismatch or function() end
  b.cfg = {}
  for k, v in pairs(Bridge.DEFAULTS) do b.cfg[k] = v end
  for k, v in pairs(opts or {}) do b.cfg[k] = v end
  b.nextId = 1
  b.session = nil       -- the sidecar session of the last command
  b.lastCommandId = 0   -- ...and its last applied id
  b.nextHeartbeatAt = nil
  b.pauses = {}         -- { { from, to }, ... }: when the game was paused (or not ticking)
  b.pausedSince = nil
  b.lastTickAt = nil
  return b
end

-- Send an event. Nothing goes out while the game is paused (returns false).
function Bridge:emit(type, data)
  if self.clock.paused() then return false end
  local event = { id = self.nextId, t = self.clock.now(), type = type, data = data or {} }
  self.nextId = self.nextId + 1
  self.transport.push(self.transport, Json.encode(event), event.id)
  return true
end

function Bridge:mindOnline()
  return self.transport.mindOnline(self.transport) == true
end

function Bridge:fail(replyTo, err)
  self:emit("command_failed", { reply_to = replyTo, error = err })
  self.log("command failed: " .. tostring(err))
  self.mismatch(err)
end

function Bridge:notePause(from, to)
  table.insert(self.pauses, { from = from, to = to })
  while #self.pauses > Bridge.MAX_PAUSES do table.remove(self.pauses, 1) end
end

-- How long the game was paused between from and to (ms).
function Bridge:pausedDuring(from, to)
  local total = 0
  for _, p in ipairs(self.pauses) do
    total = total + math.max(0, math.min(p.to, to) - math.max(p.from, from))
  end
  return total
end

-- One command, as JSON text, that waited ageMs. Time the game was paused
-- does not count: a reply that came while the player was in the menu (Esc)
-- is not stale. problem: where it does not fit its schema, or nil.
function Bridge:handle(json, ageMs, problem)
  local cmd, err = Json.decode(json)
  if type(cmd) ~= "table" then return self:fail(nil, "not a command: " .. tostring(err)) end
  if type(cmd.id) ~= "number" or type(cmd.action) ~= "string" then
    return self:fail(type(cmd.id) == "number" and cmd.id or nil, "a command needs a number id and an action")
  end
  if cmd.session ~= self.session then
    self.session, self.lastCommandId = cmd.session, 0 -- a new sidecar: its ids start over
  end
  if cmd.id <= self.lastCommandId then return end    -- applied already
  self.lastCommandId = cmd.id
  if problem then return self:fail(cmd.id, cmd.action .. " does not fit its schema at " .. problem) end
  local now = self.clock.now()
  local waited = (ageMs or 0) - self:pausedDuring(now - (ageMs or 0), now)
  if waited > self.cfg.staleMs then
    self:emit("command_dropped", { reply_to = cmd.id, reason = "stale" })
    return
  end
  local handler = self.handlers[cmd.action]
  if not handler then return self:fail(cmd.id, "unknown action: " .. cmd.action) end
  local ok, herr = pcall(handler, cmd.args or {})
  if ok then
    self:emit("command_done", { reply_to = cmd.id, ok = true })
  else
    self:emit("command_done", { reply_to = cmd.id, ok = false, error = tostring(herr) })
  end
end

-- Every tick: the heartbeat, then waiting commands (none while paused).
-- Pauses are noted: seen as paused, or as a long gap between ticks.
function Bridge:tick()
  local now = self.clock.now()
  if self.lastTickAt and not self.pausedSince and now - self.lastTickAt > self.cfg.pauseGapMs then
    self:notePause(self.lastTickAt, now)
  end
  self.lastTickAt = now
  if self.clock.paused() then
    self.pausedSince = self.pausedSince or now
    return
  end
  if self.pausedSince then
    self:notePause(self.pausedSince, now)
    self.pausedSince = nil
  end
  if not self.nextHeartbeatAt or now >= self.nextHeartbeatAt then
    self.nextHeartbeatAt = now + self.cfg.heartbeatMs
    self:emit("heartbeat", self.status())
  end
  for _ = 1, self.cfg.commandsPerTick do
    local json, age, problem = self.transport.nextCommand(self.transport)
    if not json then break end
    self:handle(json, age, problem)
  end
end

COA.App.Bridge = Bridge
return Bridge
