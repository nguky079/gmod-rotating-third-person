require("busted.runner")()
local spy = require("luassert.spy")

describe("Rotating Third Person Autorun Logic", function()

    local hooks = {}

    before_each(function()
        -- Reload mocks clean
        require("spec.helpers.gmod_mocks")

        -- Intercept hook.Add to test our functions directly
        _G.hook.Add = spy.new(function(event, name, callback)
            hooks[event] = callback
        end)

        -- Reset mocks that individual tests override (require() caches the helper module)
        _G.util.TraceLine = function(data) return { HitPos = data.endpos, Hit = false } end
        _G.ents.FindInSphere = function() return {} end
        _G.hook.Run = function() end

        -- Clear RTP global
        _G.RTP = nil

        -- Load config manually since include is mocked
        dofile("lua/includes/rotating_third_person_config.lua")

        -- Load the main file bypassing SERVER checks
        _G.SERVER = false
        dofile("lua/autorun/rotating_third_person.lua")

        -- Start with Addon Enabled
        _G.RTP_VARS.ENABLED.value = "1"
        _G.RTP_VARS.TRANSITION_SPEED.value = "0"
        _G.RTP_VARS.BLOCK_ATTACK2.value = "0"
    end)

    it("should initialize state on first CalcView", function()
        assert.is_false(RTP.State.Initialized)

        -- Call CalcView
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90)

        assert.is_true(RTP.State.Initialized)
        assert.are.equal(75, RTP.State.CameraFOV)
    end)

    it("should auto-disable third person when aiming (Hybrid Mode)", function()
        -- Load smart scope
        _G.RTP_VARS.SMART_SCOPE.value = "1"
        local ply = LocalPlayer()

        -- Simulate aiming
        RTP.State.IsAiming = true

        local view = hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90)

        -- If it returns nil, the hook yielded to first person
        assert.is_nil(view)

        -- Simulate not aiming
        RTP.State.IsAiming = false

        local view2 = hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90)

        -- Should return view
        assert.is_not_nil(view2)
    end)

    it("should apply mouse rotation to camera", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        local cmd = {
            SetViewAngles = spy.new(function() end),
            GetViewAngles = function() return Angle(0,0,0) end
        }

        -- Move mouse right and down.
        hooks["InputMouseApply"](cmd, 100, 50, Angle(0, 0, 0))

        -- Pitch should clamp between -89 and 89
        assert.is_true(RTP.State.CameraAngles.pitch > 0)
        assert.is_true(RTP.State.CameraAngles.yaw < 0)
    end)

    it("should support invert Y axis", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.INVERT_Y.value = "1"

        local cmd = {
            SetViewAngles = spy.new(function() end),
            GetViewAngles = function() return Angle(0,0,0) end
        }

        local startPitch = RTP.State.CameraAngles.pitch
        -- Move mouse down (50)
        hooks["InputMouseApply"](cmd, 0, 50, Angle(0, 0, 0))

        -- Pitch should decrease due to inversion
        assert.is_true(RTP.State.CameraAngles.pitch < startPitch)
    end)

    it("should scale mouse input according to player ConVar settings", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        -- Force known starting angles and FOV
        RTP.State.CameraAngles = Angle(0, 0, 0)
        RTP.State.CameraFOV = 90

        local cmd = {
            SetViewAngles = spy.new(function() end),
            GetViewAngles = function() return Angle(0,0,0) end
        }

        _G.RTP_VARS.SENS_MULTIPLIER.value = "2.0"

        -- With mouse x=100, y=100
        -- deltaX = 100 * 0.022 (m_yaw) * 2.0 (mult) * 1 (fovScale) = 4.4
        -- deltaY = 100 * 0.022 (m_pitch) * 2.0 (mult) * 1 (fovScale) = 4.4
        hooks["InputMouseApply"](cmd, 100, 100, Angle(0, 0, 0))

        assert.is_true(math.abs(RTP.State.CameraAngles.yaw - (-4.4)) < 0.01)
        assert.is_true(math.abs(RTP.State.CameraAngles.pitch - 4.4) < 0.01)
    end)

    it("should correct movement vectors during CreateMove", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        local cmd = {
            GetForwardMove = function() return 400 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            SetViewAngles = spy.new(function() end),
            KeyDown = function() return false end
        }

        RTP.State.CameraAngles = Angle(0, 90, 0) -- Looking right

        hooks["CreateMove"](cmd)

        assert.spy(cmd.SetForwardMove).was.called()
        assert.spy(cmd.SetSideMove).was.called()
    end)

    it("should smoothly rotate player model towards camera when aiming", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.AIM_ROT_SPEED.value = "10"
        RTP.State.IsAiming = true

        local cmd = {
            GetForwardMove = function() return 0 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            KeyDown = function() return false end,
            SetViewAngles = spy.new(function() end)
        }

        RTP.State.CameraAngles = Angle(0, 90, 0)
        RTP.State.PlayerAngles = Angle(0, 0, 0)

        hooks["CreateMove"](cmd)

        -- 0.016 * 10 * 0.75 = 0.12 (12%)
        -- 12% of 90 degrees = 10.8 degrees
        assert.is_true(RTP.State.PlayerAngles.yaw > 10.7)
        assert.is_true(RTP.State.PlayerAngles.yaw < 10.9)
        assert.spy(cmd.SetViewAngles).was.called_with(cmd, RTP.State.PlayerAngles)
    end)

    it("should block IN_ATTACK2 when aim button and +attack2 bind are the same", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.AIM_BUTTON.value = "108" -- Mock returns MOUSE2
        _G.RTP_VARS.SMART_SCOPE.value = "1" -- Enable Hybrid Mode to verify attack blocking still works
        _G.RTP_VARS.BLOCK_ATTACK2.value = "1" -- Enable blocking explicitly
        _G.IN_ATTACK2 = 2048

        _G.input.LookupBinding = function(bind) return bind == "+attack2" and "mouse2" or nil end
        _G.input.IsButtonDown = function(btn) return btn == 108 end

        local cmd = {
            GetForwardMove = function() return 0 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            KeyDown = spy.new(function(self, key) return key == _G.IN_ATTACK2 end),
            RemoveKey = spy.new(function() end),
            SetViewAngles = spy.new(function() end)
        }

        hooks["CreateMove"](cmd)

        assert.spy(cmd.RemoveKey).was.called_with(cmd, _G.IN_ATTACK2)
    end)

    it("should NOT block IN_ATTACK2 when rtp_block_attack2_on_aim is 0", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.AIM_BUTTON.value = "108" -- Mock returns MOUSE2
        _G.RTP_VARS.BLOCK_ATTACK2.value = "0"
        _G.IN_ATTACK2 = 2048

        _G.input.LookupBinding = function(bind) return bind == "+attack2" and "mouse2" or nil end
        _G.input.IsButtonDown = function(btn) return btn == 108 end

        local cmd = {
            GetForwardMove = function() return 0 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            KeyDown = spy.new(function(self, key) return key == _G.IN_ATTACK2 end),
            RemoveKey = spy.new(function() end),
            SetViewAngles = spy.new(function() end)
        }

        hooks["CreateMove"](cmd)

        assert.spy(cmd.RemoveKey).was_not.called()
    end)

    it("should NOT block IN_ATTACK2 when aim button and +attack2 bind are different", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.AIM_BUTTON.value = "108" -- Mock returns MOUSE2
        _G.IN_ATTACK2 = 2048

        _G.input.LookupBinding = function(bind) return bind == "+attack2" and "z" or nil end
        _G.input.IsButtonDown = function(btn) return btn == 108 end

        local cmd = {
            GetForwardMove = function() return 0 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            KeyDown = spy.new(function(self, key) return key == _G.IN_ATTACK2 end),
            RemoveKey = spy.new(function() end),
            SetViewAngles = spy.new(function() end)
        }

        hooks["CreateMove"](cmd)

        assert.spy(cmd.RemoveKey).was_not.called()
    end)

    it("should match pitch and yaw to camera angles in classic movement mode", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.DISABLE_ROT_WHEN_MOVE.value = "1"

        local cmd = {
            GetForwardMove = function() return 400 end,
            GetSideMove = function() return 0 end,
            SetForwardMove = spy.new(function() end),
            SetSideMove = spy.new(function() end),
            KeyDown = function() return false end
        }

        RTP.State.CameraAngles = Angle(45, 90, 0) -- Pitch 45, Yaw 90
        RTP.State.PlayerAngles = Angle(0, 0, 0)

        hooks["CreateMove"](cmd)

        assert.are.equal(45, RTP.State.PlayerAngles.pitch)
        -- Not asserting Sets since they are skipped in classic mode
    end)

    it("should apply FOV zoom when aiming", function()
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90) -- init

        _G.RTP_VARS.CAM_FOV.value = "90"
        _G.RTP_VARS.ZOOM_FOV.value = "20"

        -- Enable aim
        RTP.State.IsAiming = true

        hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90)

        -- Target FOV should be 90 - 20 = 70.
        -- Due to lerp, we just check if CameraFOV decreased below the 90 start
        assert.is_true(RTP.State.CameraFOV < 90)
    end)

    it("should hide default crosshair when trace crosshair is enabled", function()
        _G.RTP_VARS.TRACE_CROSSHAIR.value = "1"

        local shouldDraw = hooks["HUDShouldDraw"]("CHudCrosshair")
        assert.is_false(shouldDraw)
    end)

    it("should hide default crosshair when trace is disabled but hide setting is active outside of aiming", function()
        _G.RTP_VARS.TRACE_CROSSHAIR.value = "0"
        _G.RTP_VARS.HIDE_CROSSHAIR.value = "1"
        RTP.State.IsAiming = false

        local shouldDraw = hooks["HUDShouldDraw"]("CHudCrosshair")
        assert.is_false(shouldDraw)
    end)

    it("should draw custom trace crosshair when enabled", function()
        _G.RTP_VARS.TRACE_CROSSHAIR.value = "1"
        _G.RTP_VARS.HIDE_CROSSHAIR.value = "0"

        _G.surface = _G.surface or {}
        _G.surface.SetDrawColor = spy.new(function() end)
        _G.surface.DrawLine = spy.new(function() end)

        _G.util = _G.util or {}
        _G.util.TraceLine = function()
            return { HitPos = { ToScreen = function() return {x=100, y=100} end } }
        end

        local ply = LocalPlayer()
        ply.GetShootPos = function() return Vector(0,0,0) end
        ply.GetAimVector = function() return Vector(1,0,0) end

        hooks["HUDPaint"]()

        assert.spy(_G.surface.SetDrawColor).was.called_with(255, 230, 0, 240)
        assert.spy(_G.surface.DrawLine).was.called(4)
    end)

    it("should drop camera height by CROUCH_DROP relative to standing base when crouching", function()
        local ply = LocalPlayer()
        ply.Crouching = function() return true end
        ply.GetCurrentViewOffset = function() return Vector(0, 0, 28) end -- dropped eye height

        _G.RTP_VARS.CAM_FORWARD.value = "0"
        _G.RTP_VARS.CAM_RIGHT.value = "0"
        _G.RTP_VARS.CAM_UP.value = "0"
        _G.RTP_VARS.CROUCH_DROP.value = "20"

        RTP.State.CurrentCamUp = 0
        RTP.State.CameraAngles = Angle(0,0,0)

        local view = hooks["CalcView"](ply, Vector(0,0,28), Angle(0,0,0), 90)

        -- Base origin should be corrected to 64, then it should lerp down from 0 to -20
        -- New camUp after 1 frame (~0.16 lerp factor) is around -3.2
        -- 64 + (-3.2) = 60.8
        assert.is_true(view.origin.z < 64)
        assert.is_true(view.origin.z > 28)
    end)

    it("should smoothly transition camera origin and FOV when TRANSITION_SPEED > 0", function()
        -- Init completely
        local ply = LocalPlayer()
        hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)

        -- Enable smoothing by setting speed > 0
        _G.RTP_VARS.TRANSITION_SPEED.value = "2.0"


        -- Default starts at Progress 1 (Fully third person)
        assert.are.equal(1, RTP.State.TransitionProgress)

        -- Change state to inactive to trigger transition to first person
        _G.RTP_VARS.ENABLED.value = "0"

        -- Run one frame
        local view = hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)

        -- 1.0 - (0.016 * 2.0) = 0.968
        assert.is_true(RTP.State.TransitionProgress < 1.0)
        assert.is_true(RTP.State.TransitionProgress > 0.0)
        assert.is_not_nil(view)


        -- Origin and fov should be interpolated
        assert.is_true(view.fov > 75)
        assert.is_true(view.fov < 90)


        -- Angle should also be interpolated properly
        assert.is_not_nil(view.angles)
    end)
    describe("over-the-shoulder aiming", function()
        local function frame(ply)
            return hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)
        end

        before_each(function()
            _G.RTP_VARS.CAM_FORWARD.value = "50"
            _G.RTP_VARS.CAM_RIGHT.value = "20"
            _G.RTP_VARS.CAM_UP.value = "0"
            _G.RTP_VARS.AIM_CAM_FORWARD.value = "30"
            _G.RTP_VARS.AIM_CAM_RIGHT.value = "28"
            _G.RTP_VARS.AIM_CAM_UP.value = "0"
            _G.RTP_VARS.AIM_TRANSITION_SPEED.value = "0"
        end)

        it("should use the regular offset when not aiming", function()
            local ply = LocalPlayer()
            frame(ply) -- init
            local view = frame(ply)

            -- Mock Forward = (1,0,0), Right = (0,-1,0)
            assert.are.equal(-50, view.origin.x)
            assert.are.equal(-20, view.origin.y)
        end)

        it("should move the camera to the shoulder offset when aiming", function()
            local ply = LocalPlayer()
            frame(ply) -- init
            RTP.State.IsAiming = true
            local view = frame(ply)

            assert.are.equal(1, RTP.State.AimBlend)
            assert.are.equal(-30, view.origin.x)
            assert.are.equal(-28, view.origin.y)
        end)

        it("should transition smoothly to the shoulder when a transition speed is set", function()
            _G.RTP_VARS.AIM_TRANSITION_SPEED.value = "5"
            local ply = LocalPlayer()
            frame(ply) -- init
            RTP.State.IsAiming = true
            local view = frame(ply)

            assert.is_true(RTP.State.AimBlend > 0 and RTP.State.AimBlend < 1)
            assert.is_true(view.origin.x < -30 and view.origin.x > -50)
            assert.is_true(view.origin.y < -20 and view.origin.y > -28)

            -- Run enough frames to finish the transition
            for _ = 1, 30 do view = frame(ply) end
            assert.are.equal(1, RTP.State.AimBlend)
            assert.is_true(math.abs(view.origin.x + 30) < 0.001)

            -- And back again when aiming stops
            RTP.State.IsAiming = false
            frame(ply)
            assert.is_true(RTP.State.AimBlend < 1)
        end)

        it("should mirror the shoulder offset to the left shoulder", function()
            _G.RTP_VARS.CAM_RIGHT.value = "-20"
            local ply = LocalPlayer()
            frame(ply) -- init
            RTP.State.IsAiming = true
            local view = frame(ply)

            assert.are.equal(28, view.origin.y)
        end)

        it("should keep the regular offset when shoulder aiming is disabled", function()
            _G.RTP_VARS.AIM_SHOULDER.value = "0"
            local ply = LocalPlayer()
            frame(ply) -- init
            RTP.State.IsAiming = true
            local view = frame(ply)

            assert.are.equal(-50, view.origin.x)
            assert.are.equal(-20, view.origin.y)
        end)

        it("should converge the aim on the point under the crosshair", function()
            local ply = LocalPlayer()
            frame(ply) -- init
            RTP.State.IsAiming = true
            frame(ply)

            assert.is_not_nil(RTP.State.AimTargetAngles)

            RTP.State.IsAiming = false
            frame(ply)
            assert.is_nil(RTP.State.AimTargetAngles)
        end)
    end)

    describe("classic mode while moving", function()
        local function makeCmd(forward)
            return {
                GetForwardMove = function() return forward end,
                GetSideMove = function() return 0 end,
                SetForwardMove = spy.new(function() end),
                SetSideMove = spy.new(function() end),
                SetViewAngles = spy.new(function() end),
                KeyDown = function() return false end
            }
        end

        before_each(function()
            hooks["CalcView"](LocalPlayer(), Vector(0,0,0), Angle(0,0,0), 90) -- init
            _G.RTP_VARS.CLASSIC_WHEN_MOVING.value = "1"
            _G.RTP_VARS.HEAD_LOOK.value = "0"
        end)

        it("should lock the player to the camera direction while moving", function()
            RTP.State.CameraAngles = Angle(30, 90, 0)
            RTP.State.PlayerAngles = Angle(0, 0, 0)

            local cmd = makeCmd(400)
            hooks["CreateMove"](cmd)

            assert.are.equal(90, RTP.State.PlayerAngles.yaw)
            assert.are.equal(30, RTP.State.PlayerAngles.pitch)
            assert.spy(cmd.SetViewAngles).was.called()
            assert.spy(cmd.SetForwardMove).was.called()
            assert.is_true(RTP.State.IsMoving)
        end)

        it("should let the camera orbit freely while idle", function()
            RTP.State.CameraAngles = Angle(30, 90, 0)
            RTP.State.PlayerAngles = Angle(0, 0, 0)

            local cmd = makeCmd(0)
            hooks["CreateMove"](cmd)

            assert.are.equal(0, RTP.State.PlayerAngles.yaw)
            assert.are.equal(0, RTP.State.PlayerAngles.pitch)
            assert.spy(cmd.SetForwardMove).was_not.called()
            assert.is_false(RTP.State.IsMoving)
        end)
    end)

    describe("head look-at", function()
        local manipSpy
        local ply

        local function makeEnt(opts)
            return {
                GetNoDraw = function() return false end,
                IsPlayer = function() return opts.player or false end,
                Alive = function() return true end,
                IsNPC = function() return opts.npc or false end,
                IsNextBot = function() return false end,
                IsWeapon = function() return opts.weapon or false end,
                GetOwner = function() return opts.owner end,
                GetClass = function() return opts.class or "prop_physics" end,
                EyePos = function() return opts.pos end,
                WorldSpaceCenter = function() return opts.pos end
            }
        end

        before_each(function()
            hooks["CalcView"](LocalPlayer(), Vector(0,0,0), Angle(0,0,0), 90) -- init

            manipSpy = spy.new(function() end)
            ply = LocalPlayer()
            ply.LookupBone = function() return 6 end
            ply.GetBoneMatrix = function()
                return { GetAngles = function() return Angle(0, 0, 0) end }
            end
            ply.ManipulateBoneAngles = manipSpy

            _G.RTP_VARS.HEAD_LOOK.value = "1"
            _G.RTP_VARS.HEAD_LOOK_INTERACT.value = "1"
            _G.RTP_VARS.HEAD_LOOK_SPEED.value = "0" -- instant for tests
            RTP.State.IsMoving = true
            RTP.State.IsAiming = false
            RTP.State.NextLookScan = 0
            RTP.State.PlayerAngles = Angle(0, 0, 0)
            RTP.State.CameraAngles = Angle(0, 0, 0)
        end)

        it("should classify interactables", function()
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ npc = true })))
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ player = true })))
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ class = "func_button" })))
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ class = "item_healthkit" })))
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ weapon = true, class = "weapon_pistol" })))
            assert.is_false(RTP.IsLookInteractable(ply, makeEnt({ weapon = true, owner = {} })))
            assert.is_false(RTP.IsLookInteractable(ply, makeEnt({ class = "prop_physics" })))
            assert.is_false(RTP.IsLookInteractable(ply, ply))
            assert.is_false(RTP.IsLookInteractable(ply, nil))
        end)

        it("should let other addons override the interactable check", function()
            _G.hook.Run = function(event, p, ent)
                if event == "RTP_ShouldLookAt" then return true end
            end
            assert.is_true(RTP.IsLookInteractable(ply, makeEnt({ class = "prop_physics" })))
        end)

        it("should turn the head towards the camera direction while moving", function()
            RTP.State.CameraAngles = Angle(0, 30, 0)
            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(30, RTP.State.HeadLookYaw)
            assert.spy(manipSpy).was.called()
            assert.is_true(RTP.State.HeadManipActive)
        end)

        it("should clamp the head turn to the max angle", function()
            _G.RTP_VARS.HEAD_LOOK_MAX_ANGLE.value = "40"
            RTP.State.CameraAngles = Angle(0, 90, 0)
            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(40, RTP.State.HeadLookYaw)
        end)

        it("should not twist the head towards targets behind the player", function()
            RTP.State.CameraAngles = Angle(0, 170, 0)
            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(0, RTP.State.HeadLookYaw)
        end)

        it("should prefer a nearby interactable over the camera direction", function()
            local npc = makeEnt({ npc = true, pos = Vector(100, 50, 64) })
            _G.ents.FindInSphere = function() return { npc } end

            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(npc, RTP.State.LookEntity)
            assert.is_true(RTP.State.HeadLookYaw > 20 and RTP.State.HeadLookYaw < 30)
        end)

        it("should ignore interactables blocked by world geometry", function()
            local npc = makeEnt({ npc = true, pos = Vector(100, 50, 64) })
            _G.ents.FindInSphere = function() return { npc } end
            _G.util.TraceLine = function(data) return { HitPos = data.endpos, Hit = true } end

            RTP.UpdateHeadLook(ply, 0.016)

            assert.is_nil(RTP.State.LookEntity)
        end)

        it("should relax the head when the player stops moving", function()
            RTP.State.CameraAngles = Angle(0, 30, 0)
            RTP.UpdateHeadLook(ply, 0.016)
            assert.is_true(RTP.State.HeadManipActive)

            RTP.State.IsMoving = false
            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(0, RTP.State.HeadLookYaw)
            assert.is_false(RTP.State.HeadManipActive)
            assert.spy(manipSpy).was.called(2)
        end)

        it("should not move the head when disabled", function()
            _G.RTP_VARS.HEAD_LOOK.value = "0"
            RTP.State.CameraAngles = Angle(0, 30, 0)
            RTP.UpdateHeadLook(ply, 0.016)

            assert.are.equal(0, RTP.State.HeadLookYaw)
            assert.spy(manipSpy).was_not.called()
        end)
    end)
    describe("first-person recoil on the third-person camera", function()
        it("should add engine view punch to the camera angles", function()
            local ply = LocalPlayer()
            hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90) -- init
            RTP.State.CameraAngles = Angle(10, 45, 0)
            ply.GetViewPunchAngles = function() return Angle(-3, 1, 0) end

            local view = hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)

            assert.are.equal(7, view.angles.pitch)
            assert.are.equal(46, view.angles.yaw)
            -- The kick must not leak into the persistent camera angles
            assert.are.equal(10, RTP.State.CameraAngles.pitch)
        end)

        it("should add weapon CalcView kick and respect the scale", function()
            local ply = LocalPlayer()
            hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90) -- init
            RTP.State.CameraAngles = Angle(0, 0, 0)
            _G.RTP_VARS.RECOIL_SCALE.value = "0.5"
            ply.GetActiveWeapon = function()
                return {
                    CalcView = function(self, p, pos, ang, fov)
                        return pos, Angle(ang.pitch - 4, ang.yaw, ang.roll + 2), fov
                    end
                }
            end

            local view = hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)

            assert.are.equal(-2, view.angles.pitch)
            assert.are.equal(1, view.angles.roll)
        end)

        it("should clamp extreme weapon view changes", function()
            local ply = LocalPlayer()
            ply.GetViewPunchAngles = function() return Angle(-90, 0, 0) end
            local kick = RTP.GetViewKick(ply, Vector(0,0,0), Angle(0,0,0), 90)
            assert.are.equal(-20, kick.pitch)
        end)

        it("should survive a weapon CalcView that errors", function()
            local ply = LocalPlayer()
            ply.GetActiveWeapon = function() return { CalcView = function() error("boom") end } end
            local kick = RTP.GetViewKick(ply, Vector(0,0,0), Angle(0,0,0), 90)
            assert.are.equal(0, kick.pitch)
        end)

        it("should get kick from weapons that skip CalcView in third person (ARC9 style)", function()
            local shouldDrawCalls = 0
            _G.PlayerMeta.ShouldDrawLocalPlayer = function()
                shouldDrawCalls = shouldDrawCalls + 1
                return true
            end
            local ply = setmetatable(LocalPlayer(), { __index = _G.PlayerMeta })
            local wep = {
                CalcView = function(self, p, pos, ang, fov)
                    if p:ShouldDrawLocalPlayer() then return end
                    return pos, Angle(ang.pitch - 3, ang.yaw, ang.roll), fov
                end
            }
            ply.GetActiveWeapon = function() return wep end

            local kick = RTP.GetViewKick(ply, Vector(0,0,0), Angle(0,0,0), 90)

            assert.are.equal(-3, kick.pitch)
            -- The original method must be restored afterwards
            assert.is_true(ply:ShouldDrawLocalPlayer())
            _G.PlayerMeta.ShouldDrawLocalPlayer = nil
        end)

        it("should ignore stale ARC9 viewmodel camera motion but keep recoil", function()
            local ply = LocalPlayer()
            local stale = Angle(8, 0, 0)
            local wep = {
                ARC9 = true,
                StoredVMAngles = stale,
                ViewModelBobVelocity = 300,
                CalcView = function(self, p, pos, ang, fov)
                    local vm = self.StoredVMAngles or Angle(0, 0, 0)
                    local bob = self.ViewModelBobVelocity > 0 and 5 or 0
                    return pos, Angle(ang.pitch - 2 + vm.pitch, ang.yaw + bob, ang.roll), fov
                end
            }
            ply.GetActiveWeapon = function() return wep end

            local kick = RTP.GetViewKick(ply, Vector(0,0,0), Angle(0,0,0), 90)

            assert.are.equal(-2, kick.pitch)
            assert.are.equal(0, kick.yaw)
            assert.are.equal(stale, wep.StoredVMAngles)
            assert.are.equal(300, wep.ViewModelBobVelocity)
        end)

        it("should restore ShouldDrawLocalPlayer even if the weapon CalcView errors", function()
            local original = function() return true end
            _G.PlayerMeta.ShouldDrawLocalPlayer = original
            local ply = LocalPlayer()
            ply.GetActiveWeapon = function() return { CalcView = function() error("boom") end } end

            RTP.GetViewKick(ply, Vector(0,0,0), Angle(0,0,0), 90)

            assert.are.equal(original, _G.PlayerMeta.ShouldDrawLocalPlayer)
            _G.PlayerMeta.ShouldDrawLocalPlayer = nil
        end)

        it("should not apply recoil when disabled", function()
            local ply = LocalPlayer()
            hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90) -- init
            RTP.State.CameraAngles = Angle(0, 0, 0)
            _G.RTP_VARS.RECOIL.value = "0"
            ply.GetViewPunchAngles = function() return Angle(-3, 0, 0) end

            local view = hooks["CalcView"](ply, Vector(0,0,64), Angle(0,0,0), 90)
            assert.are.equal(0, view.angles.pitch)
        end)
    end)

    describe("low health crosshair shake", function()
        local function plyWithHealth(hp)
            local ply = LocalPlayer()
            ply.Health = function() return hp end
            return ply
        end

        it("should not shake at healthy levels", function()
            local x, y = RTP.GetCrosshairShake(plyWithHealth(80), 1.23)
            assert.are.equal(0, x)
            assert.are.equal(0, y)
        end)

        it("should shake below the threshold, stronger at lower health", function()
            local maxAt = function(hp)
                local m = 0
                for i = 1, 200 do
                    local x, y = RTP.GetCrosshairShake(plyWithHealth(hp), i * 0.037)
                    m = math.max(m, math.abs(x), math.abs(y))
                end
                return m
            end
            local mild, severe = maxAt(25), maxAt(5)
            assert.is_true(mild > 0)
            assert.is_true(severe > mild)
            assert.is_true(severe <= 4)
        end)

        it("should not shake when disabled", function()
            _G.RTP_VARS.LOWHP_SHAKE.value = "0"
            local x, y = RTP.GetCrosshairShake(plyWithHealth(5), 1.23)
            assert.are.equal(0, x)
            assert.are.equal(0, y)
        end)
    end)

    describe("stagger support", function()
        local function moveCmd(forward)
            return {
                GetForwardMove = function() return forward end,
                GetSideMove = function() return 0 end,
                SetForwardMove = spy.new(function() end),
                SetSideMove = spy.new(function() end),
                SetViewAngles = spy.new(function() end),
                KeyDown = function() return false end
            }
        end

        local function staggered(value)
            _G.wOS = { Stagger = { IsStaggered = function(self, p) return value end } }
        end

        before_each(function()
            hooks["CalcView"](LocalPlayer(), Vector(0,0,0), Angle(0,0,0), 90) -- init
            _G.RTP_VARS.STAGGER_SUPPORT.value = "1"
            _G.RTP_VARS.STAGGER_CAM_FOLLOW.value = "0.5"
            RTP.State.StaggerOffset = nil
        end)

        after_each(function()
            _G.wOS = nil
            _G.input.IsButtonDown = function() return false end
        end)

        it("should not lock the body without a stagger addon", function()
            _G.wOS = nil
            assert.is_false(RTP.IsBodyLocked(LocalPlayer()))
        end)

        it("should lock the body while the wOS stagger addon reports a stagger", function()
            staggered(true)
            assert.is_true(RTP.IsBodyLocked(LocalPlayer()))
            staggered(false)
            assert.is_false(RTP.IsBodyLocked(LocalPlayer()))
        end)

        it("should ignore staggers when stagger support is disabled", function()
            staggered(true)
            _G.RTP_VARS.STAGGER_SUPPORT.value = "0"
            assert.is_false(RTP.IsBodyLocked(LocalPlayer()))
        end)

        it("should let other addons lock the body through RTP_IsBodyLocked", function()
            _G.hook.Run = function(event) if event == "RTP_IsBodyLocked" then return true end end
            assert.is_true(RTP.IsBodyLocked(LocalPlayer()))

            staggered(true)
            _G.hook.Run = function(event) if event == "RTP_IsBodyLocked" then return false end end
            assert.is_false(RTP.IsBodyLocked(LocalPlayer()))
        end)

        it("should keep the body facing its stagger direction while moving", function()
            staggered(true)
            RTP.State.CameraAngles = Angle(0, 90, 0)
            RTP.State.PlayerAngles = Angle(0, 0, 0)

            local cmd = moveCmd(400)
            hooks["CreateMove"](cmd)

            assert.are.equal(0, RTP.State.PlayerAngles.yaw)
            assert.is_false(RTP.State.IsMoving)
            assert.spy(cmd.SetViewAngles).was.called_with(cmd, RTP.State.PlayerAngles)
            -- Movement the stagger addon still allows stays camera-relative
            assert.spy(cmd.SetForwardMove).was.called()
        end)

        it("should turn the body to the yaw the stagger addon locks it to", function()
            _G.wOS = { Stagger = {
                IsStaggered = function() return true end,
                GetLockedYaw = function() return 135 end
            } }
            RTP.State.PlayerAngles = Angle(0, 0, 0)

            local cmd = moveCmd(0)
            hooks["CreateMove"](cmd)

            assert.are.equal(135, RTP.State.PlayerAngles.yaw)
            assert.spy(cmd.SetViewAngles).was.called_with(cmd, RTP.State.PlayerAngles)
        end)

        it("should let other addons supply the locked yaw through RTP_GetLockedYaw", function()
            _G.hook.Run = function(event)
                if event == "RTP_IsBodyLocked" then return true end
                if event == "RTP_GetLockedYaw" then return -45 end
            end
            RTP.State.PlayerAngles = Angle(0, 0, 0)
            hooks["CreateMove"](moveCmd(0))
            assert.are.equal(-45, RTP.State.PlayerAngles.yaw)
        end)

        it("should not rotate the body towards the aim while staggered", function()
            staggered(true)
            RTP.State.IsAiming = true
            RTP.State.CameraAngles = Angle(0, 90, 0)
            RTP.State.PlayerAngles = Angle(0, 0, 0)

            hooks["CreateMove"](moveCmd(0))

            assert.are.equal(0, RTP.State.PlayerAngles.yaw)
        end)

        it("should cancel aiming while staggered", function()
            local cmd = { SetViewAngles = spy.new(function() end) }
            _G.RTP_VARS.AIM_BUTTON.value = "108"
            _G.RTP_VARS.TOGGLE_AIM.value = "0"
            _G.input.IsButtonDown = function(btn) return btn == 108 end

            hooks["InputMouseApply"](cmd, 0, 0, Angle(0, 0, 0))
            assert.is_true(RTP.State.IsAiming)

            staggered(true)
            hooks["InputMouseApply"](cmd, 0, 0, Angle(0, 0, 0))
            assert.is_false(RTP.State.IsAiming)
        end)

        it("should relax the head look-at while staggered", function()
            local ply = LocalPlayer()
            ply.LookupBone = function() return 6 end
            ply.GetBoneMatrix = function()
                return { GetAngles = function() return Angle(0, 0, 0) end }
            end
            ply.ManipulateBoneAngles = function() end
            _G.RTP_VARS.HEAD_LOOK.value = "1"
            _G.RTP_VARS.HEAD_LOOK_SPEED.value = "0"
            RTP.State.IsMoving = true
            RTP.State.IsAiming = false
            RTP.State.PlayerAngles = Angle(0, 0, 0)
            RTP.State.CameraAngles = Angle(0, 30, 0)

            staggered(true)
            RTP.UpdateHeadLook(ply, 0.016)
            assert.are.equal(0, RTP.State.HeadLookYaw)
        end)

        describe("camera follow", function()
            local function plyWithHead(headPos)
                local ply = LocalPlayer()
                ply.LookupBone = function() return 6 end
                ply.GetBonePosition = function() return headPos end
                return ply
            end

            it("should follow the head by the configured amount", function()
                local offset = RTP.UpdateStaggerOffset(plyWithHead(Vector(10, 0, 64)), true, 1)
                assert.are.equal(5, offset.x)
                assert.are.equal(0, offset.z)
            end)

            it("should clamp how far the camera follows", function()
                _G.RTP_VARS.STAGGER_CAM_FOLLOW.value = "1"
                local offset = RTP.UpdateStaggerOffset(plyWithHead(Vector(200, 0, 64)), true, 1)
                assert.is_true(math.abs(offset:Length() - 40) < 0.001)
            end)

            it("should ease back to the normal position after the stagger", function()
                local ply = plyWithHead(Vector(10, 0, 64))
                RTP.UpdateStaggerOffset(ply, true, 1)
                local offset = RTP.UpdateStaggerOffset(ply, false, 0.016)
                assert.is_true(offset.x > 0 and offset.x < 5)
                offset = RTP.UpdateStaggerOffset(ply, false, 1)
                assert.are.equal(0, offset.x)
            end)

            it("should not move the camera when follow is 0", function()
                _G.RTP_VARS.STAGGER_CAM_FOLLOW.value = "0"
                local offset = RTP.UpdateStaggerOffset(plyWithHead(Vector(10, 0, 64)), true, 1)
                assert.are.equal(0, offset.x)
            end)

            it("should apply the offset to the camera origin while staggered", function()
                staggered(true)
                local ply = plyWithHead(Vector(10, 0, 64))
                local base = hooks["CalcView"](LocalPlayer(), Vector(0,0,0), Angle(0,0,0), 90)
                RTP.State.StaggerOffset = nil
                local shifted = hooks["CalcView"](ply, Vector(0,0,0), Angle(0,0,0), 90)
                assert.is_true(shifted.origin.x > base.origin.x)
            end)
        end)
    end)
end)
