# Scoped independent recheck: 3108eec audio fixes after cba06a8

Coordinator's invocation record: GLM 5.4 via Pi (`PI_PROVIDER=zai`).

## Route and candidate

- Route: Pi coding agent, provider `zai`, model `glm-5.4` (`PI_PROVIDER=zai`,
  `PI_MODEL=glm-5.4`, reasoning high). No subagents, Git, network or GUI were
  used. No other reviewer report was read.
- Candidate: plain archive
  `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/3108eec-audio-recheck-glm54/source`
  (no `.git`). The identity `3108eec` comes from the task and the directory
  name; I could not confirm the commit hash.
- Identifying SHA-256 values:
  - `tools/race_world_audio_lab/validate_race_world_audio.gd`:
    `04bc60240799ef576917ab1c2f5cfb050b2f20dc7efbeef0ab55f86b17b55021`
  - `assets/manifest.json`:
    `e8d6091607613f87019c446d0b959af30d7d4940134e0a6edb497057bcf52e0d`
  - `tools/asset_manifest_lab/check_candidates.py`:
    `bbd4c4f5f92ad1c9996438821cb1f7c523913016ba6660d88340957b5338396b`
- Engine: `/opt/homebrew/bin/godot` resolves to
  `/Applications/Godot.app/Contents/MacOS/Godot`, sha256
  `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.
  `--version` prints `4.7.2.stable.official.ed1daf0bf`, equal to
  `version_string` in `tools/toolchain/pin/engine.txt`. That is the same pin
  check `run_validation.sh` applies; the pin records no binary digest, and I
  did not repeat the publisher-digest verification.

## Commands as run

`SRC` is the archive above. `PRIV` was `/private/tmp/rs-recheck-3108eec.BjZBQi`,
created with `mktemp -d` and deleted after the run. `LOCK` is the existing
`/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/godot-test.lock`
(opened as found, still 0 bytes with its 2026-12-03 17:42 mtime afterwards).

```sh
rsync -a --exclude=.git --exclude=.godot --exclude=work --exclude=tools/ci/out \
  --exclude=__pycache__ --exclude='*.pyc' "$SRC/" "$PRIV/stage/"

# every engine call used this environment and wrapper:
#   env HOME="$PRIV/home" TMPDIR="$PRIV/tmp" XDG_CACHE_HOME="$PRIV/cache" \
#     XDG_CONFIG_HOME="$PRIV/config" XDG_DATA_HOME="$PRIV/data" \
#     timeout -k 5 180 /usr/bin/lockf -k -w -t 120 "$LOCK" /opt/homebrew/bin/godot ...
... --version
... --headless --audio-driver Dummy --path "$PRIV/stage" --import
... --headless --audio-driver Dummy --fixed-fps 60 --path "$PRIV/stage" \
    --script res://tools/race_world_audio_lab/validate_race_world_audio.gd -- --case=integration

cd "$SRC" && PYTHONDONTWRITEBYTECODE=1 python3 tools/asset_manifest_lab/check_candidates.py --root .
cd "$SRC" && PYTHONDONTWRITEBYTECODE=1 python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes   # supplementary
```

`HOME` is an absolute private path. The import cache went to
`$PRIV/stage/.godot` (19 MB). Godot also wrote
`$PRIV/home/Library/Application Support/Godot/editor_settings-4.7.tres` and
`app_userdata/Roadstorm Racer!/logs` under the private HOME, which shows the
redirection took effect. The XDG directories stayed empty.

## Outcomes

| Step | Exit | Time | Result |
| --- | --- | --- | --- |
| `--version` | 0 | 0 s | `4.7.2.stable.official.ed1daf0bf` |
| `--import` | 0 | 4 s | 706 log lines, no `ERROR`, `SCRIPT ERROR`, `FATAL` or `USER ERROR` lines; one unrelated `WARNING: Detected another project.godot at res://tools/tick_probe. The folder will be ignored.` |
| validator, `--case=integration`, Dummy | 0 | 21 s | `RACEWORLD_AUDIO_RESULT {"checks":133, ... "failures":[], "pass":true, ...}`, `CHECKS_TOTAL=133 CHECKS_FAILED=0` |
| `check_candidates.py --root .` | 0 | 0.1 s | `checked 24 entries, 78 unique output paths`, `engine-family evidence: 4 families, 12 WAVs, 1 manifest, 1/1 technical checks, 9/9 deliberate-failure probes`, `candidate registry checks: PASS` |
| `validate_manifest.py --check-hashes` (supplementary) | 0 | 0.1 s | `asset manifest validation: PASS (0 error(s), 0 warning(s))` |

The validator log holds exactly one `ERROR:` line, the deliberate
invalid-profile refusal (`effects_volume = "loud"`):

```
ERROR: RaceWorld setup failed: audio setup failed: profile volumes must be finite numbers in [0, 1]
   at: push_error (core/variant/variant_utility.cpp:1023)
       [0] _ready (res://src/presentation/race_world.gd:200)
       [1] _run (res://tools/race_world_audio_lab/validate_race_world_audio.gd:207)
```

It matches the string `run_validation.sh` allow-lists. `[menu] main menu ready`
appears twice: once for the menu the validator instantiates, and once after
`CHECKS_TOTAL`, because `return_to_menu()` queues `call_deferred("_transition_to_menu")`
and that scene change runs after the validator's single `_process` call
returns. No check depends on it.

## Test change inspection: does it exercise the focus callbacks?

The change in `validate_race_world_audio.gd` is five added lines before the
existing menu focus checks:

```gdscript
if AudioServer.get_driver_name() == "Dummy":
	menu._menu_music.play()
check(menu._menu_music.playing, "menu focus probe has an active soundtrack")
```

- Production code (`src/boot/main_menu.gd`) is unchanged: `_start_menu_music()`
  calls `play()` only when the driver is not `Dummy`, and `_notification()`
  sets `_menu_music.stream_paused = true` on `NOTIFICATION_APPLICATION_FOCUS_OUT`
  or `NOTIFICATION_WM_WINDOW_FOCUS_OUT` and `false` on the matching focus-in
  pair. The comment in the test is therefore accurate for the Dummy route.
- The probe now runs FOCUS_OUT then FOCUS_IN on a stream that is playing. The
  `playing` check passing under Dummy shows the explicit `play()` takes
  effect on the imported WAV within the same `_process` call, with no frame in
  between. The pause and resume checks are not vacuous: a new player starts
  unpaused, only the handler sets the flag between the two calls, and the
  second check sees it cleared again.
- Before this change the same focus checks ran against a menu player that was
  never started on Dummy (derived from reading the base validator; I did not
  run the base). They showed only that a flag toggled on an idle player. The
  change closes that gap, and the count rises from 132 to 133.
- Limits that remain, none caused by this change:
  1. `_notification()` is called directly on the node. That runs the script
     handler, not the engine's notification propagation or a real OS focus
     event. This matches the existing RaceWorld focus checks in the same lab
     and is adequate for a headless run.
  2. Only the `APPLICATION_FOCUS_*` branch is exercised. The
     `WM_WINDOW_FOCUS_*` branch of the handler is untested here.
  3. On Dummy the test forces playback through a seam, so this route cannot
     detect a regression in the production `!= "Dummy"` gating. The CoreAudio
     half of the recorded "133 checks on both Dummy and CoreAudio" claim is
     not verified by this recheck.

## Registry reference metadata

- `check_candidates.py` passes for all 24 entries. Every entry keeps
  `review.release_inclusion = false` and `review.status = "pending"`.
- Against the cba06a8 review snapshot
  (`../cba06a8-presentation-review-glm54/source`, identity taken from its
  directory name), the unchanged `check_candidates.py` reports
  `FAIL (14 failure(s))`: assets 6 to 12 (the seven `codex-main-session`
  reward cars) and 15 to 21 (seven music themes) lacked OI-01, OI-02 and OI-03
  in `review.limitations`. The candidate passes where that snapshot fails.
- The manifest difference is limited to one added sentence in each of those 14
  `review.limitations` arrays. The sentences match `provenance/OPEN_ITEMS.md`:
  OI-01 is the dedication and rights basis, OI-02 is the `pi-longcat`
  conditional disposition, OI-03 is the `pi-stepfun` conditional disposition,
  and OI-13 covers undisposed authoring routes including the Codex
  coordinator. "OI-02 and OI-03 ... for LongCat and StepFun respectively" is
  the right order. Hashes, source and output paths are untouched.
- A sweep of 285 path-like references in the 24 entries found three that do
  not resolve in the archive. All three are pre-existing `work/learning-venv`
  strings in the font and two learned-model entries, outside this change.

## Tree comparison against the cba06a8 review snapshot

`diff -rq` excluding `.godot`, `work` and `__pycache__` shows no difference
under `src/`, `scenes/`, `project.godot`, `export_presets.cfg` or `assets/`
other than `assets/manifest.json`. So runtime code, including the menu music
gating, and release flags are unchanged. The snapshot is not a direct parent:
the comparison also picks up intermediate coordinator records
(`docs/STATUS.md`, `provenance/OPEN_ITEMS.md`, `provenance/routes.json`, three
`docs/evidence/j57-*.md`, new evidence and review reports) and a
`tools/licenses_lab/licenses_checks.gd` label update. Those are outside this
recheck and I did not review them.

## Findings

No important finding in the scoped changes.

Minor, optional:

1. `tools/race_world_audio_lab/README.md` does not mention the new
   active-playback menu focus probe, and `run_validation.sh` still relies on
   headless defaulting to `Dummy` rather than passing `--audio-driver Dummy`.

## Scoped verdict

PASS within scope. On the pinned engine under `--headless --audio-driver
Dummy --fixed-fps 60` with a private HOME and an isolated import cache, the
integration case reports 133 checks, 0 failed, with only the existing
deliberate refusal error. `check_candidates.py` passes for 24 entries. The
test change exercises the real menu `_notification` focus handler on an
actively playing stream. Runtime code and release flags are unchanged
relative to the cba06a8 snapshot.

Not verified by this recheck: the CoreAudio route and anything audible,
commit identity of the archive, publisher digests of the engine binary, the
`intentional_failure` case, `tools/ci/ci.sh`, the fixture and schema suites,
export smoke, and every audio, gameplay or release-readiness claim.

## Hygiene and artifacts

- The source archive was not edited: an `rsync -rcn` checksum comparison
  between the source and the stage, excluding `.godot`, reports zero drift,
  and no `work/`, `.godot` or new `__pycache__` exists in the source.
- Nothing was written to the shared checkout or the real home directory by
  this run.
- Saved beside this report: `validator.log`, `import.log` and
  `commands.sh.txt` (exit codes, durations and the wrapper script). The
  private stage was deleted.
