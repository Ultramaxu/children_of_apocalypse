-- COA/domain/ChildBody.lua
-- The child's body: a child's size, and a look for a son and a daughter.
--
-- Size: Java (Proportions.java) scales the skeleton each frame before it is
-- drawn. A bone's scale carries everything attached to it, so body, clothes,
-- hair and what he or she holds shrink together, with every animation.
--
-- Looks: until there is a child's mesh of our own, both have the game's male
-- body, the flat-chested one: the female body has a grown woman's figure. A
-- daughter has that body with the female head (tools/make_girl_body.py). Both
-- start out in loose clothes with their own mesh (hoodie or
-- jumper, jeans), which hide the adult muscles.
--
-- Takes effect: size when the body is spawned or loaded, looks when spawned.

COA = COA or {}
COA.Domain = COA.Domain or {}

local HOODIES = { "Base.HoodieDOWN_WhiteTINT" }
local JUMPERS = { "Base.Jumper_RoundNeck", "Base.Jumper_VNeck" } -- a ponytail sinks into a hood
local TROUSERS = { "Base.Trousers_Denim", "Base.Trousers_JeanBaggy" }
local TRAINERS = { "Base.Shoes_BlueTrainers", "Base.Shoes_RedTrainers" }

local ChildBody = {
  enabled = true,       -- child-sized (false: drawn as big as an adult)
  size = 0.78,          -- the whole body, next to an adult's
  bones = {             -- on top of that, by bone
    Bip01_Head = 1.15,  -- children's heads are big for their bodies
  },
  -- How high a chair's seat and a bed are, where a grown-up's hips are at 0.505.
  -- A smaller body would sink into them: it is lifted by what it lost. Higher
  -- if the child still sinks in, lower if there is a gap.
  -- bedHeight is the low bed the game's animations are made for; for the others, see onBed.
  seatHeight = 0.24,
  bedHeight = 0.29,

  -- How high beds are, in tiles, from the game's media/tileGeometry.txt. Its lying animation
  -- fits only the low ones: in the others even a grown-up sinks in.
  TILE = 1.5,           -- the skeleton's measure is so many tiles
  mattress = 0.72,      -- most beds, and those not listed
  mattresses = {        -- by tileset: the first and the last sprite, and their height
    furniture_bedding_01 = {
      { 16, 27, 0.444 }, { 36, 39, 0.6 }, { 40, 43, 0.523 }, { 44, 47, 0.499 }, { 48, 51, 0.261 }, { 52, 55, 0.464 },
      { 56, 59, 0.051 }, { 60, 67, 0.62 }, { 84, 87, 0.65 }, { 88, 91, 0.6 }, -- 36 to 39, 84 to 87: the lower bunk
    },
  },

  DEFAULT_SEX = "boy",  -- saves from before the choice

  -- hair: styles of the male body (media/hairStyles/hairStyles.xml), one picked.
  -- skin: textures in media/textures/Body, %d a skin tone, 1..skinTones.
  -- mesh: a body mesh in media/models_X, without .x (none: the game's male body).
  -- clothes: for each piece, items to pick one from.
  looks = {
    boy = {
      hair = { "Messy", "Short", "LeftParting", "RightParting", "CentreParting" },
      skin = "MaleBody0%d",
      voice = "VoiceMale",
      clothes = { { "Base.Boxers_White" }, { "Base.Socks_Ankle" }, { "Base.Tshirt_DefaultTEXTURE_TINT" },
                  TROUSERS, HOODIES, TRAINERS },
    },
    girl = {
      hair = { "PonyTail", "PonyTailBraids", "LongBraids", "Braids", "CentrePartingLong" },
      skin = "FemaleBody0%d",
      mesh = "Skinned/COA/GirlBody", -- made for the FemaleBody skins
      voice = "VoiceFemale",
      clothes = { { "Base.Boxers_White" }, { "Base.Socks_Ankle" }, { "Base.Tshirt_DefaultTEXTURE_TINT" },
                  TROUSERS, JUMPERS, TRAINERS },
    },
  },
  skinTones = 5,
  -- Hairstyles the player is not offered: a balding man's.
  notForChildren = { Baldspot = true, Picard = true, Recede = true },
}

local function mattressOf(sprite)
  local tileset, n = string.match(sprite or "", "^(.-)_(%d+)$")
  n = tonumber(n)
  for _, m in ipairs(ChildBody.mattresses[tileset] or {}) do
    if n >= m[1] and n <= m[2] then return m[3] end
  end
  return ChildBody.mattress
end

-- His proportions, for Java, in that bed (its sprite's name): bedHeight such that he lies on
-- top of it. Java lifts him by (1 - size) * bedHeight, and as he is, he lies at size * bedHeight.
function ChildBody.onBed(sprite)
  local size = ChildBody.size
  local lift = mattressOf(sprite) / ChildBody.TILE - size * ChildBody.bedHeight
  return { size = size, bones = ChildBody.bones, seatHeight = ChildBody.seatHeight, bedHeight = lift / (1 - size) }
end

-- "boy" or "girl"; anything else is the default.
function ChildBody.sexOr(sex)
  return sex and ChildBody.looks[sex] and sex or ChildBody.DEFAULT_SEX
end

-- The skin texture of a son or a daughter, by tone (1..skinTones).
function ChildBody.skin(sex, tone)
  return string.format(ChildBody.looks[sex].skin, tone)
end

-- One entry of a list. random: function() -> 0..1.
function ChildBody.pick(list, random)
  return list[math.min(#list, math.floor(random() * #list) + 1)]
end

COA.Domain.ChildBody = ChildBody
return ChildBody
