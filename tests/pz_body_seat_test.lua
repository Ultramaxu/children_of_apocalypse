-- Spec: PZBody gets the child on a seat or a bed (intent.on) with the game's own
-- actions, up again before he walks, and on the ground when it cannot be.
-- With fakes of the game.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local Bed = require "COA/domain/Bed"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local SEAT = { kind = "seat", x = 8, y = 20, z = 0 }
local BED = { kind = "bed", x = 16, y = 16, z = 0 }

local function always(v) return function() return v end end
local function list(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end

-- Runs fn(g) with the game faked. g.queue: the actions queued, by name; g.events
-- and g.vars: what the body was told. g.act(name): that action is over.
local function seating(o, fn)
  local before = {}
  local g = { at = { 8.5, 21.5, 0 }, queue = {}, events = {}, vars = {}, log = {}, now = 0, rests = nil, faced = 0, sneaking = nil, cleared = 0, reset = 0 }
  local furniture = {
    name = "chair", getProperties = always({
      get = function(_, k) return k == "CustomName" and (o.name or "Chair") or k == "Facing" and o.facing ~= false and "S" or nil end,
      has = function(_, flag) return flag == "bed flag" end }),
    getX = always(BED.x), getY = always(BED.y), getZ = always(0),
    isFurnitureOccupied = function() return g.occupied or false end,
    getSprite = always({ getSpriteGrid = always(o.grid ~= false and {
      getSpriteGridPosX = always(0), getSpriteGridPosY = always(1), getWidth = always(1), getHeight = always(2) } or nil) }),
  }
  local other = { getProperties = always(nil) }
  local head = { name = "head", getSprite = always({ getName = always("furniture_bedding_01_16") }), getProperties = always({ get = always(nil), has = always(true) }),
                 getX = always(BED.x), getY = always(BED.y - 1), getZ = always(0) }
  local npc = {
    isOnBed = function() return g.rests == "bed" end,
    isSittingOnFurniture = function() return g.rests == "seat" end,
    getCurrentActionContextStateName = function() return g.state or (g.rests == "bed" and "onbed") or "idle" end,
    isSitOnGround = function() return g.rests == "ground" end,
    isCurrentState = always(false),
    getCharacterActions = always({ size = function() return #g.queue end }),
    getPathFindBehavior2 = always({ cancel = function() end }), setPath2 = function() end,
    reportEvent = function(_, e) g.events[#g.events + 1] = e end,
    setVariable = function(_, k, v) g.vars[k] = v end,
    getVariableBoolean = function(_, k) return g.vars[k] == true end,
    getVariableString = function(_, k) return g.vars[k] end,
    setSneaking = function(_, v) g.sneaking = v end, setSprinting = function() end,
    faceLocationF = function(_, x, y) g.faced, g.looks = g.faced + 1, { x, y } end,
    getX = function() return g.at[1] end, getY = function() return g.at[2] end, getZ = function() return g.at[3] end,
    shouldBeTurning = function() return g.turning or false end,
    setTargetAndCurrentDirection = function(_, x, y) g.turned = { x, y } end,
    setSitOnFurnitureObject = function(_, v) g.sitsOn = v end,
    setSolid = function(_, v) g.solid = v end,
    setX = function(_, v) g.at[1] = v end, setY = function(_, v) g.at[2] = v end, setZ = function(_, v) g.at[3] = v end,
  }
  local function action(name, more)
    local a = { name = name }
    for k, v in pairs(more or {}) do a[k] = v end
    return a
  end
  local square = { getObjects = always(list(o.gone and { other } or { other, furniture })), isFree = always(true),
                   getX = always(1), getY = always(1), getZ = always(0) }
  local globals = {
    coaNpcSetProportions = o.java ~= false and function(who, config) g.lifted = { who, config.bedHeight }; return true end or nil,
    coaNpcOffBed = function(who) g.freed, g.rests = who, nil end,
    getTimestampMs = function() return g.now end,
    getSpecificPlayer = function() return g.player and { getX = function() return g.player[1] end, getY = function() return g.player[2] end } end,
    getCell = always({ getGridSquare = function(_, x, y)
      if o.unloaded then return nil end
      if x == BED.x and y == BED.y - 1 then return { getObjects = always(list(o.half and { other } or { other, head })) } end
      if o.name ~= "Bed" or x < BED.x - 1 or x == BED.x and y == BED.y then return square end
      if o.crammed and y == BED.y then return nil end -- the edge of what is loaded
      return { isFree = always(y == BED.y or x == BED.x - 1), -- a nightstand by his head on one side
               isBlockedTo = function(_, to) return x == BED.x - 1 and to ~= square end } -- a wall on the other
    end }),
    IsoFlagType = { bed = "bed flag" },
    instanceof = always(false),
    PlayerSitOnGroundState = { instance = always({}) },
    CharacterActionAnims = { Read = "Read" },
    SeatingManager = { getInstance = always({ getTilePositionCount = always(o.positions or 1) }) },
    ISTimedActionQueue = {
      clear = function() g.queue, g.cleared = {}, g.cleared + 1 end,
      add = function(a) g.queue[#g.queue + 1] = a end,
    },
    ISWalkToTimedAction = { new = function() return action("walk") end },
    ISWaitWhileGettingUp = { new = function() return action("get up", { forceComplete = function(a) a.over = true end }) end },
    ISGetOnBedAction = { new = function(_, who, what)
      truthy(who == npc, "he does")
      return action("get in bed", { bed = what })
    end },
    ISPathFindAction = { pathToNearest = function(_, who, spots)
      truthy(who == npc, "he walks")
      return action("path", { spots = spots })
    end, pathToSitOnFurniture = function(_, who, what, any)
      truthy(who == npc and what == furniture and any, "the path to it")
      return action("path", { setOnComplete = function(a, f) a.done = f end })
    end },
    ISRestAction = { new = function(_, who, what, animated)
      truthy(who == npc and what == furniture and animated, "to rest on it")
      return action("sit down", { forceProgressBar = true })
    end },
    ISBaseTimedAction = { new = function() return action("read", {
      setAnimVariable = function(_, k, v) g.vars[k] = v end, setOverrideHandModels = function(a, one, two) a.hands = { one or "nothing", two or "nothing" } end,
      setActionAnim = function(a, v) a.anim = v end,
      setOverrideHandModelsString = function(a, one, two) a.hands = { one or "nothing", two } end }) end },
  }
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  local ok, err = pcall(function()
    local body = (require "COA/adapters/PZBody").new(function(line) g.log[#g.log + 1] = line end)
    body.body = npc
    g.body, g.furniture, g.npc = body, furniture, npc
    function g.names()
      local out = {}
      for i, a in ipairs(g.queue) do out[i] = a.name end
      return out
    end
    function g.apply(intent, now)
      g.now = now or g.now
      intent.gait = "walk"
      body:apply(intent)
      return g.names()
    end
    -- The first action in the queue is over.
    function g.over()
      local a = table.remove(g.queue, 1)
      if a.done then a.done() end
    end
    fn(g, body)
  end)
  for k, v in pairs(before) do _G[k] = v or nil end
  if not ok then error(err, 0) end
end

local function sit(more)
  local i = { posture = "sit", on = SEAT }
  for k, v in pairs(more or {}) do i[k] = v end
  return i
end
local function sleep() return { posture = "sleep", on = BED } end
local function stand(move) return { posture = "stand", move = move } end
local AWAY = { kind = "goto", x = 1, y = 1, z = 0 }

-- On the seat (or in the bed), its actions over.
local function settled(g, intent, on)
  g.apply(intent)
  while #g.queue > 0 do g.over() end
  g.rests = on
  g.vars.OnBedStarted = on == "bed"
  g.apply(intent)
end

describe("PZBody: asleep on the ground", function()
  it("sits down there, with the sleeping pose until he wakes up", function()
    seating({}, function(g)
      g.apply({ posture = "sleep" })
      eq({ g.events, g.vars.COAAsleep }, { { "EventSitOnGround" }, true })
      g.rests = "ground"
      g.apply({ posture = "sit" })
      eq({ g.events, g.vars.COAAsleep }, { { "EventSitOnGround" }, false }, "awake, still sitting")
    end)
  end)
end)

describe("PZBody: on a seat", function()
  it("walks up to it and sits down, once, without a progress bar over the player", function()
    seating({}, function(g)
      eq(g.apply(sit()), { "path" })
      eq(g.apply(sit()), { "path" }, "not again each tick")
      g.queue[1].goalFurnitureObject = g.furniture
      g.over()
      eq(g.names(), { "sit down" })
      eq(g.queue[1].forceProgressBar, false)
      g.rests = "seat"
      g.over()
      eq({ g.apply(sit(), 60000), g.events, g.vars.forceGetUp }, { {}, {}, nil })
    end)
  end)

  it("the way there and sitting down is not walking", function()
    seating({}, function(g, body)
      g.apply(sit())
      eq(body:walking(), false)
      g.apply(stand(AWAY))
      eq(body:walking(), true)
      g.queue = {}
      eq(body:walking(), false)
    end)
  end)

  it("sat there he looks where the seat does; on the ground, where he is told", function()
    seating({}, function(g)
      settled(g, sit({ face = { x = 1, y = 1 } }), "seat")
      g.apply(sit({ face = { x = 1, y = 1 } }))
      eq(g.faced, 0)
      g.rests = "ground"
      g.apply({ posture = "sit", face = { x = 1, y = 1 } })
      eq(g.faced, 1)
    end)
  end)

  it("up first, then off", function()
    seating({}, function(g)
      settled(g, sit(), "seat")
      eq(g.apply(stand(AWAY)), { "get up", "walk" })
      local up = g.queue[1]
      up:start()
      eq({ g.vars.forceGetUp, up.over }, { true, nil })
      up:update()
      eq(up.over, nil, "still on it")
      g.rests = nil
      up:update()
      eq(up.over, true)
    end)
  end)

  it("not up after a while: he goes anyway", function()
    seating({}, function(g)
      settled(g, sit(), "seat")
      g.apply(stand(AWAY), 100)
      local up = g.queue[1]
      up:start()
      g.now = 5099
      up:update()
      eq(up.over, nil)
      g.now = 5100
      up:update()
      eq(up.over, true)
    end)
  end)

  it("up with nowhere to go; and off the moment he changes his mind on the way there", function()
    seating({}, function(g)
      settled(g, sit(), "seat")
      g.apply(stand())
      eq({ g.names(), g.vars.forceGetUp }, { {}, true })
      g.rests, g.vars.forceGetUp = nil, nil
      g.apply(sit())
      eq(g.apply(stand()), {})
      eq({ g.vars.forceGetUp, g.sneaking }, { nil, false })
    end)
  end)

  it("he had sat down after all, as he changed his mind: up", function()
    seating({}, function(g)
      g.apply(sit())
      g.apply(stand())
      g.rests = "seat"
      g.apply(stand())
      eq(g.vars.forceGetUp, true)
    end)
  end)

  it("from the ground, or another seat: up first", function()
    for _, from in ipairs({ "ground", "seat" }) do
      seating({}, function(g)
        g.rests = from
        eq(g.apply(sit()), { "get up", "path" }, from)
      end)
    end
  end)
end)

describe("PZBody: no seat to be had, he sits on the ground", function()
  local GROUND = { "EventSitOnGround" }

  it("gone, not loaded, taken, or one the game has no way to sit on", function()
    for what, o in pairs({ gone = { gone = true }, unloaded = { unloaded = true }, taken = { occupied = true }, no_data = { positions = 0 } }) do
      seating(o, function(g)
        g.occupied = o.occupied
        eq({ g.apply(sit()), g.events }, { {}, GROUND }, what)
        g.apply(sit())
        eq(g.events, GROUND, what .. ", once")
      end)
    end
  end)

  it("the way there fails: after a moment", function()
    seating({}, function(g)
      g.apply(sit(), 0)
      g.queue = {}
      g.apply(sit(), 100)
      eq(g.events, {}, "the game takes a moment between two actions")
      g.apply(sit(), 1600)
      eq(g.events, GROUND)
      eq(#g.log, 1)
    end)
  end)

  it("the way there ends at nothing", function()
    seating({}, function(g)
      g.apply(sit(), 0)
      g.over()
      eq(g.names(), {})
    end)
  end)

  it("it takes far too long", function()
    seating({}, function(g)
      g.apply(sit(), 0)
      eq(g.apply(sit(), 29000), { "path" })
      eq({ g.apply(sit(), 30000), g.events }, { {}, GROUND })
    end)
  end)

  it("he fell off it: on the ground too", function()
    seating({}, function(g)
      settled(g, sit(), "seat")
      g.apply(sit(), 50000)
      g.rests = nil
      g.apply(sit(), 51000)
      eq(g.events, {})
      g.apply(sit(), 51500)
      eq(g.events, GROUND)
    end)
  end)

  it("told to sit on the ground while on a seat: up, then down", function()
    seating({}, function(g)
      settled(g, sit(), "seat")
      g.apply({ posture = "sit" })
      eq({ g.vars.forceGetUp, g.events }, { true, {} })
      g.rests = nil
      g.apply({ posture = "sit" })
      eq(g.events, GROUND)
    end)
  end)

  it("sitting on the ground already: he stays; and gets up when told", function()
    seating({}, function(g)
      g.rests = "ground"
      g.apply({ posture = "sit" })
      eq(g.events, {})
      g.apply({ posture = "crouch" })
      eq({ g.vars.forceGetUp, g.sneaking }, { true, true })
    end)
  end)
end)

describe("PZBody: in bed", function()
  it("gets in, then lies down asleep, once in it", function()
    seating({ name = "Bed" }, function(g)
      eq(g.apply(sleep()), { "path", "get in bed" })
      g.queue, g.rests = {}, "bed"
      g.apply(sleep())
      eq(g.vars.OnBedAnim, nil, "still getting in")
      g.vars.OnBedStarted, g.vars.OnBedAnim = true, "Awake"
      g.apply(sleep())
      eq(g.vars.OnBedAnim, "Asleep")
      g.apply(sleep(), 60000)
      eq({ g.names(), g.events }, { {}, {} })
    end)
  end)

  it("up first, then off", function()
    seating({ name = "Bed" }, function(g)
      settled(g, sleep(), "bed")
      eq(g.apply(stand(AWAY)), { "get up", "walk" })
      g.queue[1]:start()
      g.queue[1]:update()
      eq(g.queue[1].over, nil)
    end)
  end)

  it("still getting out of it, he is not up yet", function()
    seating({ name = "Bed" }, function(g)
      settled(g, sleep(), "bed")
      g.apply(stand(AWAY))
      g.queue[1]:start()
      g.state = "getup"
      g.queue[1]:update()
      eq(g.queue[1].over, nil)
    end)
  end)

  it("hit in his sleep: the game leaves him marked as in bed; he is freed, and can go", function()
    seating({ name = "Bed" }, function(g)
      settled(g, sleep(), "bed")
      g.state = "idle"
      eq(g.apply(stand(AWAY)), { "walk" })
      eq(g.freed, g.npc)
    end)
  end)

  it("one of a single piece he cannot lie in: he sits on it", function()
    seating({ name = "Bed", grid = false }, function(g) eq(g.apply(sleep()), { "path" }) end)
    seating({ name = "Bed", grid = false }, function(g)
      settled(g, sleep(), "seat")
      eq(g.vars.OnBedAnim, nil)
    end)
  end)

  it("asleep on a couch, he sits on it: it is no bed, though it is of several pieces too", function()
    local nap = { posture = "sleep", on = SEAT }
    seating({ name = "Couch" }, function(g) eq(g.apply(nap), { "path" }) end)
    seating({ name = "Couch" }, function(g)
      settled(g, nap, "seat")
      eq({ g.vars.OnBedAnim, g.events, #g.log }, { nil, {}, 0 })
      eq(g.apply(nap, 60000), {}, "and stays there")
    end)
  end)

  it("by the way the bed itself faces, from its head, whatever half he was sent to", function()
    seating({ name = "Bed" }, function(g)
      g.apply(sleep())
      local s = Bed.spots("S", BED.x, BED.y - 1)
      eq(g.queue[1].spots, { s[3].x, s[3].y, BED.z }, "not through a wall, nor where something stands")
      local a = g.queue[2]
      eq(a.bed.name, "head")
      a:setBeforeSitDirection() -- he stands at 8.5, 21.5
      local way, x, y = Bed.wayIn("S", BED.x, BED.y - 1, 8.5, 21.5)
      eq({ g.vars.OnBedDirection, g.looks }, { way, { x, y } })
      a:setWhileSittingDirection()
      eq(g.looks, { Bed.ahead("S", 8.5, 21.5) })
    end)
  end)

  -- The animation carries him the way his body points: he must point across the bed first.
  it("he gets in only once he has turned to the bed, and stood so for a moment", function()
    seating({ name = "Bed" }, function(g)
      g.apply(sleep())
      local a = g.queue[2]
      local function waits(now, turning)
        g.now, g.turning = now, turning
        return a:waitToStart()
      end
      eq(waits(1000, false), true, "just there: the game has not begun to turn him")
      eq({ g.sitsOn.name, g.faced }, { "head", 1 })
      eq(waits(1100, true), true, "turning")
      eq(waits(1500, true), true)
      eq({ waits(1600, false), waits(1799, false) }, { true, true }, "turned, for a moment")
      eq(g.turned, nil)
      eq(waits(1800, false), false)
      local _, x, y = Bed.wayIn("S", BED.x, BED.y - 1, 8.5, 21.5)
      eq(g.turned, { x - 8.5, y - 21.5 }, "and exactly so")
    end)
  end)

  it("he is drawn at the height of that bed, from when he gets in; without the Java half, as he was", function()
    for _, java in ipairs({ true, false }) do
      seating({ name = "Bed", java = java }, function(g)
        g.apply(sleep())
        local a = g.queue[2]
        a:waitToStart()
        eq(g.lifted, nil, "not yet")
        g.now = 1000
        eq(a:waitToStart(), false)
        local want = COA.Domain.ChildBody.onBed("furniture_bedding_01_16").bedHeight
        eq(g.lifted and g.lifted[2], java and want or nil)
        if java then truthy(g.lifted[1] == g.npc, "he is") end
      end)
    end
  end)

  it("he lies beside it all the same: put in the middle of it, and the log says so", function()
    seating({ name = "Bed" }, function(g)
      g.apply(sleep())
      g.queue, g.rests, g.at = {}, "bed", { BED.x - 0.3, BED.y + 0.5, 0 }
      g.apply(sleep())
      eq({ g.at[1], #g.log }, { BED.x - 0.3, 0 }, "getting in, from its foot")
      g.vars.OnBedStarted = true
      g.apply(sleep())
      eq({ g.at, #g.log }, { { BED.x + 0.5, BED.y - 0.5, 0 }, 1 })
      g.state, g.at = "getup", { BED.x - 0.3, BED.y + 0.5, 0 }
      g.apply(stand(AWAY))
      eq(g.at[1], BED.x - 0.3, "getting out, beside it is where he goes")
    end)
  end)

  it("the game pushes him through the wall as he gets in, or out: he is held on the bed, and the log says so once", function()
    seating({ name = "Bed" }, function(g)
      g.apply(sleep())
      g.queue, g.rests, g.at = {}, "bed", { BED.x + 0.4, BED.y + 0.5, 0 }
      g.apply(sleep())
      eq(g.at, { BED.x + 0.4, BED.y + 0.5, 0 })
      for _ = 1, 2 do
        g.at = { BED.x - 0.1, BED.y + 0.5, -0.02 }
        g.apply(sleep())
        eq(g.at, { BED.x + 0.4, BED.y + 0.5, 0 })
      end
      eq(#g.log, 1)
      g.state, g.at = "getup", { BED.x - 0.1, BED.y + 0.5, 0 }
      g.apply(stand(AWAY))
      eq(g.at[1], BED.x + 0.4, "getting out")
      g.state, g.rests, g.at = nil, nil, { 1, 1, 0 }
      g.apply(stand(AWAY))
      eq(g.at, { 1, 1, 0 }, "out of it, he goes where he likes")
    end)
  end)

  it("no way to lie in it: asleep sitting on it", function()
    for what, o in pairs({ half = { half = true }, nowhere = { facing = false }, no_room = { crammed = true } }) do
      o.name = "Bed"
      seating(o, function(g) eq({ g.apply(sleep()), g.events, #g.log }, { { "path" }, {}, 0 }, what) end)
    end
  end)

  it("nor to sit on it: on the ground, and the log says so", function()
    for what, o in pairs({ half = { half = true }, nowhere = { facing = false }, no_room = { crammed = true } }) do
      o.name, o.positions = "Bed", 0
      seating(o, function(g)
        g.apply(sleep())
        eq({ g.names(), g.events, #g.log }, { {}, { "EventSitOnGround" }, 1 }, what)
      end)
    end
  end)
end)

describe("PZBody: reading", function()
  local function read(o)
    local i = sit(o)
    i.anim = "read"
    return i
  end

  it("once sat down, with a book in his hands", function()
    seating({}, function(g, body)
      eq(g.apply(read()), { "path" })
      settled(g, read(), "seat")
      eq(g.names(), { "read" })
      local a = g.queue[1]
      a:start()
      eq({ a.anim, a.hands, g.vars.ReadType, a.isValid() }, { "Read", { "nothing", "Book" }, "book", true })
      eq({ a.stopOnWalk, a.stopOnRun, a.stopOnAim, a.useProgressBar }, { false, false, false, false })
      eq(g.apply(read()), { "read" }, "one book")
      eq(body:walking(), false)
    end)
  end)

  it("on the ground too", function()
    seating({}, function(g)
      local i = { posture = "sit", anim = "read" }
      eq(g.apply(i), {}, "sitting down")
      g.rests = "ground"
      eq(g.apply(i), { "read" })
    end)
  end)

  it("the book goes when he stops, still sitting", function()
    seating({}, function(g)
      settled(g, read(), "seat")
      eq(g.apply(sit()), {})
      eq(g.vars.forceGetUp, nil)
      local cleared = g.cleared
      g.apply(sit())
      eq(g.cleared, cleared, "and nothing else is stopped")
    end)
  end)

  it("he gets up from it to go", function()
    seating({}, function(g)
      settled(g, read(), "seat")
      eq(g.apply(stand(AWAY)), { "get up", "walk" })
    end)
  end)
end)

describe("PZBody: crying, and hugging back", function()
  it("where he stands, with nothing in his hands, until he stops; it is not walking", function()
    for anim, clip in pairs({ cry = "COACry", hug = "COAHugBack" }) do
      seating({}, function(g, body)
        local i = { posture = "stand", anim = anim }
        eq(g.apply(i), { "read" }, "an action of ours")
        local a = g.queue[1]
        a:start()
        eq({ a.anim, a.hands, a.isValid(), body:walking() }, { clip, { "nothing", "nothing" }, true, false })
        eq(g.apply(i), { "read" }, "one")
        eq(g.apply(stand()), {})
      end)
    end
  end)

  it("hugged, the game does not push the two apart; nor after it, until there is room", function()
    seating({}, function(g)
      g.at, g.player = { 5, 5, 0 }, { 5, 5.9 }
      g.apply({ posture = "stand", anim = "cry" })
      eq(g.solid, nil, "as it was")
      g.apply({ posture = "stand", anim = "hug" })
      eq(g.solid, false)
      g.apply({ posture = "stand", anim = "hug" })
      eq(g.solid, false, "all along, still far or not")
      g.player = { 5, 5.3 }
      g.apply(stand())
      eq(g.solid, false, "let go, still close")
      g.player = { 5.3, 5.4 }
      g.apply(stand())
      eq(g.solid, true, "half a tile")
      g.solid = nil
      g.apply(stand())
      eq(g.solid, nil, "once")
    end)
  end)

  it("no player any more: solid again", function()
    seating({}, function(g)
      g.apply({ posture = "stand", anim = "hug" })
      g.apply(stand())
      eq(g.solid, true)
    end)
  end)

  it("told to stop walking as well: again on the next tick", function()
    seating({}, function(g)
      local i = { posture = "stand", anim = "cry", move = { kind = "stop" } }
      g.apply(i)
      eq(g.apply({ posture = "stand", anim = "cry" }), { "read" })
    end)
  end)

  it("from a cry into a hug: the one, then the other", function()
    seating({}, function(g)
      g.apply({ posture = "stand", anim = "cry" })
      g.apply({ posture = "stand", anim = "hug" })
      eq(#g.queue, 1)
      g.queue[1]:start()
      eq(g.queue[1].anim, "COAHugBack")
    end)
  end)

  it("sitting, once he is down; on his way up, once he is up", function()
    seating({}, function(g)
      eq(g.apply({ posture = "sit", anim = "cry" }), {}, "sitting down")
      g.rests = "ground"
      eq(g.apply({ posture = "sit", anim = "cry" }), { "read" })
      eq(g.apply({ posture = "stand", anim = "hug" }), {}, "getting up")
      g.rests = nil
      eq(g.apply({ posture = "stand", anim = "hug" }), { "read" })
    end)
  end)
end)

describe("PZBody: loaded where he sat", function()
  -- He was saved on a chair: its square is not free. free, blocked: by "dx,dy". bed: he was in
  -- a bed, its feet to the south, on its "head" or its "foot". Returns where he is, and the log.
  local function loaded(o)
    local at, log = { x = 5.4, y = 5.4 }, {}
    local before = {}
    local headRow = o.bed == "foot" and -1 or 0
    -- What stands on that square: half of the bed, or nothing.
    local function objects(dx, dy)
      local row = dy - headRow
      if not o.bed or dx ~= 0 or row < 0 or row > 1 then return list({}) end
      local grid = { getSpriteGridPosX = always(0), getSpriteGridPosY = always(row), getWidth = always(1), getHeight = always(2) }
      return list({ { getX = always(5), getY = always(5 + dy), getZ = always(0), getSprite = always({ getSpriteGrid = always(grid) }),
                      getProperties = always({ has = always(true),
                        get = function(_, k) return k == "CustomName" and "Bed" or k == "Facing" and "S" or nil end }) } })
    end
    local function square(dx, dy)
      local key = dx .. "," .. dy
      local sq = { getX = always(5 + dx), getY = always(5 + dy), getZ = always(0), isFree = always(o.free[key] or false), key = key,
                   getObjects = always(objects(dx, dy)) }
      sq.isBlockedTo = function(_, other) return (o.blocked or {})[other.key] or false end
      return sq
    end
    local npc = { getCurrentSquare = function() if not o.nowhere then return square(0, 0) end end,
                  setX = function(_, x) at.x = x end, setY = function(_, y) at.y = y end,
                  getHumanVisual = always({ setBeardModel = function() end }), resetModel = function() end }
    for k, v in pairs({ coaNpcGet = always(npc), IsoFlagType = { bed = "bed flag" },
                        getCell = always({ getGridSquare = function(_, x, y) return square(x - 5, y - 5) end }) }) do
      before[k] = _G[k] or false
      _G[k] = v
    end
    local ok, err = pcall(function()
      eq((require "COA/adapters/PZBody").new(function(line) log[#log + 1] = line end):adoptLoaded("boy"), true)
    end)
    for k, v in pairs(before) do _G[k] = v or nil end
    if not ok then error(err, 0) end
    return { at.x, at.y }, log
  end

  it("next to it, not through a wall", function()
    eq(loaded({ free = { ["0,1"] = true, ["1,0"] = true } }), { 5.5, 6.5 })
    eq(loaded({ free = { ["0,1"] = true, ["1,0"] = true }, blocked = { ["0,1"] = true } }), { 6.5, 5.5 })
  end)

  it("he was standing, or there is no room, or no square: where he was", function()
    eq(loaded({ free = { ["0,0"] = true, ["0,1"] = true } }), { 5.4, 5.4 })
    eq(loaded({ free = {} }), { 5.4, 5.4 })
    eq(loaded({ free = {}, nowhere = true }), { 5.4, 5.4 })
  end)

  -- A real bedroom: walls behind the head and on one side, a cupboard on the other.
  it("in a bed, its head boxed in: beside its foot, whichever half he was on", function()
    eq(loaded({ bed = "head", free = { ["0,-1"] = true, ["1,1"] = true }, blocked = { ["0,-1"] = true } }), { 6.5, 6.5 })
    eq(loaded({ bed = "foot", free = { ["1,0"] = true } }), { 6.5, 5.5 })
  end)

  it("in a bed with no room at its sides: next to him, if there is any", function()
    eq(loaded({ bed = "foot", free = { ["0,1"] = true } }), { 5.5, 6.5 })
  end)

  it("no room anywhere: the log says so, and only then", function()
    for _, bed in ipairs({ false, "head" }) do
      local at, log = loaded({ bed = bed, free = {} })
      eq({ at, #log }, { { 5.4, 5.4 }, 1 })
    end
    for _, o in ipairs({ { free = { ["0,0"] = true } }, { free = { ["0,1"] = true } }, { bed = "head", free = { ["1,1"] = true } } }) do
      local _, log = loaded(o)
      eq(log, {})
    end
  end)
end)

describe("PZBody: healed (the debug panel)", function()
  it("all his wounds gone, by the game's own way; with no body, nothing", function()
    seating({}, function(g, body)
      local healed = 0
      g.npc.getBodyDamage = always({ RestoreToFullHealth = function() healed = healed + 1 end })
      body:heal()
      eq(healed, 1)
      body.body = nil
      body:heal()
      eq(healed, 1)
    end)
  end)
end)
