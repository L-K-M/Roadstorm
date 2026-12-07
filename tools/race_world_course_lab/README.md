# RaceWorld six-course selection lab

Focused pinned-Godot integration evidence for the committed six-course catalog,
main-menu selection, transient FlowScene state, kinematic RaceWorld setup and
clean return to the real menu. No Git command is used.

```sh
python3 tools/race_world_course_lab/run_validation.py --timeout 120
```

`--godot`, `--project`, `--output-dir`, `--lock` and `--keep-scratch` are
available. The default engine is the coordinator's pinned Godot and the default
artifacts are under this agent's ignored `work/` directory. The runner copies
the candidate to a disposable stage, checks source and staged SHA-256 hashes,
and gives Godot private `TMPDIR` and XDG cache/config/data directories while
inheriting `HOME` unchanged.

The positive path enters through the real menu for every catalog ID in declared
order. It checks display names, stable ID metadata, Riviera default, pre-scene
publication, source hash and identity, scene digest metadata, one course, one
simulation, eight matched cars, one current camera, HUD presence, zero physics
objects, course-specific results text, and real menu teardown with no surviving
RaceWorld or camera.

Negative controls cover unknown ID, missing selection, stale source hash,
missing source, provisional release inclusion and an invalid catalog at menu
entry. Since `3c6d021` RaceWorld validates its EventConfig before the catalog
lookup, so the missing selection is refused with the EventConfig course ID
error rather than `unknown-id`. Expected RaceWorld refusal errors are permitted
only for those negative controls; all other engine errors fail the run. The
`ci.sh labs` row allows exactly those five lines through
`tools/ci/lab_errors/race_world_course_selection.allow`. Corruptions never
touch the candidate checkout.

This is headless graybox integration evidence. It does not establish Jolt
driving, visual quality, final art, audio, persistence, rewards, M5/M7 or release
acceptance.
