# Independent scoped checkpoint review: main-menu/Garage and results music delta

Reviewer: Beam (Command Code session; exact provider/model not disclosed by runtime)
Date: 2026-12-04
Candidate: cba06a8 "Play original music in menus and results" (immutable plain archive; base 930bb99 "Give every circuit a distinct race theme")
Scope: src/audio/music_loop.gd, src/boot/main_menu.gd, src/presentation/race_world.gd, new manifest entries (music.menu_theme_candidate_01, music.results_theme_candidate_01), audio/race labs, evidence doc.

Files inspected: src/audio/music_loop.gd, src/boot/main_menu.gd, src/presentation/race_world.gd, assets/manifest.json (new entries), tools/race_world_audio_lab/validate_race_world_audio.gd, tools/arcade_rush_race_lab/validate_arcade_rush_race.gd, tools/music_lab/run_validation.sh, docs/evidence/j57-menu-results-music-20261204.md.

Verification limitations: headless Dummy audio only; no actual listening, audible seam approval, four-view mix approval, hardware/platform, or OS focus events. All Godot runs used the pinned engine 4.7.2.stable.official.ed1daf0bf in private XDG/HOME (absolute, pwd -P normalized) against a private snapshot of the archive. No Git mutations, network, or shared writes.

Commands and results:
- Engine pin: `/opt/homebrew/bin/godot --version` -> 4.7.2.stable.official.ed1daf0bf (matches tools/toolchain/pin/engine.txt).
- race_world_audio_lab (all): 132 checks, 1 failure ("menu pauses on focus loss"); intentional-failure proof passed (2 checks, 1 deliberate failure).
- arcade_rush_race_lab: 28 checks, 0 failures (full clear + timeout path; rematch restores course theme; deadline results use results theme).
- music_lab: PASS (1 check + 5 deliberate-failure probes).
- asset manifest: `validate_manifest.py --check-hashes` PASS (0 errors, 0 warnings); `check_candidates.py` FAIL (14 failures, incl. the 2 new entries).
- Independent checksums: menu_candidate.wav sha256 a5de5e78... and results_candidate.wav sha256 39219451... both match manifest.
- QOA decoded loop duration: menu 40.0 s / 1,920,000 frames; results 16.0 s / 768,000 frames (format=QOA, 48 kHz stereo). Negative control (data.size()/4) disagrees, confirming decoded-length formula.

Ranked findings:
1. Minor - Headless focus-pause verification failure. src/boot/main_menu.gd `_start_menu_music` gates `_menu_music.play()` on `AudioServer.get_driver_name() != "Dummy"`. Under the Dummy driver the player never plays, so `stream_paused` does not persist and the lab's "menu pauses on focus loss" check fails. Real (non-Dummy) playback is unaffected. Verified. Fix: align with race_world (unconditional play) or track paused state explicitly; alternatively scope the lab check to non-Dummy. Affected: menu focus/teardown verification.
2. Minor - Candidate-registry metadata gap. The two new manifest entries' review.limitations omit OI-01/OI-02/OI-03 references, so check_candidates.py fails for them (14 total, 12 pre-existing). validate_manifest.py still reports 0 warnings. Fix: add OI references to limitations (metadata only, no source change). Affected: manifest contract.
3. Minor - Evidence accuracy. docs/evidence/j57-menu-results-music-20261204.md states the audio lab "passed 132 checks"; actual run is 131 passed + 1 failed. Correct the count/wording. Affected: evidence record.
4. Optional - src/boot/main_menu.gd `_exit_tree` stops and nulls the stream but leaves `_menu_music` referencing the freed child; cosmetic only. Not required for pass.

Development-only candidate: verified. Both WAVs have review.status "pending", release_inclusion false, limitations noting release inclusion and listening approval remain open. No release inclusion claimed.

Scoped verdict: changes required (minor). Core behavior verified: one music player retained across Garage, Music slider updates gain immediately and on profile apply, QOA loop durations correct, WAV hashes match, race results/rematch/timeout paths switch themes and mute engines (arcade rush 28/28), teardown releases audio. Not verified: audible quality, seam quality, four-view mix, real OS focus events, hardware/platform.
