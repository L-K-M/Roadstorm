# RaceWorld human-car selection lab

Pinned Godot 4.7.2 evidence for the twelve-car human selection seam. The runner
copies the checkout into a disposable stage, verifies input hashes, imports with
private TMPDIR/XDG directories and runs bounded headless commands under the shared
Godot lock. It does not change HOME. On macOS a unique custom `user://` name is
symlinked into the stage so profile I/O is private; the link and stage are removed
on exit.

```sh
python3 tools/race_world_car_lab/run_validation.py \
  --output-dir work/race_world_car_lab

# Also rerun an affected existing regression in the same private stage:
python3 tools/race_world_car_lab/run_validation.py \
  --regression race-entry
python3 tools/race_world_car_lab/run_validation.py \
  --regression race-world-course
python3 tools/race_world_car_lab/run_validation.py \
  --regression menu-save
```

Options: `--project`, `--godot`, `--output-dir`, `--timeout` (1..300 seconds),
`--lock`, `--keep-scratch`. `ROADSTORM_GODOT` overrides the default pinned engine
path. Logs, `summary.json`, and `input-sha256.json` are retained in the output
directory even when the scratch stage is removed.

The lab enters through the real main menu for all twelve declared IDs, advances
180 ticks through RaceWorld's shared fixed-step path, and returns to the real
menu. It checks catalog identity and source hashes, mapped motor coefficients,
starter LOD0 or dimension-matched BoxMesh visuals, the unchanged human ID and AI
starter recipes, roster, course, simulation, camera, HUD, ownership and teardown.
Six negative controls cover unknown ID, missing selection, stale hash, missing
source, provisional release inclusion and invalid menu catalog. Mutations occur
only in the disposable stage.

This is headless kinematic graybox evidence. Synthetic signals and the lab driver
are not human input. There is no handling, final-art, M5/M7, platform or release
acceptance claim.
