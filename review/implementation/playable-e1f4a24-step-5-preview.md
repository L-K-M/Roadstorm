# Independent checkpoint review: Roadstorm e1f4a24

- Reviewer: Step 5 Preview, Pi direct StepFun provider (`PI_PROVIDER=stepfun`, `PI_MODEL=step-5-preview`, medium reasoning), session `01a23ead-a9a3-76e9-9b6c-8d2c6f1e23ac`.
- Review date: 2026-12-04 UTC.
- Candidate: **e1f4a24**, supplied as the coordinator-attested frozen archive. Baseline: `9415859`. This snapshot has no `.git`; I did not call Git or independently derive the SHA from repository metadata.
- Scope: Career replay/save closure (`1f95bff`); Engine/Tires and Highlands (`7fcd4ac`, `5a8467e`); Local Cup race wiring and between-round room retention (`fb28b4f`, `e1f4a24`); Time Attack medal/handling identity (`42b2cf6`); pure drift style scoring (`5db11fb`).
- Verdict: **pass** for the reviewed progression, fixed-roster and local-race slice. No confirmed blocker or major defect was found. This is not visual, audio, hardware, learned-AI, whole-milestone or release approval.

## Primary source and evidence reviewed

I read `plan/IMPLEMENTATION.md`, `docs/GAME_DESIGN.md`, relevant `docs/STATUS.md` entries, and these scoped evidence files:

- `docs/evidence/j49-career-replay-20261204.md`
- `docs/evidence/j54-highlands-engine-20261204.md`
- `docs/evidence/j54-tire-physics-20261204.md`
- `docs/evidence/j50-local-cup-core-20261204.md`
- `docs/evidence/j50-local-cup-races-20261204.md`
- `docs/evidence/j58-time-attack-medals-20261204.md`
- `docs/evidence/j54-drift-style-policy-20261204.md`

Primary implementation inspection covered:

- `src/progression/career_cup.gd`, `career_launch.gd`, `race_progress.gd`, `reward_rules.gd`, `local_cup.gd`, `loadout.gd`
- `src/save/profile_schema_v2.gd`, `profile_session.gd`, `profile_store.gd`, `profile_lock.gd`
- `src/presentation/main_menu.gd` through `src/boot/main_menu.gd`, `race_world.gd`, `local_lobby.gd`, `local_race_presentation.gd`, `game_flow.gd`
- `src/input/session_lifecycle.gd`, `src/race/race_replay.gd`, `race_simulation.gd`, `race_recipe_tuning.gd`
- `src/modes/time_attack_medal_catalog.gd`, `time_attack_session.gd`, `time_attack_records.gd`
- `src/simulation/drift_style_policy.gd`, `arcade_motor.gd`
- Focused Career, Local Cup, replay, save, style and medal validators under `tools/`.

I did not read other reviewers' reports or worker raw logs.

## Independent checks

All executable checks used pinned `godot --version` output `4.7.2.stable.official.ed1daf0bf`. I copied the frozen source subset into `../scratch/stage`, imported there, and used a private canonical `HOME`, `TMPDIR`, XDG data/config/cache tree under `../scratch`. No GUI, network, training, installation, Git operation or additional agent was used.

Commands were run from the private stage with this environment shape:

```sh
ROOT=$(cd .. && pwd -P)
export HOME="$ROOT/scratch/home" TMPDIR="$ROOT/scratch/tmp"
export XDG_DATA_HOME="$ROOT/scratch/data"
export XDG_CONFIG_HOME="$ROOT/scratch/config"
export XDG_CACHE_HOME="$ROOT/scratch/cache"
godot --headless --path "$ROOT/scratch/stage" --import
```

Final checks:

```sh
godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy --fixed-fps 60 \
  --script res://tools/career_race_lab/validate_career_race.gd
# CAREER_RACE_RESULT {"checks":74,"failures":[]}; exit 0.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy --fixed-fps 60 \
  --script res://tools/local_cup_lab/validate_local_cup_rounds.gd
# LOCAL_CUP_ROUNDS_RESULT {"checks":49,"failures":[]}.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy \
  --script res://tools/local_cup_lab/validate_local_cup.gd
# LOCAL_CUP_LAB_SUMMARY {"checks":879,"failures":[]}; exit 0.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy \
  --script res://tools/race_replay_lab/validate_race_replay_lab.gd
# 11 cases, 57 checks, 0 failed; exit 0.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy \
  --script res://tools/drift_style_policy_lab/validate_drift_style_policy.gd
# drift_style_policy checks=40 failures=0; exit 0.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy \
  --script res://tools/save_lab/validate_profile_save.gd
# PROFILE_SAVE_SUMMARY: 12 cases, 157 checks, 0 failed; exit 0.

godot --headless --path "$ROOT/scratch/stage" --audio-driver Dummy \
  --script res://tools/time_attack_race_lab/validate_time_attack_medals.gd
# TIME_ATTACK_MEDAL_RESULT {"failures":[]}; exit 0.
```

Logs are retained in `../scratch/output/`.

The real Career check completed both Coastal rounds and both Highlands rounds through the actual menu/RaceWorld/profile path. It covered fixed roster and rotating grid, Engine 1/0/0 AI tuning against stock-relative expectations, stock human tuning, DNF/withdrawal preserving the pending round, one publication per finish, idempotent old-token rejection, replay confirmation, Highlands completion and durable Meridian award, and the explicit Skyline physics-unavailable state.

The real Local Cup check completed two three-lap rounds through lobby, RaceWorld and returned lobby. It verified the fixed two-device roster, scheduled second course, human car change reaching the authoritative next grid, refusal of Exhibition switching/generic leave/new participant, eight cars, two human cameras, Classic AI, no reward eligibility, cumulative points from real classifications, no rematch of a committed round, and normal return to the retained room. The pure Local Cup core additionally passed all 879 checks across the registered schedules/rosters.

### Check caveats

- My first Career attempt used a noncanonical private `HOME` containing `..`. Godot's virtual `user://` directory handling then opened the project directory, causing profile-lock refusals. A direct probe isolated this to the test environment; rerunning with a canonical absolute private HOME passed. The only Career-lab modification was an added diagnostic print in the scratch copy; production source was unchanged.
- The first replay attempt omitted the stage's `tools/seeded_race_lab` dependency and failed to parse. After copying that dependency into the scratch stage, the complete replay suite passed. Godot returned status 0 for the parse failure, so I treated log contents, not status alone, as authoritative.
- The Local Cup race lab printed its complete 49-check passing summary, but the Godot process did not terminate during the following approximately 10 seconds and continued consuming CPU. I terminated only that reviewer-started process after preserving the summary. Thus the race assertions passed, but clean lab-process teardown was not verified. I found no corresponding production transition failure in the passing round transitions.

## Ranked findings

### 1. Verification limitation: Local Cup lab teardown after a passing summary

- Severity: minor evidence/test-harness issue, not a confirmed gameplay defect.
- Reproduction: run `tools/local_cup_lab/validate_local_cup_rounds.gd` as above; after `LOCAL_CUP_ROUNDS_RESULT {"checks":49,"failures":[]}`, observe the process remaining alive at full CPU until terminated.
- Impact: the passing behavior is recorded, but the command did not demonstrate clean shutdown. This should be checked by the test owner before treating the lab as a clean CI gate.
- Suggested correction: investigate the lab/SceneTree teardown after `quit()`, or add a bounded wrapper that distinguishes summary success from process-exit success. No production change is justified by the available evidence alone.

No confirmed implementation bug was found in duplicate/stale rewards, loss of completed results, invalid profile publication, joined-device/participant binding, fixed Local Cup rosters between rounds, Engine/Tires application, medal identity binding, or the pure style policy.

## Intentionally pending work, not defects in this slice

The reviewed evidence explicitly registers these as open:

- Device replacement and withdrawal UX/integration.
- Applying Garage loadouts to human entrants.
- Chassis physics, and therefore playable Skyline/Storm Tour Career presets that require it.
- Learned production Roadstormers; current Career/Local Cup evidence is Classic Only.
- Physical controllers and four-device hardware verification.
- Live simulation integration of drift style points, style credits and automatic exit surge. `5db11fb` is a pure policy; current race reward calls still supply `0.0` style points.
- Time Attack medal experience calibration and garage/assist medal coverage.
- Final visual/audio handling, performance, milestone and release acceptance.

These pending items were not counted as regressions in e1f4a24. No go/no-go conclusion is made for them.
