-- COA/domain/ChildBody.lua
-- The child's body proportions: how long each bone is next to an adult's.
-- The game's human animations set every bone's offset from its parent, so
-- Java (Proportions.java) scales those offsets each frame before drawing:
-- every animation, vanilla or modded, then plays on a shorter skeleton.
--
-- A factor of 0.8 makes the bone 80% of the adult's length. Bones not listed
-- use the default. Takes effect when his body is taken or loaded
-- (PZBody:take, PZBody:adoptLoaded).
--
-- Only the skeleton changes: his mesh and clothes are still adult-shaped, so
-- adult-sized pieces sit on shorter bones until he has a body of his own.

COA = COA or {}
COA.Domain = COA.Domain or {}

local ChildBody = {
  enabled = true,
  default = 0.8,
  bones = {
    Bip01 = 0.79,            -- the root: hip height above the ground
    Bip01_Spine = 0.82,
    Bip01_Spine1 = 0.82,
    Bip01_Neck = 0.82,
    Bip01_Head = 0.80,
    Bip01_L_Clavicle = 0.80,
    Bip01_R_Clavicle = 0.80,
    Bip01_L_UpperArm = 0.78,
    Bip01_R_UpperArm = 0.78,
    Bip01_L_Forearm = 0.78,
    Bip01_R_Forearm = 0.78,
    Bip01_L_Hand = 0.78,
    Bip01_R_Hand = 0.78,
    Bip01_L_Thigh = 0.82,
    Bip01_R_Thigh = 0.82,
    Bip01_L_Calf = 0.78,
    Bip01_R_Calf = 0.78,
    Bip01_L_Foot = 0.78,
    Bip01_R_Foot = 0.78,
    Bip01_L_Toe0 = 0.84,
    Bip01_R_Toe0 = 0.84,
    Translation_Data = 1,    -- root motion: how far he has walked, not a length
  },
}

COA.Domain.ChildBody = ChildBody
return ChildBody
