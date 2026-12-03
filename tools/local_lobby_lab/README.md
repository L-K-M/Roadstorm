# Local lobby lab

Pinned-Godot regression lab for J37. It uses a temporary project, private
HOME/XDG/TMP directories and an optional `lockf` serialization lock. It never
imports the supplied checkout's `.godot` cache and removes its scratch copy.

```sh
tools/local_lobby_lab/run_validation.sh \
  --project /path/to/frozen/project \
  --godot /path/to/pinned/Godot \
  --lock /path/to/private/lobby.lock

tools/local_lobby_lab/run_validation.sh --expect-failure
```

The positive run covers four synthetic pads and keyboard plus three pads,
explicit join edges, duplicate/full-roster refusal, twelve typed stock-loaner
car IDs, manual ready/unready, leave, host-only course choice, explicit host
transfer, lowest-slot succession with a visible notice, strict
`LocalRaceConfig` validation, profile preset/slot restoration, real-scene
keyboard/controller focus and activation, and layout bounds at 100% and 150%.

`--expect-failure` requires the intentional guest-course-acceptance assertion
to exit nonzero (normally 3). The runner exits 0 only after observing that
failure. This is a semantic negative control, not a passing game assertion.

`--capture-dir DIR` requests a real-renderer 150% PNG. The default headless run
uses the dummy renderer and therefore performs layout assertions only. Actual
graphical captures at 100% and 150%, visual clipping inspection, physical pads
and a launched multi-human race remain unverified.

See `docs/evidence/wave4-j37-20261203.md` for the frozen run and J47/J52 handoff.
