-- Spec: PZInventory reads what the child has on him from the game's items,
-- and dresses him. Runs with fakes of the few game classes it uses. The same
-- for a son and a daughter: nothing here looks at which.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- Fakes ---------------------------------------------------------------------

local nextId = 0

local function container(owner, capacity)
  local c = { list = {}, capacity = capacity or 50, owner = owner }
  function c:getItems() return { size = function() return #c.list end, get = function(_, i) return c.list[i + 1] end } end
  function c:getCharacter() return type(c.owner) == "function" and c.owner() or c.owner end
  function c:setCapacity(n) c.capacity = n end
  function c:getEffectiveCapacity() return c.capacity end
  function c:getCapacityWeight() local w = 0; for _, i in ipairs(c.list) do w = w + i.weight end; return w end
  function c:isItemAllowed(i) return not i.forbidden end
  function c:hasRoomFor(_, i) return c:getCapacityWeight() + i.weight <= c.capacity end
  function c:remove(i) for n, x in ipairs(c.list) do if x == i then table.remove(c.list, n); i.container = nil end end end
  function c:add(i) if i.container then i.container:remove(i) end; i.container = c; c.list[#c.list + 1] = i end
  function c:getItemWithIDRecursiv(id)
    for _, i in ipairs(c.list) do
      if i.id == id then return i end
      local inner = i.inner and i.inner:getItemWithIDRecursiv(id)
      if inner then return inner end
    end
  end
  return c
end

local function item(name, o)
  nextId = nextId + 1
  local i = { id = nextId, name = name, weight = 1 }
  for k, v in pairs(o or {}) do i[k] = v end
  function i:getID() return i.id end
  function i:getDisplayName() return i.name end
  function i:getFullType() return i.type or "Base.Thing" end
  function i:getUnequippedWeight() return i.weight end
  function i:getEquippedWeight() return i.weight * 0.3 end
  function i:isBroken() return i.broken == true end
  function i:isRotten() return i.rotten == true end
  function i:isBurnt() return false end
  function i:isFrozen() return false end
  function i:isTainted() return false end
  function i:isbDangerousUncooked() return false end
  function i:getHungChange() return -0.1 end
  function i:getScriptItem() return { isCantEat = function() return false end } end
  function i:getContainer() return i.container end
  function i:getFluidContainer() return nil end
  function i:IsInventoryContainer() return i.inner ~= nil end
  function i:canBeEquipped() return i.equips end
  function i:getBodyLocation() return i.location end
  return i
end

local function bagItem(name, o)
  local b = item(name, o)
  b.equips = b.equips or "base:back"
  b.inner = container(function() return b.container and b.container:getCharacter() end, b.capacity or 10)
  function b:getInventory() return b.inner end
  function b:getMaxItemSize() return b.maxItem or 0 end
  function b:getWeightReduction() return 60 end
  return b
end

local function character()
  local c = { worn = {} }
  c.inventory = container(c)
  function c:getInventory() return c.inventory end
  function c:getInventoryWeight() return 2 end
  function c:isKnownPoison() return false end
  function c:getWornItems()
    return { size = function() return #c.worn end,
             get = function(_, n)
               local w = c.worn[n + 1]
               return { getItem = function() return w.item end, getLocation = function() return w.location end }
             end }
  end
  function c:setWornItem(location, i, drop)
    eq(drop, false, "nothing falls on the ground")
    for n = #c.worn, 1, -1 do if c.worn[n].location == location then table.remove(c.worn, n) end end
    if i then c.worn[#c.worn + 1] = { location = location, item = i } end
  end
  function c:removeWornItem(i, drop)
    for _, w in ipairs(c.worn) do if w.item == i then return c:setWornItem(w.location, nil, drop) end end
  end
  return c
end

local function setup()
  local npc, player = character(), character()
  _G.instanceof = function(o, class) return class == "Food" and o.food == true end
  _G.getSpecificPlayer = function() return player end
  _G.FluidCategory = {}
  _G.ISTransferAction = { transferItem = function(_, _, i, src, dest) dest:add(i); return i end }
  package.preload["TimedActions/ISTransferAction"] = function() return true end
  package.loaded["COA/adapters/PZInventory"] = nil
  require "COA/adapters/PZWorld"
  local PZInventory = require "COA/adapters/PZInventory"
  local changes = {}
  local inv = PZInventory.new({ npc = function() return npc end })
  inv.onChange = function(what, i) changes[#changes + 1] = what .. " " .. i.name end
  inv:watchTransfers()
  return inv, npc, player, changes
end

local function transfer(player, i, dest)
  return ISTransferAction:transferItem(player, i, i:getContainer(), dest)
end

-- Specs ---------------------------------------------------------------------

describe("PZInventory: what is on the child", function()
  it("clothes, food, a bag and what is in it", function()
    local inv, npc = setup()
    local hat, bag = item("Hat", { location = "base:hat" }), bagItem("School Bag")
    npc.inventory:add(hat); npc:setWornItem("base:hat", hat, false)
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    npc.inventory:add(item("Apple", { food = true, rotten = true }))
    bag.inner:add(item("Rope", { weight = 4 }))
    local t = inv:things()
    local by = {}
    for _, i in ipairs(t.items) do by[i.name] = i end
    eq({ by.Hat.kind, by.Hat.worn, by.Hat.location }, { "clothes", true, "base:hat" })
    eq({ by.Apple.kind, by.Apple.worn, by.Apple.bad, by.Apple.inBag }, { "food", false, "rotten", false })
    eq({ by.Rope.kind, by.Rope.inBag }, { "other", true })
    eq(by["School Bag"].kind, "bag")
    eq(t.bag, { id = bag.id, name = "School Bag", free = 6, reduction = 0.6 })
    eq(t.load, 2)
    eq(t.maxLoad, COA.Domain.Belongings.config.maxLoad)
  end)

  it("of two worn bags, the bigger is the bag", function()
    local inv, npc = setup()
    local pouch = bagItem("Fanny Pack", { equips = "base:fannypackfront", capacity = 2 })
    local bag = bagItem("School Bag", { capacity = 15 })
    for _, b in ipairs({ pouch, bag }) do npc.inventory:add(b); npc:setWornItem(b.equips, b, false) end
    eq(inv:things().bag.name, "School Bag")
    eq(#inv:bags(), 2)
  end)

  it("too big for the bag, or not allowed in it", function()
    local inv, npc = setup()
    local bag = bagItem("Pouch", { maxItem = 1 })
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    eq(inv:describe(item("Axe", { weight = 2 })).noBag, true)
    eq(inv:describe(item("Animal", { forbidden = true })).noBag, true)
    eq(inv:describe(item("Nail")).noBag, false)
  end)

  it("no child: nothing", function()
    local inv = setup()
    inv.body = { npc = function() return nil end }
    eq(inv:things(), nil)
    eq(inv:bags(), {})
  end)

  it("the child's pockets hold what a child can carry", function()
    local inv, npc = setup()
    inv:limitLoad()
    eq(npc.inventory.capacity, COA.Domain.Belongings.config.maxLoad)
  end)
end)

describe("PZInventory: dressing the child", function()
  it("your hat, on the child: given and put on", function()
    local inv, npc, player, changes = setup()
    local hat = item("Hat", { location = "base:hat" })
    player.inventory:add(hat)
    inv:wear(hat)
    eq(hat.container == npc.inventory, true)
    eq(npc.worn[1].item == hat, true)
    eq(changes, { "given Hat", "put_on Hat" })
  end)

  it("one hat for another: the old one goes in the bag, else the pockets", function()
    local inv, npc, player, changes = setup()
    local old, new = item("Old Hat", { location = "base:hat" }), item("Hat", { location = "base:hat" })
    npc.inventory:add(old); npc:setWornItem("base:hat", old, false)
    npc.inventory:add(new)
    inv:wear(new)
    eq(old.container == npc.inventory, true, "no bag")
    eq(changes, { "put_on Hat", "took_off Old Hat" })
    local bag = bagItem("School Bag")
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    inv:wear(old)
    eq(new.container == bag.inner, true, "in the bag")
  end)

  it("from the bag, put on: out of the bag first", function()
    local inv, npc = setup()
    local bag, hat = bagItem("School Bag"), item("Hat", { location = "base:hat" })
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    bag.inner:add(hat)
    inv:wear(hat)
    eq(hat.container == npc.inventory, true)
  end)

  it("a backpack goes on the back", function()
    local inv, npc, player = setup()
    local bag = bagItem("School Bag")
    player.inventory:add(bag)
    inv:wear(bag)
    eq(npc.worn[1].location, "base:back")
    eq(inv:things().bag.name, "School Bag")
  end)

  it("a backpack taken off is not put in itself", function()
    local inv, npc = setup()
    local bag = bagItem("School Bag")
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    inv:takeOff(bag)
    eq({ #npc.worn, bag.container == npc.inventory }, { 0, true })
  end)

  it("something you cannot wear: nothing happens", function()
    local inv, npc, player, changes = setup()
    local rope = item("Rope")
    player.inventory:add(rope)
    inv:wear(rope)
    eq({ #npc.worn, #changes }, { 0, 0 })
  end)
end)

describe("PZInventory: a child stays dressed", function()
  local function wearing(npc, name, location)
    local i = item(name, { location = location })
    npc.inventory:add(i)
    npc:setWornItem(location, i, false)
    return i
  end
  local function isWorn(npc, i)
    for _, w in ipairs(npc.worn) do if w.item == i then return true end end
    return false
  end

  it("underwear never comes off, by any way", function()
    local inv, npc, player, changes = setup()
    local boxers = wearing(npc, "Boxers", "base:underwearbottom")
    eq(inv:takeOff(boxers), false)
    eq(transfer(player, boxers, player.inventory) == boxers, true)
    eq({ isWorn(npc, boxers), boxers.container == npc.inventory, #changes }, { true, true, 0 })
  end)

  it("nor is it given or put on, by any way", function()
    local inv, npc, player, changes = setup()
    local own = item("Bikini", { location = "base:underwear" })
    player.inventory:add(own)
    eq(inv:wear(own), false)
    transfer(player, own, npc.inventory)
    eq({ #npc.worn, own.container == player.inventory, #changes }, { 0, true, 0 })
  end)

  it("yours stays yours to move around", function()
    local _, _, player = setup()
    local own, shelf = item("Boxers", { location = "base:underwearbottom" }), container(nil)
    player.inventory:add(own)
    transfer(player, own, shelf)
    eq(own.container == shelf, true)
  end)

  it("the last top stays on, even when two were asked for at once", function()
    local inv, npc, player, changes = setup()
    local shirt, jumper = wearing(npc, "T-shirt", "base:tshirt"), wearing(npc, "Jumper", "base:sweater")
    eq(inv:takeOff(jumper), true)
    eq(inv:takeOff(shirt), false)
    transfer(player, shirt, player.inventory)
    eq({ isWorn(npc, shirt), shirt.container == npc.inventory }, { true, true })
    eq(changes, { "took_off Jumper" })
  end)

  it("one top for another: fine", function()
    local inv, npc, player = setup()
    local old, new = wearing(npc, "T-shirt", "base:tshirt"), item("Clean T-shirt", { location = "base:tshirt" })
    player.inventory:add(new)
    eq(inv:wear(new), true)
    eq({ isWorn(npc, new), isWorn(npc, old) }, { true, false })
  end)

  it("a skirt that would push the dress off and leave the chest bare: the dress stays on", function()
    local inv, npc, player, changes = setup()
    local dress, skirt = wearing(npc, "Dress", "base:dress"), item("Skirt", { location = "base:skirt" })
    player.inventory:add(skirt)
    local set = npc.setWornItem
    function npc:setWornItem(location, i, drop) -- the game: a skirt and a dress exclude each other
      if i == skirt then set(npc, "base:dress", nil, drop) end
      set(npc, location, i, drop)
    end
    eq(inv:wear(skirt), false)
    eq({ isWorn(npc, dress), isWorn(npc, skirt), skirt.container == npc.inventory }, { true, false, true })
    eq(changes, { "given Skirt" })
  end)
end)

describe("PZInventory: every transfer is seen", function()
  it("given, and taken back", function()
    local inv, npc, player, changes = setup()
    local rope = item("Rope")
    player.inventory:add(rope)
    transfer(player, rope, npc.inventory)
    transfer(player, rope, player.inventory)
    eq(changes, { "given Rope", "taken Rope" })
  end)

  it("taken off the child when you take what is worn", function()
    local inv, npc, player, changes = setup()
    local hat = item("Hat", { location = "base:hat" })
    npc.inventory:add(hat); npc:setWornItem("base:hat", hat, false)
    transfer(player, hat, player.inventory)
    eq(#npc.worn, 0)
    eq(changes, { "took_off Hat", "taken Hat" })
  end)

  it("between bag and pockets, or among your own: no news", function()
    local inv, npc, player, changes = setup()
    local bag, rope, own = bagItem("School Bag"), item("Rope"), item("Own")
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    npc.inventory:add(rope)
    player.inventory:add(own)
    transfer(player, rope, bag.inner)
    transfer(player, own, container(nil))
    eq(changes, {})
  end)

  it("a transfer the game refused is no news", function()
    local inv, npc, player, changes = setup()
    local rope = item("Rope")
    player.inventory:add(rope)
    ISTransferAction.transferItem = function(_, _, i) return i end
    inv:watchTransfers()
    transfer(player, rope, npc.inventory)
    eq(changes, {})
  end)

  it("no child: the game's transfer, untouched", function()
    local inv, npc, player, changes = setup()
    inv.body = { npc = function() return nil end }
    local rope = item("Rope")
    player.inventory:add(rope)
    eq(transfer(player, rope, container(nil)) == rope, true)
    eq(changes, {})
  end)
end)

describe("PZInventory: a bandage in his hands", function()
  it("from the player, or out of his bag: in his pockets, and no news of a gift", function()
    local inv, npc, player, changes = setup()
    local yours, bag = item("Bandage"), bagItem("School Bag")
    player.inventory:add(yours)
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    local his = item("Ripped Sheets")
    bag.inner:add(his)
    truthy(inv:toHand(yours.id, "yours") == yours)
    truthy(inv:toHand(his.id, "his") == his)
    eq({ yours.container == npc.inventory, his.container == npc.inventory }, { true, true })
    eq(changes, {})
    transfer(player, yours, player.inventory)
    eq(changes, { "taken Bandage" }, "what comes after is news again")
  end)

  it("not used, it goes back to the player: no news of it either", function()
    local inv, _, player, changes = setup()
    local yours = item("Bandage")
    player.inventory:add(yours)
    inv:toHand(yours.id, "yours")
    inv:handBack(yours.id)
    truthy(yours.container == player.inventory)
    inv:handBack(yours.id) -- no longer on him: nothing
    truthy(yours.container == player.inventory)
    eq(changes, {})
  end)

  it("gone since: nil", function()
    local inv, npc, player = setup()
    local yours = item("Bandage")
    player.inventory:add(yours)
    eq(inv:toHand(yours.id, "his"), nil)
    eq(inv:toHand(-1, "yours"), nil)
  end)

  it("the game fails to move it: the error is told, and changes are news again", function()
    local inv, npc, player, changes = setup()
    local yours = item("Bandage")
    player.inventory:add(yours)
    local add = npc.inventory.add
    npc.inventory.add = function() error("broken", 0) end
    local ok, err = pcall(inv.toHand, inv, yours.id, "yours")
    eq({ ok, err }, { false, "broken" })
    npc.inventory.add = add
    transfer(player, yours, npc.inventory)
    eq(changes, { "given Bandage" })
  end)
end)

describe("PZInventory: helping himself", function()
  local function fridge(...)
    local f, drawn = container(), {}
    for _, i in ipairs({ ... }) do f:add(i) end
    function f:setDrawDirty(v) drawn[#drawn + 1] = v end
    function f:getParent() return "the fridge" end
    _G.ItemPicker = { updateOverlaySprite = function(o) drawn[#drawn + 1] = o end }
    return f, drawn
  end

  it("into his bag, or his pockets: no news of a gift; the container shows it", function()
    local inv, npc, _, changes = setup()
    local apple, pear = item("Apple"), item("Pear")
    local _, drawn = fridge(apple, pear)
    inv:grab(apple)
    truthy(apple.container == npc.inventory)
    eq(drawn, { true, "the fridge" })
    local bag = bagItem("School Bag")
    npc.inventory:add(bag); npc:setWornItem("base:back", bag, false)
    inv:grab(pear)
    truthy(pear.container == bag.inner)
    eq(changes, {})
  end)

  it("no room for it on him: he leaves it", function()
    local inv, npc = setup()
    local sack = item("Sack of Potatoes", { weight = 9 })
    local f = fridge(sack)
    npc.inventory:setCapacity(8)
    inv:grab(sack)
    truthy(sack.container == f)
  end)
end)
