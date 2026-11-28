# Independent checkpoint review — LongCat 2.5 (Pi)

Candidate: `9a038b5a8708d38785403ca2520496fbe24f8a69` (docs-only evidence commit on
top of `90a753d`). Reviewed source: `90a753dfe84967c2575d0a855bdaa6ee3ad7e6d5`.
All engine work was done on a private copy of my own archive at
`work/agents/coordinator/checkpoint-9a0-20261128/longcat/work/project`; the live
checkout and the other reviewer's directory were never read or written.

## Method

Pinned engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
(`4.7.2.stable.official.ed1daf0bf`, verified with `--version`).

Direct engine calls used `run_engine.sh`, which is exactly:

```sh
timeout -k 5 120 /usr/bin/lockf -k <coordinator godot-test.lock> \
  env HOME=<longcat>/private/home TMPDIR=<longcat>/private/tmp \
      XDG_CACHE_HOME=<longcat>/private/cache XDG_CONFIG_HOME=<longcat>/private/config \
      XDG_DATA_HOME=<longcat>/private/data \
      <pinned Godot> "$@"
```

Runner scripts (`drive_lab`, `cosmetic_damage_lab`, `calibration_hairpin_physical_lab`,
`practice_flow_lab`, `smoke`) were invoked with absolute `--project`/`--source` paths
and the pinned `--godot`. Their internal staging/private env is their own design; I
did not wrap them in an outer `lockf` on their private lock paths.

## Verdicts by commit

| Commit | Verdict |
| --- | --- |
| `89e72ec` seam slivers | Pass at its stated bounded scope. No flipped, degenerate, non-finite or prefix-violating sliver is reachable through the guards; divergence is bounded to ≤1 mm. Two coverage gaps and one residual overlap risk, all minor. |
| `c67ad8f` seam lab gates/probe | Pass. Gates are honest and remeasured; the probe is seam-specific and discriminating. One documentation defect in the README command. |
| `ccdd232` hairpin cancellation + cosmetic scratch | Pass. Cancellation reproduced safe (rc 143, owned engine and its child reaped, scratch removed). One theoretical PID-reuse race. |
| `a73c3f2` coalesced-onset record | Pass. Change is confined to the retry record; no physical or cosmetic outcome can change. New case is non-vacuous by construction. |
| `36f9adf` drive-lab runner hygiene | Pass with one confirmed minor defect: a relative `--project` breaks the private `HOME` and the import. Cancellation reproduced safe. |
| `90a753d` docs | Pass (documentation only; read in full). |

## Reproductions (commands, exit codes, counts)

| # | Command (abbreviated; `<G>` = pinned Godot, `<L>` = coordinator lock) | rc | Result |
| --- | --- | --- | --- |
| 1 | `./run_engine.sh logs/godot-version.log --version` | 0 | `4.7.2.stable.official.ed1daf0bf` |
| 2 | `./run_engine.sh logs/seam-import.log --headless --path work/project --import --quit-after 1` | 0 | import clean |
| 3 | `./run_engine.sh logs/seam-lab.log --headless --fixed-fps 60 --path work/project --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd` | 0 | `cases=5 checks=22 failed=0`, 690 poses / 3450 rays; k=1 upright 0 miss / 0 ungrounded, k=1 rolled 0/0, k=1024 0/0 |
| 4 | `./run_engine.sh logs/seam-probe.log --headless --fixed-fps 60 --path work/project --script res://tools/road_strip_seam_lab/failure_probe.gd` | 3 | `checks=6 failed=1` (deliberate); seam-stage 0 misses, no-stage all poses miss |
| 5 | same as 4 plus `--quit-after 1` (README command) | 0 | **no summary**, log is only the version banner (see F1) |
| 6 | `./run_engine.sh logs/strip-lab.log ... --script res://tools/road_strip_lab/validate_road_strip_lab.gd` | 0 | `cases=3 checks=140 failed=0` |
| 7 | `./run_engine.sh logs/strip-probe.log ... --script res://tools/road_strip_lab/failure_probe.gd` | 3 | `checks=2 failed=1` |
| 8 | same as 7 plus `--quit-after 1` | 3 | `checks=2 failed=1` (this probe does not await, so the README command works here) |
| 9 | `sh work/project/tools/drive_lab/run_validation.sh --project <abs> --godot <G> --timeout 120` | 0 (PASS line; backgrounded, `$?` not captured) | validator `cases=17 checks=5440 failed=0`; bad-config `99/99`; failure probe rc 3 |
| 10 | `sh work/project/tools/cosmetic_damage_lab/run_validation.sh --project <abs> --godot <G> --lock <L>` | 0 | `cases=15 checks=120 failed=0`; failure probe rc 3 |
| 11 | `sh work/project/tools/calibration_hairpin_physical_lab/run_validation.sh --source <abs> --godot <G> --lock <L>` | 0 | probe scene `checks_total=47 CHECKS_FAILED=0`; failure probe rc 3 |
| 12 | `sh work/project/tools/practice_flow_lab/run_practice_flow_lab.sh --project <abs> --godot <G> --timeout 120` | 0 | `checks_total=36 failed=0`; `--expect-failure` control `1/1` failed |
| 13 | boot smoke via `lockf` + private env, `run_boot_smoke.sh --project <abs>` | 0 | `PASS: M0 shell boots, hands off and loads the DriveLab-backed practice scene` |
| 14 | hairpin cancellation with fake shim (spawns `sleep 300`) | 143 | shim and its child reaped, no leftover stage |
| 15 | drive-lab cancellation with fake shim | 143 | shim and its child reaped, no leftover stage |
| 16 | drive-lab runner with relative `--project work/project` | 1 | import `ERROR:` lines (see F2) |
| 17 | `lockf -k <file> sleep 300 & kill -TERM <lockf pid>` | — | child `sleep` did not survive; lockf forwards the signal |

Counts match the coordinator's evidence packet (seam 5/22, strip 3/140, drive 17/5440,
bad-config 99, cosmetic 15/120, hairpin 47, practice 36).

## Engine error gate

Gate pattern: `SCRIPT ERROR|ERROR:|FATAL|USER ERROR|Failed to load script|Parse Error`.
Counts over every log this review produced: **0 in all 18 log/out files**
(`logs/*.log`, `logs/*.out`). The expected `ERROR:` lines in the relative-project
reproduction (command 16) are the deliberate failure being reported, not a hidden
gate miss. Godot's `WARNING: N ObjectDB instances were leaked at exit` is outside
the gate and is not an engine error.

## Findings

### F1 — minor — `c67ad8f` — seam-lab README's probe command silently exits 0

`tools/road_strip_seam_lab/README.md:25` documents the failure probe with
`--quit-after 1`. `failure_probe.gd` awaits 10 physics frames twice
(`_await_frames(SETTLE_FRAMES)`) before `_report()` calls `quit(3)`, so one frame is
not enough. Reproduction: command 5 above, rc 0, log contains only the Godot banner.
The same README's validator command (line 22) is fine because the validator quits
itself, and `tools/road_strip_lab/README.md:36` works because that probe does not
await. A reviewer following the seam README sees a false green. Suggested fix: drop
`--quit-after 1` from the seam probe command (or raise it above the ~20 frames the
probe needs).

### F2 — minor — `36f9adf` — relative `--project` makes `HOME` relative and breaks import

`tools/drive_lab/run_validation.sh:157` sets `scratch_parent="$project/work"` and
line 216 sets `HOME="$stage/home"`; neither `$project` nor `$stage` is canonicalized.
With a relative `--project work/project`, `HOME` is the relative string
`work/project/work/drive-lab-stage.XXXX/home`, and Godot resolves it as a `res://`
path. Reproduction: command 16, rc 1, with

```
ERROR: Cannot create file 'res://work/project/work/drive-lab-stage.euWDco/home/Library/Caches/Godot/editor_doc_cache-4.7.res'.
ERROR: Could not create ObjectDB Snapshots directory: user://.../drive-lab-stage.euWDco
```

The absolute-path run (command 9) passes. The default project path is absolute, so
this only affects an explicit relative `--project`; canonicalize `$project` (as the
cosmetic runner already does with `pwd -P`) to close it.

### F3 — minor / coverage — `89e72ec` — the 25% cap and 0.1 mm floor are unasserted

`src/course/road_strip_baker.gd:104-111` defines `COLLISION_SEAM_OVERLAP_M`,
`COLLISION_SEAM_OVERLAP_MAX_FRACTION` (0.25) and `MIN_COLLISION_SEAM_OVERLAP_M`
(0.1 mm). `tools/road_strip_lab/validate_road_strip_lab.gd` `_check_collision_slivers`
asserts the visual prefix, one quad per interior boundary, finite clockwise
non-degenerate winding, translated boundary rows and the 1 mm band, but never the
25%-of-shorter-segment cap or the floor. A regression that removed the cap or
changed the floor would pass the lab. This is a coverage gap, not a code defect.

### F4 — residual risk — `89e72ec` — sliver overlaps the neighbour's visual surface

Chunk A's end sliver occupies `[R, R+ov]` and chunk B's start sliver occupies
`[R-ov, R]`, so each sliver overlaps the adjacent chunk's visual triangles in a
≤1 mm band. A ray query still returns one closest hit (the probe's per-ray
`support_count` cannot double count), but a contact-generating body straddling the
band can receive contacts from two near-coincident surfaces. Bounded by the
documented 1 mm band; not observed as a defect in the ray labs. Worth stating in
the policy if M2.1 ever claims contact-exact seams.

### F5 — theoretical — `ccdd232` — wrapper PID is signalled on liveness alone

`tools/calibration_hairpin_physical_lab/run_validation.sh:206-220` signals
`GODOT_WRAPPER_PID` after only `kill -0`. The engine-PID path is properly guarded
by `godot_pid_is_ours` (recorded PID plus `ps -o args=` match), but if the wrapper
child is reaped and its PID recycled in the narrow window before
`GODOT_WRAPPER_PID=""`, an unrelated process could receive TERM. The practical
cancellation test (command 14) reaped the correct tree. Closing the race needs a
child-identity check (e.g. `ps -o ppid=` or waiting before clearing).

### F6 — minor — `36f9adf` — `cancel` depends on `pgrep` with no availability check

`tools/drive_lab/run_validation.sh:182,190,194` use `pgrep -P`. The runner checks
`lockf` but not `pgrep`; if `pgrep` were absent, cancellation would not signal the
engine tree and could orphan it. `pgrep` exists on this Mac and command 15 passed.

### F7 — minor — `36f9adf` — scratch-root fallback contradicts the README

`tools/drive_lab/run_validation.sh:158-160` still falls back to `${TMPDIR:-/tmp}`
when `mkdir -p "$project/work"` fails, while the README says no project scratch is
written under `/var` or `/tmp`. `mktemp -d` guards the path, so this is not unsafe,
but the claim is conditional.

## Physical-soundness reasoning for `89e72ec` (no repro needed)

* Prefix contract: `faces` is built from `vertices[indices[i]]` in index order, then
  slivers are appended; `collision_triangle_count = indices.size()/3 + 2` per
  interior boundary. `mesh`/`arrays` are untouched. The validator's per-vertex
  prefix equality (command 6) confirms it.
* Winding: the visual triangles satisfy `normal·up < 0` (`_check_triangle`), and the
  sliver guard requires the same sign; the two sliver triangles of each quad have
  equal normals, so a quad cannot be half-flipped. A zero-area sliver yields a zero
  normal, fails `< 0`, and is skipped.
* Non-finite: `_row_chord_m`/`_seam_direction_m` return 0/ZERO for non-finite input;
  `_seam_overlap_m` returns 0 for non-finite or non-positive chords; the extra
  vertices and normal are re-checked with `_finite_vector3` before use.
* Cap/floor: `min(1 mm, 0.25 × shorter adjacent chord)`, floor 0.1 mm. The 25% cap
  is a defensible heuristic (mean left/right chord, not arc length; on a sharp short
  curve it under-measures the arc). The floor's fallback (no sliver) cannot create a
  degenerate face; it silently leaves the original seam gap for boundaries whose
  shorter chord is below 0.4 mm. The transport frame enforces strictly increasing
  stations but no minimum spacing, and `_check_triangle` allows chords down to
  ~0.5 µm at 4 m width, so the fallback is reachable only for absurdly short
  segments. The policy discloses the floor; the lab does not exercise it (F3).
* Duplicate/double response: see F4. No duplicate face is emitted (each boundary
  adds exactly one quad, on opposite sides of the shared row for the two chunks).

## `a73c3f2` reasoning

`_publish_wall_event_id` (src/laboratory/drive_lab.gd:1189 and :1198) now sets
`_wall_event_accepted_record` on both publish and coalesce. That variable is read
only by `publish_wall_event` (the same-tick retry), which is not part of the
committed physical tick; motor, body, gearbox, RNG and presentation state are
untouched. The committed tick's own publication count is unchanged (coalesce still
returns true and increments `wall_events_coalesced`). The new driver case asserts
the coalesced-onset precondition (`coalesced == 1`, `published == 0`,
`refused == 0`, same event ID) before the retry, then asserts `retry == true`, the
coalesce counter advances once, no new publication, no refusal, no diagnostic, the
shared ledger digest is unchanged and the physics/pose snapshot is identical. On the
uncorrected source `_wall_event_accepted_record` is null after a coalesce, so
`retry` is false and the counter check fails; the case cannot pass vacuously.

## Limits — what I did not verify

* I did not run the uncorrected-baker negative control (reverting `89e72ec` in a
  scratch copy) to observe the pre-remedy 26 misses / 11 ungrounded and the probe's
  chunk-stage failure. I relied on the probe's internal no-stage control (command 4)
  and the coordinator's evidence for that number.
* I did not run the `a73c3f2` negative control over the uncorrected
  `drive_lab.gd`; non-vacuity is argued from the code and the coordinator's claim.
* I did not exercise the 25% cap or the 0.1 mm floor (no lab coverage; F3).
* The drive-lab runner's absolute-path run was backgrounded, so its `$?` was not
  captured; its `PASS` line and the script's `exit "$status"` imply 0. The
  cosmetic, hairpin, practice and smoke runners were run synchronously with rc 0.
* I did not test the hairpin runner's wrapper-PID reuse race (F5) or run the
  cosmetic runner's cancellation path; the cosmetic change in `ccdd232` is only the
  scratch default, which I read and reproduced indirectly.
* No rendered GUI, audio, real device, sustained calibration, closed-loop seam,
  swept traversal, tight curvature or rapid-grade seam coverage, and no M0–M9
  milestone claim. M2.1, M1.7, M1.8, M5.9, M0.2 and OI-02/OI-03 remain open.
