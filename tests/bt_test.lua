-- Spec: the behaviour tree core (COA/domain/bt/BT.lua). Nodes return
-- "running", "success" or "failure"; the tree is ticked from the top every
-- tick; interrupted nodes are aborted. Node state lives on the child (c), so
-- one tree serves any number of children.
local BT = require "COA/domain/bt/BT"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

-- A scripted action: returns the statuses given, in turn, and logs its ticks
-- and aborts into the shared log.
local function scripted(name, log, ...)
  local statuses = { ... }
  return BT.action(name,
    function(c, w, intent, st)
      st.n = (st.n or 0) + 1
      table.insert(log, name .. st.n)
      return statuses[math.min(st.n, #statuses)]
    end,
    function(c, st) table.insert(log, "abort " .. name) end)
end

local function child() return {} end

describe("behaviour tree: actions and conditions", function()
  it("an action keeps its state while running, and starts over after", function()
    local log = {}
    local a = scripted("a", log, "running", "success")
    local c = child()
    eq(BT.run(a, c, {}, {}), "running", "first")
    eq(BT.run(a, c, {}, {}), "success", "second")
    eq(BT.run(a, c, {}, {}), "running", "starts over")
    eq(log, { "a1", "a2", "a1" })
  end)

  it("a condition succeeds or fails", function()
    local cond = BT.condition("night", function(c, w) return w.night end)
    eq(BT.run(cond, child(), { night = true }, {}), "success")
    eq(BT.run(cond, child(), { night = false }, {}), "failure")
  end)

  it("keeps each child's state apart", function()
    local log = {}
    local a = scripted("a", log, "running", "success")
    local c1, c2 = child(), child()
    BT.run(a, c1, {}, {})
    BT.run(a, c2, {}, {})
    eq(BT.run(a, c1, {}, {}), "success", "c1 on its second tick")
  end)
end)

describe("behaviour tree: sequence", function()
  it("does its children in order, moving on in the same tick", function()
    local log = {}
    local seq = BT.sequence("seq", { scripted("a", log, "success"), scripted("b", log, "running", "success") })
    local c = child()
    eq(BT.run(seq, c, {}, {}), "running", "first tick")
    eq(BT.run(seq, c, {}, {}), "success", "second tick")
    eq(log, { "a1", "b1", "b2" })
  end)

  it("fails when a child fails, and starts over next time", function()
    local log = {}
    local seq = BT.sequence("seq", { scripted("a", log, "success"), scripted("b", log, "failure") })
    local c = child()
    eq(BT.run(seq, c, {}, {}), "failure")
    BT.run(seq, c, {}, {})
    eq(log, { "a1", "b1", "a1", "b1" })
  end)

  it("aborts its running child when aborted", function()
    local log = {}
    local seq = BT.sequence("seq", { scripted("a", log, "running") })
    local c = child()
    BT.run(seq, c, {}, {})
    seq:abort(c)
    eq(log, { "a1", "abort a" })
  end)
end)

describe("behaviour tree: priority", function()
  it("runs the first child that does not fail", function()
    local log = {}
    local p = BT.priority("p", { scripted("a", log, "failure"), scripted("b", log, "running") })
    eq(BT.run(p, child(), {}, {}), "running")
    eq(log, { "a1", "b1" })
  end)

  it("re-evaluates from the top every tick: a higher branch interrupts", function()
    local log = {}
    local danger = false
    local flee = BT.guard("danger?", function() return danger end, scripted("flee", log, "running"))
    local p = BT.priority("p", { flee, scripted("play", log, "running") })
    local c = child()
    BT.run(p, c, {}, {})            -- plays
    danger = true
    BT.run(p, c, {}, {})            -- flees: play is aborted
    eq(log, { "play1", "flee1", "abort play" })
  end)

  it("an interrupted branch starts over when it comes back", function()
    local log = {}
    local danger = false
    local flee = BT.guard("danger?", function() return danger end, scripted("flee", log, "running"))
    local p = BT.priority("p", { flee, scripted("play", log, "running") })
    local c = child()
    BT.run(p, c, {}, {})            -- play1
    BT.run(p, c, {}, {})            -- play2
    danger = true
    BT.run(p, c, {}, {})            -- flee1, abort play
    danger = false
    BT.run(p, c, {}, {})            -- abort flee, play1 again
    eq(log, { "play1", "play2", "flee1", "abort play", "abort flee", "play1" })
  end)

  it("fails when every child fails", function()
    local p = BT.priority("p", { BT.condition("no", function() return false end) })
    eq(BT.run(p, child(), {}, {}), "failure")
  end)
end)

describe("behaviour tree: guard", function()
  it("runs its child while the condition holds", function()
    local log = {}
    local g = BT.guard("ok?", function(c, w) return w.ok end, scripted("a", log, "running"))
    eq(BT.run(g, child(), { ok = true }, {}), "running")
    eq(BT.run(g, child(), { ok = false }, {}), "failure")
  end)

  it("aborts its running child when the condition stops holding", function()
    local log = {}
    local g = BT.guard("ok?", function(c, w) return w.ok end, scripted("a", log, "running"))
    local c = child()
    BT.run(g, c, { ok = true }, {})
    BT.run(g, c, { ok = false }, {})
    eq(log, { "a1", "abort a" })
  end)
end)

describe("behaviour tree: switch", function()
  it("runs the branch for the current key, aborting the old one on change", function()
    local log = {}
    local sw = BT.switch("orders", function(c) return c.kind end, {
      follow = scripted("follow", log, "running"),
      stay = scripted("stay", log, "running"),
    })
    local c = { kind = "follow" }
    BT.run(sw, c, {}, {})
    c.kind = "stay"
    BT.run(sw, c, {}, {})
    eq(log, { "follow1", "abort follow", "stay1" })
  end)

  it("fails for a key without a branch", function()
    local sw = BT.switch("orders", function() return "none" end, {})
    eq(BT.run(sw, {}, {}, {}), "failure")
  end)
end)

describe("behaviour tree: aborting what is not running", function()
  -- A node that never ran (no state on the child at all), or ran and ended,
  -- aborts quietly: nothing below it is aborted.
  local function nodes(log)
    return {
      action = scripted("a", log, "success"),
      sequence = BT.sequence("s", { scripted("s1", log, "success") }),
      priority = BT.priority("p", { scripted("p1", log, "success") }),
      guard = BT.guard("g", function() return true end, scripted("g1", log, "success")),
      switch = BT.switch("w", function() return "k" end, { k = scripted("w1", log, "success") }),
    }
  end

  it("a child that never ran a node", function()
    local log = {}
    for name, n in pairs(nodes(log)) do
      local ok, err = pcall(function() n:abort({}) end)
      truthy(ok, name .. ": " .. tostring(err))
    end
    eq(log, {})
  end)

  it("a child that ran other nodes, not this one", function()
    local log = {}
    local c = { bt = {} }
    for name, n in pairs(nodes(log)) do
      local ok, err = pcall(function() n:abort(c) end)
      truthy(ok, name .. ": " .. tostring(err))
    end
    eq(log, {})
  end)

  it("a node that ran and ended", function()
    local log = {}
    for name, n in pairs(nodes(log)) do
      local c = {}
      BT.run(n, c, {}, {})
      local ok, err = pcall(function() n:abort(c) end)
      truthy(ok, name .. ": " .. tostring(err))
    end
    for _, line in ipairs(log) do falsy(line:find("abort", 1, true), line) end
  end)
end)
