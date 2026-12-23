-- App spec: what the player is told when the child cannot be loaded or saved
-- (COA/app/Notices). The same for a son and a daughter.
local Notices = require "COA/app/Notices"
local describe, it, eq, truthy, falsy = T.describe, T.it, T.eq, T.truthy, T.falsy

local FINE = { java = true, savingOff = false, unbuilt = 0 }

local function setup(name)
  local p = { boxes = {}, hints = {}, name = name }
  local n = Notices.new({
    box = function(text) p.boxes[#p.boxes + 1] = text end,
    hint = function(text) p.hints[#p.hints + 1] = text end,
    name = function() return p.name end,
  })
  return n, p
end

local function state(o)
  local s = {}
  for k, v in pairs(FINE) do s[k] = v end
  for k, v in pairs(o) do s[k] = v end
  return s
end

local function says(text, words) truthy(text and text:find(words, 1, true), words .. " in: " .. tostring(text)) end

describe("Notices: loading", function()
  it("all is well, or no child in this save: not a word", function()
    local n, p = setup("Theo")
    n:loaded(FINE)
    eq({ #p.boxes, #p.hints }, { 0, 0 })
  end)

  it("a child who could not be rebuilt: who, that they are not lost, and what not to do", function()
    for _, name in ipairs({ "Theo", "Maya" }) do
      local n, p = setup(name)
      n:loaded(state({ unbuilt = 1 }))
      eq(#p.boxes, 1)
      says(p.boxes[1], name .. " couldn't be loaded")
      says(p.boxes[1], "still in your save")
      says(p.boxes[1], "Don't spawn a new child")
      says(p.boxes[1], "console.txt")
    end
  end)

  it("the file cannot be read: nothing is saved from here on", function()
    local n, p = setup("Maya")
    n:loaded(state({ savingOff = true }))
    eq(#p.boxes, 1)
    says(p.boxes[1], "can't be read")
    says(p.boxes[1], "no child is saved")
    says(p.boxes[1], "console.txt")
  end)

  it("the Java half is missing: what to do about it", function()
    local n, p = setup("Theo")
    n:loaded(state({ java = false }))
    eq(#p.boxes, 1)
    says(p.boxes[1], "ZombieBuddy")
  end)

  it("no name known: your child", function()
    local n, p = setup(nil)
    n:loaded(state({ unbuilt = 1 }))
    says(p.boxes[1], "Your child couldn't be loaded")
  end)

  it("told once, however often it is looked at", function()
    local n, p = setup("Theo")
    for _ = 1, 3 do n:loaded(state({ unbuilt = 1 })) end
    eq(#p.boxes, 1)
  end)

  it("found out only later, when the child's place came into view: told then", function()
    local n, p = setup("Theo")
    n:loaded(FINE)
    n:loaded(state({ unbuilt = 1 }))
    eq(#p.boxes, 1)
  end)

  it("another game: told again", function()
    local n, p = setup("Theo")
    n:loaded(state({ unbuilt = 1 }))
    n:newGame()
    n:loaded(state({ unbuilt = 1 }))
    eq(#p.boxes, 2)
  end)
end)

describe("Notices: the mind", function()
  it("the mod and the mind do not match, or the mind failed: a hint each, once per game", function()
    local n, p = setup("Maya")
    for _ = 1, 2 do
      n:mind("mismatch")
      n:mind("error")
    end
    eq({ #p.boxes, #p.hints }, { 0, 2 })
    says(p.hints[1], "Maya's mind and the mod don't match")
    says(p.hints[1], "console.txt")
    says(p.hints[2], "Something went wrong in Maya's mind")
    says(p.hints[2], "console.txt")
    n:newGame()
    n:mind("mismatch")
    eq(#p.hints, 3)
  end)
end)

describe("Notices: the child's memories", function()
  it("they can't be read: a box, once per game: what it means, and that the file is kept", function()
    local n, p = setup("Maya")
    n:memory("read")
    n:memory("read")
    eq({ #p.boxes, #p.hints }, { 1, 0 })
    says(p.boxes[1], "Maya's memories can't be read")
    says(p.boxes[1], "left as it is")
    says(p.boxes[1], "won't remember what you talk about")
    says(p.boxes[1], "console.txt")
    n:newGame()
    n:memory("read")
    eq(#p.boxes, 2)
  end)

  it("they can't be saved: a hint, once per game (it is tried again after each talk)", function()
    local n, p = setup("Theo")
    n:memory("save")
    n:memory("save")
    eq({ #p.boxes, #p.hints }, { 0, 1 })
    says(p.hints[1], "Theo's memories couldn't be saved")
    says(p.hints[1], "console.txt")
  end)

  it("no name known: your child", function()
    local n, p = setup(nil)
    n:memory("read")
    says(p.boxes[1], "Your child's memories")
  end)
end)

describe("Notices: saving", function()
  it("saved, or no child to save: not a word", function()
    local n, p = setup("Theo")
    n:saved(1)
    n:saved(0)
    eq({ #p.boxes, #p.hints }, { 0, 0 })
  end)

  it("not saved: a hint, never a box (you may be quitting), each time", function()
    local n, p = setup("Maya")
    n:saved(-1)
    n:saved(-1)
    eq({ #p.boxes, #p.hints }, { 0, 2 })
    says(p.hints[1], "Maya couldn't be saved")
  end)

  it("saving is off, and you were told: no more of it", function()
    local n, p = setup("Theo")
    n:loaded(state({ savingOff = true }))
    n:saved(-1)
    eq(#p.hints, 0)
    n:newGame()
    n:saved(-1)
    eq(#p.hints, 1)
  end)
end)
