-- Domain spec: what he hears on a TV or a radio near him (COA/domain/senses/
-- Broadcast): after a few lines he may say something about it (small talk),
-- and the mind can always see the last ones.
local Senses = require "COA/domain/Senses"
local Child = require "COA/domain/Child"
local Templates = require "COA/domain/Templates"
local describe, it, eq, truthy = T.describe, T.it, T.eq, T.truthy

local CFG = Templates.basic:configFor()
local N = CFG.broadcastLines

local function setup()
  local g = { s = Senses.new(), c = Child.new({ random = function() return 0 end }) }
  g.w = { now = 1000000, zombies = {}, player = { x = 1, y = 0, z = 0, wearing = {} }, child = { x = 0, y = 0, z = 0, panic = 0 } }
  function g.hear(o, ms)
    local line = { text = "Hello.", x = 2, y = 0, z = 0, source = "tv", channel = "PawsTV" }
    for k, v in pairs(o or {}) do line[k] = v end
    g.w.now, g.w.heard = g.w.now + (ms or 10), { line }
    local r = Senses.check(g.s, g.w, g.c)
    g.w.heard = nil
    return r
  end
  function g.heard() return Senses.heard(g.s, g.w.now, CFG) end
  return g
end

describe("senses: the TV and the radio", function()
  it("after broadcastLines lines, a small remark on them", function()
    local g = setup()
    for i = 1, N - 1 do eq(g.hear({ text = "Line " .. i }), nil) end
    local r = g.hear({ text = "Line " .. N })
    eq({ r.type, r.line, r.minor }, { "heard_broadcast", "heardBroadcast_tv_calm", true })
    eq({ r.data.source, r.data.channel, #r.data.lines, r.data.lines[N] }, { "tv", "PawsTV", N, "Line " .. N })
    eq(g.hear(nil, CFG.reactions.heard_broadcast.cooldownMs), nil, "then it takes as many again")
    for _ = 2, N - 1 do eq(g.hear(), nil) end
    truthy(g.hear())
  end)

  it("only what he can hear from where he is", function()
    local g = setup()
    g.hear({ x = CFG.hearBroadcastTiles })
    eq(#g.heard().lines, 1)
    g.hear({ x = CFG.hearBroadcastTiles + 0.1 })
    g.hear({ z = 1 })
    eq(#g.heard().lines, 1)
  end)

  it("static is no line", function()
    local g = setup()
    g.hear({ text = "<bzzt>" })
    eq(g.heard(), nil)
  end)

  it("the mind sees the last ones, for a while", function()
    local g = setup()
    eq(g.heard(), nil)
    for i = 1, CFG.broadcastKeepLines + 2 do g.hear({ text = "Line " .. i }) end
    local h = g.heard()
    eq({ h.source, h.channel, #h.lines, h.lines[1] }, { "tv", "PawsTV", CFG.broadcastKeepLines, "Line 3" })
    g.w.now = g.w.now + CFG.broadcastKeepMs - 1
    truthy(g.heard())
    g.w.now = g.w.now + 1
    eq(g.heard(), nil)
  end)

  it("another channel, or a radio, starts over", function()
    local g = setup()
    g.hear()
    g.hear({ channel = "TURBO", text = "Vroom." })
    eq(g.heard().lines, { "Vroom." })
    g.hear({ source = "radio", channel = "TURBO", text = "Over." })
    eq({ g.heard().source, #g.heard().lines }, { "radio", 1 })
  end)
end)
