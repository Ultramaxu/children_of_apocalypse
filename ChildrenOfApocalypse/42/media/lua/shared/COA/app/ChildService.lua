-- COA/app/ChildService.lua
-- Application service: connects the child's domain logic (COA/domain/Child)
-- to its ports. Pure Lua like the domain; the game fills the ports with
-- Project Zomboid adapters (COA_Child.lua), the tests with fakes.
--
-- Ports:
--   world: snapshot()                          -> WorldPort snapshot (see Child.lua)
--          homeLayout(home) -> layout | nil    (optional) his home's rooms, windows,
--                                              seats, beds and TVs (Child.lua)
--   body:  exists(), spawnNearPlayer(sex) -> bool, adoptLoaded(sex) -> bool, despawn(),
--          waiting() -> bool (kept, out of the world: the player is far), gone() -> bool
--          (no body of his left anywhere), bringNearPlayer() -> bool (then adoptLoaded),
--          release() (he died: let go of the body), apply(intent), say(text)
--   store: loadOrders() -> orders | nil, saveOrders(orders),
--          loadMood() -> mood | nil, saveMood(mood | nil),
--          loadSex() -> sex | nil, saveSex("boy" | "girl")  (COA/domain/ChildBody)
--          loadPlaces() -> places | nil, savePlaces(places)  (COA/domain/Places)
--          loadHouseRules() -> rules | nil, saveHouseRules(rules)  (COA/domain/HouseRules)
--   events: emit(type, data)  (optional) what happens to him, for the mind:
--           child_spawned { child_sex }, child_despawned, child_died, orders_changed,
--           entered_avoid_area { name }, and the wakeups (COA/domain/Wakeups:
--           zombies_many, player_hurt, child_hurt, player_bitten, player_back, woken; sent only
--           while a mind is online), broke_rule { id, rule, activity, caught }
--           (seen breaking a house rule; with no mind online he says a line),
--           what he notices, when his alert lets him remark on it, each with
--           the tone (COA/domain/Senses), and minor if it is small talk:
--           treated_player { outcome, where? }, was_treated { where },
--           player_wounded { where }, player_bloody { amount }, player_drunk { level },
--           own_needs { need }, feeling_sick { how, ate? }, weather { what }, musing { about }, woke_up { hours, on },
--           player_armed { weapon, kind }, player_outfit { put_on?, took_off? }
--           (with no mind online he says a line), belongings { given?, taken?, put_on?, took_off? }
--           (what the player gave him, took, put on him or took off him),
--           heard_broadcast { source, channel, lines } (a TV or a radio),
--           free_time {} (at home, with nothing to do: his mind may choose),
--           search_over { what, outcome, looked, items?, container?, room? }
--           (he looked for something; with no mind online he says how it went),
--           got_supplies { what, outcome, room?, container?, items? } (at home, he saw to his water or food: asked to, or
--           of his own accord, then small talk),
--           saw_mom { seen = "turned" | "dead", how?, by_player? } (with no mind online he says
--           a line),
--           encounter_over { seconds, zombies, kills?, times?, habit? } (safe
--           again after zombies, and what the player did of it, COA/domain/Clearing;
--           with no mind online he may remark on it himself)
--   mind:  online() -> bool  (optional) is a mind there to react? If not, he
--          reacts with a line of his own
--   house: spots() -> { spot, ... } | nil, lookIn(id) -> { item, ... },
--          take(id, { item.food, ... })  (optional)
--          the containers of the building he is in (nil: he is in none), and
--          what is in one he opens (Child.lua: house, looked)
--   mom:   now() -> his mom, for the snapshot | nil, witnessed("turned" | "dead"), forget(),
--          newChild()  (optional; COA/app/MomService)
--   log:   function(message)

require "COA/domain/Child"
require "COA/domain/Asleep"
require "COA/domain/Lines"
require "COA/domain/Places"
require "COA/domain/Wakeups"
require "COA/domain/HouseRules"
require "COA/domain/ChildBody"
require "COA/domain/Senses"
require "COA/domain/Sight"
require "COA/domain/FirstAid"
local Asleep = COA.Domain.Asleep
local Child = COA.Domain.Child -- by global: PZ's require may not return the module
local Lines = COA.Domain.Lines
local ChildBody = COA.Domain.ChildBody
local Places = COA.Domain.Places
local Wakeups = COA.Domain.Wakeups
local HouseRules = COA.Domain.HouseRules
local Senses = COA.Domain.Senses
local Sight = COA.Domain.Sight
local FirstAid = COA.Domain.FirstAid

COA.App = COA.App or {}

local ChildService = {}
ChildService.__index = ChildService

local function sameOrders(a, b)
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

-- opts: { template = a COA/domain/Templates entry for every child it makes,
--         random = function() -> [0, 1) }
function ChildService.new(ports, opts)
  opts = opts or {}
  local s = setmetatable({}, ChildService)
  s.world, s.body, s.store = ports.world, ports.body, ports.store
  s.log = ports.log or function() end
  s.events = ports.events or { emit = function() end }
  s.house = ports.house or { spots = function() return nil end }
  s.mind = ports.mind or { online = function() return false end }
  s.mom = ports.mom or { now = function() end, witnessed = function() end, forget = function() end, newChild = function() end }
  s.template, s.random = opts.template, opts.random
  s.child = s:newChild()
  s.placesData = nil  -- loaded on first use: at file load, the save's data may not be there yet
  s.rulesData = nil   -- the house rules, loaded on first use (like places)
  s:startAfresh()
  return s
end

-- What is kept about one child, and not saved: the next one has none of it.
function ChildService:startAfresh()
  self.insideAreas = nil  -- the areas to avoid he is in (names, lower case); nil: not looked yet
  self.wakeups = Wakeups.new()
  self.senses = Senses.new()
  self.lastSnap = nil     -- the latest world snapshot
  self.looked = nil       -- what he saw in the container he opened last tick
  self.secretList = {}    -- rules he broke unseen (this game session), for the mind
end

-- His places (COA/domain/Places): home and areas to avoid. They belong to the
-- save, not to one child: a new child keeps them.
function ChildService:places()
  if not self.placesData then
    self.placesData = Places.normalize(self.store.loadPlaces and self.store:loadPlaces() or nil)
  end
  return self.placesData
end

function ChildService:changePlaces(p)
  self.placesData = p
  if self.store.savePlaces then self.store:savePlaces(p) end
end

function ChildService:setHome(home)
  self:changePlaces(Places.withHome(self:places(), home))
  self.log("home: " .. tostring(home.name))
end

function ChildService:avoid(area)
  self:changePlaces(Places.withAvoid(self:places(), area))
  self.log("avoid: " .. tostring(area.name))
end

-- Returns whether there was such an area.
function ChildService:unavoid(name)
  local p, removed = Places.withoutAvoid(self:places(), name)
  if removed then self:changePlaces(p) end
  return removed
end

-- House rules (COA/domain/HouseRules): what the player told him about home.
-- They belong to the save, not to one child.
function ChildService:houseRules()
  if not self.rulesData then
    self.rulesData = HouseRules.normalize(self.store.loadHouseRules and self.store:loadHouseRules() or nil)
  end
  return self.rulesData
end

function ChildService:changeHouseRules(r)
  self.rulesData = r
  if self.store.saveHouseRules then self.store:saveHouseRules(r) end
end

-- Returns the rule as kept, or nil and why not.
function ChildService:addHouseRule(rule)
  local r, kept, err = HouseRules.with(self:houseRules(), rule)
  if err then
    self.log("house rule refused: " .. err)
    return nil, err
  end
  self:changeHouseRules(r)
  self.log("house rule " .. kept.id .. ": " .. kept.text)
  return kept, nil
end

function ChildService:dropHouseRule(id)
  local r, dropped = HouseRules.without(self:houseRules(), id)
  if dropped then self:changeHouseRules(r) end
  return dropped
end

ChildService.MAX_SECRETS = 5

-- The rules he broke unseen lately: { rule, activity, hour }, oldest first.
function ChildService:secrets()
  return self.secretList
end

-- Eat or drink now ("eat" | "drink"): the mind told him to, or the player,
-- who may say which (the item's id).
function ChildService:eatNow(kind, id)
  if self.body:exists() then self.child:eatNow(kind, id) end
end

-- Bandage a wound of the player's (Child:treatPlayer): the mind chose to, or
-- the player asked.
function ChildService:treatPlayer(opts)
  if self.body:exists() then self.child:treatPlayer(opts) end
end

-- Look for something in the building he is in (Child:lookFor).
function ChildService:lookFor(o)
  if self.body:exists() then self.child:lookFor(o) end
end

-- What he is looking for, for the mind (Child:searchState), or nil.
function ChildService:searchState() return self.child:searchState() end

-- Do something at home, now: o = { activity, room?, channel?, volume? } (Child:wishFor).
-- Returns true, or nil and why not.
function ChildService:doAtHome(o)
  if not self.body:exists() then return nil, "there is no child" end
  if not HouseRules.CHOICES[o.activity] then return nil, "unknown activity: " .. tostring(o.activity) end
  if not self:homeChoices() then return nil, "he is not in his home" end
  local talk = self.child.talk -- it came up in this one (Child:wishFor): these orders do not end it
  if self.child:orders().kind ~= "stay" then self:order({ kind = "stay" }) end
  self.child.talk = talk
  self.child:wishFor({ name = o.activity, room = o.room, channel = o.channel, volume = o.volume })
  return true
end

-- What there is to do for him at home, for the mind (Child:homeChoices), or nil.
function ChildService:homeChoices()
  return self.lastSnap and self.child:homeChoices(self.lastSnap) or nil
end

-- What he heard lately on a TV or a radio, for the mind (Senses.heard), or nil.
function ChildService:heard()
  return self.lastSnap and Senses.heard(self.senses, self.lastSnap.now, self.child.cfg) or nil
end

-- The player said something to him.
function ChildService:playerTalked()
  if not self.lastSnap then return end
  Senses.talked(self.senses, self.lastSnap.now)
  self.child:talkedTo(self.lastSnap.now)
end

-- Wounds and bandages, for the mind (FirstAid.forMind); nil before his first tick.
function ChildService:firstAid()
  local snap = self.lastSnap
  if not snap then return nil end
  local sees = Sight.seesPlayer(snap, self.child.cfg)
  return FirstAid.forMind(snap.child.wounds or {}, sees and (snap.player.wounds or {}) or nil, snap.firstAid)
end

-- The player clearing zombies out, for the mind (Child:playerClearing), or nil.
function ChildService:playerClearing()
  return self.lastSnap and self.child:playerClearing(self.lastSnap.now) or nil
end

-- The player changed what he has on him: what = "given" | "taken" | "put_on" |
-- "took_off", item = { id, name }. Told once they are done (checkSenses).
function ChildService:belongingsChanged(what, item)
  Senses.belongingsChanged(self.senses, what, item)
end

-- How the player looked when he last saw them, for the mind, or nil (Senses.playerLook).
function ChildService:playerLook()
  return Senses.playerLook(self.senses)
end

-- How many dead bodies he sees now, for the mind (0 before he has looked).
function ChildService:bodiesInSight()
  local n = 0
  for _, b in ipairs(self.lastSnap and self.lastSnap.bodies or {}) do
    if b.seen then n = n + 1 end
  end
  return n
end

-- Has he noticed something that, as alert as he is, he remarks on? Tell the
-- mind, or, with none online, say a line, if he has one for it.
function ChildService:checkSenses(snap)
  local remark = Senses.check(self.senses, snap, self.child)
  if not remark then return end
  if self.mind.online() then
    remark.data.minor = remark.minor
    self.events:emit(remark.type, remark.data)
  elseif remark.line then
    self:sayLine(remark.line, remark.data)
  else
    return
  end
  Senses.spoke(self.senses, snap.now, remark.minor)
end

-- His obedience (0..1), or nil (Child:obedience).
function ChildService:obedience()
  return self.child:obedience()
end

-- What he is doing at home (home life), or nil.
function ChildService:homeActivity()
  return self.child.homeActivity
end

-- His news (Child:takeNews): caught breaking a rule, or a secret kept.
function ChildService:passNews(snap)
  for _, n in ipairs(self.child:takeNews()) do
    if n.type == "broke_rule" then
      if self.mind.online() then
        self.events:emit("broke_rule", n.data)
      else
        self:sayLine("caught")
      end
    elseif n.type == "met_mom" then
      self.mom:witnessed("turned")
    elseif n.type == "saw_mom" then
      if n.data.seen == "dead" then self.mom:witnessed("dead") end
      if self.mind.online() then
        self.events:emit("saw_mom", n.data)
      else
        self:sayLine("sawMom_" .. n.data.seen)
      end
      Senses.spoke(self.senses, snap.now)
    elseif n.type == "treated_player" then
      Senses.treated(self.senses, n.data) -- he tells it next tick
    elseif n.type == "woke_up" then
      Senses.wokeUp(self.senses, n.data)
    elseif n.type == "encounter_over" then
      if self.mind.online() then
        self.events:emit("encounter_over", { seconds = n.data.seconds, zombies = n.data.zombies,
                                             kills = n.data.kills, times = n.data.times, habit = n.data.habit })
      elseif n.data.remark then
        self:sayLine(n.data.habit and "fightOver_" .. n.data.habit or "fightOver")
      end
    elseif n.type == "search_over" then
      if self.mind.online() then
        self.events:emit("search_over", n.data)
      else
        self:sayLine("searchOver_" .. n.data.outcome, { item = n.data.items and n.data.items[1], container = n.data.container })
      end
    elseif n.type == "got_supplies" then
      local asked = n.data.asked
      n.data.asked = nil
      if asked then
        self.events:emit("got_supplies", n.data) -- only a mind asks it of him
      elseif n.data.outcome == "got" then
        Senses.gotSupplies(self.senses, n.data)
      end
    elseif n.type == "free_time" or n.type == "crying" then
      if self.mind.online() then -- (with none, he only sobs)
        self.events:emit(n.type, { minor = true })
        Senses.spoke(self.senses, snap.now, true)
      end
    elseif n.type == "rule_secret" then
      table.insert(self.secretList, { rule = n.data.rule, activity = n.data.activity, hour = snap.hour })
      while #self.secretList > ChildService.MAX_SECRETS do table.remove(self.secretList, 1) end
    end
  end
end

-- Has he just come into an area to avoid? Tell the mind, or say it himself.
function ChildService:checkAreas(snap)
  local x, y = snap.child.x, snap.child.y
  if self.insideAreas == nil then -- where he is at load is not news
    local _, inside = Places.crossings({}, self:places(), x, y)
    self.insideAreas = inside
    return
  end
  local entered
  entered, self.insideAreas = Places.crossings(self.insideAreas, self:places(), x, y)
  for _, a in ipairs(entered) do
    self.events:emit("entered_avoid_area", { name = a.name })
    if not self.mind.online() then self:sayLine("avoidArea", { place = a.name }) end
  end
end

-- Anything worth a thought? Tell the mind, or, with none online, say a line.
-- Asleep, it wakes him.
function ChildService:checkWakeups(snap)
  for _, e in ipairs(Wakeups.check(self.wakeups, snap, self.child.cfg)) do
    if self.mind.online() then
      self.events:emit(e.type, e.data)
    else
      self:sayLine(Wakeups.LINES[e.type])
    end
    Senses.spoke(self.senses, snap.now)
    if snap.child.asleep then self.child:wake(snap.now) end
  end
  snap.child.asleep = self.child:asleep(snap.now)
end

-- Another personality for the child, keeping his orders (a stay point too)
-- and his mood.
function ChildService:setTemplate(template)
  self.template = template
  self.child = self:newChild(self.child:orders(), self.child:moodState())
  self.log("template: " .. tostring(template.name))
end

function ChildService:newChild(orders, mood)
  return Child.new({ template = self.template, random = self.random, orders = orders, mood = mood })
end

-- His mood, to show (see COA/domain/Mood).
function ChildService:mood()
  return self.child:mood()
end

-- What the mind makes of a talk, or of what is on TV, for his hope (Child:rateHope).
function ChildService:rateHope(by)
  if not self.body:exists() or not self.lastSnap then return end
  local counted = self.child:rateHope(by, self.lastSnap)
  self.log(string.format("hope: %.1f of %.1f counted, now %.1f", counted, by, self:mood().hope))
end

-- The player comforts him: how = "hug" | "pat" | "tears" (Child:comfort). The mind hears of
-- it, or, with none online, he says a line; not for each of several in a row.
function ChildService:comfort(how)
  local snap, child = self.lastSnap, self.child
  if not self.body:exists() or not snap then return end
  local cried = self:crying()
  local counted = child:comfort(how, snap)
  local calmed = cried and not self:crying()
  self.log(string.format("comforted (%s): hope +%.1f%s", how, counted, calmed and ", stopped crying" or ""))
  Senses.talked(self.senses, snap.now)
  if self.comfortedAt and snap.now - self.comfortedAt < child.cfg.comfortLineMs and not calmed then return end
  self.comfortedAt = snap.now
  if self.mind.online() then
    self.events:emit("comforted", { how = how, crying = cried or nil, calmed = calmed or nil })
  else
    self:sayLine("comforted_" .. how)
  end
end

function ChildService:crying() return self.child.crying ~= nil end

-- Cry, now (the debug panel; Child:cry).
function ChildService:cry()
  if self.body:exists() then self.child:cry() end
end

-- His hope, by hand (the debug panel).
function ChildService:setHope(hope)
  if self.body:exists() then self.child:setHope(hope) end
end

-- How his hope shows: "low", "mid" or "high" (Child:spirits).
function ChildService:spirits() return self.child:spirits() end

-- How tired he is, 0..100, or nil (Child:tiredness), whether he is asleep, and on what:
-- "bed" | "seat" | "ground", or nil.
function ChildService:tiredness() return self.child:tiredness() end
function ChildService:asleep() return self.child.sleeping ~= nil end
-- How sick he feels: { how, ate } (COA/domain/Sickness), or nil.
function ChildService:sickness() return self.child.sickness end
function ChildService:asleepOn() return self.child.sleeping end

function ChildService:saveOrders()
  local o = self.child:orders()
  self.store:saveOrders(o)
  self.savedOrders = o
  self.events:emit("orders_changed", o)
end

function ChildService:forget()
  self.child = self:newChild()
  self.store:saveOrders({ kind = "none" })
  self.store:saveMood(nil)
  self.savedOrders = nil
  self.mom:forget()
  self:startAfresh()
end

-- sex: "boy" | "girl", a son or a daughter (else the default).
function ChildService:spawn(sex)
  if self.body:exists() or self.body:waiting() then self.log("already here, or waiting"); return end
  sex = ChildBody.sexOr(sex)
  if not self.body:spawnNearPlayer(sex) then return end
  self.store:saveSex(sex)
  self.mom:forget() -- the last child's, if one was lost
  self.mom:newChild()
  self.events:emit("child_spawned", { child_sex = sex })
  self.child = self:newChild()
  self:order({ kind = "follow" })
end

-- A body came back from the save: give it its saved orders.
function ChildService:adoptLoaded()
  if not self.body:adoptLoaded(ChildBody.sexOr(self.store:loadSex())) then return false end
  self.child = self:newChild(self.store:loadOrders(), self.store:loadMood())
  self.savedOrders = self.child:orders()
  self.log("back from the save, orders " .. tostring(self.savedOrders.kind))
  return true
end

-- Next to the player, from wherever he is, and he follows. Returns "here"; "new":
-- his body was lost, this is a new one for the same child (nothing of what he
-- carried); "none": there is no child; "failed".
function ChildService:bring()
  if self.body:bringNearPlayer() and self:adoptLoaded() then
    self:order({ kind = "follow" })
    return "here"
  end
  local orders = self.store:loadOrders() -- none once he died or was sent away (forget)
  if not orders or orders.kind == "none" then return "none" end
  if not self.body:gone() or not self.body:spawnNearPlayer(ChildBody.sexOr(self.store:loadSex())) then return "failed" end
  self.child = self:newChild(orders, self.store:loadMood())
  self:order({ kind = "follow" })
  return "new"
end

function ChildService:despawn()
  if not self.body:exists() then return end
  self.body:despawn()
  self.events:emit("child_despawned", {})
  self:forget()
end

function ChildService:order(o)
  if not self.body:exists() then return end
  self.child:order(o)
  self:saveOrders()
  self.log("orders: " .. tostring(o.kind))
end

function ChildService:say(text)
  if not self.body:exists() then return end
  self.body:say(text)
  if self.lastSnap then self.child:talkGoesOn(self.lastSnap.now) end
end

-- A line for a moment (COA/domain/Lines), from his template's dictionary;
-- vars fill its {placeholders}.
function ChildService:sayLine(key, vars)
  if not self.body:exists() then return end
  local line = Lines.pick(self.child, key)
  if not line then return end
  line = line:gsub("{(%w+)}", function(k)
    if vars and vars[k] ~= nil then return tostring(vars[k]) end
    return "{" .. k .. "}" -- nil would do in Lua 5.1; the game's Lua then drops the braces
  end)
  self.body:say(line)
end

function ChildService:orders()
  return self.child:orders()
end

function ChildService:tick()
  if not self.body:exists() then return end
  local snap = self.world:snapshot()
  if snap.child.dead then
    -- The game takes it from here: a corpse, and if infected, a zombie.
    self.log("he died")
    self.events:emit("child_died", {})
    self.body:release()
    self:forget()
    return
  end
  snap.places = self:places()
  snap.houseRules = self:houseRules()
  snap.mom = self.mom:now()
  local home = snap.places.home
  snap.home = home and self.world.homeLayout and self.world:homeLayout(home) or nil
  if self.child:wantsHouse() then
    local spots = self.house:spots()
    snap.house = spots and { spots = spots } or nil
  end
  snap.child.tired = self.child:tiredness()
  snap.child.sickness = self.child:feeling(snap)
  snap.child.spirits = self.child:spirits()
  snap.child.getting, snap.child.lookedFor = self.child:getting(), self.child.lookedFor
  snap.looked, self.looked = self.looked, nil
  self.lastSnap = snap
  self:checkAreas(snap)
  snap.child.asleep = self.child:asleep(snap.now)
  self:checkWakeups(snap)
  if snap.child.asleep then Asleep.shut(snap) end
  self:checkSenses(snap)
  self.lastIntent = self.child:decide(snap)
  self:passNews(snap)
  self.body:apply(self.lastIntent)
  local id = self.lastIntent.look
  if id then self.looked = { id = id, items = self.house:lookIn(id) } end
  local take = self.lastIntent.take
  if take then self.house:take(take.id, take.items) end
  local now = self.child:orders()
  if not self.savedOrders or not sameOrders(now, self.savedOrders) then self:saveOrders() end
  self.store:saveMood(self.child:moodState())
end

COA.App.ChildService = ChildService
return ChildService
