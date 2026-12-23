-- Application spec: ChildService keeps the house rules (saved with the game),
-- shows them and his home's layout to his domain, and passes on his news:
-- caught breaking a rule wakes the mind (or, with none online, he says a line);
-- a rule broken unseen is kept as his secret, for the mind to know.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()
local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }
local LAYOUT = { rooms = {}, windows = {}, seats = {}, beds = {},
                 tvs = { { x = 12, y = 8, z = 0, spotX = 12, spotY = 10, room = "livingroom" } } }

local function setup(o)
  o = o or {}
  local snap = { now = 0, hour = 12, player = { x = 100.5, y = 100.5, z = 0, sneaking = false },
                 child = { x = 5.5, y = 5.5, z = 0, walking = false, dead = false, hurt = {}, room = "kitchen", path = {} },
                 zombies = {} }
  local world = { layoutAsked = {} }
  function world:snapshot() return snap end
  function world:homeLayout(home) table.insert(self.layoutAsked, home.name); return LAYOUT end
  local body = { present = true, said = {}, applied = {} }
  function body:exists() return self.present end
  function body:adoptLoaded() return true end
  function body:apply(i) table.insert(self.applied, i) end
  function body:say(t) table.insert(self.said, t) end
  local store = { rules = o.saved, places = { home = HOME, avoid = {} } }
  function store:loadOrders() return { kind = "stay", x = 5, y = 5, z = 0 } end
  function store:saveOrders() end
  function store:loadMood() return nil end
  function store:saveMood() end
  function store:saveSex() end
  function store:loadSex() end
  function store:loadPlaces() return self.places end
  function store:savePlaces(p) self.places = p end
  function store:loadHouseRules() return self.rules end
  function store:saveHouseRules(r) self.rules = r end
  local events = { list = {} }
  function events:emit(type, data) table.insert(self.list, { type = type, data = data }) end
  local s = ChildService.new({ world = world, body = body, store = store, events = events, log = function() end,
                               mind = { online = function() return o.online end } },
                             { template = Templates.cautious_smart, random = function() return o.roll or 0.99 end })
  s:adoptLoaded()
  return s, { snap = snap, body = body, store = store, events = events, world = world }
end

local function emitted(p, type)
  local out = {}
  for _, e in ipairs(p.events.list) do if e.type == type then out[#out + 1] = e.data end end
  return out
end

local NO_TV = { kind = "forbid", text = "no TV", activity = "tv" }

describe("ChildService: house rules", function()
  it("adds one, saves it, and gives back the rule as kept", function()
    local s, p = setup()
    local rule, err = s:addHouseRule(NO_TV)
    eq(err, nil)
    eq(rule.id, "r1")
    eq(p.store.rules.rules[1].text, "no TV")
  end)

  it("refuses one it cannot follow, saving nothing", function()
    local s, p = setup()
    local rule, err = s:addHouseRule({ kind = "forbid", text = "be good" })
    eq(rule, nil)
    truthy(err)
    eq(p.store.rules, nil)
  end)

  it("drops one by id", function()
    local s, p = setup()
    s:addHouseRule(NO_TV)
    truthy(s:dropHouseRule("r1"))
    eq(p.store.rules.rules, {})
    falsy(s:dropHouseRule("r1"))
  end)

  it("starts with the saved ones", function()
    local s = setup({ saved = { rules = { { id = "r4", kind = "forbid", text = "no TV", activity = "tv" } }, nextId = 5 } })
    eq(s:houseRules().rules[1].id, "r4")
  end)

  it("shows them and the home's layout to his domain", function()
    local s, p = setup()
    s:addHouseRule(NO_TV)
    s:tick()
    eq(p.snap.houseRules.rules[1].text, "no TV")
    eq(p.snap.home, LAYOUT)
    eq(p.world.layoutAsked, { "home" })
  end)
end)

describe("ChildService: his news", function()
  local function onlyTv(s) s.child.cfg.homeActivities = { { name = "tv", weight = 1 } } end

  -- He goes to the TV (against the rule), gets there, and the player is
  -- (or is not) there to see.
  local function watchTv(s, p, seen)
    onlyTv(s)
    s:addHouseRule(NO_TV)
    s:tick()
    p.snap.child.x, p.snap.child.y, p.snap.child.walking = 12.5, 10.5, true
    s:tick()
    p.snap.child.walking = false
    if seen then p.snap.player.x, p.snap.player.y = 13.5, 10.5 end
    s:tick()
  end

  it("caught breaking a rule: the mind hears of it", function()
    local s, p = setup({ online = true })
    watchTv(s, p, true)
    eq(emitted(p, "broke_rule"), { { id = "r1", rule = "no TV", activity = "tv", caught = true } })
    eq(p.body.said, {})
  end)

  it("caught with no mind online: he says a line of his own", function()
    local s, p = setup({ online = false })
    watchTv(s, p, true)
    eq(#emitted(p, "broke_rule"), 0)
    eq(#p.body.said, 1)
  end)

  it("unseen: his secret, for the mind", function()
    local s, p = setup({ online = true })
    watchTv(s, p, false)
    p.snap.now = CFG.homeActivityMaxMs
    p.snap.hour = 12.5
    s:tick()
    eq(s:secrets(), { { rule = "no TV", activity = "tv", hour = 12.5 } })
    eq(#emitted(p, "broke_rule"), 0)
  end)

  it("his activity, for the mind", function()
    local s, p = setup()
    onlyTv(s)
    s:tick()
    eq(s:homeActivity(), "tv")
  end)
end)

describe("ChildService: edges", function()
  it("keeps the last MAX_SECRETS secrets, dropping the oldest", function()
    local s = setup()
    for i = 1, ChildService.MAX_SECRETS + 1 do
      s.child.news = { { type = "rule_secret", data = { rule = "rule " .. i, activity = "tv" } } }
      s:passNews({ hour = i })
    end
    local list = s:secrets()
    eq(#list, ChildService.MAX_SECRETS)
    eq(list[1].rule, "rule 2")
    eq(list[#list].rule, "rule " .. (ChildService.MAX_SECRETS + 1))
  end)

  it("a line with a placeholder and nothing to fill it keeps it as it is", function()
    local s, p = setup()
    s.child.lastLine = nil
    s:sayLine("avoidArea")
    truthy(p.body.said[1]:find("{place}", 1, true), p.body.said[1])
  end)

  it("orders that do not change are saved once; new ones, or new details, again", function()
    local s, p = setup()
    local saves = 0
    p.store.saveOrders = function() saves = saves + 1 end
    s.child:order({ kind = "stay" }) -- no point yet: he anchors it on his first tick
    s:tick()
    eq(saves, 1, "anchored: a new detail")
    s:tick()
    s:tick()
    eq(saves, 1, "unchanged")
    s.child:order({ kind = "follow" })
    s:tick()
    eq(saves, 2, "new orders")
  end)
end)
