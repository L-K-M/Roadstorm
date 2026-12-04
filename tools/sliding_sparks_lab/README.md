# Sliding sparks lab

Focused deterministic contract lab for the bounded presentational sliding-spark
slice in `src/presentation/sliding_spark_pool.gd` integrated with the single
shared `src/presentation/cosmetic_damage_controller.gd`.

No rendering approval, no physics bodies, no collision, no simulation mutation,
no race RNG, no audio. Sliding uses the controller's visual-only flat-ground
approximation; no road/terrain handling is claimed. Not milestone acceptance or
release readiness.

## Run

```sh
tools/sliding_sparks_lab/run_validation.sh --godot /path/to/pinned/Godot
```

Requires pinned Godot `4.7.2.stable.official.ed1daf0bf`. The runner builds a
private scratch project under an ignored `work/` directory with private
`TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, guarded
`timeout`, captures logs and scans for engine errors, runs the deterministic
contract validator, and runs a deliberate failure probe. It never mutates Git
and never overrides `HOME` or `CODEX_HOME`.

## Coverage

Caps (<=128 global sparks, <=4 sliding sources across all cameras, no exceed,
spawn-at-capacity skip), eligibility (grounded + horizontal sliding + speed
threshold + valid source, invalid sources fail safe), visibility (conservative
invalid/stale/omitted handling, no per-camera duplication, source order),

settings (reduced sparks, effects disabled, part/debris/race identical in every
setting), pause (freeze + resume), cleanup (clear_sparks, clear_debris,
reset_car, reset_all preserve existing debris lifecycle, clear_debris/teardown,
disposal, no physics nodes), and determinism (identical inputs -> identical
sparks; no physics; no RNG; source scan).
