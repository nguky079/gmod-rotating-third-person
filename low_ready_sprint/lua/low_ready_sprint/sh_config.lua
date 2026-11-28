-- Low Ready Sprint - weapon type -> animation table
--
-- Every hold type maps to a list of candidate sequences. The first one that
-- exists on the player's model is used. An entry can be:
--   * an activity name (string starting with "ACT_"), resolved with
--     SelectWeightedSequence, e.g. "ACT_DOD_SPRINT_IDLE_RIFLE"
--   * a plain sequence name, resolved with LookupSequence
--
-- The ACT_DOD_SPRINT_* animations ship with every stock Garry's Mod player
-- model (they come from m_anm / f_anm / z_anm), so this works out of the box.
--
-- Hold types that are not listed here (normal, fist, melee, knife, grenade,
-- slam, camera, magic, passive, ...) are left alone.
--
-- Per-weapon overrides (put these in your SWEP):
--   SWEP.LowReadySprint = false                 -- never lower this weapon
--   SWEP.LowReadySprintHoldType = "smg"         -- use another weapon type's animation
--   SWEP.LowReadySprintSequence = "ACT_DOD_SPRINT_IDLE_BAR" -- exact animation
--
-- Hook override (client):
--   hook.Add("LowReadySprint_GetSequence", "MyAddon", function(ply, wep, holdtype)
--       return "ACT_DOD_SPRINT_IDLE_MP40" -- or a sequence id, or false to disable
--   end)

LowReadySprint.HoldTypes = {
    ar2      = { "ACT_DOD_SPRINT_IDLE_RIFLE", "ACT_DOD_SPRINT_IDLE_BAR" },
    smg      = { "ACT_DOD_SPRINT_IDLE_TOMMY", "ACT_DOD_SPRINT_IDLE_MP40" },
    shotgun  = { "ACT_DOD_SPRINT_IDLE_MP44", "ACT_DOD_SPRINT_IDLE_RIFLE" },
    physgun  = { "ACT_DOD_SPRINT_IDLE_BOLT", "ACT_DOD_SPRINT_IDLE_RIFLE" },
    crossbow = { "ACT_DOD_SPRINT_IDLE_BOLT", "ACT_DOD_SPRINT_IDLE_RIFLE" },
    rpg      = { "ACT_DOD_SPRINT_IDLE_BAZOOKA", "ACT_DOD_SPRINT_IDLE_PSCHRECK" },
    pistol   = { "ACT_DOD_SPRINT_IDLE_PISTOL", "ACT_DOD_SPRINT_IDLE_C96" },
    revolver = { "ACT_DOD_SPRINT_IDLE_PISTOL", "ACT_DOD_SPRINT_IDLE_C96" },
    duel     = { "ACT_DOD_SPRINT_IDLE_PISTOL" },
}

-- Bones whose whole sub-tree (upper arm, forearm, hand, fingers and any
-- helper/twist bones under them) is replaced by the low ready animation.
LowReadySprint.ArmRootBones = {
    "ValveBiped.Bip01_L_Clavicle",
    "ValveBiped.Bip01_R_Clavicle",
}
