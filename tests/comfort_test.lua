-- Client spec: comforting the child (COA_Comfort), with the game's part faked: the menu,
-- walking up, waiting for the child to get up, how close they come, and that it counts.
local describe, it, eq = T.describe, T.it, T.eq

local function near(got, want, msg)
  T.truthy(math.abs(got - want) < 1e-6, (msg or "") .. ": expected " .. want .. ", got " .. got)
end

-- g.npc, g.player: { x, y, seated }. g.now: ms. g.queue: the actions; g.counted: what reached the child.
local function inGame(fn)
  local g = { now = 0, queue = {}, counted = {}, asleep = false, crying = false, near = true, beside = true, approach = true }
  local function body(b)
    return {
      getX = function() return b.x end, getY = function() return b.y end,
      setX = function(_, x) b.x = x end, setY = function(_, y) b.y = y end,
      isSittingOnFurniture = function() return b.seated == "seat" end, isSitOnGround = function() return b.seated == "ground" end,
      isOnBed = function() return b.seated == "bed" end, isDead = function() return b.dead == true end,
      faceThisObject = function(_, o) b.faces = o end, shouldBeTurning = function() return b.turning == true end,
      isTimedActionInstant = function() return b.instant == true end,
    }
  end
  g.me, g.him = { x = 0, y = 0 }, { x = 1, y = 0 }
  local player, npc = body(g.me), body(g.him)
  g.player, g.npc = player, npc
  local Base = {}
  function Base:derive() return setmetatable({}, { __index = self }) end
  function Base:new(character)
    self.__index = self
    return setmetatable({ character = character }, self)
  end
  function Base:setActionAnim(v) self.anim = v end
  function Base:setAnimVariable(k, v) self[k] = v end
  function Base:setOverrideHandModels(one, two) self.hands = { one or "nothing", two or "nothing" } end
  function Base:forceStop() self.stopped = true end
  function Base.perform(a) a.over = true end
  local function menu()
    local m = { options = {} }
    function m:addOption(name, target, onSelect)
      local o = { name = name, target = target, onSelect = onSelect }
      table.insert(self.options, o)
      return o
    end
    function m:addSubMenu(option, sub) option.sub = sub end
    return m
  end
  g.menu = menu
  local COA_ = setmetatable({
    Child = { body = { npc = function() return not g.gone and npc or nil end }, name = function() return "Maya" end,
              comfort = function(how) table.insert(g.counted, how) end,
              service = { asleep = function() return g.asleep end, crying = function() return g.crying end } },
    Belongings = { near = function() return g.near end, beside = function() return g.beside end, approach = function() return g.approach end },
  }, { __index = COA })
  local globals = {
    COA = COA_, ISBaseTimedAction = Base, ISTimedActionQueue = { add = function(a) table.insert(g.queue, a) end },
    ISContextMenu = { getNew = menu, get = function() g.opened = menu(); return g.opened end },
    getSpecificPlayer = function() return player end, getTimestampMs = function() return g.now end,
    getMouseX = function() return 0 end, getMouseY = function() return 0 end,
  }
  player.getPlayerNum = function() return 0 end
  local mods = { "TimedActions/ISBaseTimedAction", "TimedActions/ISTimedActionQueue", "ISUI/ISContextMenu", "COA_Child", "COA_Belongings" }
  local before, had = {}, {}
  for k, v in pairs(globals) do before[k] = _G[k] or false; _G[k] = v end
  for _, m in ipairs(mods) do had[m] = package.loaded[m] or false; package.loaded[m] = true end
  package.loaded["COA_Comfort"] = nil
  local ok, err = pcall(function()
    require "COA_Comfort"
    g.M = COA_.Comfort
    fn(g)
  end)
  package.loaded["COA_Comfort"] = nil
  for m, v in pairs(had) do package.loaded[m] = v or nil end
  for k, v in pairs(before) do _G[k] = v or nil end
  COAComfortAction = nil
  if not ok then error(err, 0) end
end

local function names(menu)
  local out = {}
  for i, o in ipairs(menu.options) do out[i] = o.name end
  return out
end

describe("COA_Comfort: the menu", function()
  it("a hug and a pat; the tears only when there are some", function()
    inGame(function(g)
      local m = g.menu()
      g.M.addOptions(m)
      eq({ names(m), names(m.options[1].sub) }, { { "Comfort Maya" }, { "Hug", "Pat on the head" } })
      g.crying = true
      g.M.openMenu()
      local sub = g.opened.options[1].sub
      eq(names(sub), { "Hug", "Pat on the head", "Wipe the tears" })
      for i, how in ipairs({ "hug", "pat", "tears" }) do
        sub.options[i].onSelect(sub.options[i].target)
        eq(g.queue[i].comfort, how)
      end
    end)
  end)

  it("asleep, left alone; no child, no menu", function()
    inGame(function(g)
      g.asleep = true
      local m = g.menu()
      g.M.addOptions(m)
      eq({ m.options[1].notAvailable, m.options[1].sub }, { true, nil })
      g.gone = true
      g.M.openMenu()
      g.M.give("hug")
      eq({ g.opened, g.queue }, { nil, {} })
    end)
  end)

  it("too far to walk up: nothing", function()
    inGame(function(g)
      g.approach = false
      g.M.give("hug")
      eq(g.queue, {})
    end)
  end)
end)

describe("COA_Comfort: the action", function()
  local function giving(g, how)
    g.M.give(how)
    return g.queue[#g.queue]
  end

  it("each with its clip, and empty hands; it counts once it is over", function()
    for how, clip in pairs({ hug = "COAHug", pat = "COAPat", tears = "COATears" }) do
      inGame(function(g)
        local a = giving(g, how)
        eq({ a.otherPlayer == g.npc, a.begun, a:waitToStart(), a:isValid() }, { true, nil, false, true })
        a:start()
        eq({ a.begun, a.anim, a.hands }, { true, clip, { "nothing", "nothing" } })
        eq(g.counted, {})
        a:perform()
        eq({ g.counted, a.over }, { { how }, true })
      end)
    end
  end)

  it("instant, for those who play so", function()
    inGame(function(g)
      eq(giving(g, "hug").maxTime > 1, true)
      g.me.instant = true
      eq(giving(g, "hug").maxTime, 1)
    end)
  end)

  it("a hug waits until the child is up, but not for ever; and until you face each other", function()
    for _, on in ipairs({ "seat", "ground", "bed" }) do
      inGame(function(g)
        g.him.seated, g.now = on, 1000
        local a = giving(g, "hug")
        eq(a:waitToStart(), true, on)
        g.now = 6999
        eq(a:waitToStart(), true)
        g.now = 7000
        eq(a:waitToStart(), false, "long enough")
        g.now, g.him.seated = 1500, nil
        eq(a:waitToStart(), false, "up")
        g.me.turning = true
        eq(a:waitToStart(), true, "turning")
      end)
    end
  end)

  it("a pat where the child sits: you bend down, and nobody is moved", function()
    inGame(function(g)
      g.him.seated = "seat"
      local a = giving(g, "pat")
      eq(a:waitToStart(), false)
      a:start()
      eq({ a.anim, a.LootPosition }, { "Loot", "Low" })
      a:update()
      eq({ g.him.x, g.him.faces }, { 1, nil })
    end)
  end)

  it("standing, the child is drawn close, little by little, and no closer than that", function()
    for how, gap in pairs({ hug = 0.30, pat = 0.50 }) do
      inGame(function(g)
        g.him.x, g.him.y = 0.6, 0.8
        local a = giving(g, how)
        a:update()
        near(math.sqrt(g.him.x ^ 2 + g.him.y ^ 2), 0.97, "a step")
        near(g.him.y / g.him.x, 0.8 / 0.6, "straight")
        for _ = 1, 100 do a:update() end
        near(math.sqrt(g.him.x ^ 2 + g.him.y ^ 2), gap, how)
        eq({ g.him.faces == g.player, g.me.faces == g.npc, g.me.x, g.me.y }, { true, true, 0, 0 })
      end)
    end
  end)

  it("nearer than that already, or on the very same spot: left where they are", function()
    for _, x in ipairs({ 0.2, 0 }) do
      inGame(function(g)
        g.him.x = x
        giving(g, "hug"):update()
        eq(g.him.x, x)
      end)
    end
  end)

  it("the child ran, died, or is gone: it is off", function()
    inGame(function(g)
      local a = giving(g, "hug")
      g.beside = false
      a:update()
      eq({ a.stopped, g.him.x }, { true, 1 })
      g.near = false
      eq(a:isValid(), false, "far")
      g.near, g.him.dead = true, true
      eq(a:isValid(), false, "dead")
      g.him.dead, g.gone = nil, true
      eq(a:isValid(), false, "gone")
    end)
  end)
end)
