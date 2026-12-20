-- Spec: versioned records (docs/records.md), COA/lib/Records.lua.
local Records = require "COA/lib/Records"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- A kind at coa/v2: v0 had "scared" (0..1), v1 renamed it "fear" (0..1),
-- v2 made it "alert" (0..100).
local function registry()
  local r = Records.new()
  r:register("Mood", {
    current = "coa/v2",
    migrations = {
      ["coa/v0"] = { to = "coa/v1", migrate = function(s) return { fear = s.scared } end },
      ["coa/v1"] = { to = "coa/v2", migrate = function(s) return { alert = s.fear * 100 } end },
    },
  })
  return r
end

describe("records: writing", function()
  it("wraps a spec in an envelope at the kind's current version", function()
    eq(registry():wrap("Mood", { alert = 12 }, 1234),
       { apiVersion = "coa/v2", kind = "Mood", metadata = { savedAt = 1234 }, spec = { alert = 12 } })
  end)

  it("refuses an unknown kind", function()
    falsy(pcall(function() registry():wrap("Nope", {}) end))
  end)
end)

describe("records: reading", function()
  it("reads a current record as it is", function()
    local r = registry()
    eq(r:read("Mood", r:wrap("Mood", { alert = 12 }, 0)), { alert = 12 })
  end)

  it("migrates an older record step by step", function()
    eq(registry():read("Mood", { apiVersion = "coa/v1", kind = "Mood", spec = { fear = 0.5 } }), { alert = 50 })
  end)

  it("reads data from before records existed as coa/v0", function()
    eq(registry():read("Mood", { scared = 0.25 }), { alert = 25 })
  end)

  it("refuses a record newer than the code, and says so", function()
    local spec, err = registry():read("Mood", { apiVersion = "coa/v9", kind = "Mood", spec = {} })
    eq(spec, nil, "no spec")
    truthy(err and err:find("newer", 1, true), "error: " .. tostring(err))
  end)

  it("refuses a record of another kind", function()
    local spec, err = registry():read("Mood", { apiVersion = "coa/v2", kind = "Orders", spec = {} })
    eq(spec, nil)
    truthy(err)
  end)

  it("reports a missing migration step", function()
    local r = Records.new()
    r:register("Gap", { current = "coa/v2", migrations = {} })
    local spec, err = r:read("Gap", { apiVersion = "coa/v1", kind = "Gap", spec = {} })
    eq(spec, nil)
    truthy(err and err:find("coa/v1", 1, true), tostring(err))
  end)

  it("a failing migration is an error, not a crash", function()
    local r = Records.new()
    r:register("Bad", { current = "coa/v1", migrations = {
      ["coa/v0"] = { to = "coa/v1", migrate = function() error("boom") end } } })
    local spec, err = r:read("Bad", { x = 1 })
    eq(spec, nil)
    truthy(err and err:find("boom", 1, true), tostring(err))
  end)

  it("nothing saved yet reads as nil, without an error", function()
    local spec, err = registry():read("Mood", nil)
    eq(spec, nil, "spec")
    eq(err, nil, "error")
  end)
end)

describe("records: a migration loop", function()
  it("is an error, not a hang", function()
    local r = Records.new()
    r:register("Loop", { current = "coa/v2", migrations = {
      ["coa/v0"] = { to = "coa/v1", migrate = function(s) return s end },
      ["coa/v1"] = { to = "coa/v0", migrate = function(s) return s end } } })
    local spec, err = r:read("Loop", { x = 1 })
    eq(spec, nil)
    truthy(err and err:find("loop", 1, true), tostring(err))
  end)
end)
