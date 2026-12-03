# Intent-safety evidence, 2026-12-03

## Scope

This is a focused `roadstorm.intent_action.v2` decode/safety slice, not an M4B
acceptance claim. No training, actor replacement, observation-layout change or
Git mutation was performed. The 64-feature `ai_shared_v1` layout and actor
artifacts remain unchanged.

## Changes

- `ClassicPlanner._execute_plan` consumes its proposed plan directly. The learned
  path never calls `_decide`, and learned pace is not rescaled by Classic
  personality. The parity harness checks that lateral, pace, commitment and
  drift proposals reach the intent and differ from Classic's tactical choice.
- `RoadstormerIntent.decode` refuses an empty plan intent and planner refusals
  unless telemetry identifies a genuine safety-emergency substitution with a
  nonempty intent. Zero-corridor input therefore returns a clean refusal rather
  than indexing an empty proposal.
- Actor contract validation rejects malformed root, revision, action, order and
  count types, including boolean and floating-point counts. Policy/Intent
  preloads compiled in the isolated Godot checks.
- Commitment parity rows have unique IDs and share an explicit sequential
  planner state. A separate legal corridor-edge case verifies that action -1 is
  bounded without inventing an intervention. The unsafe-lane control now has a
  genuine lateral conflict.
- Telemetry material is derived from correction material flags. Emergency
  magnitude measures proposal-to-stop command changes; categories distinguish
  ordinary corrections from emergency substitution.
- The Python validator timeout is 30 seconds, with 60 seconds for import, and
  timeout failures include captured output. Context is supplied by the policy
  caller, evaluation caller and direct bridge `step_intent` path.
- Evaluation retains explicit historical raw-control instrumentation for v1
  actors. The v2 fixture proposes a conflicting center-lane/full-speed intent
  against the arranged slower lead so intervention measurements are meaningful.
- `RaceTrainingBridge.step_intent` now returns `executed_command` and
  `intent_telemetry` from its sole decode. The evaluation runner executes first
  and instruments only that returned decode. There is no public predecoded
  observation/action seam. The single-decode invariant is: one `step_intent`
  call performs exactly one `RoadstormerIntent.decode`, and the command executed
  by `_step_command`, planner state, proposal/corrected/final telemetry,
  intervention category and magnitude all originate from that same decode.
- The bridge regression executes five decisions against an independent
  single-decode GDScript reference, including a pass/wait/renew commitment
  sequence. It compares executed commands, commitment labels and planner state,
  and counts decoder calls. Its negative control reproduces the old
  pre-decode-plus-`step_intent` path and verifies two calls per decision, which
  fails the exactly-once invariant. Evaluation additionally checks that the
  final command, category and magnitude agree with the executed decode. It
  records the pre-decision tick and slices simulation telemetry from before
  execution, so v2 pace samples are not lost. Terminal `step_intent` calls
  refuse before decoding and leave decoder/simulation state unchanged.

## Verification

Run from the repository root unless noted:

| Check | Result |
| --- | --- |
| `(cd tools/learning_pilot && python3 -m unittest test_intent_decode -v)` | PASS, 6 tests; 25 unique parity rows including sequential commitment and refusal cases |
| `tools/learning_bridge_lab/run_validation.sh` | PASS, 684 GDScript checks, 26 client checks; five-decision single-decode regression, terminal-refusal atomicity and old-path negative control included; expected failure probe retained |
| `tools/learning_inference_lab/run_validation.sh` | PASS, 10,800 cases, 97,206 checks; actor/reference unchanged |
| `ROADSTORM_GODOT_LOCK=... tools/learning_eval_lab/run_validation.sh --regressions-only --timeout 300` | PASS, 6 cases, 5,820 checks, 0 failures |

The single-decode repair runs used a worker-local lock because the shared
coordinator lock was occupied. The final evaluation v2 case measured two
contact-rule interventions and a correction magnitude sum of approximately
35.769 in the reported mixed-field telemetry units. The failure probe returned
its expected code 74. Bridge and inference runs used the pinned
`4.7.2.stable.official.ed1daf0bf` engine.

The initial evaluation run exposed pre-existing draft compile errors (shadowed
`context`, a correction outside loop scope, and a missing Intent preload); these
were repaired before the passing run. An earlier run was stopped while waiting
on the shared coordinator lock; no unrelated worker process was changed.

## Limits

- These checks establish decode/safety/follower seam behavior, not driving
  quality, style quality, training improvement or milestone acceptance.
- Float32 planner arithmetic is compared to Python double arithmetic with a
  `1e-5` absolute tolerance.
- The emergency magnitude combines normalized command-channel changes; it is
  not a physical distance or energy measure.
- No training was run and no actor artifact was generated or replaced.
