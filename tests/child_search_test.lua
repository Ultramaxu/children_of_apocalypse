-- Domain spec: looking for something in the house (every child). Asked to
-- (Child:lookFor), he goes from one container to the next, the nearest first,
-- looks inside each, and tells how it went: news search_over. Danger comes
-- first; his orders wait until he is done.
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local Finding = require "COA/domain/Finding"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local CFG = Templates.basic:configFor()
local SMART = Templates.cautious_smart:configFor()

local FRIDGE = { id = "fridge", x = 5, y = 0, z = 0, spotX = 4, spotY = 0, what = "Fridge", room = "kitchen" }
local DRAWER = { id = "drawer", x = 11, y = 0, z = 0, spotX = 10, spotY = 0, what = "Drawer", room = "bedroom" }
local ATTIC = { id = "attic", x = 1, y = 0, z = 1, spotX = 0, spotY = 0, what = "Crate", room = "attic" }
local HAMMER = { name = "Hammer", type = "Hammer", category = "Tool" }
local APPLE = { name = "Apple", type = "Apple", category = "Food" }

local function world(o)
  o = o or {}
  return { now = o.now or 0, player = { x = 0.5, y = 0.5, z = 0, seen = true },
           child = { x = o.x or 0.5, y = o.y or 0.5, z = o.z or 0, walking = o.walking or false, dead = false, panic = o.panic or 0, hurt = {}, path = {} },
           house = o.house, looked = o.looked, zombies = o.zombies or {} }
end

local function asked(o, template)
  local c = Child.new({ template = template, random = function() return 0.99 end })
  c:order({ kind = "follow" })
  c:lookFor(o or { what = "a hammer", words = { "hammer" } })
  return c
end

local function house(...) return { spots = { ... } } end

local function over(c)
  local n = c:takeNews()
  eq(#n, 1, "one piece of news")
  eq(n[1].type, "search_over")
  return n[1].data
end

-- He gets to the spot, and looks: the intent when he starts to.
local function getTo(c, spot, now)
  c:decide(world({ now = now, walking = true }))
  return c:decide(world({ now = now, x = spot.spotX + 0.5, y = spot.spotY + 0.5, z = spot.z }))
end

-- ...and sees these items there.
local function sees(c, spot, items, now)
  return c:decide(world({ now = now + CFG.searchLookMs, x = spot.spotX + 0.5, y = spot.spotY + 0.5, z = spot.z,
                          looked = { id = spot.id, items = items } }))
end

describe("looking for something: the way", function()
  it("every child goes to the nearest container, on his floor first, standing", function()
    for name, template in pairs(Templates) do
      local i = asked(nil, template):decide(world({ house = house(ATTIC, DRAWER, FRIDGE) }))
      eq(i.move, { kind = "goto", x = 4, y = 0, z = 0 }, name)
      eq(i.posture, "stand", name)
    end
  end)

  it("there, he looks inside, facing it, for a while", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE) }))
    local i = getTo(c, FRIDGE, 1)
    eq({ i.look, i.face }, { "fridge", { x = 5.5, y = 0.5 } })
    i = c:decide(world({ now = CFG.searchLookMs, x = 4.5, looked = { id = "fridge", items = { HAMMER } } }))
    eq({ i.look, #c:takeNews() }, { nil, 0 }, "once, and not done yet")
  end)

  it("from within a tile and a half of its spot, on his way to it no more", function()
    local function first(x, y) return asked():decide(world({ x = x, y = y, house = house(FRIDGE) })) end
    eq({ first(4.5, 2).look, first(3, 0.5).look }, { "fridge", "fridge" })
    eq({ first(4.5, 2.1).look, first(2.9, 0.5).look, first(4.5, -1.1).look, first(6.1, 0.5).look }, {})
    local c = asked()
    c:decide(world({ house = house(FRIDGE) }))
    c:decide(world({ walking = true }))
    eq(c:decide(world({ x = 4.5, y = 2 })).look, "fridge", "and when he stops there")
  end)

  it("he faces it all the while", function()
    local c = asked()
    eq(c:decide(world({ x = 4.5, house = house(FRIDGE) })).face, { x = 5.5, y = 0.5 })
    eq(c:decide(world({ x = 4.5, now = 1 })).face, { x = 5.5, y = 0.5 })
  end)

  it("he waits for his walk to start, from when he is sent", function()
    local c = asked()
    c:decide(world({ now = 5000, house = house(FRIDGE, DRAWER) }))
    eq(c:decide(world({ now = 5001 })).move, nil, "not given up yet")
    eq(c:decide(world({ now = 5000 + CFG.gotoGiveUpMs })).move.x, 10)
  end)

  it("a room's name is taken as it is written", function()
    local odd = { id = "odd", x = 11, y = 0, z = 0, spotX = 10, spotY = 0, what = "Box", room = "room (2)" }
    eq(asked({ what = "x", words = { "x" }, room = "(2" }):decide(world({ house = house(FRIDGE, odd) })).move.x, 10)
  end)

  it("beside it already: he looks at once", function()
    eq(asked():decide(world({ x = 4.5, house = house(FRIDGE) })).look, "fridge")
  end)

  it("found: he says what, and where; then back to his orders", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    getTo(c, FRIDGE, 0)
    sees(c, FRIDGE, { APPLE, HAMMER, HAMMER }, 0)
    eq(over(c), { what = "a hammer", outcome = "found", items = { "Hammer" }, container = "Fridge", room = "kitchen", looked = 1 })
    eq(c.searching, nil)
    eq(c:orders().kind, "follow")
  end)

  it("not there: on to the next, and what he saw earlier does not count twice", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    getTo(c, FRIDGE, 0)
    eq(sees(c, FRIDGE, { APPLE }, 0).move, { kind = "goto", x = 10, y = 0, z = 0 })
    local now = CFG.searchLookMs
    getTo(c, DRAWER, now)
    sees(c, DRAWER, {}, now)
    eq(over(c), { what = "a hammer", outcome = "not_found", looked = 2 })
  end)

  it("the game has nothing to say of it (it is gone): on to the next", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE) }))
    getTo(c, FRIDGE, 0)
    c:decide(world({ now = CFG.searchLookMs, x = 4.5 }))
    eq(over(c).outcome, "not_found")
  end)

  it("only in the room he was told, if there is such a room", function()
    eq(asked({ what = "a hammer", words = { "hammer" }, room = "Bedroom" }):decide(world({ house = house(FRIDGE, DRAWER) })).move.x, 10)
    eq(asked({ what = "a hammer", words = { "hammer" }, room = "garage" }):decide(world({ house = house(FRIDGE, DRAWER) })).move.x, 4)
  end)

  it("one he can't get to, he skips: stopped short, or never set off", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    c:decide(world({ walking = true }))
    eq(c:decide(world()).move.x, 10, "stopped short")
    eq(c:decide(world({ now = CFG.gotoGiveUpMs - 1 })).move, nil)
    c:decide(world({ now = CFG.gotoGiveUpMs }))
    eq(over(c), { what = "a hammer", outcome = "not_found", looked = 0 })
  end)

  it("stuck on the way, he tries other squares, then skips it", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    local now, i = 0, nil
    c:decide(world({ now = now, walking = true }))
    for n = 1, CFG.stuckAttempts do
      now = now + CFG.stuckMs
      eq(c:decide(world({ now = now, walking = true })).move.attempt, n)
    end
    i = c:decide(world({ now = now + CFG.stuckMs, walking = true }))
    eq(i.move.x, 10)
  end)
end)

describe("looking for something: what stops it", function()
  it("not in a building: nothing to look in", function()
    local c = asked()
    c:decide(world())
    eq(over(c), { what = "a hammer", outcome = "not_inside", looked = 0 })
  end)

  it("too scared", function()
    local c = asked()
    c:decide(world({ house = house(FRIDGE), panic = CFG.panicThreshold }))
    eq(over(c).outcome, "scared")
  end)

  it("a zombie close: he runs, then goes on where he was, without the ones he did", function()
    local c = asked(nil, Templates.cautious_smart)
    c:order({ kind = "stay" })
    c:lookFor({ what = "a hammer", words = { "hammer" } })
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    getTo(c, FRIDGE, 0)
    sees(c, FRIDGE, {}, 0)
    local z = { id = "z", x = 0.5 + SMART.fleeDistance - 1, y = 0.5, z = 0, seen = true }
    eq(c:decide(world({ now = 5000, zombies = { z } })).move.kind, "flee")
    eq(c:decide(world({ now = 9000 })).move, { kind = "goto", x = 10, y = 0, z = 0 })
  end)

  it("new orders end it, quietly", function()
    local c = asked()
    c:order({ kind = "follow" })
    eq({ c.searching, #c:takeNews() }, { nil, 0 })
  end)

  it("how far he is, for the mind", function()
    local c = asked()
    eq(c:searchState(), { what = "a hammer", looked = 0 })
    c:decide(world({ house = house(FRIDGE, DRAWER) }))
    getTo(c, FRIDGE, 0)
    sees(c, FRIDGE, {}, 0)
    eq(c:searchState(), { what = "a hammer", looked = 1, left = 1 })
    c:order({ kind = "follow" })
    eq(c:searchState(), nil)
  end)
end)

describe("finding: which items are meant", function()
  local function found(item, ...) return #Finding.matching({ item }, { ... }) == 1 end

  it("a word of its name, one or many, whatever the case", function()
    truthy(found(HAMMER, "HAMMER"))
    truthy(found({ name = "Box of Nails", type = "NailsBox", category = "Material" }, "nail"))
    truthy(found({ name = "Nail", type = "x", category = "x" }, "nails"))
    truthy(found({ name = "Matches (Full)", type = "x", category = "x" }, "match"))
    falsy(found(HAMMER, "ham"), "not a part of a word")
    falsy(found(HAMMER, "saw"))
  end)

  it("all the words of a phrase", function()
    local tape = { name = "Duct Tape", type = "DuctTape", category = "Material" }
    truthy(found(tape, "duct tape"))
    falsy(found({ name = "VHS Tape", type = "VHS", category = "Media" }, "duct tape"))
  end)

  it("its English type, in a game in another language", function()
    truthy(found({ name = "Marteau", type = "ClubHammer", category = "Tool" }, "hammer"))
  end)

  it("its category", function()
    truthy(found(APPLE, "food"))
    truthy(found({ name = "Bandage", type = "Bandage", category = "FirstAid" }, "first aid"))
  end)

  it("any of the words; none for an empty one; each name once", function()
    truthy(found(APPLE, "hammer", "apple"))
    falsy(found(APPLE, "", " "))
    eq(Finding.matching({ APPLE, HAMMER, APPLE }, { "apple", "hammer" }), { "Apple", "Hammer" })
  end)
end)
