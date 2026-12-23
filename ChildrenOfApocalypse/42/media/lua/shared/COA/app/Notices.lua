-- COA/app/Notices.lua
-- What the player is told when the child cannot be loaded or saved. Pure Lua:
-- the game shows it (COA/adapters/PZNotice).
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

function Notices.new(ports)
  return setmetatable({ box = ports.box, hint = ports.hint, name = ports.name, told = {} }, Notices)
end

function Notices:newGame() self.told = {} end

function Notices:who() return self.name() or "Your child" end

-- One box per problem and game.
function Notices:tell(problem, text)
  if self.told[problem] then return end
  self.told[problem] = true
  self.box(text)
end

-- Bodies were loaded, or tried to be: at game start, and later as their place
-- comes into view.
-- state: { java,       -- is the Java half there?
--          savingOff,  -- the save's file could not be read, so it is not written
--          unbuilt }   -- how many could not be rebuilt
function Notices:loaded(state)
  if not state.java then self:tell("java", NO_JAVA) end
  if state.savingOff then self:tell("savingOff", SAVING_OFF) end
  if state.unbuilt > 0 then self:tell("unbuilt", string.format(UNBUILT, self:who())) end
end

-- count: how many bodies were saved, -1 when something was not.
function Notices:saved(count)
  if count < 0 and not self.told.savingOff then self.hint(string.format(NOT_SAVED, self:who())) end
end

COA.App.Notices = Notices
return Notices
