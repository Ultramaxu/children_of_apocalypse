-- COA/app/Notices.lua
-- What the player is told when the child cannot be loaded or saved, or cannot
-- talk with their mind. Pure Lua: the game shows it (COA/adapters/PZNotice).
--
-- Ports:
--   box:  function(text)       a dialog to close; for what the player must know
--   hint: function(text)       a passing text
--   name: function() -> string | nil   the child's name

COA = COA or {}
COA.App = COA.App or {}

local Notices = {}
Notices.__index = Notices

local DETAILS = "\nDetails: console.txt, in your Zomboid folder."

local NO_JAVA = "Children of the Apocalypse is not fully running, so your child can't be here.\n"
  .. "Check that ZombieBuddy is installed and on, and that it approved this mod\n"
  .. "(it asks again after an update). Then restart the game."
  .. DETAILS

local SAVING_OFF = "The file with your child in this save can't be read.\n"
  .. "It is left as it is, but until it can be read, no child is saved in this game.\n"
  .. "If you went back to an older version of the mod, update it again."
  .. DETAILS

local UNBUILT = "%s couldn't be loaded.\n"
  .. "They are still in your save, and the game tries again the next time you load it.\n"
  .. "Don't spawn a new child if you want them back."
  .. DETAILS

local NOT_SAVED = "%s couldn't be saved (see console.txt)"

local NEW_BODY = "%s is back next to you, but the save had lost their body:\n"
  .. "what they wore and carried is gone. They are still the same child,\n"
  .. "and remember you."

local NOT_BROUGHT = "%s couldn't be brought here (see console.txt)"

-- By reason (the bridge's event_refused: docs/protocol.md).
local MIND = {
  mismatch = "%s's mind and the mod don't match: update both (see console.txt)",
  error = "Something went wrong in %s's mind (see console.txt)",
}

local UNREADABLE = "%s's memories can't be read.\n"
  .. "The file is left as it is, but until it can be read, your child doesn't know\n"
  .. "what happened before, and won't remember what you talk about now.\n"
  .. "If you went back to an older version of the sidecar, update it again."
  .. DETAILS

local NOT_REMEMBERED = "%s's memories couldn't be saved (see console.txt)"

function Notices.new(ports)
  return setmetatable({ box = ports.box, hint = ports.hint, name = ports.name, told = {} }, Notices)
end

function Notices:newGame() self.told = {} end

function Notices:who() return self.name() or "Your child" end

-- Shown (self.box or self.hint) once per problem and game.
function Notices:tell(problem, show, text)
  if self.told[problem] then return end
  self.told[problem] = true
  show(text)
end

-- Bodies were loaded, or tried to be: at game start, and later as their place
-- comes into view.
-- state: { java,       -- is the Java half there?
--          savingOff,  -- the save's file could not be read, so it is not written
--          unbuilt }   -- how many could not be rebuilt
function Notices:loaded(state)
  if not state.java then self:tell("java", self.box, NO_JAVA) end
  if state.savingOff then self:tell("savingOff", self.box, SAVING_OFF) end
  if state.unbuilt > 0 then self:tell("unbuilt", self.box, string.format(UNBUILT, self:who())) end
end

-- count: how many bodies were saved, -1 when something was not.
function Notices:saved(count)
  if count < 0 and not self.told.savingOff then self.hint(string.format(NOT_SAVED, self:who())) end
end

-- The player had the child brought next to them. how: as ChildService:bring returns.
function Notices:brought(how)
  if how == "new" then self.box(string.format(NEW_BODY, self:who())) end
  if how == "none" then self.hint("There is no child in this save.") end
  if how == "failed" then self.hint(string.format(NOT_BROUGHT, self:who())) end
end

-- A message between the game and the mind was lost. reason: "mismatch" (it was
-- not what the other side expects) | "error" (the mind failed on it).
function Notices:mind(reason)
  self:tell("mind " .. reason, self.hint, string.format(MIND[reason], self:who()))
end

-- The mind keeps the child's memories, in a file of the sidecar's. what: "read"
-- (they can't be, so none are kept either) | "save" (tried again after each talk).
function Notices:memory(what)
  if what == "read" then
    self:tell("memory read", self.box, string.format(UNREADABLE, self:who()))
  else
    self:tell("memory save", self.hint, string.format(NOT_REMEMBERED, self:who()))
  end
end

COA.App.Notices = Notices
return Notices
