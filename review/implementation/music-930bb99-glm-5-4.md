# Independent scoped review: runtime music, Roadstorm 930bb99

- Review ID: `6d15be94-e76d-4a10-bab6-0e4e78561ab7`
- Reviewer: pi, provider `zai`, model `glm-5.4` (from `PI_MODEL`/`PI_PROVIDER` in this
  session; reasoning level high). Single reviewer, no subagents or other models used.
- Date: 2026-12-04 (UTC).
- Candidate: revision `930bb99`, scoped delta from base `a76cb1d`. Reviewed tree is the
  plain export at
  `work/agents/continuation-20261203/930bb99-music-review-glm54/source`.
  The export has no Git metadata and Git was not used, so the two SHAs and the
  claimed delta paths are accepted from the dispatch and not independently verified.
  Content fingerprints of the reviewed state (sha256):

  | File | sha256 |
  | --- | --- |
  | `src/presentation/race_world.gd` | `6037d3a3f7d50d3f00e40f05376af8ab7e838775b1d0e8f7fbaae2b176f17792` |
  | `assets/manifest.json` | `b9153c3e0a71fa98541d53771cc2ccd742ab6c22bcab6cf721a2c7f6555131c4` |
  | `tools/music_lab/scores/render_race_theme.py` | `3f4f13ed1ae228915b2803192c6d767d70ded77be7fda03bc8b869d0bb199e29` |
  | `tools/music_lab/scores/validate_theme_selection.gd` | `5bb10817244db86b3660708b294940983c6b4d3ed24a551154beab8dfd5e7dd6` |
  | `docs/evidence/j57-six-course-music-20261204.md` | `87311ca89f445155bcc36c8a6a6407df380be7f9fd47d28b8c99889ddf02aca6` |
  | `docs/evidence/j57-metro-stormpeak-themes-20261204.md` | `8c1fbcff95df58121670210bd4d7a98ac157bf64e4e212c0eb29b69b803b2108` |

- Requirements applied: `plan/IMPLEMENTATION.md`, "Mandatory independent checkpoint
  reviews" (same immutable candidate, separate per-reviewer source and cache
  directories, commands actually run, ranked findings, one of pass / changes
  required / not verified).
- Capability limits: text-only reviewer. No listening, no GUI, no gamepad, no real
  audio device, no export build, no whole-game run. Every Godot run used the Dummy
  audio driver. Nothing here approves audible quality, mix balance, gameplay, a
  package or public readiness.
- Source handling: the export was never modified. All engine runs used a private
  `rsync` copy under a fresh `mktemp -d` directory with private `HOME`,
  `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME` and `TMPDIR`. The two
  negative controls patched only those private copies. Afterwards the export still
  has no `.godot/`, no `.import` sidecars and no file newer than its manifest.

## Verdict

**Pass for the scoped runtime delta, with non-blocking changes required on
evidence and on the release-exclusion record.**

- Runtime course-to-audio binding, loud refusal, full-duration looping, pause and
  teardown: verified in the six real `RaceWorld` scenes with the pinned engine.
- The 54-check result was reproduced from the unmodified validator, and two
  independent negative controls show the validator and the runtime refusal have
  teeth.
- Changes required (non-blocking for this checkpoint): record a reproducible
  command for the validator and wire it into a runner (finding 2); make the
  provenance ledgers match the fact that the six candidate themes are now
  mandatory runtime content (finding 1).
- Not verified: audible loop seams, musical quality, split-screen and local-cup
  pause path, the music volume path, any real audio driver.

## Commands actually run and results

Engine: `/opt/homebrew/bin/godot` resolves to
`/Applications/Godot.app/Contents/MacOS/Godot`, `--version` prints
`4.7.2.stable.official.ed1daf0bf` (the pinned build). Binary sha256
`c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.
The binary's publisher digest was not re-verified against the pinned archive in
this review.

Scratch: `S=$(mktemp -d /tmp/rs-930bb99-glm54.XXXXXX)`, then
`rsync -a <export>/ "$S/project/"` and private XDG/HOME/TMPDIR as above.
The validator in the copy was `cmp`-identical to the export.

1. Import, private cache:

   ```sh
   godot --headless --path "$S/project" --import
   ```

   Exit 0. Zero lines matching `^(ERROR|SCRIPT ERROR|FATAL)` on stderr. Godot wrote
   the six `assets/audio/*_candidate.wav.import` sidecars and six imported
   `.qoa` streams only inside the private copy. The export itself carries no
   `.import` sidecars, so the default import (QOA, no loop) applies.

2. The actual validator, unmodified, all six real `RaceWorld` scenes:

   ```sh
   godot --headless --audio-driver Dummy --fixed-fps 60 --path "$S/project" \
     --script res://tools/music_lab/scores/validate_theme_selection.gd
   ```

   Flags mirror the existing Alpine runner (`run_alpine_godot_check.py`), since no
   command is recorded for this validator anywhere in the tree. Result:

   ```
   RACE_THEME_SELECTION {"checks":54,"failures":[]}
   ```

   Exit 0, 61.86 s wall clock, stderr empty apart from timing, six
   `[menu] main menu ready` lines (each course closed through the real main-menu
   scene change). Count matches the evidence: 6 courses x 9 checks = 54.

3. Reviewer probe (scratch only, `--script res://probe_loop.gd`): for each of the
   six WAVs, the imported resource is `FORMAT_QOA`, 48 kHz, stereo, with the
   import default `loop_mode` 0 and `loop_end` 0. The runtime formula
   `int(round(get_length() * mix_rate))` gives, and this equals the source WAV
   `data` chunk frame count read from the file header in every case:

   | Track | Runtime `loop_end` | Source frames | Equal |
   | --- | ---: | ---: | --- |
   | `race_theme_candidate.wav` (Riviera) | 2880000 | 2880000 | yes |
   | `alpine_theme_candidate.wav` | 2880000 | 2880000 | yes |
   | `emerald_rally_candidate.wav` | 2780690 | 2780690 | yes |
   | `canyon_voltage_candidate.wav` | 2560000 | 2560000 | yes |
   | `metro_sunset_candidate.wav` | 3291429 | 3291429 | yes |
   | `stormpeak_finale_candidate.wav` | 2792727 | 2792727 | yes |

   So the loop covers exactly the authored duration, including the tracks whose
   frame counts are not multiples of the 256-frame QOA block.

4. Negative control A, wrong binding. In a second private copy only,
   `COURSE_THEME_PATHS["course.emerald_rally"]` was repointed to
   `race_theme_candidate.wav`. Same command. Result: exit 1,

   ```
   RACE_THEME_SELECTION {"checks":54,"failures":["course.emerald_rally selects the expected soundtrack","course.emerald_rally loops the full imported duration"]}
   ```

   Six menu closes. The validator detects a mis-bound course.

5. Negative control B, dropped binding. In a third private copy only, the
   `course.stormpeak_finale` entry was removed. Same command. Result: exit 1,

   ```
   RACE_THEME_SELECTION {"checks":49,"failures":["course.stormpeak_finale initializes audio in the normal scene"]}
   ```

   stderr: `ERROR: RaceWorld setup failed: audio setup failed: no race theme assigned
   to course.stormpeak_finale`. Five menu closes (the sixth world never
   initialises). This exercises the refusal path in the real scene: an unassigned
   course does not fall back to another track and does not start a race.

   A first attempt to run A and B in the background was cut off by my own tool
   timeout before completion and was discarded; only the two completed foreground
   runs above are evidence.

6. Hash verification against `assets/manifest.json` (Python `hashlib`, all six
   `race_theme_music` entries): 30 of 30 match, 0 mismatches, 0 missing. That
   covers the six WAV `hashes` and all 24 `technical.source_sha256` values
   (scores, `render_race_theme.py`, `render_music.py`, Alpine lab files).

7. Deterministic re-render, one track, to a scratch path:

   ```sh
   PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/render_race_theme.py \
     --score tools/music_lab/scores/canyon_voltage_candidate.json \
     --output "$S/rerender/canyon_voltage_candidate.wav" --report "$S/rerender/canyon_report.json"
   ```

   Exit 0, `repeat_byte_identical: true`, `failures: []`, reported `wav_sha256`
   `e3c78e04f292ce27de128dc15b8fcc27540c9a67ea3635c9f0fd52c7fe12bb1e`, equal to the
   committed WAV and the manifest. The other three J57 scores were hash-checked
   but not re-rendered.

## Files inspected

`src/presentation/race_world.gd` (lines 42-51, 186-206, 212-266, 706-860, 1195,
1438-1448, 2171-2260, 2439-2495), `assets/manifest.json` (six `race_theme_music`
entries at lines 2022, 2121, 2208, 2293, 2378, 2463; scope and notes),
`tools/music_lab/scores/validate_theme_selection.gd`, `verify_alpine_godot.gd`,
`run_alpine_godot_check.py`, `render_race_theme.py`, `ALPINE_README.md` (grep),
`tools/music_lab/render_music.py` (as renderer dependency),
`content/courses/catalog.json` and course IDs across `content/`, `scenes/`, `src/`,
`export_presets.cfg` (filters, lines 83-84 and the two repeats),
`tools/asset_manifest/manifest_validator.py` (release rule, lines 2497-2524),
`tools/ci/ci.sh`, `tests/`, `.github/` (grep for music references),
`docs/evidence/j57-six-course-music-20261204.md`,
`docs/evidence/j57-metro-stormpeak-themes-20261204.md` (both read in full),
`docs/STATUS.md` (lines 985-1012 and music mentions),
`provenance/OPEN_ITEMS.md` (lines 150-163, 43-44), `provenance/PROVIDER_TERMS.md`
(StepFun row), `plan/IMPLEMENTATION.md` (review requirements), `REVIEW_PROMPT.md`.

Not inspected: other reviewers' reports, the rest of `docs/STATUS.md`, the other
evidence documents, training code.

## Ranked findings

### 1. "Excluded from release" is a manifest flag only; the runtime and the export cannot exclude these tracks, and the ledgers still call them unintegrated

- Class: plan and provenance mismatch. Severity for this runtime checkpoint: none.
  Severity for the release gate: major, must be a tracked blocker.
- Where:
  - `assets/manifest.json` lines 2109, 2198, 2283, 2368, 2453, 2538: all six
    `review.release_inclusion` are `false`, all six `review.status` are `pending`.
  - `docs/evidence/j57-metro-stormpeak-themes-20261204.md:31`: "remain development
    candidates excluded from release". `j57-six-course-music-20261204.md:29`: "All
    race themes remain development candidates."
  - `src/presentation/race_world.gd:42-49` and `729-749`: the six
    `*_candidate.wav` files are the only race music, bound by course ID, and a
    missing or undecodable theme fails race setup.
  - `export_presets.cfg:84` (and 150, 215): `exclude_filter` omits `assets/audio`;
    no `export_filter` is set, so project resources are exported.
  - `tools/asset_manifest/manifest_validator.py:2512-2519`: the only rule is that
    `release_inclusion: true` requires `status: approved`. Nothing consumes the
    flag at export time.
  - `provenance/OPEN_ITEMS.md:160`: names `assets/audio/themes/` (a directory
    that does not exist in this tree) and "unintegrated J57 source" with route
    `claude-code-owner-personal`, while the manifest records the six integrated
    themes as `pi-stepfun` / `step-5-preview`.
  - `docs/STATUS.md:1001-1003`: "These unintegrated tracks still need an eligible
    authoring-route disposition and a listening review."
- Problem: after this delta the candidate themes are mandatory runtime content. A
  package built from this tree ships all six, and a race cannot start without
  them. "Excluded from release" therefore describes an intention with no
  mechanism behind it, and the two ledgers that should carry the blocker describe
  the material as unintegrated and under a different route.
- Consequence: reaching M9 from this state means either publishing unapproved,
  unheard music whose authoring route is only COMPATIBLE-WITH-CONDITIONS
  (`provenance/PROVIDER_TERMS.md:61`), or publishing a game in which no race
  starts.
- Correction: record in `OPEN_ITEMS.md` and `docs/STATUS.md` that the six
  runtime-bound themes (manifest IDs `music.*_candidate_01`) need a disposition
  before any package: listening approval plus rights clearance with the manifest
  `review.status` and `release_inclusion` updated for all six, or replacement
  through an eligible route. Replace the `assets/audio/themes/` row with the
  actual paths and manifest route. Drop the phrase "excluded from release" unless
  an export exclusion exists. Affected gate: M9 and any package; verification:
  manifest validator, an export that lists packed files, and the listening
  record.

### 2. The 54-check validator is not referenced by any runner, test or document, and its invocation is not recorded

- Class: missing evidence and automation. Severity: minor, non-blocking; may
  remain only with a documented disposition.
- Where: `tools/music_lab/scores/validate_theme_selection.gd` exists with its
  `.uid`; a grep of the whole tree for the file name and for `RACE_THEME_SELECTION`
  finds nothing else. `tools/ci/ci.sh`, `tests/`, `scripts/` and `.github/` contain
  no reference to `music_lab`, `render_race_theme` or `race_theme`.
  `docs/evidence/j57-six-course-music-20261204.md:26-27` reports "The latest run
  passed 54 checks" with no command, engine path, exit code or stderr.
- Problem: the headline number for the runtime binding cannot be reproduced from
  the record. I had to reconstruct the command from the Alpine runner. A later
  edit to `COURSE_THEME_PATHS`, a renamed WAV or a committed `.import` sidecar
  (which would break the "default QOA import" check) would not fail CI.
- Consequence: the binding is verified today but unprotected afterwards.
- Correction: add a bounded runner modelled on `run_alpine_godot_check.py`
  (private HOME/XDG, engine version check, fail on `^(ERROR|SCRIPT ERROR|FATAL)`,
  fail unless the JSON shows the expected check count); record the command, exit
  code and the validator sha256 (`5bb10817...`) in the evidence document; call the
  runner from the `ci.sh` test stage or a `tests/` suite. Affected gate: this
  checkpoint's evidence; verification: the runner passes on the candidate and
  fails on the two controls in items 4 and 5 above.

### 3. What the 54 checks do not establish

- Class: missing evidence, mostly acknowledged in
  `j57-six-course-music-20261204.md:29-32`. Severity: minor.
- Where: `validate_theme_selection.gd:55-72`.
- Problem: "enables the theme during play" asserts only `not stream_paused` after
  181 manual `advance_fixed_tick()` calls with physics processing disabled. It
  does not assert that the flow reached `RACING`, that the player is `playing`,
  or that the playback position advanced. The pause check asserts `stream_paused`
  only. Nothing checks that music is silent outside `RACING` (countdown, results),
  which is the behaviour `race_world.gd:829-835` implements. No loop wrap, no
  seam, no local split-screen or cup path (`_apply_local_pause`,
  `race_world.gd:2241-2252`), no `music_volume` path, one mode (practice, one
  participant), Dummy driver only.
- Correction: extend the validator with the flow-state and silence-outside-racing
  assertions and one local-mode course. Listening, seam and mix approval need an
  audio-capable reviewer or a human and stay open.

### 4. Music load failure is fatal to race setup

- Class: design note. Severity: minor, optional.
- Where: `race_world.gd:729-749`, `192-206`, `520-521`.
- Problem: a missing, empty or undecodable theme makes the whole race scene fail
  with `RaceWorld setup failed: audio setup failed: ...`. There is no fallback
  track and no race without music. This is a deliberate loud refusal and is
  consistent with the evidence sentence "An unassigned course returns an audio
  setup error"; negative control B confirms it.
- Correction: decide before M9 whether a shipped game may continue a race with an
  explicit non-fatal "music unavailable" notice. No change needed for this
  checkpoint.

### 5. Small record inconsistencies (optional)

- `assets/manifest.json` entry `music.race_theme_candidate_01` (line 2022 on),
  `review.limitations`: still says the `pi-stepfun` route "still requires
  release-rights disposition under OI-02/OI-03", while `OPEN_ITEMS.md:43-44`
  records that disposition as COMPATIBLE-WITH-CONDITIONS on 2026-11-28 and the
  J57 entries cite it. Pre-existing text, outside the delta.
- `docs/evidence/j57-metro-stormpeak-themes-20261204.md:28-29` still says "Canyon
  and Emerald currently use Riviera's theme". True when written, superseded the
  same day by the six-course document. Add a supersession note so the two records
  do not contradict each other.
- Seeds repeat across entries: Metro and Canyon both use 161803, Alpine and
  Emerald both use 271828. Harmless, the scores differ and all six outputs are
  distinct by hash. Note only.
- The validator's own hash is recorded nowhere, unlike the Alpine validator's.

## Scoped results

| Area | Result | Basis |
| --- | --- | --- |
| Exact course-to-audio binding | Pass | `race_world.gd:42-49`: six keys equal the six catalog course IDs and no others. `_active_event.course_id` is resolved from `event_config`, the cup event or the menu selection (`228-266`) before `_initialize_audio` (`520`). All six select the expected stream; control A fails on a wrong binding. |
| Import fallback and refusal | Pass | No sidecars in the export, default QOA import, runtime builds a fresh `LOOP_FORWARD` stream from the imported bytes. Unassigned, missing, empty or undecodable theme refuses loudly; control B shows the error in the real scene. No silent fallback. See finding 4 for the design choice. |
| Loops | Pass | `loop_begin` 0, `loop_end` equal to the source frame count for all six (probe above); validator confirms in-scene for all six. Audible seam not verified. |
| Pause and teardown | Pass | `_sync_audio_state` (`826-837`) pauses on pause, focus loss and any non-`RACING` state; `return_to_menu` (`2439-2461`) syncs then tears down; `_exit_tree` (`2185-2192`) tears down; `_teardown_audio` (`845-857`) is safe to call twice. Six real menu round trips, no engine errors on stderr. Local-mode pause path not exercised. |
| Manifest CC0 intent | Pass as declared | Six entries: `license_spdx` `CC0-1.0`, `rights_holder_record` `provenance/OWNER_AUTHORITY.md`, `rights_basis` original symbolic score plus procedural synthesis, no external samples, `service_terms_ref` `provenance/PROVIDER_TERMS.md`. 30 of 30 hashes match. Intent only; this review grants no rights. |
| Release exclusion | Changes required | Flag exists and the validator forbids `true` without approval, but nothing excludes the tracks from a package and the ledgers misdescribe them. Finding 1. |
| One deterministic score renderer | Pass | `render_race_theme.py` (one file, one hash in all four J57 entries) uses the committed `tools/music_lab/render_music.py` as a black box, a seeded `random.Random`, no clock or environment input, writes only to `--output` and `--report`. Canyon re-rendered byte-identical. Riviera uses `render_music.py` directly and Alpine uses its own `alpine_candidate.py`, so three generators cover the six tracks; "one renderer" is accurate for the four J57 scores. |
| 54-check reproduction | Pass | Unmodified validator, private copy and caches, exit 0, `checks` 54, no failures. |
| Independent controls | Pass | Control A: 2 expected failures, exit 1. Control B: 1 expected failure, exit 1, refusal message on stderr. Hash verification 30 of 30. |
| Evidence documents | Changes required | Both J57 documents read. Numbers are internally consistent (durations equal frames / 48000; 6 x 9 = 54; 4 x 9 = 36). The reproduction command is missing (finding 2) and "excluded from release" overstates (finding 1). |
| Audible quality, seams, mix | Not verified | No audio capability. |
| Split-screen and cup paths, volume path | Not verified | Not covered by the validator or by this review. |
| Real audio driver, export package, whole game, public readiness | Not verified | Out of scope and not attempted. |

## Disposition summary

- Implementation defects in the scoped delta: none found.
- Plan mismatches: finding 1 (release exclusion and stale ledgers).
- Missing evidence: findings 2 and 3.
- Optional improvements: findings 4 and 5.
- Nothing in this report is a listening approval, a rights clearance, a gameplay
  judgement or a readiness claim.
