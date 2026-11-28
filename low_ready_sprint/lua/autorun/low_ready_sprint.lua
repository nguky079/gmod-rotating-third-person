-- Low Ready Sprint
-- Lowers the player's weapon into a "low ready" carry while sprinting.
-- Only the arm bones are overridden, so the normal run cycle (legs, torso,
-- head, aim) keeps playing underneath.

LowReadySprint = LowReadySprint or {}

if SERVER then
    AddCSLuaFile("low_ready_sprint/sh_config.lua")
    AddCSLuaFile("low_ready_sprint/sh_core.lua")
    AddCSLuaFile("low_ready_sprint/cl_layer.lua")
    AddCSLuaFile("low_ready_sprint/cl_menu.lua")
end

include("low_ready_sprint/sh_config.lua")
include("low_ready_sprint/sh_core.lua")

if CLIENT then
    include("low_ready_sprint/cl_layer.lua")
    include("low_ready_sprint/cl_menu.lua")
end
