# M4B v2 repair integration and J01 compatibility

On 2026-12-03 StepFun 5 Preview through Pi verified the inherited bridge,
orchestration and evaluation repairs. The combined candidate used frozen
`2b1d73d` with the J01 and M4B overlays. Its private test commit was
`5b2aa18c9a52984371848e828e77ee90f2a81e1f`. The coordinator compared all 31
changed simulation, bridge, pilot, holdout and evaluation files with that
snapshot before integration. The separate seeded test update converts its
expected curvature to inverse metres.

- Before J01, the Python suite passed with pinned Godot, including real
  bridge tests. The v2 bridge passed 152 checks. The holdout validator
  passed 1,279 checks with negative controls for the receipt and output
  writer. The intent matrix self-test and the real personality probe ran.
- J01 keeps the grid behind the start line on an open table. On the combined
  overlay before the telemetry correction, the v2 recovery assertion
  failed. The correction bounds the recovery station used for telemetry
  bins to the route while leaving the simulation's signed station intact.
- The corrected combined candidate passed 684 historical bridge checks,
  152 v2 checks, 26 protocol checks, all 12 real-bridge Python tests and
  the bridge's deliberate failure probe. The real no-optimization dry
  run passed with eight decisions and a 92.96-second evaluation. An
  independent coordinator run reproduced the bridge sums with a private
  stage and a 100-step protocol client.
- The frozen no-optimization initialization probe stopped after 424 of
  512 decisions, exit 76, because fewer than six of eight episodes reached
  64 decisions. No optimized decisions were consumed. The holdout contract
  was exercised on the repair overlay before J01. The repeated full
  holdout sweep on the combined candidate was stopped, so its result is
  unverified.

The full-length constant holdout controls completed but the existing gate
did not reject zero intent, full brake or full speed. This leaves the
experiment-plan prerequisite open. Before optimization, J38 must run on
the real production backend with frozen starter handling, regenerate
affected baselines, record any preregistered discrimination change before
learned results are seen, pass the initialization probe, and obtain both
independent reviews. The current environment remains route-locked.
