-- Low Ready Sprint - shared sprint detection
--
-- The server decides whether a player is "low ready sprinting" and networks
-- it with an NW2 bool so everyone sees it. The local player runs the same
-- check inside prediction, so their own animation reacts with no delay.

local LRS = LowReadySprint

local SV_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

LRS.CVars = LRS.CVars or {}
local cv = LRS.CVars

cv.enabled = CreateConVar("lrs_enabled", "1", SV_FLAGS,
    "Enable low ready weapon animations while sprinting.", 0, 1)
cv.forwardOnly = CreateConVar("lrs_forward_only", "1", SV_FLAGS,
    "Only lower the weapon when sprinting forwards (W held, moving roughly forward).", 0, 1)
cv.attackDelay = CreateConVar("lrs_attack_delay", "0.5", SV_FLAGS,
    "Seconds the weapon stays raised after primary/secondary attack.", 0, 5)
cv.reloadDelay = CreateConVar("lrs_reload_delay", "1.5", SV_FLAGS,
    "Seconds the weapon stays raised after pressing reload.", 0, 5)

local NW_KEY = "LRS_Lowered"

local IN_ATTACK, IN_ATTACK2, IN_RELOAD, IN_SPEED, IN_DUCK =
    IN_ATTACK, IN_ATTACK2, IN_RELOAD, IN_SPEED, IN_DUCK

-- Returns true when the player should carry their weapon at low ready.
function LRS.ComputeLowered(ply, mv)
    if not cv.enabled:GetBool() then return false end
    if not ply:Alive() or ply:InVehicle() then return false end
    if ply:GetMoveType() ~= MOVETYPE_WALK then return false end
    if not ply:IsOnGround() or ply:WaterLevel() >= 2 then return false end
    if not mv:KeyDown(IN_SPEED) then return false end
    if mv:KeyDown(IN_DUCK) or ply:Crouching() then return false end

    local now = CurTime()
    if ply.LRS_LastAttack and now - ply.LRS_LastAttack < cv.attackDelay:GetFloat() then return false end
    if ply.LRS_LastReload and now - ply.LRS_LastReload < cv.reloadDelay:GetFloat() then return false end

    -- Must actually be going faster than walking (sprint key alone isn't enough).
    local vel = mv:GetVelocity()
    vel.z = 0
    local speed = vel:Length()
    local threshold = math.min(ply:GetWalkSpeed() * 1.05, ply:GetRunSpeed() * 0.9)
    if speed < threshold then return false end

    if cv.forwardOnly:GetBool() then
        if mv:GetForwardSpeed() <= 0 then return false end
        local fwd = mv:GetMoveAngles():Forward()
        fwd.z = 0
        fwd:Normalize()
        -- within ~60 degrees of where the player is facing
        if fwd:Dot(vel) / speed < 0.5 then return false end
    end

    local override = hook.Run("LowReadySprint_ShouldLower", ply)
    if override ~= nil then return override == true end

    return true
end

hook.Add("SetupMove", "LowReadySprint_Detect", function(ply, mv)
    -- Attack/reload timestamps are tracked even while not sprinting, so
    -- "shoot then start sprinting" still keeps the weapon up briefly.
    if mv:KeyDown(IN_ATTACK) or mv:KeyDown(IN_ATTACK2) then
        ply.LRS_LastAttack = CurTime()
    end
    if mv:KeyDown(IN_RELOAD) then
        ply.LRS_LastReload = CurTime()
    end

    local lowered = LRS.ComputeLowered(ply, mv)

    if SERVER then
        if ply:GetNW2Bool(NW_KEY, false) ~= lowered then
            ply:SetNW2Bool(NW_KEY, lowered)
        end
    elseif IsFirstTimePredicted() then
        ply.LRS_PredictedLowered = lowered
    end
end)

-- True if the player is currently at low ready (predicted for the local player).
function LRS.IsLowered(ply)
    if CLIENT and ply == LocalPlayer() and ply.LRS_PredictedLowered ~= nil then
        return ply.LRS_PredictedLowered
    end
    return ply:GetNW2Bool(NW_KEY, false)
end
