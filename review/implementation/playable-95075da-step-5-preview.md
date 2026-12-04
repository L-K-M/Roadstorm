# Independent scoped implementation checkpoint: 95075da

## Verdict

**PASS for the exercised scope. No new blocker or required production-code change found.** This is not milestone M0-M9 acceptance, release acceptance, or evidence for the known open gates below.

## Identity and constraints

- Provider/model reported by the session: **StepFun / `step-5-preview`**, Pi, medium reasoning. No helper or subagent was used.
- Assigned immutable revision token: **`95075da`**. The supplied task and exported source did not contain the full 40-character commit SHA or Git metadata. I did not run Git or infer a full SHA.
- Exported source-tree digest, before checkpoint artifacts: **`b22233fe01df31a6295a6b559633e33a79d9950fd3fba877baa6cfad331d3ee8`**. Method: SHA-256 of the sorted `SHA-256  relative-path` list for all regular files, excluding the checkpoint scratch/runtime directories and checkpoint logs.
- Selected production input hashes:
  - `src/progression/local_cup.gd`: `0f3cfed06b03ea7fc55edd74942f2d8702d1a22caa248cff6abb5e87d6db2bbf`
  - `src/presentation/local_lobby.gd`: `1d74a43b8c4dfd0099a672851c952b7709152a38a23f2429dcdf66b69dd53d75`
  - `src/presentation/game_flow.gd`: `ca3681457dd6b248870cac9e77610d8f715203e4cb3a975e8eb96f993f5b953a`
  - `src/presentation/race_world.gd`: `5a458ca48ae5ff8943e95aca1f2349c32f9fd0f4f668720e4e9950eb1dd30f75`
  - `src/course/course_landmark_builder.gd`: `a3e3399fbb1461d3cf065eb9738a772ead81a0d4ec73a979045fb72c71e2e85a`
  - Metro scenery: `267f8cc4a107c5c38a4e55bb168d95ad682896b4623a52c3d3c29505b33767a3`
  - Stormpeak scenery: `554821a1a2b576c76d39b6d7cf5cd842a5aa206b55259e8a15dff8881daa4a48`
- Tool: `/opt/homebrew/bin/godot`, **`4.7.2.stable.official.ed1daf0bf`**.
- No network, GUI, Git command, real profile, or production-code edit. Tests used a copied source tree with a private `.godot/` cache and private HOME/XDG data/config/cache directories.
- No current second-reviewer report was accessed. A broad documentation grep unexpectedly surfaced matches from the older `playable-adc399b-step-5-preview.md` report; those lines were not used as evidence or as a substitute for the independent runs. This constraint exposure is disclosed rather than omitted.

## Commands and observations

All paths below are under this checkpoint's `source/`. Scratch project: `.checkpoint-95075da-scratch`. Each Godot invocation had `HOME`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, and `XDG_CACHE_HOME` redirected into `.checkpoint-95075da-{runtime,data,config,cache}`.

```sh
godot --version
# 4.7.2.stable.official.ed1daf0bf

godot --headless --editor --import --quit --path "$PWD/.checkpoint-95075da-scratch"
# IMPORT_EXIT=0

godot --headless --fixed-fps 60 --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/local_cup_lab/validate_local_cup_garage_live.gd
# exit 0; LOCAL_CUP_GARAGE_LIVE_SUMMARY {"checks":88,"failures":[]}

godot --headless --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/local_cup_lab/validate_local_cup_garage.gd
# exit 0; LOCAL_CUP_GARAGE_SUMMARY {"checks":159,"failures":[]}

godot --headless --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/local_lobby_lab/validate_local_lobby.gd
# exit 0; LOCAL_LOBBY_RESULT checks=107 failures=0

godot --headless --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/local_cup_lab/validate_local_cup.gd
# exit 0; CHECKS_TOTAL=914 CHECKS_FAILED=0

godot --headless --fixed-fps 60 --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/local_cup_lab/validate_local_cup_withdrawal.gd
# exit 0; LOCAL_CUP_WITHDRAWAL_RESULT {"checks":34,"failures":[]}

godot --headless --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd
# exit 0; CHECKS_TOTAL=42 CHECKS_FAILED=0

godot --headless --path "$PWD/.checkpoint-95075da-scratch" \
  --script res://tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd
# exit 0; CHECKS_TOTAL=52 CHECKS_FAILED=0
```

The required Garage run printed its machine-readable summary and exited 0 without an engine error, script error, leak warning, or forced timeout. Its two real three-lap rounds used keyboard/synthetic-pad controls through the normal fixed-tick path, submitted actual classifications, and returned through the lobby.

Observations:

- Garage: eight cars and two human slots; scheduled Riviera/Emerald rounds; motor tuning and paint checked for every entrant; per-car frozen receipt equality checked in round two; replacement selected profile did not change the active cup's loadouts; between-round car switch retained that car's frozen configuration; `reward_eligible` was false.
- Stock/local: all 914 core rules, 107 lobby checks, and the separate 34-check live withdrawal regression passed.
- Metro: three merged meshes, 3,372 triangles, 21 material surfaces, zero landmark collision bodies, bridge clearance 12.274 m.
- Stormpeak: five merged meshes, 2,544 triangles, 20 material surfaces, zero landmark collision bodies, portal clearance 9.09641408920288 m.
- Both landmark labs rebuilt the canonical overlay and compared road body/shape identities, transforms, masks, gates, and start grid against the unmodified real scene.
- Import emitted an existing nested-project warning for `tools/tick_probe` and two Unicode/NUL parsing warnings. None of the seven test logs emitted engine/script errors or leak warnings. `CHECKS_FAILED=0` text caused a naive diagnostic grep to flag three otherwise clean test logs; it is not a failure.

Logs: `.checkpoint-import.log`, `.checkpoint-garage.log`, `.checkpoint-garage-rules.log`, `.checkpoint-lobby.log`, `.checkpoint-rules.log`, `.checkpoint-withdrawal.log`, `.checkpoint-metro.log`, `.checkpoint-stormpeak.log` in this checkpoint's `source/`.

## Code review findings

### Ranked defects

1. **Known existing blocker, not independently reclassified as introduced by this scope: deferred host authority for withdrawal after disconnect.** The task explicitly identifies this as affecting the pre-existing withdrawal path. The passing withdrawal lab covers a connected non-host, exact-seat confirmation, classification, AI replacement, and last-human termination; it does not establish correct deferred host authority after a disconnect. This remains an open blocker for that behavior and must not be redacted from acceptance. I did not reproduce it or perform commit-lineage analysis, so I cannot independently attribute it to any listed commit.
2. **P3 stale Stormpeak lab documentation:** `tools/stormpeak_landmarks_lab/README.md:27` still says 2,376 triangles and 24 material surfaces. Current evidence and the independent real run show 2,544 triangles and 20 surfaces. This is a documentation mismatch, not a gameplay blocker and not a reason to change production code in this checkpoint.
3. **No new confirmed production defect** in terrain/collision ownership, frozen per-car receipts across rounds, Stock/Guest defaults, or Local Cup reward/write behavior.

### Ownership and integrity review

- `CourseLandmarkBuilder` creates visual mesh groups under separate authored roots. It does not create collision bodies or alter road source data. Metro/Stormpeak use visual-only geometry, and their real labs verified unchanged road collision identities/masks after detached rebuilds. Static landmark absence of collision is consistent with the stated scope, not evidence of drivable landmark physics.
- `LocalCup._frozen_loadouts` validates the selected profile, resolves each unlocked car once, and deep-copies the resulting per-car loadout. `frozen_loadout` returns a deep copy; `event()` attaches a fresh copy to each grid row. `snapshot()` also deep-copies loadouts. The caller's later profile replacement cannot mutate the owned cup.
- `complete()` binds a result to the pending event token and scheduled course, validates the full classification, and refuses conflicting replay. Withdrawal car changes are refused while pending. The live Garage run exercised receipt stability across both rounds and a between-round car switch.
- `GameFlow` derives reward eligibility from mode/outcome and rejects a contradictory supplied flag. Local Cup is distinct from solo Career. `LocalCup` performs no profile-store access or writes. The live runs confirmed reward-ineligible results; the selected-profile replacement remained external to the session.
- The lobby defaults to Stock, restricts Garage to a valid saved profile with unlocked cars, and locks mode once the cup is pending. These are supported by the 159/107 checks and static call-path review. A separate physical Guest UI session was not run in this checkpoint.

## Scoped decision and limits

**PASS** for the requested pinned real two-round Garage Cup, short stock/local routing/rules regression, both Metro and Stormpeak labs, and the bounded ownership/receipt/reward review. **No production changes required from this checkpoint.** The stale README count may be corrected as documentation follow-up.

**Not verified:** full commit-lineage attribution without Git; the deferred-host-authority/disconnect withdrawal bug; physical controllers; four-human driving; Jolt 4.0 ms; rendered/final visuals and audio; complete provenance and notices; M4B; release checks or release acceptance. Headless geometry and scripted gameplay do not close those gates.
