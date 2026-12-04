# Implementation checkpoint review: a76cb1d versus 95075da (runtime since 95075da)

- Reviewer: GLM 5.4 through the Z.ai provider in pi (`PI_MODEL=glm-5.4`,
  `PI_PROVIDER=zai`). No agents, Git, GitHub, network, GUI or shared paths used.
- Date: 2026-12-04, 03:41 to 04:00 UTC (about 19 minutes wall clock, over the
  15 minute target because two Career lab invocations had to be repeated).
- Candidate: plain archive of `a76cb1d`, base `95075da`. No Git metadata is
  present, so the exact source state is identified by a SHA-256 over the
  sorted per-file SHA-256 list of all 2,637 files:
  `ae70594c482971cf272a788c28c095936bf3ea19776624160d8ae928d1896503`
  (identical before and after the review; the archive was not edited).
- Engine: `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf`,
  binary SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`
  (matches `tools/toolchain/pin/engine.txt`).
- Read: `plan/IMPLEMENTATION.md` (mandatory reviews), `docs/STATUS.md` tail,
  evidence `j54-all-courses-style`, `j55-stormpeak-turbines`,
  `j57-alpine-theme`, `j50-deferred-cup-host` (a565eff reconnect repair),
  `playable-95075da-checkpoint` (base), `j50-local-cup-withdrawal`.
  Other reviewers' reports under `review/` were not opened.

## Verdict (scoped to runtime changes since 95075da)

**Pass.** No implementation defect was verified in the reviewed scope. Every
coordinator number I repeated was reproduced on the pinned engine from this
exact source. Three minor, non-blocking notes follow; none changes runtime
behavior. Items outside the scope remain open as listed at the end.

## Commands and exact outcomes

All engine runs used a private copy of the archive (`scratch/project`, rsync,
no `.godot/`), a private `HOME` and private XDG cache/data/config/tmp, the
pinned engine, and `--headless --path <private copy> --script <lab>`.

| Check | Result |
| --- | --- |
| Headless `--import` of the private copy | rc 0, no engine errors, 3.9 s |
| `tools/drift_style_policy_lab/validate_drift_style_policy.gd` | rc 0, 40 checks, 0 failed |
| `tools/course_drift_zones_lab/validate_five_courses.gd` | rc 0, 318 checks, 0 failed |
| `tools/course_drift_zones_lab/validate.gd` (Riviera zones) | rc 0, 49 checks, 0 failed |
| `tools/riviera_style_lab/validate.gd` | rc 0, 211 checks, 0 failed |
| `tools/riviera_style_lab/validate_targeted_turns.gd` | rc 0, 40 checks, 0 failed |
| `tools/riviera_style_lab/validate_all_race_worlds.gd` (six real eight-car scenes) | rc 0, 42 checks, 0 failed |
| `tools/riviera_style_lab/validate_race_world_style.gd` | rc 0, 6 checks, 0 failed |
| `tools/career_race_lab/validate_career_race.gd` (`--fixed-fps 60 --audio-driver Dummy`, fresh private HOME) | rc 0, 74 checks, 0 failed, 192 s |
| `tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd` | rc 0, 52 checks, 0 failed |
| `tools/stormpeak_landmarks_lab/validate_stormpeak_turbine_animation.gd` | rc 0, 26 checks, 0 failed |
| `tools/alpine_cable_car_lab/validate_alpine_cable_car.gd` | rc 0, 184 checks, 0 failed |
| `tools/alpine_landmarks_lab/validate_alpine_landmarks_lab.gd` | rc 0, 26 checks, 0 failed |
| `tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd` | rc 0, 42 checks, 0 failed |
| `tools/music_lab/scores/validate_theme_selection.gd` | rc 0, 14 checks, 0 failed |
| `tools/music_lab/scores/run_alpine_godot_check.py` (isolated lab project) | rc 0, 13 checks, 0 failed |
| `tools/race_world_audio_lab/validate_race_world_audio.gd` | rc 0, 125 checks, 0 failed (includes its deliberate bad-volume refusal) |
| `tools/session_lifecycle_lab/validate_session_lifecycle_lab.gd` | rc 0, 909 checks, 0 failed |
| `tools/local_cup_lab/validate_local_cup_deferred_host.gd` | rc 0, 35 checks, 0 failed |
| `tools/local_cup_lab/validate_local_cup_withdrawal.gd` | rc 0, 34 checks, 0 failed |
| Negative control: `tools/session_lifecycle_lab/failure_probe.gd` | rc 3, 1 of 2 checks failed, as designed |
| Private positive/negative probe, `scratch/project/review_probe.gd` (see below) | rc 0, 13 checks, 0 failed |

Two invocation errors of mine, not candidate failures:

- Career run 1 omitted `--fixed-fps 60` and hit my 240 s limit (rc 124, only
  the menu banner printed). The lab's own runner supplies that flag.
- Career run 2 reused a private HOME that already held
  `roadstorm-profile.json` from earlier labs, so its three "fresh profile"
  assertions failed (`CAREER_RACE_FAIL` x3). Run 3 used a new private HOME
  and passed 74/74. The lab requires a fresh user data directory.

Reproduced measurements: Stormpeak swept rotor extents 105.600 m, 360.000 m,
106.738 m with 90.683 m minimum road/shoulder clearance; Alpine cable-car line
1 process owner; per-course style witnesses Alpine 3, Emerald 1, Canyon 3,
Metro 3, Stormpeak 3 points, each with scoring-on/off trajectory parity.

## Private engine probe (real `scenes/race.tscn`)

Positive: solo Quick Race on Alpine initializes, resolves the three authored
zones and binds style scoring to `sparrow.human`; Stormpeak resolves its own
three zones. Negative: a tampered Alpine policy (road revision `9.9.9`) refuses
setup with "drift zones: drift policy road_revision does not match road and
table" and leaves no simulation; a flipped `turn_sign` refuses with "signed
heading change is below 8 degrees"; a policy naming another course refuses
with "course_id does not match"; Practice ignores the policy and still
initializes; after restoring the file the positive path runs again. Each
refusal produced exactly one `push_error` from `race_world.gd:190`.

## Source review

### RaceWorld ownership and fail-closed behavior

`src/presentation/race_world.gd:324-337` resolves the drift policy only for
the kinematic backend, solo play, modes `quick_race` and `career`, and current
course IDs. A missing file (`JSON.parse_string` of an empty string yields
null), a course or revision mismatch, or an invalid zone sets `setup_error`
and returns false. `race_world.gd:1131-1133` refuses an attempt when
`RaceSimulation.enable_style_scoring` declines. Both paths were exercised by
the probe. One RaceWorld owns one course instance, one simulation and one
audio mix; `ownership_report()` exposes those counts to the labs.

### All-six style keeps the physical trajectory, planner and rewards safe

`src/race/race_simulation.gd:796-809` refuses style scoring unless the race
is on the grid, the drift-phase revision is set, no Jolt backend is attached,
the zones match the progress course and revision, and the driver is the human.
`race_simulation.gd:525-527` calls `_commit_style` after `advance_tick`; it
only writes `style_state` and reads the already proposed command and drift
records. It never feeds the motor, the Classic planner or RaceState.
`src/simulation/drift_style_policy.gd:17,62-63` caps 80 points per lap and
turn. `src/progression/reward_rules.gd:38-39,54-60` caps style credits at 100
and rejects negative or non-finite input. `race_world.gd:1858-1859,1890`
shows and pays style points only for a classified finish; DNF and abandonment
pass 0.0. The targeted-turn lab replayed identical commands with scoring
disabled and found identical states on all five added courses.

### One shared scenic animation owner: pause and clearance

`race_world.gd:90-94` forwards every `paused` change to
`_scenic_animation_owner`; `race_world.gd:380-383` adopts the owner returned by
`CourseLandmarkBuilder.build_for_course` and syncs it once at setup.
`src/course/stormpeak_turbine_animation.gd:31-41` and
`src/course/alpine_cable_car_animation.gd:31-33,47-48` only advance when not
paused and keep their phase. The turbine lab proves 72 degrees per 60 frames,
return to phase after 300, frame-rate-independent split deltas, a real
RaceWorld pause freezing transforms and a resume continuing from the frozen
phase. The cable-car lab proves the actual pause and resume transitions reach
the owner. No collision bodies or shapes are added.

### Alpine theme selection and candidate exclusion

`race_world.gd:43,723-726` selects `alpine_theme_candidate.wav` only for
`course.alpine_switchback`, otherwise the existing Riviera theme, and fails
setup if the stream cannot be loaded. The 14-check lab confirms both real
Practice scenes select the matching stream with a full forward loop, play
during ticks and pause with the race. Under the normal project import the
theme is QOA (asserted by the audio lab); the isolated 13-check run is the
lab-forced PCM variant. The asset is registered with
`release_inclusion: false` (`assets/manifest.json:2121-2198`), like the other
17 registered assets, so `tools/export_smoke/lib/pack_inventory.py:634-683`
fails a release-purpose package that contains it and allows it only under the
NOT_FOR_DISTRIBUTION smoke stamp. That is the documented release gate.

### Host authority when the last connected host withdraws

`src/input/session_lifecycle.gd:1265-1279` passes hosting only when the host
is among the lost slots and an active human exists; otherwise the host is
unchanged and `no_active_humans` is reported. `session_lifecycle.gd:1255-1260`
re-runs succession after availability changes when the current host is
retired or AI-driven, called from reconnect (`:956`) and replacement
(`:1020`). `unresolved_disconnect_slots()` (`:412-422`) ignores retired slots
during a live attempt, so a withdrawn host's later disconnect cannot block the
survivor's resume. `race_world.gd:2505-2507` lets only the seat owner, or the
host for an unavailable seat, confirm a withdrawal. The 35-check real-scene
lab confirms: P1 host withdraws while P3 is disconnected, stays host with no
eligible survivor, P3 keeps seat, device, binding and ACTIVE status, the cup
stays live and unscored, P3's reconnect moves authority to P3, the race stays
paused until an explicit resume and then advances, and the menu loads.

## Ranked findings

1. **Minor, latent: one animation owner slot per course.**
   `src/course/course_landmark_builder.gd:72,132,157,183` keeps a single
   `animation_owner` variable that each animated landmark overwrites. Today
   Alpine has one `cable_car_line`
   (`content/courses/scenery/alpine_switchback.json:109`) and Stormpeak one
   `turbine_ridge` (`content/courses/scenery/stormpeak_finale.json:144`), and
   the labs count one process owner, so pause coverage is complete. A second
   animated landmark on one course would keep animating while paused, without
   any refusal. Suggested: collect owners in an array, or refuse a resolution
   with more than one animated landmark until the owner model supports it.

2. **Minor, documentation: the Alpine README lists a sidecar that is not in
   the candidate.** `tools/music_lab/scores/ALPINE_README.md:29` lists
   `assets/audio/alpine_theme_candidate.wav.import` among reusable artifacts.
   The archive contains no `*.import` file, and the Alpine runner sets
   importer defaults in its scratch `project.godot` rather than writing a
   sidecar. Runtime behavior is unaffected (the real import is QOA and passes
   the 14-check scene lab). Suggested: drop the row or mark it lab-generated.

3. **Minor, clarity: replacement is a lifecycle capability without a scene
   entry point.** Reconnect is wired at `race_world.gd:2253-2270`; a reused
   index with a different GUID is ignored (`:2259-2260`) and nothing in
   `race_world.gd` or `src/presentation/local_lobby.gd` calls
   `SessionLifecycle.replace_device`. The evidence wording "reconnect or
   explicit device replacement transfers authority" is true at the lifecycle
   layer (909 checks) but is not reachable by a player in the race scene. This
   matches the recorded hardware gap; it should stay listed as open work
   rather than read as a shipped path.

Observation, not a finding: the runtime depends on a `release_inclusion:
false` candidate WAV for every Alpine race and on the Riviera candidate for
the other five, and a missing stream fails race setup
(`race_world.gd:723-726`, `:513-516`). This repeats the existing Riviera
pattern and is covered by the open release gate. Before M9, either the themes
are approved for release or this dependency needs an explicit decision.

## Base comparison (from existing evidence, not re-run on the base)

- At `95075da` the deferred host authority edge was a known open defect
  (`docs/evidence/playable-95075da-checkpoint-20261204.md`). At `a76cb1d` it
  is repaired and independently reproduced (909 and 35 checks).
- Style scoring at the base covered Riviera only (`760d373`: 211, 6, 57).
  Now all six courses resolve authored policies (318 geometry, 42 scene,
  40 parity witnesses, 74 Career).
- Scenery at the base was static Metro and Stormpeak (42, 52) plus Alpine
  cable cars (26). Now Stormpeak has an animated turbine ridge (26) and both
  animated courses share the RaceWorld pause binding (184).
- Audio at the base had one theme. Now Alpine selects its own (14), with the
  same QOA import path (125).

## Unchanged physical limitations and open items

Not verified here and not inferable from these checks: larger cinematic feel,
GPU time, Jolt backend timing and full performance (the optional trial stays
out of production), physical tire and impact behavior, surge activation,
audible listening and loop quality, four-view mix, actual controllers and
hotplug, public provenance and release inclusion, whole game acceptance, M4B
learned styles, and M9 readiness. Labs use scripted input and synthetic device
events. Metro and the other courses were checked for landmark isolation only.

## Artifacts

- This report: `result.md`.
- Private logs: `logs/*.log`, summaries `logs/summary.txt`,
  `logs/summary2.txt`, `logs/summary3.txt`, source hash
  `logs/source-tree-sha256.txt`, drivers `run_labs.sh`, `run_labs2.sh`,
  `run_career.sh`.
- Private project copy with caches: `scratch/project` (contains my
  `review_probe.gd`), `scratch/home*`, `scratch/cache*`.
- Nothing was written into the source archive; an initial `ci.sh test --list`
  created scratch files under `source/tools/ci/out/`, which I removed, leaving
  only the tracked `.gitignore`.
