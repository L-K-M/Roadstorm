# Independent review: Roadstorm runtime music changes (scoped)

Reviewer: Command Code agent, this session; no delegated review models, no Git/network/GUI/listening.
Candidate revision: `930bb9917c5c545e8131d95d97d4ce939744234b` (HEAD/main snapshot), scoped delta from `a76cb1dbfe3bfe9651121cf79b8efda1759a0f99`.
Scope: `src/presentation/race_world.gd`, `assets/manifest.json`, `tools/music_lab/scores/*` (and `validate_theme_selection.gd`).

## Commands and results

- `git diff --stat a76cb1d..930bb99` -> 14 files, +28,299 (4 new WAVs, 4 score JSONs, renderer, validator delta).
- Godot pinned `4.7.2.stable.official.ed1daf0bf`, isolated scratch copy under `work/`, private XDG cache/config/data/tmp. Headless import + `--audio-driver Dummy --fixed-fps 60` run of `tools/music_lab/scores/validate_theme_selection.gd` -> `RACE_THEME_SELECTION {"checks":54,"failures":[]}` (exit 0). Six real `RaceWorld` scenes, distinct QOA streams, selection, full-duration forward loop, pause, return-to-menu.
- Hash verification of all 6 theme WAVs against `assets/manifest.json` -> all 7 listed hashes MATCH (6 WAVs + alpine manifest).
- Deterministic renderer reproduction: `render_race_theme.py --verify` on `emerald_rally_candidate.json` -> exit 0, re-render byte-identical, `wav_sha256 0a9ebda...` matches manifest.
- Evidence read: `docs/evidence/j57-metro-stormpeak-themes-20261204.md`, `docs/evidence/j57-six-course-music-20261204.md`.

## Inspected bindings and behavior

- `race_world.gd` `COURSE_THEME_PATHS` maps all six course IDs to distinct WAVs. Unknown course id -> `COURSE_THEME_PATHS.get(...) == ""` -> `_audio_reject("no race theme assigned to ...")` (refusal, no fallback to another theme).
- Imported WAV null/empty -> `_audio_reject("race theme WAV could not be loaded")`.
- Fresh `AudioStreamWAV` copy avoids cached-resource pinning; `LOOP_FORWARD`, `loop_begin=0`, `loop_end = round(length * mix_rate)`; rejects `<= 0`.
- `_music_player.stream_paused` follows `paused or !focused or !RACING`; `_teardown_audio()` stops/frees player on menu return.
- Manifest: all music entries `license_spdx CC0-1.0`, `release_inclusion false`, open items `OI-01/OI-02/OI-03`; rights basis states intended CC0 dedication, not cleared.

## Ranked verified defects

1. None blocking the scoped runtime binding/validation. The 54-check run passed and all six course bindings resolve to distinct imported streams.
2. Minor doc staleness: `j57-metro-stormpeak-themes-20261204.md` states Canyon/Emerald "currently use Riviera's theme"; superseded by the six-course binding and `j57-six-course-music-20261204.md`. Update for consistency.
3. Minor evidence mismatch: metro/stormpeak doc reports 36 checks for four tracks; current validator reports 54 for six. Refresh evidence wording to match current validator.
4. Release-rights not cleared: manifest keeps `release_inclusion false` and OI-01/02/03 open; CC0 is intent only. Not a code defect but a release gate.

## Verdict

Scoped result: **pass (changes not required)** for course-to-audio binding, import refusal, loop/pause/teardown, distinct QOA streams, and deterministic renderer reproduction. Not verified: listening/audible seam quality, compressed-decoder (QOA) seam perception, four-player mix, and release-rights clearance. No code changes made.
