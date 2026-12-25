-- Spec: PZStore keeps the child's data as versioned records in the save's
-- ModData (docs/records.md). Runs with a fake ModData.
package.path = "ChildrenOfApocalypse/42/media/lua/client/?.lua;" .. package.path
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local function fakeGame(initial)
  local data = { COA_Child = initial or {} }
  _G.ModData = { getOrCreate = function(key) data[key] = data[key] or {}; return data[key] end }
  _G.getTimestampMs = function() return 5000 end
  return data
end

local function store(initial, logs)
  local data = fakeGame(initial)
  package.loaded["COA/adapters/PZStore"] = nil
  local PZStore = require "COA/adapters/PZStore"
  return PZStore.new(function(m) if logs then table.insert(logs, m) end end), data
end

describe("PZStore: versioned records in ModData", function()
  it("saves orders and mood as records", function()
    local s, data = store()
    s:saveOrders({ kind = "follow" })
    s:saveMood({ alert = 10, hope = 50, hardshipMs = 0 })
    eq(data.COA_Child.orders, { apiVersion = "coa/v1", kind = "ChildOrders", metadata = { savedAt = 5000 },
                                spec = { kind = "follow" } })
    eq(data.COA_Child.mood.kind, "ChildMood")
  end)

  it("reads them back", function()
    local s = store()
    s:saveOrders({ kind = "stay", x = 1, y = 2, z = 0 })
    eq(s:loadOrders(), { kind = "stay", x = 1, y = 2, z = 0 })
  end)

  it("keeps who the mom is, and forgets her", function()
    local s, data = store()
    eq(s:loadMom(), nil)
    s:saveMom({ name = "Dana", house = { x = 1, y = 2 } })
    eq({ data.COA_Child.mom.kind, s:loadMom() }, { "ChildMom", { name = "Dana", house = { x = 1, y = 2 } } })
    s:saveMom(nil)
    eq(s:loadMom(), nil)
  end)

  it("reads orders and mood saved before records (coa/v0)", function()
    local s = store({ orders = { kind = "hide" }, mood = { alert = 70, hope = 50, hardshipMs = 3 } })
    eq(s:loadOrders(), { kind = "hide" }, "orders")
    eq(s:loadMood(), { alert = 70, hope = 50, hardshipMs = 3 }, "mood")
  end)

  it("reads the identity saved before records (loose name and town fields)", function()
    local s = store({ name = "Theo", town = "Rosewood" })
    local id = s:loadIdentity()
    eq({ id.name, id.town }, { "Theo", "Rosewood" })
  end)

  it("gives a save an id once, and keeps it", function()
    local s = store()
    local first = s:identity().saveId
    truthy(type(first) == "string" and first:match("^%d+%-%d%d%d%d%d%d$"), "ms-random: " .. tostring(first))
    eq(s:identity().saveId, first, "the same id again")
  end)

  it("keeps whether the child is a son or a daughter", function()
    local s = store()
    local saveId = s:identity().saveId
    s:saveSex("girl")
    eq(s:identity().sex, "girl")
    eq(s:loadSex(), "girl")
    eq(s:identity().saveId, saveId, "the same save")
  end)

  it("the same child again keeps the name; a daughter after a son does not", function()
    local s = store({ name = "Theo", town = "Rosewood" }) -- from before the choice: a son
    s:saveSex("boy")
    eq(s:identity().name, "Theo", "still him")
    s:saveSex("girl")
    eq(s:identity().name, nil, "not his name")
    eq(s:identity().town, "Rosewood", "the town is the save's")
  end)

  it("a record from a newer mod is refused and never overwritten", function()
    local logs = {}
    local newer = { apiVersion = "coa/v9", kind = "ChildMood", spec = { future = true } }
    local s, data = store({ mood = newer }, logs)
    eq(s:loadMood(), nil, "not read")
    s:saveMood({ alert = 1, hope = 50, hardshipMs = 0 })
    eq(data.COA_Child.mood, newer, "left as it was")
    truthy(#logs > 0, "and said so")
  end)

  it("saves his places as a ChildPlaces record and reads them back", function()
    local s, data = store()
    local places = { home = { name = "home", x = 1, y = 2, z = 0 }, avoid = { { name = "the mall", x = 5, y = 5, z = 0, radius = 20 } } }
    s:savePlaces(places)
    eq(data.COA_Child.places.kind, "ChildPlaces")
    eq(data.COA_Child.places.apiVersion, "coa/v1")
    eq(s:loadPlaces(), places)
  end)

  it("nothing saved yet: nothing to read", function()
    local s = store()
    eq(s:loadOrders(), nil)
    eq(s:loadMood(), nil)
    eq(s:loadPlaces(), nil)
  end)
end)
