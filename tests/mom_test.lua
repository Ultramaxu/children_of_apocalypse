-- Spec: the child's mom (COA/domain/Mom): who she is, and what the child knows of her.
local Mom = require "COA/domain/Mom"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function always(v) return function() return v end end

describe("Mom: who she is", function()
  it("what the child remembers of her, as told", function()
    local m = Mom.make({ name = " Dana ", hair = "curly", hair_color = "brown", top = "jacket", top_color = "green" }, always(0.5), "m1")
    eq({ m.id, m.name, m.looks }, { "m1", "Dana", "curly brown hair, a green jacket" })
    eq({ m.look.hair, m.look.hairColor }, { "RachelCurly", Mom.HAIR_COLORS.brown })
    local worn = {}
    for _, c in ipairs(m.look.clothes) do worn[c.type] = c.color or true end
    eq(worn["Base.Jacket_WhiteTINT"], Mom.COLORS.green)
    truthy(worn["Base.Trousers_Denim"] and worn["Base.Tshirt_DefaultTEXTURE_TINT"], "and the rest of her clothes")
  end)

  it("what nobody knows, or does not exist, is up to the dice", function()
    local first, last = Mom.make({}, always(0), "a"), Mom.make({ hair = "purple mohawk", hair_color = 3, top = "armor", top_color = "plaid", name = "" }, always(0.999), "b")
    eq({ first.name, last.name }, { Mom.NAMES[1], Mom.NAMES[#Mom.NAMES] })
    for _, m in ipairs({ first, last }) do
      truthy(m.look.hair and m.look.hairColor and #m.look.clothes > 3, m.looks)
      truthy(m.looks:match("^[%a ]+ hair, an? [%a%-]+ [%a%-]+$"), m.looks)
    end
    truthy(first.looks ~= last.looks)
  end)

  it("dressed: trousers but with a dress, and a t-shirt under what is worn over one", function()
    local under = { "Base.Bra_Straps_White", "Base.Underpants_White", "Base.Socks_Ankle", "Base.Shoes_BlueTrainers" }
    for top, over in pairs({ jacket = true, hoodie = true, sweater = true, shirt = false, ["t-shirt"] = false, dress = false }) do
      local expected, worn = { under[1], under[2], under[3], under[4] }, {}
      if top ~= "dress" then expected[#expected + 1] = "Base.Trousers_Denim" end
      if over then expected[#expected + 1] = Mom.TOPS["t-shirt"] end
      expected[#expected + 1] = Mom.TOPS[top]
      for i, c in ipairs(Mom.make({ top = top }, always(0), "a").look.clothes) do worn[i] = c.type end
      eq(worn, expected, top)
    end
  end)

  it("every color is one", function()
    for _, list in ipairs({ Mom.HAIR_COLORS, Mom.COLORS }) do
      for name, c in pairs(list) do
        for _, k in ipairs({ "r", "g", "b" }) do truthy(c[k] >= 0 and c[k] <= 1, name) end
      end
    end
  end)

  it("an orange one, not a orange one; her name no longer than a name", function()
    eq(Mom.make({ hair = "long", hair_color = "red", top = "hoodie", top_color = "orange" }, always(0), "a").looks, "long red hair, an orange hoodie")
    eq(#Mom.make({ name = ("x"):rep(99) }, always(0), "a").name, Mom.MAX_NAME)
  end)

  it("her mark on the zombie: another one each time she is made again", function()
    local m = Mom.make({}, always(0), "m1")
    eq(Mom.mark(m), "m1#0")
    m.body = 2
    eq(Mom.mark(m), "m1#2")
  end)
end)

describe("Mom: what the child knows of her", function()
  local HOUSE = { x = 100, y = 100, x2 = 110, y2 = 112 }
  local function mom(more)
    local m = Mom.make({ name = "Dana", hair = "curly", hair_color = "brown", top = "jacket", top_color = "green" }, always(0), "m1")
    m.house = HOUSE
    for k, v in pairs(more or {}) do m[k] = v end
    return m
  end

  it("her name, her looks, and roughly where her house is", function()
    eq(Mom.lead(mom(), 105, 400), { name = "Dana", looks = "curly brown hair, a green jacket",
                                    house = { direction = "north", how_far = "a long walk" } })
    local far = {}
    for i, d in ipairs({ 59, 60, 199, 200, 499, 500 }) do far[i] = Mom.lead(mom(), 105 - d, 106).house.how_far end
    eq(far, { "very close", "a few streets away", "a few streets away", "a long walk", "a long walk", "very far" })
    eq(Mom.lead(mom(), 100, 112).house, { how_far = "you are in it" })
    eq(Mom.lead(mom(), 110, 100).house, { how_far = "you are in it" })
    eq(Mom.lead(mom(), 112, 113).house.how_far, "very close")
    eq(Mom.lead({ name = "Dana", looks = "x" }, 0, 0), { name = "Dana", looks = "x" }, "no house found yet")
  end)

  it("never that she has turned, or is dead, before the child has seen it", function()
    eq(Mom.lead(mom({ dead = true, placed = true, last = { x = 1, y = 2, z = 0 } }), 105, 400), Mom.lead(mom(), 105, 400))
    eq(Mom.lead(mom({ met = true }), 105, 400), { name = "Dana", looks = "curly brown hair, a green jacket", seen = "turned" })
    eq(Mom.lead(mom({ met = true, mourned = true }), 105, 400).seen, "dead")
    eq(Mom.lead(mom({ mourned = true }), 105, 400).seen, "dead")
  end)

  it("for the debug panel: where she really is", function()
    eq(Mom.debugLine(nil, 0, 0), "mom: none yet")
    eq(Mom.debugLine({ name = "Dana" }, 0, 0), "mom: Dana, no house found for her yet")
    eq(Mom.debugLine(mom(), 105, 406), "mom: Dana, not placed yet; her house 105,106 (300 tiles north)")
    eq(Mom.debugLine(mom({ placed = true, last = { x = 105.7, y = 116.2, z = 1 } }), 105.7, 106.2), "mom: Dana, walking at 105,116,1 (10 tiles south)")
    eq(Mom.debugLine(mom({ placed = true, away = true, last = { x = 105, y = 116, z = 0 } }), 105, 106), "mom: Dana, walking (not loaded) at 105,116,0 (10 tiles south)")
    eq(Mom.debugLine(mom({ placed = true, dead = true, met = true, mourned = true, last = { x = 5, y = 6, z = 0 } }), 5, 6), "mom: Dana, dead at 5,6,0 (here)   the child saw her: turned, dead")
    eq(Mom.debugLine(mom({ placed = true, lost = true, last = { x = 5, y = 6, z = 0 } }), 5, 6), "mom: Dana, lost, last at 5,6,0 (here)")
  end)
end)
