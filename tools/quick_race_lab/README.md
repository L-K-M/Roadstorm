# Quick Race numeric lab (J10)

This lab validates `EventConfig` and the deterministic `RaceSimulation` path
without creating a scene, viewport or audio player. It runs the real Riviera
course through the same 8 m sampling and 80 m gate policy as `RaceWorld`.

Cases:

- strict event validation, including catalog membership;
- different grids for seeds 11 and 12, with seed 11 reproducible;
- a complete three-lap Riviera field, exact `LAP 3 / 3`, human finish,
  three Classic personalities and personality-bearing telemetry;
- `wait_for_humans` after an AI finishes while the human remains active.

The full-lap loops clear telemetry after inspecting each committed row, so the
numeric check does not retain thousands of rows or update audio. Seed zero is
the documented identity permutation used by legacy one-lap callers; nonzero
seeds use a Fisher-Yates permutation.

Run from the repository root:

```sh
tools/quick_race_lab/run_validation.sh --project . --godot godot \
  --stage-root work/tmp --lock work/agents/coordinator/godot-test.lock
```

The runner archives the current committed `HEAD` into a private scratch stage,
overlays only the J10 source/lab inputs, and uses private HOME/TMPDIR/XDG paths.
It never writes the checkout's `.godot` cache. The pinned engine is required.

`RaceWorld.event_config` is the supported pre-tree entry point. J11 should pass
its mode-tagged selection there. `SUBMIT_RESULT` currently ignores additional
payload keys; J10 includes `mode`, `course_id`, `laps`, `seed`, `finish_policy`
and the full `event_config` dictionary for J11 to consume without changing this
call shape.
