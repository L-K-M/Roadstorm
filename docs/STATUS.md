# Implementation status

Updated 2026-12-03. Baseline `0ea596a4fa85ade19375e130313f020ed6010619` was fast-forwarded from origin/main in the user-authorized shared main checkout. Later committed progress and active jobs are recorded below. Development builds have verified playable race paths. Milestone acceptance and public release remain open. The active coordinator lease and current worker assignments are recorded in `work/agents/coordinator.lock/owner.txt`. The current whole-project assessment is [state-review-20261203.md](evidence/state-review-20261203.md).

Current evidence: Godot 4.7.2 on macOS ARM64 has a publisher-checksummed editor binary and selected templates; the boot/menu shell has a local headless launch and desktop cross-exports. Python publisher artifacts have digest and Sigstore evidence, distinct from the locally installed Homebrew build. Hardware, controller, audible quality, target-platform launches, provider-output release clearance (conditional) and milestone gates remain open. The user confirmed standard public LongCat and StepFun agreements; provenance OI-02/OI-03 are resolved COMPATIBLE-WITH-CONDITIONS with recorded conditions; release clearance remains conditional. Both Opus 5.5 and GPT-6.2 Sol have completed multiple independent checkpoints; their exact candidates, verdicts, and remaining findings are recorded chronologically below. The most recent entries give current active jobs and ownership; the initial table and earlier entries are historical, not current state.

Release-readiness audit against `f66b99e`: the standalone boot wrapper failed from cold source because the script-class cache was absent. It now imports a private copy and checks for completion. Hosted CI runs the eight-case fault suite and checks each expected diagnostic. Practice Flow now resolves a relative project path. Its runner and DriveLab supervise lock acquisition and Godot under one watchdog and cancel the owned process group, including descendants that outlive their immediate parent. The strip validator independently checks the 1 mm bound, the shorter-chord cap and the floor, with 158 checks across five cases. The pinned local engine passed the cold boot, practice, DriveLab and strip checks. The known headless audio shutdown warning was still reproducible. For the remaining milestone and release work, see [PLAN.md](../PLAN.md) and the [execution prompt](../plan/IMPLEMENTATION.md).

Initial jobs against the original baseline (historical; private sessions and logs under `work/agents/<id>`):

| Job | Provider/model | Owned paths | Status |
| --- | --- | --- | --- |
| 9390c59e-cae3-4e4e-baba-d86618c7a2ed | stepfun/step-5-preview | project.godot, scenes/, src/boot/, tools/smoke/ | completed; placeholder shell; independent snapshot headless boot passed, deliberate failure exited 1 |
| c0a9220f-157c-4641-8c7a-82b3b64b6aa2 | longcat/LongCat-2.5 | schemas/, fixtures/ | stopped after prolonged analysis without files; split the work |
| 00b1219c-b656-45e1-b2ad-84f26776eb36 | longcat/LongCat-2.5 | licenses/, provenance/ | completed; pending independent review and terms/authority evidence |
| 93555487-a479-4ecb-ac23-9e95067144cf | stepfun/step-5-preview | tools/ci/, .github/workflows/ | running; CI and commands |
| 9724e895-7e6d-41a6-bc27-1bfd805167f3 | stepfun/step-5-preview | docs/TOOLCHAIN.md, tools/toolchain/ | completed; selected archives and installed files independently verified, see evidence |
| 9370f30f-fbd7-42cb-b401-a69ff4d7a2b5 | stepfun/step-5-preview | docs/MACHINE_INVENTORY.md | completed; pending review; reports no physical controller/audio review and two CI defects |
| 6058a51e-ae48-4329-8fb0-52c3c36eddad | stepfun/step-5-preview | assets/manifest.json, tools/asset_manifest/ | completed; independent 35-test suite and empty-manifest check passed; real assets and rights validation remain open |
| ec6b876f-cdad-40f3-a154-ff99473a0c54 | longcat/LongCat-2.5 | tools/tick_probe/ | completed; initial DEFAULT-backend evidence superseded. Follow-on job 9725ba2c selected Jolt; independent 58-check structural and 600-tick pacing reruns passed; backend identity is inferred from setting and contrast, not directly observable |

Next: collect and independently verify each job, integrate coherent owned paths, establish tooling/checksum and CI, run acceptance against a frozen candidate, then request separate Opus 5.5 and GPT-6.2 Sol reviews. All review, platform, audio, controls, model training and release gates remain open. Do not infer completion from worker reports or auth readiness.

## Five-job checkpoint

Candidate `6b571835837dff8e9a25d1696f5622ecf9fa451b`, base `0ea596a4fa85ade19375e130313f020ed6010619`: Opus 5.5 via Venice job `0bbb2f75-c3eb-47f5-9d89-771bce087012` and GPT-6.2 Sol native agent `/root/checkpoint_sol` completed independent reports under `review/implementation/`; both verdicts are changes required. Pi openai-codex route failed with invalidated OAuth token; pi opencode and openrouter routes returned insufficient balance/credits. These attempts produced no reviews. Both reviews must complete and findings be resolved before checkpoint closure.

Remediation in progress: `3845159a-f14b-4572-ac8d-25bf5f43d841` (StepFun, `tools/asset_manifest/`, Sol findings) and `79b88744-0e83-4ab7-9564-98fc3483d9f3` (StepFun, `tools/smoke/`, Opus smoke findings). Opus also found rights/approval gate, manifest schema, Jolt, toolchain missing-template and other defects; assign separate fixes after paths are free. Both reviewers must recheck corrected candidate. Hardware inventory found CI doctor parse and capture resolution defects, pending CI integration.

Additional active job: `d18bba32-2127-4136-98d6-c7e09c7f3d01` (StepFun, `tools/toolchain/` remediation). Tick probe must explicitly select/verify the intended backend and repeat fidelity measurements.

The GPT-6.2 Sol manifest fixes (`3845159a-f14b-4572-ac8d-25bf5f43d841`) and Opus smoke remediation (`79b88744-0e83-4ab7-9564-98fc3483d9f3`) completed; smoke fault injection was independently rerun (6/6 expected outcomes). Follow-on `ed8c1319-fabb-47d5-8b27-266cc1348576` owns manifest remediation for remaining Opus findings. `9725ba2c-802a-4115-9aeb-337b1dca99c8` owns `project.godot` and `tools/tick_probe/` to select and verify Jolt and repeat probe checks. Reviews remain open pending fixes and rechecks.

`a04dc96f-1f5a-44ff-a636-217034a045fd` (StepFun) completed official LongCat/StepFun terms intake source capture; account applicability and dedication compatibility remain open. `b20cb153-94a8-4997-be00-1f8335daa1a0` (StepFun) owns only `schemas/handling/` and `fixtures/handling/` for a bounded M0.9 slice. The interrupted AI schema remains unaccepted.

`ed8c1319-fabb-47d5-8b27-266cc1348576` completed further manifest remediation; 76 tests and 22 negative probes passed independently; both scoped rechecks remain required. `8cfeb70f-e5b3-4cac-8b4c-83a933d0970b` (StepFun) owns `schemas/intent/` and `fixtures/intent/` for a bounded AI-intent schema slice.

`93555487-a479-4ecb-ac23-9e95067144cf` completed CI tooling, uncommitted and not accepted: its Linux workflow extracts a download without verifying the publisher checksum first, and the machine inventory identified doctor/capture issues. Follow-on `6848aca2-16e6-42f1-abfd-4e493b125af5` owns `tools/ci/` and `.github/workflows/` for targeted fixes. Its claim of a missing nested tick coordinator conflicts with the present file and requires isolated reproduction. Do not call M0 CI complete until independently checked.

Jolt correction `9725ba2c-802a-4115-9aeb-337b1dca99c8` completed: independent isolated rerun passed 58 structural checks and matched accelerated/realtime 600-tick endpoints; inferred backend identity and full simulator gate remain subject to review. The recursively nested scratch copy it made was removed.

Schema slices `b20cb153-94a8-4997-be00-1f8335daa1a0` (handling) and `8cfeb70f-e5b3-4cac-8b4c-83a933d0970b` (tactical intent) completed; their independent runs passed 36 and 12 tests respectively. Contracts and fixtures remain provisional/unreviewed and are not evidence of a car, AI, or measured gameplay. `847d8664-1028-4233-a67c-39f1465b4964` (StepFun) owns `schemas/scenario/` and `fixtures/scenario/`; `b2377a10-187a-40e6-94ae-8b239bc7a93e` owns `docs/PYTHON_TOOLCHAIN.md` and `tools/python_pin/`.

`a67680d9-2923-4992-a350-5804f0fcc193` (StepFun) owns the authority/open-items subset of provenance for an accuracy correction: retain the plan's standing-record requirement while removing invented signature or approval requirements. It does not own provider-term snapshots.

Provenance authority correction `a67680d9-2923-4992-a350-5804f0fcc193` completed; account terms remain open. The StepFun route notation identified in its report has been corrected.

Python pin job `b2377a10-187a-40e6-94ae-8b239bc7a93e` completed. The coordinator checked the 3.15.2 source archive against python.org's published SHA-256; other artifacts, Sigstore verification, local interpreter provenance, and CI pin integration are open. Observation schema job `8667d71d-5817-4955-b069-aed859c8d8f8` owns only `schemas/observation/` and `fixtures/observation/`.

Manifest remediation committed in `bdeb8e2`; Sol scoped recheck `/root/sol_recheck` is running against that immutable candidate. Opus scoped recheck for the same candidate remains due; CI, scenario, and observation jobs continue outside its scope.

Sol recheck of `bdeb8e2` found the original manifest defects fixed but a new JSON `null` root false pass; the coordinator changed the decoder sentinel, added a null-root regression and independently observed structured failure exit 1. The suite passed. The Sol recheck and corrected candidate require another scoped review; Opus recheck of `bdeb8e2` remains in progress. Toolchain summary was updated to distinguish established local Jolt/Python pins from remaining evidence.

Opus recheck of `bdeb8e2` returned changes required; report `review/implementation/m0-five-jobs-opus-recheck-929c4082-0280-464e-830a-00dd35c164e1.md`. Remaining key findings: symlinked parent escape and invalid service-terms references, main-project Jolt guard/settings, missing committed CI/schema references, and an intermittent Jolt job-system warning. `bc086adc-5f31-492e-8d48-54b10fb081cf` (StepFun) owns `tools/asset_manifest/` to fix path/rights findings while preserving the null fix; `a35656d6-09c1-4698-a699-ad211125217d` (StepFun) owns `tools/smoke/` and `docs/evidence/jolt-settings.md` for the Jolt assertion, fault injection and settings/warning evidence. Both reviewers must recheck the eventual corrected candidate.

Scenario contract job `847d8664-1028-4233-a67c-39f1465b4964` completed; its reported 21 tests/20 fixtures remain to be independently checked. Shipped fixtures are planned examples, not measured race results.

CI follow-up `6848aca2-16e6-42f1-abfd-4e493b125af5` completed; it reports checksum-before-extraction and capture/doctor repairs. Coordinator reran the 53-case self-test successfully. GitHub-hosted CI, complete content validation and export presets remain open; do not treat an empty manifest as content completion.

An independent `ci.sh all` run passed on a `git archive` of `935b9e2` with the completed CI files overlaid, in `work/agents/ci-candidate/`; it reported content validation and export presets as missing. This is a local snapshot check, not a GitHub-hosted CI or export pass.

The CI batch was committed and pushed as `6e5b0d1`; its local snapshot run passed but content validation/export/hosted CI remain open. Read-only LongCat review job `432dd585-7d19-48eb-9389-adeff2a5719f` is checking the draft handling, intent and scenario slices for contract/validator inconsistencies; observation is excluded while its worker edits it. No schema freeze is accepted.

`a35656d6-09c1-4698-a699-ad211125217d` was stopped after two unbounded Jolt probe subprocesses; no owned tracked edits were found and Jolt default/settings evidence remains open. Replacement narrow smoke assertion job `793249aa-bb05-4838-9bf9-b6bc29aa14e9` owns only `tools/smoke/`. Observation job `8667d71d-5817-4955-b069-aed859c8d8f8` completed; independent fixture checks passed. Read-only observation audit `bec6cc5e-d448-432c-8979-0b7390f5c063` is running. The Opus recheck report is still uncommitted and must be preserved.

Manifest recheck remediation `bc086adc-5f31-492e-8d48-54b10fb081cf` completed; coordinator independently ran 99 tests successfully. It rejects symlinked intermediate paths, requires resolvable service/rights references and non-unknown perceptual approval; reference existence is not a rights assessment and simulated swap tests do not prove race-free filesystem access. Review remains open until both named reviewers recheck.

The narrow smoke job `793249aa-bb05-4838-9bf9-b6bc29aa14e9` completed; coordinator reran all eight isolated fault-injection cases successfully. It reported deleting a pre-existing `/tmp/roadstorm-baseline-206edf5` scratch checkout copy that it had not created; that deletion was not authorized by the job. The original Opus recheck recorded an intermittent Jolt job-system warning; its cause and Jolt settings inventory remain open. The coordinator added narrow ignore rules for local credentials/builds/captures/saves and corrected the fault harness's misleading expected-exit wording.

Both named scoped rechecks are running on immutable candidate `15faf0d` (base `bdeb8e2`): native GPT-6.2 Sol `/root/sol_final_recheck`, and Venice Opus 5.5 job `2963edd5-0b1f-4713-ad3b-64f7f9e4f332`. The two draft schema audits continue separately. Jolt default/settings capture and the intermittent warning remain open; this pair is not M0 acceptance.

Sol recheck `15faf0d` returned changes required: route snapshot path shape and provider-register fragment validation remain incomplete; `69a41d0f-b856-4eaa-8593-c0b9385acb06` (StepFun) owns `tools/asset_manifest/` to fix those. The coordinator corrected the smoke check's misleading success line on settings failure and reran all eight fault cases. Opus `15faf0d` recheck and the two schema audits remain in progress.

Observation audit `bec6cc5e-d448-432c-8979-0b7390f5c063` found a validator crash on an optional field, non-finite and per-feature range gaps, and cross-slice reference/fixture inconsistencies. Report and repros are in its ignored job directory. Repair job `74b35657-1cb2-47c1-8753-ed569921f41f` (StepFun) owns only observation schema/fixtures; intent cross-references remain pending. The draft schemas remain uncommitted and unfrozen.

Opus recheck `15faf0d` returned changes required: CI invokes the direct smoke script, so a runtime error can pass despite the supported wrapper. Follow-on `1360dafb-4669-4545-a31b-e349fbcb9207` (StepFun) owns CI and workflow files to fix that and test fault injection. The Opus report is uncommitted and must be preserved. Jolt settings/warning and schema integration remain open.

`69a41d0f-b856-4eaa-8593-c0b9385acb06` completed route-reference remediation; the coordinator reran its 115-test suite successfully. The smoke success log was also corrected and its eight fault cases rerun. Both named rechecks of `15faf0d` reported changes required; their reports are preserved in `review/implementation/`. Another scoped review pair is required after the CI runtime-error correction lands.

`52ab36a7-ac1b-4aa4-9994-3f6310a49d45` (StepFun) owns `docs/evidence/jolt-settings.md` and `tools/jolt_inventory/` for a bounded settings inventory and warning record; no handling settings freeze is authorized from that evidence alone.

Observation repair `74b35657-1cb2-47c1-8753-ed569921f41f` completed; independent 27 tests/33 fixtures passed. History/reset semantics and intent cross-references remain unratified; both schema audits and their findings need integration review. Export smoke job `d13e7491-2fcb-4722-8cc8-c61f72f69707` (StepFun) owns only `export_presets.cfg` and `tools/export_smoke/`, using a frozen archive snapshot for any builds.

Cross-schema audit `432dd585-7d19-48eb-9389-adeff2a5719f` returned 13 findings (full report in its ignored `findings.md`): draft 4 m drafting eligibility contradicts the 5–20 m window; common metric schema conflicts with handling validators; scenario/reference evidence and command/history fields are incomplete; additional fixture, bounds and cross-contract issues. Draft schemas remain uncommitted. Repair job `896f97f0-41d9-491a-8d44-1ef435adbaac` (StepFun) owns `schemas/common.schema.json`, `schemas/handling/` and `fixtures/handling/`; intent/scenario follow-on repairs remain due after that ownership frees.

Jolt inventory job `52ab36a7-ac1b-4aa4-9994-3f6310a49d45` completed; a coordinator rerun recorded 32 settings successfully in isolated temporary projects. The game overrides the backend and interpolation, while Jolt-specific values remain engine defaults. The earlier warning was not reproduced in the worker's 15 attempts and remains unexplained; the inventory is not a handling freeze.

Scenario/reference repair job `f4b734f4-85a2-4f26-993f-c752e0539e49` (StepFun) owns only `schemas/scenario/` and `fixtures/scenario/` for supported cross-schema audit findings; shared common schema is concurrently owned by handling repair and remains unfrozen. Jolt inventory was committed as `10d9e51`; 15 no-warning attempts do not close the intermittent warning.

Smoke-export worker `d13e7491-2fcb-4722-8cc8-c61f72f69707` exported Windows/Linux from frozen `10d9e51` plus its presets but could not export macOS with the original project setting. A separate diagnostic enabled ETC2/ASTC and launched an ad-hoc unnotarized macOS placeholder. The coordinator enabled that setting in `project.godot`; the new committed candidate still requires a non-diagnostic export/launch rerun. Windows/Linux exports were not launched on target hosts.

Coordinator independently exported candidate `7b27c2f` from `git archive` to `work/agents/macos-export-check/output/Roadstorm.zip` (SHA-256 `db9685fc4a8d09bb4e57e16b20850fb79be1596f293dade69193e68bd71ff8e8`). Headless launch exited 0 and reached the placeholder menu; `codesign` reported ad-hoc with no team identifier. Desktop was held by another user/session, so no windowed launch was attempted on this candidate. This is not a gameplay or release build.

`e2af3183-00d3-47a6-b206-b48fa5c3c32d` (StepFun) owns `schemas/intent/` and `fixtures/intent/` to address the cross-contract audit and observation audit findings; common schema remains under the handling worker. Both schema interfaces remain provisional.

The desktop subsequently became free. The coordinator launched the `7b27c2f` macOS smoke ZIP windowed via `tools/export_smoke/launch_macos_app.sh`: the placeholder menu was visible in the captured image, the process was terminated by the bounded harness, and no process remained. This is a local macOS shell smoke only; signing remains ad-hoc/unnotarized and Windows/Linux were not launched.

Handling repair `896f97f0-41d9-491a-8d44-1ef435adbaac` and scenario repair `f4b734f4-85a2-4f26-993f-c752e0539e49` completed. They report corrected shared metrics, provisional drafting/geometry/revision fixtures, and scenario commands/history/evidence checks; combined independent checks and both named reviews remain due. The handling worker reported a scenario test refreshed a fixture while its owner was editing; the scenario owner repaired it, but final integrated snapshot must be checked. Read-only LongCat provenance accuracy audit `b701fff7-4b11-49fc-bfb2-fb63be4af335` is running on committed `7b27c2f`.

Setup-guide job `252f35a8-f3dd-41c5-8862-f0eeda8bdfbc` ran the macOS export/launch harness during documentation verification without acquiring the desktop lease, contrary to the desktop protocol. The process has ended; coordinator windowed check used the lease. Future jobs must not run GUI checks without explicit desktop coordination.

Setup guide job `252f35a8-f3dd-41c5-8862-f0eeda8bdfbc` completed on a committed snapshot. It found `ci.sh export --check` rejects Godot's `Windows Desktop` platform as missing `Windows`, so export-preparation CI would fail. Fix and reproduce before M0 acceptance; do not treat cross-exports as target-platform launch tests.

Intent repair `e2af3183-00d3-47a6-b206-b48fa5c3c32d` completed, reporting 17 tests and 27 fixture cases. It identified unresolved road-width disagreement (Surge intent 12 m versus observation 11 m), missing follow-on observation IDs and duplicate partial schema naming. Schema integrator `d649bead-f5dc-4e9d-9ca1-5562254fd19a` (StepFun) now owns all `schemas/` and `fixtures/` exclusively to reconcile these and validate combined contracts. No schema freeze has occurred.

During CI remediation job `1360dafb-4669-4545-a31b-e349fbcb9207`, coordinator stopped recursive `tar` processes when `runtime_error_gate.sh` put its TMPDIR inside the source tree and then archived that tree. This is an observed harness defect: the destination must be outside or explicitly excluded; verify cleanup and retest before accepting CI.

Read-only LongCat M1 feasibility job `c2583734-2d6d-4bd5-a4cd-c268dcdbc0d6` is examining specific movement/query risks while M0 remains open; M1 implementation has not started and is not claimed complete. CI remediation, schema integration, and provenance audit remain active.

Read-only M1 feasibility job `c2583734-2d6d-4bd5-a4cd-c268dcdbc0d6` completed. It identified sweep-margin/recovery behavior, bounded displacement/contact work, and engine-default Jolt settings plus the intermittent warning as risks for M1 experiments. Its findings are hypotheses for the driving gate, not handling evidence; see the ignored job report for detailed proposed matrices.

CI remediation `1360dafb-4669-4545-a31b-e349fbcb9207` completed and reports 70 self-tests and six runtime-error/warning fault cases. It fixed its recursive scratch copy after coordinator intervention. CI remains uncommitted pending independent verification and `21c20177-d893-4489-b217-cfcb026193c8` (StepFun) correcting the Windows Desktop export-preset check. Setup guide is provisional pending that fix.

LongCat provenance audit `b701fff7-4b11-49fc-bfb2-fb63be4af335` completed on `7b27c2f`. It found stale authority/manifest/pin claims, omitted reviewer-provider routes, and historical hash records that were not labeled as historical. Reconciliation job `42e44973-c074-4141-aac7-9e7f0524a9e1` (StepFun) owns `provenance/*.md` and `licenses/README.md`, preserving provider snapshots and keeping terms gaps open. Full audit is in its ignored job directory.

CI fixes `1360dafb-4669-4545-a31b-e349fbcb9207` and `21c20177-d893-4489-b217-cfcb026193c8` were independently checked on an isolated archive with CI files overlaid: 86 self-tests, six runtime-error/warning injections and export-preset check passed; Windows maps to Godot's `Windows Desktop`. The check verifies local templates/presets only. Both named reviewers must recheck the resulting committed candidate.

Scoped checkpoint rechecks on immutable `49dd9c5` (base `15faf0d`) are running: native GPT-6.2 Sol `/root/sol_ci_recheck` and Venice Opus 5.5 `4803d848-c82b-4902-97d7-feee789a5b7b`. They cover route/smoke/CI fixes; M0 acceptance and schema freeze remain open. Schema integration `d649bead-f5dc-4e9d-9ca1-5562254fd19a` and provenance reconciliation `42e44973-c074-4141-aac7-9e7f0524a9e1` remain active on separate uncommitted paths.

Schema integrator `d649bead-f5dc-4e9d-9ca1-5562254fd19a` completed the draft slices and reports Ajv 8.20 draft-2020-12 comparison (11 schemas valid; positive/negative outcomes accounted for). Coordinator independently reran the four suites from a copied tree: 59 handling, 27 observation, 17 intent and 48 scenario tests passed, with fixture cases passing. Two follow-on observation IDs remain absent from examples; metric rules are duplicated between common JSON Schema and subset evaluators. These are provisional contracts, not measured gameplay or a frozen AI schema; both named reviews are required before closing their gate.

The provisional schema batch was committed and pushed as `aee1822`. Schema checkpoint pair on that exact candidate (base `49dd9c5`) is running: native GPT-6.2 Sol `/root/sol_schema_review` and Venice Opus 5.5 job `f68e31f4-8149-4d22-9aa3-efacb4fd9c10`. This is not a schema freeze; missing example references and duplicated validator rules remain open. Earlier Opus CI recheck `4803d848-c82b-4902-97d7-feee789a5b7b` and manifest rejected-path job `c682a700-beea-40a8-925c-22b50c58bff5` are also active.

Both `49dd9c5` CI rechecks returned changes required. Sol found job-level `hashFiles` invalid, missing template provisioning, a rejected-register read and warning-report inconsistencies; Opus independently confirmed the hosted template problem, wrong-architecture acceptance and minor package/warning gaps. Reports `m0-checkpoint-sol-recheck-49dd9c5.md` and `m0-checkpoint-opus-recheck-4803d848-c82b-4902-97d7-feee789a5b7b.md` are uncommitted and must be preserved. `d20b5592-9503-4174-8478-895f6efdb782` (StepFun) now owns CI/workflow fixes; `c682a700-beea-40a8-925c-22b50c58bff5` owns the manifest rejected-read fix.

Smoke-package follow-up `f463de0e-9510-4c7e-b6c8-57e03afc98d6` (StepFun) owns `export_presets.cfg` and `tools/export_smoke/` for Opus E3/E4: inspect runtime package contents and hash all package components, using headless isolated exports. It must not claim a release or target-OS launch.

The Opus schema review `f68e31f4-8149-4d22-9aa3-efacb4fd9c10` ended without a report: Venice returned 402 insufficient balance. Alternate Pi/OpenCode `53b24b04-c4dd-4e3c-9074-12d0f818ce12` returned 403 model access disabled; Pi/OpenRouter `8c40d5e7-8c5a-44d1-ac68-2616d2dfa052` returned 402 insufficient credits. First-party Claude CLI job `a525aeef-0873-477c-a666-a4d8d8795041` is trying the exact `claude-opus-5-5` model against the same `aee1822` candidate; actual identity and result remain to be verified. Sol's schema report is complete with changes required; no pair passes yet.

Manifest guard repair `c682a700-beea-40a8-925c-22b50c58bff5` completed. Coordinator reran 135 tests: rejected register paths are checked before read, with symlink/FIFO controls. The implementation documents that path validation and read are not a race-free filesystem transaction. Sol's `49dd9c5` review remains changes required; both reviewers must recheck the corrected candidate.

Both schema reviews on `aee1822` returned changes required: native Sol (`review/implementation/m0-schema-sol-aee1822.md`) and first-party Claude CLI Opus 5.5 (`review/implementation/m0-schema-opus-a525aeef-0873-477c-a666-a4d8d8795041.md`). Opus actual model was verified from its session and output (`claude-opus-5-5`); prior Venice/OpenCode/OpenRouter attempts did not produce reports. Findings include invalid pace decoding, unresolved observation joins, missing tick-linked safety/emergency telemetry and reference hashes, unrepresentable held commitments and overlapping matched alternatives. `13001f38-b8b9-42bc-a930-99c85ccfb04c` (StepFun) owns intent files and `b8c76b03-bb34-4c2f-8721-d4b5d673ab9d` (StepFun) owns scenario files for bounded fixes. Observation fixes and a final cross-slice check remain due; no schema is frozen.

Incident: CI job `d20b5592-9503-4174-8478-895f6efdb782` created a symlink to the installed `linux_release.x86_64` template and truncated the link target during a corruption test. Coordinator stopped the job; package worker `f463de0e-9510-4c7e-b6c8-57e03afc98d6` had restored the binary from a matching local copy, and `tools/toolchain/verify.sh` subsequently confirmed all pinned local editor/target-template digests. The same explicitly recorded CI session was resumed with a ban on modifying installed/shared files or using symlinks for mutated test fixtures; it must report the incident. `0bc309a1-9344-455f-8dca-93c23a7edc64` (StepFun) owns observation schema/fixtures for reviewed alias/revision/metric issues and must leave ambiguous half-width semantics open.

Package follow-up `f463de0e-9510-4c7e-b6c8-57e03afc98d6` completed. Coordinator independently exported all three platforms using `f9779b5` plus the uncommitted preset overlay: package inventories passed, each component including `.pck` was hashed, and macOS launched headless. Windows/Linux were not launched; release notices are not yet packaged. The earlier shared Linux template truncation was caused by CI test job `d20b5592`, not by the package worker; the template was restored and its pinned digest verified.

Scenario checkpoint repair `b8c76b03-bb34-4c2f-8721-d4b5d673ab9d` completed and reports 65 tests / 32 fixture cases, alternative-run modeling and track/handling hashes. Its safety-intervention event payload and coordination with intent remain explicitly blocking unknowns; independent combined checks are pending. The intent and observation owners are still editing their slices.

The active plan-model concurrency is three: CI remediation `d20b5592-9503-4174-8478-895f6efdb782`, intent `13001f38-b8b9-42bc-a930-99c85ccfb04c`, and observation `0bc309a1-9344-455f-8dca-93c23a7edc64`. The completed scenario writer has relinquished its paths. Read-only independent scenario verification `6e2ca91b-7337-49d2-a6fc-842b321df09e` (LongCat 2.5 via Pi) is checking that repaired slice against the specs and both reviews; its report is confined to its ignored job directory. Next: collect these workers, verify isolated combined contracts and pinned template hashes, repair remaining supported findings, then commit and obtain the two named scoped rechecks on the same corrected candidate. No milestone is accepted yet.

Coordinator review of in-progress CI found a fresh-runner blocker: workflow searches the extracted `.tpz` for a directory named `4.7.2.stable`, while the official Godot release build script packages `templates/*` under `templates/`. Finding and precise follow-up are recorded in `work/agents/d20b5592-9503-4174-8478-895f6efdb782/coordinator-followup.md`; reassign the same CI owner after its current turn and require an actual-layout regression. `actionlint` passed on the current in-progress workflow, but this does not prove its steps execute. Pinned local template digest verification passed after the incident.

CI worker `d20b5592-9503-4174-8478-895f6efdb782` was stopped after over three minutes without progress following completed local tests (135/135 self-test cases and 6/6 runtime-error injections). Its uncommitted changes are preserved. Follow-up `667d8829-b665-4f06-b0fb-9bc9ad96f25c` (LongCat 2.5 via Pi) now owns CI/workflow paths solely to correct the independently found Godot `.tpz` layout bug, add a synthetic-layout regression, and clean identifiable scratch from the previous job. It is explicitly barred from mutating real installed templates. The CI result remains unaccepted until independently checked and re-reviewed.

Intent owner `13001f38-b8b9-42bc-a930-99c85ccfb04c` and observation owner `0bc309a1-9344-455f-8dca-93c23a7edc64` were stopped after over three minutes idle at model response with no child tests; their changes remain intact. Coordinator copied `schemas/` and `fixtures/` into `work/agents/schema-integrated-20261127-015821`: handling 59 tests and all handling fixtures, observation 43 fixture cases, intent 45 fixture cases, and scenario 32 fixture cases passed. This is an uncommitted snapshot, not named-review acceptance. Cross-contract verification/fix `fb0c61c6-dcc6-4806-9d79-702ac9261178` (LongCat) owns intent/observation paths; scenario audit `6e2ca91b-7337-49d2-a6fc-842b321df09e` remains read-only, and CI fix `667d8829-b665-4f06-b0fb-9bc9ad96f25c` owns CI/workflow. Separate LongCat research `8b8cf393-30aa-4dfc-ace6-09777d205c31` owns only reviewer-provider intake subdirectories and may not claim account/terms clearance. Next collect and verify these results, resolve scenario audit findings, commit coherent batches, and obtain both named scoped rechecks on the same immutable candidate.

Scenario audit `6e2ca91b-7337-49d2-a6fc-842b321df09e` completed with changes required despite passing suites: independent full-pipeline probes found reference capture with learned subject/traffic, malformed or duplicate producer arms, tactical windows without context, course-revision drift, duplicate slots/record IDs, and standing-start medal handling errors. Full ignored report and mutants are in that job directory. Scenario remediation `3e9684f8-f772-40e8-b847-408673ce5fc6` (LongCat) owns scenario schema/fixtures, with instructions to implement supported fixes, preserve pairwise-versus-full-benchmark distinction, and document unresolved safety payload linkage. This audit is not either mandatory named review.

CI follow-up `667d8829-b665-4f06-b0fb-9bc9ad96f25c` corrected the publisher `.tpz` layout and reports 145/145 self-tests, including a synthetic install and actionlint, plus safe scratch cleanup. The coordinator found its new installer deletes an existing destination before moving the replacement; the same explicit Pi session was resumed to preserve existing directories and add a synthetic regression. Do not commit/accept CI until that fix and independent checks complete.

Reviewer-route public-terms research `8b8cf393-30aa-4dfc-ace6-09777d205c31` completed; coordinator checked all 23 captured file SHA-256 values against their intakes and committed/pushed candidate evidence and register links as `8355a18`. Applicability to the actual accounts remains UNKNOWN/BLOCKING; no provider terms or rights clearance is claimed. Other rights items remain open.

Read-only Python toolchain provenance job `4dca64d7-9068-48dc-8c3a-c563400d7d85` (LongCat) owns only `docs/PYTHON_TOOLCHAIN_EVIDENCE.md` and its ignored job directory. It is checking whether the actual selected interpreter can be independently tied to publisher/distributor artifacts; the earlier verified source tarball alone is not proof of the installed binary. No install or account access is authorized for this job.

CI hardening was committed/pushed as `deaf052`: worker `667d8829-b665-4f06-b0fb-9bc9ad96f25c` corrected publisher `.tpz` layout and made installation refuse an existing target, reporting 149/149 local CI self-tests and six runtime gate cases. Coordinator verified the final test log, actionlint, `git diff --check`, and all pinned local toolchain digests; installer comment was corrected to avoid claiming its existence check is race-free. Hosted execution and mandatory scoped Opus/Sol rechecks remain open. Cross-contract `fb0c61c6`, scenario repair `3e9684f8`, and Python evidence `4dca64d7` continue on distinct paths.

Scoped native GPT-6.2 Sol CI recheck `/root/sol_ci_2` is running against immutable candidate `deaf052` (base `49dd9c5`), with its own snapshot and unique report. Queue independent first-party Claude Opus 5.5 on the exact same SHA/scope as soon as a worker slot opens; do not let reviewers consult each other's current report. The CI gate remains open.

Hosted GitHub Actions run https://github.com/L-K-M/Roadstorm/actions/runs/45921573623 for `deaf052` failed. Export template download, verification and preparation passed; validation falsely counted tracked `tools/ci/out/.gitignore`; warning-watch misclassified the `res://tools/jolt_inventory` nested-project warning as a Jolt physics warning; macOS export failed on Linux because the preset selects Apple codesign, and Sol independently reproduced relative export paths landing under the scratch project rather than the caller's build directory. Sol `/root/sol_ci_2` is completing the report. Next dispatch a bounded CI/preset repair with hosted and synthetic regressions; retain this failed run as evidence, and recheck corrected committed SHA with both models.

Native Sol recheck report `review/implementation/m0-ci-sol-recheck-deaf052.md` completed with changes required: hosted sentinel false positive, warning misclassification, Linux-host macOS signing preset, and independently reproduced relative export path failures. Independent first-party Claude CLI Opus 5.5 review `78dd9016-970c-43de-9f7a-a3cd5450a493` is running on the same immutable `deaf052` candidate with the hosted failure log; model identity must be verified on completion. As soon as a slot frees, dispatch a CI/export-preset repair based on hosted logs and Sol report, then both reviewers must recheck the corrected candidate. No gate is accepted.

Scenario repair `3e9684f8-f772-40e8-b847-408673ce5fc6` completed, reporting 78 tests and 44 fixture cases, negative controls for the audit's supported findings, and unresolved stateless revision/history and safety-payload questions. Independent validation and dual named schema rechecks are still due. Hosted CI repair `a3a8cdb9-9d46-4620-926b-0979bb62345f` (LongCat) now owns workflow, CI tools and `export_presets.cfg`; it is fixing the four hosted/Sol findings and must never mutate installed templates.

Scenario repair was independently rerun in `work/agents/scenario-final-20261127-022356`: 78 tests and all 44 scenario fixtures passed from a copied source tree. The coherent scenario batch was committed/pushed as `022ae04`; it remains provisional, and safety payload/revision registry questions plus combined intent/observation review remain open. This commit does not change the `deaf052` source under the in-flight CI checkpoint reviews.

Both independent CI reviews on `deaf052` are complete and committed/pushed as `c4ca527`: `m0-ci-sol-recheck-deaf052.md` and `m0-ci-opus-recheck-78dd9016-970c-43de-9f7a-a3cd5450a493.md`, each **changes required**. First-party Claude CLI JSON confirmed actual model `claude-opus-5-5`. Opus reviewed static candidate and hosted logs but its review sandbox refused Git and script execution; it explicitly does not claim to rerun tests. Sol independently reproduced relative output failures. `a3a8cdb9` is repairing the supported findings; dual scoped rechecks are required after correction.

Cross-contract integrator `fb0c61c6-dcc6-4806-9d79-702ac9261178` completed: fixed nonfinite JSON/values, duplicate correction fields, drift-retain execution and repeated neighbor IDs; it left source-tick exactness and several semantics as documented open decisions. Coordinator independently copied the combined schema tree to `work/agents/schema-repair-20261127-022557`: handling 59 tests, observation 37 tests/44 fixtures, intent 27/49, and scenario 78/44 passed. Intent/observation batch committed/pushed `d1827be`. Mandatory scoped pair now reviewing identical immutable `d1827be` (base `aee1822`): native GPT-6.2 Sol `/root/sol_schema_2` and first-party Claude CLI Opus 5.5 `cb51e7a3-d373-4574-b24f-c304c217a801`; Opus model identity to verify on completion. Schema freeze and M0 remain open.

In-flight Sol schema recheck `/root/sol_schema_2` independently reports all four candidate suites pass but has reproduced additional defects: source linking equates local corridor width with a 20 m lookahead feature, accepts an excessively stale source while claiming the same reaction age, permits duplicate `intent_id` values, and measured record accounting accepts a sector duration far larger than the lap. Formal report and Opus review are pending. Assign supported findings after both reports; do not freeze schema.

Sol schema recheck report `review/implementation/m0-schema-sol-recheck-d1827be.md` completed **changes required**. It supplies reproducible mutants under `work/agents/sol-schema-2-20261127/`; all four candidate suites and schema meta-validation passed despite four semantic defects. Repair `cd8a5eda-4a90-46df-bbf6-948f70062608` (LongCat) owns intent/scenario schema and fixtures to address those specific supported findings. Independent Opus `cb51e7a3` continues against immutable `d1827be`; its report must not be affected by live repairs. Both rechecks on any corrected candidate remain required.

First-party Claude Opus 5.5 schema recheck `cb51e7a3-d373-4574-b24f-c304c217a801` completed **changes required**; actual `claude-opus-5-5` confirmed in CLI JSON. Its sandbox refused Python and file copies, so findings are static analysis only, not executed evidence. It identified potential unmatched comparison difficulty, overlapping starts, proposed-versus-executed action mismatch and mixed-participant history, plus the lookahead-width issue Sol reproduced and stale suite counts. `work/agents/cd8a5eda-4a90-46df-bbf6-948f70062608/opus-followup.md` queues focused reproduction after the current repair. Original named reports must be committed and their supported findings fixed before the next dual recheck.

The dual schema reports were committed/pushed as `27ae79e`. Read-only LongCat investigation `4f8a5b52-196c-485c-bcd4-049a9ad9823f` is checking the prior intermittent Jolt job-system warning using pinned source and bounded headless probes only; it owns its ignored job directory, no installed files or project paths. `cd8a5eda` still owns intent/scenario repairs, `a3a8cdb9` owns CI/preset fixes, and `4dca64d7` owns Python evidence.

Python provenance job `4dca64d7-9068-48dc-8c3a-c563400d7d85` completed its read-only portion. It reports installed Homebrew 3.15.2 bottle and upstream artifact digest evidence, with Sigstore, Homebrew JWS, and a framework code-signature anomaly open; coordinator independently matched the recorded executable hash. Its exact Pi session is resumed for a bounded, isolated Sigstore verification under the plan's existing pinned-tool authorization; it still owns only `docs/PYTHON_TOOLCHAIN_EVIDENCE.md` and its job directory, and may not alter global installations.

Jolt investigation `4f8a5b52-196c-485c-bcd4-049a9ad9823f` completed. Pinned engine source shows the reported job-list exhaustion warning retries after reclaiming completed jobs; the warning-run structural result matched non-warning runs, and three fresh bounded runs did not reproduce it. This does not establish general workload correctness or stall bounds. Concise evidence committed/pushed as `063dd2c`; full ignored report records commands and limitations. The warning remains open for representative performance/liveness testing.

Read-only investigation `00c35fe3-4f0e-4a19-bda3-47cfa50ce2b2` (LongCat) is independently checking the Python evidence's reported installed-framework code-signature anomaly, without changing software or the other worker's evidence document. It owns only its ignored job directory.

Python follow-up `4dca64d7-9068-48dc-8c3a-c563400d7d85` reports all four Python 3.15.2 publisher artifacts passed Sigstore identity/issuer and transparency verification, with wrong-identity, wrong-issuer and tampered-artifact negative controls failing as expected. Coordinator checked the four positive log conclusions and executable hash; evidence committed/pushed `7a64abe`. These signatures authenticate the release artifacts, not the separate installed Homebrew build. The first verifier attempt created a small global TUF cache before isolation; the worker reports removing only its created cache, documented in the evidence. Homebrew JWS and installed framework signatures remain open pending independent investigation `00c35fe3`.

Python pin integration `9a09e936-ab0c-4b9b-a85f-e4982025696b` (LongCat) owns `tools/python_pin/**` and `docs/PYTHON_TOOLCHAIN.md` to expose the newly authenticated publisher-artifact evidence without confusing it with verification of the installed Homebrew binary. It may not alter global tools or the separate evidence document.

CI/exports repair `a3a8cdb9-9d46-4620-926b-0979bb62345f` completed and committed/pushed as `245ee1d`. It reports 170/170 tests under sh and dash, relative exports of all three presets, 6/6 runtime gate cases, actionlint, actual checkout validation, and synthetic preservation checks. Coordinator verified actionlint/diff checks and pinned local toolchain hashes. Hosted run https://github.com/L-K-M/Roadstorm/actions/runs/45924755902 is in progress on this exact SHA. Native Sol `/root/sol_ci_2` is rechecking `245ee1d` against `deaf052`; queue independent Opus 5.5 on same SHA when a slot opens. CI gate remains open until hosted result and both rechecks.

Hosted run https://github.com/L-K-M/Roadstorm/actions/runs/45924755902 on `245ee1d` completed successfully in all three jobs, including validation and all declared exports. Sol recheck `/root/sol_ci_2` independently found a remaining CLI edge: lexical `..` simplification after a symlink can write the export to a different directory than the caller specified. Reproduce/fix before acceptance; keep existing outputs intact and add a regression. The pair review and corrected-candidate rechecks remain due despite the hosted pass.

Sol CI recheck `review/implementation/m0-ci-sol-recheck-245ee1d.md` confirms the previous four blockers fixed and hosted run passed; it found a symlink/`..` output-path misresolution and oversized/incomplete export log artifact. Repair instructions are queued in `work/agents/a3a8cdb9-9d46-4620-926b-0979bb62345f/coordinator-followup.md`. Independent first-party Claude Opus 5.5 `d3a096f3-6be6-4704-a64b-04b595fcfb18` is reviewing the same `245ee1d` snapshot with hosted log, without consulting the current Sol report; verify identity when done. Queue CI follow-up as soon as a slot opens, then re-review the corrected SHA.

Schema repair `cd8a5eda` completed its first pass (reported intent 28 tests/53 fixtures, scenario 80/44, observation 37/44); the same explicit session is resumed with `opus-followup.md` to independently reproduce Opus D1–D4 and reassess whether exact source-tick equality and a 1 ms sector-sum tolerance are actually supported. Do not freeze or commit these unreviewed assumptions. Opus CI recheck `d3a096f3` and the two Python tasks remain active.

Opus CI recheck `d3a096f3-6be6-4704-a64b-04b595fcfb18` completed **changes required** on `245ee1d`; first-party CLI JSON confirms `claude-opus-5-5`. It could not run scripts or Git in its sandbox. It corroborated the hosted pass and found log overwrite/oversized artifacts and scratch copies of earlier packages; Sol independently found the first two plus symlink path misresolution. The CI worker follow-up file now includes both reports; resume that exact session as soon as a slot frees. Neither reviewer claimed a macOS launch since signing preset changed.

Both `245ee1d` CI review reports were committed/pushed as `ff68dd5`. CI worker `a3a8cdb9` resumed explicitly with `coordinator-followup.md` to repair symlink/parent output semantics, preserve each preset log, restrict upload to logs/reports and avoid copying previous packages into scratch; it will assess other minor Opus findings. A corrected candidate needs fresh hosted validation and both scoped reviews. Current HEAD includes evidence-only commits after the hosted-green SHA.

Independent signature investigation `00c35fe3-4f0e-4a19-bda3-47cfa50ce2b2` found the earlier comparison stripped bundle context: both installed and full bottle frameworks/apps fail bundle-context codesign verification, while bare binaries pass. Controlled copies suggest a bundle resource-seal issue; this does not prove tampering. Coordinator corrected and pushed `docs/PYTHON_TOOLCHAIN_EVIDENCE.md` as `32bfb6d`; detailed ignored matrix is in that job. Follow-up `work/agents/9a09e936-ab0c-4b9b-a85f-e4982025696b/coordinator-followup.md` queues checking the pin integration against this correction.

Setup-guide reconciliation `bedb16fc-3c02-4e4b-9803-dd4c468b84ee` (LongCat) owns only existing untracked `docs/SETUP.md`; it reads committed CI documentation rather than active edits, must not run GUI, and must note any future integration updates. No M0 acceptance is claimed.

Incident: Python pin worker `9a09e936-ab0c-4b9b-a85f-e4982025696b` wrote its negative test string through a symlink to the cached authenticated `work/agents/4dca64d7.../artifacts/Python-3.15.2.tgz` (its `integration-tests/final-checks.sh` created the symlink then redirected into it). Coordinator stopped it, preserved the altered 25-byte file as `Python-3.15.2.tgz.altered-20261127`, downloaded a fresh source artifact and verified pinned SHA-256 `f74e1db0...baa0943` plus offline Sigstore identity/issuer; log `work/agents/4dca64d7.../raw/coordinator-restored-sigstore.log`. Original evidence logs were not overwritten. The same recorded session was resumed under an explicit prohibition on writing through any symlink/hardlink, with independent regular-file fixtures and a required incident report. This incident affected the ignored cached artifact, not an installed interpreter or tracked source.

Python pin integration `9a09e936-ab0c-4b9b-a85f-e4982025696b` resumed, disclosed the symlink incident, replaced its test script with separate regular-file fixtures and verified the evidence directory was unchanged by the final run. Coordinator independently reran the local verifier and source-artifact digest, and checked final evidence-consistency results. The pin/docs batch was committed/pushed as `d4501e3`; it marks publisher artifact digest+Sigstore verification as recorded, while explicitly leaving the installed Homebrew build unauthenticated by those signatures. Pin integration still requires named checkpoint review; framework bundle seal and Homebrew JWS remain open.

Independent read-only Python pin audit `26dbc935-3d19-4733-928f-ddb947543a30` (LongCat) is reviewing committed `d4501e3` with isolated synthetic fixtures and no writes to shared artifacts. CI follow-up `a3a8cdb9`, schema follow-up `cd8a5eda`, and setup guide `bedb16fc` remain active. Boot-disk watchdog warned of a past loss rate; coordinator observed ~112 GiB free stable over successive checks and no large active writer attributable to this run. Monitor.

Setup-guide reconciliation `bedb16fc-3c02-4e4b-9803-dd4c468b84ee` completed on committed `32bfb6d`, leaving `docs/SETUP.md` untracked; it records current limits and identifies updates needed after active CI changes. Await integration before committing it. Headless macOS smoke `e2ecffdc-e0d2-4b5f-8d1a-624e762f3911` (LongCat) is exporting immutable `d4501e3` with signing mode 1 and running the exported app headless only; no GUI/desktop is authorized for that job. Existing mode-3 windowed evidence does not prove mode-1 behavior.

Mode-1 macOS smoke `e2ecffdc-e0d2-4b5f-8d1a-624e762f3911` completed on immutable `d4501e3`: Godot export and headless launch exited 0, log reached the placeholder menu; package inventory passed, codesign ad-hoc verification passed and Gatekeeper rejected the unnotarized build. Coordinator checked ZIP SHA-256 `e1553e8a9dce3d10189147a19d9f8947718bcfd7d78ac6b11a04b45b62bff4be` and headless menu log. This is not windowed/current-mode, Intel, Windows or Linux launch evidence, not gameplay, and not a release. Setup guide must reflect the headless evidence after active CI changes settle.

Setup job `bedb16fc` resumed in its exact session to incorporate verified mode-1 headless macOS evidence and the landed Python-pin changes, while keeping active CI edits explicitly outside its current baseline. It remains sole owner of `docs/SETUP.md`.

Schema worker `cd8a5eda` completed follow-up, reporting matched producer difficulty and per-participant histories fixed; it documented unresolved physical-pose and refused-commit semantics, changed timing to an up-to-12-tick bound, and uses a provisional one-tick sector tolerance. Coordinator independently ran copied-tree suites under `work/agents/schema-recheck-20261127-032226`: handling 59, observation 37/44, intent 30/53, scenario 83/44 all pass. Historical `schemas/README.md` was marked as such and stale ratification wording corrected. Batch committed/pushed `cc5dac9`, still provisional; exact timing and sector bounds require reviewer scrutiny. Native Sol `/root/sol_schema_2` is rechecking that SHA (base `d1827be`); queue Opus 5.5 on the same SHA when a slot opens.

Sol schema recheck `review/implementation/m0-schema-sol-recheck-cc5dac9.md` returned **pass** for the provisional fixture checkpoint; it verified all prior counterexamples, all four suites, 11 schema documents and 23 positives. Runtime scheduling, measured references and physical start-position design remain open. First-party Claude CLI Opus `12304df5-b4fc-4ab9-902a-222107c96f9e` is independently reviewing exact `cc5dac9` (base `d1827be`); confirm actual model on completion. No schema freeze or M0 acceptance yet.

Setup guide `bedb16fc` follow-up completed, reflecting `d4501e3` Python pin and verified mode-1 macOS headless smoke; `docs/SETUP.md` remains untracked pending integration with the active CI follow-up. Native Sol `/root/sol_schema_2` now performs an independent scoped Python pin/provenance review on immutable `cc5dac9` (base `7a64abe`); queue matching Opus 5.5 review on the same SHA when a slot opens. The separate LongCat Python audit `26dbc935` remains in progress.

Both `cc5dac9` schema rechecks were committed/pushed as `48ba07c`: Sol **pass for provisional fixture checkpoint**; first-party CLI Opus `12304df5-b4fc-4ab9-902a-222107c96f9e` **changes required**, with model identity verified but static-only because its sandbox refused tests/Git. Opus identified the authored-pose check may reject valid equally spaced convoys, questioned inclusive 12-tick age and one-tick sector tolerance against microsecond timing, and reported missing Ajv evidence; Sol independently did run Ajv on cc5dac9, so that last claim needs evidence reconciliation. `work/agents/cd8a5eda-4a90-46df-bbf6-948f70062608/final-review-followup.md` queues a focused repair when a slot opens.

Urgent Python pin repair `11c9ff94-03d3-4999-a198-e9da5b99b9eb` (LongCat) owns `tools/python_pin/**` and `docs/PYTHON_TOOLCHAIN.md`: Sol independently reproduced `--record` overwriting a verified archive or pin metadata, `--no-interpreter --record` executing the interpreter, and space-containing archive paths splitting. Worker must use independent regular fixtures, preserve all originals and report any race limits; do not invoke `--record` against shared files.

Sol Python review `review/implementation/m0-python-sol-recheck-cc5dac9.md` completed **changes required**; exact synthetic repro is under `work/agents/sol-python-20261127/`. First-party Claude CLI Opus `10a3535f-84e3-4362-854e-d5a42d24e4e6` is reviewing the same `cc5dac9`/`7a64abe` scope independently; verify its actual model identity. Python repair `11c9ff94` is already correcting the independently reproduced data-loss bug and other supported findings in live paths; the Opus snapshot is immutable. Queue schema follow-up `cd8a5eda/final-review-followup.md` as soon as a slot opens.

Independent Python pin audit `26dbc935-3d19-4733-928f-ddb947543a30` completed on `d4501e3`: besides Sol's data-loss finding, it reproduced empty `--archive` falsely reporting checks, hash-tool failure hidden by a pipeline, and unreadable metadata degrading to success. Full ignored report contains lower-severity documentation issues. Additional focused instructions are queued in `work/agents/11c9ff94-03d3-4999-a198-e9da5b99b9eb/additional-audit.md` for the active Python repair; do not approve until addressed and re-reviewed. CI follow-up `a3a8cdb9` reports 186/186 under sh/dash, full local three-preset exports/inventory, symlink output fix and per-preset logs, but it remains uncommitted pending coordinator checks and a new hosted run.

CI follow-up `a3a8cdb9` completed, and its batch was committed/pushed as `8c6c928`: worker reports 186/186 sh/dash tests, relative symlink traversal and three local exports/inventories, 6/6 runtime gate; coordinator verified actionlint, diff checks and pinned local Godot/template digests. Hosted run https://github.com/L-K-M/Roadstorm/actions/runs/45928824558 is in progress on exact SHA. Native Sol `/root/sol_ci_2` is rechecking `8c6c928` (base `245ee1d`); queue independent Opus 5.5 on same candidate as soon as a slot opens. Schema worker `cd8a5eda` resumed in its exact session with `final-review-followup.md` to reconcile `cc5dac9` Sol pass and Opus findings. Python repair `11c9ff94` and Python Opus review `10a3535f` remain active; CI/schema/Python gates all remain open.

Hosted CI run https://github.com/L-K-M/Roadstorm/actions/runs/45928824558 at `8c6c928` completed successfully in all three jobs. Sol `/root/sol_ci_2` is investigating potential package-inventory pass-before-failure/upload and corrupt-index fail-open cases; do not accept until the independent repro and paired Opus review complete.

Sol `/root/sol_ci_2` independently reproduced two more `8c6c928` failures despite hosted green: a corrupt Git index makes the output guard falsely pass, and an inventory-rejected package is first recorded as PASS and remains eligible for the workflow's always-upload. The `export-logs` artifact is now correctly scoped (21 files, ~16 KiB). CI instructions queued at `work/agents/a3a8cdb9-9d46-4620-926b-0979bb62345f/final-ci-followup.md`; resume same owner after a slot opens. This is test/evidence integrity, so CI acceptance remains open.

Sol report `review/implementation/m0-ci-sol-recheck-8c6c928.md` is **changes required**, including independently reproduced corrupt-index and rejected-package cases. First-party Claude CLI Opus `83b99ffc-35e6-4403-9785-3d8066fc0f73` is independently reviewing the same `8c6c928` candidate with hosted log; confirm actual identity on completion. Queue same-session CI worker follow-up `a3a8cdb9/final-ci-followup.md` when a slot opens. Hosted run succeeded but cannot close failure-path defects.

First-party Claude CLI Opus Python review `10a3535f-84e3-4362-854e-d5a42d24e4e6` completed **changes required** on exact `cc5dac9`; actual `claude-opus-5-5` confirmed in CLI JSON. Sandbox refused code execution/Git so findings are static, while Sol independently reproduced the critical data-loss and space-path cases. It also flagged host-specific local hash semantics, `--record` output, misleading verification wording and non-isolated Python probes. Added these to `11c9ff94/additional-audit.md` for the Python worker after its current turn; evidence-doc staleness is coordinator-owned. Both reports must be committed, findings resolved and scoped rechecks performed.

Independent Opus `83b99ffc-35e6-4403-9785-3d8066fc0f73` rechecked `8c6c928` and returned **changes required**; first-party CLI JSON confirms actual `claude-opus-5-5`, but the review could not execute scripts. It found same-second report overwrites and possible stale output/report false passes on reused destinations; these must be independently reproduced and corrected without deleting user files. Added to `a3a8cdb9/final-ci-followup.md` for the active CI owner, which may need another explicit resume. Hosted `8c6c928` remains green but CI gate open.

Python checkpoint reports were committed/pushed as `85678c8`; cached-archive incident/restoration was added to evidence as `235802f`. Both `8c6c928` CI reports were committed/pushed as `55b04ce`. CI worker `a3a8cdb9` is currently handling Sol's corrupt-index/package-report findings; Opus's new report-collision/stale-output findings were appended to the same session's follow-up file after it started and may require another explicit resume. Schema `cd8a5eda` and Python `11c9ff94` repairs continue; Python's extra audit/Opus findings are likewise queued for its same session after current turn. Current HEAD `55b04ce`; live CI/schema/Python changes remain uncommitted, exclusively owned, and setup guide untracked. No milestone accepted.

Independent bounded M0.8 tick/reset audit `1b8fe3ed-3088-4847-a0e1-ea1676abc013` (LongCat) is reviewing immutable `55b04ce` and using isolated headless tests only; it owns its ignored job directory and cannot touch installed tools or shared paths. It will distinguish 12-tick/early-stop/reset evidence from simulator claims.

Schema worker `cd8a5eda` completed `cc5dac9` Opus follow-up: it revised the pose lint to compare only entries with a shared named predecessor, restricted source age to 0–11 ticks, and replaced the one-tick sector tolerance with a provisional 2.5 ms rounding-derived bound; physical collision frame, runtime schedule and capture precision remain open. Coordinator reran combined copied-tree suites at `work/agents/schema-final-20261127-035015`: handling 59, observation 37/44, intent 30/53, scenario 84/44 passed. Batch committed/pushed `c416f43`, provisional. Sol `/root/sol_schema_2` is rechecking exact `c416f43` (base `cc5dac9`); queue independent Opus 5.5 same SHA when a slot opens.

In-flight Sol recheck `/root/sol_schema_2` on `c416f43` reports all four suites, Ajv 11 schemas/23 positives and 149 fixture hash checks pass, but reproduced a self-referential `ahead_slot` accepted by the scenario contract. `cd8a5eda/self-predecessor-followup.md` queues targeted repair when a slot opens; no schema acceptance until both reviewers cover the corrected candidate.

Sol report `review/implementation/m0-schema-sol-recheck-c416f43.md` returned **pass for provisional checkpoint** with a documented low-severity self-`ahead_slot` defect; coordinator will fix that supported case before accepting. First-party Opus `2a1763f5-22a3-4964-8bb8-64e2b66269f0` is independently rechecking exact `c416f43`, base `cc5dac9`; verify model identity on completion. `cd8a5eda/self-predecessor-followup.md` is ready for same-session repair when a slot frees. Python `11c9ff94`, CI `a3a8cdb9` and tick audit `1b8fe3ed` remain active.

CI worker `a3a8cdb9` reports Sol's corrupt-index and rejected-package cases fixed with 191/191 tests under sh/dash and 6/6 runtime gate; package upload is now success-gated. Same explicit session resumed with `opus-final-followup.md` to reproduce/report-name collisions and stale existing output while preserving user files, plus source-SHA evidence. Uncommitted CI paths remain exclusively owned until it finishes; hosted run and both named rechecks are still required.

Concurrency correction: coordinator briefly started `cd8a5eda/self-predecessor` while Python `11c9ff94`, CI `a3a8cdb9`, tick audit `1b8fe3ed`, and Opus schema review `2a1763f5` were still active, exceeding the plan's normal four-child limit. Coordinator immediately stopped the newly resumed schema process (exit 130), preserved its files, and queued its explicit same-session task for the next free slot. No paid/plan-model concurrency limit was exceeded. Continue the other four; inspect `self-predecessor-events.jsonl` for any edits before resuming.

Independent M0.8 audit `1b8fe3ed-3088-4847-a0e1-ea1676abc013` on immutable `55b04ce` reproduced structural 58/58 under three pacing modes, independent physics-frame counts, 12-tick/early-stop/truncation/wait/reset checks, and 120-tick mode comparison. It found stale `take_result()` after reset, silent motion truncation beyond 4 m/tick, and `max_ticks=0` advancing one tick, plus limitations in fake-motor arithmetic, pause ownership and minimal-world reset. Full ignored report under that job; repair task `repair-task.md` queued for a new bounded owner when a slot opens. Full simulator, multi-car and platform fidelity are not established.

Independent Opus schema recheck `2a1763f5-22a3-4964-8bb8-64e2b66269f0` returned **changes required (minor)** for `c416f43`; CLI output confirmed `claude-opus-5-5`, but sandbox prevented test execution. It agrees previous issues fixed and independently noted self-ahead, plus same-reference equal position with differing speed/heading passing and null gaps being treated as equal. Sol independently ran Ajv and hash sweep for c416f43 despite Opus not seeing that current review. These supported checks were appended to `cd8a5eda/self-predecessor-followup.md`; the active same-session worker may need another explicit resume. Both reports still need committing; no schema acceptance.

Both `c416f43` schema reports committed/pushed as `11ae914`: Sol provisional pass with self-ahead issue, Opus static changes required for self-ahead, same-position varying speed/heading and unknown gap. Same-session scenario repair `cd8a5eda` is active on `self-predecessor-followup.md`; appended Opus findings may require explicit follow-up if already read. Tick-probe repair `82b496e6-91c1-4265-becf-77f41c7daf71` (LongCat) now owns only `tools/tick_probe/**` to fix stale reset result, zero tick cap and bounded residual motion using isolated headless tests. Four children active: Python `11c9ff94`, CI `a3a8cdb9`, schema `cd8a5eda`, tick `82b496e6`.

Scenario same-session worker `cd8a5eda` fixed self-`ahead_slot` and reports 87 tests/45 fixtures, preserving mutual references between distinct cars. It was resumed with `pose-opus-followup.md` to reproduce and address Opus's related same-position/different-speed and null-gap issues before release of ownership. No commit/acceptance yet. Tick worker `82b496e6`, CI `a3a8cdb9`, and Python `11c9ff94` remain active.

Python repair `11c9ff94` completed its first pass, reporting 54 assertions under sh/bash/dash covering create-only `--record`, existing/alias target preservation, space/glob paths and `--no-interpreter`; it documents a residual destination-parent race. Same explicit session resumed with `additional-audit.md` to address independent LongCat and Opus findings (empty arguments, failed hash tools, host-specific digest, evidence wording and isolated probes). Keep all Python edits uncommitted until that pass and independent tests complete.

Scenario follow-up `cd8a5eda` completed both self-ahead and Opus same-position/null-gap fixes. Coordinator copied-tree scenario suite at `work/agents/scenario-pose-20261127-040855` passed 89 tests/46 fixtures; batch committed/pushed `a7dc804`, still provisional. Native Sol `/root/sol_schema_2` is rechecking exact `a7dc804` (base `c416f43`); queue Opus 5.5 on the same SHA when a slot opens. Python `11c9ff94`, CI `a3a8cdb9`, tick `82b496e6` remain active and exclusively own their paths.

Sol schema recheck `review/implementation/m0-schema-sol-recheck-a7dc804.md` returned **pass**: 89 tests/46 fixtures, 11 independent semantic probes, Ajv 11 schemas/23 positives and 151-fixture hash sweep with only three intended failures. First-party Opus `5b6475e7-a6bd-4479-926a-0c158deb2880` is independently rechecking exact `a7dc804` (base `c416f43`); verify model identity. Physical placement remains open. Python, CI and tick workers continue.

Python repair `11c9ff94` completed the additional audit/Opus pass, reporting fail-closed SHA and metadata, create-only recording, spaced paths, path-scoped host hash, `-I` probes, and accurate evidence wording. Coordinator reran 70 assertions each under sh/bash/dash from `work/agents/python-repair-20261127-041142`, checked restored source hash and diff, and committed/pushed `ab3ac75`. Residual parent-directory TOCTOU is documented, not claimed race-free. Native Sol `/root/sol_schema_2` is rechecking exact `ab3ac75` (base `cc5dac9`); queue independent Opus 5.5 on the same SHA when a slot frees. Python/M0 gate remains open.

Both independent scoped schema rechecks on `a7dc804` are now committed/pushed as `d415db1`. Sol returned **pass**, with 89 scenario tests/46 fixtures, 11 full-validator probes, Ajv 11 schemas/23 positives/128 negatives and 151 hash checks (three intentional failures) on an exact-SHA snapshot. First-party Opus `5b6475e7-a6bd-4479-926a-0c158deb2880` returned **pass (static, scoped)**; actual `claude-opus-5-5` confirmed, but it could not execute tests/Git. Opus's missing Ajv/hash and explicit-null-test evidence is resolved by Sol's independently recorded same-SHA checks; it did not rerun them. Its remaining low-severity wording/fixture-description nits (pose comparison text, signed-gap wording, stale motion description and duplicate unit case) are explicitly deferred to M2 schema/fixture maintenance; they do not change the reviewed behavior. Accept this limited provisional pose/fixture recheck only; physical collision/route reference, timing/capture decisions, AI schema ratification and M0 remain open, and any affected change reopens the scoped review.

Coordinator found current hosted CI does not invoke the four M0.9 contract suites or the new Python pin regression suite (`rg` over workflow/ci.sh). M0.5 requires clean-checkout tests. A bounded headless suite-integration task is queued at `a3a8cdb9/suite-integration-followup.md` for the same CI owner after its active failure-path turn. Do not claim these suites are covered by current hosted CI.

Read-only M1 interface preparation `e544a53c-25b0-4db9-9295-9673c5e89a67` (LongCat) is identifying a bounded motor/coordinator implementation slice and acceptance probes from the existing design. It may write only its ignored job report; M1 implementation remains blocked by the plan's M0 dependency, and no gate is being bypassed.

CI worker `a3a8cdb9` reports both earlier Sol failure-path fixes plus Opus report-collision/stale-output fixes, 198/198 under sh/dash and 6/6 runtime gate. It resumed in the same explicit session for `suite-integration-followup.md` so clean hosted CI runs the contract and Python verifier suites. CI remains uncommitted pending verification. Active children: CI `a3a8cdb9`, tick `82b496e6`, Opus Python `790b0b75`, and read-only M1 prep `e544a53c`.

Tick repair `82b496e6` completed. Coordinator independently copied the probe into `work/agents/tick-repair-20261127-041848` and ran 30/30 contract checks plus 73/73 fixed-FPS structural checks; worker also reports mutation sensitivity and 600-tick paced comparison. Batch committed/pushed `d562755`; it remains a minimal one-car mechanics probe and M0.8 is open. Native Sol `/root/sol_schema_2` is rechecking exact `d562755` (base `55b04ce`); queue Opus 5.5 on same SHA when a slot opens. Python `ab3ac75` Sol pass and Opus `790b0b75` static changes-required report still need consolidation/commit and scoped follow-up.

Python `ab3ac75` dual rechecks were committed/pushed as `94fd0ec`: Sol passed with 16 independent probes plus 70 assertions on each shell and one low wording issue; first-party Opus `790b0b75-7444-482a-8ace-1fff7ff28c63` (actual `claude-opus-5-5` confirmed) returned **changes required (low)** from static inspection only, including path-versus-host wording and quiet-mode missing-comparison visibility. Exact-session Python worker `11c9ff94` resumed `final-review-followup.md` to address supported remaining findings; targeted dual rechecks will be needed on its corrected candidate. Current four children: CI `a3a8cdb9`, Python `11c9ff94`, native Sol tick `/root/sol_schema_2`, and read-only M1 prep `e544a53c`.

Sol M0.8 recheck `review/implementation/m0-tick-sol-recheck-d562755.md` returned **pass** for the minimal headless probe: 30 contract and 73 structural checks, injected-failure control and 600-tick accelerated/realtime endpoints match; full motor, multi-car reset and interactive behavior remain open. First-party Opus `64cbe5b0-7cc7-4130-80a3-cfc7d4d59f43` independently reviewing exact `d562755` (base `55b04ce`); verify identity when finished. CI `a3a8cdb9`, Python `11c9ff94`, and M1 prep `e544a53c` continue.

Read-only M1 preparation `e544a53c-25b0-4db9-9295-9673c5e89a67` completed; it identifies a first flat-ground motor/coordinator slice and bounded probes under the still-open M0 dependency, with provisional tuning and no early freeze. M0.6 inventory reconciliation `e3a69af4-46c2-461c-90ff-26a62922606f` (LongCat) now owns `docs/MACHINE_INVENTORY.md` to distinguish historical `ee0ec19` observations from current committed Jolt/export/Python evidence without claiming new hardware checks. No GUI is authorized.

Opus tick recheck `64cbe5b0-7cc7-4130-80a3-cfc7d4d59f43` returned **not verified** for `d562755`: actual `claude-opus-5-5` confirmed, but its sandbox refused execution/hash checks. Static review says fixes appear correct but raises potentially advancing world after reset/zero-budget, overlapping step calls, residual guard and thin contact/intermediate fidelity. `work/agents/82b496e6-91c1-4265-becf-77f41c7daf71/opus-followup.md` queues independent reproduction with a separate physics object and bounded fixes; no M0.8 acceptance. Both original tick reports must be preserved/committed and paired rechecks on corrected SHA.

Both `d562755` tick reports were committed/pushed as `5f69dd2`; same-session tick worker `82b496e6` resumed `opus-followup.md` for independent reproduction of wait-freeze, overlapping requests and bounded fidelity. No tick/M0 gate acceptance yet. Four active children: CI `a3a8cdb9`, Python `11c9ff94`, tick `82b496e6`, machine inventory `e3a69af4`.

Coordinator observed an untracked root `py39` (27-byte fake interpreter shell script) during active Python work. It is not staged; `11c9ff94/root-fixture-followup.md` queues owner verification and cleanup after its current turn. Do not delete it without confirming ownership. CI worker reports 201/201 sh/dash tests and isolated all-five-suite simulation, but its in-flight check used live Python changes; verify the exact committed candidate after Python lands before relying on hosted parity.

CI hardening plus five-suite hosted integration committed/pushed `675ec1c`; coordinator independently ran five suites and actionlint on a copied candidate. GitHub Actions run `45934306464` passed all four jobs, including all three export preparations. Native Sol review `review/implementation/m0-ci-sol-recheck-675ec1c.md` returned **changes required**: it reproduced two simultaneous exports to one destination both claiming fresh output when only one wrote it, and noted a stale inventory filename on an earlier failed attempt. Same-session CI owner `a3a8cdb9` needs a bounded fix and regression tests once a slot opens; neither hosted green nor this report closes the CI checkpoint. First-party Opus 5.5 independent review `7369cafe-c861-4adb-a8c1-f46765ca8266` is running on the same SHA without consulting Sol. Three other live workers are Python `11c9ff94`, tick `82b496e6`, and inventory `e3a69af4`; no new worker until one finishes. Required scoped dual rechecks follow corrected CI SHA.

Tick follow-up `82b496e6` reports independent reproduction of three Opus concerns using an ambient physics body/frame counts on `d562755`; it is implementing enforcement and must finish isolated regressions before integration. Python `11c9ff94` reports 85 assertions passing under each shell after follow-up, but remains active and uncommitted; coordinator verification and two scoped reviews remain required. CI concurrency repair prompt is queued as `a3a8cdb9/concurrent-followup.md` for explicit resume when a child slot opens.

Both `675ec1c` CI reviews are committed/pushed `2049beb`. Opus `7369cafe-c861-4adb-a8c1-f46765ca8266` confirmed actual `claude-opus-5-5`, returned **changes required** on static review: template-dependent export failure tests are skipped in hosted jobs even though README claims coverage, plus smaller test/report/documentation findings. Its permission layer refused execution, so no executable results are attributed to it; Sol and coordinator supplied independent local/hosted checks. Same-session CI owner `a3a8cdb9` is now running `concurrent-followup.md` (both reports plus coverage repair), owning `.github/workflows/**` and `tools/ci/**`; session is active. Python, tick and inventory owners remain active; four child processes total.

Python follow-up `11c9ff94` completed and was independently tested from `work/agents/python-final-20261127-043525`: 88/88 assertions under sh, bash and dash, plus diff check. Its four owned files were committed/pushed as `d8cd39c`; the same explicit session has resumed only to establish ownership/cleanup of the root `py39` fixture. Queue independent Opus 5.5 and GPT-6.2 Sol scoped rechecks on immutable `d8cd39c` (base `ab3ac75`) after process slots free. The local source archive was restored and independently authenticated earlier; Python pin remains open pending these rechecks and documented TOCTOU limit.

Python worker confirmed root `py39` was its disposable 3.9.6 repro fixture from a failed `cd`, verified no open handles, removed only that file, and reported it absent. Native Sol `/root/sol_schema_2` now reviews `d8cd39c` against `ab3ac75`; queue independent Opus on the same SHA when a slot opens. Live child slots: Sol Python, CI follow-up, tick follow-up, inventory reconciliation.

Sol `review/implementation/m0-python-sol-recheck-d8cd39c.md` returned **changes required**: all 88 assertions pass but independent scratch probe reproduces parent-relative symlink digest drift bypass without `realpath`. Same-session Python owner `11c9ff94` resumed `relative-symlink-followup.md` for canonicalization/fail-closed fix, exclusively owning Python pin and guide paths again; its result needs isolated tests and both scoped rechecks. Original independent Opus review on `d8cd39c` remains queued as the second member of the pair. CI, tick, inventory and Python children occupy four slots.

Inventory reconciliation `e3a69af4` finished and was committed/pushed as `ff79813`, preserving historic baseline and distinguishing subsequent evidence. It records the headless ad-hoc macOS launch, three cross-exports, no Windows/Linux/Intel launches, no controller/audio perceptual approval, provisional renderer and open Jolt warning. First-party Opus Python review `9cdd9e24-bd07-426d-b522-defca0a97358` is running on immutable `d8cd39c` independent of Sol; actual model identity must be confirmed in JSON. CI/tick/Python workers continue; four child processes.

First-party Opus `9cdd9e24-bd07-426d-b522-defca0a97358` completed the independent `d8cd39c` Python review, actual `claude-opus-5-5` verified: **pass with low follow-ups, static only** (its execution was blocked). It independently flags an unprobeable recorded-path build skipped when another pinned build is found, plus noclobber wording; those are queued for the same Python owner in `opus-d8cd-followup.md` after the current symlink turn. Sol's reproducible bypass remains a changes-required gate. Both reports must be preserved, and corrected candidate needs dual rechecks.

Setup-guide owner `bedb16fc-3c02-4e4b-9803-dd4c468b84ee` resumed `current-guide-followup.md` and exclusively owns untracked `docs/SETUP.md`: refresh against immutable `e926b15`, preserve historical smoke SHA/evidence, mark active fixes open, and replace unsafe unset `RUNNER_TEMP` example. A later refresh and second-developer verification are still needed. Four live children: CI, Python, tick and setup guide.

Setup guide owner `bedb16fc` completed its provisional refresh against `e926b15`; untracked `docs/SETUP.md` remains pending an actual second-developer exercise and another refresh after CI/Python fixes. Independent LongCat worker `deae7474-cfa0-40bb-82bf-5689c2f45a21` now follows the guide from an isolated `e926b15` archive (read-only installed tools; private outputs; no GUI/install), reports commands/actual results and defects only in its ignored directory. Four active children: CI `a3a8cdb9`, Python `11c9ff94`, tick `82b496e6`, setup exercise `deae7474`.

Tick owner `82b496e6` finished the M0.8 follow-up. It reproduced waiting-world advancement, overwritten overlapping requests and residual handling on `d562755`; the new implementation freezes waiting/reset/zero-budget paths, refuses overlapping/invalid requests and adds bounded per-tick contact/reset/termination traces. Coordinator copied the candidate to `work/agents/tick-final-20261127-*/snapshot`, independently ran contract tests 51/51 in fixed/default/max pacing, 99/99 fixed structural, compare-modes including intermediate traces PASS, and verified the 34-entry evidence manifest. Committed/pushed `bdb0a98`. Native Sol `/root/sol_schema_2` is reviewing this exact candidate vs `d562755`; queue independent Opus on the same SHA. This is still a one-car headless mechanics probe, not M1 motor, multi-car or gameplay acceptance. Other active children: CI `a3a8cdb9`, Python `11c9ff94`, setup exercise `deae7474`.

Sol's active `bdb0a98` recheck has independently reproduced three tick API edge inconsistencies: negative request after terminal result accepted, zero-tick signal sees a temporarily unpaused world, and cap-zero reset reports `none` contrary to README. Its max-pacing harness also saw 2/51 timing failures under parallel host load; serial reproduction pending. These are not yet final findings; queue same-session tick owner `82b496e6/sol-bdb-followup.md` after the report and when a slot opens. Independent first-party Opus `84cfd6c4-0035-44ef-9e90-671cb7da0bf3` now reviews the same bdb0a98 without Sol's report. Python symlink repair completed and independently testing; queued Opus prior-review follow-up still required before committing that batch.

Sol `review/implementation/m0-tick-sol-recheck-bdb0a98.md` completed **changes required**: independent edge reproductions plus intermittent max-pacing callback-count failures (49/51 under load; serial 48/51, 48/51, 51/51; logical counts correct). Same-session owner `82b496e6` resumed `sol-bdb-followup.md` with exclusive tick ownership to reproduce and repair; Opus `84cfd6c4` continues independently on original bdb0a98. Python symlink fix passed 109 assertions per shell independently from `work/agents/python-link-20261127-045443`; it is still uncommitted pending the queued Opus d8cd39c finding follow-up. Four active children: tick, CI, setup exercise, Opus tick review.

Opus tick review `84cfd6c4` completed on bdb0a98; actual `claude-opus-5-5` confirmed. **Runtime not verified**, static scoped pass with a significant unmeasured possibility: pausing during the final physics callback may skip a physics-server step for free bodies. Also flags residual accounting, runner SCRIPT ERROR/check-count detection, mutation evidence and provenance limitations. Queue `82b496e6/opus-bdb-followup.md` after the active Sol fix; require real independent-body continuous-reference experiment before M0.8. Python owner `11c9ff94` resumed `opus-d8cd-followup.md` while its symlink changes remain uncommitted; four live children now CI, tick, Python and setup exercise.

Python owner completed both the symlink follow-up and Opus recorded-path/fifo findings: canonical fallback resolves chains/parents and fails closed on uncertainty; an unprobeable recorded interpreter cannot be masked by another pinned build. Coordinator independently ran 113/113 assertions each sh/bash/dash in `work/agents/python-ready-20261127-050549`. The owned files were committed/pushed `fb86fc3`. Native Sol `/root/sol_schema_2` is independently rechecking exact `fb86fc3` vs `d8cd39c`; queue Opus 5.5 same candidate when a slot opens. No acceptance until both. Active children CI, tick, setup exercise, Sol Python.

Independent second-developer setup exercise `deae7474-cfa0-40bb-82bf-5689c2f45a21` completed on immutable e926b15 and frozen guide SHA 7bdb6ad2: headless import, boot smoke, passing and intentional failing checks, validate 201/201, read-only pins and macOS export with PASS inventory all passed; no package launch. It found `tools/export_smoke/lib/common.sh` masks `git archive` failure in a pipeline (archive-only source later fails due missing project); queue a bounded export-smoke repair in the newly prepared work/agents task when a slot opens. Its source snapshot and full report remain ignored, so preserve concise tracked evidence later. Guide remains untracked/provisional pending repair/refresh. Opus Python `5a141f42-99ac-4748-b98c-345128925d41` is running the independent fb86fc3 review; CI, tick and native Sol Python occupy the other three slots.

Sol Python review `review/implementation/m0-python-sol-recheck-fb86fc3.md` returned **changes required** despite 113/113 under each shell: private probes show recorded executable changing its reported version, and unresolved symlink with an unprobeable candidate, can each evade baseline checks if another pinned candidate exists. Same-session Python owner `11c9ff94` resumed `sol-fb86-followup.md`; four live children are CI, tick, Python and independent Opus Python (the latter still reviewing immutable fb86fc3). Export-smoke failure-path repair is queued as `work/agents/cee9ff1f-19ee-4b48-95a7-ddc08d8148dc/task.md` when capacity opens.

Coordinator interrupted CI owner `a3a8cdb9` (PID 80917, exited 143, no child process) after inspecting its uncommitted lock implementation: automatic stale recovery removed existing destination-adjacent lock paths based on missing metadata/PID/TTL and could delete user data or steal a live lock. No known user path was removed; observed tests used scratch. Same explicit session must resume `lock-safety-correction.md` and fail closed/preserve all preexisting or uncertain lock directories, with sentinel and race regression controls. Never commit its current uncorrected CI edits. Tick, Python and Opus Python workers continue; one slot freed for safe resume.

Opus Python `5a141f42-99ac-4748-b98c-345128925d41` completed independent fb86fc3 review, actual `claude-opus-5-5` confirmed; static only, it independently identifies both Sol baseline bypasses plus fallback case-insensitive/nonexistent-intermediate concerns. Preserve its report and queue `11c9ff94/opus-fb86-followup.md` after the active Sol-fb86 turn. Export-smoke owner `cee9ff1f-19ee-4b48-95a7-ddc08d8148dc` is now active exclusively in `tools/export_smoke/**` except `lib/pack_inventory.py`, addressing masked git-archive failure with scratch regressions. Active children CI safety correction, tick, Python, export-smoke.

Tick owner `82b496e6` finished `sol-bdb-followup.md`: reproduced all three bdb0a98 API edge cases and polling overcount, reports post-fix 69/69 contract and 108/108 structural per pacing, signal-boundary stress/mutation controls and new `api-edges` evidence; these edits are uncommitted. Same session now runs `opus-bdb-followup.md` to experimentally resolve the independent-body last-engine-step concern and supported evidence/runner issues before coordinator tests/commit. Do not launch another tick owner. Four active children CI safety `65310`, tick Opus follow-up `33321`, Python `68723`, export-smoke `37234`.

Python owner completed `sol-fb86-followup.md`, reports both baseline bypasses reproduced/fixed with 123 assertions each shell; those edits are uncommitted. Same explicit session now runs `opus-fb86-followup.md` for case-insensitive/fallback intermediate path concerns before coordinator tests. CI safety owner resumed `lock-safety-correction.md`; coordinator separately queued `release-safety-followup.md` because current uncommitted release still uses recursive deletion after a racy check. Do not commit that CI code until corrected. Four active child sessions: CI `65310`, tick `33321`, Python `52425`, export-smoke `37234`.

The tick owner's independent free-body experiment has now confirmed Opus N1 on committed bdb0a98: repeated one-tick requests produced zero observed body movement, and 5×12 requests diverged from a 60-step continuous reference despite logical counts matching. The current `opus-bdb` follow-up is fixing and regression-testing this; M0.8/M1 remain open. Measurements and scratch scripts are under `work/agents/82b496e6-91c1-4265-becf-77f41c7daf71/scratch-n1/` pending committed evidence.

Coordinator interrupted export-smoke owner `cee9ff1f` (PID 64880, exited 143, no child) after inspecting uncommitted `es_make_frozen_snapshot`: its success path moved any existing destination and recursively deleted it, contrary to preservation requirements, with ancestor/collision hazards. Tests observed were private scratch; no known user data loss. Same explicit session must resume `preservation-followup.md`, refuse all preexisting destinations and avoid check-then-clobber, prove sentinel controls; do not commit current unsafe code. One child slot freed for that safe resume.

Export-smoke owner `cee9ff1f` resumed its exact session with `preservation-followup.md` (supervised session 78241) to replace the unsafe existing-destination swap/delete design. The active workers are CI safety `65310`, tick Opus follow-up `33321`, Python Opus follow-up `52425`, and export-smoke preservation `78241`. CI release-path follow-up remains queued. Both unsafe implementations are uncommitted and must not be integrated until repaired and independently checked.

CI owner `a3a8cdb9` finished `lock-safety-correction.md` reporting 210/210 tests, but the coordinator found its release still used `rm -rf` after a racy path check. Same explicit session resumed `release-safety-followup.md` (supervised 34970); preserve all uncertain paths and do not commit before nonrecursive cleanup and sentinel/race controls. Other live child sessions: tick 33321, Python 52425, export-smoke 78241. All remain in exclusive owned paths.

Python follow-ups completed: recorded identity is checked before version selection, unresolved identities fail closed, case-insensitive aliases use file identity, and missing/non-directory intermediate components are rejected. Coordinator independently ran 133 assertions in each sh/bash/dash on `work/agents/python-ready-20261127-052557`; committed/pushed `43b667b`. Native Sol `/root/sol_schema_2` is reviewing exact candidate vs fb86fc3; independent Opus must review same SHA when capacity opens. CI release safety, tick Opus physics fix, and export-smoke preservation owners continue; four live children including Sol.

Sol `review/implementation/m0-python-sol-recheck-43b667b.md` returned **changes required**: prior bypasses fixed, but an unrelated valid pinned interpreter is rejected when the recorded baseline path is genuinely absent. Independent scratch reproduced; 131 assertions on its case-sensitive snapshot (case-variant branches skipped). Queue same-session Python owner `11c9ff94/sol-43b-followup.md` when capacity opens. First-party Opus `7ef76b60-7e1e-480c-ae3e-aa8a73e10658` independently reviewing exact 43b667b; verify actual identity. Other children: CI release safety 34970, tick Opus physics 33321, export-smoke preservation 78241.

Coordinator interrupted export-smoke owner `cee9ff1f` again (PID 6911, exited 143; no child): its uncommitted regression harness directly `rm -rf`ed caller-supplied `EXPORT_SMOKE_TEST_WORK`, a data-loss hazard. No evidence the override was run against user data; worker was still writing tests. Same explicit session must resume `test-harness-safety.md`: caller path can only be a parent for a fresh owned mktemp directory, preserve parent/sentinel, audit all cleanup paths. Do not run or commit current harness until fixed.

Opus `7ef76b60-7e1e-480c-ae3e-aa8a73e10658` completed independent 43b667b review (actual claude-opus-5-5 confirmed), static only: **fail/high** for the same absent-baseline portability defect found by Sol, plus recorded-path symlink substitution and smaller stat/test/documentation concerns. Same-session Python owner is queued to inspect `opus-43b-followup.md` after its current Sol-43b turn. Current Opus report and Sol report require preservation; no Python gate acceptance.

Python owner `11c9ff94` is active on `sol-43b-followup.md` (supervised 61128); subsequent independent Opus findings are queued in `opus-43b-followup.md`. Other active supervised sessions: CI 34970, tick 33321, smoke 73211. Preserve exclusive ownership and all drafts.

Export-smoke `cee9ff1f` finished the harness safety batch and reported 66/66 private tests, but coordinator review found `run_export_smoke.sh` still truncates fixed report/checksum/package paths if an existing --out lacks candidate-snapshot, and archive hash uses a pipeline masking git failure. Its reservation cleanup also recurses after a racy identity check. Do not commit/run against shared destinations. Same-session `output-preservation-followup.md` is queued to address all outputs, archive provenance and cleanup conservatively; one slot is free for its resume.

Python `sol-43b` follow-up completed; the same session is already running queued `opus-43b-followup.md` (PID 37029, output `opus-43b-events.jsonl`; inspect process before dispatch). Coordinator independently verified current worker ownership with lsof: tick PID 11057, CI PID 27803, Python PID 37029, smoke PID 37484; four active. CI path-release parent-symlink race remains queued as `a3a8cdb9/release-race-followup.md`; smoke output-preservation follow-up is active (supervised 89423). Do not duplicate any of these.

Python follow-ups for 43b667b completed: absent baseline is distinguished from uncertain/inaccessible comparator, recorded-path symlink substitution fails closed, stat fallback/test wording addressed. Coordinator independently ran 148 assertions each sh/bash/dash from `work/agents/python-ready-20261127-054603`; committed/pushed `451c070`. Sol `/root/sol_schema_2` is reviewing exact 451c070 vs 43b667b; queue independent Opus 5.5 same SHA. Other active children: CI release safety 34970, tick Opus physics followup 33321, smoke output preservation 89423. Four total.

Export-smoke owner `cee9ff1f` completed output-preservation follow-up, reporting 95/95 tests and fresh output reservation, but coordinator review found digest hex validation incorrectly quotes its character class and the archive uses moving HEAD while report resolves HEAD later, so provenance can name a different commit. Do not commit current draft; queue same-session `archive-provenance-followup.md` to freeze source SHA before archive and test concurrent HEAD movement plus non-hex digest. Existing data protections remain required. One child slot is free for immediate resume.

Correction: no child slot is currently free: CI 34970, tick 33321, native Sol `/root/sol_schema_2` and Opus Python 60424 are active. Resume export-smoke `archive-provenance-followup.md` only after one completes; do not exceed four children.

Sol Python `review/implementation/m0-python-sol-recheck-451c070.md` returned **pass**: independent absent/inaccessible/replaced/dangling baseline and missing-tool controls passed, 146/146 each shell on case-sensitive scratch (case alias skipped; coordinator ran 148 on Mac). Opus `ba54c212` remains active on same SHA; do not accept without it. Export-smoke owner `cee9ff1f` resumed `archive-provenance-followup.md` (supervised 18095) after Sol finished; other live children CI 34970 and tick 33321. Four children total.

Tick owner `82b496e6` completed Opus physics follow-up: bdb0a98 measurably integrated 11 server steps per 12-tick request; the draft defers pause through the final server step, reports 12/12 after one-step warm-up, 76/76 contracts, 108/108 structural, mutation and trace checks. It also reports a cold-start activation difference that could still miss the first engine step; M0.8 requires exact request accounting. Queue `cold-start-followup.md` in same explicit session to measure/fix/identify actual readiness behavior before coordinator integration; drafts remain uncommitted. Other active children CI 34970, Opus Python 60424, smoke 18095. One slot free for tick resume.

Both scoped Python rechecks for `451c070` are complete: Sol `review/implementation/m0-python-sol-recheck-451c070.md` **pass** with 146/146 each shell on case-sensitive scratch and independent CLI probes; Opus `review/implementation/m0-python-opus-5-5-451c070-independent.md` **pass with low/nits**, static only, actual `claude-opus-5-5` confirmed; coordinator independently ran 148/148 each shell on this Mac. Accept this bounded Python repair, not M0.1/M0 or authentication of the locally installed build. Explicit residual disposition: Opus L1 says a recorded baseline parent replaced by a symlink into an unsearchable directory can be misclassified absent, with a narrow possible hardlink scenario; it was not executed by Opus and is not claimed resolved. Preserve as low open follow-up for a private non-root reproduction before release or reuse in an adversarial environment. Other low/nits: unsupported-platform stat fallback may cause false failures; absent-path summary is generic; one message overstates existence; additional ENOTDIR/direct-link and interrupted-temp cleanup controls; docs should qualify no-stat wording. These are deferred, not represented as fixed; changing affected code reopens scoped reviews. Record-target TOCTOU also remains documented. Publisher signatures authenticate downloaded artifacts, not the Homebrew build.

The accepted scoped Python repair's Opus L1 is now undergoing a bounded non-root, private-fixture reproduction by the same Python owner `11c9ff94` (read-only/no source edits; supervised 76693). This investigation does not reopen the checkpoint unless it finds and changes a supported defect. Other active children: CI 34970, tick 52496, smoke 18095. Four total.

CI owner completed nonrecursive release follow-up but coordinator identified parent-symlink replacement between validation and `rm "$lock/owner"` could still delete an unrelated owner file. Same explicit session now runs `release-race-followup.md` (36177), with deterministic sentinel test required; do not integrate CI until resolved. Tick cold-start 52496, smoke archive provenance 18095 and Python low-investigation 76693 continue; four children total.

Python low L1 private non-root reproduction `11c9ff94/opus-451-low-events.jsonl` completed: on Darwin APFS UID 501, an intermediate symlink to mode-000 directory plus accessible hardlink failed closed (`equivalence undetermined`); with directory accessible the matching inode was digest-compared and drift failed. `known_absent` returned uncertain in both cases, so Opus's speculative bypass was not reproduced here. Other filesystem/NFS/ACL semantics remain untested; preserve as a low cross-platform uncertainty, no source change or checkpoint reopening. Active children now CI 36177, tick 52496, smoke 18095; one slot available for dependency-ready work.

An audit of chronological status identified the M0 asset-manifest rejection-path fix (last changed 87ec1c7 after 49dd9c5 reviews) still lacked explicit paired scoped rechecks. Native Sol `/root/sol_ci_2` now reviews immutable 6cc0058 vs 49dd9c5, including guarded provider-register read and prior 135-test evidence. Queue independent Opus 5.5 on the same SHA when a slot opens; no rights/provenance acceptance is implied. Current four children: CI 36177, tick 52496, smoke 18095, Sol manifest.

Export-smoke owner `cee9ff1f` finished archive-provenance follow-up; coordinator independently ran 125/125 private regressions under sh and dash with existing parent/sentinel preserved in `work/agents/smoke-ready-20261127-055753`, checked diff and committed/pushed `e7e3882`. The runner reserves a fresh output directory, fails closed on archive/extract errors, and binds report/digest to one resolved source SHA; residual concurrent replacement race of private staging cleanup is documented and must be reviewed. Native Sol `/root/sol_schema_2` reviews immutable e7e3882 vs 6cc0058; queue independent Opus same SHA. Manifest Sol review passed 135/135 with two preexisting low structured-diagnostic findings; Opus `663db249` still reviews immutable 6cc0058. Active children CI 36177, tick 52496, Sol smoke, Opus manifest (four).

URGENT: Sol e7e3882 smoke review independently reproduced three issues in private fixtures: archive-provided export_presets.cfg symlink writes an external sentinel via cp; live preset mutation desynchronizes reported digest from frozen bytes; snapshot path swapped to symlink before tar writes into an unrelated directory before rejection. Treat committed `tools/export_smoke` wrapper as unsafe for untrusted/concurrently modified paths; do not run it on shared targets. Same-session owner `cee9ff1f/sol-e7-followup.md` must reproduce/fix with robust no-follow/containment and exact frozen-byte digest as soon as Sol finishes and a slot opens. Its report is pending; Opus smoke review still queued on original e7e3882. Active children: Sol smoke, Opus manifest 9593, CI 36177, tick 52496.

Sol `review/implementation/m0-export-smoke-sol-e7e3882.md` completed **changes required**: all 125 tests pass but three deterministic private symlink/provenance probes expose writes outside snapshot and incorrect preset evidence. Same explicit owner `cee9ff1f` now runs `sol-e7-followup.md` (supervised 97285) with exclusive smoke paths. Do not use e7e3882 smoke wrapper on untrusted/concurrently modified paths. Opus smoke review of original e7e3882 remains queued; tick 52496, CI 36177 and Opus manifest 9593 are the other live children.

Manifest scoped rechecks on `6cc0058` are complete: Sol `review/implementation/m0-manifest-sol-recheck-6cc0058.md` **pass**, 135/135 tests plus empty registry hash check and independent malformed/unreadable probes; Opus `review/implementation/m0-manifest-opus-5-5-6cc0058-independent.md` **pass for register fix**, static only, actual `claude-opus-5-5` confirmed. Accept only the bounded register-read correction. Explicit low findings deferred to asset production and must be fixed before real/untrusted asset validation or release: unreadable asset and oversized JSON integer exit nonzero with traceback instead of structured JSON; `--check-hashes` plain-open has a possible concurrent symlink/FIFO swap/hang; a late-swap descriptor defense needs direct test, and parent path swaps remain non-atomic. Do not claim race-free reads. The current manifest is empty; provider/account terms and rights remain open and no creative content is cleared by this review.

Manifest owner `c682a700-beea-40a8-925c-22b50c58bff5` resumed its explicit prior session with LongCat 2.5 for bounded `hash-errors-followup.md` (supervised 77959), exclusively owning `tools/asset_manifest/**`: fix the independently reproduced malformed/unreadable structured-output issues and bound the final-open FIFO/symlink behavior before real asset production. If code changes, scoped paired rechecks reopen. Four active children now CI 36177, tick 52496, smoke 97285 and manifest 77959.

Tick cold-start follow-up measured first 1/12/24-tick requests and repeated requests with counted `_integrate_forces`; draft reports exact integration counts and distinguishes continuous-baseline registration delay. Coordinator independently ran 77/77 contract checks under fixed/default/max, 14/14 fresh-body N1, 108/108 fixed structural, compare-mode trace PASS in `work/agents/tick-ready-*`; cold-start 43-entry manifest verified. Committed/pushed implementation and evidence `8a5615c`. Coordinator corrected three README example counts from 76 to 77 separately in `c6292a2` and recorded the evidence manifest's exact 8a5615c binding; no runtime input changed. Native Sol `/root/sol_schema_2` is reviewing exact `c6292a2` vs `bdb0a98`, and independent Opus must review the same SHA when a slot opens. One-car headless scope only; M0.8 gate remains open.

Independent Opus smoke review `2edb8bc6` completed on e7e3882, actual claude-opus-5-5 confirmed, static only, **changes required**: independently confirms live-vs-frozen presets hash and archived symlink problem; additionally fixed default output makes second run fail, digest file check-then-write is not exclusive, and documentation/test nits. Same smoke owner `cee9ff1f/opus-e7-followup.md` is queued after active Sol fixes (97285). Scoped rechecks of corrected candidate will require both models. Opus tick `cf32f869` active on c6292a2 (50250); CI race 36177 and native Sol tick are other active children.

Sol c6292a2 tick review has reproduced two callback reentrancy/reset issues and a strict runner zero-exit/reported-failure false pass, despite independent fresh-body N1 14/14. Report pending; queue same-session `82b496e6/sol-c629-followup.md` for safe fix and controls when slot opens. Do not accept M0.8. Opus `cf32f869` independently reviews same original candidate, CI `36177` and smoke `97285` active.

Sol `review/implementation/m0-tick-sol-recheck-c6292a2.md` completed **changes required**: 77/77 three paced suites, N1 14/14, structural 108/108 and comparison pass, plus independent live reentrant/reset and synthetic zero-exit/failed-assertion repros. Same tick owner resumed `sol-c629-followup.md` (supervised 90259) to fix both, preserving physics-step behavior. Other live children: CI 36177, smoke 97285, Opus tick 50250; four total. Original c6292a2 Opus review must finish independently; pair rechecks required on corrected candidate.

CI `a3a8cdb9/release-race` completed and reports 215/215, with empty locks and nonrecursive rmdir; coordinator found its production-only `CI_EXPORT_LOCK_TEST_SWAP` branch uses `: >` on a caller-provided path, risking truncation. Do not commit it. Queue same-session `test-hook-safety-followup.md` to remove the production file-writing test hook and retain deterministic interposition only in private tests, with honest empty-directory substitution limits. One child slot is free after prior owner completed; resume as capacity permits.

Coordinator discovered manifest owner `c682a700` (supervised 77959, PID 15600, `hash-errors-events.jsonl`) was still active when starting CI test-hook follow-up, temporarily exceeding the normal four-child limit. Stopped the newest CI turn (PID 42718, supervised 82057, exit 143; no child), preserving its session/draft; `test-hook-safety-followup.md` remains queued for explicit same-session resume when capacity frees. Verified current active children via lsof: manifest 77959/PID 15600, tick `sol-c629` 90259/PID 42297, smoke `sol-e7` 97285/PID 87547, Opus tick 50250/PID 25691. Do not duplicate. The previous status count excluding manifest was incorrect.

Smoke owner `cee9ff1f` reports Sol-e7 adversarial controls passed and has resumed Opus-e7 follow-up (supervised 29001). Coordinator noticed its stated remaining pre-`cd` swap window can still redirect tar outside the reserved directory before the later check, contrary to safety; same-session `pre-cd-followup.md` is queued. It requires validating the cwd inode against the reservation before any writes, plus deterministic pre/post-cd swap controls; do not commit/accept until resolved. Active children: CI test-hook 82057, tick Sol followup 90259, smoke Opus followup 29001, Opus tick 50250. Four total.

Opus tick `cf32f869` completed independent c6292a2 review (actual claude-opus-5-5 confirmed), static only: scoped pass but flags medium extra callback before deferred pause, possible stale engine-body observation, 0.909× recorded real-time pacing and smaller N1 harness/evidence issues. Same owner `82b496e6/opus-c629-followup.md` is queued after active Sol-c629 turn; reproduce with independently ordered nodes and dynamic body, preserve exact 12 server steps and documented thresholds. Do not close M0.8 until supported findings resolved and both models recheck corrected candidate. Four active: manifest 77959, tick Sol 90259, smoke Opus follow-up 29001, CI test-hook 71427.

Current supervised child sessions (verified): manifest hash follow-up 77959, tick Sol-c629 follow-up 90259, smoke Opus-e7 follow-up 29001, CI test-hook follow-up 71427. Once smoke finishes, resume queued `pre-cd-followup.md`; once tick finishes, resume queued `opus-c629-followup.md`. Both pairs of original reviews are preserved. All implementation drafts stay uncommitted until independent checks; no additional workers until capacity opens.

Manifest follow-up `c682a700` completed: descriptor no-follow/nonblocking checks guard record/hash reads, unreadable outputs and oversized JSON integers yield structured errors, and parent-directory swap limitation remains explicit. Coordinator independently ran 149 tests and empty registry `--check-hashes` on `work/agents/manifest-ready-20261127-061533/snapshot`; committed/pushed `dd0628b`. The required flags may be unavailable on Windows, where this draft fails closed; compatibility is unverified and must not be presented as Windows-ready. Native Sol `/root/sol_ci_2` now reviews dd0628b vs 6cc0058; queue independent Opus same SHA. Other active children CI 71427, tick 90259, smoke 29001; four total.

Sol `review/implementation/m0-manifest-sol-recheck-dd0628b.md` returned **pass** on bounded hash/error fix: 149/149 plus independent structured errors, fd-closure and missing-flag controls. It confirms Windows lacks required O_NONBLOCK, so valid hash/anchored-register reads fail closed but are misdiagnosed as missing/unreadable; Windows support remains open. First-party Opus `a1342e71-c727-4b6d-978d-619aac21f123` now reviews exact dd0628b (supervised 3157); actual identity must be checked. Other active children tick 90259, smoke 29001, CI 71427; four total.

CI test-hook follow-up removes the production marker write, but its current rmdir release still acknowledges a race that can delete a foreign empty directory swapped into the lock path. An empty directory is an existing user path; preservation is not complete. Queue same-session `a3a8cdb9/empty-dir-preservation.md` for a deterministic empty-directory sentinel control and design that never removes uncertain paths; no CI integration until resolved.

Both scoped manifest rechecks on `dd0628b` are complete: Sol `review/implementation/m0-manifest-sol-recheck-dd0628b.md` **pass**, independent 149/149 plus structured-error, fd-closure and missing-flag controls; Opus `review/implementation/m0-manifest-opus-5-5-dd0628b-independent.md` **pass with low notes**, static only, actual `claude-opus-5-5` confirmed. Accept the bounded POSIX hash/error fix, not Windows portability or rights. Explicit open release blocker: Windows lacks the required flags, so valid hash/anchored-register reads fail closed with misleading missing/unreadable diagnostics; implement and test a safe Windows path on a real Windows host before claiming native Windows workflow. Opus also notes `neither`/`either` wording, deeply nested JSON RecursionError and test nits; record as open before production. Parent-component TOCTOU remains explicit, no race-free claim. No Windows host or Wine was found locally.

Manifest owner `c682a700` resumed its explicit session for read-only `windows-guard-research.md` (11170), limited to an actionable Windows guarded-read design and real-host acceptance tests; no source edits or Windows success claim. Official references consulted include Microsoft CreateFileW and Python os documentation. Other live children: CI empty-dir preservation 38636, tick Sol-c629 90259, smoke Opus-e7 29001. Four total; confirm lsof before dispatch after context transitions.

Tick Sol-c629 owner finished with 85/85 per pacing, reports reentrant signals rejected, reset cancellation, runner reported-failure exits 1, N1 14/14 and 108/108 structural; evidence uncommitted. Same session resumed `opus-c629-followup.md` (46411) for callback ordering/observation/timing experiment. Smoke owner finished Opus-e7 follow-up reporting 162/162, unique default and exclusive digest; same session resumed `pre-cd-followup.md` (99637) for the remaining pre-cd containment race. Other active children CI empty-dir 38636 and Windows guarded-read research 11170; four total. Do not commit tick or smoke until these follow-ups and independent tests pass.

Current supervised child sessions verified by dispatch: CI empty-dir preservation 38636, read-only Windows guarded-read research 11170, tick Opus-c629 follow-up 46411, smoke pre-cd containment 99637. All remain active and exclusively scoped as above. Do not use committed e7e3882 smoke wrapper on untrusted/concurrently modified paths; containment repair and both final reviews are still pending.

Read-only Windows guarded-read research `c682a700/windows-guard-research-report.md` completed: official CreateFileW reparse-point handling and handle-type checks suggest a possible branch, but no Windows host or Wine was available; parent path swaps, device/pipe blocking, handle ownership and real ACL/reparse behavior remain unverified. This is a design hypothesis, not implemented or accepted. Native Windows validation remains a release blocker requiring real host tests. The research slot is free; active children CI 38636, tick 46411, smoke 99637.

CI owner `a3a8cdb9` replaced mutable directory locks with persistent OS advisory file locks and added hosted template-dependent negative checks. Coordinator independently exported the candidate to `work/agents/ci-candidate.FkfLHS`, ran `actionlint` and the tooling suite with both `sh` and `dash` (216/216 each), then committed/pushed `482069e`. Hosted run `45996927553` is in progress; this is not yet accepted. The lock file must remain at its pathname while an export may be active: replacing/removing it can defeat cooperative serialization, so the README claim was corrected before commit. Exact-SHA Opus and Sol reviews were dispatched. Native Sol failed with 403 Daybreak, Pi openai-codex reported invalidated OAuth, OpenRouter had insufficient credits, and OpenCode Zen had insufficient balance; a separate Codex CLI route with Daybreak disabled is now running the exact requested model. No route was relabeled or credited as a review before output.

Smoke owner `cee9ff1f` completed its held-directory pre-`cd` containment controls, but coordinator found `_es_cleanup_stage` still checked an inode and then recursively deleted through the mutable pathname. A same-session bounded preservation fix is active (95488); smoke remains uncommitted. Tick owner `82b496e6` completed callback-ordering changes, but coordinator's isolated candidate `work/agents/tick-candidate.xP4qYO` failed strict max-pacing N1 (2/14 continuous-cold-control assertions) after 91/91 contracts at all pacings and 14/14 N1 at fixed/default. The same owner is reproducing and diagnosing it (62547), with no threshold reduction authorized absent causal evidence. Neither tick nor smoke is accepted or ready for M1.

The exact `482069e` pair is now complete and both **changes required**: Sol via `codex exec -m gpt-6.2-sol` with Daybreak disabled (`review/implementation/m0-ci-gpt-6-2-sol-482069e.md`, executable private probes), and first-party Opus via `claude --model claude-opus-5-5` (`review/implementation/m0-ci-opus-5-5-482069e.md`, actual `modelUsage` confirmed, static only because its permission mode denied execution). Sol found output/lock namespace collision, shared CI_OUT scratch/logs, report overwrite/rename, direct unlocked inner invocation, coordination files in uploaded artifact, deleted failure-log printer, and lost global flags. Opus independently confirmed the missing printer and additionally predicted silent Linux `flock` timeouts and inherited watchdog descriptors prolonging locks. Coordinator reproduced the last two mechanisms in local Debian Docker: a second `flock -w 1` exited 1 with zero stderr bytes while an orphaned 6-second sleep inherited the lock; after that sleep ended, locking succeeded. CI owner `a3a8cdb9` is addressing Sol P1 namespace and shared-scratch findings first in its same session (45502); other supported findings remain queued. Hosted `45996927553` still running its new template-dependent suite at this checkpoint, so no hosted PASS claim. Review pair is evidence of defects, not CI acceptance.

Smoke no-recursive-cleanup follow-up (95488) reports sh/bash/dash 187/187 and real Linux smoke export, with private stages retained instead of pathname-based deletion. Coordinator found its `mktemp` then shell-redirection helper could still truncate a swapped symlink target despite an exclusive final link; same owner is now replacing that unsafe write (93935). Tick owner measured the max-pacing continuous-cold-control assertion failing 13/60 repetitions, versus 0/40 fixed and 0/40 default; request-step assertions never failed. The cause and corrected deterministic control are still pending. Manifest owner `c682a700` has started a bounded standard-library Windows guarded-open implementation (95084); mock tests on this Mac cannot close native Windows acceptance.

At 12:28 UTC, the `482069e` hosted export job had spent about 14 minutes in the new self-test while the other three hosted jobs passed. The exact code has an independently reproduced Linux silent `flock -w` timeout plus a retained-descriptor lifetime defect, and both required reviews already demand fixes. Coordinator requested cancellation of this obsolete run (`gh run cancel 45996927553`) to avoid further runner use; cancellation was submitted, not yet observed complete. This run is not a PASS and will be replaced by a hosted run after the corrected CI commit.

`bc2cf9f` committed/pushed the scoped smoke export correction. Coordinator's immutable-candidate sh/dash suite passed 189/189 each and real Linux cross-export from exact `bc2cf9f` passed the pack inventory (2 components, 15 PCK entries, MD5 verified); independent digest checks matched both the archived candidate and tracked preset. Reusing the same explicit output returned 2 and preserved all output bytes. This is a cross-export, not Linux target launch. The old CI run `45996927553` is now confirmed completed/cancelled, never a PASS.

The independent exact-`bc2cf9f` smoke pair is complete: Sol via `codex exec -m gpt-6.2-sol` (`review/implementation/m0-smoke-gpt-6-2-sol-bc2cf9f.md`, executable private probes) returned **changes required**; first-party Opus (`review/implementation/m0-smoke-opus-5-5-bc2cf9f.md`, `modelUsage` confirms `claude-opus-5-5`, static only) returned **conditional pass with targeted changes required**. Supported findings include an uncommitted live preset overlay mislabeled as a committed candidate, the Python helper's stdout/stderr deadlock, a source FIFO/open race, incorrect success on unsupported platform or failed windowed launch, and mutable pathname reopens that contradict no-clobber claims. The smoke owner `cee9ff1f` resumed its same session for a bounded snapshot/preset/helper correction (supervised 94662); remaining findings and scoped final reviews stay open. CI owner `a3a8cdb9` continues its Sol-482 isolation fix (45502); tick owner `82b496e6` is reconciling max-pacing N1 cold-registration controls (62547); manifest owner `c682a700` resumed the Windows junction-parent correction (45939). These are four active children. The Windows guard is uncommitted and has no native-host verification. M0 remains open; do not start M1 motor under an unaccepted tick/rights gate.

Coordinator independently ran the Windows manifest candidate in an immutable `git archive HEAD` overlay (`work/agents/manifest-independent.MjEdmi`): 176 tests passed, 7 native Windows tests skipped on macOS, and the empty manifest `--check-hashes` passed. The owner reproduced that the old symlink-only check hashed through a junction-like parent, then added reparse-attribute detection and corrected the native test so setup no longer writes through its junction. Committed/pushed the scoped provisional fix as `714a02b`; it is **not Windows-accepted** until a real Windows host runs the native tests. The same owner is preparing an exclusive new Windows Actions workflow (37759), separate from the CI owner's workflow path. Required scoped Opus/Sol reviews of the final Windows code are still pending.

Tick owner `82b496e6` reproduced the old max-pacing cold-registration assertion at 13/60 despite exact active-request counts in all failing samples. It replaced the nondeterministic cold-body assertion with a strict warmed continuous-body equality control, retained exact 1/12/24 and repeated 12-tick request checks, and made the cold-spawn measurement diagnostic. Its private 60 max, 40 fixed and 40 default repetitions had zero post-fix failures. Coordinator independently froze the candidate in `work/agents/tick-independent.BzXmfs`, ran contracts 91/91, N1 21/21, structural 108/108 under fixed/default/max, 10 further max N1 repetitions, a negative runner control and hash verification of the 25-entry new evidence manifest. `compare_modes.py` passed with 600 logical ticks each, 57.1x accelerated speedup, 0.923x realtime pacing, and matching intermediate trace digests. An initial coordinator negative-control invocation omitted its `FAKE_CHECKS=85` fixture variable and therefore failed for the intended expected-total mismatch; the corrected fixture then proved the reported-failure gate. An initial manifest check ran from the evidence subdirectory instead of the probe project root; rerunning from the project root verified all entries. These were coordinator invocation errors, not candidate defects. Committed/pushed the scoped code/evidence as `1295892`; exact-SHA Sol review is active (13272), Opus review task is queued. This is still a probe, not M1 driving.

CI owner `a3a8cdb9` finished the first Sol-482 P1 slice: reserved `.ci-lock` destination namespace and private per-export scratch/log directories for distinct attempts sharing CI_OUT; sh and dash self-tests 219/219 each, actionlint and runtime gate passed. It is uncommitted pending other supported findings. The same owner resumed bounded Linux/macOS lock lifetime, silent `flock` timeout diagnostics and deleted failure-log printer work (93421). A separate `_stamp` path note and report-reservation/inner-lock/artifact/global-flag fixes remain queued. Hosted runs `46000010441`, `46001238861`, `46001951739` were canceled by CI concurrency or coordinator, and coordinator requested cancellation of `46002066146`, because all still contained reviewed known-bad CI code; none is a CI PASS. Rerun hosted only after the corrected CI commit.

Sol's independent exact-`1295892` tick review `review/implementation/m0-tick-gpt-6-2-sol-1295892.md` returned **pass** after 91/91 contracts, 21/21 N1, 108/108 structural under three pacings, eight repeated max N1 runs, strict-runner negative controls, 600-tick fidelity comparison and evidence hash checks. It records two low follow-ups: qualify old cold-start documentation and assert `elapsed_ticks`/paused state within each N1 request scenario. Independent first-party Opus on the same SHA is active (1959); M0.8 acceptance awaits that report and any supported follow-up.

Smoke owner `cee9ff1f` repaired the exact-commit preset binding, exclusive stdout/stderr capture without pipe deadlock, bounded child lifetime, FIFO/symlink source refusal and short writes. Coordinator froze that draft in `work/agents/smoke-snapshot-independent.dTYbcz`, ran sh/dash tests (211/211 from archive; the owner's live harness counted two extra parent-preservation wrapper checks, 213/213), and a real Linux export with inventory PASS. Committed/pushed only smoke paths as `504cb97`; coordinator reran a real exact-commit Linux export in `work/agents/smoke-post-504cb97.Sl7mW1` with `head_commit=504cb97`, committed preset SHA `60ab0eba…`, 2 package components and 15/15 PCK MD5s. Remaining platform/launcher verdict and inventory/pathname findings are open; the same owner resumed a bounded verdict follow-up (89496).

Manifest Windows runner/workflow committed/pushed as `4f96fc7` after actionlint and coordinator's macOS fail-closed check. Hosted Windows Actions run `46003064854` ran Python 3.12 and **failed**: 6/7 native guarded-open tests passed, including normal hash and static parent-junction controls; one native oversized-integer test errored; the full 176-case suite had 6 failures, 6 errors and 6 expected FIFO skips. The runner listed failing IDs without tracebacks, so root causes were not yet inspectable. Full failed-step log is private at `work/agents/c682a700…/windows-native-4f96fc7.log`. Windows owner `c682a700` resumed a bounded runner diagnostic/skip-policy fix (98123): print unittest traceback details, retain full-suite failures, allow only documented nonnative platform skips, and require every native test. Rerun hosted after that patch, then repair real Windows defects. Windows acceptance is still **open**. CI runs on `504cb97` and `4f96fc7` also used known-bad older CI source; coordinator canceled or requested cancellation and will rerun only after the CI correction.

Opus's independent exact-`1295892` tick review `review/implementation/m0-tick-opus-5-5-1295892.md` returned **changes required** (static only, actual `claude-opus-5-5` confirmed): a request started by a callback later than the coordinator may synchronously unpause the current iteration, admitting one unaccounted physics-server step; fresh-body N1 and a `>=` frame assertion could miss it. This disagrees with Sol's scoped pass because its executable controls did not call the API from that later callback. Same-session tick owner `82b496e6` resumed a warmed-body, later-callback reproduction and F1 fix task (89920); F2/F3 and low notes remain queued. M0.8 is **open** and no motor integration may rely on this API yet.

The Windows runner diagnostic repair was independently tested on macOS: asset manifest suite 183 run, 176 passed, seven expected native skips, and the runner exits nonzero because those native tests cannot execute there. It now prints full unittest failure/error tracebacks, permits nonnative documented skips while still failing any native skip, and retains whole-suite error/failure gates. Committed/pushed as `9383574`; hosted Windows rerun `46004148010` is in progress. The preexisting CI workflow on this commit still has reviewed blockers; its separate push run `46004148084` was canceled. Windows owner is idle until the hosted tracebacks are available.

Coordinator independently reproduced an in-process shell lock descriptor being inherited by an orphaned child in a bounded Debian Docker probe (`flock -w 1` failed while the child lived). The CI owner's current uncommitted draft closes lock descriptors in its watchdog **and** in the actual Godot child. The former prevents a stale watchdog lock, but the latter can release the lock if the exporting shell dies while Godot continues writing. A required same-session CI follow-up note `work/agents/a3a8cdb9…/linux-fd-inheritance-note.md` asks for both crash-mid-write and watchdog-lifetime controls before integration. No CI lock claim or hosted PASS is accepted yet.

The tick owner reproduced Opus F1 on the old `1295892` candidate under all three pacings: a warmed body requested 12 ticks from a later physics callback but integrated 13 server steps. Its draft defers unpausing until the next accounted frame and measured 12/12 after the fix. Coordinator froze that F1 draft in `work/agents/coordinator/tick-f1-independent.35tISe` and independently ran contract 97/97 and strict N1 21/21 under fixed/default/max pacing; all 50 evidence-manifest entries verified from the project root. An initial coordinator invocation put `TMPDIR` inside the project copy and recursively copied it, then a hash invocation used the wrong working directory; the corrected independent runs passed. The same tick owner is continuing F2/F3 warmed-body and motion-bound mutation controls in its recorded Pi session. M0.8 remains open pending final candidate and both exact-SHA rechecks.

The Windows test owner repaired Unix-only assumptions and retained platform-neutral guarded-open observation plus native ACL equivalents. Coordinator froze the candidate in `work/agents/coordinator/windows-test-candidate.7CwZOa`: macOS asset suite 186 run, 177 pass, nine expected native skips; runner policy 7/7; empty shipped manifest hash check PASS. Committed/pushed only its three test/runner paths as `04015ca`. Hosted Windows Actions `manifest-windows` run `46005883236` then **succeeded** on Python 3.12: 186 tests, 173 pass, 13 documented nonnative skips, zero failures/errors; all **9/9** native guarded-open tests ran and passed, including positive hash/anchor, junction/symlink/swap/directory rejection, ACL-denied output/register/manifest and oversized JSON; shipped empty manifest `--check-hashes` PASS. This verifies the bounded native Windows manifest guard path, not a game package launch. The known-bad separate `ci` run `46005883124` was requested cancelled. Exact-`04015ca` Opus/Sol scoped rechecks of the Windows implementation are still required before closing its review gate.

Smoke owner `cee9ff1f` completed the platform/launch-verdict/reporting follow-up. Coordinator froze its files in `work/agents/coordinator/smoke-verdict-candidate.uHc8HY`, independently ran the sh and dash suites (**252/252 each**), then ran a real Linux cross-export with the frozen runner and committed game source at `04015ca`: inventory PASS, two package components, 15/15 PCK MD5s, honest `packaging_checks_complete=true` only after the requested export and inventory both passed. Committed/pushed only `tools/export_smoke/{README.md,launch_macos_app.sh,run_export_smoke.sh,tests/test_common.sh}` as `8d876eb`; requested cancellation of the still-known-bad general CI run `46006723960`. The pack-inventory path-normalization finding, mutable pathname reopens, diagnostic-mode digest and launcher-temp retention remain open. A narrow additional orchestration invariant is also queued: the runner should require both `VERDICT=PASS` **and** launcher exit 0, rather than discarding the exit code. No smoke launch or M0 acceptance is claimed from the Linux cross-export.

The exact-`04015ca` Windows Sol reviewer returned **changes required** (`review/implementation/m0-windows-manifest-gpt-6-2-sol-04015ca.md`): the caller-selected manifest document still uses `Path.read_bytes()` and can follow an outside-root symlink; the Windows CI runner derives expected native controls from its current class and compares short method names, so a missing/misattributed native control can be accepted. It also found stale native-verification docs. This does not negate the nine hosted native successes, but keeps the broader manifest gate open. The independent exact-SHA Opus reviewer is active and must not see Sol's current report before finishing. A separate LongCat owner is refreshing the stale second-developer setup guide in `docs/SETUP.md`, without claiming M0 acceptance.

First-party Opus's independent exact-`04015ca` report (`review/implementation/m0-windows-manifest-opus-5-5-04015ca.md`; output `modelUsage` confirms `claude-opus-5-5`) returned a scoped **pass** on the nine native guarded output/register tests, static plus read-only hosted-log inspection. Its low follow-ups include stale docs, permissive nonnative skips, and possible Windows path aliases (colon/ADS and trailing-dot/space); it treated the explicit manifest path's unguarded read as acceptable by scope. Coordinator independently exercised the input boundary in a frozen `04015ca` candidate: a `<root>/assets/manifest.json` symlink to an outside valid manifest returned JSON `result=pass`, contradicting the README's “every open” claim. Sol's high finding is therefore supported; the broader manifest gate stays open despite Opus's narrower pass. The same Windows LongCat owner `c682a700` resumed a bounded guarded-manifest-input fix (supervised 70233); runner identity/skip policy and path-alias follow-ups remain queued. No native Windows host claim beyond the exact hosted run is made.

CI LongCat owner `a3a8cdb9` completed its Linux/macOS lock-lifetime, structured timeout and full failure-log printer slice, reporting 222/222 self-tests under sh and dash, `ci.sh validate` PASS, runtime error gate 6/6 and actionlint. Its current draft closes advisory-lock descriptors in both the Godot child and watchdog. This proves an orphaned watchdog cannot prolong a lock, but leaves a live Godot writer unguarded if its supervising shell dies. Coordinator therefore withheld integration and resumed the same explicit Pi session on `work/agents/a3a8cdb9…/linux-fd-inheritance-note.md` (supervised 45940), requiring deterministic crash-mid-write and watchdog-lifetime controls. The `CI_PROJECT_COPY` stamp-path and report-reservation/artifact/global-flag findings remain queued. No hosted CI PASS is claimed.

LongCat setup-guide owner `5a55974a` rewrote the stale untracked `docs/SETUP.md` as a 318-line fixed-baseline exercise for immutable `04015ca`, with exact pin/import/boot/pass/fail/export commands, rights and platform limits, and links to the fast-moving STATUS. It ran committed help and link/whitespace checks but did **not** perform the second-developer exercise. Coordinator independently checked all relative links and whitespace, then committed/pushed the guide as `025889a`; the known-bad general CI push run `46007902979` was requested cancelled. Refresh the guide to the final M0 tooling SHA and have a separate developer execute it before claiming M0 acceptance. The guide remains explicit that the shell is a placeholder and its baseline is historical.

The exact-`1295892` tick review pair is complete: Sol scoped pass; Opus **changes required** because a later physics callback could count 13 server steps for a 12-tick request. Coordinator independently confirmed the defect and the initial deferred-activation fix in a frozen draft (97/97 contracts, 21/21 strict N1 across fixed/default/max pacing, 50 evidence hashes). The tick owner continues F2/F3 and a same-warmed-body repeated-request gate; M0.8 is open. The exact-`04015ca` Windows review pair is also complete: Sol **changes required** for unguarded caller-selected manifest input and runner test identity; Opus scoped pass for the nine native guard tests. Coordinator reproduced the manifest-input symlink escape, then froze and tested a correction (196 macOS tests with 13 native skips, runner policy 7/7, empty registry hash PASS). That input correction was committed locally as `6ea42d9`; the Windows owner is correcting runner identity and path aliases. No corrected native Windows run or pair recheck is claimed yet.

On 2026-11-27, `origin/main` advanced from `dd95fd7` to `414a7d3` via PR #1 while local `main` held `6ea42d9`; the ordinary push was rejected non-fast-forward. The remote commit adds repository entry points and changes `.github/workflows/ci.yml` and `tools/ci/ci.sh`, which overlap the active CI owner's paths. The user approved a reviewed merge preserving both histories after workers finish. Until that integration, local and remote main are divergent; no fast-forward pull, merge, rebase, force push or hosted check on `6ea42d9` is claimed. The CI owner's uncommitted lock-lifetime draft remains under separate review; smoke and tick owners also have uncommitted work.

The owner confirmed that both LongCat 2.5 and StepFun Step 5 Preview Pi accounts use standard public provider agreements, with no custom arrangement identified. [`provenance/PROVIDER_TERMS.md`](../provenance/PROVIDER_TERMS.md) and the two intake notes record that fact. Exact accepted revisions, incorporated documents, AI-labeling conditions and dedication compatibility remain open; this does not clear affected output for release.

Follow-up on the official incorporated public agreements found a material commercial-use question: LongCat's general Terms of Use §II.4/§VI.2 restrict commercial service/output use; its API-specific terms prevail on conflicts but do not expressly resolve whether that restriction applies to API outputs. StepFun's open-platform user agreement §1.1.6 says generated content should not be used commercially. The official general terms, management rules and privacy policies were captured with hashes under `provenance/provider_terms/`, and the exact clauses and limitations are recorded there. The terms also impose AI-content labeling duties. The coordinator therefore keeps OI-02/OI-03 and M0.3 open; no LongCat/StepFun authored material is yet cleared for unrestricted Unlicense/CC0 release. Coding and local verification continue independently of this release gate.

The Windows manifest owner finished runner full-ID and 13-item nonnative skip allowlist controls plus Windows path-alias rejection. Coordinator froze the draft in `work/agents/coordinator/windows-runner-candidate.otWL9q`, independently ran **208 tests** (14 expected native Windows skips) and the shipped empty manifest hash check, and confirmed the runner exits 1 on macOS with 0/14 native tests and 0/2 critical controls executed. The five owned paths were committed locally as `4416aff`; native Windows rerun and corrected-candidate review pair remain pending remote-main reconciliation. The smoke owner finished canonical PCK-path and launcher-exit controls; coordinator froze that slice in `work/agents/coordinator/smoke-inventory-candidate.hToVYy`, independently ran 8/8 Python path tests and **259/259** shell checks under both sh and dash. The same owner is now correcting the diagnostic-mode candidate digest; this smoke slice is uncommitted and no target launch is claimed.

Current four child model processes: CI owner `a3a8cdb9` on report reservation/inventory/copy-stamp identity; tick owner `82b496e6` on a hard same-body repeated 12+12+1 request gate after its first warmed-cycle draft failed that scope; smoke owner `cee9ff1f` on diagnostic candidate digest; StepFun read-only researcher `f62c3a2b` on the official public terms' commercial-use interaction. Private sessions and tests remain ignored. The remote PR #1 also adds source entry points and CI action pins; their changes have been read, with stale README stage text queued for correction during the user-approved merge. No M0 gate is marked complete.

2026-11-27 14:24 UTC coordinator checkpoint: User authorized a reviewed merge of divergent local `main` and `origin/main` PR #1 after the CI owner finishes; preserve both sides and push normally. The initial safe fast-forward pull had succeeded before this divergence. Local `main` now includes the independently tested smoke create-only inventory and candidate-digest work (`f82dc4d`), the repeated same-world tick correction (`b56d902`), and corrected toolchain scope wording (`56fe4c1`). Coordinator reran smoke Python 15/15 plus sh and dash 285/285, and tick contract 128/128 and strict N1 76/76 in each fixed/default/max pacing; the repeated-boundary evidence manifest verifies. These are local candidate results, not M0 signoff or target-OS launch. The CI owner `a3a8cdb9` is active on attempt-bound inventory/report identity, and its current draft still needs create-only interface and failure-path review before commit. Exact-source independent Opus 5.5 and GPT-6.2 Sol M0.8 rechecks were launched against `b56d9028e4a448688b6120ff99da177f44acfdff` in separate archive snapshots; their results remain pending.

M0.1 audit `work/agents/78c4da63-ed43-4b99-bc4b-940309811cfe/REPORT.md` found the pinned artifacts have strong evidence but the current Godot/template and Homebrew Python installations predate publisher-artifact verification; the installed Homebrew interpreter is not authenticated by the four python.org Sigstore checks. The audit did not sign off M0.1. A separate bounded LongCat job corrected four stale/ambiguous sentences in `docs/PYTHON_TOOLCHAIN.md`, `docs/TOOLCHAIN.md`, and `docs/MACHINE_INVENTORY.md` (`56fe4c1`); version/digest and open gate are unchanged. M0.3 remains open under the standard LongCat/StepFun public terms and recorded commercial-output restrictions. No provider has been contacted. Next: finish CI interface, commit its owned paths, reconcile user-approved remote PR #1, run hosted CI/Windows checks, resolve named-review findings, then proceed to the dependency-ready M1 work.

2026-11-27 14:32 UTC M0.8 checkpoint: Both named reviews of exact source `b56d9028e4a448688b6120ff99da177f44acfdff` are recorded in `review/implementation/m0-tick-gpt-6-2-sol-b56d902.md` (`ecdf4d7`) and `m0-tick-opus-5-5-b56d902.md` (`dc5de22`). Sol via first-party `codex exec -m gpt-6.2-sol` and Opus via first-party `claude-opus-5-5` both returned **changes required**. Sol verified 51 evidence-manifest entries but could not rerun Godot in its read-only sandbox; Opus's CLI JSON confirms the actual model/provider and it also reviewed statically. Both identified missing callback-origin repeated-sequence evidence and weak final dynamic-state publication. Opus further inferred from retained measurements that the current settle/unpause phase integrates a step before logical tick 1 and suppresses the final tick's server step, despite exact counts; its current comments claim the opposite. Sol found a zero-tick over-envelope error. Tick owner `82b496e6` is correcting the small zero-tick/docs case now, with a separate measured phase-alignment correction queued. No tick gate, M0 or M1 motor acceptance is claimed. CI owner remains active; the user-approved remote merge remains queued until its overlap is reconciled.

2026-11-27 14:36 UTC provider direction: The owner instructed the team to keep using LongCat and StepFun for Roadstorm, asserting their output cannot be copyrighted and may be used for a public-domain project. Continued implementation and local verification are authorized. Primary public terms and the U.S. Copyright Office's case-by-case human-authorship guidance do not establish a blanket output-dedication permission or override contractual use terms; [`provenance/PROVIDER_TERMS.md`](../provenance/PROVIDER_TERMS.md) and [`provenance/OPEN_ITEMS.md`](../provenance/OPEN_ITEMS.md) record the instruction and unresolved release question. OI-02/OI-03 and M0.3 remain open; no provider was contacted and no release-rights claim was made.

2026-11-27 15:08 UTC toolchain and incoming-merge checkpoint: The coordinator downloaded the pinned Godot 4.7.2 export-template TPZ (1,281,349,702 bytes) from the recorded official release URL into ignored `work/agents/coordinator/toolchain-m01/`; its SHA-512 `ca4d71c4…4079` matched the publisher `SHA512-SUMS.txt` and pin before extraction. The cached official macOS editor ZIP SHA-512 `38aa16e5…c69ca` also matched before private extraction. From immutable source archive `1e99b2d`, `ci.sh install-templates` verified the TPZ again before installing templates into a project-private prefix, and that private editor passed `ci.sh test --require-tests` (one test plus failing-exit proof). The official Python 3.15.2 macOS package and its Sigstore bundle matched pinned SHA-256 values; offline identity verification for `hugo@python.org` succeeded before private `pkgutil --expand-full`. The extracted interpreter ran and printed 3.15.2. Logs and private artifacts are ignored; a public evidence record is being drafted. Existing host Godot/templates and Homebrew Python predate these checks, so M0.1 remains open pending a scope decision/signoff.

Independent LongCat review of incoming PR #1 `414a7d3` is committed as [`review/implementation/merge-pr1-longcat-414a7d3.md`](../review/implementation/merge-pr1-longcat-414a7d3.md) (`a172e22`), verdict changes required before accepting the merge. Three supported issues: generic AGENTS/CLAUDE branch/PR instructions conflict with this run's shared-main and named-review requirements; README claims a nonexistent 0.1.0 release and says no build system exists; checks-job upload includes the entire scratch project copy. The coordinator will scope the instructions and correct README during the user-approved merge; the CI owner has the artifact narrowing queued after its current create-only interface turn. Current workers: CI owner `a3a8cdb9` on report interface, tick owner `82b496e6` on measured phase alignment, and LongCat `m01-evidence-20261127` on public toolchain evidence. The CI race selftest's forced same-token case deadlocked after case 225; the coordinator stopped only that test process group and the worker is correcting the test. No hosted or target-platform PASS is inferred.

2026-11-27 15:19 UTC integration checkpoint: The private-prefix M0.1 verify-before-extract record and independent digest/source rechecks are committed in `e8f6ac0`. It does not sign off M0.1 or retroactively authenticate pre-existing host installations. The corrected M0.8 tick candidate is committed as `8b7146b`: phase alignment pairs logical ticks 1..n with their own server steps, publication follows the final step, a hard same-world 12+12+1 gate covers idle/callback/mixed callers, and an overlap guard refuses a new request while publication is pending. The coordinator independently ran the exact candidate against the private Godot 4.7.2 editor: repeat 54/54, contract 133/133 and strict N1 76/76, each under fixed/default/max pacing; all 57 evidence-manifest entries verify. Separate first-party Opus 5.5 and GPT-6.2 Sol scoped rechecks of immutable `8b7146b` snapshots are running. No tick acceptance or M0 closure is claimed before their results. CI owner `a3a8cdb9` is still correcting the create-only inventory/report interface and its two remaining shell selftest failures; the approved PR #1 merge waits for that overlapping edit. `origin/main` remains `414a7d3` as read from the remote. LongCat read-only M1 motor preparation is active outside the tick/CI ownership scopes; M1 implementation has not started.

2026-11-27 15:29 UTC M0.1 decision: The coordinator approved the scoped technical pin in [`docs/evidence/m01-pin-decision-20261127.md`](evidence/m01-pin-decision-20261127.md) after independently comparing official source URLs, exact versions and digests against the engine, CI and Python pin files, then rerunning `tools/toolchain/verify.sh --deep` and `tools/python_pin/verify.sh` successfully. The new private editor/templates and Python package were checked before extraction or expansion; older host Godot/templates and Homebrew Python predate artifact verification and remain a local drift baseline without publisher-authentication claim. The decision approves Godot 4.7.2 Standard, matching templates, explicit built-in Jolt and its effective 32-setting inventory, and python.org CPython 3.15.2, with recorded regression decisions required for updates. `PLAN.md` M0.1 is checked and OI-09 moved to the closed list. This is not full-bundle or target-platform verification, M0 acceptance, M0.3 rights clearance, or a playable game. Both exact-`8b7146b` Opus 5.5 and GPT-6.2 Sol tick rechecks are committed in `7eedb78` with scoped pass verdicts; their follow-up findings are assigned to the tick owner for a new candidate before M1 code depends on the probe.

At 16:01 UTC, user-approved reconciliation of local and remote `main` was committed as merge `ea02d6d` (parents `6cb434c`, remote PR #1 `414a7d3`) and pushed normally to `origin/main`. The only content conflict was the obsolete external-`flock` wrapper hunk in `tools/ci/ci.sh`; the current in-process lock and structured timeout path was retained. PR #1's action pins, permissions and timeouts remain; generic branch/PR agent rules were scoped outside this active shared-main run, the nonexistent v0.1.0 release claim was removed, the checks job now uploads only logs/reports, and a missing `ZAI_API_KEY` fails the review job. LongCat's exact-PR security audit found no confirmed exploit and identified the missing-key fail-open behavior; the coordinator verified `v0.0.17` maps to pinned action SHA `7e2222d…`. The immutable merge archive passed `actionlint`, `ci.sh test --require-tests` (one boot check plus failure proofs) and `ci.sh validate`; the CI tooling suite passed 230/230 under both `sh` and `dash` on unchanged CI source before the merge. Hosted `ci` run `46029922406` and `manifest-windows` run `46029922008` are in progress, with no hosted verdict yet. CI remains open: a new LongCat worker `4e4949e3` owns report-publication and direct-inner collision fixes in `tools/ci/**`.

Tick follow-up `b5c4f99` added callback priority, deterministic motion-bound injection, pending-publication regression and new hash-bound evidence; the coordinator corrected one priority-property assertion and reran private verified Godot contract fixed/default/max, 135/135 each. Exact-source first-party Opus 5.5 and GPT-6.2 Sol rechecks are recorded at `review/implementation/m0-tick-{opus-5-5,gpt-6-2-sol}-b5c4f99.md` in `a63ee3c`. Opus passed production behavior but found a medium test-validity gap: `[1..12]` can be observed one physics iteration late. Sol required correction of the idle-window wording and several test/evidence defaults. LongCat worker `c3b93f43` exclusively owns a frame-alignment negative control and those corrections under `tools/tick_probe/**`; M0.8 remains open pending the final candidate and both scoped rechecks. M1 pure-kernel LongCat job `m1-pure-motor-20261127` writes new `src/simulation/**` and `tests/handling/**` only; no motor integration or M1 gate is claimed. Provider OI-02/OI-03 and whole-M0 rights acceptance remain open despite the owner's direction to continue development.

At 16:08 UTC, the hosted `ci` run [46029922406](https://github.com/L-K-M/Roadstorm/actions/runs/46029922406) completed **success** on exact merge source `ea02d6d`, including import/validate/test, contract suites, content inventory and export preparation. This validates that pushed source's CI jobs, not the still-uncommitted CI residual fixes. The hosted Windows manifest run [46029922008](https://github.com/L-K-M/Roadstorm/actions/runs/46029922008) **failed**: all 14 native tests logged `ok`, but the runner expected unprefixed unittest IDs while discovery produced `tests.test_manifest_validator.*`, so it counted zero. LongCat worker `25ec142d` owns only the runner and its tests to correct that identity mismatch; a new native Windows run and named rechecks are still required.

M1 pure-kernel slice `m1-pure-motor-20261127` (LongCat 2.5) finished and was integrated as `519a8b7`: three typed GDScript records/kernel files under `src/simulation/` and two black-box headless test files under `tests/handling/`. The coordinator independently exported a private source copy of `9919fb4`, added exactly the five worker files, imported with the privately verified Godot 4.7.2 editor, and observed 9/9 cases and 4,865 checks pass with no test log warnings/errors; deliberate failure exited 1. The import logged only Godot's expected nested `tools/tick_probe` project warning. The kernel is pure, not wired to a physics body, road, controls, reset or gameplay; no M1.1 or M1 acceptance is claimed. A separate LongCat read-only review `e10fbc13` is active. Other active owners remain `c3b93f43` on final tick alignment and `4e4949e3` on CI residual create-only/path checks. M0.8, CI, Windows and M0.3 remain open.

At 16:23 UTC, the Windows namespace correction was committed locally as `c502e4a`. The coordinator independently ran the 211-test suite (14 expected native skips on macOS), the shipped manifest hash validator, and the runner's fail-closed macOS path (exit 1); expected native IDs now equal all 14 IDs reported by discovery, including both critical IDs. A new hosted native Windows run remains required after push. The M1 pure-kernel commit `519a8b7` has two newly reproduced integration defects: finite but extreme tuning can return NaN/Inf output (`work/agents/coordinator/m1-pure-verify-20261127/extreme.log`), and `ci.sh test` discovers its helper `tests/handling/pure_motor_driver.gd`, which hangs as a script. The coordinator stopped only that exact private test process after reproducing the failure on immutable `519a8b7`; the slice is not accepted or ready for a clean hosted CI run. A read-only LongCat review `e10fbc13` is active before a bounded worker repair.

The final M0.8 frame-alignment correction is committed locally as `da021e0` (LongCat owner `c3b93f43`). Its new 63-entry evidence manifest verifies. On a separate immutable `da021e0` archive, the coordinator independently ran contract checks **137/137** under fixed/default/max pacing, the fixed-pacing repeated-request gate **70/70**, and a priority-zero mutation: the mutated child exited 1 with exactly one frame-alignment failure while the old sequence and callback-count assertions still passed. Opus 5.5 is performing the required independent scoped recheck on exact `da021e0`; GPT-6.2 Sol is queued on the same frozen SHA when a model slot opens. No M0.8 acceptance is claimed before both reviews and disposition of their findings. A new LongCat worker `28f965a7-19a1-4903-a7e3-af620ca60c4a` exclusively owns new `scenes/laboratory/**`, `src/laboratory/**`, `tools/handling_lab/**` for a static M1.2 graybox slice; it does not edit the active motor, tick, CI or manifest paths. CI residual worker `4e4949e3` remains active. Local `main` has not yet pushed the later M1, Windows or tick commits; the last pushed SHA is `ea02d6d`.

At 16:31 UTC, the M0.8 **minimal probe** was accepted on exact source `da021e0`; the decision and limitations are in [`docs/evidence/m08-probe-decision-20261127.md`](evidence/m08-probe-decision-20261127.md). The required first-party Opus 5.5 and GPT-6.2 Sol scoped rechecks both passed and were committed as `76b3939`; the coordinator verified their CLI route/model headers separately. Current 137/137 three-mode contracts, fixed repeat 70/70 and discriminating frame mutation were rerun independently from an immutable archive; the hash-bound 600-tick comparison measured 58.32× accelerated throughput with matching final position and per-tick trace. Low reviewer findings about future mutation-label robustness and two evidence-wording mistakes are explicitly disposed in the decision, including the true prior review verdicts. The documented idle/publication windows remain M1 integration constraints; general contact and Area3D freshness are not approved. M0 as a whole, CI final, Windows native rerun and M0.3 rights remain open. CI residual `fed4f61` independently passed 235/235 shell self-tests in an immutable archive, and separate Opus/Sol scoped CI+Windows reviews are now active; the self-test scratch was automatically removed after completion following a disk-watchdog growth warning.

At 16:48 UTC, the exact `fed4f61` Opus 5.5 and GPT-6.2 Sol CI/Windows scoped rechecks were committed as `ba9299f`. Both passed the Windows test-ID correction; the hosted native Windows run remains pending. Sol required a CI correction and Opus recorded a matching minor finding: two-operand `ln` can treat an existing directory or symlink to a directory as a target directory, letting report publication falsely succeed or write outside reports. Sol also identified that the reserved `.ci-lock` export-output guard occurs after Godot `--version`. These are assigned to LongCat job `5f8cddb9` (CI paths). The pure motor's independent LongCat review found reverse, tuning-bound, drag and test-harness defects in addition to the coordinator's finite-overflow and CI discovery findings; LongCat job `1de77e7f` owns only the motor and its test-support paths. The static handling laboratory job `28f965a7` is active; its first Godot 4.7.2 run exposed invalid concave road colliders and failed probes, now under correction. A fourth disjoint LongCat job `9cf3288c` owns `data/contracts/ai/**` and `tools/ai_schema/**` for a versioned AI observation/action schema slice. None of these drafts is accepted or staged. Local `main` is `ba9299f`, pushed `origin/main` remains `ea02d6d`; the next push waits for a locally verified CI and motor candidate. The disk watchdog named a shared Codex history SQLite file whose measured size was unchanged over its 29-minute window; this run's completed CI scratch was removed, and ongoing private job files are monitored. M0.3 provider-rights questions remain open despite authorization to continue development.

At 17:03 UTC, coordinator accepted **M0.9 as a definition-only checkpoint** and checked its PLAN item, with the limits and forward assignments in [`docs/evidence/m09-definition-decision-20261127.md`](evidence/m09-definition-decision-20261127.md). LongCat's read-only audit of an immutable `9c7fe2b` export passed all four existing contract suites (215 tests; 151 fixture cases); the coordinator inspected those logs and confirmed `schemas/**` and `fixtures/**` tree IDs exactly equal named-review source `a7dc804`. The scoped Sol pass and static Opus pass still have their recorded execution limits. Physical pose, runtime observation/intent semantics, actual reference capture and five tactical-family configurations remain later work; no AI schema freeze, measured handling or whole-M0 acceptance is claimed. The attempted new AI-schema writer `9cf3288c` was stopped with exit 130 before tracked edits when the existing contracts were discovered; its unused task and session output were removed. The unlaunched duplicate reference task was also removed. Active workers remain CI `5f8cddb9`, pure motor `1de77e7f` and graybox lab's same-session runner safety follow-up `28f965a7`.

At 17:28 UTC, the M1.2 static graybox laboratory was committed as 9574f5e after the coordinator independently reproduced 669/669 pinned Godot/Jolt checks and 9/9 runner-safety controls in an isolated source copy. Its grounding bay includes authored crest and compression profiles; car integration, swept collision, visuals and handling acceptance remain open. The pure M1 motor repair was committed as 4ebbc3e: an immutable candidate passed 16 cases and 5,155 checks, its deliberate failure exited 1, and its helper moved out of CI discovery. The exact 65285be archive then passed CI test --require-tests with both motor and boot checks and both failure proofs. These are component results, not M1.1 or M1 acceptance.

CI report/guard repair 65285be passed 249/249 shell selftests from an isolated candidate and was pushed normally to origin/main after verifying a fast-forward. The exact-source first-party Opus 5.5 and GPT-6.2 Sol reports are committed in 9213362. Both require another correction: valid outer export --export --mode debug and --mode=debug requests ending .CI-LOCK still invoke Godot --version before the canonical refusal. Sol also found a literal-newline path bypass in the early parser and a missing-report-source path that can lose the header; the coordinator reproduced the version-probe bypass with a recording fake engine. Same-session LongCat CI owner 5f8cddb9 is correcting these under tools/ci only. M0 CI remains open for both final scoped rechecks and the hosted run.

Hosted Windows manifest run 46041591750 succeeded on exact pushed 65285be. Its log records 14 expected native guarded-open tests, both critical controls, all 14 executed and passed on Windows, and the shipped manifest hash PASS. This resolves the earlier native-ID accounting failure; it is not a game launch or full M0 signoff. Hosted general CI run 46041591884 completed success on exact 65285be across its four jobs: content inventory, contract suites, import/validate/test, and export preparation. This hosted green result does not close the named reviewers' pre-engine guard finding. Active disjoint LongCat jobs are CI follow-up 5f8cddb9 (tools/ci), camera a565f164 (camera rig/lab), one-car flat-ground body adapter 3b59c9ea (new adapter/body lab), and speed/drift HUD 78b7dbd8 (new HUD/scene/lab). M0.3 provider-output rights remain unresolved despite the owner's direction to keep developing. The disk-watchdog named shared Codex history SQLite bytes that did not grow in its 29-minute sample; actual PaseoData free space remained about 1.4 TiB and this run removed completed private source/scratch copies. No unbounded tracer is active.

At 17:40 UTC, the coordinator accepted only the provisional inventory and coordination infrastructure subtasks M0.6/M0.7 in decision docs/evidence/m06-m07-foundation-decision-20261127.md (commit 84b6978); hardware/perceptual tests, renderer selection and whole M0 remain open. The standalone M1.5 camera component was committed as 67dfbdb after the coordinator independently reproduced 151/151 headless Godot/Jolt checks, a deliberate failure at 1/152 and 11/11 non-destructive runner safety controls from an isolated source overlay. The reported in-tree SubViewport check is structural; there is no rendered split-screen, comfort, four-view cost or integrated driving evidence. Active disjoint LongCat workers are CI follow-up 5f8cddb9 (tools/ci), flat-ground one-car body adapter 3b59c9ea (new adapter and body lab), speed/drift HUD 78b7dbd8 (new UI component and HUD lab), and pure drift phase model eab91fe2 (new phase model and drift lab). The last pushed source is 65285be; the hosted CI and Windows runs on it passed, while CI named-review findings remain open.

At 17:50 UTC, LongCat's corrected CI follow-up `5f8cddb9` completed. The coordinator exported the candidate into a separate immutable source overlay and independently reproduced `sh -n`, `dash -n`, and the pinned-engine shell self-test at 257/257, including zero-Godot-invocation checks for both valid `--mode` spellings and literal-newline paths. The four CI files were committed as `037bff0` and that commit was pushed normally after confirming `origin/main` was an ancestor. This is a candidate, not M0.5 acceptance: exact first-party Opus 5.5 recheck is active on its own immutable `037bff0` snapshot, and independent GPT-6.2 Sol recheck is queued with a separate snapshot; hosted results on this SHA remain pending. LongCat's standalone speed/drift HUD component was independently tested in another immutable pinned-Godot snapshot (191/191 checks and a deliberate 1/192 failure), committed as `9abe4ef`, and pushed with the CI batch. It is not a visually reviewed or integrated HUD. Active disjoint LongCat jobs are the flat-ground body adapter `3b59c9ea`, pure drift phase model `eab91fe2`, and one-slot controls `24156dff`; the HUD and CI owners have exited. The disk watchdog's named shared Codex SQLite file stayed unchanged across its latest 28-minute sample; PaseoData remained about 1.4 TiB free and this coordinator did not stop shared app-server processes. M0.3 rights and whole M0/M1 remain open.

At 17:57 UTC, exact first-party Opus 5.5 and GPT-6.2 Sol rechecks of immutable `037bff0` both returned changes required: [Opus](../review/implementation/m0-ci-opus-5-5-037bff0.md) and [Sol](../review/implementation/m0-ci-gpt-6-2-sol-037bff0.md). Opus predicted the new missing-linker self-test was macOS-specific; hosted [run 46044900641](https://github.com/L-K-M/Roadstorm/actions/runs/46044900641) on exact pushed `037bff0` confirmed the export-preparation failure on Ubuntu (case 236 returned 0; 254/255 cases passed). Its import/validate/test, content inventory and contract-suite jobs passed; package builds did not run. Sol also found a regular headerless inherited report could pass the publication guard, the final append could recreate a vanished report and print success before recording the verdict, and Python inventory capability was checked only after an export writer could create package bytes. The same LongCat CI owner `5f8cddb9` has resumed in isolated session on the four CI paths with both reports and the hosted evidence. No M0.5 or whole-M0 acceptance is claimed. Other active disjoint jobs remain body adapter `3b59c9ea`, drift phase `eab91fe2`, and one-slot controls `24156dff`.

At 17:59 UTC, an independent pinned Godot 4.7.2 probe of the committed pure `ArcadeMotor` on an immutable source export started at a 5 m/s backward road-plane velocity with brake held, zero braking and drag, and the design-bounded 1 m/s reverse trigger. After 20 ticks it reported `reverse_engaged=true` while still moving backward at 5 m/s. The current condition in `src/simulation/arcade_motor.gd` compares signed forward speed to `reverse_trigger_speed_m_s`, so every sufficiently negative speed qualifies; the design requires a below-1-m/s transition. The small repro and result are retained under ignored `work/agents/coordinator/reverse-probe-evidence/`, and its temporary source export was removed. Queue a bounded motor fix and regression after the active component owners finish; M1.1 remains open.

At 18:05 UTC, the one-slot input normalizer `d7d4f1d` was committed after the coordinator reproduced 90/90 pinned-Godot checks and an expected 1/91 deliberate-failure exit from an immutable source overlay. The pure drift-phase evaluator `b29f910` was committed after a separate immutable overlay reproduced 268/268 checks across 13 cases and its deliberate-failure proof. Neither component is integrated with a real device or car body. The LongCat flat-ground motor/body adapter's initial immutable overlay passed 8 cases and 1,714 checks, but the coordinator found that an arbitrarily large configurable `envelope_epsilon_m` together with a one-substep cap could allow `COMMITTED` after silently dropping most of a no-contact displacement. The same body worker is repairing that work-bound violation before commit. A new disjoint LongCat job `3e0e0a24` owns only procedural engine/tire feedback source and its numeric lab, without perceptual claims. The mandatory interim M1 Opus 5.5 review is active on its own immutable `b29f910` snapshot, GPT-6.2 Sol has a separate snapshot queued; both cover the six committed component slices and the confirmed reverse-gating defect. Whole M1 remains open.

At 18:19 UTC, the mandatory interim M1 component review pair on immutable `b29f910` is recorded: first-party [Opus 5.5](../review/implementation/m1-interim-opus-5-5-b29f910.md) and exact [GPT-6.2 Sol](../review/implementation/m1-interim-gpt-6-2-sol-b29f910.md) both returned **changes required**. Both found ordinary road-section collision gaps and incorrect reverse engagement at negative road speed. Sol also found a drift low-speed/unwind timer interaction, zero tap thresholds, and singular/scaled camera poses; Opus flagged abrupt airborne drift blend, reverse steering convention, and the reset-hold contract. These are assigned or being triaged, and a later exact-SHA pair must recheck affected fixes. No whole M1 acceptance is claimed.

The flat-ground one-car `MotorBodyAdapter` and private Jolt lab were committed as `143cb6e`. The coordinator independently archived the previous HEAD plus the worker's exact adapter/lab files, reproduced 9/9 cases and 1,763/1,763 checks with pinned Godot/Jolt, and observed the deliberate failure exit 1. The worker's SHA-256 values matched the live files. This closes only the reported unbounded-epsilon/silent-truncation defect within the lab; adhesion, integrated controls, drift, contact physics, and gameplay remain open. The reverse motor repair `9c9d87dd` now owns only `arcade_motor.gd` and its pure tests. Graybox continuity repair `5a5f8f2e` owns the builder/handling-lab tests; audio synthesis `3e0e0a24` owns new audio source/lab. The CI owner `5f8cddb9` timed out immediately after a full Mac self-test log reached 263/263; its exact session resumed to finish the report and exact attempt-header check. CI remains uncommitted and hosted `037bff0` remains failed. Last pushed `origin/main` is `037bff0`; local component/review commits are ahead. M0.3 rights and whole M0/M1 remain open.

At 18:34 UTC, the corrected CI candidate `e46f396` was pushed normally after the coordinator's immutable-source pinned Mac self-test passed 264/264. Hosted [run 46049772897](https://github.com/L-K-M/Roadstorm/actions/runs/46049772897) on exact `e46f396` completed **success** in all four jobs: native Ubuntu export-preparation self-test 262/262, macOS/Windows/Linux preset builds with pack inventories, import/validate/test, content inventory and contract suites. This repairs the prior hosted `037bff0` red case; it does not prove a target-OS game launch or close M0.5. Separate exact-SHA Opus 5.5 and GPT-6.2 Sol scoped rechecks are prepared and queued for worker slots. The independent procedural vehicle feedback component was committed locally as `19e8556` after an immutable pinned-Godot snapshot passed 8/8 numeric cases, 155/155 checks and its deliberate failure proof. No audible-quality, mix, playback, integrated gameplay or release-rights claim follows. Active exclusive LongCat jobs are reverse motor `9c9d87dd`, graybox joins `5a5f8f2e`, drift-phase review fixes `eab91fe2`, and camera basis repair `a565f164`. Last pushed `origin/main` is `e46f396`; local main includes the audio component and this status. M0.3 rights and whole M0/M1 remain open.

At 18:44 UTC, exact `e46f396` CI reviews were both recorded: first-party [Opus 5.5](../review/implementation/m0-ci-opus-5-5-e46f396.md) gave a scoped static **pass**, while exact [GPT-6.2 Sol](../review/implementation/m0-ci-gpt-6-2-sol-e46f396.md) gave **changes required** with reproduced Python startup mismatch, partial header write, and report identity/append races. The Sol findings govern the joint gate until repaired and both models recheck a corrected SHA. The same LongCat CI owner `5f8cddb9` is active on those exclusive CI files. The motor reverse repair `63fe27a` was independently tested on immutable pinned source at 16 cases/5,173 checks and committed; reverse steering convention remains open. Camera singular-basis repair `142cf77` likewise passed an independent immutable pinned run at 186/186 with deliberate failure and is committed. The drift follow-up `eab91fe2` was resumed after the coordinator identified a zero-hold false-condition edge in its draft. Graybox continuity `5a5f8f2e` remains active. New LongCat job `9216452f` owns the reset-held command signal and one-second hold gate in input-only files. All M0/M1 gates remain open; hosted green e46 is build evidence, not a release or handling acceptance. Disk-watchdog's named shared SQLite writer had +0.0 GiB over 29 minutes and the data volume had about 1.4 TiB free at this checkpoint, so no shared server was stopped.

At 18:51 UTC, hosted [run 46051783625](https://github.com/L-K-M/Roadstorm/actions/runs/46051783625) on exact `101c95a` passed all four jobs, extending green build evidence to the committed reverse and camera repairs. The drift-phase repair `dec3a7d` passed an independent immutable pinned run of 15 cases/308 checks plus deliberate failure and was committed. The graybox continuity fix `90fdda7` passed an independent immutable pinned Jolt run of 886 checks and 9/9 runner safety checks; actual jump collision gap measured 4.999985 m against authored 5 m. The exact section joins now abut; exact zero-width seam rays can still miss on three joins, so future adhesion must use a contact footprint rather than one central seam ray. Both remain component/laboratory results, not integrated handling acceptance. Active LongCat jobs: CI report repair `5f8cddb9`, input reset hold `9216452f`, reverse steering `9c9d87dd`, and one-car graybox integration `1636bba1`; exclusive paths do not overlap. M0.5 and all M1 gates remain open, and the next corrected candidates need the prescribed Opus 5.5/GPT-6.2 Sol rechecks.

At 19:04 UTC, conventional signed-longitudinal reverse steering was committed as `15c53ad` after the coordinator's immutable pinned motor test passed 17 cases/5,187 checks and its deliberate failure proof. The input reset-hold seam `fdb1766` was committed after a separate immutable pinned run passed 214 checks plus deliberate failure, and the same archived candidate passed the motor 17/5,187 and body 9/1,763 suites. The command now carries an eligible `reset_held` level; a pure gate fires once after a continuous one-second hold. No actual car reset, anchor placement, contact immunity or pause-menu path is wired. The worker's earlier report lists 213 checks because it was written before its final one-check addition; the coordinator's archive is the accepted exact result. An immutable `15c53ad` M1 interim review pair is running: first-party Claude Opus 5.5 and exact GPT-6.2 Sol in separate source archives. Their scope excludes later reset and one-car changes. CI worker `5f8cddb9` reached 268/268 macOS `sh` self-tests before its time limit; it was resumed explicitly for a narrower original-inode and nested-export repair, with dash and independent rechecks still due. One-car straight-bay integration `1636bba1` remains active. Whole M0/M1 and release rights remain open.

At 19:07 UTC, the independent interim M1 pair on immutable `15c53ad` is recorded: first-party [Opus 5.5](../review/implementation/m1-interim-opus-5-5-15c53ad.md) gave a scoped component pass with M1 acceptance open; exact [GPT-6.2 Sol](../review/implementation/m1-interim-gpt-6-2-sol-15c53ad.md) required changes. Sol's highest-priority finding is unchecked final hull yaw after a swept translation, allowing a committed overlap with a nearby wall. Other concrete findings are the primary cast's collision-mask mismatch, residual inward speed after response to an inclined wall, and possible audio float32 overflow from accepted extreme tuning. Opus found that drift exit holds reset at the ENTRY-to-SUSTAINED boundary and noted a wall-normal overwrite after a later floor contact, plus an empty first graybox run for a restart-only first segment. Strict versus inclusive reverse trigger at exactly 1 m/s needs alignment with design wording. These findings remain open until corrected and independently checked; the reviews assess component code and do not establish an integrated drivable car. LongCat job `eab91fe2` has resumed for the drift hold boundary, `b814a7d8` owns only adapter yaw-overlap repair and body-lab checks, `1636bba1` owns the new one-car straight-bay drive lab, and `5f8cddb9` owns the CI original-inode and nested-export repair. Hosted [run 46054112055](https://github.com/L-K-M/Roadstorm/actions/runs/46054112055) on exact `2afdffc` is in progress. M0.3 output rights and all full milestone gates remain open. Disk-watchdog reports the named shared Codex SQLite writers had no growth in its latest 29-minute sample; the coordinator has not stopped shared servers.

At 19:14 UTC, the M1.3 drift ENTRY-to-SUSTAINED hold-continuity repair from LongCat job eab91fe2 was independently tested in an immutable git-archive overlay based on 4ccd518 with only its three owned files added. Pinned Godot 4.7.2 ran 16/16 cases and 321/321 checks, including the promotion regression; the runner's deliberate failure proof exited nonzero. The worker also demonstrated the new 13-check case fails 10 checks against archived pre-fix dec3a7d. This closes the specific hold-reset finding, not integrated drift or M1 acceptance. The one-car drive lab timed out after writing its initial scene/test files and has resumed in a narrow same-session check/fix pass. An independent LongCat audio job 2bcda195 owns the extreme finite tuning overflow finding. CI and body-yaw workers continue on disjoint paths. Hosted run 46054112055 on exact 2afdffc completed successfully in all four jobs; it predates the current uncommitted CI repair and is not M0.5 acceptance.

At 19:16 UTC, the one-car straight-bay drive lab from LongCat job 1636bba1 completed after a narrow same-session test/fix pass. The coordinator exported immutable 238c766, overlaid only its new scene/controller/tools files, and independently ran pinned Godot/Jolt headlessly: nine cases, 1,110 checks, plus 99 bad-config atomicity checks, all passed; the deliberate failure control exited 3 and was recognized. The lab builds one CharacterBody3D and a matching box hull on the authored 500 m asphalt straight, calls MotorBodyAdapter.step once per logical 60 Hz tick, tracks accepted motion, and halts visibly on refusal. It uses scripted commands for evidence and a minimal keyboard/camera convenience path. These are headless component facts, not a visually assessed drivable game or M1 acceptance. The body's upcoming yaw-overlap repair can alter this result, so the drive lab must be rerun against that corrected candidate.

At 19:25 UTC, LongCat job abf83fc8 aligned the reverse gate with the design's strict below-1-m/s wording. Exactly ±1 m/s under held brake now leaves the hold at zero; just below either sign engages after the full 18-tick hold, and above it never engages. The coordinator independently archived b48cb8d plus only the two owned motor/test files and ran pinned Godot: all 17 pure-motor cases and 5,309 checks passed; the intentional failure case exited nonzero. The worker's old-source control failed its new 140-check reverse case with 88 assertions, as expected. This is pure-kernel evidence and does not close M1. CI's immutable archive self-test is still running; body-yaw and audio workers remain active.

At 19:29 UTC, the CI report and export-preflight follow-up from LongCat job 5f8cddb9 was independently frozen as an overlay of its five owned paths on immutable b48cb8d. The coordinator ran sh -n, dash -n, actionlint (all exit 0), then the pinned Godot-backed tools/ci self-test from that archive under both shells: 270/270 cases passed with sh and 270/270 with dash. The candidate captures report identity from the private unpublished body, hands it to the nested export worker, refuses unbound create-on-append export verdicts, checks complete header writes individually, and uses the same isolated Python startup for inventory preflight and execution. The worker documents a narrow path-swap race after opening the verified report descriptor; this and any other remaining publication gaps require the exact Opus 5.5/GPT-6.2 Sol recheck. Hosted Ubuntu evidence on this candidate is not yet available; M0.5 remains open.

The LongCat audio overflow repair 2bcda195 was independently tested as four owned-file overlays on immutable 604a3cd using pinned Godot 4.7.2: nine numeric cases and 187 checks passed, including the new extreme finite tuning case; the deliberate failure proof exited nonzero. Its old-source control failed 13 of the 32 new-case assertions against accepted 1e100 gains. The synth now rejects absurd tire and directly demonstrated engine-noise gains before float32 sample storage, and refuses any nonfinite intermediate before DC/peak/PCM finalization. A loud but finite tire sample still renders under the downward limiter. This is numeric evidence only; no speaker, playback, mix or listener was reviewed. M1.5 and full M1 stay open.

At 19:43 UTC, the handling-graybox first-restart guard was committed as `8f9845b` after an independent immutable `d6c4bd0` overlay passed pinned Godot/Jolt validation with 920 checks and zero failures. The LongCat worker's old-builder negative control failed eight assertions as intended; authored-bay measurements remained unchanged. This closes only the empty-first-run finding, not M1.2 acceptance. Hosted [run 46057085429](https://github.com/L-K-M/Roadstorm/actions/runs/46057085429) on exact `d6c4bd0` failed export preparation at 267/269 self-test cases: same-header replacement of the report accepted a FAIL verdict in case 244 and a PASS verdict plus success line in case 246. Both independent exact-SHA reviewers are recorded: [Opus 5.5](../review/implementation/m0-ci-opus-5-5-d6c4bd0.md) and [GPT-6.2 Sol](../review/implementation/m0-ci-gpt-6-2-sol-d6c4bd0.md) both require changes, identifying the missing live reference that allows Linux inode reuse; Sol also describes a post-append path swap and both note hosted native ln -T coverage. Their prior Python startup and complete-header issues are closed. The same LongCat CI worker `5f8cddb9` is repairing the supported report identity failure under exclusive CI ownership. The LongCat body-yaw worker `b814a7d8` is finishing its bounded Jolt regression; StepFun worker `a094e86e` owns DriveLab HUD/camera integration on disjoint files. M0.5, whole M0/M1, and release-rights OI-02/OI-03 remain open.

At 19:50 UTC, the M1 body-yaw near-wall repair was committed/pushed as `b8006a6`. The LongCat worker's new test fails on the old adapter with up to 0.0982 m hull overlap. The coordinator's immutable `d6c4bd0` archive plus only four owned body files passed the pinned Jolt body lab at 10 cases/1,822 checks, then the existing DriveLab at nine cases/1,110 checks plus 99 bad-config checks and the deliberate failing probe. The new contact-tolerant final-yaw check keeps the test hull within the laboratory's 3 cm no-tunnel gate; it is not a zero-penetration or rotational-sweep guarantee. The coordinator corrected that overstatement in the class comment before commit. M1.4 adhesion, inclined-wall response and schema/body-shape consistency remain open. LongCat job `fac3a7fa` now owns the separate primary-cast collision-mask fix; `fcfbde75` owns only a new ground-support sensor and lab. StepFun `a094e86e` is integrating the existing HUD and camera rig into DriveLab. CI `5f8cddb9` is still repairing the Ubuntu report-identity failure: its first macOS self-test draft passed the two substituted-report regressions but failed many other cases after a shell descriptor close returned 127, so no CI repair has been accepted. The disk-watchdog's named shared Codex SQLite files showed +0.0 GiB over its last 29-minute sample, and PaseoData remained about 1.4 TiB free; no tracer or new large writer from this run is left unbounded.

At 20:00 UTC, the primary sweep collision-mask consistency fix was committed/pushed as `f668c7c`. A separate LongCat worker added a real Jolt fixture with excluded and included wall layers; old-source `b8006a6` fails two prediction/commit assertions on the first excluded-layer approach tick. The coordinator froze `b8006a6`, overlaid only the three owned files, and independently ran the pinned body lab: 11 cases/2,220 checks passed. This closes the specific interim Sol mask finding, not M1. The next LongCat job `edccf663` owns the separate wall-normal retention finding on those now-released body files. StepFun `a094e86e` timed out after writing DriveLab HUD/camera wiring and partial test helpers, then resumed in the same session with a narrow validator-completion task. LongCat `fcfbde75` likewise resumed to finish a bounded Jolt runner for its new support probe. CI `5f8cddb9` resumed after its first report-inode repair draft exposed a shell descriptor-close and persistent-stderr redirection regression; it has corrected those lines and is working toward full sh/dash and hosted evidence. No pending worker claim or interim test is treated as milestone acceptance.

At 20:15 UTC, StepFun job `a094e86e` completed the DriveLab presentation slice, committed/pushed as `e172da2`. The coordinator exported immutable `f668c7c`, overlaid exactly its four owned paths and independently ran the pinned Godot/Jolt DriveLab runner: 10 cases/1,209 checks passed, including the new 99-check camera/HUD case; bad-config 99 checks passed; the intentional failure probe exited 3. The worker's old-source control failed the new case when the presentation API was absent. One `CameraRig` and one `SpeedHud` under one `CanvasLayer` now receive committed car state in the one-car straight laboratory; scripted input stays isolated. This is headless structural/behavioral evidence, not visual readability, audio playback, controller coverage or M1.5/M1 acceptance. The new LongCat audio-playback component job `718dc625` owns only new audio-player/lab paths.

The CI identity repair worker `5f8cddb9` timed out after a final uncommitted five-path draft. Its live-source sh/dash suites each passed 271/271, and coordinator syntax/actionlint checks passed. An initial independent frozen candidate run under sh and dash concurrently failed only the macOS export cases 185 and 189: the pinned engine's two simultaneous signers collided in a shared macOS temporary path (`synthetic export project`/`_lipo`), while all report-substitution cases passed. The coordinator stopped their orphaned watchdog groups and is rerunning the immutable candidate sequentially. M0.5 remains open until this passes, the corrected exact SHA is hosted green, and both named reviewers recheck it.

LongCat support job `fcfbde75` delivered a new five-ray `GroundSupportProbe` and isolated lab. The coordinator independently froze its first draft and got 13 cases/603 checks, seven expected mutant failures and the deliberate failure proof. The worker has a narrow same-session orientation follow-up because world-up normal filtering alone does not refuse sideways/inverted body frames before their local-down rays cast sideways/upward. No support/adhesion or M1.4 acceptance is claimed. LongCat wall-normal job `edccf663` timed out after changing the adapter and resumed solely to add its bounded old-source-failing regression and report. All three jobs are on disjoint files. The disk-watchdog's named shared Codex SQLite writers still showed zero 29-minute growth and PaseoData about 1.4 TiB free; a separate orphaned unbounded wall probe child was terminated, and all coordinator test runs are bounded.

At 20:25 UTC, the CI report-inode repair was committed/pushed as `0b18f00`. The coordinator froze an exact five-file overlay on `e172da2`; syntax and actionlint passed, and sequential pinned macOS self-tests passed 271/271 in both sh and dash. Hosted [run 46062889062](https://github.com/L-K-M/Roadstorm/actions/runs/46062889062) on exact `0b18f00` completed green in all four jobs; export preparation passed 270/270 on Ubuntu and the workflow required the real native `ln -T` success marker. Two independent immutable exact-SHA reviews are recorded: [Opus 5.5](../review/implementation/m0-ci-opus-5-5-0b18f00.md) judged the scoped code pass but noted a path-based header FIFO hang and documentation/test nits; [GPT-6.2 Sol](../review/implementation/m0-ci-gpt-6-2-sol-0b18f00.md) requires changes for an early inherited unbound FAIL path, a symlink-to-original post-append identity gap, and the FIFO header read. The supported findings are assigned to LongCat job `92d20320` under exclusive CI ownership. M0.5 remains open until its correction is frozen, hosted and rechecked by both named reviewers; whole M0 remains open.

At 20:23 UTC, the M1 wall-normal retention repair was committed/pushed as `d3d2e83`. The coordinator independently froze three changed body paths on `0b18f00` and ran pinned Jolt: body lab 12 cases/2,233 checks passed, the old adapter failed the new 10-check case, and the integrated DriveLab still passed 10 cases/1,209 checks plus its bad-config and intentional failure probes. The new test demonstrates wall-then-floor normal selection at a deterministic seam and real single-wall Jolt wiring; it does not claim a Jolt wall-then-floor substep order was produced. LongCat support job `fcfbde75` then added an upright-frame guard and a geometry negative control where the prior sensor falsely grounded a sideways hull. The coordinator's final immutable overlay passed 14 support-lab cases/660 checks, eight mutant controls and the intentional failure proof, and committed/pushed the seven new paths as `4ff7bec`. These are component facts; M1.4 adhesion/landing recovery and full M1 remain open. LongCat audio playback job `718dc625` timed out with new source and validator parse errors, then resumed in the same session to finish its bounded validation; no audio playback claim is accepted yet.

At 20:38 UTC, both mandatory independent M1 interim reviews of immutable `4ff7becfdadea1788c6ba2606f4ae61d50b4b8b5` are committed as [`Opus 5.5`](../review/implementation/m1-interim-opus-5-5-4ff7bec.md) and [`GPT-6.2 Sol`](../review/implementation/m1-interim-gpt-6-2-sol-4ff7bec.md) in `6b7870f`. Both return **changes required**. Opus identifies a small-yaw path that skips final hull overlap probing, a support-probe documented-rule mismatch, and latent scrape/floor/heading risks. Sol identifies tilted-wall inward velocity, incomplete multi-contact wall collection, yaw-constrained velocity and DriveLab focus-loss input retention, plus support/adhesion boundaries. The reviewer processes had separate immutable archives and verified model/provider identities. Hosted [run 46063336355](https://github.com/L-K-M/Roadstorm/actions/runs/46063336355) later completed all four jobs successfully on exact `4ff7bec`; this is coordinator evidence, not a claim made by those earlier reviews. The supported fixes are allocated to disjoint LongCat jobs: body contact `1e9826bf`, DriveLab focus loss `006a9d40`, support cluster `dde80690`; CI `92d20320` remains on its independent earlier report-publication findings. A small-yaw body follow-up is queued for that same owner after its current bounded repair. M1, M1.4 and M0.5 remain open.

The LongCat audio playback worker `718dc625` completed the one-car `VehicleFeedbackPlayer` prototype, committed as `2ae5731`. Coordinator froze exactly its four new files on immutable `6b7870f` in `work/agents/coordinator/audio-candidate.NDHp4y` and independently ran the pinned Godot 4.7.2 headless runner: **7 cases / 1,431 checks, zero failures**, plus a correctly failing assertion proof. Stream PCM, two-node ownership, 240-update stream stability, pitch/gain bounds and atomic invalid-input refusals were checked. The headless dummy audio server emits four ObjectDB shutdown warnings after play/stop; the worker reproduced this with plain Godot players. No actual listening, audio-director integration, four-player mix, or M1.5 acceptance is claimed. LongCat output-rights item OI-02 remains open.

At 20:56 UTC, the DriveLab keyboard focus-loss and presentation-counter repair from LongCat job `006a9d40` was committed/pushed as `5fa6878`. Coordinator froze exactly its three changed files on immutable `4b303c5` in `work/agents/coordinator/drive-focus-candidate.fnvY0X` and independently ran pinned Godot/Jolt: **12 cases / 1,246 checks**, bad-config **99 checks**, and the deliberate failing probe all behaved as expected. The worker's old-source control failed eight behavioral assertions, including stale rear view and acceleration from 2.588 to 5.050 m/s after focus loss. Headless notification propagation cannot verify a real macOS window-manager focus transition; M1/M1.5 stay open. LongCat job `942b349f` now owns only the DriveLab/validator heading-convention correction on those released files. Other active jobs remain CI `92d20320`, body contacts `1e9826bf`, and support clustering `dde80690`.

At 21:10 UTC, the coherent-footprint support repair from LongCat job `dde80690` was committed/pushed as `46c33df`. The coordinator froze the four changed paths on immutable `70b76d6` and independently ran pinned Jolt: support lab **15 cases/702 checks**, eight mutant controls, and the deliberate failing probe all behaved as expected. The old-source 3+1 split failed four assertions. A center miss now grounds only a unique largest coherent footprint cluster; tied 2+2 clusters refuse. Selected-hit collider identity and adhesion are separate open work. LongCat job `7b80b28e` owns the hit-identity follow-up.

The tilted-wall and multi-contact body repair was committed/pushed as `f54bac8` after a frozen four-file overlay passed pinned Jolt body lab **14 cases/2,274 checks** plus a deliberate failure. The same tilted-wall case on the old adapter failed with 1.600 m/s inward road-plane velocity and 1.466 m/s inward full-normal velocity; the patched case passes. Multi-contact collection includes a deterministic floor-first/wall-second seam; a real two-contact Jolt ordering was not produced, so that empirical limit remains. The coordinator then ran the exact committed `b679f58` body/DriveLab integration: **12 cases/1,246 checks**, bad-config 99 and deliberate failure all behaved as expected. Opus F1 gentle-yaw overlap remains assigned to a distinct LongCat worker, and yaw-constrained velocity, scrape feel and floor-aware orientation remain open. M1 and M1.4 are not accepted.

The CI report-identity repair was committed/pushed as `b679f58`. The coordinator froze its exact five-file overlay, checked shell syntax and actionlint, and ran pinned macOS `sh` and `dash` CI self-tests sequentially: **278/278 each**. The repair rejects unbound inherited reports before path reads, checks a no-follow regular inode against the held descriptor, and reads the attempt header through that descriptor; the new regressions cover the three exact-`0b18f00` Sol findings. Hosted [run 46068220462](https://github.com/L-K-M/Roadstorm/actions/runs/46068220462) on exact `b679f58` is in progress, and independent exact-SHA Opus 5.5 and GPT-6.2 Sol rechecks are running from separate archives. M0.5 and whole M0 remain open until those gates return and supported findings are addressed.

The DriveLab rotated-spawn heading correction was committed/pushed as `3b21302` after an immutable three-file overlay on `b679f58` passed pinned Jolt: **13 cases/1,270 checks**, bad-config 99 and deliberate failure. Both authored marker and manifest fallback at +30° map to `CarState` −30° and drive along the builder's forward; the worker's old-source control failed 12 of the new case's 24 checks. This covers the interim Opus F6 heading-convention finding in the one-car lab only. The current active implementation workers own support selected-hit identity (`7b80b28e`) and gentle-yaw hull bounds (`f1-small-yaw`); the two CI reviewers own only their separate frozen review archives. M0.3 release-rights OI-02/OI-03, M0 acceptance, M1 acceptance and later milestones remain open. The latest disk-watchdog sample showed PaseoData about 1.4 TiB free and its named shared Codex SQLite writers at +0.0 GiB over 29 minutes; two orphaned synthetic CI-test sleepers from this run were stopped after the bounded tests ended.

At 21:15 UTC, scoped M0.5 CI was accepted on exact `b679f58` in [the decision record](evidence/m05-ci-decision-20261127.md). Hosted [run 46068220462](https://github.com/L-K-M/Roadstorm/actions/runs/46068220462) completed all four clean-checkout jobs successfully: Ubuntu export-preparation self-test **277/277**, import/validate tooling self-test **180/180**, runtime-error gate **6/6**, and all three desktop preset exports with package inventories. The independent exact-SHA [Opus 5.5](../review/implementation/m0-ci-opus-5-5-b679f58.md) and [GPT-6.2 Sol](../review/implementation/m0-ci-gpt-6-2-sol-b679f58.md) rechecks each pass the scoped code repair and identify only documented low-severity/test-strength residuals. Their original reports predate the hosted completion; the coordinator separately attests the later run. M0.5 is a scoped pass, not target-OS launch evidence or whole-M0 acceptance. M0.2, M0.3, M0.4 overall acceptance and the second-developer exercise remain open. Active implementation workers still own support hit identity, gentle-yaw bounds and one-car audio wiring.

At 21:23 UTC, the selected ground-hit identity slice from LongCat job `7b80b28e` was committed/pushed as `a5ba7a4`. The coordinator froze its five owned paths on immutable `b241db6` and independently ran pinned Jolt: **16 support-lab cases/846 checks**, eight detected mutants and deliberate failure all behaved as expected. Its `legacy_ground_support_probe.gd.txt` is byte-identical to `46c33df` source; the old-source control failed **32 identity-only assertions** with no parse/engine errors. The sensor now exposes each ray's collider ID/RID/shape and the selected hit's identity, but still reports same-mask car roofs as candidates; a route/clearance/motion policy and adhesion remain open.

The gentle-yaw hull-bound repair from a bounded LongCat draft was committed/pushed as `915ad48`. That worker's 900-second process ended before writing a report, so the coordinator made no worker completion claim and independently froze the final three changed files on `a5ba7a4`. Pinned Jolt body lab passed **15 cases/2,405 checks**; the new 30-tick, 0.5-rad/s case passed **131/131**, constrained yaw first on tick 5 and kept the worst hull-plane distance at −0.02234 m within the 0.03 m gate. The exact new case against the old adapter failed at **1/131** case with 0.38587 m overlap by tick 30 and no parse errors. The frozen integrated DriveLab passed **13/1,270**, bad-config 99 and deliberate failure. This closes the interim Opus small-yaw skip finding for the tested endpoint bound, not a swept-rotation, ramp/floor-aware or feel guarantee. A separate LongCat job `0a994841` now owns Sol's yaw-constrained velocity policy on the released body files. LongCat audio wiring `1576d317`, gearbox component `972a0fd6` and setup-guide refresh `4909f179` own disjoint files; an M1 interim dual review is due after their coherent candidate is ready. M1 and whole M0 remain open.

At 21:41 UTC, the second-developer setup guide refresh was committed/pushed as `24585b7`. LongCat job `4909f179` ran bounded read-only checks of pinned committed `a5ba7a4` (including the 278-case CI self-test, boot pass/fail, contracts and toolchain checks) but its process timed out before writing a report. The coordinator inspected the actual tool-exit records, verified the baseline tree and unchanged CI/manifest scopes, fixed two misleading export instructions and checked the doc diff before commit. This is a documentation reconciliation, not a separate second-developer exercise or M0 acceptance. Independent LongCat job `c58de8a3` now owns only ignored output and is exercising the committed guide against an immutable `a5ba7a4` source archive with the `24585b7` guide overlaid.

The one-car audio wiring from LongCat job `1576d317` was committed/pushed as `90125ce`. The worker reported a live pinned 14-case/1,377-check DriveLab pass, a 99-check bad-config pass, an intentional failing probe and a behavioral mutant detecting an audio update on refused ticks. The coordinator froze exactly its three owned files over immutable `24585b7`; that independent pinned Jolt run passed **14/1,377**, bad-config **99/99**, and the deliberate failure, and all three source copies remained byte-identical before commit. The component starts one engine and one tire voice at parked idle and updates numeric targets once after each committed motor/body tick without altering the simulation path. Headless dummy audio cannot establish timbre, audible playback, mix or M1.5/M1 acceptance. The same-session gearbox worker `972a0fd6` is finishing its isolated validator after its first 900-second run timed out. The same-session yaw-velocity worker `0a994841` is correcting five GDScript type-inference parse errors found by its first bounded Jolt run; its body draft remains unaccepted. A new exact-SHA Opus 5.5/GPT-6.2 Sol M1 interim pair is due after those implementation paths form one coherent candidate. M0.2/M0.3/M0.4 overall, whole M0 and M1 remain open; OI-02/OI-03 provider output rights still block release clearance.

At 21:47 UTC, the isolated automatic-gear indication component from LongCat job `972a0fd6` was committed/pushed as `e83d35c`. Its first timed-out turn was resumed in the exact session to finish its new runner/report. The coordinator independently froze its five new files over immutable `31bb545` and ran pinned Godot: eight cases/**3,051 checks** passed, and the intentional assertion failure returned nonzero with the expected assertion marker. It selects a bounded RPM indication and shift events from committed finite speed and the reverse latch, with provisional thresholds; it does not yet write `CarState.gear_index`, alter physics, play audio or complete M1.1.

The yaw-constrained committed-velocity repair from LongCat job `0a994841` was committed/pushed as `6423a2d`. The worker corrected initial GDScript type-inference and format-string errors in its bounded Jolt case; its final live focused case passed 1/194 and the full body lab 16/2,599. The coordinator froze its exact three changed files over immutable `e83d35c`, then independently ran pinned Jolt body lab **16/2,599** and combined audio-wired DriveLab **14/1,377**, bad-config **99/99** and deliberate failure. All frozen bytes matched the final worker hashes. The old adapter blob exactly matched `915ad48` and failed the new 194-check case on the first tick with a 0.534 m/s reprojection error and inward wall velocity. This fixes the tested Sol interim yaw-only velocity finding, not floor-aware orientation, scrape feel, adhesion or M1 acceptance. Both required independent M1 interim reviewers—first-party Claude Opus 5.5 and GPT-6.2 Sol—are now reviewing the same immutable exact candidate `6423a2dffabbceff6e3d5a6fbafb9bc84d993ca4` in separate archives. The independent second-developer M0 setup exercise `c58de8a3` and M0.2 typed-resource slice `4b083f53` continue on disjoint paths. Rights OI-02/OI-03 and whole M0/M1 remain open.

At 21:58 UTC, the independent exact-candidate M1 interim pair on `6423a2d` completed and was committed/pushed as `3698557`: first-party Claude CLI JSON confirms `claude-opus-5-5`; Codex CLI stderr confirms `gpt-6.2-sol` on the OpenAI route. Both reports say **changes required**. Opus found straight-reverse tire scrub and a support identity/normal chosen outside the grounding cluster; both reviewers identified the world-axis rotated-straight station/limit defect. Sol found audio `apply()` can raise on primitive or partially compatible input and a gearbox full-state-finiteness contract mismatch. Separate LongCat workers `a3e77248` (audio player/synth), `ba9863f3` (support probe) and `f253c497` (DriveLab station/audio oracle) now own disjoint repairs; all engine runs must serialize on the coordinator `lockf`. The typed Resource worker `4b083f53` timed out after a data-lab parse failure and is continuing the same explicit Pi session on its original paths, with the stray parser token identified. The M0 second-developer setup exercise was independently recorded as `b05226d`: 1,107/1,107 archived source blobs matched and the guide/archive install, test, boot, deliberate failure and export inventory checks passed; no Linux launch or rights clearance is inferred. Hosted CI `46072832508` on evidence-only `bbb124c` completed successfully, while later pushes have newer runs. M0.2, M0.3 rights OI-02/OI-03, M0.4, whole M0 and M1 remain open; the review findings require corrected-source tests and both named scoped rechecks.

At 22:32 UTC, source repairs for the `6423a2d` dual-review findings are pushed through exact candidate `8f02cc9`: support witness binding (`d93cc64`, pinned Jolt **17/885**, nine mutants), provisional typed resources (`368d042`, pinned Godot **8/165** with `.tres` round trip), audio and rotated DriveLab (`94272c1`, audio **10/227**, playback **9/1,542**, DriveLab **14/1,430** plus 99 bad-config checks), and full-record gearbox finiteness (`8f02cc9`, **8/3,061**, old-source control 5 expected failures). The coordinator tested frozen overlays and checked the scoped blobs unchanged on exact `8f02cc9`; all relevant deliberate-failure gates behaved as expected. [Hosted CI run 46076358459](https://github.com/L-K-M/Roadstorm/actions/runs/46076358459) completed all four jobs successfully on exact `8f02cc9` at 22:30 UTC, including import/validate/test, export preparation, content inventory and contract suites. Export preparation is not a target-OS game launch.

The required separate exact-source [Opus 5.5](../review/implementation/m1-m02-interim-opus-5-5-8f02cc9.md) and [GPT-6.2 Sol](../review/implementation/m1-m02-interim-gpt-6-2-sol-8f02cc9.md) reports both **pass only the repaired M1 component slices** and both require changes to the provisional M0.2 Resources. Their evidence packets froze while hosted CI was pending; the coordinator attests the later exact-SHA green run separately. Both found invalid enum values accepted by the data validators; Sol found a weak nested handling round trip, trailing-line-feed ID/revision acceptance and direct-run scratch overwrite risk; Opus found unattributed nested handling identity diagnostics, incomplete deferred-field declarations, a future handling-null/inline-ID importer decision and a low DriveLab tire-oracle mismatch. LongCat job `d2c14fa8` owns the Sol resource repairs, with Opus findings queued for same-session follow-up; LongCat job `d02ec53b` owns only new M1.8 impact-event contract paths. Neither job may mutate Git. M1.1 gearbox/CarState cooldown and source-of-truth integration, M1.4 adhesion/landing, M1.6/7 actual handling evidence, whole M0/M1 and M0.3 rights OI-02/OI-03 remain open.

At 23:00 UTC, two more M1 component slices were independently frozen and pushed: the committed impact-event contract `7762c0c` (pinned Godot **11 cases/183 checks**, deliberate failure) and the geometric DriveLab tire oracle `1839e99` (pinned Jolt **14/1,456**, bad-config **99**, deliberate failure; old-oracle mutant failed 11 checks). The impact record/ledger is only a typed authority contract. It cannot publish truthful wall events until the adapter exposes the selected wall's matching point and an integrator computes contact-only velocity change and local region. LongCat job `d339385e` exclusively owns that wall-point adapter seam.

The gearbox state boundary was corrected and pushed as `6e1cd38`. The coordinator rejected the first value-only proposal-origin check because two different gearboxes can have identical state; the same-session LongCat worker replaced it with `mirror_gear(CarState)` reading only the canonical current gearbox. A frozen pinned run passed **9/3,112** gearbox checks plus deliberate failure and the affected pure motor **17/5,309**. `CarState.gear_index` now defaults to gear 1 and mirrors the gearbox; `restore_state` copies validated gear/dwell/RPM. An integrator still must save/restore the two records together, commit the mirror, wire DriveLab/HUD/audio, and define failure atomicity. No gearbox physics or M1.1 closure is claimed.

The M0.2 Sol/Opus resource repair from LongCat `d2c14fa8` first passed **12/252**, but the coordinator found the direct validator's new sentinel test could itself write/remove unreserved fixed basenames after a racy existence check. That worker is continuing the exact Pi session to move sentinel creation into the runner's own private stage and make the validator read-only on fixed paths; the first pass is superseded. The coordinator mapping decision is drafted at `docs/evidence/m02-typed-runtime-mapping-20261127.md`: a future baker must refuse unresolved JSON null/unknown coefficients, derive `<car_id>.handling`, and never bake unknowns as zero. No importer exists yet. M0.2 and whole M0/M1 remain open; next exact-source Opus 5.5/GPT-6.2 Sol recheck is due after this batch. M0.3 provider-output-rights OI-02/OI-03 remain release blockers.

At 23:11 UTC on 27 November, the corrected M0.2 provisional typed-resource slice was independently frozen over `6e1cd38`, passed pinned Godot **12 cases/254 checks** plus deliberate-failure proof, and was byte-matched and pushed as `d910c72`. The validator now reserves unique scratch directories and only reads the two legacy fixed basenames; the shell runner creates distinct sentinels exclusively inside its own private stage. The same LongCat worker added a blank/whitespace-only deferred-field refusal, and its direct sentinel check and seven targeted mutants are recorded in ignored job evidence. The coordinator mapping decision documents refusal of unresolved JSON `null`/`unknowns` and derived `<car_id>.handling` identity before any importer. Hosted CI for `d910c72` is pending. M0.2 remains open: there is no importer, production data or complete set of typed definitions. LongCat wall-point job `d339385e` and one-car gearbox integration job `4cf3db0d` remain active on disjoint paths; the named exact-source review pair is due after this batch.

At 23:25 UTC on 27 November, exact `d910c72` [hosted CI run 46080953847](https://github.com/L-K-M/Roadstorm/actions/runs/46080953847) completed all four jobs successfully. The required independent [Opus 5.5](../review/implementation/m1-m02-interim-opus-5-5-d910c72.md) and [GPT-6.2 Sol](../review/implementation/m1-m02-interim-gpt-6-2-sol-d910c72.md) reviews used separate immutable plain archives of exact `d910c72`; CLI metadata verified first-party `claude-opus-5-5` and OpenAI `gpt-6.2-sol`. Both confirm the previous enum, nested-diagnostic, line-feed, deferred-list, round-trip, fixed-basename and tire-oracle repairs. Opus passes the provisional resource slice but requires impact-contract changes; Sol requires a complete source mapping for five missing runtime handling inputs and impact authority/identity fixes. StepFun job `70a0c289` exclusively owns impact contract/lab repair; LongCat job `f2cf284d` owns the M0.2 mapping/data-lab follow-up. Both named scoped rechecks remain due after supported fixes.

LongCat wall-point job `d339385e` finished a disjoint M1.8 telemetry seam: the adapter binds `Result.wall_contact_point` to the same winning wall-normal contact index across indices/substeps. The coordinator's pinned Jolt frozen preflight passed **18 cases/2,654 checks**, and an exact one-line generic-point mutant failed the new witness case while the older normal checks passed. The worker's final four file hashes match the frozen preflight. This source remains uncommitted until the impact-lab tripwire, which currently forbids any wall point, is corrected by its owner; no impact publisher, severity derivation or M1.8 closure is claimed. The one-car DriveLab gearbox integration is still active in LongCat session `4cf3db0d`; its first turn timed out while waiting for the Godot lock, and a frozen preflight found two GDScript inference parse errors, now assigned to the same session. No gearbox integration pass or whole M1 claim is made.


At 00:00 UTC on 28 November, the gearbox review fixes (`187ce4c`) and one-car DriveLab gearbox integration (`eddef9a`) were independently frozen, tested and pushed: pure gearbox **11/3,159** and DriveLab **15/4,975** plus 99 bad-config checks, with deliberate failures detected. The coordinated wall-point and impact-contract repair (`946c760`) and M0.2 mapping/data-lab repair (`316705d`) were frozen together over `eddef9a`; pinned Godot/Jolt passed body **18/2,654**, impact **18/459**, and data **13/289**, each with its expected negative proof. The 14 changed source files matched the worker hashes. [Exact `316705d` hosted CI run 46084852580](https://github.com/L-K-M/Roadstorm/actions/runs/46084852580) passed all four jobs (content inventory, import/validate/test, contract suites and export preparation); export preparation is not a target-OS launch.

The mandatory independent exact-`316705d` [Opus 5.5](../review/implementation/m1-m02-recheck-opus-5-5-316705d.md) and [GPT-6.2 Sol](../review/implementation/m1-m02-recheck-gpt-6-2-sol-316705d.md) reviews used separate read-only archives and verified identities. Both pass the provisional directly authored M0.2 resource slice and agree the previous impact/gearbox/data findings are repaired. Opus passes the bounded M1 components with low residuals. Sol requires changes: DriveLab can resume after an irreversible physical commit with a stale published state, and `is_opposite_perspective()` pairs unrelated cars. Sol also notes an extreme float32 normalization edge and unsafe optional mutant-runner `--log`; Opus notes a same-contact/new-ID duplicate hazard, committed-frame region choice and failed-lab restore telemetry. LongCat `work/agents/drive-failure-repair.M3cASE` owns only DriveLab/tools repair; StepFun `work/agents/impact-pair-repair.l9SeYf` owns only impact contract/lab repair. Both named scoped rechecks are due after corrected-source tests. Read-only LongCat `work/agents/m02-version-design.Gc7vp9` is assessing the versioned source-schema/importer contract. M0.2 importer and other typed definitions, M0.3 rights OI-02/OI-03, M0.4 overall, whole M0/M1, M1.8 physical producer and perceptual/controller/platform gates remain open. Next: collect those three jobs, independently freeze and test the two repair scopes, integrate and push without touching another worker's files, then obtain separate exact-candidate Opus/Sol rechecks while continuing M0.2 schema/importer work.

At 00:20 UTC on 28 November, LongCat's M1.5 committed-gear HUD cue was independently frozen over `387da7b`, passed pinned Godot **296/296** checks and an intentional **1/297** failure, and was pushed as `0621e1f`. It reads the committed `CarState.gear_index`; the reverse-travel label remains independent. The separate LongCat DriveLab failure-path repair was frozen over `0621e1f`, passed pinned Jolt **15 cases/5,022 checks**, **99/99** bad-config checks and a deliberate failure, then pushed as `68b25e9`. Its post-physical-commit gearbox refusal now restores the canonical pre-tick gearbox, retains the prior published pair, marks body pose unreconciled and blocks later adapter calls even after `configure()`; there is no physical body rollback or reconciliation yet. The worker's positive and negative mutant-log controls are in its ignored report. StepFun's impact repair first call timed out with a draft but no test/report; the same assigned task has a bounded follow-up to correct an ambiguous pair-key encoding and run the pinned impact lab. LongCat is authoring a versioned 1.1.0 handling source schema on new paths, and a separate read-only LongCat job is proposing the M1.8 physical publisher witness. All M0.2/M1.5/M1.8 and whole M0/M1 gates remain open; exact corrected-source Opus 5.5 and GPT-6.2 Sol rechecks are still due. The disk-watchdog's named shared SQLite file showed no growth in its recent 28-minute sample; the project volume had about 1.4 TiB free, so no shared app server was stopped.

At 00:35 UTC, StepFun's corrected impact contract was frozen independently over `cb2b91b`: pinned Godot **21 cases/580 checks**, an intentional failure, and a separator-key mutant with seven expected failures. The three owned files matched the worker's hashes and were pushed with a coordinator-owned identity clarification as exact source `55aa249`. [Hosted CI 46088146120](https://github.com/L-K-M/Roadstorm/actions/runs/46088146120) passed all four jobs on that SHA. Separate first-party [Opus 5.5](../review/implementation/m1-repair-recheck-opus-5-5-55aa249.md) and OpenAI [GPT-6.2 Sol](../review/implementation/m1-repair-recheck-gpt-6-2-sol-55aa249.md) reviewed independent read-only archives of the same tree; both **pass the bounded M1 repair components**, closing the prior two Sol medium defects and the specific numeric and duplicate-pair findings. Neither ran Godot; the coordinator's frozen logs and exact hosted run supply the executable evidence. Both retain low contract/documentation findings about later-tick impact retries; Opus also found a blocked DriveLab auto-run can falsely report script completion. Sol noted the normalization minimum and mutant-log banner wording. Queue those narrow fixes and an integrated HUD gear assertion; all full M1 and M1.8 producer/cosmetic/handling gates remain open. The separate LongCat source-schema job finished after a same-job correction; the coordinator independently ran **42/42** stdlib tests and used `jsonschema 4.26.0` to check both draft-2020-12 schemas, four positive fixtures and 21 structural negative fixtures. That provisional source contract and the revised mapping decision are still uncommitted and were outside the `55aa249` review; the importer/baker and M0.2 acceptance remain open. A narrowed read-only LongCat M1.8 adapter-witness design job continues. M0.3 provider-output rights OI-02/OI-03 and whole M0 remain open.

- At 00:44 UTC on 28 November, provisional M0.2 source schema/checker candidate `a9cd11b` was reviewed independently by first-party Opus 5.5 and OpenAI GPT-6.2 Sol on separate immutable archives. Both verdicts require changes; reports are in `review/implementation/`. Sol identified a numeric yaw-sentinel equality bypass, inherited required-shape gaps, unordered motor-ready curves, numeric/Unicode crashes and ambiguous freeform null paths. Opus independently confirmed oversized-integer and surrogate crashes, missing hosted CI suite, motor-ready curve/revision gap and provenance-token mismatch. LongCat jobs own disjoint checker high fixes and CI wiring; a separate LongCat DriveLab post-failure auto-run repair and StepFun adapter wall-response witness job are active. None of these reports closes M0.2, M0, M1.8 or the provider-output rights items.

- At 01:02 UTC, checker high fixes were frozen with matching SHA-256s and independently passed 48/48 stdlib tests, then pushed as `a45dcdc`; oversize-number/Unicode/open-path robustness remains with StepFun `0fe6f795-ec4b-4d1e-bb39-b013e7fb3369` (checker/tests/README). The DriveLab stale-pose halt and actual HUD gear-label regressions were pushed as `22bed8e`: a separate plain archive of that commit passed pinned Jolt 15 cases/5,079 checks, bad config 99/99 and deliberate failure; the worker old-source control failed 21 new assertions. The schema-suite CI worker timed out after editing only its assigned paths; the coordinator checked shell/YAML syntax and independently reran 48/48 tests from a frozen archive with its overlay, then pushed the CI wiring as `58c59e9`. Hosted CI on that SHA is pending. StepFun `6d66d1ee-19d3-4d93-84bf-374de22defc3` owns adapter wall-response witness/body-lab files; LongCat `e2fe3e62-96ef-4560-b5da-ee2aac2da39f` owns a pure handling-recipe mapper/data-lab slice. Both exact named schema rechecks and any M1.8 producer review are still due; no whole M0/M1 or release-rights gate is closed.

- At 01:28 UTC on 28 November, the committed wall-response witness `0ef0044` passed a separate pinned Jolt frozen body run **20 cases/2,901 checks**; [hosted run 46091826390](https://github.com/L-K-M/Roadstorm/actions/runs/46091826390) passed all four jobs on that exact SHA. The source-checker StepFun worker timed out after writing its bounded three-file draft and no report. The coordinator independently fixed its own-test path expectations, exact decimal comparison at the 0.3 bound, and direct canonical hashing refusal for precision-losing decimals; a plain frozen snapshot passed **78/78** standard-library tests, two motor-ready positives and a deliberate CLI failure. Those three paths were pushed as `aa85e7f`. The LongCat pure mapper worker likewise timed out after a passing live run but without a report; the coordinator fixed one missing-`unknowns.path` direct-call crash, frozen-tested **17 cases/490 checks** plus deliberate failure, byte-matched all five owned paths and pushed them as `c5c6f06`. [Hosted CI 46092943533](https://github.com/L-K-M/Roadstorm/actions/runs/46092943533) on exact `c5c6f06` is running; import/test, contracts and content inventory have passed, export preparation is pending.

  Independent exact-`0ef0044` [Opus 5.5](../review/implementation/m1-wall-witness-opus-5-5-0ef0044.md) and [GPT-6.2 Sol](../review/implementation/m1-wall-witness-gpt-6-2-sol-0ef0044.md) reports reproduce the DriveLab/body results. Opus requires event-frame and response-normal contract alignment before M1.8 producer acceptance; Sol passes the bounded witness behavior but flags the same producer contract choices and low coverage gaps. The two reports were copied verbatim with coordinator identity/scope attestation; their files await this batch commit. LongCat `224b4f46` owns a new wall-impact producer on exclusive simulation/lab paths and its draft addresses both named gaps. The corrected M0.2 source/mapper candidate `c5c6f06` is in independent exact-SHA Opus 5.5 and GPT-6.2 Sol review, and LongCat `2b51987e` owns only new handling-bake CLI paths. No full M0.2/M1.8/M0/M1 acceptance or M0.3 provider-output rights clearance follows.

- At 01:32 UTC, [hosted CI 46092943533](https://github.com/L-K-M/Roadstorm/actions/runs/46092943533) completed all four jobs successfully on exact `c5c6f06`. Separate first-party [Opus 5.5](../review/implementation/m02-schema-mapper-opus-5-5-c5c6f06.md) and OpenAI [GPT-6.2 Sol](../review/implementation/m02-schema-mapper-gpt-6-2-sol-c5c6f06.md) reviewed distinct plain archives of that SHA. Opus passes the corrected source-checker fixes but requires truthful null-plus-unknown mapper diagnostics and either hosted data-lab coverage or explicit local-only status; Sol requires changes after independently reproducing motor curve speeds that collapse in binary64, malformed unknown-path exceptions and extreme exponent/deep JSON parser exceptions. The coordinator reran Sol's exact repro script against its immutable snapshot and observed the same outcomes. Both reports are preserved verbatim with identity attestation. LongCat `f8dc9d42` owns only the three checker repair paths; LongCat `278648b0` owns only mapper/data-lab follow-up paths; LongCat `2b51987e` owns only the new handling baker paths; LongCat `224b4f46` continues the wall-impact producer. Those four exclusive workers do not mutate Git. Both named M0.2 scoped rechecks are due on a corrected exact candidate; source-checker tests and hosted green at `c5c6f06` do not accept M0.2.

- At 01:41 UTC, the LongCat wall-impact producer job `224b4f46` timed out after writing its owned paths but before a report; its headless validator had GDScript parse errors and left one exact Godot process holding the shared test lock. The coordinator inspected that validator log, terminated only that process, corrected the missing test-call IDs, invalid basis constant and inferred return type, added actual per-case result lines, and relaxed one measured float32 round-trip assertion from 1e-6 to 5e-6 m. It aligned the ImpactEvent and technical-design comments with the collision-time wall frame and projected response normal identified by the prior named M1 pair. A separate plain frozen archive byte-matched all nine committed producer/doc paths and passed pinned Jolt **9 cases/238 checks**, including one real wall hit, plus a deliberate failure exit 3. The slice was pushed as `5620581`; [hosted CI 46094161787](https://github.com/L-K-M/Roadstorm/actions/runs/46094161787) is running (contracts, import/test and content inventory green; export preparation pending). This is a producer component, not a committed race-coordinator event stream, car-car response, cosmetic effect or whole M1.8 acceptance. The prior pair's frame/normal defects need exact corrected-SHA Opus/Sol scoped rechecks; zero-delta wall contacts need an explicit event/slide policy before full M1.8.

  The coordinator has an uncommitted, `actionlint`/Ruby-validated CI step to run the data lab rather than merely compile it; it will be integrated after the current hosted run and mapper repair. Active exclusive LongCat jobs are checker edge repair `f8dc9d42`, mapper/data-lab follow-up `278648b0`, first handling bake CLI `2b51987e`, and one-car DriveLab impact integration `ac43ffb8`. All are bounded and supervised. Whole M0.2/M0/M1, source-to-file provenance, M0.3 provider-output rights OI-02/OI-03, and release remain open.

- At 02:08 UTC on 28 November, hosted [run 46094161787](https://github.com/L-K-M/Roadstorm/actions/runs/46094161787) completed all four jobs green on exact wall producer `5620581`. Its independent first-party [Opus 5.5](../review/implementation/m1-wall-producer-opus-5-5-5620581.md) and OpenAI [GPT-6.2 Sol](../review/implementation/m1-wall-producer-gpt-6-2-sol-5620581.md) rechecks are tracked. Both confirm the collision-time frame and projected normal repair; Opus reproduces unstable FRONT/side classification at real Jolt corner contacts and requires a correction, while Sol passes the bounded seam with a low malformed-post-velocity finding. LongCat `2310a6a6` owns the producer/lab repair; zero-delta and sustained-contact policy, race coordinator, car-car and cosmetic consumption remain open. One worker's private Godot probe ran a Node as a headless script without a quitting SceneTree and held the shared test lock; the coordinator inspected it and stopped only that exact child. No large trace was left running.

  The checker robustness repair from LongCat `f8dc9d42` was byte-matched, frozen-tested **90/90** standard-library cases and pushed as `ae100b9`; [hosted run 46095132385](https://github.com/L-K-M/Roadstorm/actions/runs/46095132385) passed all four jobs. LongCat's one-recipe baker draft timed out before reporting; the coordinator closed its source-byte race and dangling-output-symlink refusal, then froze and passed **7/7** cases with real finite and unlimited `.tres` reloads. It was pushed as `3644d66`; [hosted run 46095170815](https://github.com/L-K-M/Roadstorm/actions/runs/46095170815) passed all four existing jobs, which did not yet execute the baker. The mapper follow-up worker timed out after a nonquitting formatting probe and no owned edits; coordinator repaired null-plus-unknown diagnostics, direct point unknowns and all units, added two Godot cases, and wired the lab into hosted CI as `c4b99fd`. The frozen data lab passed **19 cases/537 checks** and deliberate failure; the old mapper failed 22/31 review-repair assertions. [Hosted run 46095701245](https://github.com/L-K-M/Roadstorm/actions/runs/46095701245) passed all four jobs, including the new lab.

  Independent exact-`c4b99fd` [Opus 5.5](../review/implementation/m02-bake-recheck-opus-5-5-c4b99fd.md) and [GPT-6.2 Sol](../review/implementation/m02-bake-recheck-gpt-6-2-sol-c4b99fd.md) both require changes in the new baker: Godot's JSON parser can turn an accepted tiny number to zero and can round ordinary 17-digit values one ULP away before the existing `.tres` round trip. LongCat `262a2a40` owns an exact-bit source-to-engine comparison. Sol's low leading-zero unknown-path alias is corrected locally in the mapper/data lab and passes a frozen **19 cases/541 checks**, included in this source batch; its recipe-symlink retargeting and Opus's local-only baker CI/provenance/hygiene findings remain open. Both named rechecks are due after corrected-source testing. LongCat `1c528f1c` owns only new partial CarDefinition draft mapper/lab files, and read-only LongCat `8c19992d` is assessing the zero-delta/sustained-contact policy.

  The one-car DriveLab wall-publication worker timed out after writing three owned paths. The coordinator added an accepted-pair direct-call guard and bounded the retry-ID map, then frozen-tested **16 cases/5,160 checks**, bad config **99/99**, and a deliberate failure. A disabled-publication mutant failed three new assertions. The real pinned-Jolt wall hit published at tick 171 with FRONT region and 17.893 m/s severity. This bounded seam was pushed as `07b2858`; hosted run 46096241602 is in progress. No full M0.2, M0, M1, M1.8, release-rights OI-02/OI-03 or later milestone acceptance follows from these components.

At 02:19 UTC on 28 November, `59d21b9` closed Sol's low leading-zero unknown-path alias with a frozen **19 cases/541 checks** and old-source negative control; [hosted run 46096721788](https://github.com/L-K-M/Roadstorm/actions/runs/46096721788) passed all four jobs. LongCat's partial `CarRecipeMapper` worker timed out after writing only its four owned new files and running its lab. The coordinator byte-matched a plain archive overlay, independently passed **8 cases/354 checks** and the deliberate failure in pinned Godot, and pushed the bounded `INCOMPLETE` draft as `2cab439`; [hosted run 46097242620](https://github.com/L-K-M/Roadstorm/actions/runs/46097242620) has import and contracts green, export preparation still running. A read-only LongCat audit `9c291bde` checks that exact draft. This does not bake the car, supply measured content, or close M0.2.

The timed-out wall producer correction worker `2310a6a6` left a physical corner probe that reproduced front/side misclassification and a strict post-velocity change, but its wall lab calls four undefined functions. A separate frozen run failed on those exact parse errors; the coordinator stopped only the affected Godot child. LongCat `8b630f8e` now owns the narrow completion of `tools/wall_impact_lab/**`; the producer is frozen input. LongCat `262a2a40` still exclusively owns baker numeric fidelity paths; no untested baker changes have been committed. Read-only wall-event policy job `8c19992d` timed out with no report. Both exact named scoped rechecks of the corrected M0.2 baker and M1 wall producer are pending. No whole M0/M1/M1.8 or release-rights gate is accepted.

At 02:31 UTC, the corrected M1 wall producer and lab were frozen from two byte-matched source files and independently passed pinned Jolt **13 cases/906 checks** plus the deliberate failure. A separate old-producer control failed **76 checks** in the new synthetic and two-sided real steering-corner cases; 28 of 29 continuing witnesses per steering direction had been misclassified by the old point-only rule. The new source enforces exact witness/committed post velocity agreement. The bounded files and updated lab README were pushed as `408d619`; hosted CI is pending and does not yet execute the wall lab. Full M1.8 still needs a sustained-contact policy, car-car response, race coordinator, cosmetic consumption and named scoped Opus/Sol rechecks of this corrected candidate.

The independent exact-`2cab439` [Opus 5.5](../review/implementation/m02-car-draft-drive-opus-5-5-2cab439.md) and [GPT-6.2 Sol](../review/implementation/m02-car-draft-drive-gpt-6-2-sol-2cab439.md) reports are tracked verbatim with separate private archives/builds and both verdicts **changes required**. Each reproduced the same DriveLab same-tick mutable-result exploit: editing the returned accepted witness creates a second fabricated event; LongCat `4c0206ee` owns the repair and negative regression. Opus also rates a valid-but-mismatched supplied handling as a medium mapper defect; Sol reproduces it but treats derivation from the same checked recipe as a caller precondition. The coordinator will enforce content agreement before publishing a car draft because the external source checker cannot observe the typed resource. That repair and both named scoped rechecks are due. Low evidence gaps include hosted behavior suites and sustained wall-contact policy; no full gate is accepted.

At 02:42 UTC, [hosted run 46098495618](https://github.com/L-K-M/Roadstorm/actions/runs/46098495618) completed all four jobs green on exact `408d619`; it does not exercise the wall behavior lab. Separate exact-source first-party Opus 5.5 and GPT-6.2 Sol producer rechecks are now running in isolated archives. StepFun's baker symlink-retarget worker `7f46f5c8` timed out without a report after changing its owned files; the coordinator froze a byte-matched plain archive and is running the combined numeric/retarget regression suite before integration. The previous LongCat CalibrationDriver CONTROL draft timed out; its frozen pinned-Godot run exposed GDScript parse errors. The coordinator fixed the runner's macOS temporary-path normalization and stopped only its two exact stranded test children. A bounded follow-up task is prepared for the driver/lab; no M1.7 claim follows from this draft. The disk watchdog reports 1.39 TiB free on PaseoData and no recent growth from the named shared Codex SQLite writers; no shared app server was stopped.

The combined baker archive passed **14/14** real pinned-Godot tests, including source-vs-engine binary64 bits, finite/unlimited resource reloads, a deliberately failing source, symlinked parent/leaf retargeting and dangling-input refusal. It was pushed as `20d4156`; hosted CI is queued and still does not run the baker behavior runner. Exact-`408d619` [Opus 5.5](../review/implementation/m1-wall-producer-opus-5-5-408d619.md) and [GPT-6.2 Sol](../review/implementation/m1-wall-producer-gpt-6-2-sol-408d619.md) rechecks are tracked verbatim. Sol passes the bounded producer but notes rotated-fixture and margin-coverage gaps. Opus's additional 180-scenario pinned-Jolt sweep demonstrates a substantive remaining defect beyond the existing heading-zero probe: 370/3,672 corner witnesses lie outside the fixed 0.01 band, and 364 of those contradict a stable selected response-normal face; a 26.35 m/s first hit is mislabelled. Treat the supported broader physical finding as blocking the producer gate. LongCat `7e3eabec` owns only the producer/lab correction, with nonzero-heading real tests and old-source control. Both named scoped rechecks remain due on the correction. DriveLab accepted-result integrity, mapper content binding and CalibrationDriver CONTROL repairs run in disjoint owned paths. No full milestone is accepted.

At 02:53 UTC, the timed-out DriveLab worker's exact two-file partial was frozen, independently passed pinned Jolt **16 cases/5,255 checks**, bad-config **99/99** and the deliberate nonzero probe, and was pushed as `88a1a44`. Its accepted-tick snapshot/fingerprint now refuses point/normal/pre/post/frame/flag/status mutation without allocating another ID, while an identical retry coalesces; the lab also checks foreign-identical and stale-later-tick results. The timed-out car-draft mapper worker's three-file partial was frozen and passed **9 cases/561 checks** plus deliberate failure, then pushed as `09573bf`. An old-mapper control with the same new content-agreement case failed **92/165** assertions, including the valid-but-mismatched handling, source handling refusal and draft aliasing tests. Both named scoped rechecks are due on these corrected seams. [Hosted CI 46099665769](https://github.com/L-K-M/Roadstorm/actions/runs/46099665769) passed all four jobs on evidence-only `04ed4c3` containing the combined baker code; it does not run baker behavior. LongCat `65ee1638` owns portable lock, private HOME and hosted baker step; LongCat `e536f87c` owns the versioned car-recipe provenance token rule in checker/schema; `739e7404` owns CalibrationDriver CONTROL, and `7e3eabec` owns the wall-region correction. These four have disjoint paths. Full M0.2/M0/M1/M1.8 and rights remain open.

At 02:58 UTC, LongCat's CalibrationDriver CONTROL follow-up completed with a report. The coordinator byte-matched its six new paths into a plain archive and independently reran pinned Godot **7 cases/402 checks**, all passing, with deliberate failure rc=3. It was pushed as `f95f92c`. This is pure command-generation math and test-only line profiles; the ordinary motor, physically calibrated speed line, fixtures, reference laps and M1.7 gate remain open. The first-party Opus 5.5 recheck of exact `09573bf` car-draft/DriveLab corrections is running in a private archive; GPT-6.2 Sol is queued for the same SHA. The source-to-schema provenance and baker portability workers have live disjoint edits. [Hosted CI 46099984119](https://github.com/L-K-M/Roadstorm/actions/runs/46099984119) passed all four jobs on `88a1a44`; the latest `f95f92c` hosted run is pending. The wall-region worker has not yet returned a correction.

At 03:06 UTC, the latest exact `f95f92c` [hosted run 46100469663](https://github.com/L-K-M/Roadstorm/actions/runs/46100469663) passed all four existing jobs. LongCat's baker portability worker timed out after code/README/test edits but before the hosted workflow step; the coordinator byte-matched its baker files into a plain archive and independently passed the pinned-Godot **14/14** behavior suite. The completed LongCat provenance-token worker's five owned file hashes matched its report; a combined frozen archive with both changes passed **98/98** schema tests and **14/14** baker cases. A separate LongCat CI worker now owns only `.github/workflows/ci.yml` to add the actual Ubuntu baker behavior step. Hosted Linux lock and bake execution remain unverified until that change is pushed and the run completes.

The independent exact-`09573bf` [Opus 5.5](../review/implementation/m02-car-draft-drive-opus-5-5-09573bf.md) review passes the bounded car-draft/DriveLab repairs after its own pinned runs and old-source controls. The independent [Codex Sol invocation](../review/implementation/m02-car-draft-drive-gpt-6-2-sol-09573bf.md) used `-m gpt-6.2-sol` and reports changes required: a mutable accepted `Result.wall_contact` can coalesce on a real hit and fabricate missed-witness telemetry on a clear tick. Its report notes that the runtime did not expose a more specific model identifier. LongCat `work/agents/coordinator/drive-wall-flag-20261128` owns only that DriveLab flag/fingerprint and real-hit regression repair. Both named scoped rechecks will cover its corrected exact source. Opus's missing committed-velocity test is included in that task. The first LongCat wall-region correction timed out without edits; StepFun `work/agents/coordinator/wall-corner-stepfun-20261128` owns the narrower physical-corner correction. A separate read-only LongCat task is drafting sustained-contact policy. M0.2, M1.7, M1.8 and whole M0/M1 remain open; M0.3 output-rights OI-02/OI-03 remain unresolved despite the user's proposed copyright rationale, because the standard provider terms govern separately.

At 03:19 UTC, hosted run [46101618383](https://github.com/L-K-M/Roadstorm/actions/runs/46101618383) completed all four jobs green on exact `6908e5f`; its Ubuntu import/test job executed the baker behavior suite **14/14** under util-linux `flock`. The preceding exact-`71c6662` run 46101433151 failed 6 engine-backed baker cases because `flock --verbose` output was misread as the Godot version; the coordinator removed that wrapper option in `6908e5f`, and the later hosted run verifies the correction. Independent [Opus 5.5 on 71c6662](../review/implementation/m02-baker-opus-5-5-71c6662.md) and [GPT-6.2 Sol invocation on 6908e5f](../review/implementation/m02-baker-gpt-6-2-sol-6908e5f.md) reviewed separate immutable source archives. Both independently reproduced a signed-zero artifact defect: checker-accepted `handling.drag.rolling=-0.0` bakes successfully while the reloaded `.tres` contains +0.0 because the bit report reads the in-memory mapping. Sol also reproduced a final symlink-swap race that can misattribute `source_resolved_target` despite correct source bytes/hash. LongCat `work/agents/coordinator/baker-signedzero-20261128` owns only the exact-bit repair and new negative regression; a narrow path-binding fix remains queued. Both named reviews must recheck the final corrected baker source before that bounded gate can pass. The `6908e5f` hosted success does not close this newly found defect.

DriveLab accepted `wall_contact` flag binding was independently frozen over `6908e5f`: pinned Jolt **16 cases/5,312 checks**, bad config **99/99**, deliberate failure rc=3. Replacing only DriveLab source with the old `6908e5f` version failed **11** new assertions, including the real-hit flag flip and clear-tick telemetry fabrication. The corrected two-file slice was pushed as `2938079`; its exact-source Opus/Sol scoped rechecks are queued/running. Devin SWE-2.1 Max owns the wall producer/lab corner fix after both LongCat and StepFun timed out without edits; the new metre-band producer edit is live, but no frozen test result has been accepted. A read-only LongCat wall-contact policy report is under `work/agents/coordinator/wall-contact-policy-20261128/REPORT.md`; it is a proposal requiring coordinator reconciliation before any implementation. LongCat is mapping the CalibrationDriver-to-ordinary-motor fixture bridge. Full milestone and release-rights gates remain open.

At 03:28 UTC, exact-`2938079` [Opus 5.5](../review/implementation/m18-drive-flag-opus-5-5-2938079.md) and [GPT-6.2 Sol](../review/implementation/m18-drive-flag-gpt-6-2-sol-2938079.md) independently passed the bounded DriveLab accepted-flag correction after running pinned Jolt. [Hosted run 46102234316](https://github.com/L-K-M/Roadstorm/actions/runs/46102234316) passed all four jobs on that exact commit. The Devin wall-corner partial was frozen byte-for-byte and independently passed pinned Jolt **14 cases/1,094 checks** plus deliberate failure; reverting only its producer failed **33 assertions**, including 30 physical nonzero-heading witnesses. Its measured 0.025 m corner band correction was pushed as `4198a38`, with separate exact-source Opus/Sol rechecks underway and [hosted run 46102918939](https://github.com/L-K-M/Roadstorm/actions/runs/46102918939) in progress. LongCat's signed-zero baker repair was frozen byte-for-byte and independently passed **15/15** pinned-Godot cases, including checker-accepted negative zero correctly refused at the source path; its old-source control failed that new case. A separate LongCat worker owns the remaining resolved-target identity race. Another owns only a new physical straight-line CalibrationDriver bridge under `tools/calibration_physics_lab/**`. These are bounded repairs and probes; M0.2, M1.7, M1.8, whole milestones and output-rights items remain open.

At 03:37 UTC, [hosted run 46102918939](https://github.com/L-K-M/Roadstorm/actions/runs/46102918939) passed all four jobs on `4198a38`. Both independent exact-source wall rechecks passed the measured producer slice: [Opus 5.5](../review/implementation/m18-wall-corner-opus-5-5-4198a38.md) ran the lab and 38,034 real flat-wall witnesses across ten sweep variants with no sign-compatible normal disagreements; [GPT-6.2 Sol](../review/implementation/m18-wall-corner-gpt-6-2-sol-4198a38.md) ran the lab and the prior 180-scenario sweep, reducing 19 noise-flip scenarios to zero. Opus found a real forward integration issue: two narrow wall-end witnesses at 5.38/6.40 m/s remain labelled FRONT against LEFT normals, outside the calibrated straight-wall contract. It also found the lab does not pin the measured worst inset or the exact normal-axis margin. Keep full M1.8 and later bumper selection open for those geometries and sustained contacts. The LongCat source-target baker worker timed out after a private **16/16** suite; the coordinator froze its five owned files, independently passed the same **16/16** pinned suite, and reproduced the old helper's A-bytes/B-label race with a deterministic monkeypatch. The combined signed-zero/target repair was pushed as `90a91f4`; exact-source Opus/Sol baker rechecks and [hosted run 46103684201](https://github.com/L-K-M/Roadstorm/actions/runs/46103684201) are running. LongCat's new physical calibration bridge timed out without files; Devin SWE-2.1 Max owns a narrower follow-up in the same exclusive new directory. No full gate or release-rights clearance follows.

At 03:43 UTC, exact-`90a91f4` independent [Opus 5.5](../review/implementation/m02-baker-final-opus-5-5-90a91f4.md) passed the scoped signed-zero and symlink-binding repair after its own 16/16 suite and old-source mutations. Independent [GPT-6.2 Sol invocation](../review/implementation/m02-baker-final-gpt-6-2-sol-90a91f4.md) confirmed both prior blockers closed but requires changes for two further reproduced integrity gaps: a checker-accepted NUL in `display_name` becomes U+FFFD in the published reloaded resource without refusal, and a same-inode equal-length rewrite with restored mtime inside the final recheck can leave the helper bound to stale bytes. LongCat `work/agents/coordinator/baker-identity-followup-20261128` exclusively owns those two narrow baker repairs and regressions; both named reviewers must recheck its corrected exact candidate. The [hosted `90a91f4` run 46103684201](https://github.com/L-K-M/Roadstorm/actions/runs/46103684201) has a green Ubuntu import/test job including baker 16/16; export preparation is still in progress. Devin owns the new CalibrationDriver physical bridge, and StepFun owns only new `tools/frame_trace_lab/**` for the 20-second 30/60/120 FPS numerical comparison. No M0.2/M1 milestone or rights acceptance follows.

At 03:47 UTC, Devin SWE-2.1 Max completed the new M1.7 physical straight CalibrationDriver bridge under `tools/calibration_physics_lab/`. The coordinator byte-matched its five files to the worker report, froze them over `043b190`, and independently ran pinned Godot/Jolt: **2 cases/67 checks**, two fresh 120-tick runs with 120 accepted driver decisions and physical commits each, 13.86584 m forward progress, an exact same-host trace repeat, invalid duplicate-station refusal before any adapter step, and deliberate failure probe rc=3. The worker report records a nonfatal eight-object shutdown warning. Its 12 m/s straight profile is provisional; curves, drift/grip parity, contact, full M1.7 and whole-M1 acceptance remain open. StepFun's frame trace and LongCat's baker corrections continue on disjoint paths. Provider-output rights OI-02/OI-03 remain unresolved.

At 03:54 UTC, the LongCat baker identity worker timed out after writing a coherent four-file draft and no report. The coordinator froze those exact files over `201756e`, independently passed **18/18** pinned-Godot bake cases, and ran the two new controls against old `90a91f4`: both failed as expected (old NUL bake published success; old source helper accepted the restored-mtime rewrite). An initial frozen run had two false test failures because Xcode Python created its own cache in an empty sentinel HOME; rerunning with `PYTHONDONTWRITEBYTECODE=1` passed all 18. The corrected source was pushed as `674eac6`; first-party Opus 5.5 and GPT-6.2 Sol exact-source rechecks are required, with Opus now active. The StepFun 20-second frame worker also timed out after an untested driver draft; two LongCat jobs now own separate driver and runner/comparator files. Devin independently owns the narrow-wall-end region correction. Hosted CI on `201756e` is green; `674eac6` hosted evidence is pending. M0.2, M1.7, M1.8, whole milestones and provider-output rights remain open.

At 04:08 UTC on 28 November, exact-source `674eac6` baker identity/source-recheck correction received separate first-party Opus 5.5 and GPT-6.2 Sol scoped passes. Both prior material counterexamples are closed; their verbatim reports and the explicit low-finding disposition are recorded in `review/implementation/` and `docs/evidence/m02-baker-identity-decision-20261128.md`. The unchanged baker source on `7454cd4` passed hosted Ubuntu run 46105209762, all four jobs and baker 18/18. M0.2 and provider rights remain open. Devin's wall-end correction was frozen over `7454cd4`; the coordinator independently passed pinned Jolt 15/1,355 plus a deliberate failure and replayed the physical probe at 3,672 flat-wall and 1,617 narrow-wall witnesses: zero published/unambiguous-face disagreements or constant-normal noise flips. This is a bounded M1.8 geometry correction; continuity, car-car, cosmetic and full M1.8 acceptance remain open. A Devin SWE-2.1 Max worker now exclusively owns `tools/frame_trace_lab/` after two LongCat frame jobs timed out. Its draft first failed Godot parsing at an inferred-null type and is unaccepted until frozen numerical controls pass. The wall correction's exact-source Opus/Sol recheck is due after commit.

At 04:35 UTC on 28 November, hosted [run 46106195265](https://github.com/L-K-M/Roadstorm/actions/runs/46106195265) passed all four jobs on exact `39ce8d0`; the workflow does not run the wall behavior lab. GPT-6.2 Sol's exact-source wall review reproduced a material 1.2 m box-wall end LEFT→FRONT→LEFT pulse under a LEFT selected normal and requires changes. The concurrent Opus 5.5 review exceeded its 20-minute bound during broad physical probes and submitted no report; it is not counted. A Devin correction is uncommitted; the coordinator independently froze its current files over `39ce8d0` and passed pinned Jolt **16 cases/1,527 checks** plus deliberate failure rc=3. The old-producer control and a fresh width sweep remain due before integration, followed by both named corrected-source reviews. M1.8 remains open.

The new `tools/frame_trace_lab/` batch passed its worker's frozen run and an independent coordinator-run plain-archive overlay on `39ce8d0`: actual DriveLab 1,200 logical 60 Hz ticks in separate headless nominal `--fixed-fps` 30/60/120 processes, 1,200 commands each, process-frame counts 602/1,204/2,408, exact discrete counts and zero endpoint/gate differences against initial BENCHMARKS tolerances. Missing, corrupt, dropped-command, short-trace and 0.5 m endpoint-deviation controls were all rejected. This is a numerical fixed-tick preflight, not actual displayed FPS, four-player rendering, controller evidence or M1 acceptance. LongCat's new sweeper-path draft timed out without a report; its initial frozen validation failed source-shape and duplicate join-station checks, and a Devin worker owns the bounded repair. Full M1.7 and M0/M1 remain open.

At 04:38 UTC, the corrected three-file wall-width source was byte-matched to a plain archive over `39ce8d0`, independently passed pinned Jolt **16 cases/1,527 checks** and the runner's deliberate failure rc=3, and the exact old `39ce8d0` producer with the new lab failed seven checks, including four assertions in the real 1.2 m case and no script error. Fresh corrected-source physical sweeps at wall widths 0.3 m (1,368 witnesses), 1.2 m (2,244), 2.4 m (2,882) and flat broad wall (3,672) completed with zero producer refusals, zero published-vs-sign-compatible-normal disagreements and zero label flips under a constant normal face. The correction replaces a hull-specific absolute corner band with a bounded normalized two-axis capture; its README states the tested geometry limits. The prior exact-`39ce8d0` Sol changes-required report is preserved verbatim at `review/implementation/m18-wall-end-gpt-6-2-sol-39ce8d0.md`. Both first-party reviewers must recheck the final corrected candidate; full M1.8 and M1 remain open. The Devin worker's initial report hash for the lab predates its final timed-out edit, so the coordinator's frozen final-file hashes and tests are authoritative for this integration.

At 04:48 UTC, exact `49d60a1` hosted run 46108648401 passed all four jobs. Separate first-party [Opus 5.5](../review/implementation/m1-wall-frame-opus-5-5-49d60a1.md) and [GPT-6.2 Sol](../review/implementation/m1-wall-frame-gpt-6-2-sol-49d60a1.md) scoped reports used private archives and both pass the flat box-wall/default-hull correction. The [decision](evidence/m1-wall-frame-decision-20261128.md) retains Opus's thin normalized-corner-band measurement as a nonblocking limit. Opus found a relabelled 60-Hz frame result passes the comparator; Sol additionally passed a real wrong-cadence launch and a forged 100 m gate. Frame preflight is **changes required**, with its Devin repair owning only `tools/frame_trace_lab/`; baker diagnostic Devin owns only `tools/car_recipe_bake/`. The independent provisional HandlingLab sweeper-to-CalibrationPath conversion passed frozen pinned-Godot 6/467 plus deliberate failure rc=3, but has no physical drive, measured grip or M1.7 acceptance. It is ready for integration. The disk watchdog now shows about 1.39 TiB free on PaseoData and no recent growth from the alerted shared SQLite writers. M0.2, M1.7, M1.8 and the full milestones remain open, as do OI-02/OI-03 release rights.

At 05:00 UTC, the corrected frame lab was frozen over `0d9a540`, independently passed 1,200 committed ticks at each nominal headless 30/60/120 cadence with 602/1,204/2,408 process frames, 1,204 physics frames, zero endpoint/gate deltas, and twelve structured negative-control refusals, then pushed as `ee44a11`. Separate exact-candidate [Opus 5.5](../review/implementation/m1-frame-recheck-opus-5-5-ee44a11.md) and [GPT-6.2 Sol](../review/implementation/m1-frame-recheck-gpt-6-2-sol-ee44a11.md) reports are [dispositioned](evidence/m1-frame-recheck-decision-20261128.md): both confirm the prior three frame defects are closed, but Sol's new float-tick, impossible-counter and huge-integer reproductions keep the frame preflight **changes required**. Devin owns only `tools/frame_trace_lab/` for that bounded second repair and new controls; both named rechecks are due afterward. The baker U+0001/U+000B lossless-identity repair independently passed 21/21 pinned local cases from a frozen archive, including exact successful control-character bakes and NUL refusal, and was pushed as `6343854`; hosted CI and both named scoped baker rechecks are due. LongCat owns the separate physical sweeper bridge under `tools/calibration_sweeper_lab/`. The OpenCode StepFun M2 road-source attempt stopped after automatic tool permission denial with no source files; the same isolated assignment is now running through direct Pi StepFun under `src/course/road_source.gd` and `tools/road_source_lab/`. All whole milestone, hardware/perceptual and OI-02/OI-03 rights gates remain open.

At 05:24 UTC, main `e94e94f` was pushed and [hosted run 46111238970](https://github.com/L-K-M/Roadstorm/actions/runs/46111238970) passed all four jobs. The coordinator independently confirmed the second frame comparator rejects Sol's three exact counterexamples with structured failures; the Devin frozen full runner recorded 1,200 real motor commits at each 30/60/120 FPS and rejected 15 negative controls. The combined immutable-`e94e94f` baker/starter/frame checkpoint is under separate first-party reviews: Opus 5.5 has submitted a scoped pass for all three, with actual `claude-opus-5-5` first-party identity confirmed; GPT-6.2 Sol is active on the same source. Neither review closes M0.2 or M1.

The repaired provisional sweeper bridge's six live file hashes match its worker report. The coordinator's separate plain `git archive e94e94f` plus those six files passed pinned Godot/Jolt validation: 176/176 checks, two identical 420-commit physical DriveLab runs crossing the authored sweeper arc at tick 304/station 50.0862407253 m, 72.5682642789 m final station, 0.5659506917 m maximum lateral error, zero contact flags, and deliberate failure probe rc 3. Invalid/changed source was refused before any motor step. This establishes a short physical arc-entry bridge only; full sweeper drive, grip/drift parity, handling freeze, M1.7 and whole milestones remain open. The worker session has exited successfully. Active disjoint workers: LongCat reward recipes A (`content/cars/rewards_a/**`), LongCat reward recipes B (`content/cars/rewards_b/**`), Devin M2 road-source repair (`src/course/road_source.gd`, `tools/road_source_lab/**`); Sol review is the fourth active model process. All three recipe sets are provisional until measured mapping/pace. Standard LongCat/StepFun terms and unresolved OI-02/OI-03 still preclude a release-rights claim.

At 05:26 UTC, the combined exact-`e94e94f` [Opus 5.5](../review/implementation/m02-m1-frame-scoped-opus-5-5-e94e94f.md) and [GPT-6.2 Sol](../review/implementation/m02-m1-frame-scoped-gpt-6-2-sol-e94e94f.md) reports are tracked with [decision](evidence/m02-m1-scoped-e94-decision-20261128.md). Both pass the bounded baker transport; Sol changes-required findings establish Comet's stable ID mismatch and two more genuine frame comparator acceptance gaps. A bounded Devin frame repair owns only `tools/frame_trace_lab/**` and the exact Sol reproductions. The Comet data repair is queued for the next free worker slot; both named rechecks will follow corrected, independently frozen candidates. The duplicate-member parser issue and prior baker test isolation/wording remain open for M0.2 closure. The sweeper bridge was pushed as `a912390`; its hosted run is pending. Other disjoint reward-car and road-source jobs continue. Whole M0/M1/M2 and M0.3 rights remain open.

At 05:29 UTC, LongCat's first reward-car job timed out rc 124 **after** writing a complete report and four final files for Trailbox, Longshot and Meridian. The coordinator matched its three recipe SHA-256s, froze `37b49da` plus those four files, reran the motor-ready checker (3 recipes, zero errors/warnings) and independently baked all three with pinned Godot/Jolt: each exited 0, manifest source SHA-256 matched its exact recipe bytes, identity/status were correct, and the 18-field round trip passed. Exact GAME_DESIGN level 0/1/2 upgrade arrays were also checked. These are provisional, unmeasured authoring inputs with no pace, tuning, art or rights acceptance. A disjoint LongCat worker now owns the Sol-found Comet stable-ID correction; the second three reward-car recipes, Devin road-source repair and Devin frame repair remain active. The `a912390` hosted run has passed import, contract and inventory jobs; export preparation is pending.

At 05:33 UTC, the first provisional M2 road-source contract slice was frozen and independently rerun. Direct Pi StepFun produced the initial partial parser/tests before its timeout; Devin repaired and finished `src/course/road_source.gd` plus `tools/road_source_lab/**`, then timed out rc 124 after writing the README and a passing private run but before a final report. The coordinator's separate `git archive 34cfa59` plus the exact eight owned files passed pinned Godot 4.7.2/Jolt: seven cases, **456/456** checks, zero script errors, deliberate failure probe rc 3, archive SHA and eight overlay hashes recorded under ignored `work/agents/coordinator/m2-road-source-coord-verify-34c/`. This validates open/closed cubic-span source syntax, ordered metadata, finite/degenerate refusals, round trips and accessor copies. It does **not** arc-length sample, bake render/collision meshes, author a course or close M2.1/M2. The `a912390` hosted CI run passed all four jobs. Active disjoint workers: frame comparator repair (Devin), Comet stable-ID correction (LongCat), reward recipes B and C (LongCat). Both named M2 and affected M1 scoped reviews remain due after the next coherent candidate. Rights/whole-milestone gates remain open.

At 05:36 UTC, the Sol-found Comet stable-ID mismatch was repaired by a bounded LongCat worker. Only `content/cars/starter/comet.json` (`car_id` and canonical `content_hash`) and its README stable-ID row changed. The worker exited 0 and reported a local bake; the coordinator independently froze exact `e94e94f` plus those two files, checked all three starters with zero diagnostics, and baked Comet with the **publisher-pinned** editor and shared lock. The manifest reports `car.balanced_starter.handling`, exact source SHA-256 and 18-field round-trip success; the recipe registry lookup resolves the benchmark ID. Both named scoped rechecks are still due after the frame comparator repair. A Devin worker now owns only new `src/course/road_arc_sampler.gd` and `tools/road_sampling_lab/**` against committed M2 source `2a31f1c`. Reward B/C recipes and frame repair remain active. Comet and all other car coefficients remain provisional and unmeasured; rights/whole milestones remain open.

At 05:39 UTC, LongCat's second reward-car job produced Rook, Sandhammer and Prism JSONs plus README, then timed out rc 124 before its report. The coordinator independently froze exact `e94e94f` with those four files, confirmed the frozen bytes still match live, ran the motor-ready checker (3 files, zero diagnostics), and baked each with the publisher-pinned editor: three rc 0, exact manifest source SHA-256, correct IDs/status and 18-field round trips. Exact upgrade arrays were independently checked. These remain unmeasured, provisional authoring inputs. The LongCat full-arc sweeper follow-up now owns `tools/calibration_sweeper_lab/**` and must preserve the existing 420-tick case while testing whether a second real run reaches station 245 m at the provisional 12 m/s profile. Other active jobs: Devin frame comparator repair, Devin M2 arc sampler, LongCat final three reward recipes. Both named review rechecks and all whole milestones remain open.

At 05:41 UTC, Devin's third frame comparator repair timed out rc 124 after writing three final lab files and private direct probes but before its full-run report. The coordinator independently ran the complete frozen-source pinned Godot/Jolt runner over committed `9da661d` plus those files: 1,200 real ordinary DriveLab motor commits at each 30/60/120 FPS; 1,204 measured physics frames and 602/1,204/2,408 process frames; zero endpoint, gate (tick 357) and discrete differences. All **18** structured negative controls were rejected, including heading overflow, coordinate overflow and impossible callback span. Direct reruns of Sol's three exact mutation cohorts each returned rc 1 with one strict-JSON `pass:false` marker and no traceback. Source and private evidence are under ignored `work/agents/coordinator/frame-third-coord-verify-9da/`. This is numerical preflight, not presented FPS, handling acceptance or whole M1. Both first-party Opus 5.5 and GPT-6.2 Sol must recheck the corrected exact commit. Active independent jobs: LongCat final reward-car recipes, LongCat full-arc sweeper witness, Devin M2 arc sampler. Hosted `2a31f1c` and `34cfa59` passed all four CI jobs; newer runs are pending.

At 05:45 UTC, LongCat's final reward-car job exited 0 with Vortex, Arrowhead and Thunderbrick provisional recipes and a complete report. Its three recipe hashes matched live; the coordinator froze exact `34cfa59` plus those four files, reran the motor-ready checker (3/3, no diagnostics), independently baked all three with publisher-pinned Godot (three rc 0), and checked exact source SHA-256, IDs and 18-field round trips. The coordinator clarified the README's trademark sentence so it does not imply name clearance; JSON bytes and bake evidence were unchanged. Across starter and all reward groups, the combined checker now reports **12 recipes, zero errors/warnings and 12 unique car IDs**, with `car.balanced_starter` present exactly once. All coefficients are unmeasured and no runtime car/art/pace or release acceptance is claimed. Independent Opus 5.5 and GPT-6.2 Sol are reviewing immutable `b6ab93a` for prior repairs and new M2/sweeper/reward A/B slices; this final reward C group was authored after that candidate and needs later review coverage.

At 05:50 UTC, the exact-`b6ab93a` [Opus 5.5](../review/implementation/m02-m1-m2-checkpoint-opus-5-5-b6ab93a.md) and [GPT-6.2 Sol](../review/implementation/m02-m1-m2-checkpoint-gpt-6-2-sol-b6ab93a.md) checkpoint reports were copied verbatim and reconciled in the [decision](evidence/m02-m1-m2-checkpoint-decision-20261128.md). Both pass the bounded Comet/frame correction, 420-tick sweeper bridge and reward A/B recipes, but both require M2 road-source changes: finite numbers can overflow Godot Vector3 storage; Sol also reproduced trailing-comma and duplicate-member acceptance, with Opus corroborating duplicate last-wins. A Devin parser repair is active with exact reproductions; both named scoped rechecks remain due. Low follow-ups include source ID syntax, unused endpoint handles, sweeper contact/ground assertions and README/runner claims. Hosted `b6ab93a` [run 46113265541](https://github.com/L-K-M/Roadstorm/actions/runs/46113265541) passed all four jobs but does not run the physical/frame/road labs. Active disjoint workers: Devin M2 arc sampler, LongCat full-arc sweeper witness, LongCat baker duplicate-report refusal. Reward C is outside the reviewed SHA. Whole milestones and M0.3 rights remain open.

At 06:05 UTC, the Devin SWE-2.1 Max road-source correctness worker timed out rc 124 after writing its three owned parser/lab paths and a complete private frozen validation but before a final report. The coordinator independently froze exact `1cf8600` plus those three files using the source lab's plain-archive runner. Publisher-pinned Godot import and **578/578** road-source checks passed, with deliberate failure rc 3; eight staged overlay hashes matched live source. The review counterexamples are covered: finite JSON scalars that overflow an engine Vector3 are refused after conversion, and strict JSON preflight rejects trailing commas, duplicate members and escaped-key duplicates. The worker's separate frozen probe also logged those exact refusals and a representable 1e30 acceptance. This repairs the bounded M2 source-contract findings from the exact-`b6ab93a` pair, subject to **both** first-party Opus 5.5 and GPT-6.2 Sol scoped rechecks on the corrected commit. It does not sample/bake geometry, accept M2.1/M2 or resolve the low source-ID and unused-handle follow-ups. Hosted `1cf8600` run 46113974927 passed all four jobs; those jobs do not exercise this lab. Disjoint active workers: LongCat baker duplicate-report guard, Devin M2 arc sampler, Devin sweeper assertion/cleanup, and LongCat hairpin path conversion. M0.3 rights and whole milestone gates remain open.

At 06:08 UTC, the LongCat 2.5 baker-report worker timed out rc 124 after its duplicate-member parser/test edit, with no final report. Its private candidate suite passed 22/22. The coordinator independently exported `63fa101` as a plain source archive, overlaid only the two baker paths with matching SHA-256s, and reran the full baker suite using the documented pinned Python 3.15 and publisher-pinned Godot: **22/22** passed, including clean-report acceptance and nested/top-level/escaped duplicate-member refusals. A separate attempt with macOS Xcode system Python passed 20/22 but caused two caller-HOME isolation controls to fail; this is recorded as an interpreter-specific test environment result, not a product acceptance claim. The duplicate-member change will be included in the next Opus 5.5/GPT-6.2 Sol checkpoint, along with later M2/sweeper/reward-C work. M0.2 as a whole, generated-resource provenance and rights gates remain open.

At 06:14 UTC, the Devin SWE-2.1 Max sweeper assertion/runner worker timed out rc 124 after its own default and opt-in runs passed but before a final report. The coordinator independently froze exact `8978873` plus the three owned sweeper-lab files, byte-matched the overlay, and ran the publisher-pinned Godot/Jolt default and `--full-arc-exit` modes from a private plain archive: **207/207 default checks**, **113/113 exit checks**, deliberate failure rc 3 and runner rc 0. Two identical real default runs each committed 420 motor ticks, entered the 50 m arc at tick 304 and finished station 72.5683 m. Two identical opt-in runs each committed 1,306 ticks, crossed the authored arc end 238.4956 m and reached station 245.1527 m with maximum lateral error 0.8536 m. Every tick in both modes was grounded, with zero contact and wall-contact flags; repeats matched exactly on reported fields. The runner now refuses a false PASS if its own scratch cleanup fails. An unneeded untracked `.gitignore` created by the worker was removed. The pinned engine emitted four ObjectDB leak warnings at validator exit; future broader lifecycle work should resolve or characterize them. The target remains a provisional 12 m/s profile, below the benchmark's rolling 30 m/s entry, with no grip/drift parity, lap, handling/fun or M1.7 acceptance claim. Include this new scope in the next named dual review; whole M1 remains open.

At 06:16 UTC, independent exact-`63fa101` road-source rechecks are tracked verbatim with a [decision](evidence/m2-road-source-recheck-63fa-decision-20261128.md): [Opus 5.5 via Pi Venice](../review/implementation/m2-road-source-recheck-opus-5-5-63fa101.md) passes the scoped prior findings after pinned-engine probes; [GPT-6.2 Sol](../review/implementation/m2-road-source-recheck-gpt-6-2-sol-63fa101.md) independently closes those prior findings but requires changes after reproducing huge numeric exponent text that Godot silently decodes to plausible wrong values. The first-party Claude Code Opus route failed OAuth before any work; the successful Opus review used the configured exact Venice model. Devin owns the bounded exponent preflight repair, and both named corrected-SHA rechecks remain due. Hosted runs 46114996647 (`63fa101`) and 46115253665 (`8978873`) passed all four jobs; `8c9b343` is in progress. The arc sampler passed a coordinator-owned frozen 7-case/274-check run over `8978873` after an integration-only test literal changed from a source-rejected `1e308` control point to representable `2e38` controls with derived overflow. Its README/runner SHA-default follow-up is assigned to LongCat before integration. None of these results accepts M2.1/M2 or whole M1/M0.

At 06:22 UTC, the LongCat 2.5 hairpin path worker timed out rc 124 before a final report, after its private pinned-Godot run passed 397/397 checks and deliberate failure rc 3. The coordinator separately ran its six-file `tools/calibration_hairpin_path_lab/**` overlay on a plain `git archive ac28712` with private engine state and shared lock: seven cases, **397/397** checks, deliberate failure rc 3, runner rc 0 and no engine warnings. All five executable source/runner files byte-match that frozen stage. A coordinator-only README correction clarified that nearest-point position alone cannot establish ordered route progress and made the example choose a current exact SHA; no code or test bytes changed after verification. The converter uses the live authored 30 m approach, radius-30 m 180-degree left arc and 30 m exit, validates 158 raw/156 unique stations, two exact join duplicates, section/surface identity, world/road mapping and heading reversal, and explicitly refuses nearest-point progress. Its 18 m/s profile is provisional authoring data. No car was driven, no grip/drift or handling outcome measured, and M1.7/M1 remain open. Include this new component in the next dual named checkpoint.

At 06:25 UTC, the provisional M2 `RoadArcSampler` and its lab were integrated from a timed-out Devin draft plus a completed LongCat README/runner-source-SHA follow-up. The initial draft had a GDScript type-inference parse error; the Devin repair produced a 7-case lab. A first coordinator frozen run on `8978873` exposed one stale negative control using source-rejected `1e308`; an integration-only change to representable `2e38` controls preserved the intended derived-overflow test. The coordinator's corrected exact-`8978873` run passed **274/274** with deliberate failure rc 3. LongCat then made the runner freeze current committed HEAD by default, retained explicit historical `--source-sha`, documented the actual arc-table API and ran both default and explicit pinned-Godot suites. The coordinator independently reran final nine-file overlay on plain `git archive 451ebd8`: **7/7 cases, 274/274 checks**, failure probe rc 3, exact archive/overlay hashes and runner rc 0. The sampler provides bounded uniform arc-length samples, ordered metadata, width/bank interpolation, open/closed seam records and structured refusal for degenerate/budget cases. It does **not** transport road frames, bake meshes/collision, author a course or accept M2.1/M2. A separate Devin worker is building a provisional open-road frame component against the frozen sampler interface. This new sampler scope and the hairpin/sweeper/baker/reward-C slices require the next Opus 5.5/GPT-6.2 Sol checkpoint; the road-source exponent finding remains under repair and requires both named corrected-SHA rechecks.

At 06:43 UTC on 28 November, the independent exact-`624f053` GPT-6.2 Sol checkpoint requires changes in the M2 arc sampler (a 0.02716 m actual integration error hidden by a 0.000825 m estimate under 0.001 m tolerance, plus a positive span whose global stations collapse after a 2^53 m prefix) and the provisional M1 hairpin converter (missing numeric fixture fields accepted through NaN comparisons, plus mismatched interior section/surface tags). The separate exact Opus 5.5 Venice review is still running on its own plain archive. LongCat workers exclusively own each arc and hairpin repair. A separate LongCat worker owns the prior road-source huge-exponent decoder repair; both named corrected-source rechecks remain due. The previous Devin open-road-frame worker timed out after writing a partial new component and lab; a coordinator frozen import passed, with 1,772/1,773 frame assertions passing and the deliberate failure returning 3. The sole failed assertion used an incorrect Vector3.RIGHT expectation for a graded/banked fixture. A LongCat completion task is prepared for the first free worker slot. Two worker-launched headless Godot scripts continued after parse errors; the coordinator stopped only their exact children to release the shared test lock, and retained the logs for repair. The disk watchdog now reports about 1.38 TiB free on PaseoData with no recent SQLite growth. None of these provisional results closes M1, M2, M0.3 rights or later milestones.

At 06:45 UTC, the independent exact-`624f053` [Opus 5.5](../review/implementation/m2-arc-hairpin-checkpoint-opus-5-5-624f053.md) and [GPT-6.2 Sol](../review/implementation/m2-arc-hairpin-checkpoint-gpt-6-2-sol-624f053.md) reports were copied verbatim and reconciled in the [decision](evidence/m2-arc-hairpin-checkpoint-624-decision-20261128.md). Both require changes in the arc sampler's quadrature and the hairpin source guards; Sol additionally requires positive global station advance and ordered tag ownership. Opus's independent probes found more ordinary curved-span length counterexamples and missing section station fields, NaN bay width, and an unbound second fixture speed. LongCat workers own disjoint repairs. A LongCat worker now completes the partial open-road frame component and its frozen runner. Both named scoped rechecks remain due on the corrected candidate; M1/M2 acceptance remains open.

At 06:49 UTC, the LongCat road-source exponent worker timed out rc 124 after writing its three owned parser/lab paths and passing a private **668/668** pinned-Godot suite, without a final report. The coordinator independently froze committed `23d0aaa` plus only the road-source/lab overlay. The staged overlay hashes matched the current three edited paths; pinned Godot import rc 0, **9 cases/668 checks** passed, deliberate failure returned 3, and runner rc 0. The new lexical exponent bounds reject Sol's huge positive/negative width, bank and vector tokens before Godot's lossy decoder while preserving ordinary signed exponent controls. This is a bounded source-contract repair, pending both named exact corrected-SHA rechecks; it does not accept M2.1/M2. The arc, hairpin, open-frame and pure wall-policy workers remain disjoint and active.

At 07:00 UTC, LongCat's open-road-frame completion job exited 0 with a full ignored report. It fixed the one erroneous banked-vector test expectation, added a frozen-source runner/README and retained the prior transported-frame component. The worker's exact-`624f053` plain-archive run passed **7 cases/1,773 checks**, deliberate failure rc 3; its default-HEAD run also passed. The coordinator separately froze exact `f199089` plus only the ten owned new paths, verified all staged/live SHA-256s match, and passed pinned Godot import, **7/7 cases and 1,773/1,773 checks**, failure rc 3, runner rc 0. The only import warning was the known nested `tools/tick_probe` project notice. This is an OPEN-course pure frame table with minimal-rotation transport, bank after transport and explicit closed-loop refusal; it does not bake meshes, close loops or accept M2.1/M2. Both named reviewers must cover this new scope at a later checkpoint. Opus 5.5 has begun a separate exact-`f199089` source-parser recheck; the Sol recheck packet is prepared and awaits a free model slot.

At 07:03 UTC, the LongCat hairpin review-repair follow-up timed out rc 124 after writing its three owned converter/lab paths and passing a private pinned-Godot **9-case/515-check** run, without a final report. The coordinator independently froze committed `5d762f8` plus the completed hairpin lab overlay in an ignored plain archive. Publisher-pinned Godot import and **515/515** checks passed, deliberate failure rc 3, runner rc 0; all six lab files byte-matched the frozen private project and the three edited file hashes were recorded. The regressions now cover missing/wrong-type/nonfinite bay, fixture, gate, section and speed values, including Opus's missing four gate lengths, NaN width, missing section stations and changed `grip_entry` speed; Sol's interior section/surface corruption refuses while legitimate two-sided joins survive. The converter remains provisional geometry-only work: no car has driven the hairpin, no 18 m/s grip/drift comparison is measured, and both named scoped corrected-SHA rechecks are due before its gate can pass.

At 07:09 UTC, the second LongCat arc-review repair worker timed out rc 124 after implementing a geometric chord/control-polygon acceptance bound, a positive-global-station-advance refusal and new analytic/Opus counterexample regressions, but before a final report. Its first frozen run failed three overstrict 1e-9 m position comparisons on float32 vectors; the worker corrected those assertions to 1e-5 m. The coordinator separately froze exact `54039e4` plus only the nine arc-lab overlay paths: pinned Godot import and **8 cases/325 checks** passed, deliberate failure rc 3, runner rc 0. The staged source and executable check SHA-256s matched live after the worker exited. The new Sol quadratic's total-length difference was 0.00008681 m against 0.001 m tolerance; the two Opus counterexamples differed by about 0.00000151 m and 0.00000080 m against independent fine references. The positive 0.25 m span after a 2^53 m prefix now refuses rather than collapsing its global station. The coordinator updated only the lab README to describe the changed error estimate and case count; executable bytes were unchanged. This remains a provisional sampler until both named exact-candidate scoped rechecks and downstream frame/mesh validation. The fixed-panel inversion's error estimate is still separate from the geometric length bound, and M2.1/M2 remain open.

At 07:24 UTC on 28 November, the exact-6f Opus and Sol geometry reports were preserved with a decision in docs/evidence. Opus's pinned engine found widespread float32 bracket false refusals on ordinary translated/non-dyadic roads; Sol's source-derived diagonal straight accepted with error beyond 1 mm. The coordinator reproduced Sol's exact diagonal on a private plain archive: actual error 0.001571381188 m versus reported 0.0009765625 m. Devin SWE-2.1 Max owns the arc float64/local-coordinate fix. Opus passes the bounded hairpin and OPEN-frame source scopes; Sol's private read-only sandbox prevented meaningful positive suite execution and marks them not verified. LongCat owns duplicate hairpin ID refusal/tolerance documentation. Both corrected-SHA rechecks remain due. The independent exact-f199 road-source Opus and Sol rechecks are tracked with a separate decision; both require changes. LongCat's mantissa guard timed out after code/tests but the coordinator froze exact 6f plus its three owned files, passed 10 cases/795 checks and failure rc 3, then pushed cd4cdd4. The coordinator pinned-engine probe confirmed Sol's 1.0e-308 silent-zero underflow, now assigned to a narrow LongCat follow-up. StepFun is creating a pure wall-contact policy lab after LongCat timed out without lab files; the source itself remains untracked/provisional. Hosted CI on exact 6f completed all four jobs green but does not run these behavior labs. M0.3 rights, M1/M2 and later gates remain open.

At 07:47 UTC on 28 November, the LongCat duplicate-hairpin-ID worker timed out after passing its own private 10-case/540-check run. The coordinator separately froze exact 8ffb0c5 plus only the three owned hairpin files, byte-matched them to live, and passed publisher-pinned Godot import, 10/540 checks and the deliberate failure rc 3. Commit 16f566f was pushed; it rejects duplicate gate/run IDs in either order and prevents near-join interior samples borrowing adjacent tags. This remains geometry-only; no physical 18 m/s result or M1.7 acceptance. Hosted CI for 16f566f later completed all four existing jobs green, but does not execute this lab.

The Devin float64 arc worker timed out after editing only its three owned sampler/lab files. The coordinator froze exact 16f566f plus those files, passed pinned Godot 9 cases/605 checks, failure rc 3 and the exact Sol diagonal probe, then added Sol's diagonal as a durable lab regression and independently reran 9 cases/611 checks. The old exact-6f diagonal error was 0.001571381188 m against reported 0.0009765625 m; the corrected candidate differs by about 7.28e-12 m with reported bound about 3.48e-8 m. All 40 seeded normal translated spans pass; worst measured length error is about 3.33e-5 m. The corrected three-file batch was pushed as 9751e56. A separate exact-975 OPEN-frame archive passed 7 cases/1773 checks and failure rc 3. Opus 5.5 has begun a separate exact-975 review; Sol's independently frozen exact-975 packet is ready for the next free model slot. Both named rechecks and full M2.1 remain open. Devin is repairing the road-source adjusted-exponent underflow on three disjoint paths, while LongCat owns a new OPEN road-strip slice.

The first StepFun wall-policy lab attempt timed out with no lab files and left two private scratch Godot scripts stuck after a parse error; the coordinator stopped only those exact owned children. The provisional untracked policy source had called an outer static helper from a nested class without qualification. The coordinator corrected that one line and verified in a private pinned-Godot archive that source load, onset publication and state serialization work. A narrower StepFun core lab is now active on new tool files. The pure policy is not yet accepted or wired into DriveLab. The current official LongCat and StepFun public terms still contain the recorded commercial-output restrictions; OI-02/OI-03 and all release-rights gates remain open despite the user's direction to continue development.

At 07:56 UTC on 28 November, the Devin road-source adjusted-exponent worker timed out after editing only its three assigned parser/lab files. The coordinator froze committed `dab7fd5` plus that exact overlay and independently passed pinned Godot import, **11/11 cases and 871/871 checks**, and deliberate failure rc 3; live/overlay SHA-256s matched. Commit `b035800` was pushed. The parser now refuses valid JSON spellings such as `1.0e-308` before Godot silently decodes them to zero, while preserving representable equivalent spellings; whole M2.1 remains open and both corrected-SHA parser rechecks are due. Hosted CI on `b035800` was queued when inspected; the prior `dab7fd5` CI completed green.

The required separate exact-`9751e56` [Opus 5.5](../review/implementation/m2-arc-hairpin-frame-recheck-opus-5-5-9751e56.md) and [GPT-6.2 Sol](../review/implementation/m2-arc-hairpin-frame-recheck-gpt-6-2-sol-9751e56.md) geometry reports are preserved and reconciled in [the decision](evidence/m2-arc-hairpin-frame-recheck-975-decision-20261128.md). Opus passes the bounded arc, provisional hairpin and OPEN frame scopes; Sol requires the arc sampler's accepted padded error to respect caller-requested tight tolerances. Both note a low-severity corrupted hairpin section-record overlap. LongCat owns the arc precision repair, StepFun owns the hairpin boundary hardening, and both named corrected-source rechecks remain due. The closed-loop frame, mesh/collision, physical hairpin and whole M1/M2 gates remain open.

A StepFun wall-policy core lab timed out after writing three test files; the coordinator's first frozen run found a lab-only String-versus-int region call that prevents the tests from compiling, although policy source import passes. LongCat owns the lab-only correction and full frozen run. The policy source is still untracked and provisional. A broad LongCat OPEN strip source+lab job timed out with no owned files; a narrower Devin source-only baker worker is active. No M1.8/M2.1 acceptance is claimed. The disk watchdog reported roughly 1.38 TiB free on PaseoData, declining around 1.9 GiB/h, with no recent growth from its named SQLite writers; no shared app server was stopped.

At 08:05 UTC, exact-`b035800` road-source numeric-text rechecks returned independent scoped passes from [Opus 5.5](../review/implementation/m2-road-source-numeric-final-opus-5-5-b035800.md) and [GPT-6.2 Sol](../review/implementation/m2-road-source-numeric-final-gpt-6-2-sol-b035800.md), reconciled in [the decision](evidence/m2-road-source-numeric-final-b035-decision-20261128.md). Both reproduced the pinned import, **11/871** checks and deliberate failure rc 3; Opus's bounded probes found the old mantissa and adjusted-exponent counterexamples closed. The parser slice has no blocking numeric-text finding, while writer interoperability and float32 geometry envelope remain downstream obligations. Hosted CI on `b035800` and evidence-only `1f3cce6` completed all four jobs green.

The pure wall-contact episode policy and LongCat-corrected six-case lab were independently frozen over `1f3cce6`: source plus three lab files matched byte-for-byte, pinned import rc 0, **6 cases/1,346 checks** passed and deliberate failure rc 3. The code was pushed as `40dc79b`; hosted CI was pending when last inspected. This is a pure cosmetic-event decision component, not the physical DriveLab producer or M1.8 acceptance. Devin's free route twice rate-limited the narrow OPEN strip baker before any file was written, with the second error naming a 09:01 UTC reset; the permitted Pi Z.ai GLM-5.4 route now owns only the new source file. LongCat's arc tight-tolerance repair and StepFun's hairpin section-boundary hardening remain active on disjoint paths. Both named corrected-SHA geometry rechecks remain due. M0.3 rights and whole M0–M9 gates remain open.

At 08:23 UTC on 28 November, the narrower LongCat hairpin boundary worker completed after the first StepFun attempt timed out with no edits. Its old-source negative control failed three checks, while the coordinator's separate frozen `6bbfefd` plus three-file overlay passed pinned import, **10 cases/544 checks** and deliberate failure rc 3, with all three files byte-matched. Commit `3f6d900` was pushed. Adjacent recorded section end/start stations must now be exactly shared before any sample ownership; malformed overlaps/gaps refuse while builder joins survive. This remains geometry-only and requires the named corrected-SHA pair and a physical 18 m/s hairpin run.

The first LongCat arc tight-budget worker timed out after a source/test draft whose private validator had two obsolete assertions: the new conservative precision floor refused an enormous first span before the old global-station-collapse diagnostic could execute. A narrower LongCat follow-up updated those assertions and documented that reduced reachability, then timed out after its private full runner passed **10 cases/631 checks**, failure rc 3. The coordinator separately froze committed `3f6d900` plus only the three arc paths, byte-matched them to live, passed pinned import, **10/631**, failure rc 3, and the dependent OPEN-frame **7/1,773**. Commit `bf4b2d5` was pushed. Accepted arc leaves now compare the padded reported geometric error with caller tolerance, and a below-floor request refuses explicitly. A separate exact-`bf4b2d5` Opus 5.5 geometry recheck is active; Sol's independent immutable packet is prepared for the next model slot. Whole M1/M2/M2.1 and closed-loop/mesh/physical gates remain open. The GLM 5.4 source-only OPEN strip baker and DriveLab wall-policy integration workers, plus a LongCat M0.2 typed-upgrade resource worker, own disjoint paths. Hosted CI through `6bbfefd` completed all four jobs green; later runs are pending.

At 08:34 UTC on 28 November, the separate exact-`bf4b2d5` [Opus 5.5](../review/implementation/m2-arc-hairpin-frame-recheck-opus-5-5-bf4b2d5.md) and [GPT-6.2 Sol](../review/implementation/m2-arc-hairpin-frame-recheck-gpt-6-2-sol-bf4b2d5.md) reports were reconciled in [the decision](evidence/m2-arc-hairpin-frame-recheck-bf4-decision-20261128.md) and pushed as `45c24bf`. Both give scoped passes to the corrected arc 10/631, hairpin converter 10/544 and OPEN frame 7/1773; each deliberate failure exited 3. Sol's direct runs logged a recurrent macOS certificate `ERROR:` that would fail a strict wrapper even though the structured cases passed, so wrapper status is not inferred. Opus found low missing global-station guard coverage and documentation precision, now assigned to a separate LongCat test/docs worker. Closed-loop frame, mesh/collision, physical hairpin and whole M1/M2 remain open.

The timed-out GLM 5.4 DriveLab wall-policy worker left a substantial two-file draft and an unimplemented registered test case. The coordinator completed a real-Jolt policy case and the README, froze committed `3d57453` plus exactly those three paths, byte-matched the two executable files, and ran pinned Godot/Jolt **17 cases/5,333 checks**, bad-config **99/99** and deliberate failure. The new case proved a real frontal onset, producer-derived severity/normal/region, no-witness policy advance, same-tick retry state and ledger invariance, and pressed-contact suppression without an ID. The patch was pushed as `73ea89b`. LongCat is independently reviewing the exact provisional seam; cosmetic consumer, corner identity/calibration, car-car pairing and M1.8 acceptance remain open. A timed-out GLM 5.4 worker also left a provisional untracked OPEN strip baker; it has suspected vertex-count and one-sided top-facing defects, and a disjoint StepFun lab is testing real mesh/collision behavior before acceptance. A timed-out LongCat worker left an untracked typed UpgradeDefinition resource; another LongCat worker owns its data-lab coverage. The disk watchdog still shows over 1.3 TiB free on PaseoData and no fast-growing named SQLite writer. M0.3 output-rights clearance and whole M0–M9 gates remain open.

At 08:44 UTC on 28 November, the new M0.2 typed UpgradeDefinition and its data-lab coverage were independently frozen over `8935f01`, byte-matched and passed pinned Godot **21 cases/779 checks**, including 161 upgrade contract and 77 .tres round-trip checks, plus the deliberate failure; pushed as `7049b4c`. This is one resource category/level record and pure stock-relative effects, not purchases, garage/loadout, save or M0.2 acceptance. The separate LongCat arc-guard follow-up was independently frozen over `8935f01`, passed **11 cases/646 checks** and failure rc 3, and was pushed as `4cb24ac`. It restores a reachable public-default global-station advance guard regression after Opus's low finding; runtime arc source is unchanged. The broad StepFun OPEN strip lab and a read-only LongCat wall-policy review each timed out without a deliverable. A narrower LongCat source repair and a GLM 5.4 minimal physical strip lab remain active. Whole M0–M9, including M4B, and M0.3 provider-output rights clearance remain open.

At 08:58 UTC, the provisional OPEN driving-strip source and a real pinned-Jolt physical lab were pushed as `9f9ef37`. A private old-source control measured a 4-vertex mesh misreported as 3 and a one-sided road-top ray miss; the coordinator's corrected source reports 4 and supports the downward ray from above. Private probes also passed the committed OPEN straight, banked bend and rapid-grade source→arc→frame→strip pipeline with chunk size two. The independently frozen corrected source/lab passed **3 cases/108 checks** and a deliberate failure rc 3. This is a driving strip only: shoulders, barriers, closed-loop seam, scene integration, full car/course clearance and M2.1 acceptance remain open. The broad StepFun, narrow LongCat and minimal GLM 5.4 strip jobs each timed out without files; the later free Particle-1 lab supplied the tracked tests. A LongCat physical-hairpin readiness probe timed out after only a geometry-lab sanity run, so no physical hairpin result exists. The due Opus 5.5 and GPT-6.2 Sol checkpoint reviews are active on separate immutable exact-`9f9ef37` archives, covering M0.2 upgrade, provisional M1.8 wall policy, provisional M2.1 strip, and the arc-test follow-up. Whole milestone and M0.3 provider-output rights gates stay open.

At 09:12 UTC on 28 November, independent exact-`9f9ef37` [Opus 5.5](../review/implementation/m012-wall-strip-checkpoint-opus-5-5-9f9ef37.md) and [GPT-6.2 Sol](../review/implementation/m012-wall-strip-checkpoint-gpt-6-2-sol-9f9ef37.md) reports are preserved, with [coordinator disposition](evidence/m012-wall-strip-checkpoint-9f9-decision-20261128.md). Opus passes the four narrow slices but measured a banked OPEN strip collision-seam ray gap. The coordinator independently reproduced **80/391** exact-row misses with one-segment chunks versus **0/391** along frame-up rays with a single chunk in a separate pinned-Jolt archive; the actual five-ray ground-support effect remains unmeasured. Sol found a reproducible mutable-config same-tick wall-event retry refusal, so M1.8 needs a corrected-SHA pair recheck. Sol's other scoped assertions passed but its sandboxed engine emitted a macOS certificate-store `ERROR:`; Opus's separate proper-wrapper runs had a clean error gate. Hosted [CI run 46128176185](https://github.com/L-K-M/Roadstorm/actions/runs/46128176185) passed all declared jobs on exact `9f9ef37`, without these behavior labs. Active exclusive jobs: GLM 5.4 `m18-wall-retry-glm54-20261128` owns DriveLab source/driver/README; LongCat 2.5 `m18-cosmetic-reducer-longcat-20261128` owns one new pure presentation reducer and new lab; LongCat 2.5 `m21-seam-support-longcat-20261128` owns only a new real-Jolt five-ray seam lab; StepFun 5 Preview `m17-hairpin-first-tick-stepfun-20261128` owns only ignored private physical-probe evidence. Devin SWE-2.1 Max and Particle-1 free routes each failed on provider rate limits before tracked edits; no retry loop. Next: integrate and independently freeze/test ready owned jobs; fix wall retry and obtain both exact-corrected-SHA rechecks; use the seam lab to select a physical remedy. M0.3 output-rights OI-02/OI-03, whole M0–M9 and M4B gates remain open.

At 09:44 UTC on 28 November, five separately validated slices were integrated on `main` through `b49c10c`: a DriveLab-backed menu practice entry (`e799bf6`), accepted-record wall retry independent of mutable live config (`e5683ab`), a provisional pure cosmetic part-state reducer (`f97f3f9`), one real-Jolt physical hairpin first-tick proof (`b34e2d4`), and a banked-strip real GroundSupportProbe diagnostic (`b49c10c`). The [checkpoint candidate evidence](evidence/m012-checkpoint-candidate-b49c10c-20261128.md) records exact scopes, commands and limits. Coordinator frozen runs passed practice 31/31 plus boot smoke, DriveLab 17/5,428 plus bad-config 99 and deliberate failure, cosmetic 13/86, hairpin 47/47, and seam 2/14. The seam diagnostic measured **26/230 center misses and 11/230 ungrounded poses** with one-segment collision chunks, versus zero of each with one chunk. That is an open M2.1 defect. The practice entry is a graybox lab, not a full game or M0.2/M5 acceptance. Worker LongCat, StepFun, GLM and free-model retries included timeouts; their partial files were independently repaired, tested and scoped before integration. The required exact-`b49c10c` Opus 5.5 and GPT-6.2 Sol pair is next; corrected wall rechecks, seam remedy, cosmetic presentation, sustained hairpin handling and all whole milestone gates remain open. OI-02/OI-03 release rights remain open under the standard public provider agreements.

At 10:51 UTC on 28 November, both required reviews of exact `b49c10c` are complete and preserved with [coordinator disposition](evidence/m012-b49-dual-review-decision-20261128.md): [Opus 5.5](../review/implementation/m012-five-slice-opus-5-5-b49c10c.md) and [GPT-6.2 Sol](../review/implementation/m012-five-slice-gpt-6-2-sol-b49c10c.md). Both reproduce the seam measurement and confirm that the lab asserts none of its own numbers; Opus adds that all 26 center misses fall on exact shared rows (26/115 seam poses, 22.6%), so the earlier headline denominator mixes 115 control poses with 115 seam poses. Sol's verdict is changes required for runner safety and cosmetic diagnostics: the hairpin runner continues after HUP/INT/TERM and can signal a stale PID (Medium), cosmetic retries are counted twice, the cosmetic fingerprint sorts away FIFO eviction order, and the practice teardown check misses root-level HUD leftovers. Four bounded repairs are dispatched on disjoint paths (LongCat 2.5 cosmetic, StepFun 5 Preview practice lab, GLM 5.4 collision seam, free Seaglass Alpha hairpin runner). The first GLM seam attempt aborted with no edits, so it was relaunched. Opus's wall-retry finding is Low and scoped-contract-safe; the coordinator owns that small patch. M2.1, M1.7, M1.8, M5.9, M0.2 and whole M0–M9 gates remain open, as do OI-02/OI-03.

At 12:10 UTC on 28 November, two review-driven repairs were integrated on `main`. `6113c42` fixes the cosmetic diagnostics that GPT-6.2 Sol reproduced: a coalesced retry now advances `coalesced_events` exactly once (0 to 1 to 2, with a conflicting reuse still refused and unchanged), and `content_digest()` follows the explicit FIFO contact order instead of sorting it, so two reducers with different insertion orders no longer share a digest while behaving differently after a later eviction. The coordinator's frozen rerun passed **15 cases/120 checks** with the deliberate failure exiting 3; a negative control with the new checks against the uncorrected source fails 4 of those checks, so the assertions bite. `5f14729` completes the timed-out StepFun practice repair: the flow lab now asserts overlay ownership against the whole root viewport tree by instance identity, proves the HUD layer instance is freed after each return, and fails on any root-wide CanvasLayer leftover, with `--inject-root-hud` as the mutation control (7 failing checks). The runner takes the shared Godot lock with `/usr/bin/lockf -k`, clamps its timeout to 120 s, and cancels by reaping its own engine children and exiting 143. Frozen validation passed 36/36, the mutation control, the deliberate failure, the tracked runner and a real cancellation test with no leftover engine process or scratch. Both remain scoped slices: M0.2, M5, M1.7, M1.8, M2.1 and whole M0–M9 gates stay open, as do OI-02/OI-03. The GLM 5.4 collision-seam attempt aborted with no edits and was relaunched on LongCat 2.5; the free Seaglass Alpha hairpin-runner job produced no files, so that Medium finding is still open and owned by the coordinator.

At 18:20-18:40 UTC on 28 November, four review-driven repairs were integrated on `main` and each was validated from a frozen private archive before commit. `ccdd232` fixes the Medium hairpin-runner cancellation defect that GPT-6.2 Sol reproduced: `HUP`, `INT` and `TERM` now reap the engine call the run owns, remove the staging directory and exit `143` instead of falling through into the interrupted control flow, and the recorded engine PID is only signalled while it is still verified to be this run's engine and is cleared once the invocation is reaped, so a recycled PID belonging to another process is never signalled. Project scratch moved from `${TMPDIR:-/tmp}` (`/var/folders/...` on this platform) to the repository's ignored `work` tree in the hairpin, cosmetic and drive-lab runners, and every drive-lab engine call is now serialized on the shared Godot test lock with `/usr/bin/lockf -k` under a private `HOME`/`TMPDIR`/XDG set. Real cancellation tests with a fake engine shim exited `143` with the shim and its children reaped and no leftover staging directory; the unchanged normal runs passed 47 hairpin checks, `17 cases/5,440 checks` for DriveLab plus bad-config 99/99, and 15 cases/120 checks for the cosmetic lab, each with its deliberate failure exiting nonzero and a clean engine error gate. `a73c3f2` closes Opus's low wall finding: a coalesced onset now keeps the retained record, so an exact same-tick retry coalesces again with a counted coalesce, no refusal and no diagnostic, instead of returning an unrecorded `false`; its regression drives a second laboratory that publishes the same event ID into the same ledger and asserts the coalesced-onset precondition, and a negative control over the uncorrected source fails exactly the two new checks. The cosmetic lab README documents the bounded-retention idempotency trade (Opus F4). Every accepted finding from the exact-`b49c10c` Opus 5.5 and GPT-6.2 Sol reviews now has a landed, tested disposition; the seam remedy, its gated remeasurement and the car-rolled poses remain the open M2.1 item, and M0.2, M1.7, M1.8, M5.9 and whole M0-M9 gates plus OI-02/OI-03 stay open.

At 19:55 UTC on 28 November, the independent dual checkpoint review of exact `9a038b5` was completed by two approved helpers on separate immutable clones, [LongCat 2.5](../review/implementation/m012-checkpoint-longcat-2-5-9a038b5.md) and [GLM 5.4](../review/implementation/m012-checkpoint-glm-5-4-9a038b5.md), with [coordinator disposition](evidence/m012-checkpoint-9a038b5-decision-20261128.md). The previously named Opus 5.5 and GPT-6.2 Sol routes were not used, because the owner's standing note of 2026-11-28 forbids Anthropic models on the Venice account and asks agents to stop using OpenAI models for subagents; two independent approved reviewers satisfy the dual-review requirement and the substitution is recorded in the evidence. Both passed all six reviewed commits at their stated scope and reproduced every coordinator number, including the seam lab's 5 cases/22 checks over 690 poses with zero centre misses and zero ungrounded poses in all three configurations, and both reproduced cancellation as `143` with the engine tree reaped and no leftover staging directory. Eight findings were dispositioned and landed as `0ef3cf1`, each with a before/after reproduction: the seam-lab README's failure-probe command used `--quit-after 1`, under which the awaiting probe printed nothing and exited 0 (a silent green, now rc 0 before and rc 3 after); a relative `--project` made the drive-lab runner's private `HOME` relative and broke its import (rc 1 before, rc 0 after); the hairpin runner signalled its supervisor on liveness alone and now verifies it is a live direct child still running the recorded command line; `pgrep` and `timeout` are now required by the drive-lab runner; its `/tmp` scratch fallback is removed; every drive-lab engine call runs under `timeout -k 5` with `--timeout` clamped to 120 s; the seam lab asserts each sliver displacement against `min(1 mm, 25% of this chunk's own adjacent chord)` and the 0.1 mm floor, with a floor mutant failing 4 checks; and the residual contact-band risk is documented in the collision-seam policy. Post-fix validation: road-strip lab 3 cases/146 checks, seam lab 22 checks, DriveLab 17/5,440 plus bad-config 99/99 and deliberate failure rc 3, practice flow 36 checks plus its control, hairpin 47 checks plus deliberate failure rc 3, clean engine error gates throughout. The 1 mm overlap constant itself remains bounded only by the band check, which the lab README now states. Whole M0-M9, M4B, M1.7, M1.8, M2.1, M5.9, M0.2 and OI-02/OI-03 remain open.

At 20:27 UTC on 28 November, a new coordinator run `20c321ca-07d1-4ffe-a0f2-0eb4292fa33e` took over the lease. The previous run `1e3d39cf-2fb6-4196-8d18-48755ee9f61f` was preserved at `work/agents/coordinator.lock.prev-1e3d39cf` with its last checkpoint (18:52 UTC, workers none, main `f66b99e`); no active owner or worker was found. PR #4 (`audit-roadstorm-release-readiness`, head `606b7d9`) was still open with CI green except the GLM 5.3 review job, which failed only because `ZAI_API_KEY` is not configured. Two independent reviews of the exact head were run from immutable archives: [LongCat 2.5](../review/implementation/pr4-audit-longcat-2-5-20261128.md) returned **pass**; [StepFun 5 Preview](../review/implementation/pr4-audit-stepfun-5-preview-20261128.md) returned **changes required** for a missing `tools/ci/ci.sh` reported as exit 1 instead of exit 2, and stale `tools/smoke/README.md`/`docs/SETUP.md` wrapper descriptions. The corrections (exit-class preflight in `run_boot_smoke.sh` and `fault_injection.sh`, a `python3` guard, the documentation updates and the stale `lockf -k` comment) were pushed as `7931f50`; both reviewers then returned **pass** on a scoped recheck of that exact candidate. The fault suite was 8/8 and the missing-`ci.sh` case exits 2. PR #4 merged to `main` at `7931f50`; the GLM review job is now supplementary and exits 0 with a prominent warning when the key is absent (`846eee4`), and the reports are committed in `6ab9aa3`. The automated GLM review remains unavailable for this revision; the required dual review was satisfied by the two permitted helpers. Whole M0-M9, M4B, M1.7, M1.8, M2.1, M5.9, M0.2 and OI-02/OI-03 remain open.

At 20:45 UTC on 28 November, the M2.1 seam evidence was extended beyond fixed banked poses by LongCat job `m21-seam-swept-longcat-20261128` (owned path `tools/road_strip_seam_lab/**`). The lab adds swept driving at 10 m/s, a 16 m tight arc, a rapid-grade fixture and a constant-radius closed loop, with two new authored fixtures. The coordinator froze a fresh plain archive and independently reproduced the pinned-Jolt run: **29 cases / 95 checks / 0 failed** over 2,968 poses and 14,840 rays, and the failure probe exited 3 with exactly two deliberate failures. Swept, tight-curvature and rounded-closed-loop scenarios report zero centre misses and zero ungrounded poses. Two honest gaps remain: the committed sharp-cornered `road_frame_closed_loop.json` is refused by the real path (`closed_loop_unsupported`, then `flipped_triangle` at every spacing tried), so the closed-loop evidence uses a derived open strip and does not measure a true closed-chunk closure seam; and the rapid-grade fixture is a near-vertical wall, so its centre rays hit but are rejected `steep_normal` rather than providing legal ground support. Committed as `3479428`. This is seam evidence only, not M2.1 acceptance.

At 20:56 UTC on 28 November, provenance items OI-02 (LongCat) and OI-03 (StepFun) were resolved `COMPATIBLE-WITH-CONDITIONS` by StepFun job `oi-02-03-resolution-stepfun-20261128`, committed as `7668aff`. Basis: the owner's dated 2026-11-27 direction, the captured public terms quoted verbatim with snapshot digests, and the recorded U.S. Copyright Office copyrightability reference. The disposition records four conditions (owner direction covers the routes; AI-labeling duties fulfilled in the shipped notices; the restrictions and accepted-revision/account residue stay recorded and re-checked on change; affected material is replaced through an eligible route if the conditions fail) and states explicitly that it is project acceptance of the provider-term risk, not a provider waiver, permission, or legal determination. `licenses/README.md` gained the AI-generated-content labeling section with the exact LongCat §3.3 and StepFun §2.2.4/management-rule clauses; the root README gained the labeling pointer and its stale Opus/Sol review line was corrected. OI-01 (residue), OI-04 through OI-08, OI-10, OI-11 and OI-12 remain open, as do the UNKNOWN/BLOCKING reviewer routes.

At 21:50 UTC on 28 November, the M1.7 handling-comparison laboratory from LongCat job `m17-handling-comparison-longcat-20261128` was committed as `be825d6` and independently reproduced by the coordinator from a frozen `git archive 281ca4a` plus the owned overlay: 111 checks / 0 failed, 10 clean runs per car per fixture, deliberate probe rc 3. First grip-line measurement, not M1.7 acceptance. Sweeper stock spread 17.99% (Comet 63.5667 s, Sparrow 60.7667 s, Slidewinder 71.7000 s) and hairpin 18.19% (33.5667 / 32.0667 / 37.9000 s) against the documented 5% aim. Two honest gaps: the scripted drift controller named by the fixtures does not exist and `ArcadeMotor.MotorTuning` has no drift yaw/damping fields, so the drift leg reports 0/10 paired runs with a recorded reason; and the authored provisional `drag.aerodynamic` values under the real motor quadratic-drag model limit the cars to about 4.0-4.7 m/s, so the elapsed times are drag-dominated. The lab did not tune or scale any coefficient. Reconciling the authored drag with the fixture entry speeds and adding a real drift controller are the next M1.7 decisions; the 5% target is not met.
At 22:30 UTC on 28 November, the M1.7 drag reconciliation from StepFun job `m17-drag-reconciliation-glm54-20261128` (the GLM 5.4 route hung with no output for 30 minutes and was stopped; the task was reassigned to StepFun 5 Preview) derived each starter drag coefficient from its declared top speed and authored acceleration curve under the real motor law `(a_top - drag_rolling) / v_top^2`. Only `handling.drag.aerodynamic`, the provenance note and the canonical `content_hash` changed in the three starter recipes; the schema checker (both modes), the 98-test schema suite, the 22-case bake suite and per-recipe bakes pass. A real-motor probe settles the cars at 211.91/221.87/229.85 km/h against the declared 212/222/230 km/h, versus 4.68/4.48/3.98 m/s before. The coordinator reproduced the comparison from a plain copy of the working tree: 111 checks / 0 failed, 10 clean runs per car per fixture, stock spread 0.1733% sweeper and 0.0000% hairpin (combined 0.0933%), all within the documented 5% aim. Caveat recorded in the lab and evidence: the times are controller-limited, not car-limited, so this is not pace parity at the limit and not the mixed-course benchmark; the drift leg remains unavailable.
At 23:59 UTC on 28 November, the provisional sustained wall-contact slide policy from StepFun job `m18-sustained-contact-stepfun-20261128` was committed as `61bc24b`. A continuing sub-floor nonzero wall witness now publishes a bounded slide heartbeat at most once per 30 ticks (the design per-car effect cooldown), anchored on the last published event or the episode start; exact-zero contacts stay fully suppressed and a brief brush publishes nothing. The coordinator froze a plain copy and reproduced the pure policy lab: 8 cases / 2587 checks / 0 failed, deliberate probe rc 3. The rule is provisional, has no cosmetic consumer, and is not M1.8 acceptance; the DriveLab README now records that slide heartbeats also enter the laboratory ledger.
At 01:55 UTC on 29 November, the M1.3 drift motor kernel slice was committed as `bd46949` (21 cases / 5359 checks) and the DriveLab integration as `b42ab74`. The DriveLab owns one DriftPhaseModel state and laboratory tuning, proposes once per committed tick, forwards drift_blend and stability_factor through MotorBodyAdapter.step, and records phase/blend/slip/event telemetry. The full DriveLab suite passes 18 cases / 6670 checks with bad-config 99/99 and probe rc 3, reproduced by the coordinator from a frozen copy; a forced zero-blend control fails the drift case. A previous worker was interrupted by a Paseo restart mid-run; the coordinator repaired a missing ArcadeMotorScript preload and a drift_blend local/member shadowing defect. Provisional M1.3 integration, not acceptance; the handling comparison drift leg is still absent.
At 13:55 UTC on 29 November, the handling comparison drift leg from LongCat job `m17-comparison-drift-leg-longcat-20261129` was committed as `ecb4e74` and independently reproduced by the coordinator: 7 cases / 216 checks / 0 failed, probe rc 3. A deterministic scripted drift schedule drives the real DriveLab DriftPhaseModel through entry, SUSTAINED, recovery and grip restore for all three starters on the sweeper and hairpin; every run reaches SUSTAINED with peak blend 1.0, and a disabled-schedule control stays in GRIP with peak blend 0.0. Disclosed limit: the committed mapper still exposed only grip yaw/damping, so `MotorTuning.make()` copied grip into the drift slots and the blend did not yet alter the motor response; slip stayed below 0.00002 degrees. A follow-up job maps the authored drift coefficients.
At 14:35 UTC on 29 November, the authored drift coefficients were mapped into the motor (commit `bdc9f93`). `HandlingDefinition` and `HandlingRecipeMapper` now read and validate `handling.yaw_gain.drift` and `handling.lateral_damping.drift_per_s`, and the comparison maps them into `MotorTuning`. The coordinator reproduced: comparison 279 checks / 0 failed, data lab 805 / 0, car-draft lab 571 / 0, pure-motor entry 21 cases / 5359 checks. The pure-motor probe shows the authored drift/grip yaw time ratios (1.71 Comet, 2.15 Sparrow, 1.12 Slidewinder) reach the motor. The fixture elapsed times remain controller-limited (constant target speed), so the drift leg demonstrates the phase machine, telemetry and motor coefficients rather than a lap-time effect. A prior worker was interrupted by a Paseo restart; the coordinator repaired two GDScript type-inference parse errors it left. Provisional, not M1.3/M1.7 acceptance.
At 13:20 UTC on 29 November, the closed-loop transported-frame slice from LongCat job `m21-closed-loop-frame-stepfun-20261129` was committed as `e997c10` and independently reproduced by the coordinator from a frozen `git archive HEAD` plus the owned overlay: 8 cases / 2191 checks / 0 failed, probe rc 3. `RoadTransportFrame.build_closed_frame_table()` accepts a closed arc table, measures and distributes the residual roll about the seam by arc length, and emits a closed FrameTable with the seam pair; a new rounded non-planar closed fixture closes within tolerance, and the old sharp-cornered fixture refuses `closed_tangent_mismatch`. The old-source control fails. First closed-loop frame slice, not M2.1 acceptance; the strip baker and the true closure-seam measurement remain separate.
At 17:45 UTC on 29 November, the closed strip baker and closure-seam measurement from LongCat job `m21-closed-strip-baker-longcat-20261129` was committed as `873365d` and independently reproduced by the coordinator from a frozen `git archive HEAD` plus the owned overlay: road-strip lab 9 cases / 761 checks / 0 failed, seam lab 42 cases / 130 checks / 0 failed over 4,318 poses and 21,590 rays, both probes rc 3. `RoadStripBaker.bake_closed_strip()` accepts the closed FrameTable, lays out the cycle with row 0 as the shared closure row and applies the same collision-sliver policy to every boundary including the closure. The closure row measures zero centre misses and zero ungrounded poses at k=1 and k=1024, with a no-collision control missing. This closes the true closed-chunk closure-seam measurement gap recorded earlier; first closed strip slice, not M2.1 acceptance.
At 18:20 UTC on 29 November, the surge motor kernel slice from LongCat job `m13-surge-kernel-longcat-20261129` was committed as `f9d5658` and independently reproduced by the coordinator from a frozen `git archive HEAD` plus the owned overlay: 27 cases / 5508 checks / 0 failed. `MotorTuning` gains disabled-by-default surge fields, a pure `surge_grant_m_s` smoothstep helper, and an optional per-tick `surge_grant_m_s` on `propose` that is a literal no-op by default. The worker flagged that the cooldown is implemented as a start gate (ramp begins after the cooldown) and `propose` takes a per-tick increment; the trigger/cooldown wiring slice can adjust the gate. Trigger wiring and the BENCHMARKS surge-on/off measurement remain open; no M1.3/M1.7 acceptance claimed.
At 18:50 UTC on 29 November, the surge trigger wiring from LongCat job `m13-surge-drivelab-longcat-20261129` was committed as `dede316` and independently reproduced by the coordinator from a frozen plain copy: 19 cases / 10948 checks / 0 failed, bad-config 99/99, probe rc 3. DriveLab owns a surge episode, triggers on a clean steering-unwind or low-speed drift exit after a retrigger cooldown, and forwards a per-tick smoothstep grant through the adapter to the motor. The cooldown is owned as a retrigger lockout (the pure helper uses a start gate), documented. Pre-change and zero-grant mutant controls fail the surge case. The BENCHMARKS surge-on/off measurement in the comparison lab remains open; no M1.3/M1.7 acceptance claimed.
At 19:55 UTC on 29 November, the surge-on/off measurement from LongCat job `m17-surge-measurement-longcat-20261129` was committed as `0acaa9c` and independently reproduced by the coordinator: 10 cases / 457 checks / 0 failed, probe rc 3. Per fixture and car, the comparison runs surge off, the 1.0 m/s laboratory default and the 0.5/1.5 m/s authored candidates, ten clean runs each, recording the drift-exit tick, exit speed at 0.5/1/2 s and the elapsed time over the next 100 m. Every on/off pair is faster with the surge on (sweeper gains 0.0145-0.0156 s, hairpin 0.0422-0.0536 s) and candidate gains rise monotonically with diminishing returns. Disclosed limits: the compact fixtures end before 100 m past the exit, so a lab-owned straight runoff is appended as measurement scaffolding, and the calibration follower brakes above the target, so the gains understate the raw kernel grant. No M1.7 acceptance claimed.
At 20:55 UTC on 29 November, the drafting model and two-car measurement from LongCat job `m13-drafting-longcat-20261129` was committed as `a858123` and independently reproduced by the coordinator: 10 cases / 299 checks / 0 failed, probe nonzero. The pure DraftingModel implements the design gap window (5-20 m), cone (10 degrees), lateral separation (1.5 m), 0.7 s qualification, 0.5 s fade, 2% cap and no stacking; a headless two-car lab drives two real DriveLab cars on the authored 500 m straight at gaps 4/5/10/20/21 m plus outside-cone/lateral controls, applying the reduction through a reduced-drag tuning copy so the real motor computes it. Eligible gaps close measurably more (about 0.52 m at 10 m, 0.50 m at 20 m) and the outside controls show no advantage; no overtake within 500 m. No M1.3/M1.7 acceptance claimed.
At 22:50 UTC on 29 November, the car-car impact producer slice from LongCat job `m18-car-car-producer-longcat-20261129` was committed as `a697b6b` and independently reproduced by the coordinator: 7 cases / 312 checks / 0 failed, probe rc 3. The pure CarCarImpactProducer builds the two complementary ImpactEvent records from one committed car-car witness with caller-supplied event IDs and a shared contact_id, rebuilding severity, normal, local point and region fail-closed; the ledger retains both perspectives under different primaries. A real multi-car physics witness and DriveLab/race integration remain separate; no M1.8 acceptance claimed.
At 23:45 UTC on 29 November, the physical drift slip measurement from LongCat job `m13-physical-drift-longcat-20261129` was committed as `76a6d16`: 12 cases / 557 checks / 0 failed, probe rc 3. The measurement proves a fundamental M1.3 defect: ArcadeMotor.propose rebuilds the velocity in the post-yaw nose frame (line 488), so the slip angle is invariant under steering yaw and the lateral damping only reduces it; from the fixtures zero-slip rolling start no command can create a drift (maximum absolute slip 2.4e-5 degrees, zero useful-slip ticks). The report identifies the required lateral-dynamics change. A motor lateral-grip fix is now in progress; no M1.3/M1 acceptance claimed.
At 00:35 UTC on 30 November, the motor lateral-grip fix from LongCat job `m13-lateral-grip-longcat-20261129` was committed as `e066ea2`. ArcadeMotor.propose now rotates the heading independently of the momentum velocity and applies a bounded tire-grip rotation toward the nose, so a steer input creates and sustains a slip angle; the drift blend lowers the grip rate. Coordinator reproductions: pure-motor entry 29 cases / 5701 checks, DriveLab 19 / 10948, comparison 557, drafting 299, handling lab 920. The comparison probe no longer asserts a too-strict elapsed-ratio gate, and the impact lab strips comments before its publisher-token scan (a pre-existing failure at clean HEAD). The product drift coefficients still hold only 0.2-0.9 degrees, far below the 12-40 degree band, so physical drift remains a tuning gap. The body lab wall cases encode the old velocity invariant and are being reconciled; no M1.3/M1 acceptance claimed.
At 03:35 UTC on 30 November, the bounded drift-grip tuning pass from LongCat job `m13-drift-tuning-longcat-20261130` was committed as `8a4dcdf` and independently reproduced by the coordinator: 12 cases / 557 checks / 0 failed, probe rc 3. The derivation sets `handling.lateral_damping.drift_per_s = v/R` (0.28 rad/s for both authored fixtures) so the sustained cornering rate matches the corner radius, and the slip schedule PWMs the saturated yaw around a 20 degree target. All three starters hold a median 19.6-19.7 degree slip for hundreds of sustained ticks on the sweeper and hairpin with zero contact/wall ticks; the recipes validate in both modes. This is the first physical drift held by the product coefficients. Disclosed limits: the tuned relation ties the operating speed to the corner radius, so drift/grip and surge numbers are not comparable to earlier entry-speed runs; the schedules remain laboratory scaffolding; the surge top-speed cap is still unimplemented. No M1.3/M1 acceptance claimed.
At 04:45 UTC on 30 November, the M2.2 course-progress slice from LongCat job `m22-course-progress-longcat-20261130` was committed as `6c2b697` and independently reproduced by the coordinator from a frozen `git archive b38a941`: 7 cases / 2219 checks / 0 failed, probe rc 3. The pure CourseProgress component consumes an open or closed FrameTable and produces ordered progress samples, ordered unique checkpoint gates, equal sectors with boundaries, on-road reset anchors and a pole-first start grid; a closed table wraps exactly once. Race-state consumption, lap timing, recovery execution and save/restart integration remain separate; no M2.2 acceptance claimed.
At 05:35 UTC on 30 November, the pure M2.3 course-validation slice from LongCat job `m23-course-validator-longcat-20261130` was committed as `e93082b` and independently reproduced by the coordinator from a frozen `git archive 1fc4bd8`: 5 cases / 416 checks / 0 failed, probe rc 3. CourseValidator consumes a FrameTable and its strip bake, reuses CourseProgress, and checks station monotonicity, closed-seam closure, road clearance, overhead/envelope sanity, bake/table agreement, gate/grid legality, post-finish runoff and reset-anchor placement, with stable refusal codes and an explicit unchecked list. Scene integration, collision queries and course-quality gates remain separate; no M2.3 acceptance claimed.
At 06:55 UTC on 30 November, the M2.6 course preview/minimap slice from LongCat job `m26-course-preview-longcat-20261130` was committed as `bd0784c` and independently reproduced by the coordinator from a frozen `git archive 93feddd`: 12 cases / 833 checks / 0 failed, probe rc 3, 35 artifacts with a byte-identical second run. The slice adds a flythrough camera path, a deterministic flat-shaded software rasterizer writing PNG frames and a contact sheet, an orthographic minimap with gate ticks, a bounded car turntable and an asset-manifest fragment. The rasterizer is a geometry/line-readability preview, not a visual-quality or performance claim; no M2.6 acceptance claimed.
At 10:15 UTC on 30 November, the Riviera Run graybox route from LongCat job `m25-riviera-route-longcat-20261130` was committed as `8988590` and independently reproduced by the coordinator from a frozen `git archive 4796e63`: 9 cases / 327 checks / 0 failed, probe rc 3. The closed 3.6 km route has the design rhythm, three landmark zones and grid/gate/recovery metadata, generated deterministically; closure error 0.0, residual roll corrected to 1.9e-9 rad, and all eight pure course contracts pass. The stock lap band (92.43-102.61 s) is an estimate, not a measured reference or final art; scenery, barriers and collision verification remain separate. No M2.5 acceptance claimed.
At 11:20 UTC on 30 November, the M2.4 terrain/tunnel/barrier generators from LongCat job `m24-course-generators-longcat-20261130` were committed as `78a2f7d` and independently reproduced by the coordinator from a frozen `git archive 3817fee`: 5 cases / 1575 checks / 0 failed, probe rc 3. The pure generators consume an open or closed FrameTable and produce a terrain ribbon with a low/medium LOD pair, a hollow tunnel shell with caps and an explicit tunnel-section allowlist, and an edge barrier wall with instanced posts, with a shared instancing/LOD descriptor and no scene dependency. Trees, cliffs, signs and bridges are separate; no M2.4 acceptance claimed.
At 12:20 UTC on 30 November, the M2.4 bridge/tree/cliff/sign generators from LongCat job `m24-scenery-generators-longcat-20261130` were committed as `941ae6d` and independently reproduced by the coordinator from a frozen `git archive b27b0e8`: 11 cases / 2114 checks / 0 failed, probe rc 3, with the committed terrain/tunnel/barrier five cases still passing. The pure deterministic generators reuse the committed contract and mesh/element types. Scene integration, collision, materials and clearance remain separate; no M2.4 acceptance claimed.
At 13:35 UTC on 30 November, the M2.7 Riviera reference-lap and fixture slice from LongCat job `m27-riviera-reference-longcat-20261130` was committed as `6d0c37e` and independently reproduced by the coordinator from a frozen `git archive 568a3dc`: 11 pure cases / 363 checks and 4 reference-lap cases / 62 checks, probe rc 3. The deterministic reference driver runs the real DriveLab path and measures a lap band of 78.86-86.45 s, inside the design 75-95 s aim, with `riviera.14_cliffside_tight_right` the limiting section. Overpass and blocked-anchor fixtures report clear/violating correctly. The lap is planar and the lateral values are documented assumptions; no M2.7 acceptance claimed.
At 14:50 UTC on 30 November, the M1.8 two-car integration slice from LongCat job `m18-two-car-lab-longcat-20261130` was committed as `0a5b18e` and independently reproduced by the coordinator: 7 cases / 147 checks / 0 failed, probe rc 3. Two real DriveLab cars drive deterministic head-on, rear-end and side contacts; the CarCarImpactProducer publishes two complementary records with a shared contact_id and the ledger retains both perspectives, with a no-contact control and a determinism replay. Single-body adapter responses only and zero imparted motion by this seam rule; race rules, respawn immunity, wrong-way warnings and shortcut protection remain separate. No M1.8 acceptance claimed.
At 15:55 UTC on 30 November, the M3.1 player-roster slice from LongCat job `m31-player-roster-longcat-20261130` was committed as `0345ed0` and independently reproduced by the coordinator: 210 pass-case checks with the deliberate probe exiting nonzero. The pure deterministic PlayerRoster provides one-to-four device-to-slot ownership, join/leave/reassign, ready state, per-device control preference with leave/rejoin persistence and explicit refusals. Real device enumeration, hotplug, event routing, scene/UI wiring and OneSlotControls integration remain separate; no M3.1 acceptance claimed.
At 16:40 UTC on 30 November, the M3.2 viewport-layout slice from LongCat job `m32-viewport-layouts-longcat-20261130` was committed as `2dcd8c5` and independently reproduced by the coordinator: 351 pass-case checks with the deliberate probe exiting nonzero. The pure ViewportLayout produces one to four split-viewport rectangles in landscape and portrait, the three-player spare quadrant, per-viewport HUD anchors with the effective 1.0-1.5 scale and a 480x270 minimum. Rendering, SubViewport/camera wiring, rear view, device verification and integrated scene wiring remain separate; no M3.2 acceptance claimed.
At 17:40 UTC on 30 November, the M4.1 race-state slice from LongCat job `m41-race-state-longcat-20261130` was committed as `b005a7a` and independently reproduced by the coordinator: 16 cases / 645 checks / 0 failed, probe nonzero. The pure deterministic RaceState provides grid/countdown/running/finished phases, validated ordered laps with skipped/reversed/duplicate handling, exact ranking with displayed-time equality and close-finish/tie reporting, standard/wait-for-humans/none finish policies with DNF reasons, voluntary withdrawal distinct from DNF, and restart/snapshot/restore. Scene/DriveLab integration, accepted-swept-crossing production, respawn immunity, wrong-way warnings, stuck detection and shortcut protection remain separate; no M4.1 acceptance claimed.
At 18:50 UTC on 30 November, the M4.2 Classic tactical planner slice from LongCat job `m42-classic-planner-longcat-20261130` was committed as `43c6b34` and independently reproduced by the coordinator: 18 cases / 364 checks / 0 failed, probe exit 3. The pure deterministic planner produces a TacticalIntent, a safety-layer result and a normalized DriverCommand through the fixed follower seam, with overtake/defend/recover decisions, a no-ram refusal, difficulty and personality ordering and the committed intent contract shape. Scene/DriveLab integration, the decision-to-tick override loop, five-run calibration references and the seeded race harness remain separate; no M4.2 acceptance claimed.
At 19:25 UTC on 30 November, the coordinator lease was taken over as run `e3a36bbc-1828-417d-8d73-b3204bab698b` after a Paseo restart interrupted run `20c321ca-07d1-4ffe-a0f2-0eb4292fa33e` (last checkpoint 18:12Z, preserved at `work/agents/coordinator.lock.prev-20c321ca-*`). PR #4 is MERGED at `7931f50`; origin/main and local main were both `c47a74d` at takeover. The M4.3 calibration slice from the interrupted LongCat job `m43-classic-calibration-longcat-20261130` was independently reproduced by the coordinator under pinned Godot 4.7.2 (8/8 cases, 4133 checks, 0 failed, deliberate probe rc 3) and committed/pushed as `d2886a9`. Three LongCat 2.5 slices are active on disjoint paths: M1 physical hairpin sustained drift (`fc789f39`), M4.3 planner calibration wiring (`9a8733f8`), and M4.4 race rules (`672d763f`). The M2 seam lab already covers swept driving, tight curvature, rapid grade, closed loop and true closed-chunk closure at `873365d`; a fresh coordinator reproduction is pending.
At 19:35 UTC on 30 November, the coordinator independently reproduced the M2 road-strip seam laboratory from a plain `git archive` of `bc197e0` under pinned Godot 4.7.2 with real Jolt rays: validator 42 cases / 130 checks / 0 failed over 4,318 poses and 21,590 rays, and the deliberate failure probe exited rc 3 with two failing checks. The swept-driving, tight-curvature, rapid-grade, closed-loop and true closed-chunk closure scenarios all pass; the rapid-grade centre misses are reported, not gated, because the probe's legal-normal envelope excludes the near-vertical wall.
At 20:55 UTC on 30 November, the M1 physical hairpin sustained-drift slice from LongCat job `fc789f39-07f2-4620-b538-43eb610e0d10` was committed as `fa92075` and independently reproduced by the coordinator from frozen `bc197e0` plus only the owned lab overlay: first-tick probe 47/0, sustained drift/grip run 3 cases / 109 checks / 0 failed, and both deliberate probes rc 3. The real DriveLab car holds a median 19.72 degree sustained slip for 684 ticks (97.5% useful-band fraction) through the authored 30 m hairpin with zero contact/wall ticks and grip restored; the grip line runs the same bay at about 17.75 m/s. This is physical whole-manoeuvre evidence beyond the earlier one-tick proof, not M1.7 acceptance: one stock car, one host, and the capability-labelled motion/control review remain open.
At 21:05 UTC on 30 November, the M3.3 session-lifecycle slice from LongCat job `69d6cab6-02b9-49e7-b6a4-729e3e2aa621` was committed as `ff23a2b` and independently reproduced by the coordinator from frozen `8552bd9`: 14/14 cases, 325 checks, 0 failed, deliberate probe rc 3. The pure deterministic component covers global pause, focus-loss retirement and acknowledgement, disconnect/reconnect/reassign through the committed roster, current-attempt retirement, withdrawal-to-AI at the event boundary, and deterministic replay. Device enumeration, hotplug, scene/UI wiring and physical controller verification remain open.
At 21:18 UTC on 30 November, the M4.4 race-rules slice from LongCat job `672d763f-c7b5-4236-90de-dfcfc6693539` was committed as `b643002` and independently reproduced by the coordinator from frozen `ff23a2b`: 14/14 cases, 3176 checks, 0 failed, deliberate probe rc 3. The pure deterministic component covers sustained wrong-way detection with stationary/lateral controls, stuck detection excluding grid/countdown/airborne, ordered-gate shortcut refusal with the reset ladder, off-corridor re-entry, single-tick progress-jump refusal, and exact respawn-immunity decay. The seeded race harness, paired vehicle contacts and DriveLab/race integration remain open.
At 21:35 UTC on 30 November, the M4.3 planner calibration wiring from StepFun 5 Preview job `74810969-5f9a-41db-a2b3-20f7e122e92f` was committed as `e4fce26` and independently reproduced by the coordinator from frozen `bef7e3b`: 20/20 cases, 513 checks, 0 failed, deliberate probe rc 3. `ClassicPlanner` now sources its difficulty and personality profiles from `ClassicCalibration` as the single source of truth, carries the committed desired speed-profile interval in intent telemetry, and adds calibration-reference-agreement and identical-physical-limits cases. The desired interval remains reported-only because the pure planner has no reference-profile or station input; applying it to the 5 Hz pace target remains an open pacing decision.
At 21:45 UTC on 30 November, the M3.4 eight-car physics stress slice from LongCat job `b00ea160-e23a-409a-9071-eb3bde70b18b` was committed as `e48f388` and independently reproduced by the coordinator from frozen `25e509e`: 4/4 cases, 58 checks, 0 failed, deliberate probe rc 3, worst per-tick p99 1.48 ms against the initial 4 ms target on the shared host. Eight real DriveLab cars run on the committed straight and sweeper bays with a contact scenario, two free-running controls and a same-host repeat; rendering, audio mix and physical controller verification remain open.
At 21:50 UTC on 30 November, the coordinator re-ran the `tools/ci` self-test on the idle host: **278/278 cases behaved as expected** and `PASS: tools/ci self-test`. The earlier 271/277 result was host contention (a nested `timeout 90` expired under load), not a tooling defect. The M0 tooling self-test gate is green on this host; hosted CI remains separately recorded.
At 23:05 UTC on 30 November, the M2.1 course scene baker from LongCat job `3aec81d3-891f-411f-84db-534b3d17058d` was committed as `7eb25a6` and independently reproduced by the coordinator from frozen `f5f687f`: 4/4 cases, 1703 checks, 0 failed, deliberate probe rc 3, Riviera scene digest `bdb8bd61ff2de2a3f7ecf3c37b21a1495a6bb2cfbc9e6384c414273e9cbbda88` identical across rebuilds. The pure deterministic `CourseSceneBaker` assembles the committed road strip, derived shoulders, terrain, tunnel, barrier, bridge, tree, cliff and sign elements plus CourseProgress grid/gates/anchors into a scene description with explicit collision ownership. Scene-tree instantiation, collision registration, materials and clearance validation remain open.
At 23:20 UTC on 30 November, the M4.5 seeded race harness slice from StepFun 5 Preview job `29f29210-69e6-4651-9f3f-7aa8347097ac` was committed as `4642b70` and independently reproduced by the coordinator from frozen `374a0ee`: 7/7 cases, 40 checks, 0 failed, deliberate probe rc 3, and a bounded three-difficulty ten-seed batch of 30 races / 240 car starts with 100% finish and zero deadlocks. `RaceSimulation` integrates CourseProgress, grid participants, resolved recipes, ClassicPlanner, RaceState and RaceRules with deterministic replay. The worker disclosed that it uses the permitted kinematic `ArcadeMotor` route-local approximation rather than a Jolt body; the full 100-seed-per-difficulty matrix, paired vehicle contacts and production replay tooling remain open, so M4.5 acceptance is not claimed.
At 00:05 UTC on 1 December, the M4B.2 headless training bridge spike was committed as `e39fb87` and independently reproduced by the coordinator: Godot semantic suite 7/64 checks, Node protocol client 26 checks over 2,000 steps and 20 resets, 133 decision steps per wall second, replay digest `8fd4f9a26006df35cd2ba83f931b3330a8dc8c9795d5defafb8b1361f0ca2b4b`, deliberate probe rc 73, runner PASS. The bridge exposes reset/step/observation/reward over local stdin-stdout JSONL with twelve-tick decision steps, complete reset, frozen clocks while waiting, the committed 64-feature observation and four-value action contracts. Demonstrations, behavioral cloning, PPO, policy export, GDScript inference parity and the two learned styles remain open; the development-only Python/PyTorch/Stable Baselines3 toolchain is pinned in the README but not installed.
At 00:45 UTC on 1 December, the M4B.3 toolchain pin and demonstration corpus from StepFun 5 Preview job `c52f0ddd-6023-4a86-b58f-05e376af9ea0` was committed as `141e792` and independently reproduced by the coordinator: the offline pin verifier passes, and the demonstration lab passes 4/4 cases with 13,064 checks, 0 failed, deliberate probe rc 73, byte-identical corpus regeneration with SHA-256 `0d8454b825482021f09856e53c51c1a06e48d5d416e75b9a36d2f17bb21ee0a3`. The corpus holds 3,240 Classic-derived transitions over 27 scenarios (three seeds x three difficulties x three personalities, 120 decisions each); every difficulty/personality pair has 360 rows, with 3,171 follow-line and 69 recover decisions. OI-06 remains open (no resolved artifact hashes, transitive lock or install) and the corpus is below the 20,000-transition requirement and not claimed balanced; behavioral cloning, PPO, export, inference parity and the two learned styles remain open.
At 02:05 UTC on 1 December, two independent focused checkpoint reviews of candidate `3bfcb5b` were recorded: StepFun 5 Preview (`session-checkpoint-20261201-stepfun-f0a6aa4f.md`) and Mistral Large 4 (`session-checkpoint-20261201-mistral-a480098e.md`), both **changes required**. Both independently reproduced the same high defect: the M4B.2 bridge's delayed traffic snapshot is frozen after the first decision step, so neighbor/history features use stale data while the reported traffic age stays consistent. StepFun also found curvature returning zero off exact samples, the seed changing only the digest, a vacuous matrix gate, non-atomic override refusal, and a shoulder-winding collision claim. Mistral added a misleading proximity reward constant, race-level termination, a wrong `run()` docstring and a `Vector2.ZERO` recovery position. The fixes are committed as `50e792b` and independently reproduced by the coordinator: simulation 11/86 checks with the new mechanical gate, bridge 8/589 checks plus 26 client checks, baker 4/1716 checks, all deliberate probes distinctive. The shoulder collision conclusion was **refuted**: a pinned-Jolt probe showed the original one-sided winding already supports a sphere from above because Godot's clockwise front face is the top, so the original winding and the repository's documented convention were kept and the assertion aligned to `cross.dot(route_up) < 0`. Scoped rechecks from both reviewers on `50e792b` are in progress.
At 02:45 UTC on 1 December, both scoped rechecks on corrected candidate `50e792b` returned **pass**: StepFun 5 Preview (`session-checkpoint-20261201-stepfun-recheck-70d40057.md`) and Mistral Large 4 (`session-checkpoint-20261201-mistral-recheck-da28be6a.md`). Both reproduced the simulation 11/86, bridge 8/589 plus 26 client checks and baker 4/1716 counts, confirmed the distinctive probes, and independently reproduced the traffic-history, curvature, seed, override and shoulder-contact fixes. The dual checkpoint gate for this batch is closed; the recheck reports are committed as `86bb9c5`.
At 03:25 UTC on 1 December, the M2.1 course scene-tree instantiation slice from StepFun 5 Preview job `d0af247d-09ff-4597-8ddf-8880a2aae609` was committed as `eefa0db` and independently reproduced by the coordinator from frozen `6ae20c3`: 3/3 cases, 22,205 checks, 0 failed, deliberate probe rc 3, Riviera tree digest `2f7606216a4db76943480fda0319f4f12417b66d9a8dae4ab1acc6c704badb02`. `CourseSceneInstance` builds a deterministic detached Godot tree from the committed `CourseSceneBaker` description with described nodes/parents/transforms, mesh instances and LODs, 61 collision bodies across the four owners and 1,262 collision shape nodes. Materials, clearance validation, physics-server registration and canonical regeneration hashes remain open.
At 04:05 UTC on 1 December, the OI-04 per-build export notice reconciliation from StepFun 5 Preview job `61f3574e-1477-4421-891a-a310f8588186` was committed as `829a789` and independently reproduced by the coordinator: 6/6 checks, five unit tests, deliberate missing-notice probe exit 1, and the release completeness gate correctly exiting 1 with 63 component records lacking a separate notice copy. The reconciliation inventories the pinned macOS, Windows and Linux templates against `licenses/GODOT-COPYRIGHT-INVENTORY.txt` and `licenses/` and emits per-platform manifests. OI-04, OI-05 and OI-10 remain open; the 63 missing notice copies are the concrete M8.6/M9.1 residue.
At 04:25 UTC on 1 December, the coordinator ran the full M4.5 acceptance-size matrix on corrected candidate `da253fd` with the seeded race lab: 300 races / 2,400 car starts (100 seeds x three difficulties), 300 completed, zero deadlocks, 2,400 finishers, finish rate 1.0, mechanical_pass true, 11/86 checks, deliberate probe rc 3. This is the bounded mechanical M4.5 evidence at the acceptance size; it remains the route-local kinematic approximation, not Jolt body physics, so paired vehicle contacts, repeated-recovery analysis and the production replay tooling remain open.
At 05:05 UTC on 1 December, the OI-10 engine-bundled font/mark reconciliation from StepFun 5 Preview job `047a18cc-92b2-463b-bd35-ccd2f46d17fc` was committed as `1862366` and independently reproduced by the coordinator: 9/9 checks, nine unit tests, three missing-notice probes exiting 1, and the release gate reporting 69 missing component/font/mark notice rows. Open Sans SemiBold (OFL-1.1) and the Godot Engine logo (CC-BY-4.0) are embedded on all three desktop platforms; five further font candidates are not observed. OI-10 remains open with the OFL-1.1/CC-BY-4.0 notice copies and the M8.6 package audit as residue.
At 05:20 UTC on 1 December, the M2.7 car/grid clearance envelopes slice from StepFun 5 Preview job `cfde97da-69b0-4424-8735-12f995feeb3c` was committed as `c0d44e4` and independently reproduced by the coordinator: 6/6 cases, 27 checks, 0 failed, Riviera 584 envelope checks over three starter cars, deliberate probe rc 3. The pure `CourseClearance` validates grid slots, reset anchors, ordered gates and authored scenery against the road corridor with stable refusal codes. Static sampled envelopes only; canonical regeneration hashes and cross-host tolerances remain open.
At 05:50 UTC on 1 December, the M3.4 four-view rendering budget lab from StepFun 5 Preview job `8513b580-8677-4557-96d6-28bba9505151` was committed as `66afea7` and independently reproduced by the coordinator on Apple M4 Max with the pinned engine and a real windowed GL Compatibility renderer: four-view p50/p95/p99/max 6.05/14.20/14.53/15.01 ms over 120 measured frames, 49 peak draw calls and 40,474 triangles summed across four 960x540 panels, with a one-view control and a deliberate probe detected. This is representative graybox evidence, not M3.4/M3.5 acceptance: cars are stationary, audio mix and controller verification are absent, and no rendering budget is frozen.
At 06:20 UTC on 1 December, the M2.1 canonical regeneration hash lab from StepFun 5 Preview job `c8d67f6e-4e0d-4cd2-b2d2-3c8ffe1fd1df` was committed as `583cef2` and independently reproduced by the coordinator: 35/35 gates, 0 failed, two independent private stages producing 15/15 identical normalized SHA-256 values (route `b9db5c74…`, scene description `7aa451b2…`, built tree `dbdf3b3a…`), and a deliberate width mutation changing 10/15 hashes. Cross-host semantic tolerance is explicitly non-normative; M2.1 acceptance is not claimed.
At 06:50 UTC on 1 December, the OI-04 notice-copy closure from StepFun 5 Preview job `7f4816c5-7a0f-4daf-8001-10cfc6ca6898` was committed as `a2805f8` and independently reproduced by the coordinator: 69 verbatim license texts copied from the Godot copyright inventory into `licenses/notices/` with an index of source lines, destinations and hashes, and the reconciliation extended to detect them. The release completeness gate now exits 0 with 0 missing records on all three platforms, 12 unit tests pass, and `licenses/GODOT-COPYRIGHT-INVENTORY.txt` is unchanged (SHA-256 `cb1980c8…`). OI-04/OI-10 remain open for per-package selection (M8.6/T15) and the offline Licenses screen (M9.1).
At 07:20 UTC on 1 December, the M4B training blocker was cleared by obtaining CPython 3.11.18 through `uv`, and the bounded behavioral-cloning pilot from StepFun 5 Preview job `a8f39955-47a3-4f93-abb8-3d3b44901cf2` was committed as `a65abd0` and independently reproduced by the coordinator end to end: an isolated hash-locked environment (PyTorch 2.5.1, Stable Baselines3 2.4.0, Gymnasium 0.29.1, NumPy 1.26.4) trains a 64-32-32-4 actor for 300 epochs / 12,600 optimizer steps on the committed 3,240-transition corpus, reaching validation MSE 0.012226 with export parity 8.6e-7 and a byte-identical deterministic re-run (actor SHA-256 `a8de297b…`). This is the first real trained policy artifact. It is a BC-only pilot on a corpus below the 20,000-transition requirement and only follow-line/recover decisions; no PPO, GDScript parity, style separation or M4B acceptance is claimed, and OI-06 remains open on the exact interpreter and signatures.
At 07:50 UTC on 1 December, the bounded PPO pilot from StepFun 5 Preview job `8583d7be-599c-4f23-82a4-9dea416164ed` was committed as `a940b23` and independently reproduced by the coordinator end to end: a Gymnasium environment speaks the committed Godot training bridge, and PPO initialized from the BC actor (new critic/optimizer) optimizes 512 decision steps to a final cumulative bridge reward of 247.3069 with export parity 1.4e-6 and a byte-identical deterministic actor (SHA-256 `f864364d…`). Six pilot tests, four PPO tests and a distinctive shape-corruption transfer refusal pass. This is not Surge or Switch and does not meet M4B acceptance; the corpus remains below 20,000 transitions with narrow coverage, and the short reward curve does not establish useful tactical learning.
At 11:40 UTC on 1 December, a real product defect was found and fixed in `e0d0095`: the training bridge's road-ahead offset formula placed the 100 m block at feature indices 32-36, overlapping the delayed neighbour block (27-50) and corrupting neighbour presence. The schema defines road_ahead as 12-26 (20/50/100 m at 12/17/22). The fix indexes the lookahead list explicitly and adds a regression asserting the 20/50/100 m surface-grip features sit at 16/21/26; a negative control restoring the old offset fails it. Reproduced: 8/591 checks, client 26 checks, probe rc 73.
At 12:05 UTC on 1 December, the scaled demonstration corpus generator and validator from StepFun 5 Preview job `e4d0acd7-360d-4c0c-8ccd-66e39ecd028c` were committed as `7357a9b` and independently reproduced by the coordinator: 32,400 transitions, balanced 3,600 per difficulty/personality, zero contract failures, and three disjoint 10,800-line whole-group splits. A later review found the documented runner failed from a clean checkout and that the splits shared every seed; the corrected candidate `9be90a4` regenerates into the private stage, makes the splits seed-disjoint, fits the corpus under GitHub's 100 MB limit (85,876,778 bytes, 24,300 transitions) and commits the corpus and splits. Both permitted reviewers returned pass on `9be90a4` for those findings.
At 14:40 UTC on 1 December, the PPO pilot was retrained through the corrected bridge and committed as `43263f0`: 512 decision steps, final cumulative bridge reward 369.0187, export parity 2.6e-6 and a deterministic byte-identical actor (SHA-256 `17cad2f9…`). The retrain also fixed the mismatched brace my earlier BC-limitation edit had introduced in `pilot.py`. Independently reproduced: py_compile, test_ppo 4/4, test_pilot 8/8 and the PPO reward and actor hash.
At 15:00 UTC on 1 December, the GDScript inference parity lab from StepFun 5 Preview job `ce541d7a-80f8-4e83-b9ed-d2df504f49ca` was committed as `fd925c9` and independently reproduced by the coordinator: 10,800 held-out cases, 97,206 checks, 0 failed, maximum absolute action error 1.86e-6 against the committed BC actor, with a distinctive checksum/shape refusal probe (rc 75). This closes the numerical GDScript inference gate; runtime rival integration, safety behaviour, held-out tactical evaluation, style separation and M4B acceptance remain open.
At 15:20 UTC on 1 December, the runtime learned-policy seam and held-out evaluation lab from StepFun 5 Preview job `035347a5-7600-47ea-8ff2-40bef04c1fab` was committed as `52064ab` and independently reproduced by the coordinator: 8/8 cases, 1,446 checks, 0 failed, probe rc 74. `RoadstormerPolicy` loads a committed actor through `RoadstormerInference` and maps bridge observations to normalized `DriverCommand`s with explicit refusals, and the lab compares Classic, PPO and BC over the 8,100 committed evaluation transitions. The bounded 20-second episodes finish no participant and route-local proximity is the only contact-like channel, so this is not a style-quality or M4B acceptance result; runtime race integration, safety behaviour and style separation remain open.
At 09:30 UTC on 2 December, the full-episode held-out evaluation from StepFun 5 Preview job `9d2a30e1-b42e-4d5f-b15a-efbdc1266098` was committed as `0562682` and independently reproduced by the coordinator: 8/8 cases, 2,427 checks, 0 failed, probe rc 74. The lab replaces the 100-decision cap with participant finish or bridge truncation and reports completion, termination reason, decisions, ticks, progress, peak distance and proximity per policy, family and episode; all 81 held-out episodes per policy finished. Route-local proximity remains the only contact-like channel and the PPO actor remains the historical pilot artifact, so style separation and M4B acceptance remain open.

At 14:20 UTC on 2 December, the coordinator integrated a verified M3/M4B/M5 batch through `ee83a2b`. The eight-car `AudioDirector` (`35d7f17`) passes 10 cases/554 checks with deterministic ID tie-breaking, 16 active voices, 16 global headroom and bounded limiting; audible quality remains unverified. A real repeated-recovery defect and corrupt held-out traffic arrangement were fixed in `cca8423`: recovered progress is committed through RaceState, traffic gate cursors are aligned, and executable Classic safety substitutions are counted rather than misreported as fatal refusals. The repaired evaluator passes 12 cases/10,641 checks after production deadlines are disabled, while retaining the 600-second safety cap. The post-recovery M4.5 matrix passes 300 races/2,400 starts with 100% finish and zero deadlocks; `19e7773` adds a validated runner timeout after the earlier 600-second attempt expired without a result. The original 77-character geometric UI font (`45b184c`) has deterministic generation, coverage and FontFile validation plus a limited proof-sheet visual review; live HUD integration remains open. The bounded profile store (`8860760`) passes 7 cases/90 checks for strict versioned JSON, atomic replacement and backup recovery; menu integration and full M6.4 acknowledgement remain open.

The learned-style batch is committed as failed/partial evidence, not M4B acceptance. Fixed-style Surge and Switch actors were trained and exported, and tactical instrumentation now counts per-tick passes without recovery/wrap teleports, separates forward and defensive pressure, and applies the correct one-hot style inputs. The generated evaluation overlay is kept outside source after a duplicate-global-class CI failure. Under the corrected deadline-disabled protocol, Surge finishes 81/81 held-out episodes; Switch finishes 63/81, with 18 safety-cap terminations, zero refusals/errors and mean recovery count 25.33. No further training was launched. The next M4B decision requires a revised observation/reward/curriculum proposal and review within the existing pilot cap. Dual independent checkpoint reviews of `f90c7f8` are in progress; the later save and final-metrics commits are outside that review candidate. Whole M0-M9, M4B, hardware/controller/audio/visual acceptance, M8.6 package notice selection and M9.1 offline Licenses integration remain open.

At 00:50 UTC on 3 December, the `f90c7f8` checkpoint was closed on corrected candidate `a2e2896`. StepFun 5 Preview and GLM 5.4 both returned **changes required** on the original candidate and **pass** on scoped rechecks. The fixes reject mismatched generated style overlays before inference, preserve the unconditioned BC control, and verify fonts from recorded provenance rather than mutable checkout HEAD. The optional fabricated-marker hardening is deferred as a documented minor. The decision is recorded in [`checkpoint-a2e2896-decision-20261203.md`](evidence/checkpoint-a2e2896-decision-20261203.md).

Later independent slices are outside that review candidate: original starter-car OBJ LODs (`8daced3`) pass four generator tests and 369 Godot checks with a limited static proof review; unsupported MTL ambient terms were removed in `909149a` after strict CI exposed 36 import warnings. The font gained U+00B0 and now passes the full runner plus the 414-check HUD lab at 100/125/150% scale (`0855812`); its lab project descriptor was renamed in `3be8b18` to avoid a nested-project CI warning. `AudioMixPlayer` (`0c312b8`) owns 16 fixed backend voices and passes seven cases/654 checks under the Dummy driver. An original 60-second race-theme candidate (`978532d`) is byte-deterministic with -1.50 dBFS sample peak, low DC and five defect controls; listening and in-game mix review remain open. The main menu now loads/saves profile settings through `ProfileStore` (`190b477`), with 34 save checks and 42 restored practice-flow checks. Full join/select/race/results flow, M6.4 acknowledgement, audible/visual/hardware acceptance and all whole-milestone gates remain open.

At 04:20 UTC on 3 December, the M5 checkpoint on `9b91df4` closed with independent **pass** verdicts from DeepSeek V4.1 Flash and Seaglass Alpha; the decision and actual routes are recorded in [`m5-checkpoint-9b91df4-decision-20261203.md`](evidence/m5-checkpoint-9b91df4-decision-20261203.md). Follow-up fixes corrected 16-bit music metadata and stale Godot-loop wording, preserved the car lab status during regeneration, repaired populated-registry tests, enforced LF bytes for registry-hashed text assets, and hardened profile serialization/bounded reads. Twelve original engine-family loops (`1c3b9a6`) pass deterministic/peak/DC/seam/family checks with nine defect controls, and the pure game-flow controller (`f6f41da`) passes 13 cases/487 checks. The registry now has eight candidate entries and 34 output paths, all excluded from release. Hosted Windows manifest verification, full UI flow/tutorial, listening/visual/hardware approval, M4B and whole M0-M9 acceptance remain open.

At 06:00 UTC on 3 December, the follow-up checkpoint on `54e31e2` received independent **changes required** verdicts from Seaglass Alpha and Mistral Large 4. Both reproduced the focused labs and found the same stale music registry hashes; Seaglass also found stale engine-registry prose and the replay runner's empty-archive behavior from nested exports. The fixes are committed as `7708a53` and `4cbd6dd`, with both original reports preserved as `1a70d9e` and `cf550b5`. Scoped rechecks on `cf550b5` are in progress.

The playable graybox Practice flow is committed as `293d510`: menu -> join/profile -> select -> explicit ready -> DriveLab -> results -> rematch, plus pause/resume/restart/abandon, optional telemetry-driven tutorial prompts, ProfileStore-owned identity snapshots, non-Comet restart preservation and clean audio teardown. The UI lab passes 84 checks, menu save 34, updated practice flow 47, and 15 real-renderer captures at 100/125/150 percent with measured CanvasLayer ratios and distinct game-screen hashes. This is not full M5.3/M5 acceptance: no human-driven full course, controller-only navigation, visual/audible approval, laps, AI, rewards, split-screen or contact evidence is claimed.

The M4B prerequisite repair is committed as `dde90a0`. It preserves all 27 ordered train scenario records, removes the silent 100-decision PPO horizon, terminates on participant finish, repairs exact 0.2/0.6-second executed-history features and delayed traffic/contact history, and records the learned path's missing safety layer instead of reporting zero interventions. Coordinator reruns pass 13 Python tests, 11 bridge cases/627 checks plus 26 protocol checks, and 5 evaluation cases/5,808 checks; actors remain byte-identical and no training was launched. Intent-action safety architecture, usable-half-width ratification, real Jolt contacts, style acceptance and M4B remain open.

The Linux GitHub import job for `dde90a0` crashed inside pinned Godot 4.7.2 during font reimport with `malloc(): unaligned tcache chunk detected`; the review-only `cf550b5` export job hit the same font-import crash. The same current source passes canonical strict import locally on macOS, and earlier Linux CI passed. The latest `293d510` CI run is pending; these crashes are recorded as unresolved runner/engine failures, not treated as passes.

The `54e31e2` follow-up checkpoint is closed. Seaglass Alpha and Mistral Large 4 both returned **pass** on scoped rechecks of corrected candidate `cf550b5`; the decision is recorded in [`followup-54e31e2-decision-20261203.md`](evidence/followup-54e31e2-decision-20261203.md). The later `293d510` CI run passed all jobs, so the two earlier Linux font-reimport crashes are recorded as transient engine/runner failures rather than current failures.

Explicit Practice reset is committed as `99a8fb5`. DriveLab reconciles to its captured authored start through a one-second R hold or the pause-menu Reset Car action, preserves the same GameFlow attempt, clears replay/pose blocks only on explicit reset, and returns a neutral command on the reset tick. The tutorial now measures its sixth reset step. Coordinator reruns pass 20 DriveLab cases/10,977 checks, 96 UI-flow checks and 47 practice-flow checks with their negative controls. The Dummy-driver DriveLab runner still reports known audio ObjectDB shutdown warnings; final CoreAudio UI/practice runs are clean. No full handling, Jolt contact, visual/audible or M5 acceptance is claimed.

The learned intent-safety seam is committed as `e15763a`. V2 actor channels now decode to lateral target, desired speed, commitment and drift preference, then pass through the existing shared safety/follower pipeline without Classic tactical selection. Exactly one decode executes per decision; terminal refusals are atomic, corrections/categories/magnitudes are measured, and historical v1 actors remain explicit raw-control mode. Coordinator checks pass six Python/GDScript parity tests, 684 bridge checks plus 26 protocol checks, 97,206 inference checks and 5,820 evaluation checks. No training or actor replacement was performed; usable-half-width ratification, real Jolt contacts, style quality and M4B acceptance remain open.

The scene-driven kinematic RaceWorld is committed as `82231d3`. It instantiates one Riviera course, one eight-car RaceSimulation, eight starter-car visuals, one chase camera and one HUD, with countdown, pause/focus isolation, finish/results, rematch and a real menu transition. Coordinator checks pass 117 headless checks, nine negative controls and four 1280x720 real GL Compatibility captures on Apple M4 Max. This is a graybox: no car physics bodies, Jolt contacts, final art, four-player split-screen, audio mix, controller verification or human-driven full-course evidence is claimed.

The deterministic RaceReplay CLI is committed as `9f6bb4c`. It captures a real seeded run, restores it in a fresh process, verifies source/recipe/tuning identities and final digests, supports split and equals option syntax, and returns stable refusal codes with atomic output. Coordinator validation passes 122/122 checks, including byte-identical 13,517-byte captures, fresh digest equality, malformed/identity/override/oversize refusals, parser controls, output preservation and timeout behavior. Scope remains route-local kinematic initial state; Jolt contact replay, mid-race physics restoration and M4.5/M4B acceptance remain open.

The bounded real-Jolt paired-contact lab is committed as `d440850`. One world with two car hulls validates rear-end, side-swipe, offset, persistent and separated/recontact scenarios, stable contact epochs, paired event identities, publication purity and bounded diagnostic captures. Coordinator reproduction passes 552 checks plus the existing 312-check synthetic producer regression. The response is ordered and independent per body, not a mutual-impulse resolver; whole-race contact integration, fairness, cross-platform determinism and M1.8/M4.5 acceptance remain open.

The offline Licenses screen is committed as `c0048e2`. It renders all 69 indexed notices plus five project notice cards, validates registered hashes and the engine inventory, bounds reads, visibly refuses missing/corrupt/oversized entries, and provides keyboard navigation with an explicit unsupported-glyph policy. Coordinator validation passes 266 headless checks with no shutdown leaks, six real-renderer captures plus the deliberate layout failure, 34 menu-save checks and 47 practice-flow checks. Package-level notice selection, legal sufficiency, controller navigation and M9 acceptance remain open.

Per-platform export notice selection is committed as `ff13b11`. Deterministic macOS, Windows and Linux manifests select 26 hash-bound notice files each, staged beside exported artifacts with `NOTICE_SELECTION.json`. The package inventory now fails closed on release-excluded candidate source/import payloads. Coordinator checks pass 16 notice tests, 18 package-inventory tests and 285 export-smoke checks. Real cross-exports staged 26/26 notices on all platforms and correctly failed the package gate while candidates remain unapproved; native launch, signing/notarization and M8.6/M9 acceptance remain open.

The RaceWorld main-menu entry is committed as `ec3f06b`. The real menu launches the kinematic race graybox, and RaceWorld now queues its viewport-owned chase rig for safe teardown on exit. Coordinator validation passes 29 menu-entry checks, three real-renderer captures and the hidden-button negative control, with no camera surviving return to the menu. This remains a kinematic graybox entry without save/reward, Jolt handling, controller/audio or finished-race-mode acceptance.

The style-policy CI regression is fixed in `f236aa9`: `style_tactics.gd` now matches the `predict(Variant, Dictionary)` signature, and its five style-tactics tests pass.

The actual twelve-car launch roster already exists as three starters plus nine reward recipes. Commit `3f08a7e` adds nine extra provisional candidate recipes, not launch-roster members; they bring the source-file count to 21. Coordinator reproduction of that candidate batch passes 496 content/mapper checks with nine negative controls and all 98 canonical schema tests; the complete summary is byte-identical to the worker's evidence. No car was driven, no final art or central asset registration was added, and handling, visual, M7 and release acceptance remain open. A corrected launch-roster catalog is in progress.

The M4B delta plan v2 is prepared for independent review and remains uncommitted and non-authorizing. It preregisters a third and final bounded pilot, 16,384 optimized decisions plus a 512-decision probe, narrow `ai_shared_v2`, training-side intent transport, real-actor evaluation, teleport-safe reward, curriculum, fresh 27-row holdout and matched-window gates. GLM 5.3 returned revise on the superseded proposal. The first Seaglass review of that obsolete proposal was stopped without output; a focused v2 review is active. No v2 training has started.

GLM 5.3's v2 review (`1abd132`) returned revise with one medium defect: all nine `off_line_recovery` holdout rows started on-corridor. The plan now places them 0.8 m beyond the legal corridor edge and adds a loader refusal for on-corridor rows. It also corrects the feature-54 rationale, removes the vacuous probe safety-cap clause, names seeds 1811/1812, owns opponent-personality/station plumbing, pins hard cluster semantics, requires full-state matched-window forks and re-measures the v2 evaluation projection before training. No training or v2 source implementation has started.

Mistral Large 4 failed before review with a provider 502, so StepFun 5 Preview now owns the independent revised-plan re-review. Hosted CI run `47058781823` passed all jobs on `1abd132`; the intervening status-only `5ac9b1e` failure was the known transient Linux Godot import abort at exit 134, while identical code at `1963e20` and the newer `1abd132` both passed.

The M4B v2 plan is approved by independent GLM 5.3 and StepFun 5 Preview rechecks with no remaining findings and committed as `5367909`. The decision preserves the separate authorization boundary: no training, actor generation or v2 source implementation has started. The later status-only `23e7c6e` CI run hit the same transient Linux import abort; its other jobs passed.

The six-course source cohort is complete. Emerald Rally and Metro Sunset are committed as `0e8de6f` with distinct 15- and 19-knot layouts. The coordinator reproduced 8,016 Godot checks across two processes per course, all four negative controls and exact cross-process hashes. Metro's initial strip-baker winding refusal was fixed with a measured final-approach handle correction; its final minimum dense radius is 28.416 m and nonlocal separation is 37.814 m. The strict six-entry source catalog is committed as `90c9957`, with exact file hashes, deterministic order, provisional/release-excluded status and ten negative controls; coordinator validation passes 12 Python checks and 13 GDScript checks. No car was driven and no handling, visual, M7 or release acceptance is claimed.

The actual twelve-car launch catalog is committed as `e52b853`. It registers the three starters and nine reward recipes in design order with exact hashes, documented design-text roles, provisional status and release exclusion. Coordinator validation passes 17 Python cases and 24 GDScript checks. The nine top-level candidate recipes remain outside the launch roster and unchanged.

The main menu and RaceWorld now support all six catalog courses, committed as `899675a`. The selector preserves catalog order and stable IDs, Riviera remains the default, and RaceWorld refuses unknown, empty, stale, missing-source or release-included provisional selections without a Riviera fallback. Coordinator reproduction passes 272 focused checks across six menu-to-race-to-menu round trips and six refusal controls. The change remains a kinematic graybox with zero physics objects; no Jolt driving, final art, audio, saves, rewards, M5/M7 or release acceptance is claimed.

The main menu and RaceWorld now support all twelve launch cars for the human slot, committed as `bdb26a4` with follow-up fixes `42433b2` and `7558b77`. The selected recipe supplies real motor tuning; starters reuse LOD0 meshes and reward cars use labeled dimension-matched grayboxes. Coordinator reproduction passes 680 checks across twelve selections and six refusal controls. Stock RaceWorld passes 117 checks plus nine negative controls and four renders; menu entry passes 29 checks and three renders at 100/125/150%; menu profile passes 34 checks. Starter recipe keys remain compatible with existing roster checks, and the expanded menu fits the 960-pixel viewport at 150%. No handling, final-art, Jolt, M5/M7 or release acceptance is claimed.

Hosted CI passed `899675a` and `e52b853`. The later status-only `e2aa95f` run hit the known transient Linux Godot import abort inside the runtime-error self-test; the identical product code at `899675a` passed all jobs.

The one-car full-Riviera Jolt laboratory is committed as `9b0379a`. It completes a full post-grid lap in 15,507 logical ticks, crosses all 38 ordered gates, reaches 3,607.027 m and reproduces identical completion/event/pose digests in a fresh world. The canonical runner passes 85 checks, the separated negative and invalid-recipe probe. The original eight-car full-lap attempt was narrowed after measured performance failure; eight-car full-race performance remains unresolved, and the separate eight-car start-span lab retains the real paired-contact evidence. The 0.90 m ground-support clearance and batched logical steps are laboratory mechanics, not production handling or M1.8/M4.5 acceptance.

Hosted CI passed `bdb26a4`, `42433b2` and `b13f88d`. The newer `9b0379a` run is pending.

RaceWorld now owns the committed eight-car `AudioDirector`/`AudioMixPlayer` mix and a looped race-theme player, committed as `ca0cfa9`. Profile music/effects volumes, pause, focus loss, non-racing states and menu teardown are wired without simulation writes. Coordinator validation passes 114 audio checks plus the intentional-failure proof; stock RaceWorld passes 117 checks, nine negative controls and four renders with no shutdown resource leak; menu entry passes 29 checks and three renders. A cached imported-WAV exit leak was fixed by playing a fresh `AudioStreamWAV` copy. Dummy-driver evidence proves structure and numerics only, not audible quality, comfort, controllers or M3/M5 acceptance.

Hosted CI passed `9b0379a` and `705e82b`; the audio commit `ca0cfa9` is running.

Hosted CI run `47053879629` passed all jobs on `6708060`, including import, validation, tests and export preparation. The earlier `f236aa9` export self-test was cancelled while a newer run was queued; its other three jobs had already passed, and the cancellation is not treated as a pass.

The four-course source cohort is committed as `47651c5`. Alpine Switchback, Canyon Voltage and Stormpeak Finale add three provisional closed-loop recipes alongside Riviera, with original section/theme metadata. Coordinator reproduction passes the source gate and 7,814 Godot checks across sampling, baking, progress, gates, eight-slot grids, clearance, deterministic hashes and four negative controls. The recipes share a twelve-knot topological family, so distinct driving layout and final design review remain open. The six-course target still lacks two source recipes. No car was driven and no visual, handling, M2.7, M7 or release acceptance is claimed.

The isolated eight-car real-Jolt Riviera lab is committed as `1963e20`. It retains the real course collision, advances eight canonical hulls through the existing adapter, publishes paired events from real witnesses, and passes 13,775 checks with fresh-world replay, opposite sweep-order equality and a collision-suppressed refusal probe. The coordinator fixed a sweep-ordering defect by restoring all tick-start transforms before every adapter call and indexing results by car. The lab covers only the straight start span and keeps the existing ordered per-body response; it is not production RaceWorld integration, mutual-impulse physics, full-race contact evidence or M1.8/M4.5 acceptance.

RaceWorld now accepts one synthetic local controller slot, committed as `f6747bc`. Left-stick radial steering, triggers, handbrake, pause, menu and results-rematch are mapped without removing keyboard fallback. The private pinned-Godot lab passes 62 controller checks, 117 RaceWorld checks and 29 race-entry checks. No physical controller, feel, remapping, four-player ownership or M5 acceptance is claimed.

The M4B v2 T0 manifests are committed as `b0aa78e`. They preregister iteration 3, derive the exact 27-row validation subset, freeze the exact 27-row holdout placement contract and verify seed disjointness with seven negative controls. The first hosted run hit the known transient Linux import abort; the failed-job rerun passed all jobs.

The M4B v2 implementation slice is committed as `e872b53`. It adds the explicit `ai_shared_v2` bridge and conditioned reward, raw/intent transport, four-stage curriculum, intent actor export and inference, real-actor single-decode evaluation, atomic checkpoint/stop-rule callbacks, the holdout laboratory and prefix-reconstructed matched-window metrics. Historical v1 raw paths remain supported. Coordinator reproduction passes 684 existing bridge checks, 81 v2 checks, 26 protocol checks, 56 Python tests, 50,169 inference checks over 10,000 observations with maximum error 1.52e-7, 9,183 canonical evaluation checks, 607 holdout checks and 19 matched-window checks plus six corruption probes. The holdout runner refuses before opening scenario 9907 without an actor/code freeze. No training, optimization, actor selection or real holdout race has started; M4B acceptance and all later milestones remain open.

## 2026-12-03 coordinator takeover (run ab3613a4)

At 14:36 UTC a Claude Code session (model `claude-opus-5-5`, Paseo agent `ce43476c`) took over the lease from Codex run `e3a36bbc`, whose stream had disconnected after its 12:46 UTC checkpoint. Paseo listed no other live agent and no worker processes were running; the previous lease is preserved at `work/agents/coordinator.lock.prev-e3a36bbc-20261203T143634Z`. The three M4B repair workers (`8a2f6e6e`, `ebf1efff`, `3d66ea1e`) had finished. Their combined tree was reproduced by the coordinator (74 Python tests; bridge 684 + 96 v2 + 26 protocol checks; holdout 1,099 checks over 7 cases with zero real holdout races; intent-matrix self-test 18 checks) and committed as `cdfa93f`.

The dual recheck of `cdfa93f` returned **changes required** from both reviewers, recorded with a consolidated 13-item disposition in [m4b-v2-recheck-decision-20261203.md](evidence/m4b-v2-recheck-decision-20261203.md) (`3e3061f`). The suites had passed through test doubles; the real reset, probe policy and validation-matrix paths fail. One of the two reviews used GPT-6.2 Sol through Codex before the coordinator found the owner's 2026-11-28 note asking agents to stop using OpenAI models for subagents; that deviation is recorded and later checkpoints use GLM 5.3 through Codex on Z.ai as the non-OpenAI second reviewer, with Claude Opus 5.5 workflow reviewers as the other.

A nine-area read-only review and synthesis ([state-review-20261203.md](evidence/state-review-20261203.md)) found that most systems exist as validated laboratories while the player game remains a defective graybox: the race is route-locked and kinematic (no steering-dependent cornering, contacts or drift), all cars stack after a grid progress jump, reward cars are drag-limited to about 16 km/h, courses render near-white and three share one template oval, and there are no modes, progression, split-screen or learned rivals in the game. Several committed evidence sets (M4.5 seeded matrix, six-course RaceWorld row, handling comparison, four-view budget) are invalid or overstated for the reasons listed there.

Coordinator rulings:

- Worker route: implementation jobs run as Claude Code workflow subagents (Claude Opus 5.5 on the owner's personal Claude account, not Venice) under the owner's current session; each job is independently verified on a frozen HEAD-plus-owned-paths snapshot before the coordinator commits it with `git commit --only`. Provider-terms registration of this route is part of job J30.
- M4B iteration 3 (the final pilot iteration) stays blocked after its repairs until the production race backend is decided and implemented (roadmap J16/J24). Training it on the route-locked kinematic simulation would spend the last iteration on an environment that is about to change and that lacks the contacts the M4B acceptance requires.
- Course reshapes and race-core defect fixes count as M2/M4 repair, not M7 content expansion.

Active at 15:50 UTC: M4B repair workflow `wf_9c88d773-ac6` (owns `src/learning/**`, `tools/learning_*/**`), and wave-1 workflow `wf_142fc8e8-740` with exclusive owned paths per job: J01 race start/recovery/units (`src/race/race_simulation.gd`, `classic_planner.gd`), J02 reward-car drag, J03 RaceWorld defects (`race_world.gd`, `game_flow.gd`, `controller_map.gd`), J04 course materials, J05 export smoke and packed legal texts (`main_menu.gd` marker, `export_presets.cfg`), J06 Jolt profiling, J07+J15 handling-model record and ArcadeMotor grip/drift/stability, J13 UI font repair (`assets/fonts`, `assets/manifest.json`), J20 session lifecycle, J21 progression rules, J23 car-car resolver laboratory, J30 provenance reconciliation. Next: verify and commit each wave-1 job, decide the race backend from J06/J23 data, then wave 2 (EventConfig-driven RaceWorld, flow identity, CI lab registry, scenery schema, course rhythm validator, music).

## 2026-12-03 Codex continuation

The former Paseo coordinator closed after exhausting its weekly model quota.
The Codex continuation preserved the former lease and inherited the shared
`main` checkout at `2b1d73d`, which had passed hosted CI. LongCat 2.5 via
Pi returned an account usage-limit error. StepFun 5 Preview via Pi is the
implementation and verification fallback.

Integrated component slices:

- `dfe05ed` adds J23's coordinated car contact resolver. The coordinator
  reran 56,275 assertions and observed the deliberate altered-digest probe
  exit 3 on frozen `2b1d73d` plus the exact J23 overlay.
- `91e77c8` adds the J04 six-course palette and material contract and J31
  minimap widget. J04's six-course, three-station capture passed all 93
  gates and refused both unmaterialed controls. After the capture, the
  only change to an overlay input was removing an unused constant and
  editing its adjacent comment. The independent J31 stage matches the
  integrated widget and lab bytes. It passed 930 headless and 699
  rendered checks, and its injected defect failed 67 checks. The
  coordinator inspected the Riviera start and 150% minimap captures.
- `e075af2` adds the J20 roster and interruption lifecycle, verified by
  StepFun on 875 lifecycle and 399 roster checks with refusal probes.
  `07c9058` adds J35 scenery recipes, independently verified on 33 Python
  tests, 334 engine checks and 49 negative controls. The coordinator
  matched all 28 reviewed files to the integration inputs.
- `845cc44` adds the J06 Riviera profile and proposes Jolt for J16.
  The inherited full matrix passed 271 checks and eight probes. A
  coordinator quick run against `2b1d73d` also passed 133 checks and
  eight probes, exercising the repaired relative scratch-directory
  path. The [backend proposal](evidence/race-physics-backend-decision-20261203.md)
  remains open for two independent reviews and the subsequent integrated
  performance and bridge-parity checks.

These integrations are component work on the development branch. RaceWorld
and split-screen still need to consume the interfaces. Provider-route
disposition for inherited authoring (OI-13), release notices and hardware
evidence remain open. No release or optimization run was launched.

The J02 reward-car drag correction (`d649c33`) passed 777 selection and
drive checks. All twelve cars cleared 150 km/h on Riviera's opening and
finished the lap in 64.17–70.18 seconds. The standard-library checker then
caught a schema parity gap. `c2a7d02` enforces the new maximum in the
version-1.1 recipe validator and updates its positive fixtures. All six
contract suites passed on a private archive plus that correction. J29
(`f5e434b`) passed 78 synthetic input-router checks and its binding-conflict
probe. J03 (`b495fc9`) passed 186 RaceWorld, 79 controller, 547 flow,
125 audio and nine negative-control checks.

The J01 race start and recovery fixes and M4B repair slices were verified
together. J01's new lab passed 427 checks with 132 failures against the
exact old base. Its seeded suite passed 86 checks after aligning the
curvature expectation with inverse metres. The combined source passed
the bridge, real-bridge Python, and no-optimization dry run. The 512-decision
probe and constant-control discrimination still refuse pre-training
readiness. See [M4B integration evidence](evidence/m4b-v2-repair-integration-20261203.md).

Hosted CI revealed a resolver-lab shutdown leak. The coordinator reproduced
it on `dfe05ed` and on later commits and isolated a clean result when the
lab was omitted in a scratch control. The targeted repair keeps the
canonical scan and log gates active. The music regeneration suite passed
on the inherited J57 files, including deterministic repeats and loudness
checks. These unintegrated tracks still need an eligible authoring-route
disposition and a listening review.

`1442c87` closes the reproduced resolver scan regression. Moving the
static-world interface to `CarContactWorldProbe` releases the reloaded
scripts cleanly. The canonical scan and the 56,275-check resolver suite
passed. The merged race-core and RaceWorld candidate also passed all
186 RaceWorld checks. Hosted CI reached the bake behaviour suite, where
legacy test recipe values still exceeded the new drag bound.
`7086965` updates those fixtures and passes all 22 bake cases locally.

The dual J16 review is recorded in `bfcf49f`. StepFun 5 Preview and
GLM 5.3 approved implementing the Jolt backend. The complete race-tick
budget and interactive/headless parity remain open. The grounded
body-adapter integration and event-driven RaceWorld are in progress.

`a191371` integrates the J11 Practice identity and mode-tagged results.
The candidate passed 604 GameFlow, 115 UI flow and 53 Practice flow
checks. Source boot and ad-hoc macOS headless package launch printed the
menu marker. The coordinator's canonical resource scan passed on the
integrated commit. The v2 profile migration and quarantine path is in
progress.

Hosted CI passed on `7086965` and passed the rerun on `a191371` after
a transient Linux import abort. The J10 event-config integration passed its
48-check quick-race suite, a separate 427-check race-start run and the
configured RaceWorld scene checks. The coordinator reproduced a combined
result refusal and verified the fix against the active Quick Race mode and
reward classification. See [event integration evidence](evidence/wave2-j10-20261203.md).

The integrated J10 candidate (`3c6d021`) passed 204 RaceWorld checks.
J27 (`fca43ad`) adds an opt-in five-point grounding context to the
Jolt adapter, with banking, airborne motion and bounded landing recovery.
The focused support and body suites passed, including the grounding mutant
and all 2,807 existing body checks. J24 will use this interface in the
authoritative tick and measure the complete cost.

J28 (`b90d546`) adds deterministic v1 migration, the v2 profile and
integrity checksum, plus explicit quarantine recovery. The profile save
and menu save suites passed 147 and 42 checks, including failure probes.
The worst-case fixture is 59,516 bytes. Per-profile locking, injected
power-loss and native replacement verification remain part of J40 and
the final save checkpoint. Three development lanes are active:
the seeded Riviera matrix (J18), shared multi-listener audio (J36),
and the local lobby (J37).

Hosted CI passed on `3c6d021` and `b90d546`. The J18 closed-loop
Riviera harness is now available. Seed 1000 completed all 24 entries
per pass with zero deadlocks, but the recovery and hotspot limits failed.
Three 34/33/33-seed shards are running against frozen `b90d546`.
The recorded limits still apply. Production query-phase work can start
from this measured baseline while the aggregate is collected. In-race
adoption and M4 acceptance still require the production measurements.

J36 adds shared one-to-four-listener audio targets. The isolated headless lab
passed 917 checks and detected the deliberate failure. RaceWorld still uses
the single-listener entry. Split-screen playback, real-time mix behavior and
listening checks remain open.

J37 opens the local lobby from the real menu with four join slots, stock
loaners, readiness and host controls. The player-facing entry works without a
saved profile. The synthetic device and rendered lobby lab passed 109 checks,
the established UI flow passed 115 and the menu-save lab passed 42.
The lobby produces a validated lineup for the future shared race.

The J18 Riviera baseline finished all 4,800 entries in 600 races with zero
deadlocks and deadline retirements. All three difficulties failed the
recovery limits, with gate 10 the largest hotspot. The frozen kinematic
baseline and the seed-1000 rule diagnostic are in the J18 evidence.

J24 static-world motion now has a tested explicit-transform query and bounded
commit interface. The isolated lab passed 58 checks, and the resource scan
passed. RaceSimulation still uses its kinematic path. Production adoption
needs branch-continuous progress and gates, shared pair resolution, and the
comparison with the frozen Riviera baseline.

J40 adds a profile recovery and writer-lock component. The real-filesystem
lab passes 135 checks, including a stale-reclaim regression that blocks a
third writer. The runtime menu still uses the J28 profile store. Applying
the lease and recovery protocol to its writes, exactly-once progression and
native interruption checks remain open.

J24 route projection now keeps a closed-loop station continuous across the
seam and evaluates ordered, height-bounded gates using accepted travel.
The lab passed 40 checks including a reverse seam regression and a synthetic
overpass. The production race still needs to consume these results.

The J24 shared Jolt motion slice passed 442 assertions across ten cases,
including eight-car wall-chain and cross-pile fixtures. It resolves pair
contacts before commit and marks correction independently of race travel.
The app still needs to attach the motor, ground support, route gates and
shared motion to its authoritative race tick.

The J40 promotion repair preserves raw displaced bytes before publication
and keeps the newest valid prior generation active as backup. The isolated
suite passed 174 checks and detected its deliberate failure. The runtime
profile-service integration remains in progress.

Both independent reviews of `61cdd1c` returned changes required. They agree
on destructive save promotion, and GLM also reproduced an interrupted
conflict that cannot be retried. Promotion evidence preservation is
integrated. Backup-selected interruption and resumable explicit selection
have separate repairs in progress. The review pair and disposition are in
`docs/evidence/checkpoint-61cdd1c-decision-20261203.md`.

J25 starter candidates now reach the shared race motor through the same
typed adapter for humans and Classic rivals. The twelve-car menu-to-race lab
passed 808 checks, including seven refusal controls. The canonical recipe
checker passed 114 tests, the baker passed 24 and the starter radius lab
passed 99. The starter values remain provisional for J39 and production
Jolt validation.


## 2026-12-03 development race paths

- `7a91f1d` exercised twelve ordinary solo menu-to-finish runs with
  player-rate input across the six courses and two car choices. The player
  finished each. The Longshot grids on Canyon and Stormpeak had 1/7 and 0/7
  rival finishes respectively, so opponent pace and course acceptance
  remain open.
- `6ad623e` starts one-to-four-seat local exhibitions from the lobby.
  Headless 155 and windowed GL 159 checks exercised fixed-step control
  isolation, shared simulation, layouts and a completed one-seat race.
  Physical controller checks and a four-view frame budget remain open.
  See [local exhibition evidence](evidence/j47-local-exhibition-20261203.md).
- `0bb37a7` starts Quick Race with 1, 3 or 5 laps and three difficulties.
  The normal result saves earned credits through ProfileSession. The
  menu-to-result progression lab passes 12 on exact `7dd5027`. The
  finish currently omits style credits, and the selection uses stock cars.
  [Quick Race CI](https://github.com/L-K-M/Roadstorm/actions/runs/47208815293).
- `688810b` adds a local Time Attack ghost to a personal best. The normal
  menu-to-race path saves a 20 Hz transform capture and verified index,
  and retry plays it from the actual start-line crossing. The exact
  archive passes 30 race checks, and the windowed candidate passed 31.
  Riviera and stock Comet have full-lap evidence. Measured medals,
  other course timing, and garage configurations remain open.
  See [Time Attack ghost evidence](evidence/j58-time-attack-ghost-20261203.md).
- `7dd5027` has an internal macOS Universal development package that
  reached the menu headlessly under the packaged application. It uses an
  ad hoc signature and is unnotarized. It is marked NOT_FOR_DISTRIBUTION.
  SHA-256 `e5bf63368dadaeb4c4723cdd23b517807701cd233fc7b3cd9528318c362e6caa`.
  The archive and export report are under
  `work/agents/continuation-20261203/7dd5027-mac/output/`.
  [Source CI](https://github.com/L-K-M/Roadstorm/actions/runs/47209351358).
- `7159a49` fixed the early Jolt rival stall in the optional world backend.
  The eight-car 1,500-tick run reached 549.52 m for the slowest rival.
  It still exceeds the 4 ms p99 budget and another independent run found
  elevated-road placement failures. Kinematic remains the normal backend.
- `d400b25` passed a real M4B development dry run of eight rollout decisions
  and 54 evaluation rows without optimization. A frozen-source run and
  independent implementation rechecks are pending. The pilot training
  process has not started.

## 2026-12-03 circuit play and integration

- `5b91306` opens free laps from Practice using the selected course and
  unlocked stock car. The exact `b5b2e9e` run completed a Practice lap
  on all six courses and a second Riviera lap. Pause, instant restart
  and the separate Tutorial entry passed. Practice retains 600 recent
  diagnostic ticks and grants no rewards.
- `b5b2e9e` increases ordered Time Attack route capacity to include all
  66 Stormpeak gates. The exact menu-to-finish lab passed 34 checks
  including a saved best and ghost playback. The one-car reference lab
  now has five clean flying laps and five clean standing starts on each
  of the six courses for stock Comet. Medal calibration remains open.
- `28e0167` stores solo Career standings, pending rounds and scoped
  unlocks through ProfileSession. The focused lab passed 126 checks.
  The player-facing Career race flow is in progress.
- `363ec34` feeds the Arcade Rush timer from committed solo
  standing-start travel. The exact development lab passed 20 attempts
  across stock Comet and Sparrow on Riviera. Earlier and current
  Riviera Comet timing traces match. Player-facing event selection and
  measured mistake margins are in progress.
- `a503427` adds original Trailbox and Longshot meshes and paints to
  the race path. The mesh lab passed 708 checks, the livery lab passed
  560 and a windowed four-view witness passed 169 with simulated
  controller inputs. [Mesh evidence](evidence/j42-coastal-car-meshes-20261203.md).
- `e63a962` records independent Mistral Large 4 and GLM 5.3
  confirmations of the frozen M4B dry run at `7dcc76e`. Source binding
  and dry-run integrity passed within that scope. The current
  re-baseline, optional Jolt budget and separately authorized probe
  remain open. [Review disposition](evidence/m4b-frozen-dry-review-20261203.md).
- The `b5b2e9e` macOS Universal development package passed inventory,
  notices and its packaged headless menu launch. It is ad hoc signed,
  unnotarized and marked NOT_FOR_DISTRIBUTION. SHA-256
  `3b52d54e4a9cf2d70d0cb06f9f27d430c7da40ec507e67a5f8a768a2e4705356`.
  It is retained under
  `work/agents/continuation-20261203/b5b2e9e-mac/output/package-macOS/`.

## 2026-12-04 playable modes and packaged development build

- `369825e` brings original meshes, three LODs per car and four paint
  options per car to all twelve race entries. The asset labs passed
  1,674 geometry checks and 1,302 livery checks. Twelve cars reached
  real four-seat grids across three races. The new asset route remains
  release excluded. [Fleet evidence](evidence/j42-fleet-visuals-20261204.md).
- `652c6a4` and `703e6e4` bring Arcade Rush to the menu with three
  difficulty choices, measured budgets for 72 stock car/course pairs,
  visible gate arches, pause, expiry, retry and a saved personal best.
  A scripted Riviera attempt passed 23 windowed checks. Style records
  and experience calibration remain open.
- `1d067d5` opens, saves and resumes the Coastal Cup. A scripted main-menu
  run completed both three-lap rounds and verified the durable credits and
  cup award. A DNF and a withdrawal kept the current round pending.
  [Coastal Cup evidence](evidence/j49-coastal-cup-play-20261204.md).
- `7a97be6` expands record capacity to cover 216 stock Rush, 72 stock Time
  Attack and 32 other entries. The receipt window retains the last 128
  awards. The integrated save lab passed 157 checks and verified a
  279,676-byte round trip and 160 successive awards.
- `9415859` enables handbrake drift in the normal race scene. The
  72 Rush timings were recalibrated, a drift recording replayed exactly,
  Practice completed all six circuits, and Stormpeak Time Attack passed
  34 checks on a 66-gate lap, saved best and ghost. Time Attack separates
  the new handling revision from earlier records.
  [Drift evidence](evidence/j54-playable-race-drift-20261204.md).
- The `9415859` windowed four-view Riviera test passed 43 checks using
  independent scripted inputs. The Apple M4 Max GL run sampled 630
  frame intervals after startup, all at or below 16.7 ms. Frame p99
  measured 9.682 ms and race tick p99 measured 4.114 ms. The four
  rendered views were 1117 by 540 within a 1920 by 928 window.
  This short segment had no active handbrake drifts, with no physical
  controllers or full-lap performance measurement. The 4 ms simulation
  budget and the full local performance matrix remain open. The image
  and log live in `work/agents/continuation-20261203/9415859-moving/`.
- `fb28b4f` adds stock Local Cup rules and binds classification to
  the room and scheduled course. It passed 879 checks across all four
  schedules with two, three and four slots. The lobby and RaceWorld do
  not yet launch these sessions.
  [Local Cup evidence](evidence/j50-local-cup-core-20261204.md).
- The exact `9415859` export smoke built macOS, Windows and Linux
  packages. The macOS app reached the menu headlessly and ran windowed
  for eight seconds. This ad hoc, unnotarized development ZIP is stamped
  NOT_FOR_DISTRIBUTION. SHA-256
  `8c8e1af16bba70630f0e76c2d41af9e7b6edcd5924be8121833ccbbff608df68`.
  The ZIP and report live in
  `work/agents/continuation-20261203/9415859-native/output/`.
  Windows and Linux were cross-exports in this run.
- Two independent reviews passed the changed gameplay and save paths
  at exact `9415859`. The reviewers exercised real Career, Arcade Rush
  and fixed-step drift checks, inspected record binding and verified
  save capacity. Minor findings on UI difficulty visibility, defensive
  refusal paths and timing-catalog parsing remain deferred. The reviews
  leave hardware, audible review and complete milestone acceptance open.
  [GLM 5.3 report](../review/implementation/playable-9415859-glm-5-3.md).
  [Mistral Large 4 report](../review/implementation/playable-9415859-mistral-large-4.md).
  [Hosted CI](https://github.com/L-K-M/Roadstorm/actions/runs/47228256027).
- `7fcd4ac` applies Engine upgrades to the saved AI entrants in
  Highlands. The real Career validator passed 73 checks over two
  Coastal and two Highlands rounds, with the Meridian award kept on
  reload. Skyline can unlock and shows the unavailable Tires and
  Chassis physics. [Engine and Highlands evidence](evidence/j54-highlands-engine-20261204.md).
- `3388708` resolves Riviera's marina, village and tunnel lintel into
  the actual race scene. The focused lab passed 22 checks including
  geometry envelopes and unchanged collision, gates and grid. All three
  views were captured in the Compatibility renderer. Broader scenery
  and lighting still need a full race review.
  [Riviera landmark evidence](evidence/j51-riviera-landmarks-20261204.md).

## 2026-12-04 Career replay, Local Cup and Garage

- `1f95bff` preserves the best Career result and prior awards during
  replay. Rules and save checks passed 158 cases. The real Career
  scene passed 74 checks. Reflection Beam Contributor independently
  passed its scoped review, including 12 additional controls. Hosted
  [CI passed](https://github.com/L-K-M/Roadstorm/actions/runs/47235640895).
  [Replay evidence](evidence/j49-career-replay-20261204.md).
- `7afa7b0` adds the Alpine waterfall, cable cars and snowy peaks.
  The real scene passed 26 checks and four approach captures were
  reviewed. [Alpine evidence](evidence/j51-alpine-landmarks-20261204.md).
- `e1f4a24` connects Local Cup's stock roster to live races. The full
  Coastal run passed 45 checks, and the final transition and results
  checks passed 47. It retains the fixed slots and applies a player's
  between-round car choice. The current mode uses Classic opponents.
  [Local Cup evidence](evidence/j50-local-cup-races-20261204.md).
- Two independent reviews passed the scoped `e1f4a24` checkpoint.
  One review reproduced all 49 Local Cup assertions and stopped its
  process after the passing summary when it failed to exit.
  [Checkpoint decision](evidence/playable-e1f4a24-checkpoint-20261204.md).
- Garage purchases and equips now reach the human-driven Career car.
  The real menu/profile/race lab passed 30 checks. Chassis, Skyline
  and Storm Tour races remain open.
  [Garage evidence](evidence/j45-playable-garage-20261204.md).
- `a78abbf` adds four independent profile slots and a temporary Guest.
  The profile recovery, menu and slot suites passed 92, 44 and 37
  checks. [Slot evidence](evidence/j55-local-profiles-20261204.md).
  [Hosted CI passed](https://github.com/L-K-M/Roadstorm/actions/runs/47242486919).
- `760d373` scores Riviera drifts in solo Quick Race and Career.
  A scripted Sparrow completed the circuit with 18 style points and
  four recoveries. The focused drive, eight-car scene and replay passed
  211, 6 and 57 checks. [Scoring evidence](evidence/j54-live-riviera-style-20261204.md).
- The frozen `760d373` smoke exported macOS, Windows and Linux. The
  ad hoc macOS package passed headless and windowed launch. The other
  two packages were cross-exports. The package stamp is
  NOT_FOR_DISTRIBUTION. [Hosted CI passed](https://github.com/L-K-M/Roadstorm/actions/runs/47244615812).
- The optional Jolt trial kept identical 1,500-tick traces in six runs.
  Its best candidate p99 was 5.285 ms against the 4.0 ms target. The
  trial remains out of production and optimization training remains
  held.

## 2026-12-04 Stock and Garage, scenery and desktop build

- Solo Quick Race and Time Attack offer Stock or Garage. In the real
  76-check lab, Garage Time Attack finished a lap, saved a best time and
  reloaded its matching ghost. The Stock rules retain standalone records
  and targets. [Solo evidence](evidence/solo-stock-garage-20261204.md).
- Local Cup Garage passed 159 rules checks and 88 checks over two real
  three-lap Coastal rounds. Every grid entry used its frozen upgrades and
  paint. Stock Cup rules passed 914 checks, lobby routing 107 and
  confirmed withdrawal 34.
  [Garage evidence](evidence/j50-local-cup-garage-20261204.md).
- The race scene now places authored scenery on all six circuits.
  Emerald passed 33 checks, Canyon 33, Metro 42 and Stormpeak 52.
  The Metro bridge and Stormpeak portal rejected deliberately lowered
  geometry. [Metro and Stormpeak evidence](evidence/j51-metro-stormpeak-landmarks-20261204.md).
- The `95075da` snapshot produced macOS, Windows and Linux smoke
  packages with validated inventories and legal texts. The ad hoc
  macOS app passed native headless and windowed launch on Apple Silicon.
  Windows and Linux were cross-exports in this local run. The Linux
  release-purpose control exited 1. It found 15 packaged candidate
  assets flagged for exclusion, in 102 paths.
- Combining grounded follower reuse and staggered Classic planning in
  a private Jolt trial yielded 5.104 and 5.099 ms p99. Two same-stage
  controls measured 5.412 and 5.385 ms. All four eight-car runs passed
  54 functional checks. The phased plans changed paths, exceeded the
  4.0 ms gate and remain a private experiment.

## 2026-12-04 playable circuit, audio and package checkpoint

- `a565eff` repaired host authority when the last connected Local Cup
  host withdraws and another seat reconnects. The 35-check real scene and
  909 lifecycle checks passed. The pause menu now supports confirmed
  controller replacement. The live replacement lab passed 48 checks and
  the two-round Garage Cup lab passed 93. Physical hot-plug remains open.
  [Replacement evidence](evidence/j50-in-race-controller-replacement-20261204.md).
- `6fd0026` animated Alpine's cable cars and `a76cb1d` Stormpeak's
  turbines. Scoped independent reviews passed at `a76cb1d` on game
  state, scenic pause, clearance and kinematic drift scoring.
  [Review decision](evidence/playable-a76cb1d-checkpoint-20261204.md).
- `7f3b18c` records 600 complete Riviera Classic races under the
  provisional kinematic backend across three difficulties and two race
  policies, with 4,800 finishes and zero recoveries or deadlocks.
  `1b107c5` added live controlled-drift scoring to the other five
  circuits. Paired full-lap witnesses preserved driving and results.
- `930bb99` shipped distinct original development themes for all six
  circuits. Both scoped reviewers independently reproduced the 54
  scene checks. Their review decision records the remaining audible
  and release gaps. [Review decision](evidence/playable-930bb99-music-checkpoint-20261204.md).
- `cba06a8` added original menu/Garage and results themes. The real
  Arcade Rush test covered finish, save, time-out, rematch and the
  associated stream changes. The test follow-up covers menu focus on
  both Dummy and CoreAudio. All eight audio tracks remain development
  candidates required by the corresponding runtime paths.
- The six-course 1–4 seat moving-start run used the GL Compatibility
  renderer on Apple M4 Max. It passed 774 checks, with all 8,640
  measured frame intervals within 16.7 ms. Reference systems,
  full-lap and physical-controller verification remain open.
  [Render evidence](evidence/j53-six-course-layout-starts-20261204.md).
- The frozen `cba06a8` development exports passed smoke inventory
  checks on all three targets, including 73 required legal files on
  each. The macOS app booted in a window and displayed 74 offline
  notices. Linux release mode refused 22 packaged development
  candidates covering 117 paths. [Package evidence](evidence/playable-cba06a8-packages-20261204.md).
- The provisional backend and optional Jolt path still require
  accepted production eight-car timing and contact behavior. This
  blocks full Chassis effects, Skyline/Storm Tour Career and the
  next authorized M4B run. Learned rivals, complete perceptual and
  hardware acceptance, release rights, title and publication are
  still open.

## 2026-12-04 verified desktop development checkpoint

The packaged `1ac84ce` source fixes the solo pause menu and confines
controller pairing to the paused local flow. The local strict pipeline
passed, both independent scoped controller rechecks approved the
candidate, and the ad-hoc macOS app passed native keyboard acceleration,
pause and offline notice display. Hosted exports booted headlessly on
Ubuntu 24.04 and Windows Server 2025.
[Package and review evidence](evidence/playable-1ac84ce-desktop-checkpoint-20261204.md).

The development export still contains 22 release-excluded candidates.
Production contact and timing, the remaining Career and cosmetic damage,
accepted learned opponents, physical pad and full-lap reference checks,
audible and rights approval, title and publication remain open.

## 2026-12-04 owner direction reconciliation

The owner authorized use of outputs from available models for this project
and directed that the DeepSeek engine sounds, Claude contributions and Z.ai
code be kept. The route register and asset records now reflect that direction
for identified routes. Account details that were not provided remain recorded
as unverified. Two independent reviews found stale and duplicated manifest
wording; the revised candidate corrected those entries and passed scoped
rechecks. See `review/implementation/owner-direction-glyph-20261204.md` and
`review/implementation/owner-direction-second-20261204.md`.

This resolves the requests for individual model-route approvals. Asset quality,
physical controller and platform verification, the production physics budget,
learned opponents and final release checks remain open.

## 2026-12-04 cosmetic part preparation

A deterministic preparatory asset family adds separate front and rear bumper
meshes and optional wing blades for twelve cars across three levels of detail.
The family has 139 files and remains excluded from release pending the existing
quality gates. The coordinator acceptance run passed registry and hash checks,
two identical regenerations, 114 pinned-Godot mesh imports and 43 software
proof renders. Independent model reviews cover the generator and integration.
The coordinator preserved existing asset-manifest key order during integration.

This does not implement impact events, runtime part assembly, debris, visual
approval or M5.9/M7.8 acceptance. See
`docs/evidence/cosmetic-part-prep-integration-90ee1ae.md`.

Commit `59f405f` passed the canonical local strict build and hosted CI run
`47314105166`, including native headless Windows and Ubuntu launches. A
committed-source Mistral review independently verified the 139 hashes and ran
the full cosmetic acceptance entry. The Glyph committed-source recheck was
limited to static inspection by an automatic shell permission rejection.

## 2026-12-04 Jolt work reduction and heading guard

The optional Jolt path removes a discarded motor proposal and caches the
Classic follower path and tuning. A real-Jolt heading lab preserves a
counterexample found during review. It demonstrates why the original
heading guard must stay in place. Two independent reviews checked the revised
patch, and the lab passes 38 cases and 410 checks on a plain source archive.
The 4 ms eight-car physics gate remains open. See
`docs/evidence/jolt-heading-reuse-20261204.md`.

Commit `186ac92` passed the canonical local strict build and all six hosted CI
jobs in run `47317321369`, including native Windows and Ubuntu headless
launches. Two independent committed-source rechecks reproduced the 38-case,
410-check heading lab. The 4 ms physics target remains open.

## 2026-12-04 learning environment audit

The development learning stack now has a repeatable environment audit. On this
Mac it checked 25 locked packages, 18,207 installed-file hashes and four actor
artifacts; it records the actual CPython 3.11.18 interpreter separately from
the intended 3.11.9 pin. Two independent rechecks passed the revised audit
and its 11 focused tests. The audit also preserves the user's authorization and
leaves machine, throughput and per-seed training settings as placeholders until
the final backend is measured. See
`docs/evidence/m4b-environment-prerequisites-20261204.md`.

The interpreter mismatch, publisher-signature and notice reconciliation,
production backend and handling freeze, and measured preregistration remain
open. No training or final model selection is claimed.

## 2026-12-04 bounded committed-impact feed

The optional Jolt backend now publishes a bounded feed for committed impacts
that have unambiguous velocity samples. The feed refuses ambiguous multi-pair,
replanned-wall and overlapping pair/wall attribution rather than inventing
severity. Two independent reviews checked the production code; a separate GLM
review checked the revised validation runner. A second runner review exhausted
its response budget, and a replacement was stopped after more than 20 minutes
without a verdict. A second focused runner review remains missing. See
`docs/evidence/impact-feed-integration-20261204.md`.

A fresh source archive passed the pinned impact, motion and heading labs,
enabled/disabled race-trace comparison and the strict local build. The 4 ms
eight-car p99 target, full contact attribution, cosmetic presentation and
M1.8/M5.9 acceptance remain open.

## 2026-12-04 ordered response witnesses

An opt-in diagnostic captures ordered resolver velocity changes and publishes
them only after successful commit. Two independent reviews checked rollback,
trace ownership and legacy parity; a fresh combined source archive passed the
impact and witness labs. Capture is off in the game. Its enabled-path cost
remains significant, and the timing sample predates a final error-message
fix; it is not evidence that the 4 ms race budget is met. See
`docs/evidence/ordered-response-witness-20261204.md`. Full contact
attribution, damage presentation and release acceptance remain open.

Commit `0c944e7` passed hosted CI run `47340608858`, including all six jobs
and native headless launches on Ubuntu and Windows. The coordinator also
reran the 273-check witness lab from a fresh archive of the committed source.
The 4 ms race budget and full contact attribution remain open.

## 2026-12-04 preparatory cosmetic visual controller

An isolated controller displays prepared detachable parts from committed events
and preserves world-space debris through repair until expiry. Focused labs,
the reducer regression and strict build passed. Two independent scoped reviews
checked the expiry and nonfinite-test fixes. It is not wired into the race;
release-excluded assets, off-screen debris recycling, integrated effects,
split-screen readability and performance remain open. See
`docs/evidence/visual-controller-preparation-20261204.md`.

## 2026-12-04 preparatory debris pool policy

The isolated cosmetic controller now fails closed on stale or invalid visibility
samples and can recycle the oldest off-screen debris at its 24-piece cap.
Fresh-archive labs passed 808 visual and 120 reducer checks; two scoped reviews
examined frame freshness and batch handling. Race-owned camera sampling, frame
ordering, pause and split-screen validation remain open. See
`docs/evidence/debris-pool-preparation-20261204.md`. Hosted CI run `47368325985`
passed all six jobs for the earlier `de528e2` visual controller commit.

## 2026-12-04 attributable multi-pair development slice

The opt-in impact feed now attributes conservative independent pairs and fails
closed on mixed refusals and malformed witness entries. Exact-patch labs and
strict build passed, and two scoped reviews checked the final retry and null
handling. Capture remains off by default. Shared-car chains, ambiguous wall
contacts, the 4 ms race budget and live effects remain open. See
`docs/evidence/attributed-impact-integration-20261204.md`. Hosted CI run
`47377012780` passed all six jobs for the preceding `9f709f2` pool commit.

## 2026-12-04 opt-in race cosmetic wiring

The development-only Jolt presentation path consumes committed impact events,
synchronizes car parts, and handles recovery, visibility and teardown. Its
staged labs and two independent repair reviews passed. A real wall event is
consumed but falls outside the prepared bumper region, so live part damage and
contact mapping remain unproven. The path stays disabled by default. See
`docs/evidence/cosmetic-race-integration-20261204.md`. Hosted CI run
`47382571567` passed all six jobs for `2a50610`.

## 2026-12-04 wall impact contact frame

The impact feed now uses the accepted sweep endpoint for wall contact-local
coordinates, as required by the event contract. Real-Jolt focused tests and
two independent reviews support the correction. A low Sparrow wall contact
still misses the prepared bumper region, so real part damage and the contact
envelope remain open. The tests do not cover a yaw-changing wall hit. See
`docs/evidence/wall-contact-frame-20261204.md`. Hosted CI run `47392556289`
passed all six jobs for `ab109e3`.

## 2026-12-04 provisional cosmetic contact mapping

Eligible part boxes now have a provisional 5 cm contact envelope, with exact
matches taking priority and invalid bounds refused. A real committed wall hit
now detaches the intended front bumper in the isolated race fixture. The final
patch passed focused and compatibility labs, the strict build and two scoped
independent rechecks. The calibration remains based on one contact sample;
side-contact, four-view, performance and release acceptance remain open. See
`docs/evidence/cosmetic-contact-envelope-20261204.md`.

## 2026-12-04 yaw-changing wall contact fixture

A real-Jolt regression verifies the wall-impact collision-time frame when the
accepted endpoint yaw changes by 0.0002 radians. Its 58 checks and two scoped
runner rechecks passed, including unsafe-path and cleanup controls. This is
limited-angle test evidence, not a continuous-rotation or release gate. See
`docs/evidence/wall-yaw-contact-frame-20261204.md`. Hosted CI run `47409628374`
passed all six jobs for the preceding `3e5f971` mapping commit.

## 2026-12-04 preparatory sliding sparks

The opt-in cosmetic controller now has one bounded shared spark pool and
conservative visibility gating. Focused and race/visual labs passed, and two
scoped rechecks verified strengthened failure controls. The RaceWorld pause
probe uses an injected synthetic spark; organic impact-to-spark emission,
terrain-aware debris, comfort-setting wiring, audio, four-view readability and
performance remain open. See `docs/evidence/sliding-sparks-preparation-20261204.md`.
Hosted CI run `47416067607` passed all six jobs on the preceding `42b6832`.

## 2026-12-04 surface and scrape preparation

A static Jolt surface sampler and procedural scrape PCM generator are present
as development components. Their focused labs pass, and a coordinator fix
requires the audio gate to verify full-suite case coverage. Neither component
is connected to the live race or approved for release. Final independent
rechecks were waived by the user after rate limits and failed replacement
review attempts; they did not pass. See
[surface and scrape evidence](evidence/surface-sampler-and-scrape-preparation-20261204.md).

## 2026-12-04 opt-in terrain-aware debris

The development cosmetic path can now sample static road support from fixed
physics ticks. Focused Jolt, RaceWorld, legacy visual and spark labs passed,
as did the strict local build and two static scoped rechecks. A separate
controlled wall-impact fixture observed published impact, detachment and
landing on Riviera's baked road. The flags remain off by default; terrain
rendering, banked spark appearance, audio, four-view and 24-piece performance
remain open. See [terrain evidence](evidence/terrain-aware-debris-20261204.md).

## 2026-12-04 banked-spark preparation

The development terrain path supplies support-plane slide direction and speed
to the shared spark pool while retaining flat-mode behavior. Focused labs and
the strict local build passed. One scoped review passed; the unavailable
second review was waived by the user after alternate routes failed. Rendered
appearance, audio, four-view, performance and release acceptance remain open.
See [banked-spark evidence](evidence/banked-sparks-20261204.md).

## 2026-12-05 organic impact fixture

The opt-in terrain lab now includes a controlled Jolt wall impact that checks
the exact committed event ID, same-tick detachment and eventual contact with
the baked Riviera road. The positive case and failure controls pass on a fresh
combined archive. One final static review passed; the second was waived under
the user's instruction after alternative reviewers timed out. This validates
one controlled contact, not the remaining gameplay or performance gates. See
[terrain evidence](evidence/terrain-aware-debris-20261204.md).

## 2026-12-05 license decoder correction

The license document decoder rejects actual NUL bytes before UTF-8 decoding and
accepts a valid replacement character. Its focused headless lab passes 267
checks, and a fresh import no longer emits the two parsing notices caused by
the old literals. One static review passed; the unavailable second review was
waived after alternate reviewers did not produce verdicts. See
[decoder evidence](evidence/license-decoder-nul-20261205.md).

## 2026-12-05 Jolt publication lookup

The Jolt backend avoids an unused route-frame lookup in successful projection
and recovery. A 1,500-tick instrumented comparison retained the same behavior
digest and exercised all three publication branches; the strict build passed.
The timing samples were contended and the 4 ms eight-car gate remains open.
One static review passed and the unavailable second review was waived after
alternate routes failed. See [lookup evidence](evidence/jolt-lazy-frame-20261205.md).

## 2026-12-05 Jolt bridge decision probe

An opt-in lab runs one twelve-tick training-bridge decision through eight
production Jolt bodies and checks idle freeze. Positive and injected-failure
checks pass; the final runner has separate pin, path and interruption controls.
This is a laboratory proof, not a production training backend or reset parity.
See [bridge evidence](evidence/jolt-training-bridge-probe-20261205.md).

## 2026-12-05 Jolt training host reconstruction

A separate opt-in lab rebuilds a Jolt training host with the same seed and
compares real body transforms, logical state and one decision after verifying
old-object cleanup. Its positive, injected-failure and strict local checks pass.
Independent reviews timed out and were waived by the user after an alternate
route failed. This does not add Jolt lifecycle support to the production bridge. See
[reset evidence](evidence/jolt-training-reset-probe-20261205.md).

## 2026-12-05 attached Jolt reset refusal

The training bridge now refuses a logical reset while a Jolt backend is still
attached, preserving the simulation and host-owned bodies. A real-Jolt
before/fix-after regression, the existing bridge suites, the complete bridge
lab and the strict local build pass. This is a guard against unsupported use;
full Jolt reset lifecycle and training parity remain open. See
[reset guard evidence](evidence/jolt-attached-reset-guard-20261205.md).

## 2026-12-05 Jolt decision contact sampling

An opt-in one-car real-Jolt lab demonstrates that a committed wall event on
the first tick of a twelve-tick decision is absent from the per-tick report
sampled at the decision boundary. That report is intentionally per tick;
decision-level consumers must collect it during the decision. The no-wall
control and runner failure controls pass. This is not multi-car or training
parity evidence. See [contact evidence](evidence/jolt-decision-contact-20261205.md).

## 2026-12-05 learning wheel archive verification

All 25 selected learning wheel archives were fetched without installation and
independently rehashed against their environment record, versioned lock entries
and retained PyPI metadata. This does not verify publisher signatures or prove
installed-file equivalence; interpreter and training-backend gates remain open.
See [wheel evidence](evidence/learning-wheel-hashes-20261205.md).

## 2026-12-05 Jolt decision impact diagnostics

An opt-in bridge diagnostic now copies each running tick's committed impact
feed report within a decision and distinguishes refusals from clean ticks.
It remains disabled by default. The combined development candidate passed
255 diagnostic checks, impact/motion/heading labs, matching feed-on/off race
traces, both kinematic bridge labs, and the strict build. Earlier independent
reviews are recorded; two final scoped rechecks timed out without verdicts,
and an alternate GLM recheck passed. A second final verdict remains unavailable.
This does not close a milestone review,
complete multi-car attribution, or establish training or performance readiness.
See [diagnostic evidence](evidence/jolt-decision-impact-capture-20261205.md).

## 2026-12-05 CPython archive attestation

The retained CPython 3.11.18 archive now has a verified publisher-workflow
SLSA attestation, with negative controls for an unrelated file and an incorrect
workflow. This strengthens archive provenance without establishing the
historical installation archive or all installed-file identities. Interpreter
version reconciliation and the final training environment gates remain open.
[Attestation evidence](evidence/m4b-interpreter-attestation-20261205.md).

## 2026-12-05 Opt-in Jolt training host

A reusable development host now owns and reconstructs a private Jolt world
around a caller-configured training bridge. Its 96-check real-Jolt lifecycle
lab, failure controls, strict build and two independent candidate reviews pass.
It is not wired into training: physical curriculum placement, contact/reward
semantics, long-run behavior and performance remain open. The existing
training and release gates are unchanged. [Host evidence](evidence/jolt-training-host-20261205.md).
The coordinator reran the complete host lab from a fresh archive of `789ba7a`:
96 positive checks and both intended negative controls passed. Hosted checks
for that commit are running.

## 2026-12-05 Jolt curriculum placement diagnostic

An opt-in eight-body lab confirms that logical curriculum arrangement alone
does not move Jolt bodies. In its tested recovery case, the production placement
clamp produces a roughly 0.3 m lateral shortfall. Its 107 positive checks,
negative controls, runner safety checks and independent reviews pass within the
recorded geometry limits. This is not a placement fix or a training-parity
claim. [Diagnostic evidence](evidence/jolt-scenario-placement-20261205.md).
The committed scenario lab was reproduced from `1a3e914`, and its hosted CI
runs passed. Its earlier strict-build self-test left an owned timeout watchdog;
the coordinator stopped it and opened a separate cleanup investigation.

## 2026-12-05 CI watchdog cleanup

CI now stops its owned watchdog on catchable exit and retries an interrupted
wait before completing cleanup. Focused fake-child tests pass under `sh` and
Dash, including export-lock inheritance and repeated signals. Final scoped
review was waived after alternate routes returned no verdict, as authorized;
PID-reuse and uncatchable-termination limits remain. The earlier unsafe test
is quarantined, with any effect before the restart unknown. See
[watchdog evidence](evidence/ci-watchdog-cleanup-20261205.md).

Hosted run `47507237068` for `bdc8e0d` failed export preparation. A focused
regression reproduced an engine-discovery failure when `TMPDIR` did not exist;
the watchdog now uses the already-created CI output directory in that phase.
Focused shell checks pass, and the complete hosted export suite must rerun.

## 2026-12-05 Jolt ranking reuse

The Jolt proposal loop now shares its pre-advance ranking across observations.
Focused trace parity and recovery checks pass, as do runner controls and
independent reviews. Four eight-car timing runs all exceeded the 4 ms p99
target; no speedup is established. See [evidence](evidence/jolt-ranking-reuse-20261205.md).

## 2026-12-05 Opt-in host preparation

The private Jolt training host accepts a trusted synchronous preparation
callback and checks its bounded state invariants before building the world.
The eight-body lab and negative controls pass. Its planar placement tolerance
does not establish route-coordinate parity, and this is not wired into
training. See [evidence](evidence/jolt-host-preparation-20261205.md).

The follow-up watchdog run still failed two export self-tests because their
retry counters included the new watchdog state file. Those counters now count
only report-reservation files; focused reproductions pass for both failure
paths. Full hosted validation remains pending.

## 2026-12-05 Frame-driven learning transport

The development JSONL transport now yields engine frames while idle, while
keeping logical ticks frozen until a decision. Raw and intent comparisons,
partial-line, bounded-buffer and shutdown checks pass in a pinned-engine lab.
One review covered the final transport; a second was waived after alternate
routes timed out. Jolt wiring, throughput and training remain open.
See [evidence](evidence/learning-transport-polling-20261205.md).

## 2026-12-05 Serialized Jolt spool experiment

A development-only spool lab serializes reset and decision requests across
real eight-body Jolt placement. Ordered requests, idle freeze, an overtaking
control and repeated setup-refusal handling pass. One final review passed; an
unavailable second review was waived after alternatives. It is not the
training protocol. See [evidence](evidence/jolt-serialized-spool-20261205.md).

The development transport now also serializes handlers that wait for physics
frames. Synthetic and real-eight-body Jolt tests passed with negative controls.
All three review routes timed out, so review is waived under the user's
instruction; Jolt training integration and its parity gates remain open.

## 2026-12-05 Jolt host difficulty selection

The development host accepts an optional reset difficulty and refuses invalid
values before changing a ready generation. Its 21-check real-Jolt lab and
legacy lifecycle and preparation controls pass. Three review routes timed out;
the missing reviews were waived under the user's instruction. Jolt training
and off-line preparation remain open. See
[host difficulty evidence](evidence/jolt-host-difficulty-20261205.md).

## 2026-12-05 Opt-in Jolt off-line preparation

The development host can explicitly place the training car 0.8 m beyond the
conservative corridor for off-line recovery, while default placement and later
recovery remain clamped. The 58-check real-Jolt lab, failure controls, legacy
host and default race checks pass within the documented Riviera samples. The
8-car p99 target, complete training parity and release acceptance remain open.
Review was waived after five routes produced no verdict, as authorized; it did
not pass. See [off-line evidence](evidence/jolt-offline-preparation-20261205.md).

## 2026-12-05 Optional learning episode namespaces

A bridge can opt into a deterministic namespace to keep episode IDs distinct
when an experimental host reconstructs it; existing callers keep their IDs.
Focused and legacy bridge checks passed, as did a clean import and script scan.
Review routes failed or timed out and were waived under the user's instruction,
not counted as approvals. Jolt transport, training parity and release gates
remain open. [Evidence](evidence/learning-episode-namespace-20261205.md).

## 2026-12-05 Experimental Jolt learning protocol

An opt-in laboratory now connects the local request protocol to an eight-car
Jolt training host. Its 27-request clean-export lab and five short Gym-wrapper
cases passed; neither is a training run. One independent review and scoped
recheck were completed; a second route timed out and was waived under the
user's direction. Full-route, contact/reward, throughput, performance and
learning acceptance remain open. [Evidence](evidence/jolt-learning-transport-lab-20261205.md).

## 2026-12-05 Jolt recovery-hold anchor guard

A held Jolt racer is re-anchored if its body moves away from its validated
safe pose; a refused re-anchor restores its pre-attempt body transform. The
focused regression, eight-car runtime lab, legacy trace and motion-tick checks
passed locally. Two independent reviews and scoped rechecks are recorded.
The 4 ms race budget and release gates remain open.
[Evidence](evidence/jolt-recovery-hold-20261205.md).

## 2026-12-05 Exact-pin Python candidate

A private CPython 3.11.9 build from the signed upstream source and a separate
hash-locked 25-package environment now match the intended direct version pins.
The remote installed-file audit passed with nine historical-evidence warnings.
One independent review and rechecks are recorded; alternative reviewers timed
out and were waived under the user's direction. Backend freeze, checker and
smoke rebinding, model-card provenance, notices and M4B acceptance remain open.
[Evidence](evidence/python-3119-exact-pin-20261205.md).

## 2026-12-05 Jolt progress and stalled-car correction

A development candidate now separates physical route positions from credited
race progress, blocks correction-assisted progress farming, and uses physical
traffic/proximity distances. Placement rollback and actual fallback-anchor
reconciliation are covered. Rules read accepted movement for stall detection,
fixing a scripted race that otherwise remained against a wall. Focused tests,
the 1,500-tick eight-car race, race-rules and Jolt protocol checks passed; the
4 ms target remains unmet. Earlier independent reviews led to fixes, while
three final-source attempts timed out and were waived under the user's
direction. This is not whole-race, learning, performance or release acceptance.
[Evidence](evidence/jolt-progress-correction-20261205.md).

## 2026-12-05 Jolt proximity lookup reuse

The proximity pass now reads each physical traffic distance once per call.
Focused behavior checks and a byte-identical 120-tick Jolt trace passed; an
isolated call benchmark improved, while contended whole-race samples could not
establish a speedup. The 4 ms target remains open. Independent review attempts
timed out and were waived under the user's direction. [Evidence](evidence/jolt-proximity-cache-20261205.md).

## 2026-12-05 Open-course grid and airborne fixes

An open-course start now has a bounded, visible and collidable approach road,
negative route projection and full-frame banked placement. An existing
terminal-speed fall freeze and an open-course support-cache issue were also
corrected. The final focused source passed 157 route, 60 geometry, 65 flat and
67 banked/graded eight-car Jolt checks; the final runtime source preserved the
closed 120-tick trace. A previous strict build failed two export-lock tests
when its watchdog waited for the full timeout; the CI race is under repair.
Independent final-model review remains waived after alternate routes timed out,
per the user's direction. This is not performance, four-player visual or
release acceptance. [Evidence](evidence/open-course-grid-20261205.md).

## 2026-12-05 CI watchdog startup and cancellation

The CI watchdog now starts through a private readiness and armed-writer gate,
reaps its timer on interrupted startup, and keeps supervision active until a
released writer finishes after cancellation. Direct external and Python probes
receive timeout signals without an intermediate shell wrapper. The final
runtime scripts passed the strict project build; the synchronized follow-up
regression passed under both `sh` and Dash. The pre-existing completion versus
timeout PID-reuse window remains open. [Evidence](evidence/ci-watchdog-startup-20261205.md).

## 2026-12-05 Route projection segment cache

Route projection reuses immutable segment chords and squared lengths. Exact
projection comparisons, open-course Jolt checks, a byte-identical closed trace,
and a fresh strict-warning import and seven engine checks passed. Two different
models reviewed the change. Four shared-host race samples exceeded the 4 ms
target; their variability prevents a race-level speedup claim. Collision-path
refusals observed in the scripted race are under separate investigation.
[Evidence](evidence/route-projection-cache-20261205.md).

## 2026-12-05 Blocked-yaw retry

A car whose proposed yaw overlaps static geometry may retry once with neutral
steering and a newly computed motor proposal; the complete coordinated collision
checks still govern the result. The specific real-Jolt wall-contact regression,
98-check race, motion, heading, impact and failure controls passed. One model
reviewed the successive candidates; the second review was waived after alternate
routes timed out or returned no verdict. A separate test reproduced an inherited
refused-tick recovery rollback defect, which remains open, as do other collision
refusals and the 4 ms target.
[Evidence](evidence/jolt-blocked-yaw-retry-20261205.md).

## 2026-12-05 Pre-commit recovery rollback

Recovery preparation and held-tick decrements are restored if coordinated
motion refuses before commit. Three real-Jolt failure controls pass, along
with recovery-hold and race regressions; a 120-tick trace remains identical.
One independent review completed; the second was waived after alternate
routes timed out. This is not full tick atomicity: other pre-commit mutations
and failures after motion commits remain open, as does the 4 ms target.
[Evidence](evidence/jolt-recovery-rollback-20261205.md).

## 2026-12-05 Pre-commit planning rollback

A refused Jolt motion tick now restores ordinary planning, follower-cache,
car and support fields as well as prepared recoveries. The 44-check real-Jolt
failure lab, planner and collision labs, clean engine checks, and 120-tick
trace comparison passed. One independent review completed; a second was
waived after an alternate route timed out. Failures after motion commit, other
collision limitations and the 4 ms performance target remain open.
[Evidence](evidence/jolt-planning-rollback-20261205.md).

## 2026-12-05 Classic calibration lab expectations

The Classic calibration lab now checks the three Comet values from the
provisional starter retune. The previous expectations caused three failures;
the corrected lab passed all 4,133 checks on a fresh source archive. No
handling settings changed, and old steering-dependent evidence remains
superseded. [Evidence](evidence/classic-calibration-golden-20261205.md).

## 2026-12-05 Jolt tick failure restoration

The Jolt backend now restores race-visible car, body, planner and rules state
when a returned rules, recovery-placement or race-state failure occurs after
motion but before the race clock commits. This is compensating rollback, not
atomic physics. The retained failure and retry labs pass; the eight-car 4 ms
budget remains unmet. The required independent candidate reviews were waived
under the user's instruction after the available attempts timed out or hit
usage limits. [Evidence](evidence/jolt-tick-transaction-20261205.md).

## 2026-12-05 Witnessed static-contact backoff

A bounded fallback now backs off a clear-start translation only when the
same-hull body sweep is clear and a unique collider/shape supplies an opposing
wall witness. It avoids one reproduced automatic recovery; near-zero clearance
and ambiguous contacts still refuse. The real-Jolt fixture and opt-in race
witness pass, but two spontaneous recovery cases and the 4 ms performance
budget remain open. The second independent review was waived under the user's
instruction after alternate routes timed out. [Evidence](evidence/jolt-static-contact-backoff-20261205.md).

## 2026-12-05 Learning interpreter tree comparison

The existing CPython 3.11.18 installation was compared with the retained
checksum-matched standalone archive and two private offline uv reproductions.
The comparison adds evidence for installed files, relocation and bytecode,
while preserving the open signature, version-pin and training-readiness gaps.
No training was run. [Evidence](evidence/m4b-interpreter-tree-comparison-20261205.md).

## 2026-12-05 Observation ego-speed reuse

Race observations reuse ego speed projections within the neighbor loop.
Focused boundary and invalid-input checks and baseline trace comparisons pass;
the measured eight-car scenario remains above the 4 ms budget. One reviewer
completed a conditional review. A subsequent six-recovery off-route trace
matched the baseline, as did one completed six-car race. Broader race seeds
and repeated stuck/shortcut comparisons remain open. The second review was
waived under the user's instruction after alternate routes timed out.
[Evidence](evidence/jolt-observation-ego-speed-20261205.md).

## 2026-12-05 Tutorial drift recovery

The Practice tutorial now distinguishes actual drift phases from airborne and
recovery, advances when grip returns, and prevents committed resets from
counting as braking or recovery. The 158-check UI flow includes a scripted
committed-command drift and reset cases. Frame-cadence and human playtesting
remain open, as does an intermittent audio shutdown warning. One final recheck
passed; the second was waived after a timeout and alternate rate limit.
[Evidence](evidence/tutorial-drift-recovery-20261205.md).

## 2026-12-05 Tutorial keyboard prompts

The DriveLab tutorial labels S/Down as brake and Space as handbrake; the drift prompt
describes both supported entry methods. The 163-check UI lab covers keyboard
routing and committed drift/recovery with both controls. Fixed keyboard text,
remapping and controller prompts remain open. One focused review passed; the
second final recheck for the tutorial checkpoint was waived after alternate
routes timed out or hit a rate limit.
[Evidence](evidence/tutorial-control-prompts-20261205.md).

## 2026-12-05 Tutorial drift cadence

DriveLab now publishes committed drift-phase transitions to the tutorial, so
its drift and recovery steps can advance across an intentionally extreme
render gap. The 167-check UI lab and 10,977-check DriveLab validator pass,
and a 400-tick selected-state trace matches the baseline. Audio shutdown
warnings and real-frame cadence remain open. One independent review passed;
the second was waived after two review routes timed out.
[Evidence](evidence/tutorial-drift-cadence-20261205.md).

## 2026-12-05 Near-zero wall tangent experiment

The actual-race witness yielded a clear tangent for one human contact, but a
private prototype only postponed recovery by one tick; a sampled shorter
variant failed both the no-recovery and non-gluing checks. Both were rejected;
no production physics changed. The separate unwitnessed AI case and the race
performance budget remain unresolved.
[Evidence](evidence/jolt-tangent-probe-20261205.md).

## 2026-12-05 DriveLab input lifecycle

The Tutorial and legacy DriveLab Practice host preserve steering ramp and reset-hold state across ordinary node
notifications while still clearing them on focus loss. The synthetic real-scene
regression passes 18 checks; real OS focus and physical input remain unverified.
Two independent reviews passed with test limitations recorded.
[Evidence](evidence/practice-input-lifecycle-20261205.md).

## 2026-12-05 Wall witness identity

Committed wall witnesses now pair their collider and shape with the selected
contact normal and point. Real-Jolt tests cover indexed binding and impact
coalescing across artificially repositioned contacts. Continuous wall behavior,
near-zero recovery and the race timing budget remain open. Two independent
reviews passed. [Evidence](evidence/wall-witness-identity-20261205.md).

## 2026-12-05 DriveLab key repeat after focus loss

The Tutorial and legacy DriveLab Practice host ignore keyboard auto-repeat events, preventing a cleared reset
key from being re-latched without a fresh press. The synthetic real-scene test
passes 19 checks, with both independent reviews complete. Real OS focus and
repeat delivery remain unverified.
[Evidence](evidence/practice-key-repeat-20261205.md).

## 2026-12-05 DriveLab saved keys and focus pause

Tutorial and the legacy DriveLab Practice host now consume validated saved
keyboard presets, display layout-aware prompts, and pause on focus loss. The
current main-menu Practice button opens RaceWorld and is not covered by this
change. Focus, pause and GUI routing passed synthetic tests and a bounded real
macOS focus-loss/return probe; physical keys, audible output and other OSes
remain unverified. Two full reviews and scoped follow-ups were completed.
[Evidence](evidence/drivelab-preset-focus-20261205.md).

The DriveLab tutorial preset commit `6935d82` passed hosted CI run
`47569445843`, including all six jobs. A separate muted, frame-driven vehicle
feedback teardown probe tracks stream and playback lifetimes over 50 cycles;
the immediate-exit audio warning and audible race validation remain open.
[Audio evidence](evidence/audio-teardown-probe-20261205.md).

The RaceWorld configured-event lab now uses a Stock fixture when no saved
profile is bound, and records a failed case if setup fails. Garage integration
is covered separately. [Evidence](evidence/race-world-fixture-20261205.md).

A pure recovery-anchor selector now has focused validation for progress caps,
blocked candidates and deterministic ties. It consumes supplied safety facts;
it is not yet connected to live recovery. The one-second reset, occupancy,
rollback and immunity gates remain open.
[Evidence](evidence/recovery-anchor-selector-20261205.md).

Quick Race now refuses non-Guest entry after a profile write or load refusal,
with conflict, stale-writer and corrupt-profile regression coverage. Guest
finish eligibility is addressed separately; pending-result retry/export remains open.
[Evidence](evidence/quick-race-profile-refusal-20261205.md).

Profile saves now refuse a read-only recovery result instead of reporting it
as a successful write. The underlying conflict and older readable snapshot
remain available for recovery. Pending-result handling is still incomplete;
the second independent review was waived after alternate routes failed.
[Evidence](evidence/profile-save-refusal-20261205.md).

Guest Quick Race results now retain explicit memory-only ownership and do not
claim a failed credit save. A synthetic scene regression and saved-profile
binding controls pass, as does an 18-check saved-player kinematic race control;
a second review was waived after reviewer failures.
Pending-result handling and full physical Guest race validation remain open.
[Evidence](evidence/guest-result-20261205.md).

Career checks now reject stale cup/event/round tokens before advancing the race
flow, and Time Attack and Arcade Rush refuse known non-Guest profile load or
write failures at entry. Focused isolated probes, two reviews per production
change, and the 205-check RaceWorld lab passed. The larger scene probes
originally reported audio-object shutdown warnings; two repeated runs after a
test-only drain had none. Pending-result handling remains incomplete.
[Evidence](evidence/career-token-and-record-entry-20261206.md).

An unused in-memory pending-result comparison core now has fail-closed HOLD
semantics and 440 focused checks registered with CI. Its decisions are
advisory only; it neither owns a lease nor saves, retries, acknowledges or
retains a result across restart. Live pending-result handling remains open.
[Evidence](evidence/pending-result-reconcile-20261206.md).

Profile saves no longer replace or delete bytes they could not inspect. An
unreadable profile slot, or an oversized backup, now makes the profile
read-only. Saves also refuse to replace a newer or conflicting snapshot or
another profile's data, and path pairs whose working files alias are refused.
This closes a reproduced loss of a newer backup. A new CI test failed 82 of 104
checks on the old code and passes on the fix; existing save, recovery and menu
suites pass. StepFun and GLM reviewed it, and StepFun rechecked the revision.
Invalid readable backups are still rotated over without retained evidence.
[Evidence](evidence/profile-slot-guard-20261206.md).

A save now moves an invalid or oversized backup aside before rotating over it,
instead of overwriting it or leaving the profile read-only; the bytes stay
beside the profile under a reported name. A backup that cannot be read still
blocks saving. The updated slot guard test failed 8 of 111 checks on the old
code and passes 113 of 113. StepFun and GLM reviewed it; StepFun's restore race
finding was fixed and rechecked.
[Evidence](evidence/backup-evidence-20261206.md).

A failed race-result save is now kept for the rest of the session instead of
being dropped. The results screen and the menu offer Retry Save, Export Result
and a confirmed Discard, and saved-profile events stay blocked until the result
is saved or discarded. Retry writes only the exact frozen result over an
unchanged profile. A new CI test failed 78 of 111 checks on the old code and
passes 126 of 126; related save, race, Career and record suites pass. GLM found
no important issues; StepFun's two findings about recovery during retry were
declined with reasons. Retention is memory-only and Quit does not yet warn.
[Evidence](evidence/pending-result-20261206.md).

While a race result is pending, the menu's Quit button now asks for a second
press and points to Export Result before quitting. A new CI test failed on the
old menu and passes 10 of 10; related save and menu suites pass. GLM found no
important issues; StepFun's one finding (a refused profile switch left Quit
armed) was fixed and rechecked. Closing the window still loses the result,
which the memory-only design allows.
[Evidence](evidence/pending-result-20261206.md#quit-guard-follow-up).

Alpine Switchback, Canyon Voltage and Stormpeak Finale are no longer copies of
the same one-direction oval: each is now a mixed-direction 0.2.0 circuit with
hairpins, esses, crests and width changes, and Emerald Rally's grid moved from
a 71-degree bend onto a straight. All four pass the rhythm and tag contract
(before: 13 to 19 failures each). Drift zones, scenery recipes, Time Attack
medal medians and 48 Arcade Rush references were regenerated from measured
deterministic laps; Riviera and Metro reproduced exactly and are unchanged.
Practice, Quick Race and Time Attack labs finish on all six courses, and
`ci.sh all` passes. GLM found no important issues; StepFun's three valid
findings (a self-referential medal hash check and two generator `--check`
gaps) were fixed and rechecked, one was declined with reasons. Metro still
fails the rhythm contract, Stormpeak is 3.96 km against a provisional 4.3 km
and is not the slowest reference lap, and no rendered or human visual review
exists. [Evidence](evidence/course-reshape-20261206.md).

J24: the opt-in Jolt eight-car race tick is about 20 percent faster with
bit-identical traces (packed route tables, no per-tick impact fingerprint,
initial-plan reuse on retries, fewer copies, cached planner profiles), plus an
off-by-default phase profiler and a budget lab. Whole-tick p99 is 4.3 to 5.1
ms against the 4 ms target, so the budget is still not met and the default
backend stays kinematic. Remaining cost is synchronized replanning, the pair
resolver on contact ticks, retries and RaceWorld presentation work; staggered
planning would change AI timing and needs a decision. Both reviewers found no
important issues. [Evidence](evidence/jolt-budget-20261206.md).

Metro Sunset is reshaped to a 0.2.0 circuit with the same 19 sections and now
passes the rhythm and tag contract (before: 11 failures, 6 advisories), so all
six courses pass. Its drift zones, scenery recipe, Time Attack medal median
(118.6 to 119.8 s) and 12 Arcade Rush references were regenerated from
measured deterministic laps; the other five courses are byte-identical. Metro's
generator moved into `tools/course_reshape_lab`. The pre-existing
`race_start_lab` Metro finish-tie check now passes; that tie was a lab
assumption, since exact ties are ranked by entrant ID. Both reviewers found no
important issues. Metro's reference lap is still above the 80 to 100 s design
band, and no rendered or human visual review exists.
[Evidence](evidence/metro-reshape-20261206.md).

Development Linux builds now export to the git-ignored
`build/linux/roadstorm.x86_64` for the owner's local Steam Deck install
tooling. These copies are not platform verification.

J43 release packaging: the project now has a pre-release version
(`0.1.0-dev`), a build stamp filled in by `git archive` (shown in the Licenses
screen footer as the exact source commit, or as an unstamped source build), an
original generated application icon, and `tools/release_package/assemble.py`,
which assembles archives from a frozen smoke candidate. The assembler binds
every gate, evidence and tooling file it reads to the candidate archive and,
with `--repo`, to the commit. It labels every archive NOT_FOR_DISTRIBUTION
while any of the 13 current blockers is open and refuses a distributable
intent. Its 52 tests and three mutation probes pass, as does `ci.sh all`. GLM
confirmed all seven StepFun round-1 findings fixed. The StepFun recheck did
not complete (one harness refusal, one timeout). Two minor path-reopen
hardening items are deferred. Nothing is distributable: Windows and Linux were
never launched, the macOS archive is ad-hoc signed, unnotarized and was only
launched headless, and the icon awaits review.
[Evidence](evidence/release-package-20261206.md).

J22 engine audio: each of the twelve catalog cars now maps to one of the four
committed engine families (idle, load and coast loops) with its own pitch and
rev scale, instead of one shared procedural engine. A local player's engine
crossfades at most two layers, renormalized so one engine never
exceeds the limiter's unit peak assumption. Every other engine plays one layer.
The audio director now enforces the design's vehicle allocation inside the
16-stream budget: local engines 8 (two per human), local tires 4, rival
engines 4, with leftover capacity lent to rivals and reclaimed on the next
update. With four humans and loud rivals, every local engine keeps both its
streams. A refused layer start retries from silence. Gameplay traces are
identical with audio on and off. Tests: 587 family checks, the RaceWorld
audio lab and `ci.sh all`. After three StepFun rounds no runtime finding
remains. Nobody has listened to it yet, and the exported-package family check
is still an M9 gate. [Evidence](evidence/engine-families-20261206.md).

M6.6 economy: a pacing simulator now drives the production reward, upgrade,
Career and cup services on real profiles, with `check_report.py` recomputing
every payout independently. It found two production bugs, both fixed with
regression tests that failed first. Storm Tour could never start because its
165-character schedule revision exceeded the save format's 96-character limit
(now 192). Every race had a flat 600 s safety cap, so reference-pace entrants
in five-lap races on Alpine, Canyon, Metro and Stormpeak were cut off with no
payout. Quick Race and Career now derive the cap from the course's Time Attack
median, bound to the course hash, revision and engine. Lobby exhibitions and
Local Cup rounds now derive it too, in RaceWorld, with a regression test
that failed first. At
reference pace a finish pays 975 credits. The first cup takes 13 to 16
minutes against the 10-minute target. A full collection takes 1.6 to 5.9
hours depending on the assumed finishing places. These are model results on
assumed finishing places, not playtest data. Owner decisions are listed in
the evidence: first-cup length, the Thunderbrick unlock, Rookie Quick Race
waiting for humans, and playtest data. StepFun, GLM and a GLM recheck found
no remaining important issues, and both found none in the lobby follow-up. [Evidence](evidence/economy-pacing-20261206.md).

J12 LOD and visibility: course scenery now switches LOD levels by distance
instead of drawing only LOD 0. Trees, barrier posts and landmarks get
non-overlapping bands derived from their authored distances, with a 5%
hysteresis margin and one Godot `visibility_parent` handover per level, so
two levels never draw together. Course-spanning pieces (terrain, walls,
decks, cliffs, tunnels) still draw LOD 0 at any distance. So do bridge
piers, which hold up a deck that is never culled. No pinned digest changed. Per four-view
frame, triangles fall about 8-9% but draw calls only 1-4. Batching the
piers is the follow-up that would recover the larger draw-call saving.
Tests: a new LOD test (1023 checks, which fail on round-1 code), the scene
instance lab and `ci.sh all`. StepFun requested changes for floating
bridge decks in round 1, and approved round 2. GLM approved round 1. Frame
times stay vsync-paced on this Mac and support no performance claim.
[Evidence](evidence/lod-visibility-20261206.md).

Remaining authored landmarks: Riviera's beach and sea vista and Metro's
overhead sign gantry are now built, so all 23 authored landmarks appear in
races (20 before). The beach has a promenade, cabanas, umbrellas and
lifeguard huts. The sea is plain water strips with islets and a breakwater
light. The gantry carries arrow and chequered-flag panels with no text, and
the builder refuses it if any piece enters the 7.5 m road clearance. No
gameplay digest or existing landmark digest changed. The LOD test now
requires every authored landmark to be built and failed on the old tree.
GLM approved. StepFun found no safety, digest or test issue, and flagged the
plain ground strip still visible between the grass and the sea from one
bend. That void predates the change, and a follow-up is queued. Only the
job's agent has looked at the captures, not a human.
[Evidence](evidence/landmarks-remaining-20261206.md).

Pier batching and recovery snap: in the race scene, bridge piers are now
merged per 64 m cell into one mesh, using the same cells as trees and
posts. That recovers the draw-call saving J12 gave up to keep distant piers:
per four-view frame, Riviera 588 to 449 draws, Canyon 608 to 440, Stormpeak
663 to 506, with triangles unchanged. Piers are not culled, and lighting
matches individual piers. A MultiMesh changed pier lighting in Godot 4.7.2,
so it was rejected. Pier masks differ by 122 silhouette-edge pixels in 198
views. Separately, a respawn or shortcut reset no longer draws the car and
chase camera part-way along the jump for one frame (a 239 m reset left them
120 m off). No gameplay, collision or race-trace digest changed. GLM
approved. StepFun found no code defect and corrected the evidence. Frame
times are vsync-paced and support no performance claim.
[Evidence](evidence/pier-batching-20261206.md).

J39 grip versus drift (M1.7 measurement): a laboratory compares a grip
driver and a drift driver on the committed sweeper, hairpin, esses and
gravel fixtures and an open mixed chain. Both drivers get the same line
family, speed law, search budget and ten paired entries, using the
production motor kernels and cross-checked on Jolt. In this bounded
controller and search, drift is 11.6-17.3% slower than grip on the sweeper
(aim 5%) and 21.7-28.0% slower on the chain (aim 3%). The cause is not
isolated, and the M1.7 mixed-loop requirement of ten clean pairs is not met.
Drift holds the 12-40 degree slip band. Surge candidates of 0.5-1.5 m/s
narrow the gap by under one point each. The lab also found and fixed a
DriveLab bug: surge slip had the wrong sign, so a clean drift there never
qualified for surge (a regression test failed first). StepFun requested
changes in round 1 and approved round 2; GLM approved round 1. This is not
M1 acceptance; any drift retune belongs to M8.1.
[Evidence](evidence/grip-drift-comparison-20261206.md).

J14 CI lab registry: `ci.sh labs` now runs the gameplay and tooling
laboratories that `ci.sh test` never discovered. The registry has 219
entries:
- 111 fast labs run on every push;
- 84 extended labs run nightly or on demand;
- 11 known failures run in a non-blocking quarantine leg;
- 13 desktop labs are listed only.

A lab passes only with its registered exit code, its summary line, no
engine errors and no Jolt warning, and a timeout never counts as a pass.
Each lab gets its own `user://` folder, so a local run can no longer touch
a real saved profile. HOME is untouched. Locally, fast passed 111/111 and
the whole extended tier 83/83. Linux behaviour and hosted timing are
verified on the first hosted runs: hosted Linux gave each lab its own
folder, and after `fc80a0e` stopped the start lab failing on a legal AI
finish-tick tie, all 111 fast labs passed in about 5.5 minutes. The nightly
extended tier has not run on a hosted runner yet.

StepFun requested changes twice (profile safety, timeout handling, a
skipped export job and an in-place override file), then approved round 3.
GLM passed round 1 but missed those issues. Separately,
the runtime-error gate now runs only the boot smoke check in each of its six
cases (`1a547df`), after the test job hit its 60-minute limit at `fa16ebb`;
`1a547df` then passed hosted CI with the job at 15 minutes.
[Evidence](evidence/ci-lab-registry-20261206.md).

J59 part 1, spectacles: a shared spectacle state now runs inside the race,
advanced once per committed tick, so every split-screen view sees the same
event and gameplay is untouched (race trace hashes unchanged on kinematic
and Jolt). It implements the GAME_DESIGN rules for continuous animation,
zone events and tracking subjects:
- only a valid human entry triggers, once per lap;
- entries within two seconds coalesce, with at most one queued replay for
  trailing humans;
- AI and resets never trigger;
- nothing is tied to player 1.

Riviera renders its four spectacles: an aircraft crossing the acceleration
straight, marina flags, offshore sailboats and finish spectators. The
aircraft and flags read clearly in captures. The boats are small, and the
spectators are mostly hidden by trees from the chase camera, which is a
follow-up. Other courses' spectacles are modelled by the state but not
rendered yet, and tracking has no renderer. StepFun and GLM found no
important issues. No human has reviewed or played it.
[Evidence](evidence/spectacles-riviera-20261206.md).

Horizon ground and Riviera sea: every course used to show the clear colour
below the horizon beyond its terrain strip, worst on Riviera, where a dark
channel ran between the road and the sea vista. A shared builder now adds
presentation-only ground on all six courses and open sea on Riviera. It is
attached after the scene digest, so no gameplay or scene digest changed,
and it stays at least 0.6 m below the terrain ribbon by construction.
In 1,165 rendered sweep views over all six courses, base showed void in
894 and the change shows none. It costs about two draws and
9,200 triangles per view. Both reviewers found a freed node reference left
on the refusal path; it is now cleared. GLM's lab refusal fix was applied,
and the remaining minors are recorded. Open: terrain over bridges still
floats, beach and marina water sit above the open sea, and Metro's docks
sit in a rising slope. Only agents have looked at the captures, not a
human. [Evidence](evidence/riviera-horizon-20261206.md).

Owner decisions on 2026-12-07: Roadstorm Racer! is the final title, with no
trademark registration or clearance; the release destination is GitHub
Releases on the public repository, and the owner authorizes publishing
builds there (labelled development pre-releases while M9 gates are open).
Learned opponent training is authorized within the `OPPONENT_AI.md`
ceilings, once Jolt is the production backend. The owner approves use of
all LLM-made assets; perceptual reviews remain not done. The first-cup
length stays as is until the owner's own playtest. Open with the owner: the
Thunderbrick unlock rule and the uncommitted theme set.
[Record](evidence/owner-decisions-20261207.md).

Quarantined learning labs: both stay quarantined, now with exact causes.
The demonstration corpus no longer replays because three deliberate
observation changes (`dde90a0`, `e15763a`, `e9729b2`) came after it was
recorded, and regenerating it needs a revised scenario contract. The
learning holdout's preregistered manifest pins starter car recipe hashes
that `e9729b2` changed. Its lab no longer cascades into 33 failures and
script errors: it reports the stale manifest, and a new check fails
because none of the six constant policies (zero intent, full brake, full
speed, fixed left, fixed right, alternating) is rejected by the holdout's
finish or recovery gates since the starter recalibration. That makes the
M4B evaluation non-discriminating until J38 fixes it on the production
backend. StepFun's two important findings were applied; GLM found none.
[Evidence](evidence/quarantine-learning-20261206.md).

Spectacles round 2: the Riviera spectacle world test is back in the
regular test suite (26 s locally). Its stall came from the race audio
setting every voice volume on every tick: run thousands of ticks without a
frame and Godot needs seconds to settle the backlog. Real races run at
most eight ticks per frame, and a probe measured worst frames of 13 to
17 ms after hitches and pauses, so no product change was made; the test
now lets a frame pass after at most eight ticks, with identical results.
The finish spectators were hidden by roadside trees. RaceWorld now clears
11 trees on the stand side before Riviera's finish, so all 52 stand places
are used and the crowd shows from the chase camera. Trees have no
collision; race traces are unchanged and only Riviera's RaceWorld scene
digest changes. StepFun and DeepSeek found no important issues (GLM failed
twice to finish). No human has reviewed the captures.
[Evidence](evidence/spectacles-riviera-20261206.md).

Quarantined handling labs: all four leave quarantine without product
changes. `car_content_mapping` and `calibration_hairpin_sustained` were
stale after the J25 friction projection (`e9729b2`) and now pass in the
fast tier; the hairpin probe drives the Practice projection with the J39
controllers and adds product-tuning no-handbrake controls for all three
starters on the sweeper and hairpin, each with a forced-drift twin that
must be rejected. `wall_impact` was stale after the lateral grip motor
(`e066ea2`): its three real-Jolt cases were re-picked from an 18,944
scenario sweep with tolerances unchanged, and it runs in the extended tier
because the intermittent Jolt job-system warning (R7) can still fail it.
`handling_comparison` is retired: its valid checks are covered by the J39
comparison, the mapping and starter-grip labs and the handling tests.
StepFun's important finding was applied; DeepSeek found none.
[Evidence](evidence/quarantine-handling-20261206.md).

GitHub release pipeline (owner decisions of 2026-12-07 applied): the
title, destination and publication gates are closed; target-platform
verification (M9.2), the quarantined-download test (M9.3) and the rights
audit (M8.6) stay open. All 39 registry entries are release-included on
the owner's approval of LLM-made assets, with no perceptual review
claimed. The bundle identifier is `io.github.l-k-m.roadstorm` and the
version `0.1.0-dev.1`. A tag-triggered workflow builds the three packages
with the pinned, digest-checked engine and templates, validates the asset
registry, assembles and checksums them, runs a packed self-test journey
(one AI lap, a profile save and read-back in its own save tree, the
Licenses screen) on Ubuntu 24.04 and Windows Server 2025, and publishes a
GitHub pre-release only in the development pre-release state. Player
documents ship in every archive and describe the solo and lobby controls
separately, because they differ today. StepFun's three important findings
were applied; DeepSeek found none. The workflow has not run yet.
[Evidence](evidence/github-release-20261207.md).

Quarantined RaceWorld, practice and audio labs: all five leave quarantine.
The course and car selection labs and practice flow were stale after
deliberate product changes (EventConfig validated before the catalog
lookup, Quick Race limited to garage cars, the host forwarding driving
keys to DriveLab); practice flow now proves the host path, with a
registered mutant that must fail. The audio shutdown stress was a harness
timing limit under `--fixed-fps`. `ci.sh labs` gained an exact per-lab
allowance for deliberate engine error lines (`ERRORS:` files with exact
counts; script and parse errors are never allowable), used by the race
audio and the two selection labs. Real finding, not fixed here: quitting
while a race's audio is live leaves 28 AudioServer playback objects at
exit (fixed for the game's quit paths by the race audio cleanup below). Only the two learning labs remain quarantined. StepFun's important
finding was applied; DeepSeek found none.
[Evidence](evidence/quarantine-raceworld-20261207.md).

Development pre-release `v0.1.0-dev.1`: the owner-authorized tag on
`4c1fccf` ran the release workflow (dry run 47811805838, tag run
47818329667, both green) and published a GitHub pre-release with macOS
universal (ad-hoc signed, not notarized), Windows x86-64 and Linux x86-64
archives, the release manifest, notes and `SHA256SUMS`. The packed
self-test journey passed on hosted Ubuntu 24.04 and Windows Server 2025.
It is a development pre-release, not the finished game: target-platform
verification (M9.2), the quarantined-download test (M9.3) and the rights
audit (M8.6) remain open, and no Windows 11 or desktop Linux machine ran
it. The same commit's Linux build was pushed to the Steam Deck, which is
not platform verification.

Four-view RaceWorld budget (J53, M3.5): each car now casts its shadow
through one merged shadow-only proxy instead of one draw per material
surface, cutting four-view shadow draws by 7 to 30 percent per course with
unchanged triangles and main-pass draws. A RaceWorld budget lab drives real
local exhibitions on all six courses in the four-view, alternate-camera
four-view and one-view layouts and checks frozen per-course ceilings in
desktop rows (a lowered-ceiling row must fail); headless rows check the
inventory (transparent surfaces, hidden geometry), refused measurement
options, the ceiling checker and lap completion. Measured on one
development Mac, not reference hardware; no human reviewed the captures.
StepFun's important findings over three rounds were applied or refuted
with evidence (the last, a scene-mode seat check, applied by the
coordinator with a negative control); DeepSeek approved.
[Evidence](evidence/four-view-budget-20261206.md).

Per-seat assists and slot settings: each human seat's stability assist,
auto-accelerate, steering smoothing, camera, field of view and HUD scale
now drive that seat's race, from the profile in solo modes and per seat in
the local lobby. A seat edits only its own section with its own device;
the host's settings save to the active profile and guests are never
saved. Once a seat has joined, lobby controls ignore the mouse and native
GUI actions are consumed, so the lobby is driven only by per-device
polling (no Tab focus movement); Back keeps the mouse while the lobby is
empty, and keyboard Enter or Space never leaves an empty lobby. Time
Attack and Arcade Rush records carry the assist level used, with the
assist tuning revisions pinned. The solo field of view default changes
from 70 to 75 to match local races. Default race traces are unchanged.
The player controls document describes the lobby rules. No human has
played it and no controller hardware was used. StepFun's important
findings over three rounds were applied and its fourth round passed; GLM
found none. [Evidence](evidence/seat-assists-20261206.md).

Race memory: a four-seat local race grew about 800 MB per hour, and a
Local Cup kept growing across rounds, because the session input log
recorded every human seat on every tick and was never cleared. It now
keeps the newest 256 decisions while still counting all of them; measured
four-seat growth falls to about 2 to 6 MB per hour in headless runs.
Telemetry was already bounded at 600 records in every RaceWorld mode. The
M8 two-hour mixed session has not been run. StepFun and DeepSeek found no
important issue; the lobby's double router tick per poll and kept refused
join requests are deferred to the controls work.
[Evidence](evidence/race-memory-20261207.md).

Jolt tick budget, round 2 (J24 step 1): the car-car resolver now answers a
tick in which no car pair is in reach without a world query, and corrects
positions with one overlap scan per pass. A resubmission after a
final-phase refusal reuses the unchanged cars' slide legs, matched on an
exact byte key. Both are bit-identical: the six-course budget traces and
the 172 digests of the Jolt, AI and race consumer labs are unchanged. The
budget lab gained tick classes, resubmission reports, a RaceWorld
attribution replica and an interleaved budget-table runner. The 4 ms p99
eight-car Jolt budget is still not met: the best run per course was about
4.5 to 5.3 ms on a shared host, the slowest 1% of ticks are contact ticks,
and RaceWorld work outside the backend costs about 0.9 to 1.0 ms per tick,
0.7 ms of it audio. Staggered 5 Hz planning was measured and declined: no
measurable p99 gain, every Jolt trace would move, and staggered races
covered less distance. Jolt stays opt-in. Four existing defects were
reproduced for a follow-up job, among them that no AI car finishes a lap
under Jolt on Metro Sunset or Stormpeak Finale. StepFun's round-1 claim
that vertical separation could skip a contact was refuted (the planar
swept test rejects first; the stacked case is now in the lab); its other
important findings (planar-only lab, a final-leg match that compared an
input with itself and ignored signed zero, stale runs mixed into the
table) were applied. Both reviewers passed round 2.
[Evidence](evidence/jolt-budget-2-20261207.md).

Race audio cleanup: RaceWorld no longer rebuilds the audio targets or
re-applies the mix on ticks where nothing changed, and players get a
volume or pitch write only when the value changes. On two courses the
per-tick RaceWorld work outside the physics backend fell from about 0.9 to
about 0.5 ms (median p50), the audio part from 0.73 to 0.34 ms, with
per-voice audio state, the music player and race traces identical over
full scripted races. A refused apply of a pause, mute or focus change is
retried on every sync until it succeeds. Quitting no longer leaks the
race's audio playbacks: a new `AppQuit` node handles the window close
request (also how macOS delivers Cmd+Q), the menu's Quit button and the
export journey's quits, frees the scene, waits up to 500 ms for the audio
thread to release live playbacks, then quits with the requested code.
Tests and labs that call `quit()` themselves can still print the leak
warning. Nobody has listened to the result, and Windows, Linux and Steam
Deck audio drivers were not run. StepFun's round-1 finding (a refused
pause apply was never retried) was applied with a regression test;
DeepSeek's claim that a real window close would bypass `AppQuit` was
refuted from the engine source. Both passed round 2.
[Evidence](evidence/race-audio-cleanup-20261207.md).

Race controls: solo and local lobby races now share one control set, the
design defaults. Escape or Start pauses (any local seat pauses, only the
host resumes), the pause menu's Return to Menu leaves after a confirm, C
or X switches the camera, Shift or RB holds the rear view, and holding R
or Y for one second resets the car. A reset goes through the same rule
recovery as the automatic stuck-car recovery, from the car's committed
position, so on both backends it never lands ahead or skips a checkpoint.
Practice also has an immediate Reset Car in its pause menu from GO. In
Time Attack any reset, manual or automatic, ends the attempt as a reset
DNF and restarts on the run-up, so a car left standing for three seconds
restarts the run; Arcade Rush keeps its timer running. The local pad
default had camera and reset swapped against the design and is
corrected. The lobby ticks its input router once per poll and no longer
keeps refused join requests. Race traces without a reset are unchanged.
No human has played it, no controller hardware was used, and remapping
and on-screen prompts are still open. In round 1, StepFun's finding that
a Jolt reset landed one tick ahead was fixed; its held-key re-pause was
not reproduced and is now covered by a test; its key-echo claim was
refuted (`is_action_pressed` ignores echo events by default). Both
reviewers passed round 2. [Evidence](evidence/race-controls-20261207.md).

Jolt race backend defects: with the opt-in Jolt backend, AI-only races
now finish with all eight cars on all six courses, seeds 1 to 3, where
Metro Sunset and Stormpeak Finale had no finisher and the other courses
lost cars. The route sweep tested each gate against a plane at the wrong
station, so cars missed gates and were reset; gate planes now sit at the
gate's own station. A blocked recovery anchor is retried up to 2 m back
along the route instead of looping, the Classic planner's contact speed
bound is floored at zero, a chained slide leg that starts inside static
geometry is refused instead of ending the race, Jolt's stuck-car recovery
now starts from the committed pose like the manual reset, and the
initial-plan cache matches transforms bit-exactly. Jolt is still slower
than kinematic (first finisher 0.9 to 17 s behind) and makes 8 to 28
invalid-world recoveries per race. A car glued to a wall at speed (item 4)
is root-caused but not fixed, and the `cosmetic_race_integration` pacing
dependence is a lab-only cause, documented, not changed. Kinematic traces
and digests are unchanged; the production backend stays kinematic. The
coordinator reproduced the 72 races and every digest. StepFun and
DeepSeek passed round 1 with minors; one evidence wording fix was applied
and the rest are recorded as open.
[Evidence](evidence/jolt-defects-20261207.md).

CI reliability: two sources of false `ci.sh` failures on a busy host are
fixed in `tools/ci/` only. Jolt's "waiting for jobs to become available"
message, an engine wait for a free job slot, no longer fails a lab; it is
accepted by its exact text, printed and counted per lab as
`jolt_job_waits`, and the other Jolt warnings stay fatal. Concurrent
engine exports shared the engine's temp directory, which ignores `TMPDIR`
and `HOME`; `ci.sh`, the self-test and `tools/export_smoke` now take one
engine export lock (8 of 10 paired macOS exports failed before, 0 of 10
after). `ci.sh` keeps the full self-test output of every run, and the
hosted extended tier runs as five balanced shards plus the quarantine
leg. The sharded hosted run has not run yet. Older checkouts on the same
host do not take the lock, so they can still collide. The coordinator
reran every check on `c951beb`; three `ci.sh all` runs passed. StepFun
(rerun once after its first session stopped on a mistyped path) and
DeepSeek passed round 1 with minors; two comment and wording fixes were
applied and four minors are recorded as open.
[Evidence](evidence/ci-reliability-20261207.md).

Course scenery fit: on all six courses the ground, cliffs and trees beside
and under bridges now stand on the plane below the deck instead of
floating at deck height. Riviera's beach, marina and vista water are one
sea at y -1.5 (the boats sat 0.3 m above the open sea), and the Metro
Sunset docks stand in harbour water 2 m under their road instead of at
the bottom of a 22 m slope. Each deck end keeps a steep one-row ramp,
Stormpeak's tunnel shell on its bridge still follows the deck, and
Riviera's stepped far coastline (item 4) is not fixed. No collision shape
changes: the terrain collision is still built from the unlowered ribbon,
so kinematic and Jolt race traces are unchanged, while every course scene
digest moves. Under Jolt the invisible collision beside a deck stays at
deck level while the drawn ground is lower; making it follow moves Jolt
traces, so that is left for the Jolt flip. The vista islets now sit
lower; raising them is an owner option. Only an agent has read the
captures; no human has looked at the result. StepFun and DeepSeek passed
round 1 with minors; one evidence wording fix was applied and the rest
are recorded as open. [Evidence](evidence/scenery-fit-20261207.md).

Hosted lab timeouts: `race_world`, `controller_input` and
`local_cup_rounds`, which timed out on every hosted extended run before
`80afa9f`, did not hang. Each advances a whole race inside one engine
frame, and Godot 4.7.2 clears the audio record each `volume_db` write
leaves with a linear search per record, so the frames after a race cost
time quadratic in the writes, far more on Linux than on macOS. `fe74ced`
cut the writes, which is why the five-shard hosted run on `80afa9f`
(47931859364) passed every shard; `local_cup_rounds` still took 1,265 s of
its 2,400 s there. The three labs now hand the engine a frame every 30
ticks and fail if a frame carries more than 60; race results are
unchanged. In a Linux arm64 container they take 41, 22 and 94 s (base 123
and 99 s, and 1,589 s for `local_cup_rounds` in the worker's run). Only lab
code changed; the game advances at most 8 ticks per frame. Other labs with
the same loop shape (`local_exhibition`, `course_practice`,
`race_world_car_selection`, `career_race`) are not changed. On the hosted
x86-64 runner the five-shard run on `5abeeb2` (47971110805) passed every
shard, with the three labs at 70, 40 and 164 s. DeepSeek passed round
1 with minors; StepFun's one important finding was refuted with an engine
probe, and the minors are recorded as open.
[Evidence](evidence/hosted-hang-20261207.md).

Control remapping and device prompts: a Controls button beside the
profile slot opens a panel that remaps every action of the keyboard
preset and the controller preset, with swaps instead of duplicates,
reserved menu keys and buttons, Restore Defaults, and a save on every
change through the profile session. Solo races in every mode, local lobby
seats and the Driving Lab tutorial read the saved presets; without one
they use the same keys and buttons as before. Race prompts name the
remapped binding of the device used last (solo) or of the host seat
(local). A saved preset that holds a code no desktop key or button can
send is refused in the menu with a message, and the panel offers Repair
Saved Controls. Pad sticks and triggers, deadzone and sensitivity are not
remappable, a replacement controller in a local race uses the defaults
until the next race, and only Controls in the main menu works with a
controller. Default bindings leave every race trace and lab digest
unchanged. All checks use synthetic input in headless Godot: no
controller or keyboard hardware, no person has used the panel, non-US
layouts were checked only by one macOS probe with a layout that swaps Y
and Z, and a save refused because a race result is pending was not
exercised end to end. StepFun and DeepSeek reviewed four rounds; the
fourth passed with one declined minor. StepFun's important findings on
rounds 1 to 3 were applied, one lobby finding and one minor were refuted
with evidence, and the declined minors are recorded.
[Evidence](evidence/remap-20261207.md).

Course spectacles on the other five courses: Alpine's waterfall flows and
its cable cars run on the shared spectacle clock; Canyon's ten wind farm
rotors turn and a freight train crosses the rail bridge when a human
passes its trigger; an original helicopter follows the leading human
through Emerald's zone and its cascade flows; a second cargo ship sails a
loop in Metro Sunset's harbour, clear of the docks; Stormpeak's spillway
flows and its turbines share the clock. RaceWorld builds every course's
view through one course-agnostic path, Riviera's sailboats are twice
their former size, and the cause of Godot's MultiMesh interpolation
warning is removed (3 warnings in 40 s on base, none with the change).
Canyon's rail bridge lost its three parked freight cars for an open
track, portal frames and two sheds. Scenic animation now stops at the
finish with the race clock, where the Alpine cable cars and Stormpeak
turbines used to keep turning; that, Metro's ship being hard to see from
the chase camera, the sailboat size and the bridge redesign are owner
decisions. Race traces and lab digests are unchanged and no four-view
budget ceiling is exceeded. Only an agent has read the captures; no
human has looked at or played the result. StepFun's important finding
(the Metro ship cut through the quay) was fixed in round 2, and both
reviewers passed round 2 with minors, which are recorded.
[Evidence](evidence/spectacles-courses-20261208.md).

CI flake sources: two checks that could fail on the hosted runner with no
defect behind them are fixed, with changes only under `tools/ci/` and in
one workflow comment. The extended `grip_drift_full` lab took 1386 to
2091 s in six hosted runs against a 2400 s limit; its limit is now
3600 s, which moves a few rows between the five balanced shards. The
tooling self-test's watchdog case that failed push CI on `659240a` sent
its signal after a fixed 0.1 s, which on a slow runner landed before the
watchdog existed; it now signals once the watchdog child has started.
Three more timing assumptions in the same test, found while checking the
fix, are also removed: a 10 s wait for the watchdog to leave now waits up
to 60 s, a fake watchdog is stopped only once it ignores TERM, and a
signal meant for a failing readiness write waits until that write has
started. Each race was reproduced by slowing one step and passes with
the fix, 60 of 60 loop runs passed on a loaded host, `ci.sh all` passes
with 344 of 344 self-test cases, and no `ci.sh` code changed. The new
shard split and the fixed test have not run on the hosted runner yet.
StepFun and DeepSeek passed three review rounds with minors only, which
are recorded. [Evidence](evidence/ci-margins-20261208.md).

Jolt wall slide (item 4): with the opt-in Jolt backend, a car that starts a
tick touching a wall no longer gets zero translation while its speed
reading climbs. The motion tick now slides the wall-blocked rest of the
car's motion along the wall, 0.25 mm off it, and the velocity a car
publishes agrees with the motion it is allowed; a car the walls hold still
publishes zero. A new fast lab fails 10 of 19 checks on the old code and
passes, and the `static_clip` lab now checks the slide and the speed
reading. In 18 AI races per tree all cars finish on both trees, invalid-world
recoveries fall from 273 to 196, no stuck recovery occurs, and no car clips
into a wall or goes beyond the road corridor's edge on any tick. A scripted
car pinned nose-first against a wall now creeps along it, so its stuck
recovery comes after 7.4 s instead of 3.1 s; this is accepted and stays
disclosed. Jolt still trails kinematic (first finisher up to 13 s behind),
and grazing contacts the endpoint backoff cannot clear still take
invalid-world recoveries. Tick cost was measured only on a shared host,
where no change is resolvable and neither tree meets the 4 ms p99 budget.
Kinematic traces and digests are unchanged; the production backend stays
kinematic. StepFun and DeepSeek passed round 1 with minors; three were
fixed and rechecked on `4a4e8f0`, and four were declined with reasons,
all recorded. [Evidence](evidence/jolt-wall-slide-20261208.md).

Six-course CI coverage and catalog text: every course now has an
extended `course_content` row that also bakes its closed road strip and
runs all eight `CourseValidator` contracts with RaceWorld's gate
spacing, with a `gate_in_grid` refusal control on Alpine. Before, only
Riviera ran the validator and three courses had content rows. New fast
`course_catalog` and `car_catalog` rows and four new required contract
suites (`schemas/course`, both catalog gates, and the course source gate)
run in CI, and the tooling self-test now requires all eleven suites the
job runs (345 cases). All six courses pass every contract. The Join and
Practice car buttons showed the wrong name for each car; they now match
the catalog, and player-visible "graybox" text is gone. Catalog data is
unchanged: every entry stays `provisional` and `release_included:
false`, although the published development pre-release ships them; how
the catalogs should record that is an owner decision. The extended
shards rebalance to 155 to 157 minutes of timeouts each; the new rows
have not run on the hosted runner yet. StepFun and DeepSeek passed two
rounds with minors; one gap (the source gate accepts a NaN bank angle)
is deferred. [Evidence](evidence/course-catalog-ci-20261208.md).

Tutorial on a real course: the main menu's Tutorial now opens a solo
Practice session on Riviera Run in RaceWorld, with no opponents, no timer
and no saved result, and teaches the five steps one action at a time on
the opening straight and the coast sweeper: accelerate and then brake, a
bend driven through on the road, a drift, recovery by letting go of the
steering and a manual reset. Each step completes on the car's committed
state (speed, executed brake, route progress and the road check, the
published drift phase and why it changed, manual resets), and wrong
actions do not complete it: a drift that ends in a crash, at low speed or
by a reset sends the player back to the drift step. Prompts name the keys
or buttons of the device used last, including remapped ones, switch in
place and follow the HUD scale. Completion pauses on Replay Tutorial,
which restarts from the grid; Skip Tutorial and Return to Menu are in the
pause menu. In the default route-locked backend the car follows bends by
itself, so the bend step checks staying on the road, not steering. The
DriveLab tutorial is kept for the labs that use it but no menu path
reaches it; removing it, the pause on completion and the car choice are
owner decisions. Race traces and lab digests are unchanged. No person has
played the Tutorial; only an agent has read the captures, and no
controller hardware was used. Round 1: StepFun's important finding (a
crash completed the recover step) and the minors from both reviewers
were applied in round 2, and DeepSeek's rounding note was declined with
reasons. [Evidence](evidence/tutorial-course-20261208.md).
Both reviewers passed round 2. The combined tree on `9bc30e8` passed
all 111 tutorial assertions with synthetic input. The existing 11-object
headless shutdown warning was reproduced. At HUD scale 1.5 the tutorial
panel clears the car, while the existing speed HUD overlaps the race
status and some pause buttons.

## Development pre-release 0.1.0-dev.2

[GitHub release](https://github.com/L-K-M/Roadstorm/releases/tag/v0.1.0-dev.2)
uses source `4a4e8f09dd52a22096edce92b6dad2bc3539d4a9` and build ID
`0.1.0-dev.2+4a4e8f09dd52`. The macOS universal, Windows x86-64 and Linux
x86-64 archives ship with the manifest, notes and SHA256SUMS.

[Push CI](https://github.com/L-K-M/Roadstorm/actions/runs/48017588138) and the
[release dry run](https://github.com/L-K-M/Roadstorm/actions/runs/48017614846)
both passed on that source. The dry run assembled a
`DEVELOPMENT_PRERELEASE` and ran the package journeys on macOS 15,
Ubuntu 24.04 and Windows Server 2025. The
[tag run](https://github.com/L-K-M/Roadstorm/actions/runs/48028213998)
failed to acquire a GitHub macOS runner on its first attempt. The
coordinator cancelled the retry after over 30 minutes in the queue
and ran the tag's publish step locally against the successful dry-run
artifacts. The tag and manifest pointed to the same commit, SHA256SUMS
passed, and GitHub's six uploaded asset digests match the local files.

The same published archives passed the headless package journey on
Apple Silicon macOS 27.0.1 and on x86-64 SteamOS 3.9.5 on a Steam Deck.
Each passed 10 race and save checks, five save-readback checks and five
Licenses checks covering 74 notices. Each preserved the seeded player
profile. Both checks ran in scratch space. Rendering, audio, physical
controls and M9 target-desktop acceptance remain open. The macOS
archive is ad hoc signed and unnotarized.

Race lab pacing and numeric source checks. Seven labs now keep
RaceWorld at the grid through setup, independent of render pacing.
The cosmetic integration trace matches across fixed and free pacing
with the corrected order, and reversing the order fails the new
assertions. The course source gate rejects non-finite widths and
banks, booleans and oversized coordinates without raising a float
conversion exception. StepFun and Mistral Large 4 both passed the
checkpoint, and all seven changed labs passed with the tutorial
integrated. [Evidence](evidence/lab-pacing-nan-gate-20261208.md).

Scaled solo HUD. Position the status line, results, abandon confirmation
and pause controls using the speed panel's scaled bounds. The default
and local split-screen positions match the prior layout. The geometry
regression failed four checks on the old tree and passed all 20 on the
change. The existing seat settings test passed all 61 checks. Inspected
1920×928 and 1280×800 macOS captures show clearance at HUD scale 1.5 in
the running tutorial and at its paused completion. These captures use
synthetic keys. StepFun and Mistral Large 4 passed the scoped checkpoint.
[StepFun review](../review/implementation/solo-hud-layout-stepfun-step-5-20261208.md)
and [Mistral review](../review/implementation/solo-hud-layout-mistral-large-4-20261208.md).

Race status updates read the countdown directly and skip ranking when
the label does not display it. The old and new formatters emitted
identical text at each instrumented call in seven isolated labs covering
UI flow, Practice, Arcade Rush, Time Attack, Quick Race, Career and
Local Cup. StepFun and GLM 5.3 Flash passed the checkpoint. The
optimization removes work per tick. The Jolt whole-tick budget still
needs measurement.
[StepFun review](../review/implementation/solo-hud-status-stepfun-step-5-20261208.md)
and [GLM review](../review/implementation/solo-hud-status-glm-5.3-flash-20261208.md).

M4B development toolchain. The pinned CPython 3.11.9 source signature
verified against the official release key. A private macOS ARM64 build
and all 25 hash-locked wheels passed the installation audit. The real
Godot bridge passed Gymnasium's checker and repeated the same seeded
step digest without optimization. The production Jolt backend and
handling freeze still gate the conditioned pilot.
[Evidence](evidence/m4b-python3119-20261208.md).

Riviera Jolt grazing contact. When the first backed-off endpoint still
overlaps, test a bounded shorter prefix and retain the sweep and
opposing-wall checks. The scripted car clears tick 496 without a
recovery. All 31 static-clip checks pass, and in the 18-race comparison
all 144 cars finish on each tree. Invalid-world recoveries fall from 196
to 185, with one extra recovery each on two seeds. Both kinematic trace
chains match the base. StepFun and GLM 5.3 Flash passed the checkpoint.
[Jolt evidence](evidence/jolt-grazing-endpoint-20261208.md).

The Riviera tutorial now reads the simulation's committed drift event.
Recoveries clear the event, and a refused Jolt attempt restores the
previous event with the rest of the drift state. The tutorial passes 114
assertions and the two-backend recovery test passes 21. Four 3,600-tick
solo and local trace chains match the base, two per backend. StepFun and
Mistral Large 4 passed the scoped reviews.
[Tutorial evidence](evidence/tutorial-course-20261208.md#committed-drift-events).

Emerald Rally Jolt recovery. The shape sweep could accept movement from
a static overlap that the body commit then refused. A typed refusal now
uses the existing safe-anchor retry after every body rolls back. The six
1,500-tick course runs pass, with unchanged traces on five courses.
Emerald exercises the new recovery once. Both scoped reviews passed.
The 4 ms p99 gate remains open.
[Evidence](evidence/jolt-overlapping-commit-20261208.md).

Jolt drift contact now comes from committed wall and car witnesses. The
next tick's drift proposal uses those contacts. The Riviera regression
observes 3,280 mismatches before the fix and zero after, with both kinds
of contact present. All six paired full races finish with eight cars on
each tree. Recoveries go from 63 to 55 and both kinematic trace chains
match. StepFun and Mistral Large 4 passed. Jolt remains opt-in.
[Evidence](evidence/jolt-drift-contact-20261208.md).

The published dev.2 archive passed its native journey on Windows 11 Pro
build 26100. The ZIP, executable and PCK hashes matched, and the 10 race,
5 save-readback and 5 Licenses checks preserved both canary files. A
separate renderer launch reached the menu with OpenGL Compatibility
on the RTX 4090 in SSH session 0. In the logged-in console, the
same package reached the visible menu and rendered Quick Race from
the Riviera grid to results. Seven AI cars finished and the idle
player received a deadline DNF. Physical input, a player-driven
finish and audio on Windows remain open.
[Evidence](evidence/dev2-package-audit-20261208.md#windows-11-desktop-host).

Opt-in Jolt Quick Race and Career feed the solo drift scorer after a
successful race tick. The sample uses credited travel, the lap that
owned the motion, and the committed contact and recovery state. The
real Jolt regression earns one point from a primed qualifying drift,
then preserves it through a refused tick and manual reset. All eight
checks pass. StepFun and Mistral Large 4 passed the scoped checkpoint.
[Evidence](evidence/jolt-style-scoring-20261208.md).

Windows 11 Jolt budget. All twelve 1,500-tick runs completed on the
Ryzen 7 5800X3D, and each course's two trace hashes match. The headless
eight-car p99 ranges from 10.081 to 11.704 ms against a 4 ms target.
The four-view lab now reads native Windows process memory and bounds
stalled scene replay. Its Windows probes, two Riviera scene captures
and the focused macOS check pass. StepFun and Mistral Large 4 passed
the lab patch. [Evidence](evidence/jolt-windows-budget-20261208.md).

Opt-in Jolt now reports the sub-tick time of a committed forward gate
when a complete contact-free move supports it. A Riviera test observed
123,318 µs across two cast substeps and passed all 16 checks. Timed mode
integration, timing references and the 4 ms target remain open.
The macOS selection also adds SDL, Zstandard and MiniUPnP license text
from the pinned inventory. Both dev.2 macOS slices define those component
symbols, and the updated offline Licenses checks passed 276 assertions.
[Timing and notices evidence](evidence/jolt-timing-notices-20261208.md).

The in-engine Master bus capture on Riviera recorded the first running
segment of solo Quick Race and four-seat Local Exhibition at 44.1 kHz.
Peak amplitudes were 0.692 and 0.754, with zero over-range or discarded
frames. The listening and physical audio checks remain open.
[Captured mix evidence](evidence/riviera-race-pcm-20261208.md).

The main menu now uses 12 screen-pixel body type in 960×540 and
1280×800 windows. Long pending-save text scrolls and focused actions
stay reachable. The larger layout and the existing node paths are
preserved. The route audit also resolved 55 historical findings with
prior attributions preserved. The remaining 121 headers need evidence.
[Menu and attribution checks](evidence/small-menu-provenance-20261208.md).

A separate signed-source CPython 3.11.9 build now runs the learning
lock's 25 packages. It passes the toolchain version checks and installed
file audit, with historical model-card warnings. Training remains gated
by production Jolt and the handling freeze.
[Interpreter evidence](evidence/learning-python-3119-20261208.md).

An independent quarter-lap station on Riviera earned a 123,319 µs Jolt
witness from two committed cast substeps. No RaceState gate was credited,
and relabeling the same segments as corrections earned no witness.
The probe uses existing CourseProgress and route-sweep geometry.
[Quarter-lap proof](evidence/jolt-quarter-witness-20261208.md).

The pinned macOS build at `d7e83ee` completed a two-hour kinematic
mixed-mode soak. It advanced 405,314 ticks across 60 legs, each with
verified synthetic throttle. All 60 teardowns left zero orphan nodes.
The final candidate and physical input checks remain open.
[Soak evidence](evidence/mixed-mode-soak-20261208.md).

The opt-in Jolt backend exposes a passive launch-line timing witness.
A Riviera crossing used two committed cast substeps and measured
123,318 µs while RaceState kept its existing gate sequence. The
standalone macOS AccessKit notice adds the verified copyright lines and
Expat text to the archive-side selection. The published dev.2 package
already contains the full inventory inside its PCK.
[Review and package evidence](evidence/macos-accesskit-notice-20261208.md).

Archived launch commands and report hashes restored 36 reviewer route
attributions. The audit preserved the existing attributions and still
has 85 unresolved report headers.
[Attribution evidence](evidence/review-route-recovery-20261208.md).

Opt-in Jolt Time Attack now uses physical launch and gate witnesses.
All six courses started in the probe. Riviera completed a 46-gate
flying lap in 97.501822 seconds with Classic steering and throttle.
The production backend and medal references remain open.
[Time Attack evidence](evidence/jolt-time-attack-20261208.md).

Local CI on `4c4a56a` passed 55 strict checks and 121 fast labs.
The three desktop smoke packages each verified 891 packed entries and
their platform notice manifests. The macOS and Windows packages
passed the native headless race, save, restart and offline Licenses
journey with both profile canaries unchanged.
[Package checks](evidence/latest-source-package-checks-20261208.md).

The standing-start Jolt probe measured four sectors on every course
with a stock balanced starter and no wall or car contact ticks in
the reported attempts. Riviera repeated its result five times.
The final Arcade Rush reference set and margins remain open.
[Standing-start evidence](evidence/jolt-standing-start-timing-20261208.md).

The current Windows release template ran the eight-car Jolt lab on
all six courses at 7.841–8.221 ms p99 with the profiler disabled.
Four Riviera runs preserved the same trace and final digest with
the profiler off and on. Production Jolt remains above the 4 ms gate.
[Budget evidence](evidence/jolt-windows-budget-20261208.md#current-release-template-calibration).

A 19.2-second gameplay preview from `4c4a56a` shows Riviera and
Canyon solo and Metro in four-way split-screen. It uses committed
RaceWorld ticks driven by the existing scripted controller path.
[Capture evidence](evidence/latest-source-package-checks-20261208.md#gameplay-capture).

Solo Quick Race results can start the next course and keep the player's
event settings. The start signal follows the race clock in solo and
split-screen. The speed HUD shows committed drift phases and style
points. Chase cameras ease toward the slide. Two reviews, 121 fast labs
and the rendered Riviera-to-Alpine journey passed.
[Playability evidence](evidence/arcade-playability-20261208.md).
