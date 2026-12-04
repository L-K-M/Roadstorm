# Cosmetic terrain debris development lab

This is a bounded development regression lab, not gameplay, performance, rendering,
release, or four-view acceptance. It uses the pinned Godot editor with Jolt Physics.

Run from the private source tree:

```sh
GODOT_BIN=/path/to/pinned/Godot \
ROADSTORM_TERRAIN_WORK=/absolute/job/scratch/terrain \
  sh tools/cosmetic_terrain_lab/run_terrain_lab.sh
```

The runner copies only the controller, sampler, cosmetic assets, and lab scripts to
a fresh scratch project. It imports that project and checks both the test summary
and engine logs. It retains scratch evidence and does not delete directories.

## Integration contract

`RaceWorld.cosmetic_damage_development_enabled` enables the existing cosmetic
impact feed. It does **not** enable terrain support. The separate development
property `RaceWorld.cosmetic_terrain_aware_enabled` opts into a shared
`JoltCosmeticSurfaceSampler` configured for the race `World3D`, static layer 1,
2 m maximum segments, minimum support normal Y 0.35, and 24 queries per physics
frame. Both flags default to false. The controller can also be wired directly
with `set_terrain_aware_sampler(sampler)`.

Terrain motion runs from `advance_physics_visuals(FIXED_DT)` after committed
simulation, cosmetic impact, and recovery handling in `advance_fixed_tick()`.
`advance_visuals()` returns without motion when a terrain sampler is installed.
Only the fixed path samples. The sampler itself also refuses calls outside a
physics frame. Pause suppresses aging, sampling, motion, and sparks. Lifetime
aging still uses a maximum 0.1 second integration step, while normal RaceWorld
calls use 1/60 second.

The terrain runner checks `GODOT_BIN --version` against the project engine pin
before creating its scratch directory. Run `test_runner_pin.sh` with the
runner path, project path and an existing private scratch parent to verify that
a fake unpinned engine is refused. This version check does not itself verify
the binary's publisher digest.

Each piece makes at most one bounded downward query per physics tick. The ray
starts above its lowest support point and ends below its predicted lowest point.
A hit aligns the visual up axis to the static support normal, removes inward
normal velocity, applies the existing bounce/friction tuning, and records the
actual support point. Support can transfer from an upper deck to a lower static
road after an edge. There is no persistent collider-ID lock.

No hit continues ballistic motion. It never invokes `_ground_y_m` as a fallback.
Query refusal, budget exhaustion, non-finite hit data, and animated/dynamic
support freeze that piece for the tick and expose a refusal reason. Refusal never
becomes a guessed floor. Sliding sparks use only the last accepted support point
and require a fresh valid visibility sample. No debris physics bodies, gameplay
writes, or per-camera copies are created.

The lab explicitly selects Jolt Physics and checks the setting. It covers flat
compatibility, elevated and banked static surfaces, first landing of an
upside-down fragment and an initially tilted asymmetric wing (including the lowest
transformed AABB corner's measured gap from the real surface),
repeated same-slope orientation over 30 consecutive contacts, support-plane
friction against an independent per-tick velocity model, a ray beginning exactly
on the support surface over 20 consecutive frames, upper-to-lower overpass
transfer, missing ground, animated collider refusal, repeated shared-budget
refusal followed by release without a gravity jump, pause, expiry, and non-finite
inputs. It does not
measure worst-case frame cost with 24 pieces, all six courses, animated scenery,
render appearance, audio, four-view visibility, or release packaging.

`validate_race_world_terrain.gd` is a separate full-project integration check. Run
it from an imported private full-source scratch copy with all TMPDIR/XDG paths
inside the job directory. It instantiates the real Jolt `RaceWorld` practice scene
with both opt-ins, creates a cosmetic detachment through a synthetic injected
committed event (not an organically published Jolt contact), verifies
that render-frame advancement does not query, and advances 90 fixed ticks against
the baked static course. It is not part of the minimal terrain runner's stage.

`run_organic_validation.sh` stages a separate full-source fixture and checks
that the project explicitly selects Jolt, then follows one real front-wall
impact through the committed feed, visual detachment,
and landing on a collider owned by the baked Riviera course. It also reruns
with the temporary wall disabled and with the consumed-event ID suppressed;
each control must fail its corresponding impact or correlation check. Supply
`GODOT_BIN` and an existing private non-symlink `ROADSTORM_ORGANIC_WORK`
directory. Each invocation retains a uniquely named evidence directory. The
runner checks the engine version string; publisher-digest verification remains
the toolchain verifier's responsibility. Import notices, if any, are reported
and retained in the import log.
`test_organic_runner.sh` accepts the runner, project and private scratch parent
paths and checks that a wrong-version engine and a false-success no-wall
control are rejected.

This is one controlled, opt-in wall-contact scenario. It does not establish
all contact types, complete race behavior, visual quality or frame budgets.
