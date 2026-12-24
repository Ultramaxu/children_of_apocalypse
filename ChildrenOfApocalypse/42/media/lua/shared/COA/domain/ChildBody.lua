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
  seatHeight = 0.24,
  bedHeight = 0.29,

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
