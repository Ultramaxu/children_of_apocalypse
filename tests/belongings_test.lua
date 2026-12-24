-- Domain spec: what the child has on him (COA/domain/Belongings): his clothes
-- by slot, his bag, food and drink, the rest; what the player may do with each;
-- what he can still carry; and what the mind hears of it.
local Belongings = require "COA/domain/Belongings"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local MAX = Belongings.config.maxLoad

local nextId = 0
local function item(o)
  nextId = nextId + 1
  local i = { id = nextId, name = "Nails", kind = "other", weight = 0.1, wornWeight = 0.1 }
  for k, v in pairs(o or {}) do i[k] = v end
  return i
end

local function hat(o)
  local i = item({ name = "Hat", kind = "clothes", location = "hat" })
  for k, v in pairs(o or {}) do i[k] = v end
  return i
end

local function things(items, o)
  local t = { items = items or {}, load = 1, maxLoad = MAX }
  for k, v in pairs(o or {}) do t[k] = v end
  return t
end

local BAG = { id = 900, name = "School Bag", free = 5, reduction = 0.6 }

local function names(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.item.name end
  return out
end

local function wornIn(sections, slot)
  local out = {}
  for _, r in ipairs(sections.wearing) do
    if r.slot == slot then out[#out + 1] = r.item and r.item.name or "-" end
  end
  return out
end

describe("belongings: slots", function()
  it("a body location belongs to a slot, whatever its case and namespace", function()
    eq(Belongings.slotOf("base:hat"), "head")
    eq(Belongings.slotOf("Hat"), "head")
    eq(Belongings.slotOf("base:sweater"), "top")
    eq(Belongings.slotOf("base:pants"), "legs")
    eq(Belongings.slotOf("base:shoes"), "feet")
    eq(Belongings.slotOf("base:back"), "back")
  end)

  it("one we do not know (another mod's) is still shown", function()
    eq(Belongings.slotOf("othermod:wings"), "other")
  end)

  it("wounds, bandages and make-up are not clothes", function()
    eq(Belongings.slotOf("base:zeddmg"), nil)
    eq(Belongings.slotOf("base:wound"), nil)
    eq(Belongings.slotOf("base:bandage"), nil)
    eq(Belongings.slotOf("base:makeup_lips"), nil)
  end)
end)

describe("belongings: sections", function()
  it("nothing on him: the main slots show as empty, the others do not", function()
    local s = Belongings.sections(things())
    local slots = {}
    for i, r in ipairs(s.wearing) do slots[i] = r.label; falsy(r.item) end
    eq(slots, { "Head", "Top", "Legs", "Feet", "Back" })
    eq(#s.supplies, 0)
    eq(#s.others, 0)
  end)

  it("his clothes, head to feet, by slot", function()
    local s = Belongings.sections(things({
      item({ name = "Socks", location = "socks", worn = true }),
      item({ name = "Scarf", location = "scarf", worn = true }),
      item({ name = "T-shirt", location = "tshirt", worn = true }),
      item({ name = "Jumper", location = "sweater", worn = true }),
      hat({ worn = true }),
    }))
    eq(wornIn(s, "head"), { "Hat" })
    eq(wornIn(s, "neck"), { "Scarf" })
    eq(wornIn(s, "top"), { "T-shirt", "Jumper" })
    eq(wornIn(s, "feet"), { "Socks" })
    eq(wornIn(s, "legs"), { "-" })
    eq(s.wearing[1].slot, "head")
    eq(s.wearing[2].slot, "neck")
  end)

  it("only a slot's first row has its label", function()
    local s = Belongings.sections(things({
      item({ name = "T-shirt", location = "tshirt", worn = true }),
      item({ name = "Jumper", location = "sweater", worn = true }) }))
    eq(s.wearing[2].label, "Top")
    eq(s.wearing[3].label, "")
  end)

  it("a worn wound is not shown", function()
    local s = Belongings.sections(things({ item({ name = "Scratch", location = "wound", worn = true }) }))
    eq(#s.wearing, 5)
    eq(#s.others, 0)
  end)

  it("food and drink apart from the rest, by name, what went bad last", function()
    local s = Belongings.sections(things({
      item({ name = "Rope" }),
      item({ name = "Apple", kind = "food", bad = "rotten" }),
      item({ name = "Water Bottle", kind = "drink" }),
      item({ name = "Crackers", kind = "food" }),
      hat(),
    }))
    eq(names(s.supplies), { "Crackers", "Water Bottle", "Apple" })
    eq(names(s.others), { "Hat", "Rope" })
  end)

  it("the same thing many times is one row", function()
    local a, b, c = item(), item(), item()
    local s = Belongings.sections(things({ a, b, c }))
    eq(#s.others, 1)
    eq(s.others[1].item.id, a.id)
    eq(s.others[1].ids, { a.id, b.id, c.id })
  end)

  it("but not across his bag and his pockets, nor good and bad", function()
    local s = Belongings.sections(things({
      item(), item({ inBag = true }),
      item({ name = "Apple", kind = "food" }), item({ name = "Apple", kind = "food", bad = "rotten" }) }))
    eq(#s.others, 2)
    eq(#s.supplies, 2)
  end)
end)

describe("belongings: what the player may do", function()
  it("something he wears: take it off him, or take it", function()
    eq(Belongings.actions({ item = hat({ worn = true }), ids = { 1 } }, things()), { "takeOff", "take" })
  end)

  it("clothes he carries: put them on him, or take them", function()
    eq(Belongings.actions({ item = hat(), ids = { 1 } }, things()), { "wear", "take" })
  end)

  it("broken clothes cannot be put on", function()
    eq(Belongings.actions({ item = hat({ broken = true }), ids = { 1 } }, things()), { "take" })
  end)

  it("food and drink: take it, or have him eat or drink it, unless it went bad", function()
    eq(Belongings.actions({ item = item({ kind = "food" }), ids = { 1 } }, things()), { "take", "eat" })
    eq(Belongings.actions({ item = item({ kind = "drink" }), ids = { 1 } }, things()), { "take", "drink" })
    eq(Belongings.actions({ item = item({ kind = "food", bad = "rotten" }), ids = { 1 } }, things()), { "take" })
  end)

  it("many of them: take them all too", function()
    eq(Belongings.actions({ item = item(), ids = { 1, 2 } }, things()), { "take", "takeAll" })
  end)

  it("with a bag on him: into it and out of it", function()
    local t = things({}, { bag = BAG })
    eq(Belongings.actions({ item = item(), ids = { 1 } }, t), { "take", "toBag" })
    eq(Belongings.actions({ item = item({ inBag = true }), ids = { 1 } }, t), { "take", "toPockets" })
    eq(Belongings.actions({ item = hat({ worn = true }), ids = { 1 } }, t), { "takeOff", "take" })
  end)

  it("an empty slot: nothing", function()
    eq(Belongings.actions({ slot = "head" }, things()), {})
  end)
end)

describe("belongings: underwear is no business of the player's", function()
  local UNDERWEAR = { "underwear", "underwearbottom", "underweartop", "underwearextra1", "underwearextra2",
                      "codpiece", "tail" }

  it("never shown, worn or not, and the mind does not hear of it", function()
    for _, location in ipairs(UNDERWEAR) do
      for _, worn in ipairs({ true, false }) do
        local t = things({ item({ name = "Boxers", kind = "clothes", location = "base:" .. location, worn = worn }) })
        local s = Belongings.sections(t)
        eq(#s.wearing, 5, location .. ": only the empty main slots")
        for _, r in ipairs(s.wearing) do falsy(r.item) end
        eq(#s.others, 0, location)
        eq(Belongings.forMind(t), { wearing = {}, food = {}, drink = {}, other = {} })
      end
    end
  end)

  it("never put on, whoever has it", function()
    for _, location in ipairs(UNDERWEAR) do
      for _, his in ipairs({ true, false }) do
        local ok, why = Belongings.mayWear(things(), hat({ location = location, his = his }))
        eq({ ok, why }, { nil, "notForAChild" }, location)
      end
    end
  end)

  it("nor what the game files under dresses", function()
    truthy(Belongings.isUnderwear(hat({ location = "base:dress", type = "Base.Dress_SatinNegligee" })))
    falsy(Belongings.isUnderwear(hat({ location = "base:dress", type = "Base.Dress_Knees" })))
  end)

  it("other things are not underwear", function()
    falsy(Belongings.isUnderwear(item()))
    falsy(Belongings.isUnderwear(hat()))
    falsy(Belongings.isUnderwear(hat({ location = "base:socks" })))
  end)
end)

describe("belongings: always dressed", function()
  local function worn(location) return item({ name = location, kind = "clothes", location = location, worn = true }) end
  local function may(i, ...) return Belongings.actions({ item = i, ids = { i.id } }, things({ i, ... })) end
  local BOTH, NOTHING = { "takeOff", "take" }, {}

  it("the last thing on the chest or the legs stays on", function()
    eq(may(worn("base:tshirt"), worn("base:pants")), NOTHING)
    eq(may(worn("base:pants"), worn("base:tshirt")), NOTHING)
  end)

  it("with another under or over it, it may come off", function()
    eq(may(worn("sweater"), worn("tshirt")), BOTH)
    eq(may(worn("tshirt"), worn("sweater")), BOTH)
  end)

  it("a coat or a waistcoat does not count as being dressed", function()
    eq(may(worn("tshirt"), worn("jacket"), worn("torsoextravest")), NOTHING)
    eq(may(worn("jacket"), worn("tshirt")), BOTH)
  end)

  it("a dress covers both", function()
    eq(may(worn("dress")), NOTHING)
    eq(may(worn("dress"), worn("tshirt")), NOTHING, "the legs")
    eq(may(worn("dress"), worn("pants")), NOTHING, "the chest")
    eq(may(worn("tshirt"), worn("dress")), BOTH)
  end)

  it("hats, shoes and bags always come off", function()
    for _, location in ipairs({ "hat", "shoes", "socks", "back", "scarf" }) do eq(may(worn(location)), BOTH, location) end
  end)

  it("a change of clothes that leaves the chest or legs bare is told from one that does not", function()
    eq(Belongings.bares({ "tshirt", "pants" }, { "tshirt", "skirt" }), false)
    eq(Belongings.bares({ "dress" }, { "skirt" }), true)
    eq(Belongings.bares({ "dress" }, { "tshirt" }), true)
    eq(Belongings.bares({ "hat" }, {}), false, "bare already")
  end)
end)

describe("belongings: what he can carry", function()
  it("into his bag first, else his pockets", function()
    eq(Belongings.place(things({}, { bag = BAG }), item()), "bag")
    eq(Belongings.place(things(), item()), "pockets")
  end)

  it("the bag too full for it: his pockets", function()
    eq(Belongings.place(things({}, { bag = BAG }), item({ weight = BAG.free })), "bag")
    eq(Belongings.place(things({}, { bag = BAG }), item({ weight = BAG.free + 0.1 })), "pockets")
  end)

  it("never more than he can carry", function()
    eq(Belongings.place(things({}, { load = MAX - 1 }), item({ weight = 1 })), "pockets")
    local where, why = Belongings.place(things({}, { load = MAX - 1 }), item({ weight = 1.1 }))
    eq(where, nil)
    eq(why, "tooHeavy")
  end)

  it("a bag makes what is in it lighter", function()
    -- 2 in the bag weighs 2 * (1 - 0.6) = 0.8 on him
    eq(Belongings.place(things({}, { bag = BAG, load = MAX - 0.8 }), item({ weight = 2 })), "bag")
    eq(Belongings.place(things({}, { bag = BAG, load = MAX - 0.7 }), item({ weight = 2 })), nil)
  end)

  it("a rounding error is not a weight", function()
    eq(Belongings.place(things({}, { load = MAX - 1 + 0.0001 }), item({ weight = 1 })), "pockets")
  end)

  it("some things do not go in a bag, whatever the room", function()
    eq(Belongings.place(things({}, { bag = BAG }), item({ noBag = true })), "pockets")
  end)

  it("several at once: each counts for the next", function()
    local a, b, c, d = item({ weight = 4 }), item({ weight = 2 }), item({ weight = 1 }), item({ weight = 3 })
    local t = things({}, { load = MAX - 4, bag = BAG }) -- 4 in the bag: 1.6 on him, room for 1 more in it
    local plan, refused = Belongings.plan(t, { a, b, c, d })
    eq(plan, { { item = a, where = "bag" }, { item = b, where = "pockets" }, { item = c, where = "bag" } })
    eq(refused, { d })
    eq({ t.load, t.bag.free }, { MAX - 4, BAG.free }, "only a plan")
  end)

  it("several at once, without a bag", function()
    local a, b = item({ weight = 2 }), item({ weight = 2 })
    local plan, refused = Belongings.plan(things({}, { load = MAX - 3 }), { a, b })
    eq(plan, { { item = a, where = "pockets" } })
    eq(refused, { b })
  end)

  it("he can wear clothes and bags, not nails, and nothing broken", function()
    eq(Belongings.mayWear(things(), hat()), true)
    local ok, why = Belongings.mayWear(things(), item())
    eq({ ok, why }, { nil, "notClothes" })
    ok, why = Belongings.mayWear(things(), hat({ broken = true }))
    eq(ok, nil)
    eq(why, "broken")
  end)

  it("worn, a thing weighs less: that is what counts", function()
    local coat = hat({ weight = 3, wornWeight = 1 })
    eq(Belongings.mayWear(things({}, { load = MAX - 1 }), coat), true)
    local ok, why = Belongings.mayWear(things({}, { load = MAX - 0.9 }), coat)
    eq(ok, nil)
    eq(why, "tooHeavy")
  end)

  it("what he already carries he can always put on", function()
    eq(Belongings.mayWear(things({}, { load = MAX + 1 }), hat({ his = true })), true)
  end)
end)

describe("belongings: for the mind", function()
  it("what he wears, his bag, food, drink and the rest, by name", function()
    eq(Belongings.forMind(things({
      hat({ worn = true }),
      item({ id = BAG.id, name = "School Bag", kind = "bag", location = "back", worn = true }),
      item({ name = "Scratch", location = "wound", worn = true }),
      item({ name = "Crackers", kind = "food" }), item({ name = "Apple", kind = "food", bad = "rotten" }),
      item({ name = "Water Bottle", kind = "drink", inBag = true }),
      item(), item(), item({ name = "Rope" }),
    }, { bag = BAG })), {
      wearing = { "Hat" }, bag = "School Bag", food = { "Crackers", "Apple (rotten)" },
      drink = { "Water Bottle" }, other = { "Nails x2", "Rope" } })
  end)

  it("a long list is cut short", function()
    local list = {}
    for i = 1, Belongings.config.listMax + 2 do list[i] = item({ name = "Thing " .. i }) end
    local other = Belongings.forMind(things(list)).other
    eq(#other, Belongings.config.listMax + 1)
    eq(other[#other], "and 2 more")
    list[#list], list[#list - 1] = nil, nil
    eq(#Belongings.forMind(things(list)).other, Belongings.config.listMax)
  end)
end)

describe("belongings: news", function()
  local function news(...)
    local n = Belongings.newNews()
    for _, e in ipairs({ ... }) do Belongings.note(n, e[1], e[2]) end
    return Belongings.eventOf(n)
  end
  local APPLE = { id = 1, name = "Apple" }
  local COAT = { id = 2, name = "Coat" }
  local OLD = { id = 3, name = "Old Coat" }

  it("nothing happened: no event", function()
    eq(news(), nil)
  end)

  it("given", function()
    eq(news({ "given", APPLE }, { "given", { id = 9, name = "Apple" } }),
       { given = { "Apple x2" } })
  end)

  it("taken", function()
    eq(news({ "taken", APPLE }), { taken = { "Apple" } })
  end)

  it("given and put on: both", function()
    eq(news({ "given", COAT }, { "put_on", COAT }), { given = { "Coat" }, put_on = { "Coat" } })
  end)

  it("changed: one coat for another he had", function()
    eq(news({ "put_on", COAT }, { "took_off", OLD }),
       { put_on = { "Coat" }, took_off = { "Old Coat" } })
  end)

  it("taken off him and kept by you: taken", function()
    eq(news({ "took_off", COAT }, { "taken", COAT }), { taken = { "Coat" } })
  end)

  it("only taken off", function()
    eq(news({ "took_off", COAT }), { took_off = { "Coat" } })
  end)

  it("undone: no event", function()
    eq(news({ "given", APPLE }, { "taken", APPLE }), nil)
    eq(news({ "taken", APPLE }, { "given", APPLE }), nil)
    eq(news({ "put_on", COAT }, { "took_off", COAT }), nil)
    eq(news({ "took_off", COAT }, { "put_on", COAT }), nil)
    eq(news({ "given", COAT }, { "put_on", COAT }, { "took_off", COAT }, { "taken", COAT }), nil)
  end)
end)
