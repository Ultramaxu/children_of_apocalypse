-- COA_Bridge.lua
-- Wiring: the bridge to the mind (COA/app/Bridge) with the Java transport
-- (BridgeServer: the sidecar polls 127.0.0.1:7124), hooked to game events.
-- Commands drive the child through COA.Child. Wire format: docs/protocol.md.

require "COA/app/Bridge"

COA = COA or {}

local function log(msg) print("[COA-Bridge] " .. msg) end

-- Commands the mind can send, by action.
local HANDLERS = {
  say = function(a) COA.Child.say(a.text) end,
  -- One of his own lines (his template's LINES): the mind's budget said no.
  say_line = function(a) COA.Child.sayLine(a.key, a.vars) end,
  -- Where the mind's LLM budget stands, for the debug panel.
  mind_status = function(a) COA.Bridge.mindStatus = a end,
  follow = function() COA.Child.follow() end,
  stay = function() COA.Child.stay() end,
  hide = function() COA.Child.hide() end,
  eat = function() COA.Child.eatNow("eat") end,
  drink = function() COA.Child.eatNow("drink") end,
  look_for = function(a) COA.Child.lookFor(a.what, a.words, a.room) end,
  do_at_home = function(a) COA.Child.doAtHome(a) end,
  treat_player = function(a) COA.Child.treatPlayer(a.part) end,
  ["goto"] = function(a) COA.Child.goTo(a.x, a.y, a.z) end,
  set_name = function(a) COA.Child.setName(a.name) end,
  set_mom = function(a) COA.Child.setMom(a) end, -- who his mom is (the answer to mom_wanted)
  set_home = function(a) COA.Places.setHome(a.name, a.x, a.y, a.z) end,
  go_home = function() COA.Places.goHome() end,
  avoid = function(a) COA.Places.avoid(a.name, a.x, a.y, a.z, a.radius) end,
  unavoid = function(a) COA.Places.unavoid(a.name) end,
  change_hope = function(a) COA.Child.rateHope(a.by) end,
  -- House rules: { kind, text, activity?, room?, from?, to?, at? } (COA/domain/HouseRules).
  house_rule = function(a) COA.Child.addHouseRule(a) end,
  drop_house_rule = function(a) COA.Child.dropHouseRule(a.id) end,
  -- A mind that missed hello (started after the game) asks for it: sent next tick.
  hello = function() COA.Bridge.helloSent = false end,
  -- The mind could not take an event: reason "mismatch" | "error".
  event_refused = function(a)
    log("the mind could not take " .. a.event .. ": " .. a.error)
    COA.Child.tellMind(a.reason)
  end,
  -- The mind can't "read" or "save" the child's memories.
  memory_trouble = function(a)
    log("the mind can't " .. a.what .. " the child's memories: " .. a.error)
    COA.Child.tellMemory(a.what)
  end,
}

local transport = {
  push = function(_, json, id) coaBridgePush(id, json) end,
  nextCommand = function()
    local c = coaBridgeNextCommand()
    if not c then return nil end
    return c.json, c.age, c.problem
  end,
  mindOnline = function() return coaBridgeMindOnline() end,
}

local B = { bridge = nil }
COA.Bridge = B

function B.emit(type, data)
  if B.bridge then B.bridge:emit(type, data) end
end

function B.mindOnline()
  return B.bridge ~= nil and B.bridge:mindOnline()
end

Events.OnGameStart.Add(function()
  if not coaBridgeStart then
    log("Java half missing: no bridge to the mind")
    return
  end
  local session = coaBridgeStart()
  B.bridge = COA.App.Bridge.new({
    transport = transport,
    clock = { now = getTimestampMs, paused = function() return isGamePaused() end },
    handlers = HANDLERS,
    status = function() return COA.Child.status() end,
    log = log,
    mismatch = function() COA.Child.tellMind("mismatch") end,
  })
  -- The child's life goes out as events too.
  COA.Child.service.events = { emit = function(_, type, data) B.emit(type, data) end }
  B.session, B.helloSent = session, false
  log("bridge ready, session " .. tostring(session))
end)

local lastError
Events.OnTick.Add(function()
  if not B.bridge then return end
  -- hello on the first tick, not at game start: by now the child's body is
  -- back from the save, so the status is right.
  if not B.helloSent then
    B.helloSent = B.bridge:emit("hello", { game_session = B.session, child = COA.Child.status(),
                                           context = COA.Child.context() })
  end
  local ok, err = pcall(function() B.bridge:tick() end)
  if not ok and tostring(err) ~= lastError then
    lastError = tostring(err)
    log("ERROR " .. lastError)
  end
end)
