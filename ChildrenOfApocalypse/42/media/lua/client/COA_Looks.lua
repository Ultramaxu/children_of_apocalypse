-- COA_Looks.lua
-- The child's hairstyle, hair color and skin tone, changed by the player: a menu
-- from the child panel ("Looks...") or the right-click menu next to the child
-- (COA_Feed). At once, and free: no scissors needed. Saved with the body.

require "ISUI/ISContextMenu"
require "COA/domain/ChildBody"
require "COA_Child"

COA = COA or {}

local K = {}
COA.Looks = K

local function change(o) COA.Child.changeLooks(o) end

local function submenu(context, name)
  local sub = ISContextMenu:getNew(context)
  context:addSubMenu(context:addOption(name), sub)
  return sub
end

-- An entry; now: it is what the child has.
local function entry(menu, name, now, o)
  return menu:addOption(now and name .. " (now)" or name, o, change)
end

function K.addOptions(context)
  local body, sex = COA.Child.body, COA.Child.sex()
  local visual = body:npc():getHumanVisual()

  local styles = submenu(context, "Haircut")
  for _, style in ipairs(body:hairStyles()) do
    entry(styles, style.name, style.id == visual:getHairModel(), { hair = style.id })
  end

  local colors = submenu(context, "Hair color")
  for i, color in ipairs(body:hairColors()) do
    local option = entry(colors, "Color " .. i, color:equals(visual:getHairColor()), { color = color })
    option.iconTexture = Texture.getWhite()
    option.color = { r = color:getRedFloat(), g = color:getGreenFloat(), b = color:getBlueFloat() }
  end

  local skins = submenu(context, "Skin tone")
  for tone = 1, COA.Domain.ChildBody.skinTones do
    local skin = COA.Domain.ChildBody.skin(sex, tone)
    entry(skins, "Tone " .. tone, skin == visual:getSkinTexture(), { skin = skin })
  end
end

-- The child panel's button: the menu at the mouse.
function K.openMenu()
  if not COA.Child.body:npc() then return end
  K.addOptions(ISContextMenu.get(0, getMouseX(), getMouseY()))
end
