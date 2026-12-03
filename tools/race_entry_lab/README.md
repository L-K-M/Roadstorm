# Race entry lab

Owned by `tools/race_entry_lab/**`. Run from the repository root:

```sh
tools/race_entry_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --output-dir work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/race-entry
```

The runner stages the live candidate in an isolated project with private
HOME/TMPDIR/XDG directories, verifies the pinned engine, and runs three bounded
Godot processes on the shared Godot test lock:

1. `race_entry_lab.gd`: real main menu button signal, real `scenes/race.tscn`,
   180 deterministic RaceWorld ticks, one course/simulation/eight unique
   cars/one current camera/no collision objects, RaceWorld's own deferred
   return, and unchanged primary/backup profile
   content hashes and modification timestamps. A valid licenses scene and a
   missing scene must both be refused by
   the same RaceWorld root-script entry check.
2. `menu_render_proof.gd`: real Compatibility renderer at 100/125/150 percent
   in a 960x540 SubViewport, with a valid generation 9 profile. Checks race
   button visibility/label/bounds plus clipping, sibling overlaps, minimum
   sizes, representative LineEdit text fit and committed-font glyph coverage.
3. The same renderer with `--expect-failure`, which hides the race button and
   must exit nonzero with a recorded `race_entry_hidden` defect.

The script checks engine error lines as well as process exit statuses. Output
includes `input-sha256.txt`, `headless.log`, `render.log`, three PNGs,
`render/race-entry-menu-render.json` and the negative-control report/log.

This proves entry wiring and static menu geometry only. It does not prove
human input, exported-app behavior, physical 125% display scaling, audio,
controller support, Jolt handling, save/reward integration, a finished race
mode or M4/M5 acceptance. Images require visual inspection; geometry passing is
not visual approval.
