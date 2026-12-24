-- Spec: the child out of reach. The game takes characters out of the world with
-- the area they are in, once the player is far enough: then he is kept whole
-- (COA/adapters/PZBody:keep, NpcStore) until the player is near again, or has
-- him brought next to them ("Bring here" on the child panel).
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local ChildService = require "COA/app/ChildService"
local Notices = require "COA/app/Notices"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function always(v) return function() return v end end
local function nothing() end

-- o: here (his body is), waiting (kept, out of the world), kept (in the file, but
-- could not be rebuilt), fails (bringing him does), noRoom, orders, mood.
local function service(o)
  local p = { calls = {}, sent = {}, orders = o.orders, mood = o.mood, here = o.here, waiting = o.waiting }
  local function call(name) p.calls[#p.calls + 1] = name end
  local body = {
    exists = function() return p.here or false end,
    waiting = function() return p.waiting or false end,
    gone = function() return not p.here and not p.waiting and not o.kept end,
    bringNearPlayer = function()
      call("bring")
      if o.fails or not (p.here or p.waiting) then return false end
      p.here, p.waiting = false, false
      p.placed = true
      return true
    end,
    adoptLoaded = function(_, sex) call("adopt " .. sex); p.here = p.placed; return p.placed or false end,
    spawnNearPlayer = function(_, sex) call("spawn " .. sex); p.here = not o.noRoom; return p.here end,
  }
  local store = setmetatable({ loadOrders = function() return p.orders end, saveOrders = function(_, v) p.orders = v end,
                               loadMood = function() return p.mood end, loadSex = always("girl"),
                               saveSex = function() call("another child") end }, { __index = always(nothing) })
  local s = ChildService.new({ world = {}, body = body, store = store,
                               events = { emit = function(_, type) p.sent[#p.sent + 1] = type end } },
                             { template = Templates.cautious_smart, random = always(0) })
  return s, p
end

local MOOD = { alert = 60, hope = 50, hardshipMs = 99 }

describe("bring: the child next to the player", function()
  it("from wherever he is, or was left: himself, and he follows", function()
    for _, where in ipairs({ "here", "waiting" }) do
      local s, p = service({ [where] = true, orders = { kind = "stay" }, mood = MOOD })
      eq(s:bring(), "here", where)
      eq(p.calls, { "bring", "adopt girl" })
      eq({ s:orders().kind, p.orders.kind, s:mood().alert }, { "follow", "follow", 60 })
      eq(p.sent, { "orders_changed" }, "no new child, for his mind")
    end
  end)

  it("his body is lost: a new one for the same child, with his mood", function()
    local s, p = service({ orders = { kind = "follow" }, mood = MOOD })
    eq(s:bring(), "new")
    eq(p.calls, { "bring", "spawn girl" })
    eq({ s:orders().kind, s:mood().alert }, { "follow", 60 })
    eq(p.sent, { "orders_changed" })
  end)

  it("no room for that one: it failed", function()
    local s, p = service({ orders = { kind = "follow" }, noRoom = true })
    eq({ s:bring(), #p.sent }, { "failed", 0 })
  end)

  it("no child in this save, or he died: none", function()
    for _, orders in ipairs({ false, { kind = "none" } }) do
      local s, p = service({ orders = orders or nil })
      eq(s:bring(), "none")
      eq(p.calls, { "bring" })
    end
  end)

  it("it fails, or his body is still in the file: never a second one", function()
    for _, o in ipairs({ { here = true, fails = true }, { waiting = true, fails = true }, { kept = true } }) do
      o.orders = { kind = "stay" }
      local s, p = service(o)
      eq(s:bring(), "failed")
      eq({ p.calls, p.orders.kind }, { { "bring" }, "stay" })
    end
  end)

  it("while he waits, no other child is spawned", function()
    local s, p = service({ waiting = true, orders = { kind = "stay" } })
    s:spawn("boy")
    eq({ p.calls, p.orders.kind }, { {}, "stay" })
  end)
end)

describe("bring: what the player is told", function()
  local function told(how, name)
    local p = { box = {}, hint = {} }
    Notices.new({ box = function(t) p.box[#p.box + 1] = t end, hint = function(t) p.hint[#p.hint + 1] = t end,
                  name = function() return name end }):brought(how)
    return p
  end

  it("he is there: nothing", function() eq(told("here", "Maya"), { box = {}, hint = {} }) end)

  it("a new body: what is gone, and what is not", function()
    local text = told("new", "Maya").box[1]
    for _, words in ipairs({ "Maya", "wore and carried", "remember" }) do truthy(text:find(words, 1, true), words) end
  end)

  it("no child, or it failed", function()
    truthy(told("none").hint[1]:find("no child", 1, true))
    truthy(told("failed", "Maya").hint[1]:find("Maya couldn't be brought", 1, true))
  end)
end)

-- The body, with fakes of the game. g.world: is he in it? g.waiting: kept by Java.
local function inGame(o, fn)
  local g = { log = {}, world = o.world ~= false, waiting = 0 }
  local function did(what) g.log[#g.log + 1] = what end
  local function square(x, y)
    local key = x .. "," .. y
    return { getX = always(x), getY = always(y), getZ = always(0), key = key,
             isFree = function() return not (o.taken or {})[key] end,
             isBlockedTo = function(_, other) return (o.walls or {})[other.key] or false end }
  end
  local npc = { getPathFindBehavior2 = always({ cancel = nothing }), setPath2 = nothing, getX = always(90), getY = always(90),
                removeFromSquare = function() did("off his square") end,
                removeFromWorld = function() did("out of the world"); g.world = false end }
  local globals = {
    getCell = always({ getGridSquare = function(_, x, y) return square(x, y) end }),
    getSpecificPlayer = always({ getCurrentSquare = function() if not o.nowhere then return square(5, 5) end end }),
    ISTimedActionQueue = { clear = function() did("stop") end },
    coaNpcInWorld = function() return g.world end,
    coaNpcKeep = function() did("keep"); if o.cannotSave then return false end g.waiting = 1; return true end,
    coaNpcPendingCount = function() return g.waiting end,
    coaNpcUnbuiltCount = always(o.unbuilt or 0),
    coaNpcSavingOff = always(o.savingOff or false),
    coaNpcPlaceWaiting = function(x, y, z)
      if g.waiting == 0 then return false end
      did(string.format("place %.1f %.1f %d", x, y, z))
      g.waiting = 0
      return true
    end,
  }
  if o.noJava then for k in pairs(globals) do if k:find("^coaNpc") then globals[k] = nil end end end
  local before = {}
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(function()
    g.body = (require "COA/adapters/PZBody").new(nothing)
    if o.here ~= false then g.body.body = npc end
    fn(g)
  end)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

describe("PZBody: out of the world and back", function()
  it("in the world he is left alone", function()
    inGame({}, function(g)
      eq(g.body:keepIfLost(), false)
      eq({ g.log, g.body:exists(), g.body:waiting(), g.body:gone() }, { {}, true, false, false })
    end)
  end)

  it("out of it he is kept, and waits", function()
    inGame({ world = false }, function(g)
      eq(g.body:keepIfLost(), true)
      eq(g.log, { "stop", "keep" }, "the game took him out already")
      eq({ g.body:exists(), g.body:waiting(), g.body:gone() }, { false, true, false })
      eq(g.body:keepIfLost(), false, "once")
    end)
  end)

  it("he cannot be saved: he stays as he is, for the next try", function()
    inGame({ world = false, cannotSave = true }, function(g)
      eq({ g.body:keepIfLost(), g.body:exists(), g.log }, { false, true, { "stop", "keep" } })
      eq({ g.body:bringNearPlayer(), g.body:exists() }, { false, true })
    end)
  end)

  it("brought: next to the player, from the world or not", function()
    inGame({}, function(g)
      eq(g.body:bringNearPlayer(), true)
      eq(g.log, { "stop", "keep", "off his square", "out of the world", "place 4.5 4.5 0" })
      eq(g.body:exists(), false, "until he is adopted")
    end)
    inGame({ world = false }, function(g)
      eq({ g.body:bringNearPlayer(), g.log }, { true, { "stop", "keep", "place 4.5 4.5 0" } })
    end)
    inGame({ here = false }, function(g)
      g.waiting = 1
      eq({ g.body:bringNearPlayer(), g.log }, { true, { "place 4.5 4.5 0" } })
    end)
  end)

  it("not through a wall, nor on something; else where the player stands", function()
    inGame({ walls = { ["4,4"] = true }, taken = { ["4,5"] = true } }, function(g)
      g.body:bringNearPlayer()
      eq(g.log[#g.log], "place 4.5 6.5 0")
    end)
    local walls = {}
    for x = 4, 6 do for y = 4, 6 do walls[x .. "," .. y] = true end end
    inGame({ walls = walls }, function(g)
      g.body:bringNearPlayer()
      eq(g.log[#g.log], "place 5.5 5.5 0")
    end)
  end)

  it("no body anywhere, the player nowhere, or no Java: false, and he is not touched", function()
    inGame({ here = false }, function(g) eq({ g.body:bringNearPlayer(), g.body:gone() }, { false, true }) end)
    inGame({ nowhere = true }, function(g) eq({ g.body:bringNearPlayer(), g.log }, { false, {} }) end)
    inGame({ noJava = true }, function(g)
      eq({ g.body:bringNearPlayer(), g.body:keepIfLost(), g.body:waiting(), g.log }, { false, false, false, {} })
    end)
  end)

  it("gone: not while one is in the file, nor when the file or Java cannot tell", function()
    for _, o in ipairs({ { unbuilt = 1 }, { savingOff = true }, { noJava = true } }) do
      o.here = false
      inGame(o, function(g) eq(g.body:gone(), false) end)
    end
  end)
end)
