-- Spec: hope (docs/templates.md, COA/domain/Hope.lua): what he sees wears it
-- down, what he likes to do and what the mind makes of a talk bring it back;
-- how much he has sets his spirits: low, mid or high.
local Hope = require "COA/domain/Hope"
local Mood = require "COA/domain/Mood"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Places = require "COA/domain/Places"
local HouseRules = require "COA/domain/HouseRules"
local Senses = require "COA/domain/Senses"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.cautious_smart:configFor()

local function near(actual, expected, what)
  if math.abs(actual - expected) > 0.001 then
    error((what and (what .. ": ") or "") .. "expected " .. expected .. ", got " .. actual, 2)
  end
end

local SEEN, UNSEEN = { { id = "a", seen = true } }, { { id = "a", seen = false } }

local function world(hours, o)
  o = o or {}
  return { now = o.now or 0, hours = hours, zombies = o.zombies, bodies = o.bodies, child = { asleep = o.asleep } }
end

-- What `hours` of that do to a mood, from the start of a day.
local function after(hours, o, pastime, mood)
  local m = mood or Mood.new({ hope = 50 })
  local from = o.from or 24
  Hope.update(m, world(from, o), pastime, CFG)
  Hope.update(m, world(from + hours, o), pastime, CFG)
  return m
end

describe("hope: what he sees wears it down", function()
  it("zombies in sight, by the game hour, however many", function()
    near(after(1, { zombies = SEEN }).hope, 50 - CFG.hopeZombiesPerHour)
    near(after(0.5, { zombies = SEEN }).hope, 50 - CFG.hopeZombiesPerHour / 2)
    near(after(1, { zombies = { SEEN[1], { id = "b", seen = true } } }).hope, 50 - CFG.hopeZombiesPerHour)
  end)

  it("dead bodies in sight, less", function()
    near(after(1, { bodies = SEEN }).hope, 50 - CFG.hopeBodiesPerHour)
    truthy(CFG.hopeBodiesPerHour < CFG.hopeZombiesPerHour)
  end)

  it("both at once add up", function()
    near(after(1, { zombies = SEEN, bodies = SEEN }).hope, 50 - CFG.hopeZombiesPerHour - CFG.hopeBodiesPerHour)
  end)

  it("not those he does not see, nor when he is asleep", function()
    near(after(1, { zombies = UNSEEN, bodies = UNSEEN }).hope, 50)
    near(after(1, { zombies = SEEN, bodies = SEEN, asleep = true }).hope, 50)
  end)

  it("so much a day at most, and again the next day", function()
    local m = after(23, { zombies = SEEN, bodies = SEEN })
    near(m.hope, 50 - CFG.hopeSeenPerDay)
    Hope.update(m, world(47.5, { zombies = SEEN }), false, CFG)
    near(m.hope, 50 - CFG.hopeSeenPerDay, "later that day")
    Hope.update(m, world(48, {}), false, CFG)
    Hope.update(m, world(49, { zombies = SEEN }), false, CFG)
    near(m.hope, 50 - CFG.hopeSeenPerDay - CFG.hopeZombiesPerHour)
  end)

  it("never below 0", function()
    near(after(1, { zombies = SEEN }, false, Mood.new({ hope = 0.5 })).hope, 0)
  end)

  it("no world hours: nothing; hours that go back: nothing", function()
    local m = Mood.new({ hope = 50 })
    Hope.update(m, world(nil, { zombies = SEEN }), false, CFG)
    Hope.update(m, world(30, { zombies = SEEN }), false, CFG)
    Hope.update(m, world(28, { zombies = SEEN }), false, CFG)
    near(m.hope, 50)
  end)
end)

describe("hope: what he likes to do brings it back", function()
  it("by the game hour, so much a day, never above 100", function()
    near(after(1, {}, true).hope, 50 + CFG.hopePastimePerHour)
    near(after(1, {}, false).hope, 50)
    near(after(23, {}, true).hope, 50 + CFG.hopePastimePerDay)
    near(after(1, {}, true, Mood.new({ hope = 99.5 })).hope, 100)
  end)
end)

describe("hope: what the mind makes of a talk", function()
  local function rate(m, by, now, hours) return Hope.rate(m, by, now or 0, hours or 24, CFG) end

  it("up or down, one at a time within its bounds", function()
    local m = Mood.new({ hope = 50 })
    eq(rate(m, 3), 3)
    near(m.hope, 53)
    eq(rate(Mood.new(), 80), CFG.hopeRatingMax)
    eq(rate(Mood.new(), -80), CFG.hopeRatingMin)
  end)

  it("a whole talk counts within the same bounds, however many lines it has", function()
    local m = Mood.new({ hope = 50 })
    for i = 0, 4 do rate(m, 4, i * 1000) end
    near(m.hope, 50 + CFG.hopeRatingMax, "up")
    eq(rate(m, -5, 6000), -5, "it can still turn")
    local sad = Mood.new({ hope = 50 })
    for i = 0, 4 do rate(sad, -3, i * 1000) end
    near(sad.hope, 50 + CFG.hopeRatingMin, "down")
  end)

  it("another talk once it has been quiet long enough", function()
    local m = Mood.new({ hope = 50 })
    rate(m, 10, 0)
    eq(rate(m, 10, CFG.hopeTalkMs - 1), 0, "still the same")
    eq(rate(m, 10, 2 * CFG.hopeTalkMs - 1), 10, "a new one")
    local late = Mood.new({ hope = 50 })
    rate(late, 10, 5 * CFG.hopeTalkMs)
    eq(rate(late, 10, 5 * CFG.hopeTalkMs + 1), 0, "the same, long into the game")
  end)

  it("so much a day at most, each way, and again the next day", function()
    local m, sad = Mood.new({ hope = 50 }), Mood.new({ hope = 50 })
    for i = 1, 9 do
      rate(m, 10, i * CFG.hopeTalkMs)
      rate(sad, -5, i * CFG.hopeTalkMs)
    end
    near(m.hope, 50 + CFG.hopeRatingsPerDay)
    near(sad.hope, 50 - CFG.hopeRatingsPerDay)
    eq(rate(m, 4, 10 * CFG.hopeTalkMs, 48), 4)
    eq(rate(sad, -4, 10 * CFG.hopeTalkMs, 48), -4)
  end)

  it("small ones add up to the day's most too", function()
    local m = Mood.new({ hope = 50 })
    for i = 1, CFG.hopeRatingsPerDay + 5 do rate(m, 1, i * CFG.hopeTalkMs) end
    near(m.hope, 50 + CFG.hopeRatingsPerDay)
  end)

  it("no world hours: the day goes on", function()
    local m = Mood.new({ hope = 50 })
    rate(m, 10, 0, 48)
    Hope.rate(m, 10, CFG.hopeTalkMs, nil, CFG)
    eq(Hope.rate(m, 10, 2 * CFG.hopeTalkMs, nil, CFG), 0)
    eq(Hope.rate(Mood.new(), 2, 0, nil, CFG), 2, "nor any day yet")
  end)
end)

describe("hope: saved with his mood", function()
  it("with what the day has left, so that loading does not start it over", function()
    local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end })
    local w = { now = 0, hours = 30 }
    c:rateHope(10, w)
    c:rateHope(10, { now = CFG.hopeTalkMs, hours = 30 })
    local again = Child.new({ template = Templates.cautious_smart, random = function() return 0 end, mood = c:moodState() })
    eq(again:mood().hope, 70)
    eq(again:rateHope(10, w), 0)
  end)

  it("a save from before: his hope, a whole day ahead", function()
    local c = Child.new({ random = function() return 0 end, mood = { alert = 0, hope = 50, hardshipMs = 0 } })
    eq(c:rateHope(10, { now = 0, hours = 30 }), 10)
  end)

  it("set by hand (the debug panel): within 0..100, with the day's bounds fresh", function()
    local m = Mood.new({ hope = 50 })
    Hope.rate(m, 10, 0, 24, CFG)
    Hope.set(m, 120)
    eq(m.hope, 100)
    Hope.set(m, -3)
    eq(m.hope, 0)
    eq(Hope.rate(m, 10, 1, 24, CFG), 10, "the talk too")
  end)
end)

-- The child ---------------------------------------------------------------------

local HOME = { name = "home", x = 5, y = 5, z = 0, bounds = { x1 = 0, y1 = 0, x2 = 20, y2 = 20 } }

local function tv(o)
  return { x = 12, y = o.y or 8, z = o.z or 0, spotX = 12, spotY = 10, room = "livingroom", on = o.on ~= false, powered = true, tape = o.tape or false,
           channel = o.channel, channels = { { name = "PawsTV", channel = 205, showing = true }, { name = "TURBO", channel = 204, showing = false },
                                             { name = CFG.newsChannels[1], channel = 200, showing = true } } }
end

local function house(hours, tvs)
  return { now = 0, hours = hours, hour = 12, player = { x = 100, y = 100, z = 0 },
           child = { x = 12.5, y = 10.5, z = 0, panic = 0, room = "livingroom", path = {} }, zombies = {},
           places = Places.withHome(Places.empty(), HOME), home = { rooms = {}, windows = {}, seats = {}, beds = {}, tvs = tvs or {} } }
end

-- What an hour at home of that does to his hope.
local function anHourOf(activity, tvs, change)
  local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end,
                        config = { cryChance = { low = 0, mid = 0, high = 0 }, homeActivities = { { name = activity, weight = 1 } }, tiredPerHour = 0 } })
  c:order({ kind = "stay", x = 5, y = 5, z = 0 })
  local w = house(30, tvs)
  c:decide(w)
  w.now = CFG.gotoGiveUpMs -- he is there already
  c:decide(w)
  eq(c.homeActivity, activity, "doing it")
  w.hours = 31
  if change then change(w, c) end
  c:decide(w)
  return c:mood().hope - 50
end

describe("cautious_smart: what lifts his spirits at home", function()
  it("reading, and a show on TV or a tape; not just sitting", function()
    near(anHourOf("read"), CFG.hopePastimePerHour, "read")
    near(anHourOf("tv", { tv({ channel = 205 }) }), CFG.hopePastimePerHour, "a show")
    near(anHourOf("tv", { tv({ tape = true }) }), CFG.hopePastimePerHour, "a tape")
    near(anHourOf("sit"), 0, "sit")
  end)

  it("not the news, a channel with nothing on, or a TV that is off", function()
    for _, name in ipairs(CFG.newsChannels) do
      local set = tv({ channel = 200 })
      set.channels[3].name = name
      near(anHourOf("tv", { set }), 0, name)
    end
    near(anHourOf("tv", { tv({ channel = 204 }) }), 0, "nothing on")
    near(anHourOf("tv", { tv({ channel = 999 }) }), 0, "no such channel")
    near(anHourOf("tv", { tv({ channel = 205 }) }, function(w) w.home.tvs[1].on = false end), 0, "off")
  end)

  it("the TV that counts is the nearest that is on, on his floor", function()
    local show, news = { channel = 205 }, { channel = 200, y = 20 }
    near(anHourOf("tv", { tv(show) }, function(w) w.home.tvs = { tv(news), tv(show) } end), CFG.hopePastimePerHour, "the show is nearer")
    near(anHourOf("tv", { tv(show) }, function(w) w.home.tvs = { tv(show), tv(news) } end), CFG.hopePastimePerHour, "in any order")
    near(anHourOf("tv", { tv(show) }, function(w) w.home.tvs = { tv({ channel = 205, z = 1 }) } end), 0, "upstairs")
    near(anHourOf("tv", { tv(show) }, function(w) w.home.tvs = { tv(show), tv({ channel = 200 }) } end), CFG.hopePastimePerHour, "as near: the first")
  end)

  it("on his way to it, not yet", function()
    local c = Child.new({ template = Templates.cautious_smart, random = function() return 0 end })
    falsy(c.behavior:pastime({ homeActivity = "read" }, {}, { posture = "stand" }))
    truthy(c.behavior:pastime({ homeActivity = "read" }, {}, { posture = "sit" }))
  end)

  it("what he sees counts too, asleep it does not", function()
    near(anHourOf("sit", nil, function(w) w.bodies = SEEN end), -CFG.hopeBodiesPerHour)
    near(anHourOf("sit", nil, function(w) w.bodies = SEEN; w.child.asleep = true end), 0)
  end)

  it("the basic child: nothing he sees or does changes it", function()
    local c = Child.new({ random = function() return 0 end })
    local w = house(30)
    w.bodies = SEEN
    c:decide(w)
    w.hours = 31
    c:decide(w)
    eq(c:mood().hope, 50)
    falsy(c.behavior:pastime(c, w, { posture = "sit" }), "he has no pastimes")
  end)
end)

describe("his spirits: low, mid, high", function()
  local function child(hope, o)
    o = o or {}
    return Child.new({ template = o.template or Templates.cautious_smart, config = o.config, mood = { hope = hope },
                       random = function() return o.roll or 0 end })
  end

  it("low below lowHope, high from highHope on, mid between; a new child is mid", function()
    eq({ child(0):spirits(), child(CFG.lowHope - 0.1):spirits() }, { "low", "low" })
    eq({ child(CFG.lowHope):spirits(), child(CFG.highHope - 0.1):spirits() }, { "mid", "mid" })
    eq({ child(CFG.highHope):spirits(), child(100):spirits() }, { "high", "high" })
    eq(child(nil):spirits(), "mid")
  end)

  local function doing(hope, activities, rules)
    local c = child(hope, { roll = 0.5, config = { homeActivities = activities } })
    c:order({ kind = "stay", x = 5, y = 5, z = 0 })
    local w = house(30)
    w.houseRules = rules
    c:decide(w)
    return c.homeActivity
  end
  local TWO = { { name = "read", weight = 0.6 }, { name = "sit", weight = 0.4 } }

  it("low, at home he sits around, and does not take up a book by himself", function()
    eq(doing(50, TWO), "read")
    eq(doing(10, TWO), "sit")
    eq(doing(10, { TWO[1] }), "idle", "not even with nothing else to do")
  end)

  it("high, he is up and about: he roams, and comes to see the player", function()
    for _, name in ipairs({ "roam", "see_player" }) do
      local c, d = child(50), child(CFG.highHope)
      eq(c.behavior:oddsOf(c, name), 1, name .. ", mid")
      truthy(d.behavior:oddsOf(d, name) > 1, name .. ", high")
    end
    local activities = { { name = "see_player", weight = 0.45 }, { name = "sit", weight = 0.55 } }
    local function near(hope)
      local c = child(hope, { roll = 0.5, config = { homeActivities = activities } })
      c:order({ kind = "stay", x = 5, y = 5, z = 0 })
      local w = house(30)
      w.player = { x = 10, y = 10, z = 0 }
      c:decide(w)
      return c.homeActivity
    end
    eq({ near(50), near(CFG.highHope) }, { "sit", "see_player" })
  end)

  it("a house rule that says to read more gets him to it", function()
    eq(doing(10, TWO, (HouseRules.with(HouseRules.normalize(nil), { kind = "prefer", text = "read more", activity = "read" }))), "read")
  end)

  it("told to, he does it", function()
    local c = child(10)
    c:order({ kind = "stay", x = 5, y = 5, z = 0 })
    c:wishFor({ name = "read" })
    c:decide(house(30))
    eq(c.homeActivity, "read")
  end)

  it("out of the house he wanders less, and sits more", function()
    local weights = { { name = "wander", weight = 0.5 }, { name = "sit", weight = 0.5 } }
    local function pick(hope, roll)
      local c = child(hope, { roll = roll, config = { activityWeights = weights } })
      return c.behavior:pickActivity(c)
    end
    eq({ pick(50, 0.4), pick(50, 0.6) }, { "wander", "sit" })
    local odds = CFG.hopeOdds.low
    local line = odds.wander / (odds.wander + odds.sit) -- even weights: wander below it, sit above
    eq({ pick(10, line - 0.001), pick(10, line + 0.001) }, { "wander", "sit" })
  end)

  it("low, less small talk, and high, more of it; what matters he says as ever", function()
    local AXE = { name = "Axe", gun = false, damage = CFG.weaponMinDamage }
    local function says(hope, change, type, over, panic)
      local rule = CFG.reactions[type]
      local c = child(hope, { template = Templates.basic, roll = rule.chance[panic and "uneasy" or "calm"] + (over or -0.01) })
      local s = Senses.new()
      local w = { now = 1000000, zombies = {}, player = { x = 1, y = 0, z = 0, seen = true, wearing = {} }, child = { x = 0, y = 0, z = 0, panic = panic or 0 } }
      Senses.check(s, w, c)
      change(w)
      Senses.check(s, w, c)
      w.now = w.now + rule.quietMs
      return Senses.check(s, w, c)
    end
    local function armed(w) w.player.weapon = AXE end
    local function bloody(w) w.player.blood = CFG.bloodLots end
    truthy(says(50, armed, "player_armed"), "small talk")
    falsy(says(50, armed, "player_armed", 0.01), "no more than that, mid")
    truthy(says(CFG.highHope, armed, "player_armed", 0.01), "more, high")
    falsy(says(CFG.highHope, armed, "player_armed", 0.01, CFG.toneUneasy), "but not when he is uneasy")
    falsy(says(10, armed, "player_armed", nil, CFG.toneUneasy), "low, less then too")
    falsy(says(10, armed, "player_armed"), "small talk, low")
    truthy(says(10, bloody, "player_bloody"), "what matters, low")
  end)
end)
