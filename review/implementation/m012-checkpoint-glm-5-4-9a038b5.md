# Independent checkpoint review: exact `9a038b5` (source `90a753d`)

Reviewer: GLM 5.4 via Pi. Date: 2026-11-28 UTC, 18:14 to 18:25.
Archive: `work/agents/coordinator/checkpoint-9a0-20261128/glm54/source`
(HEAD `9a038b5a8708d38785403ca2520496fbe24f8a69`; `git diff --stat 90a753d 9a038b5`
is one file, the evidence document, so the reviewed source is `90a753d`).
Engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
(`--version` printed `4.7.2.stable.official.ed1daf0bf`, log `01-version.log`).
Logs: `work/agents/coordinator/checkpoint-9a0-20261128/glm54/logs/`.
Scripts: `glm54/private/pipeline.sh`, `pipeline2.sh`, `cancel-test.sh`, `fake-godot.sh`.

I did not read the other reviewer's directory or any other review report. No
git command that mutates state was run. No agents were spawned.

## Overall verdict

**Scoped pass for all six commits, with one important tooling finding (F1) and
eight minor or informational findings.** Nothing here closes a milestone. Every
coordinator number in the evidence packet reproduced exactly on my archive,
with one caveat: the seam failure probe exits 3 only when run without the
`--quit-after 1` its README documents (F1).

## Verdict per commit

| Commit | Verdict | Findings |
| --- | --- | --- |
| `89e72ec` seam slivers | Pass at scope. Physically sound for the cases asked about; contract text overstates (F2); floor is a heuristic guarded by the normal check (F3); double coverage band is by design (F8) | F2 F3 F8, nit |
| `c67ad8f` seam lab gates and probe | Pass with one important finding. Gates are honest, rolled set is disclosed as seam-insensitive, probe proves detection only under a command the README does not give | F1 |
| `ccdd232` hairpin cancellation, scratch roots | Pass at scope. Normal run, probe and cancellation reproduced | F7 F9 |
| `a73c3f2` coalesced-onset record | Pass. No physical or cosmetic path can change; new case is non-vacuous | none |
| `36f9adf` drive-lab runner | Pass with minor findings. Normal run, fixtures, probe and cancellation reproduced | F4 F5 F6 |
| `90a753d` docs | Pass. Two documentation files, 12 inserted lines, no code | none |

## Item 1: `89e72ec` bounded collision-only seam slivers

Read in full: `_build_chunks`, `_seam_overlap_m`, `_seam_direction_m`,
`_row_chord_m` (`src/course/road_strip_baker.gd` lines 918 to 1062).

**Duplicate or double response.** Each interior boundary gets two slivers, one
per adjacent chunk (lines 935 and 959). The end sliver of chunk c extends
forward from the shared row along c's last segment by `o_c`; the start sliver
of chunk c+1 extends backward along c+1's first segment by `o_{c+1}`. So a band
of at most `o_c` after the row is covered by both c's sliver and c+1's visual
faces, and a band of at most `o_{c+1}` before the row by both c+1's sliver and
c's visual faces. A ray consumer gets the closest hit, which is the same point
and normal within the divergence band below, so there is no doubled ray
response. A contact consumer can receive two coincident contact points from two
shapes in that band (F8, informational, by design).

**Flipped or degenerate face.** Both triangles of a sliver share one normal.
For the start sliver with `d` the unit direction, `o` the overlap and `w` the
row's width vector, triangle (EL, L, ER) has normal `(d o) × (w + d o) = o (d × w)`
and triangle (ER, L, R) has normal `(d o − w) × (d o) = o (d × w)`. The end
sliver is the same. Line 951 and line 975 check exactly this vector against the
row's `up`, so a sliver is emitted only when it faces the road top, and a
sliver that collapses onto its row in float32 (EL = L, ER = R) gives a zero
normal, which fails `< 0.0` and is rejected. No mixed winding is possible.

**Non-finite value.** `_row_chord_m` returns 0 for a non-finite difference or
length; `_seam_overlap_m` returns 0 for non-finite inputs or result;
`_seam_direction_m` returns ZERO for a non-finite difference, mean or squared
length; lines 947 and 971 reject non-finite extra vertices; lines 951 and 975
reject a non-finite normal. Every path to a face vertex is guarded.

**Visual and collision divergence.** Each sliver is the straight extrapolation
of one adjacent chord, so its far edge sits at most `o × |d_c − d_{c+1}|` from
the neighbouring segment's surface, that is about `2 o sin(θ/2)` for a turn
angle θ: under 0.1 mm at θ = 10° for `o` = 1 mm. The divergence is confined to
the 1 mm band and is far below anything a wheel could resolve.

**Prefix contract.** Lines 925 to 933 expand the index array into the soup
first; the slivers are appended after; `collision_triangle_count` starts at
`indices.size() / 3` (integer division) and is incremented by 2 per sliver. The
visual triangles are an exact prefix and the mesh, UVs and metadata are never
touched by the sliver block. Reproduced: road-strip lab 3 cases, 140 checks.

**Cap.** 1 mm absolute: negligible visually and physically. 25% of the shorter
adjacent chord: conservative, keeps the sliver well short of the next row, so
the straight extrapolation never reaches a region the road has curved away
from. Defensible.

**Floor and fallback.** Below 0.1 mm the boundary gets no sliver and the
geometry is exactly the pre-remedy geometry, so the fallback is safe. The
floor's stated rationale (float32 collapse) is only a heuristic (F3): the real
guard is the normal check, which rejects a collapsed sliver regardless of the
floor.

Findings:

- **F2, minor, `src/course/road_strip_baker.gd:135` (`COLLISION_SEAM_POLICY`)
  and header lines 39 to 45.** The policy says a sliver is appended "beyond
  each interior chunk boundary". `_build_chunks` silently omits it on five
  paths: overlap under the floor (1035 to 1045), zero or non-finite mean
  direction (943, 967), non-finite extra vertices (947, 971), and the normal
  check (951, 975). The omission is safe but undocumented; only
  `collision_triangle_count` in the chunk summary reveals it. Argument: a
  segment whose right edge chord points backward more than its left edge chord
  points forward passes both visual triangle checks yet has a non-positive mean
  forward component, so `d × w · up ≥ 0` and the sliver is dropped without a
  diagnostic. Pathological for a transport frame, but the contract text claims
  "each". Suggest documenting the omission conditions or exposing a per
  boundary sliver count.
- **F3, minor, `src/course/road_strip_baker.gd:108` to `111`.** `Vector3` is
  float32 in the official build. Its ULP is about 0.06 mm at 1 km from the
  origin and 0.5 mm at 4 km, where the 1 mm sliver itself is two ULPs and the
  0.1 mm floor collapses onto the row. The normal check then rejects the
  sliver, so no degenerate face, but the comment "normal station spacings are
  orders of magnitude above this floor" is about spacing, not coordinate
  magnitude. Not reproduced at kilometre coordinates (see limits).
- **F8, informational, `src/course/road_strip_baker.gd:935` and `:959`.** Two
  near-coplanar one-sided shapes in a band of at most 1 mm on each side of
  every interior boundary. Ray consumers see one hit; contact consumers may see
  duplicate contact points in the band. By design, unmeasured.
- Nit: `_seam_direction_m` (1049) is named with the `_m` metres suffix but
  returns a unit vector.

## Item 2: `c67ad8f` seam lab gates and probe

**Gates are honest.** `validate_road_strip_seam_lab.gd` lines 150 to 163 assert
`center_miss_count == 0` and `ungrounded_count == 0` for every entry that has
the key. The only entries without it are failed bakes (line 110), which already
fail the `bake ok` check, so the skip guard cannot hide a failure. Reproduced
(`05-seam-lab.log`): 5 cases, 22 checks, 690 poses, 3,450 rays, k=1 upright,
k=1 rolled and k=1024 upright all 0 misses and 0 ungrounded. The k=1 upright
histogram (32 poses with 2 rays, 46 with 3, 114 with 4, 38 with 5) shows the
seam poses are now supported by fewer rays but never zero.

**Rolled set.** The hull takes `frame["basis"]` so its rays run along the road
normal; 216 of 230 poses get all five rays. The README itself states the set is
seam-insensitive on this fixture (the pre-remedy baker already scored zero
there). That is accurate: a ray along the normal does not graze the shared
edge. The set adds breadth for grounding on the bank, not seam protection. The
sensitive gate is the k=1 upright set. Honest and correctly disclosed.

**Probe.** `failure_probe.gd` runs the real stage at k=1 (expects 0 misses),
then removes the stage (expects every pose to miss), then fails deliberately.
Without `--quit-after 1` it exits 3 with 6 checks and 1 failure
(`06b-seam-probe-noquitafter.log`). With the README command it does not run at
all (F1).

Findings:

- **F1, important (verification tooling), `tools/road_strip_seam_lab/README.md`
  lines 25 to 26 versus `tools/road_strip_seam_lab/failure_probe.gd:89` and
  `:95`.** The README invokes the probe with `--quit-after 1`. The probe that
  this commit wrote awaits `SETTLE_FRAMES` (10) twice, so under that command
  the engine quits before the first probe and the script prints nothing and
  exits 0. Reproduction: `timeout -k 5 120 lockf -k <lock> Godot --headless
  --fixed-fps 60 --path <archive> --quit-after 1 --script
  res://tools/road_strip_seam_lab/failure_probe.gd` gave rc 0 and a two-line
  log containing only the banner (`06-seam-probe.log`). Dropping `--quit-after
  1` gave rc 3, `ROAD_STRIP_SEAM_LAB_FAILURE_PROBE {"checks":6,...,"failed":1}`
  (`06b`). There is no wrapper script for this lab, so the README command is
  the only procedure, and it turns the "failing check exits nonzero" proof into
  a silent pass. The road-strip lab's own probe (synchronous) does work with
  `--quit-after 1` (`04-road-strip-probe.log`, rc 3), which is probably why the
  line was carried over. The coordinator's "probe exits 3" is true only for
  the undocumented form. Fix: remove `--quit-after 1` from that README command.
  No product code is affected.

## Item 3: `ccdd232` hairpin runner cancellation and scratch roots

Read `tools/calibration_hairpin_physical_lab/run_validation.sh` (474 lines) and
the cosmetic runner default (`run_validation.sh:175` to `189`).

**Fall-through.** `trap cancel HUP INT TERM` (318) and `cancel` (308 to 316)
clear the traps, stop the engine, mark cleanup done, remove scratch and
`exit 143`. Because `/bin/sh` here is bash 3.2.57 in POSIX mode (verified), a trapped signal
received inside `wait` (279) returns first and then runs the handler, so the
`_rc=$?` and `return` lines after `wait` are never reached. Reproduced: TERM
during the import call gave rc 143 (`20-cancel-hairpin.log`).

**Signal a process it does not own.** The supervisor (`timeout`) is a direct
child, signalled by its `$!`. The engine is signalled only through
`godot_pid_is_ours` (185 to 199), which requires alive, equal to the recorded
PID file, and `ps` args containing `GODOT_BIN`. Nothing is matched by name.

**Signal after a reap.** `GODOT_WRAPPER_PID` is cleared right after `wait`
(283) and the PID file is truncated (284), so no later path holds a stale
PID. `stop_owned_engine` re-checks liveness before each `kill`.

**Scratch left behind.** Not on the cancellation path (stage count 1 before,
0 after). `stage_is_safe_scratch` (238 to 246) refuses anything not matching
`*/calibration-hairpin-physical-lab-stage.*` or that is a symlink.

**Scratch-root rule.** `SCRATCH_PARENT="$SOURCE/work/agents"` (174) with
`mkdir -p`, refusing (exit 2) if it cannot be created, instead of the previous
`${TMPDIR:-/tmp}` fallback. `/work/` is gitignored (`.gitignore:2`), so the
rule cannot pollute status. Safe.

Reproduced: probe rc 0, 47 checks, 0 failed; failure probe rc 3, 1 of 3
failed; gate clean (`10-hairpin-runner.log`, `10-hairpin-probe.log`).

Findings:

- **F7, minor, `run_validation.sh:288` to `:318` and `:277` to `:278`.** Two
  microsecond windows remain. (a) A signal between `mktemp -d` (288) and
  `trap cleanup EXIT` (317) kills the runner by default action and leaves an
  empty stage directory; no engine is running yet. (b) A signal between the
  `&` (277) and `GODOT_WRAPPER_PID=$!` (278) runs `cancel` with the variable
  still empty, so the chain is orphaned and the scratch is removed under it;
  `timeout` still bounds the orphan to 120 s. By reading only; not reproduced.
- **F9, informational, `tools/cosmetic_damage_lab/run_validation.sh:229`,
  `:250` to `:253`.** The cosmetic runner keeps its run directory on
  cancellation whenever it had to stop a child (`.stranded` marker), by
  design, so "no leftover staging directory" does not describe that runner.
  Its default scratch root is `$PROJECT_CANON/work` (180 to 184), created if
  absent; `--work-root` must canonicalise under it (168 to 174). When I passed
  a `--work-root` through a symlink it correctly refused with rc 2
  (`11-cosmetic-runner.log`); rerun without it passed (`11b`, 15 cases, 120
  checks, probe rc 3).

## Item 4: `a73c3f2` retained record after a coalesced onset

Change: `src/laboratory/drive_lab.gd:1189`, one assignment in the
`is_coalesced()` branch of `_publish_wall_event_id`. `_wall_event_accepted_record`
is written at 848 (reset), 1189 (new), 1198 (published) and 1411 (cleared per
accepted committed tick), and read in exactly one place, `publish_wall_event`
line 1042, the same-tick retry. The ledger, policy counters, motor, body,
gearbox, RNG and presentation are not touched by the new line. The only
observable change is that an exact retry after a coalesced onset now replays
the ledger's retained record and counts a coalesce instead of returning false
with no diagnostic. No physical or cosmetic outcome can change.

New case `_wall_retry_after_coalesced_onset_checks`
(`tools/drive_lab/drive_lab_driver.gd:4345` to `4460`): a first lab publishes
once (asserted: published 1, coalesced 0, count 1); a second lab sharing the
ledger reproduces the onset and must coalesce the same event ID (4421, asserted
with `last_event_id == first_event.event_id`); the retry must return true,
advance the coalesce counter by exactly one, leave published and refused
unchanged, leave the diagnostic empty, leave the shared digest and count
unchanged, keep the same payload, and leave steps, ticks, state snapshot and
body transform unchanged (4456). The precondition assertion makes it
non-vacuous; on the uncorrected source the retry returns false and the
`exact_retry_coalesces` check fails. Reproduced: 17 cases, 5,440 checks
(`12-drivelab-validator.log`).

## Item 5: `36f9adf` drive-lab runner

Read `tools/drive_lab/run_validation.sh` (348 lines).

**Fall-through.** `trap cancel HUP INT TERM` (203); `cancel` (188 to 201)
clears traps, TERMs then KILLs the tree of every direct child, `wait`s, removes
the stage and exits 143. Reproduced: rc 143 during import
(`21-cancel-drivelab.log`).

**Ownership and post-reap signalling.** `cancel` enumerates with
`pgrep -P $$` and recurses with `pgrep -P`, so only descendants of the runner
are signalled, and only before `wait`, while dead children are still zombies
whose PIDs cannot be reused. In `run_bounded` the watchdog subshell signals
`_pid` only after its own `sleep` and only if it is still alive itself, so a
reaped engine is not signalled except in a negligible race at exactly
`_limit` seconds. `_pid` is not cleared after `wait` (142 to 146), unlike the
hairpin runner.

**Scratch.** Stage count 1 before, 0 after cancellation. `cleanup` (149 to
153) guards on non-empty `stage` and `-d`.

Findings (all minor):

- **F4, `run_validation.sh:154` to `:160`.** The comment says scratch is
  created under `<project>/work` "rather than falling back to
  `${TMPDIR:-/tmp}`", but the code does fall back to `${TMPDIR:-/tmp}` when
  `mkdir -p` fails, for example on a read-only archive. Hairpin (174 to 178)
  and cosmetic (180 to 183) exit 2 instead. The comment and the commit message
  overstate the change.
- **F5, `run_validation.sh:168` to `:174`.** Without `--lock`, a plain archive
  (no `<project>/work/agents/coordinator`) silently takes a private lock inside
  its own stage, so its engine calls are not serialized against other agents.
  Documented in the usage text, but hairpin and cosmetic refuse (exit 2) when
  the lock directory is missing. I passed the shared lock explicitly.
- **F6, `run_validation.sh:127` to `:147`, default at `:29`.** Uses a home-grown
  watchdog (`sleep; kill -TERM; sleep 3; kill -KILL`) with a 240 s default and
  no 120 s cap, where hairpin and practice use `timeout -k 5` capped at 120.
  Killing the watchdog subshell orphans its `sleep` for up to `_limit` seconds
  (harmless). I ran with `--timeout 120`.

Reproduced (`12-drivelab-runner.log`): validator 17 cases, 5,440 checks, 0
failed; bad-config 99 of 99; failure probe rc 3 with 1 of 2 failed; gate clean.

## Item 6: `90a753d` docs only

`git show --stat 90a753d`: `docs/IMPLEMENTATION_LOG.md` (+3) and
`tools/cosmetic_damage_lab/README.md` (+9), 12 insertions, no code. The
evidence table's numbers match my reproductions (140, 22, 47, 5,440, 99, 120,
36) with the F1 caveat on the seam probe command.

## Commands run, exit codes and check counts

All direct engine calls: `env HOME=<private>/home TMPDIR=<private>/tmp
XDG_CACHE_HOME=<private>/xdg-cache XDG_CONFIG_HOME=<private>/xdg-config
XDG_DATA_HOME=<private>/xdg-data timeout -k 5 120 /usr/bin/lockf -k
work/agents/coordinator/godot-test.lock <Godot> ...`, where `<private>` is
`work/agents/coordinator/checkpoint-9a0-20261128/glm54/private`. The three lab
runners take the shared lock themselves and were given `--lock
<shared>`; the boot smoke runner has no lock, so its whole run was wrapped.
`glm54/source/work` is a symlink to `glm54/private/work` so the runners' own
private HOME/TMPDIR/XDG trees land under `glm54/private/`.

| Log | Command (after the wrapper above) | rc | Checks |
| --- | --- | --- | --- |
| 01-version | `--version` | 0 | `4.7.2.stable.official.ed1daf0bf` |
| 02-import | `--headless --path <source> --import --quit-after 1` | 0 | "Registering global classes... (123 steps)" |
| 03-road-strip-lab | `--headless --fixed-fps 60 --path <source> --script res://tools/road_strip_lab/validate_road_strip_lab.gd` | 0 | 3 cases, 140 checks, 0 failed |
| 04-road-strip-probe | as above plus `--quit-after 1 --script .../road_strip_lab/failure_probe.gd` | 3 | 2 checks, 1 failed (deliberate) |
| 05-seam-lab | `--headless --fixed-fps 60 --path <source> --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd` | 0 | 5 cases, 22 checks, 0 failed; k=1 upright 0/0, k=1 rolled 0/0, k=1024 0/0; 230 poses each |
| 06-seam-probe | README form with `--quit-after 1` | **0** | no summary printed (F1) |
| 06b-seam-probe | same without `--quit-after 1` | 3 | 6 checks, 1 failed (deliberate) |
| 10-hairpin-runner | `sh tools/calibration_hairpin_physical_lab/run_validation.sh --source <source> --sha 9a038b5... --godot <Godot> --lock <shared> --timeout 120 --log logs/10-hairpin-probe.log` | 0 | probe 47 checks, 0 failed; failure probe rc 3, 1 of 3 failed |
| 11-cosmetic-runner | `sh tools/cosmetic_damage_lab/run_validation.sh --project <source> --godot <Godot> --lock <shared> --work-root <source>/work/cosmetic-scratch ...` | 2 | refused: work root canonicalises outside `<project>/work` (my symlink; correct refusal) |
| 11b-cosmetic-runner | same without `--work-root` | 0 | 15 cases, 120 checks, 0 failed; failure probe rc 3 |
| 12-drivelab-runner | `sh tools/drive_lab/run_validation.sh --project <source> --godot <Godot> --lock <shared> --timeout 120 --log ...` | 0 | 17 cases, 5,440 checks, 0 failed; bad-config 99 of 99; failure probe rc 3 |
| 13-practice-runner | `sh tools/practice_flow_lab/run_practice_flow_lab.sh --project <source> --godot <Godot> --lock <shared> --timeout 120` | 0 | 36 checks, 0 failed; `--expect-failure` proof 1 of 1 failed as required |
| 14-boot-smoke | `env ... GODOT_BIN=<Godot> timeout -k 5 120 lockf -k <shared> sh tools/smoke/run_boot_smoke.sh --project <source>` | 0 | boot to menu in 4 frames, practice scene in 5 |
| 15-boot-smoke-failure | same with `--expect-failure` | 1 | 1 problem recorded, as required |
| 20-cancel-hairpin | `sh private/cancel-test.sh hairpin` (fake engine, TERM during import) | runner 143 | stage dirs 1 to 0, shim and sleep alive 0 |
| 21-cancel-drivelab | `sh private/cancel-test.sh drivelab` | runner 143 | stage dirs 1 to 0, shim and sleep alive 0 |

Read-only git: `log`, `show`, `show --stat`, `diff --stat 90a753d 9a038b5`,
`rev-parse`, `status`. The runners ran `git archive` on my archive.

## Engine error gate

`grep -cE 'SCRIPT ERROR|^(ERROR|USER ERROR|FATAL):|^Failed to load script|^Parse Error'`
over all 19 logs: **0 hits in every log**, including the passing runs and both
cancellation logs. Non-gating warnings seen: `WARNING: 4 ObjectDB instances
were leaked at exit` (hairpin probe, practice, boot smoke; pre-existing) and
`WARNING: Detected another project.godot at res://tools/tick_probe` (import).

## Limits: what I did not verify

- The seam sliver was exercised only through the banked-bend fixture at 2 m
  spacing (about 100 m of road, coordinates under a few hundred metres). F3
  (float32 collapse at kilometre coordinates) and the pathological-chord case
  in F2 are argued, not reproduced; I wrote no targeted baker test.
- Swept traversal, tight curvature, rapid grade, closed-loop seams, scene
  integration and car drivability over the sliver were not measured.
- Duplicate contact points from the two overlapping shapes (F8) were not
  measured with a contact-based body.
- The cosmetic and drive-lab runners bound engine calls with their own
  watchdogs at 120 s, not literally `timeout -k 5 120`; I did not modify them.
- I did not run the drive-lab gearbox mutant control
  (`run_gearbox_mutant_control.sh`), the cosmetic negative control, or the
  practice mutation control; the evidence packet lists them as earlier batches.
- I did not run the support lab, the full `tools/ci/ci.sh`, or any export.
- Cancellation was tested only with TERM during the import call. HUP and INT,
  cancellation during the probe or failure-probe calls, cancellation while
  `lockf` waits for the lock, and F7's windows were not exercised.
- Rendered GUI, audio, real devices and target platforms were out of scope.
- The five-ray diagnostic at k=1 and k=1024 is reported from the seam lab's
  own metrics; I did not run a separate diagnostic.

## Side effects in my archive (disclosed)

My `--import` of the archive copy (required to run the labs) created
`glm54/source/.godot/` (gitignored, left in place) and 120 untracked
`*.gd.uid` files under `src/`, `scenes/` and `tools/`; I deleted those untracked
files, so `git status --short` in the archive is empty again. The `work`
symlink and the `cosmetic-scratch` directory under `glm54/private/work` are
mine. Nothing under the live checkout, the other reviewer's directory or the
shared lock file was modified.
