# Per-car engine families (J22), 2026-12-06

Draft evidence from an implementation worker. Round 0 ran on a private
snapshot of `13aba98`; the review round 1 and round 2 changes were made and
verified on fresh `git archive` snapshots of `85a65be` (none of the touched
files differ between the two commits). It covers data, runtime wiring and
headless checks only. No human listening has happened: audible quality,
loudness balance against tires and music, crossfade smoothness and family
recognizability are unverified. Not committed, not M5 acceptance. See
"Review round 1" and "Review round 2" for what changed after the independent
reviews.

## Summary

- Every one of the twelve catalog cars names one of the four committed engine
  families in `content/audio/engine_families.json`, with a per-car
  `pitch_scale` and `rev_scale` (both bounded to [0.85, 1.2]).
- In a race, each car's engine is its own voice: one `AudioStreamPlayer`
  holding an `AudioStreamPolyphonic` that plays the strongest one or two of the
  family's idle, load and coast loops and crossfades them from committed speed
  and throttle. A local player's engine may hold two loops; every other engine
  holds one. Tire voices are unchanged.
- The director's 16-voice vehicle budget now counts playing streams: an engine
  voice reserves its stream allowance, and the reported headroom uses the
  streams the backend actually holds. RaceWorld tags every car as a local
  player's or a rival's, and the director then enforces the design's category
  reservations (local engines 8, local tires 4, rival engines 4), lending only
  capacity no local voice asked for. Untagged callers keep the previous single
  ranked pool. The director also exposes the admitted engine's committed
  `speed_m_s`, `throttle` and stream allowance on its `VoiceTarget`.
- A missing or malformed map, manifest or loop asset makes the affected cars
  keep the previous procedural engine. The reason is recorded and reported, and
  the bank itself logs nothing. A loop file that exists but cannot be imported
  or decoded is the exception: Godot's `load()` may log an engine error for it.
- No file under `assets/` changed. The engine-family asset manifest, its
  `assets/manifest.json` record and `release_inclusion: false` are untouched.

## Car-to-family mapping

Family choices follow the car descriptions in `docs/GAME_DESIGN.md` and the
catalog roles. The frequency columns are derived from the map and the family
manifest (`f = idle_hz * pow(top_hz / idle_hz, n) * (1 + lift * throttle) *
pitch_scale`); they are not measurements of rendered audio. A car whose stock
top speed is below the last column never reaches its family's top rev.

| Car | Catalog role | Family | pitch_scale | rev_scale | Idle fundamental (Hz) | Full-throttle top (Hz) | Top rev reached at | Intent |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| Sparrow (`car.sparrow`) | starter | `light_high_rev` | 1.08 | 1.05 | 99.4 | 622.3 | 61.9 m/s (223 km/h) | Compact, light hatch: brightest small engine |
| Comet (`car.balanced_starter`) | starter | `light_high_rev` | 0.94 | 0.95 | 86.5 | 541.6 | 68.4 m/s (246 km/h) | Balanced roadster: same engine, lower and calmer |
| Slidewinder (`car.slidewinder`) | starter | `rally_raspy` | 1.04 | 1.05 | 60.3 | 405.6 | 61.9 m/s (223 km/h) | Angular coupe for long slides: eager, raspy |
| Trailbox (`car.trailbox`) | rally | `rally_raspy` | 1.10 | 1.10 | 63.8 | 429.0 | 59.1 m/s (213 km/h) | Boxy rally hatch: highest, busiest rasp |
| Longshot (`car.longshot`) | muscle | `muscle_low` | 1.00 | 0.95 | 36.0 | 153.6 | 68.4 m/s (246 km/h) | Broad muscle coupe: reference low rumble |
| Meridian (`car.meridian`) | exotic | `exotic_smooth` | 0.90 | 0.90 | 64.8 | 391.7 | 72.2 m/s (260 km/h) | Grand tourer: deepest, most relaxed smooth engine |
| Rook (`car.rook`) | rally | `rally_raspy` | 0.94 | 1.00 | 54.5 | 366.6 | 65.0 m/s (234 km/h) | Planted rally sedan: lower, fuller rasp |
| Sandhammer (`car.sandhammer`) | muscle | `muscle_low` | 1.08 | 1.05 | 38.9 | 165.9 | 61.9 m/s (223 km/h) | Weighty, playful pickup: muscle pitched up |
| Prism (`car.prism`) | exotic | `exotic_smooth` | 1.10 | 1.05 | 79.2 | 478.7 | 61.9 m/s (223 km/h) | Sharp exotic wedge: brightest smooth engine |
| Vortex (`car.vortex`) | exotic | `exotic_smooth` | 1.00 | 1.00 | 72.0 | 435.2 | 65.0 m/s (234 km/h) | Mid-engine coupe: reference smooth engine |
| Arrowhead (`car.arrowhead`) | exotic | `light_high_rev` | 1.00 | 1.15 | 92.0 | 576.2 | 56.5 m/s (203 km/h) | Prototype-inspired: revs hardest of all |
| Thunderbrick (`car.thunderbrick`) | balanced | `muscle_low` | 1.15 | 1.10 | 41.4 | 176.6 | 59.1 m/s (213 km/h) | Compact racing van: short, rowdy rumble |

Family counts: `light_high_rev` 3, `rally_raspy` 3, `muscle_low` 3,
`exotic_smooth` 3. Arrowhead is the one deliberate departure from its catalog
role (`exotic`): a prototype racer is characterized here by high revs rather
than smoothness. That is an authoring judgment for review, not a measured
result. The default Quick Race field (Sparrow human plus Comet, Slidewinder and
Sparrow AI) therefore plays two families; selecting another human car adds its
family.

## Design

### Data and loading

- `content/audio/engine_families.json` (`roadstorm.engine_family_map.v1`)
  lists `car_id`, `family`, `pitch_scale`, `rev_scale` and a short
  `character` note, and names the committed family manifest
  `res://assets/audio/engines/engine_family_manifest.json`. Loop paths,
  recorded fundamentals, RMS and each family's fundamental map come from that
  manifest, so there is one source of truth for the assets.
- `src/audio/engine_family_bank.gd` parses both files with `JSON.parse()`,
  type-checks every field before converting it (numbers must be JSON numbers,
  `schema_version` must be the integer 1, `top_hz` must exceed `idle_hz`),
  checks `ResourceLoader.exists()` before every load, and
  builds looping streams through the existing `MusicLoop.from_wav()` (a fresh
  `AudioStreamWAV` with a forward loop over the decoded length; the default
  QOA import is kept). All cars of a family share its three streams.
- RaceWorld records the catalog car behind each audio ID while building the
  field (humans and Local Cup rows carry their loaded car; other AI rows map
  their starter recipe through `STARTER_CATALOG_IDS`, the constant
  `_make_visual` now uses too) and passes one resolved voice per car to
  `AudioMixPlayer.setup()`.

### Crossfade

The race simulation has no engine RPM or gearbox, so a normalized engine speed
stands in for RPM:

```text
engine_norm = clamp(|speed| / 65 m/s * rev_scale, 0, 1)
idle  = (1 - smoothstep(0, 0.2, engine_norm)) * (1 - 0.5 * throttle)
load  = (1 - idle) * throttle
coast = (1 - idle) * (1 - throttle)
```

The weights sum to one. Only the strongest one or two layers play (see "Voice
budget and split-screen"); their weights are renormalized to sum to one and
applied as linear amplitudes (an equal-gain crossfade). Every layer is pitched so that its recorded fundamental lands
on the family's own fundamental map, the same map the loops were rendered from,
so the crossfade changes character at a single pitch instead of jumping between
three recorded pitches. Layer pitch is clamped to [0.25, 4.0]. Sampling all
twelve cars over 0-70 m/s and throttle 0-1 (from the formulas, offline), the
clamp is reached only by the `light_high_rev` load layer near standstill at
partial throttle (lowest unclamped pitch 0.219, weight at most 0.10); audible
layers otherwise span pitch 0.219-3.91. Large pitch shifts of a loop change
its timbre, which only listening can judge. Because the loops are peak-normalized, each
layer louder than -12 dBFS sample RMS (manifest value, not LUFS) is trimmed
down to it; trims range from 0 to -4.41 dB.

Throttle is smoothed before the crossfade (time constants 0.08 s rising, 0.16 s
falling), one step per accepted director revision, so pause, mute and focus
re-applies do not move it. The director's engine level, distance and
orientation attenuation, limiter and pause/mute still drive the player's
`volume_db`; player pitch stays 1.0 because each layer carries its own pitch.

### Voice budget and split-screen

`docs/TECHNICAL_DESIGN.md` allocates 16 of the 32 global voices to vehicles
(local engines 8, two per human; rival engines 4; local tire blends 4) and
states that idle/load/coast are asset variants, not three simultaneous loops.

- The director's vehicle budget (16) counts streams. A tire or procedural
  engine is one stream. A `CarMixRecord` may request up to
  `MAX_ENGINE_STREAMS` (2) for its engine; admission reserves the request, or
  the rest of the budget if less, as the target's `streams` allowance, and
  stops admitting once 16 streams are reserved. With one stream per voice,
  admission is exactly as before.
- RaceWorld requests two streams for each local player's family engine and one
  for every other engine, and tags each record `LOCAL` (a local player's car)
  or `RIVAL`.
- With tagged records, admission runs in phases, each ranked by priority and
  attenuated loudness: local engines (cap 8, each its full request), local
  tires (cap 4), rival engines (cap 4), then whatever is still unreserved is
  lent to the remaining rival engines and tires. Priority or loudness can
  reorder voices only within a phase, so a loud rival or tire never takes a
  stream a local engine requested. Every update rebuilds admission from the
  local phases down, so lent capacity returns to a local engine on the update
  where it asks again, without exceeding 16. At most four records may be
  `LOCAL`, and a field must be tagged completely or not at all. Untagged
  records (the existing director and playback labs) keep the single pool.
- `AudioMixPlayer` plays at most the allowance of layers per engine voice,
  chosen by `EngineFamilyBank.advance_layers()`: the strongest audible weights,
  with a 0.1 bonus for an already playing layer against flapping. A deselected
  layer fades out over at most 0.06 s and is stopped once silent; an entering
  layer starts from silence only when the allowance has room, so it restarts
  its loop phase under the fade. With a one-stream allowance a variant change
  is sequential: fade out, stop, start, fade in.
- After every commit the adapter reports the streams it actually holds to the
  director (`set_live_stream_count`). `get_total_voice_headroom()` and
  `get_reserved_other_headroom()` use that figure; `get_unused_slot_count()`
  uses the reservation. Paused layers are still counted as held.
- `AudioMixPlayer` still owns exactly 16 players. Layers start when the
  director admits or resumes the voice and are released when it is evicted.

### Fallback

A missing map, missing or malformed manifest, absent family, absent or
undecodable loop, or an out-of-bounds per-car value leaves the affected cars on
the procedural reference engine, exactly as before J22. The reason is stored on
the car's voice, collected in the bank's `problems`, and reported per car in
`ownership_report()["audio"]["engine_voices"]` (`mode`, `catalog_car_id`,
`family`, `fallback_reason`). A fallback is a supported state, so it is not an
audio setup error and the bank pushes no engine warning or error for it.
Callers that must refuse a fallback can inspect that report. Two limits apply:
a present but corrupt or unimportable loop can make `load()` log an engine
error (untested), and nothing in a running game or exported package fails when
every car falls back (see "Review round 1").

### Determinism boundary

Audio reads committed simulation values (`speed_m_s()`, `executed_command`
throttle) after each accepted tick and never writes simulation state. The test
below compares a full one-lap race with audio on and off.

## Verification

Environment: Godot `4.7.2.stable.official.ed1daf0bf`, headless, Dummy audio
driver, private worker snapshots with private `config/name`, XDG and TMPDIR
paths. Results below are from the round 2 change on a fresh `85a65be`
snapshot.

### New CI-discovered test

`tests/audio/test_engine_families.gd` (`## ci-timeout: 420`, minimum 250
checks, `-- --intentional-failure` supported, exits 1 on failure). It checks:

- all twelve catalog cars resolve a family with no fallback, the map covers
  exactly the catalog, all four families are used, muscle-role cars use
  `muscle_low` and rally-role cars use `rally_raspy`;
- every layer stream is the committed loop, has audio data, loops all 96,000
  frames and is 2.0 s at 48 kHz;
- every pair of the four families differs in the stream bytes
  (`AudioStreamWAV.data`) of every layer;
  cars in one family share streams but differ by per-car pitch;
- at each loop's manifest render point its layer plays at unit pitch (within
  0.5%; the loops quantize fundamentals to 0.5 Hz, worst case 0.33%);
- idle, load and coast inputs each weight only the matching layer, revving at
  standstill blends idle into load, weights always sum to one, and the
  fundamental rises with speed;
- the layer state machine: three audible weights play only the strongest two,
  a lift crossfades load into coast and stops load after one fade, a
  re-entering layer starts from silence, a one-stream engine swaps one layer at
  a time, a shrunken allowance is honoured on the next step, and an
  abrupt-input sweep keeps the summed layer amplitude within one (fix 2);
- the director caps reserved streams at 16 when all eight engines ask for two,
  takes and refuses backend live-stream reports, refuses a three-stream
  request, and keeps the previous 16-voice admission with one stream each;
- in `AudioMixPlayer`: each layered engine holds one to its allowance of
  layers, the director's live count equals the held layers on every apply,
  idle/load/coast inputs play the matching layer, opening the throttle
  crossfades on two layers, a one-stream rival coasts on one layer, a paused
  engine drops to a shrunken allowance at once, a fallback car keeps the
  procedural stream and director pitch, smoothing moves once per revision,
  pause, resume, eviction and readmission manage the layers, and malformed
  voice lists are refused before any player is created;
- with four listeners: a six-stream budget holds on every apply, layers run
  exactly for the admitted engine voices, and a full field with four two-stream
  local engines and abrupt inputs never reserves or holds more than 16 streams;
- category reservations (round 2): for 1 to 4 local players, with one listener
  and with one listener per player, quiet local engines (input gain 0.01)
  against loud rival engines and tires at maximum priority and loud local
  tires: exact per-category counts, 16 reserved, and every local engine with
  both requested streams reserved and every local tire admitted; the same field untagged
  as a negative control; lent capacity returning to a local engine on the next
  update; refusal of partly tagged fields and of five `LOCAL` cars; and a
  four-player backend run with abrupt inputs checking caps and local
  reservations on every apply;
- retry from silence (round 2): the test fills the engine player's free
  polyphony slots with its own silent streams so the real playback refuses a
  layer start, then frees one and checks that the successful retry starts at
  gain 0 (-80 dB) and fades in one step at a time;
- bank fallbacks for a missing loop, missing map, malformed JSON, missing
  manifest, out-of-bounds values, 15 malformed manifest structures and wrong
  JSON types in the map (fix 3);
- RaceWorld with Longshot: each participant uses its catalog car's family,
  Longshot and Sparrow engines carry different bytes, the human engine has a
  two-stream allowance and rivals one, the records are tagged (human engine 2
  and tire 1 reserved, 4 rival engines, 9 lent), the ownership report shows 16
  reserved streams and headroom on the held ones, the countdown idles, full throttle
  loads, lifting crossfades on two layers into coast and lowers pitch, pause
  and resume work, and every probed tick keeps the budget;
- RaceWorld with a missing map: all eight engines fall back to looping
  procedural streams, no audio error, and 240 ticks advance with audio;
- a full one-lap Riviera race with the lab driver, audio on and audio torn
  down: identical tick count, every-tick car-state trace digest, retained
  telemetry digest and results digest, a negative control that a single 1e-9
  change at one tick changes the trace digest, and, with audio on, per tick:
  whether each admitted family engine held at least one layer (counted per
  car), the human engine's two-stream admission, the stream budget, category
  caps and layer sum, and that every tick on which an admitted engine held no
  layer followed a refused layer start.

Commands (from the worker job directory, `run_suites.sh` adds
`--headless --fixed-fps 60` and private XDG/TMPDIR paths):

```sh
bash run_suites.sh "$J/r3" "<app>" families-green=res://tests/audio/test_engine_families.gd
bash run_suites.sh "$J/r3" "<app>" "families-intentional=res://tests/audio/test_engine_families.gd|-- --intentional-failure"
bash run_suites.sh "$J/r3red" "<red app>" red-families=res://tests/audio/test_engine_families.gd
bash run_suites.sh "$J/r3r2" "<r2 app>" r2code-families=res://tests/audio/test_engine_families.gd
```

| Run | Exit | Checks | Failed | Engine errors | Warnings |
| --- | ---: | ---: | ---: | ---: | ---: |
| Change on `85a65be` | 0 | 587 | 0 | 0 | 0 |
| Change, `--intentional-failure` | 1 | 588 | 1 | 0 | 0 |
| Untouched `85a65be` (red) | 1 | 55 | 37 | 0 | 0 |
| Review round 1 code with this test (red for round 2) | 1 | 553 | 9 | 0 | 0 |

Red run: a fresh `git archive 85a65be` copy with only the private
`config/name` changed and the test file copied in, imported, then run. Every
failure is a J22 surface: the absent map, bank and layer state machine, the
mix-player API, layered multi-listener engines, the per-participant family,
stream-allowance and report checks, the in-race idle/load/coast/crossfade and
resume checks, the RaceWorld map setting, and the audio-on run's per-tick
family-engine and budget checks, and the absent category and retry API. The
audio on/off trace, telemetry, results and negative-control checks pass there
too. The test reaches new API through `load()`, `has_method()` and the script
constant maps so old trees yield counted failures rather than a parse error.

Round 1 code red run: the round 1 sources with this test. All nine failures
are round 2 surfaces: no category API or RaceWorld tagging; the retry check
saw the successful retry start at gain 0.278 instead of 0 (the N1 defect);
and with no refusal counter, silent engine samples could not be attributed to
refused starts, which fails the per-apply and per-tick budget checks.

### Measurements from the green run

- Single-layer `AudioMixPlayer` layer volumes before the director gain are
  unchanged from round 0: idle input on `light_high_rev` `[-1.13, -80, -80]`
  dB, load input on `muscle_low` `[-80, -2.40, -80]` dB, coast input on
  `exotic_smooth` `[-80, -80, -3.22]` dB (each non-silent value is the RMS
  trim).
- Longshot in a race after 240 running ticks at full throttle: engine_norm
  0.392, fundamental 71.0 Hz, load only. After 45 ticks off throttle:
  engine_norm 0.386, fundamental 58.9 Hz, coast gain 0.991 and load still
  fading at 0.009; the human engine held two layers on all 45 of those ticks.
- One-lap Riviera, Longshot human with the lab driver: 6,347 ticks, eight
  finishers, every-tick trace digest prefix `54aa9d38af3f83b8` with audio on,
  audio off and on the untouched `85a65be` copy (the same digest as on
  `13aba98`). With audio on, the human engine was admitted with two streams
  on 6,347 of 6,347 ticks, held at least one layer on 6,347 of 6,347 ticks in
  this run and two layers on 104. Rival engines (cars 1-7) were admitted but
  held no layer on 0, 24, 0, 0, 28, 17 and 0 ticks (69 engine ticks), each
  right after a refused layer start; the intentional-failure run measured 56,
  and the counts vary with audio thread timing. Wall time for the tick loop was
  about 15 s with audio on and 8.1 s off on the worker host (not a CPU
  profile); the whole test took 54 s.
- Retry from silence: four refused idle starts left idle not live at gain 0;
  after a slot freed, idle gain over five updates was 0, 0.278, 0.5, 0.5, 0.5
  (volume -80, -12.3, -7.2 dB) with two layers held.

### Existing suites

Round 2 reruns on a fresh `85a65be` snapshot. Logs are in the worker job's
`r3/logs/`; the untouched column is from round 1 (`r2red/logs/`).

| Suite | Exit | Checks / failed | Engine errors / warnings | Untouched `85a65be` |
| --- | ---: | --- | --- | --- |
| RaceWorld audio lab, integration | 0 | 155 / 0 | 1 / 0 (the lab's intended invalid-profile refusal) | 133 / 0, same 1 / 0 |
| RaceWorld audio lab, intentional failure | 3 | 2 / 1 | 0 / 0 | not rerun |
| Audio director lab (`audio_mix_lab`), all | 0 | 917 / 0 | 0 / 0 | 917 / 0 |
| Audio director lab, intentional failure | 3 | 4 / 3 | 0 / 0 | not rerun |
| Mix playback lab, all | 0 | 654 / 0 | 0 / 1 (18 ObjectDB leaked at exit) | 654 / 0, same warning |
| Mix playback lab, intentional failure | 3 | 4 / 1 | 0 / 1 | not rerun |
| Local exhibition lab (1-4 seats through the real lobby and race scene) | 0 | 155 / 0 | 0 / 0 | not run on the untouched tree |

`tools/ci/ci.sh all` on the change (scratch copy, `--out` outside the
snapshot, private XDG/TMPDIR): exit 0, `all: PASS` on the round 2 tree.
Validate passed (project settings, resource and script scan with 0 failures
and 0 warnings, tooling self-test 279/279, content-contract inventory). Test
ran 14 discovered checks, all passing with 0 errors and 0 warnings, including
`tests/audio/test_engine_families.gd` (587 checks, trace prefix
`54aa9d38af3f83b8` without `--fixed-fps`; the human engine held a layer on
6,347 of 6,347 ticks there too), plus both exit-code proofs. The only engine
warning was the import's existing note about `tools/tick_probe/project.godot`.
This paragraph was written after that run; no other file changed since. The
worker did not set `HOME`; the tooling self-test that `ci.sh validate` runs
sets it for its own sandboxed child processes.

Round 0 also ran the quick race, RaceWorld, car-selection and local race
presentation labs on `13aba98`; those were not rerun in round 1.

## Review round 1

Reviews: StepFun (`work/agents/audio-review-step/REVIEW.md`, changes required)
and GLM (`work/agents/audio-review-glm/REVIEW.md`, no important findings,
minors M1-M8).

### Fix 1: voice budget and headroom (StepFun important 1, GLM M8)

Round 0 started all three loops of every family engine, so a full field ran 24
engine layer streams plus 8 tire streams while the director reported 16
headroom. That contradicted `docs/TECHNICAL_DESIGN.md`. Now an engine voice
plays at most two layers (one for rivals), a faded-out layer is stopped and
restarts its loop phase under a short fade when it returns, and the director's
budget and headroom count the streams actually held (see "Voice budget and
split-screen"). The RaceWorld audio lab no longer asserts 16 active voices and
16 headroom: with the human's two-stream engine, 15 sources fill the 16
reserved streams, one request is unadmitted, and headroom equals 32 minus the
held streams.

Worst cases measured in the green run ("held" is streams the adapter holds;
"violations" counts samples where an engine held more layers than its
allowance, the summed layer amplitude exceeded one, or the director's live
count differed from the adapter's):

| Case | Samples | Max reserved | Max held | Max layers per engine | Min headroom | Violations |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Director only, eight engines asking for two streams (eight engines admitted, eight tire requests evicted) | 1 | 16 | 16 (no backend) | n/a | 16 | n/a |
| Mix player, one listener, three two-stream engines, abrupt inputs | 421 applies | 16 | 16 | 2 | 16 | 0 |
| Mix player, four listeners, six-stream budget | 61 applies | 6 | 5 | 2 | 27 | 0 |
| Mix player, four listeners, four two-stream engines, abrupt inputs | 240 applies | 16 | 16 | 2 | 16 | 0 |
| RaceWorld, one human, countdown and 285 running ticks | 465 ticks | 16 | 16 | 2 | 16 | 0 |
| RaceWorld, one human, full one-lap race | 6,347 ticks | 16 | 16 | 2 | 16 | 0 |
| RaceWorld, four local seats through the real lobby, all on full throttle (temporary probe, not in the diff) | 420 ticks | 16 | 16 | 2 | 16 | 0 |

Min headroom is 32 minus the most streams held; every sample also checked
that the reported headroom equals 32 minus the held streams. In the four-seat
probe each human engine had a two-stream allowance and each rival one; up to
12 sources were admitted and 4 requests evicted, and human engines held two
layers on 244 engine ticks. The probe script is kept in the worker job's
`notes/probe_four_seats.gd` with its log.

The vehicle total never exceeds the design's 16. In round 1 only the total
was enforced; review round 2 found that a loud rival or tire could still take
a quiet local engine's streams, and category reservations were added (see
"Review round 2").

Polyphony slots: a stopped layer frees its `AudioStreamPolyphonic` slot only
at the audio thread's next mix step, so a same-tick swap cannot reuse it
(probed: a replacement right after a stop at polyphony 2 returned
`INVALID_ID`; after 100 ms it succeeded). Each layered player therefore has
polyphony 4 for at most two playing layers. A start that still finds no slot
is retried on a later apply, and the director only ever counts streams that
hold a slot. (Round 2 found that the round 1 retry could start one fade step
above silence; see N1 under "Review round 2".) In these headless runs,
where ticks run back to back, engines with a playback but no held layer were
seen on 49 to 135 of the 50,776 engine ticks of the full race across seven
runs (timing-dependent) and on many applies of the tight abrupt-input
loops. Whether that happens at a 60 Hz frame rate with a real audio driver was
not measured.

### Fix 2: limiter peak assumption (StepFun important 2)

Applied the preferred option. The playing layers' weights are renormalized to
sum to one and applied as linear gains, and the per-layer RMS trims only
attenuate, so the summed amplitude of one engine voice is at most 1.0. Gains
move toward their targets at the same rate with no overshoot, so the sum stays
within one during fades too. The director's `SOURCE_PEAK_ASSUMPTION` (1.0 per
voice) therefore still bounds an engine voice. Measured:

- pure sweep, four families x allowance 1 and 2 x steps of 1/60 s and 0.25 s
  x 2,000 abrupt input changes (32,000 steps, 1,742 layer starts): maximum
  gain sum 1.0, maximum amplitude sum 1.0, maximum of amplitude sum times the
  family's loudest loop peak (-1.5 dBFS) 0.841, below 1.0;
- per apply in the mix player and per tick in RaceWorld: maximum amplitude sum
  0.995 to 1.0 with no sample above 1 + 1e-6.

Loudness trade-off, unheard: a single playing layer is exactly as loud as in
round 0. At an even two-layer crossfade the gains are 0.5 and 0.5 instead of
round 0's 0.707 and 0.707, so for uncorrelated loops the mid-crossfade power
is about 3 dB below a single layer (round 0 stayed level in power but could
exceed the peak assumption by 3 dB). When the playing pair changes, the
entering layer waits for the outgoing one to fade (up to 0.06 s) and then
rises from silence (up to 0.06 s), so the voice dips during the swap; a
one-stream rival dips to silence for each variant change.

### Fix 3: manifest validation (StepFun important 3)

Every numeric manifest and map field is type-checked before conversion:
arrays, objects, strings and booleans are refused, `schema_version` must be an
integral JSON number equal to 1 (1.5 and "1" are refused), and each loop's
`top_hz` must be greater than its `idle_hz`. The test adds 15 malformed
manifest cases (`schema_version` as array, fraction, string and boolean;
`loops` as an object; `fundamental_hz` as object, string and array; `idle_hz`
as array; `top_hz` as string; `synth` as string; `rms_dbfs` as boolean;
inverted and flat rev maps; a loop entry that is a number) and two map cases
(string and array per-car scales; a numeric `family_manifest`). Each falls
back with a recorded reason, and the run log has no engine error.

### Fix 4: exported packages and corrupt loops (StepFun important 4, GLM M1)

No exported-package gate was built in this round, because the loops are
`release_inclusion: false`. An exported-package family-mode check is a
required M9 release gate: before release, an exported package must be
launched into a race and must report `mode: family` for every participant's
engine in `ownership_report()["audio"]["engine_voices"]`, or fail. Without it,
a package that omits the map or the loops (the package runtime floor in
`tools/export_smoke/lib/pack_inventory.py` lists neither) would race every car
on the procedural engine with CI green, because a fallback is a supported
state and is not logged.

A loop file that exists but is corrupt or cannot be imported is not covered.
`ResourceLoader.exists()` proves only that the path exists; `MusicLoop.from_wav()`
then calls `load()`, which can log an engine error before returning null. The
bank would then fall back with a "no decodable audio" reason, but the claim
that a fallback is never logged does not hold for that case, and no test
creates such a file.

### Minor findings

| Finding | Response |
| --- | --- |
| StepFun: "never logged" claim too broad | Applied: wording narrowed here and in the bank header (see fix 4). |
| StepFun: full-race check sampled one tick | Applied as a per-tick mode and playback check; round 2 found that this did not show a held layer and replaced it with a held-layer count (N2 under "Review round 2"). |
| StepFun: family difference compared via family ID | Applied: `_engine_signature()` hashes stream bytes only, and all six family pairs are compared layer by layer by bytes. |
| StepFun, GLM M2: duplicated starter map | Applied: `STARTER_CATALOG_IDS` in `race_world.gd`, used by `_make_visual` and `_audio_catalog_car`; behavior identical. The test keeps its own copy as an independent expectation that still parses on trees without the constant. |
| GLM M3: duplicated 65 m/s | Applied: the bank uses `AudioDirector.SPEED_FULL_M_S`. |
| GLM M4: pause transition moves smoothing | No change. `set_paused()` and `set_muted()` rebuild targets without incrementing the revision; only setup, update, `update_multi` and teardown do, so a pause or mute transition takes no smoothing step. |
| GLM M5: 60 Hz smoothing step | Deferred: the tick rate is 60 Hz everywhere today. |
| GLM M6: unrelated `problems[0]` in an unknown car's reason | Deferred: cosmetic. |
| GLM M7: resume restarts layers at phase 0 | Unchanged, and now also applies when a layer re-enters, under a fade from silence. |

## Review round 2

Review: StepFun recheck (`work/agents/audio-recheck-step/REVIEW.md`, changes
required). It rated R1-2 and R1-3 fixed, R1-1 partial and R1-4 not fixed as a
gate, and raised N1, N2 and one minor.

### R1-1: category reservations (applied)

The design allocates, inside the 16 vehicle streams, local engines 8 (two per
human), nearby rival engines 4 and local tire blends 4, and says to fade or
cull rivals before stealing local-engine reservations. Round 1 enforced only
the total, and every RaceWorld record had priority 0, so a loud local tire or
rival could leave a quiet local engine with one stream or none. The director
now admits tagged records in category phases (see "Voice budget and
split-screen"), RaceWorld tags every record, and lending is limited to
capacity no local voice asked for, which each update reclaims.

Adversarial case from the test: local cars coast in a slide with a quiet engine
(input gain 0.01) and a loud tire; rivals run flat out at 60 m/s with 30
degrees of slip and maximum priority. Streams per category, identical with one
listener and with one listener per local player:

| Local players | Local engines (cap 8) | Local tires (cap 4) | Rival engines (cap 4) | Lent to rivals | Reserved | Requests evicted |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 2 | 1 | 4 | 9 | 16 | 1 |
| 2 | 4 | 2 | 4 | 6 | 16 | 2 |
| 3 | 6 | 3 | 4 | 3 | 16 | 3 |
| 4 | 8 | 4 | 4 | 0 | 16 | 4 |

In every case each local engine had both requested streams reserved and each
local tire was admitted. These counts are director reservations; the test does
not assert that the backend held two layers for each local engine. Untagged (the negative control), the same four-player field
left the quiet local engines 4 of their 8 streams. A local engine that stopped
asking lent its two streams to rivals (lent 6 to 8, total still 16) and got
them back on the next update. Other measured cases, all with 0 violations:

| Case | Samples | Local engines | Local tires | Rival engines | Lent | Max reserved | Max held |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mix player, four local players, four listeners, abrupt inputs | 120 applies | 8 | 4 | 4 | 0 | 16 | 16 |
| RaceWorld, one human, full one-lap race (max per tick) | 6,347 ticks | 2 | 1 | 4 | 9 | 16 | 16 |
| RaceWorld, four local seats through the real lobby, full throttle (temporary probe, not in the diff; min and max per tick) | 420 ticks | 8 | 4 | 4 | 0 | 16 | 16 |

In the four-seat probe every tick had exactly 8, 4 and 4 streams in the three
categories, 12 sources admitted and 4 rival tire requests evicted. The probe
script and log are in the worker job's `notes/`.

### N1: retry from silence (applied)

When `play_stream()` found no free slot, round 1 zeroed the layer's gain but
left it live, so the next `advance_layers()` raised the gain one fade step
before the retry, and a successful retry started at about 0.28 instead of 0.
Now a refused start marks the layer not live; the next advance starts it again
at gain 0 and fades it in, and only a fresh playback snaps. The adapter counts
refused starts per car (`start_refusals` in the voice snapshot). The new test
forces the refusal on the real polyphonic playback by filling its free slots
and measured 0, 0.278, 0.5 over the first three updates after the slot freed.
On the round 1 code the same test measured 0.278 at the retry.

### N2: what the race measures (applied)

The round 1 race check counted a tick as "playing" when the engine was in
family mode with a playback object, which does not show that a layer was held.
The race now counts, per car and per tick, admitted family engines that held
no layer, separately for the human and the rivals, and checks that each such
tick followed a refused layer start. Measured in the green run: the human
engine was admitted with two streams on 6,347 of 6,347 ticks and held at least
one layer on 6,347 of 6,347; rivals had 69 silent engine ticks, all start
retries. The test requires the human to hold a layer on at least 90% of ticks
and every silent tick to be a start retry; it does not require zero silent
ticks, because they depend on audio thread timing.

### Minor and declined

- "Decoded bytes" now reads "stream bytes" where it describes
  `AudioStreamWAV.data`, which holds the imported (here QOA) data.
- R1-4 (exported-package family gate) is declined for this round as recorded
  in round 1: it stays a required M9 release gate while the loops are
  `release_inclusion: false`.

## Findings outside J22

- Headless RaceWorld after a long blocking tick loop: after 6,347 ticks with no
  frame yielded, each following process frame took about 80-88 s, even after
  the world was freed. Reproduced on the untouched `13aba98` copy in round 0,
  so it predates this change; the cause was not identified. The test yields one
  frame every 60 ticks, which avoids it.
- `RaceWorld` defines `_process` and `_physics_process`, so ready re-enables
  both even when a lab disabled them before `add_child`. A lab that yields
  frames while stepping ticks manually then gets extra unscripted ticks. The
  test disables processing again after `add_child`.

## Limits

- No human or independent listener has heard any of this. Audible quality,
  comfort, the crossfade shape and its dips, phase restarts on layer re-entry,
  loudness relative to tires, impacts and music, four-engine intelligibility
  and per-car parameter choices are unverified.
- Headless Dummy playback proves structure, numbers and lifecycle only, not
  output. Loop seams under the default lossy QOA import were not measured.
- The race simulation has no RPM or gears; the engine follows speed and
  throttle only, with no shift events, rev limiter or load from slope or grip.
- No CPU or mixer measurement was made for a full field or four views.
- Category reservations apply only to tagged records. RaceWorld tags every
  record; the existing director and playback labs use untagged records and so
  exercise the single pool.
- Refused layer starts, and the silent engine ticks they cause, were measured
  only in headless runs with ticks running faster than real time. Their rate
  with a real audio driver at 60 Hz is unmeasured.
- No exported package was built or run; the M9 gate above is required.
- The map file has no schema under `schemas/` and is not hashed by the car
  catalog.
- The loop candidates keep `release_inclusion: false` and pending review in
  `assets/manifest.json`; this work does not change release gating or any open
  provenance item.

## Integration and reviews

Round 3 (`fix-r3.diff`, base `85a65be`) was applied unchanged to main
`9c85066`; none of its files changed on main since the base. On that tree the
coordinator reran `tests/audio/test_engine_families.gd` (587 checks, 0
failed), the RaceWorld audio lab (155 checks, 0 failed; its one logged error
is the lab's deliberate invalid-profile refusal) and the canonical
`tools/ci/ci.sh all` (import, validate, 14 checks and both exit-code proofs).

StepFun Step 5 reviewed all three rounds and GLM 5.3 Flash reviewed round 1.
The round-3 StepFun recheck found the category reservations, the retry from
silence, the per-car held-layer measurement and the stream-bytes wording
fixed, with no runtime voice-budget or determinism defect. Its one remaining
point was evidence wording: the category results are director reservations,
not backend-held layers. The coordinator corrected that wording above and the
stale `get_unused_slot_count()` description in `tools/audio_mix_lab/README.md`.
The exported-package family-mode check stays a required M9 release gate, as
recorded in rounds 1 and 2; the loops are `release_inclusion: false`.
Reports: `review/implementation/engine-families-*-20261206.md`.
