# Cosmetic contact envelope lab

Run `tools/cosmetic_envelope_lab/run_validation.sh` with the pinned Godot
binary on `PATH`, or set `GODOT_BIN`. The lab stages a private project and
checks the provisional cosmetic mapping, real Jolt wall events and matching
race traces with presentation enabled and disabled.

`--baseline` is a negative control for an **unpatched production source**
that has this lab's scripts copied into it. It expects the old front-contact
assertion to fail and exits successfully only when that specific failure is
observed. Running `--baseline` against the corrected source exits nonzero
because the expected failure no longer occurs. Use a private archive of the
base revision and copy this lab into it to reproduce the control.

The 5 cm tolerance is provisional. This lab does not establish side-contact
coverage in RaceWorld, four-view readability, the race performance budget or
release readiness.
