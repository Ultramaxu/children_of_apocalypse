-- Application spec: ChildService and the child's mom (COA/app/MomService): what the child
-- sees of her, and whom it is told to.
local ChildService = require "COA/app/ChildService"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local function setup(o)
  local g = { sent = {}, said = {}, mom = {}, there = true }
  g.s = ChildService.new({
    world = { snapshot = function()
      return { now = 0, hours = 30, hour = 12, zombies = {}, bodies = {}, player = { x = 2, y = 0, z = 0, health = 100 },
               child = { x = 0, y = 0, z = 0, health = 100, hurt = {}, path = {}, dead = g.dead } }
    end },
    body = { exists = function() return g.there end, waiting = function() return false end, spawnNearPlayer = function() g.there = true; return true end,
             despawn = function() g.there = false end, release = function() g.there = false end,
             apply = function() end, say = function(_, text) g.said[#g.said + 1] = text end },
    store = { loadOrders = function() end, saveOrders = function() end, loadMood = function() end, saveMood = function() end,
              saveSex = function() end, loadSex = function() end },
    events = { emit = function(_, type, data) if type:find("mom") then g.sent[#g.sent + 1] = { type, data } end end },
    mind = { online = function() return o.online end },
    mom = { now = function() g.mom[#g.mom + 1] = "now"; return g.her end,
            witnessed = function(_, what) g.mom[#g.mom + 1] = what end,
            forget = function() g.mom[#g.mom + 1] = "forget" end, newChild = function() g.mom[#g.mom + 1] = "newChild" end },
  }, { template = Templates.cautious_smart, random = function() return 0 end })
  return g
end

describe("ChildService: the child's mom", function()
  it("she is in the child's world; what it sees of her is kept, and told to the mind", function()
    local g = setup({ online = true })
    g.her = { id = "m", x = 5, y = 0, z = 0, seen = true }
    g.s:tick()
    eq(g.mom, { "now", "turned" })
    eq(g.sent, {}, "frozen: nothing to tell yet")
    g.her.dead = true
    g.s:tick()
    eq({ g.mom[#g.mom], g.sent }, { "dead", { { "saw_mom", { seen = "dead", how = "killed" } } } })
  end)

  it("with no mind online, a line for each", function()
    local g = setup({ online = false })
    for _, state in ipairs({ "turned", "dead" }) do
      g.said = {}
      g.s.child.news = { { type = "saw_mom", data = { seen = state } } }
      g.s:passNews({ now = 0 })
      eq(g.said, { Templates.basic.LINES["sawMom_" .. state][1] })
    end
    eq(g.sent, {})
  end)

  it("another child has another mom; sent away or dead, it has none", function()
    local g = setup({})
    g.s:despawn()
    eq(g.mom, { "forget" })
    g.mom = {}
    g.s:spawn("girl")
    eq(g.mom, { "forget", "newChild" })
    g.mom, g.dead = {}, true
    g.s:tick()
    eq(g.mom, { "forget" })
  end)
end)
