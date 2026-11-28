-- Low Ready Sprint - Spawn menu settings (Options > Low Ready Sprint)

hook.Add("PopulateToolMenu", "LowReadySprint_Menu", function()
    spawnmenu.AddToolMenuOption("Options", "Low Ready Sprint", "LowReadySprint_Client", "Client", "", "",
    function(panel)
        panel:ClearControls()
        panel:Help("Lowers your weapon into a low ready carry while sprinting. "
            .. "Only the arms are animated, so your normal run animation keeps playing.")
        panel:CheckBox("Show low ready animations", "lrs_cl_enabled")
        panel:NumSlider("Pose strength", "lrs_cl_strength", 0, 1, 2)
        panel:NumSlider("Lower time (s)", "lrs_cl_blend_in", 0.01, 1, 2)
        panel:NumSlider("Raise time (s)", "lrs_cl_blend_out", 0.01, 1, 2)
        panel:CheckBox("Sync arm swing to run cycle", "lrs_cl_sync_cycle")
        panel:CheckBox("Raise weapon while aiming (Third Person Rotating Camera)", "lrs_cl_raise_on_rtp_aim")
        panel:Button("Print debug info to console", "lrs_debug")
    end)

    spawnmenu.AddToolMenuOption("Options", "Low Ready Sprint", "LowReadySprint_Server", "Server", "", "",
    function(panel)
        panel:ClearControls()
        panel:Help("Server settings (admin only, saved automatically).")
        panel:CheckBox("Enabled", "lrs_enabled")
        panel:CheckBox("Only when sprinting forward", "lrs_forward_only")
        panel:NumSlider("Stay raised after shooting (s)", "lrs_attack_delay", 0, 3, 2)
        panel:NumSlider("Stay raised after reloading (s)", "lrs_reload_delay", 0, 5, 2)
    end)
end)
