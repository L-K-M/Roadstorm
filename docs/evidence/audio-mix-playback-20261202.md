# M3.4 AudioDirector backend adapter evidence

Date: 2026-12-02. Scope: pinned-Godot headless backend behavior with the Dummy
audio driver. This record does not establish audible output, mix quality,
hardware playback or M3 acceptance.

## Source identity

- Checkout HEAD: `95edb17073cfcce8dde47cd6fded448988fd693f` (read only; this
  worker did not mutate Git).
- The owned implementation files were new/untracked, so HEAD alone does not
  identify them. SHA-256 at the passing run:

| File | SHA-256 |
| --- | --- |
| `src/audio/audio_mix_player.gd` | `9a3623a54d6d8d376bfbe29871e83fbb4c9ffdf94e5f78b66732c3fbbec37e88` |
| `tools/audio_mix_playback_lab/README.md` | `5cb421c09a913ad70d729e834a0654b9b1d178d7015618c9042c8771d030db7b` |
| `tools/audio_mix_playback_lab/run_validation.sh` | `a43199ddc701b80241d93072149b2fdfca90e604c3459cd78ec085752ad320f1` |
| `tools/audio_mix_playback_lab/validate_audio_mix_playback.gd` | `1a925302512d3b54000955b241b1a687e52efd08299f95ad297b78eb989e0822` |

The runner staged an isolated rsync copy excluding `.git`, `.godot`, `work`,
`tools/ci/out` and Python caches. Import and validation did not use the shared
checkout's `.godot` cache.

## Exact passing command

```sh
tools/audio_mix_playback_lab/run_validation.sh \
  --private-dir work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/private/final3 \
  --log work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/logs/final3-main.log \
  --timeout 180 --overall-timeout 300
```

Run from the repository root. Final exit status: 0. The engine probe reported
`4.7.2.stable.official.ed1daf0bf`; validator metadata reported Godot 4.7.2 stable,
official hash `ed1daf0bf001b61586d9930840f2f1394092c079`. Every engine call had a
180-second watchdog and the run a 300-second outer deadline. The runner reported:

```text
CHECKS_TOTAL=654 CHECKS_FAILED=0
AUDIO_MIX_PLAYBACK_FAILURE_PROOF {"checks":4,"failures":["deliberate failure: sixteen voices asserted zero (actual=16 expected=0)"],"pass":false,"schema":"roadstorm.audio_mix_playback.failure_proof.v1"}
CHECKS_TOTAL=4 CHECKS_FAILED=1
[audio-mix-playback] PASS (isolated project: .../private/final3)
```

The validator and deliberate probe both ran with `--headless --audio-driver
Dummy --fixed-fps 60`. The validator checks the actual driver name and exits 2
for a non-Dummy driver. The deliberate probe observed 16 real child nodes before
asserting zero, reported `pass=false`, and exited 3. The import and both validator
logs passed the runner's engine/script-error gate.

| Case | Checks | Failed |
| --- | ---: | ---: |
| setup_and_streams | 143 | 0 |
| token_mapping | 102 | 0 |
| admission_changes | 65 | 0 |
| pause_mute | 157 | 0 |
| atomic_refusals | 18 | 0 |
| steady_state | 93 | 0 |
| teardown_reset | 76 | 0 |
| **Total** | **654** | **0** |

## Behavior measured

- Setup created exactly 16 `AudioStreamPlayer` children, each with its assigned
  stream, and all 16 reported playing on the Dummy driver. Reference streams were
  real 16-bit mono looping WAV resources at the requested 8000 Hz. Invalid short
  assignments and a zero-length stream created no players. Completed setup was
  idempotent.
- All eight engine/tire pairs mapped by `stream_token = car_id * 2 + kind`.
  Every player's pitch matched its director target and its dB matched within
  `1e-5`, allowing for Godot's float32 volume representation. Full participation
  retained 16 global headroom under the 32-voice budget.
- A five-voice director started exactly its five admitted tokens and no others.
  Reversing priority remapped admission to tokens `[14, 15, 12, 13, 10]` without
  replacing any of the 16 player instances. Empty participation stopped all
  voices; restored participation started only the five admitted voices.
- Pause and mute retained all 16 admitted nodes, applied -80 dB, and suspended
  reported playback. Repeat apply was stable. Unpause/unmute resumed the admitted
  voices with their prior pitch/gain. A paused initial setup started no voices;
  resume started all 16. The Dummy driver reports a stream-paused player as not
  `playing`, so the lab checks retained node/admission behavior rather than
  interpreting that flag as physical silence.
- A rejected director update and four malformed committed-target probes (invalid
  token, nonfinite pitch, out-of-range dB and duplicate token) each preserved a
  complete backend fingerprint: child count, setup state, every player/stream
  instance ID, playing/paused flags, pitch and dB.
- Over 1000 changing accepted updates, `Performance.OBJECT_COUNT` stayed at 1731,
  orphan nodes stayed at 0, all 16 player and stream instance IDs stayed fixed,
  and all 16 admitted voices remained playing.
- Teardown removed every child, cleared player/stream references, freed the 16
  recorded node instance IDs, retained the caller's director, refused apply, and
  allowed repeated teardown and fresh re-setup. Re-setup created new nodes while
  the caller's pause/mute still prevented playback.

## Implementation decisions

- Player identity is the director's stream token, not rank-dependent slot. This
  avoids moving a car's audio between player nodes when ranking changes.
- `apply()` consumes the director's already committed targets. The caller must
  check `director.update()` before calling it. A separate fixed-array validation
  pass rejects malformed targets before any backend mutation.
- Retired tokens stop before new tokens start, avoiding a transient 17th voice
  during rank permutations. `_committed_paused` distinguishes retained admission
  from active playback so resume can restart a voice admitted while suspended.
- `create_reference_streams()` renders one engine and one tire loop and shares
  those two resources across eight pairs. Setup also accepts 16 caller-supplied
  validated `AudioStream` resources. `apply()` never renders or replaces streams.
- Async lab transitions wait one scene frame plus 50 ms because Dummy-server
  commands are exposed asynchronously under `--fixed-fps`. The 1000-tick steady
  measurement contains no waits or snapshot allocation.

## Limits and warnings

- No audible output, speaker/hardware playback, timbre, mix quality, balance,
  comfort, bus routing, stereo placement, four-player presentation, frame-time
  performance or M3 acceptance was tested.
- The 16-voice reservation is internal to this adapter. It does not allocate or
  enforce the other 16 voices reserved for music, impacts, UI and other audio.
- There is no crossfade, playhead migration, pan, compressor or measured PCM
  limiter in this adapter. Source peak safety remains the director's documented
  source-peak assumption.
- Object-count stability is an engine monitor observation, not a CPU allocation
  profiler proof. The code path uses fixed arrays/scalars and no container
  construction, player creation or stream replacement.
- Both passing runs printed Godot's `WARNING: 18 ObjectDB instances were leaked
  at exit` after WAV playback. A verbose diagnostic identified two `AudioStreamWAV`
  and sixteen `AudioStreamPlaybackWAV` instances. The existing
  `tools/audio_playback_lab/validate_audio_playback.gd` was also run on the same
  pinned engine and reproduced the same class of exit warning (passing 1542
  checks). The new lab therefore does not attribute that warning to its steady
  state, but it remains an unresolved engine-exit cleanup observation, not a
  claim of a leak-free process.
- Earlier development runs found and corrected lab issues: the test harness must
  keep the SceneTree alive while awaiting, Dummy play/stop state is asynchronous,
  paused Dummy voices report `playing=false`, and admission expectations must use
  the director's actual ranking. A runner proof-marker mismatch was also fixed
  before the passing command above. These were implementation/lab defects, not
  waived checks.
- No independent checkpoint review was performed by this worker.

## Artifacts

Generated artifacts are under ignored `work/`:

- `work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/logs/final3-runner.log`
- `work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/logs/final3-main.log`
- `work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/logs/existing-playback.log`
- `work/agents/175dd454-6c67-4568-9d0c-dd9660b16533/private/final3/`

Earlier failed development logs and private stages remain under the same job
directory for inspection; only `final3` is the passing record.
