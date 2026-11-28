-- Low Ready Sprint - arm animation layer (client)
--
-- How it works:
--   1. A hidden "sampler" model (same model as the player) is posed with the
--      low ready sprint sequence for the player's weapon type.
--   2. The sampler's arm bones are read back as parent-relative transforms.
--   3. In the player's BuildBonePositions callback those transforms are
--      blended onto the player's arm chain (clavicles and everything below),
--      on top of whatever the player is already playing.
--
-- Because only the arm sub-tree is touched, the player's own run animation,
-- leg cycle, torso and head aim stay exactly as they are.

local LRS = LowReadySprint
local cv = LRS.CVars

local cl_enabled = CreateClientConVar("lrs_cl_enabled", "1", true, false,
    "Show low ready sprint animations on players (client side).", 0, 1)
local cl_strength = CreateClientConVar("lrs_cl_strength", "1", true, false,
    "How strongly the low ready pose overrides the arms (0 - 1).", 0, 1)
local cl_blendin = CreateClientConVar("lrs_cl_blend_in", "0.25", true, false,
    "Seconds to lower the weapon.", 0.01, 2)
local cl_blendout = CreateClientConVar("lrs_cl_blend_out", "0.15", true, false,
    "Seconds to raise the weapon back up.", 0.01, 2)
local cl_synccycle = CreateClientConVar("lrs_cl_sync_cycle", "1", true, false,
    "Sync the arm swing to the player's run cycle.", 0, 1)
local cl_rtpaim = CreateClientConVar("lrs_cl_raise_on_rtp_aim", "1", true, false,
    "Raise your weapon while aiming with Third Person Rotating Camera.", 0, 1)

local IsValid = IsValid
local WorldToLocal, LocalToWorld = WorldToLocal, LocalToWorld
local LerpVector = LerpVector
local Matrix = Matrix
local FrameTime = FrameTime
local math_Clamp, math_Approach = math.Clamp, math.Approach

-- Lua refresh: detach the previous version's bone callbacks and samplers,
-- otherwise the old callback would keep applying a frozen pose.
local function RemoveAll()
    for _, ply in ipairs(player.GetAll()) do
        if ply.LRS_CallbackId then
            ply:RemoveCallback("BuildBonePositions", ply.LRS_CallbackId)
            ply.LRS_CallbackId = nil
        end
    end
    if LRS.Samplers then
        for mdl, s in pairs(LRS.Samplers) do
            if IsValid(s.ent) then s.ent:Remove() end
            LRS.Samplers[mdl] = nil
        end
    end
    if LRS.States then
        for ply in pairs(LRS.States) do LRS.States[ply] = nil end
    end
end
RemoveAll()

-- Per-player state, weak keys so disconnected players are collected.
local States = setmetatable({}, { __mode = "k" })
LRS.States = States

---------------------------------------------------------------------------
-- Sequence resolution
---------------------------------------------------------------------------

local function ResolveEntry(ent, entry)
    if isnumber(entry) then
        return entry >= 0 and entry or -1
    end
    if not isstring(entry) or entry == "" then return -1 end

    if string.sub(entry, 1, 4) == "ACT_" then
        local act = _G[entry]
        if isnumber(act) then
            local seq = ent:SelectWeightedSequence(act)
            if seq and seq >= 0 then return seq end
        end
    end

    local seq = ent:LookupSequence(entry)
    return (seq and seq >= 0) and seq or -1
end

local function ResolveList(ent, entries)
    if not istable(entries) then return ResolveEntry(ent, entries) end
    for i = 1, #entries do
        local seq = ResolveEntry(ent, entries[i])
        if seq >= 0 then return seq end
    end
    return -1
end

-- Returns the low ready sequence id for the player's current weapon, or -1.
function LRS.GetSequence(ply)
    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) then return -1 end
    if wep.LowReadySprint == false then return -1 end

    local holdtype = wep.LowReadySprintHoldType or wep:GetHoldType() or ""

    local override = hook.Run("LowReadySprint_GetSequence", ply, wep, holdtype)
    if override == false then return -1 end
    if override ~= nil then return ResolveList(ply, override) end

    if wep.LowReadySprintSequence then
        return ResolveList(ply, wep.LowReadySprintSequence)
    end

    local entries = LRS.HoldTypes[holdtype]
    if not entries then return -1 end
    return ResolveList(ply, entries)
end

---------------------------------------------------------------------------
-- Sampler models (one hidden model per player model path)
---------------------------------------------------------------------------

local Samplers = {}
LRS.Samplers = Samplers

local function GetSampler(mdl)
    local s = Samplers[mdl]
    if s and IsValid(s.ent) then return s end

    local ent = ClientsideModel(mdl, RENDERGROUP_OTHER)
    if not IsValid(ent) then return nil end
    ent:SetNoDraw(true)
    ent:SetPos(vector_origin)
    ent:SetAngles(angle_zero)
    ent:SetPlaybackRate(0)

    -- Build the arm bone chain (parents always come before their children).
    local order, parents = {}, {}
    local function visit(bone)
        order[#order + 1] = bone
        parents[bone] = ent:GetBoneParent(bone)
        local children = ent:GetChildBones(bone)
        if children then
            for i = 1, #children do visit(children[i]) end
        end
    end
    for _, name in ipairs(LRS.ArmRootBones) do
        local bone = ent:LookupBone(name)
        if bone and bone >= 0 and ent:GetBoneParent(bone) >= 0 then
            visit(bone)
        end
    end

    -- Neutral pose parameters (forward movement, no aim offset).
    local poseParams = {}
    for i = 0, ent:GetNumPoseParameters() - 1 do
        local name = ent:GetPoseParameterName(i)
        local value = 0
        if name == "move_x" then value = 1 end
        poseParams[#poseParams + 1] = { name, value }
    end

    s = { ent = ent, order = order, parents = parents, poseParams = poseParams }
    Samplers[mdl] = s
    return s
end

-- Pose the sampler and return parent-relative transforms of the arm chain.
local function SampleArms(s, seq, cycle, out)
    local ent = s.ent
    ent:SetSequence(seq)
    ent:SetCycle(cycle)
    for i = 1, #s.poseParams do
        local p = s.poseParams[i]
        ent:SetPoseParameter(p[1], p[2])
    end
    ent:InvalidateBoneCache()
    ent:SetupBones()

    local order, parents = s.order, s.parents
    for i = 1, #order do
        local bone = order[i]
        local mb = ent:GetBoneMatrix(bone)
        local mp = ent:GetBoneMatrix(parents[bone])
        local t = out[bone]
        if mb and mp then
            local lp, la = WorldToLocal(mb:GetTranslation(), mb:GetAngles(), mp:GetTranslation(), mp:GetAngles())
            if not t then
                t = {}
                out[bone] = t
            end
            t.pos, t.ang = lp, la
        elseif t then
            t.pos = nil
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Bone callback: blend the sampled arms onto the player
---------------------------------------------------------------------------

local function BlendAngle(a, b, w)
    if w >= 1 then return b end
    local f = LerpVector(w, a:Forward(), b:Forward())
    local u = LerpVector(w, a:Up(), b:Up())
    if f:LengthSqr() < 1e-6 or u:LengthSqr() < 1e-6 then
        return w < 0.5 and a or b
    end
    f:Normalize()
    u:Normalize()
    return f:AngleEx(u)
end

local origCache = {}
local newCache = {}

local function BuildBones(ply)
    local st = States[ply]
    if not st or st.weight <= 0 or not st.sampler or st.model ~= ply:GetModel() then return end

    local w = st.applied
    local s = st.sampler
    local order, parents, locals = s.order, s.parents, st.locals
    if w <= 0 or #order == 0 then return end

    -- Read the animated pose before anything is changed.
    for i = 1, #order do
        local bone = order[i]
        origCache[bone] = ply:GetBoneMatrix(bone)
        newCache[bone] = nil
    end

    for i = 1, #order do
        local bone = order[i]
        local t = locals[bone]
        local ob = origCache[bone]
        local parent = parents[bone]
        local op = origCache[parent] or ply:GetBoneMatrix(parent)

        if ob and op and t and t.pos then
            local np = newCache[parent] or op
            local scale = op:GetScale().x
            if scale <= 0 then scale = 1 end

            local olp, ola = WorldToLocal(ob:GetTranslation(), ob:GetAngles(), op:GetTranslation(), op:GetAngles())
            olp:Div(scale)

            local lp = LerpVector(w, olp, t.pos)
            local la = BlendAngle(ola, t.ang, w)
            lp:Mul(scale)
            local wp, wa = LocalToWorld(lp, la, np:GetTranslation(), np:GetAngles())

            local m = Matrix()
            m:SetAngles(wa)
            local bs = ob:GetScale()
            if bs.x ~= 1 or bs.y ~= 1 or bs.z ~= 1 then m:Scale(bs) end
            m:SetTranslation(wp)

            ply:SetBoneMatrix(bone, m)
            newCache[bone] = m
        elseif ob and newCache[parent] and op then
            -- No sample for this bone: keep it rigidly attached to its moved parent.
            local lp, la = WorldToLocal(ob:GetTranslation(), ob:GetAngles(), op:GetTranslation(), op:GetAngles())
            local wp, wa = LocalToWorld(lp, la, newCache[parent]:GetTranslation(), newCache[parent]:GetAngles())
            local m = Matrix()
            m:SetAngles(wa)
            local bs = ob:GetScale()
            if bs.x ~= 1 or bs.y ~= 1 or bs.z ~= 1 then m:Scale(bs) end
            m:SetTranslation(wp)
            ply:SetBoneMatrix(bone, m)
            newCache[bone] = m
        end
    end

    for i = 1, #order do
        local bone = order[i]
        origCache[bone] = nil
        newCache[bone] = nil
    end
end

local function EnsureCallback(ply)
    if ply.LRS_CallbackId then return end
    ply.LRS_CallbackId = ply:AddCallback("BuildBonePositions", BuildBones)
end

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------

local function SmoothStep(x)
    return x * x * (3 - 2 * x)
end

local function IsLocalAimingRTP(ply)
    if not cl_rtpaim:GetBool() or ply ~= LocalPlayer() then return false end
    return RTP and RTP.State and RTP.State.IsAiming or false
end

local function ShouldSample(ply)
    if ply ~= LocalPlayer() then return true end
    return ply:ShouldDrawLocalPlayer()
end

local iterator = player.Iterator or function() return ipairs(player.GetAll()) end

hook.Add("Think", "LowReadySprint_Update", function()
    local dt = FrameTime()
    local active = cv.enabled:GetBool() and cl_enabled:GetBool()
    local strength = math_Clamp(cl_strength:GetFloat(), 0, 1)
    local inRate = 1 / math.max(cl_blendin:GetFloat(), 0.01)
    local outRate = 1 / math.max(cl_blendout:GetFloat(), 0.01)

    for _, ply in iterator() do
        if IsValid(ply) then
            local st = States[ply]
            local alive = ply:Alive() and not ply:IsDormant()

            local wantSeq = -1
            if active and alive and LRS.IsLowered(ply) and not IsLocalAimingRTP(ply) then
                wantSeq = LRS.GetSequence(ply)
            end

            if wantSeq >= 0 or (st and st.weight > 0) then
                if not st then
                    st = { weight = 0, applied = 0, seq = -1, locals = {} }
                    States[ply] = st
                end

                local target = 0
                if wantSeq >= 0 then
                    if st.seq == wantSeq or st.weight <= 0 then
                        st.seq = wantSeq
                        target = 1
                    end
                    -- else: weapon type changed mid-sprint, raise first then lower again
                end

                -- Model changed: drop the old sampler, start fresh.
                local mdl = ply:GetModel()
                if st.model ~= mdl then
                    st.model = mdl
                    st.sampler = nil
                    st.locals = {}
                    st.weight = 0
                end

                local rate = target > st.weight and inRate or outRate
                st.weight = math_Approach(st.weight, target, rate * dt)
                st.applied = SmoothStep(st.weight) * strength

                if st.weight > 0 and st.seq >= 0 and ShouldSample(ply) then
                    st.sampler = st.sampler or GetSampler(mdl)
                    if st.sampler then
                        local cycle
                        if cl_synccycle:GetBool() then
                            cycle = ply:GetCycle()
                        else
                            cycle = (CurTime() * 1.2) % 1
                        end
                        SampleArms(st.sampler, st.seq, cycle, st.locals)
                        EnsureCallback(ply)
                    end
                end

                if st.weight <= 0 and wantSeq < 0 then
                    st.seq = -1
                end
            end
        end
    end
end)

hook.Add("ShutDown", "LowReadySprint_Cleanup", RemoveAll)

---------------------------------------------------------------------------
-- Debug helper
---------------------------------------------------------------------------

concommand.Add("lrs_debug", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    local wep = ply:GetActiveWeapon()
    local holdtype = IsValid(wep) and (wep.LowReadySprintHoldType or wep:GetHoldType()) or "none"
    local seq = LRS.GetSequence(ply)
    local st = States[ply]
    print(string.format("[Low Ready Sprint] model=%s weapon=%s holdtype=%s sequence=%s (%d) lowered=%s weight=%.2f",
        ply:GetModel(),
        IsValid(wep) and wep:GetClass() or "none",
        tostring(holdtype),
        seq >= 0 and ply:GetSequenceName(seq) or "none", seq,
        tostring(LRS.IsLowered(ply)),
        st and st.weight or 0))
    if st and st.sampler then
        print("  arm bones overridden: " .. #st.sampler.order)
    end
end)
