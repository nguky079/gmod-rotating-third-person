# Low Ready Sprint

A Garry's Mod addon that lowers your weapon into a **low ready** carry while you sprint.
The animation is **layered on the arms only**, so your normal run animation (legs, torso,
head look, other animation addons) keeps playing underneath.

The arm pose depends on the weapon's hold type:

| Hold type            | Low ready animation             |
|----------------------|---------------------------------|
| `ar2`                | `ACT_DOD_SPRINT_IDLE_RIFLE`     |
| `smg`                | `ACT_DOD_SPRINT_IDLE_TOMMY`     |
| `shotgun`            | `ACT_DOD_SPRINT_IDLE_MP44`      |
| `physgun`, `crossbow`| `ACT_DOD_SPRINT_IDLE_BOLT`      |
| `rpg`                | `ACT_DOD_SPRINT_IDLE_BAZOOKA`   |
| `pistol`, `revolver`, `duel` | `ACT_DOD_SPRINT_IDLE_PISTOL` |

Other hold types (fists, melee, grenade, `normal`, `passive`, ...) are left alone.
These animations ship with every stock player model, so nothing extra has to be downloaded.

## Install

Copy the `low_ready_sprint` folder into `garrysmod/addons/` so you end up with
`garrysmod/addons/low_ready_sprint/lua/autorun/low_ready_sprint.lua`.
It has to be installed on the server, and clients get the Lua from the server automatically.

## How it works

1. **Detection (shared, predicted):** in `SetupMove` the addon checks that the player is holding
   sprint, is on the ground, is moving faster than walk speed, is mostly moving forward, isn't
   crouching, and hasn't just shot or reloaded. The server networks the result (`NW2Bool`),
   and the local player predicts it so there's no delay.
2. **Sampling (client):** a hidden copy of the player's model plays the low ready sequence for
   the current weapon type, synced to the player's run cycle.
3. **Layering (client):** in the player's `BuildBonePositions` callback, the clavicles and every
   bone below them (upper arm, forearm, hand, fingers, twist bones) are blended from the
   player's own pose to the sampled low ready pose. The weapon follows the right hand.

Shooting or reloading raises the weapon right away. It lowers again after a short delay.

## Settings

Spawn menu → **Options → Low Ready Sprint**, or console:

| ConVar | Default | Realm | Description |
|---|---|---|---|
| `lrs_enabled` | 1 | server | Master switch |
| `lrs_forward_only` | 1 | server | Only lower while sprinting forward |
| `lrs_attack_delay` | 0.5 | server | Seconds to stay raised after attacking |
| `lrs_reload_delay` | 1.5 | server | Seconds to stay raised after pressing reload |
| `lrs_cl_enabled` | 1 | client | Show the animations |
| `lrs_cl_strength` | 1 | client | How strongly the pose overrides the arms (0-1) |
| `lrs_cl_blend_in` | 0.25 | client | Seconds to lower the weapon |
| `lrs_cl_blend_out` | 0.15 | client | Seconds to raise the weapon |
| `lrs_cl_sync_cycle` | 1 | client | Sync arm swing to the run cycle |
| `lrs_cl_raise_on_rtp_aim` | 1 | client | Raise while aiming with *Third Person Rotating Camera* |

`lrs_debug` prints your current weapon, hold type, the sequence it picked, and the blend weight.

## Customising

Edit `lua/low_ready_sprint/sh_config.lua` to change which animation each hold type uses.
Each entry is a list, and the first animation found on the model is used.

Per-weapon overrides in a SWEP:

```lua
SWEP.LowReadySprint = false                         -- never lower this weapon
SWEP.LowReadySprintHoldType = "smg"                 -- borrow another type's animation
SWEP.LowReadySprintSequence = "ACT_DOD_SPRINT_IDLE_BAR" -- use an exact animation
```

Hooks:

```lua
-- shared: force/deny low ready (return true/false, or nil for default)
hook.Add("LowReadySprint_ShouldLower", "MyAddon", function(ply) end)

-- client: pick the animation (activity name, sequence name, sequence id, a list, or false)
hook.Add("LowReadySprint_GetSequence", "MyAddon", function(ply, wep, holdtype) end)
```

## Notes

* Works with any player model that uses the standard `ValveBiped` skeleton and includes the
  default GMod animations. Models without the DoD sprint sequences are left alone.
* The effect is visible in third person and to other players. The first-person viewmodel
  isn't changed.
* It can be used alongside *Animated Immersive Sprinting*, but it doesn't need it. That addon
  replaces the whole body animation, and this one only overrides the arms.
