# Jolt contact probe review

Reviewer route: `opencode/hy4-flash-free`.

Review scope: `work/agents/resume-jolt-bridge-contact/source/` (paths below are relative to it) and `source/work/jolt_bridge_contact_probe/validation.log`. Read-only, no commands run, so file hashes were checked only for internal consistency, not recomputed.

**Issues**

1. **Omission finding does not follow from evidence (major).** `validate_contact_probe.gd:113-117` flags a tick-144 event as omitted because it is absent from `last_impact_report` at the tick-155 boundary. But that field is per tick by contract: `race_jolt_backend.gd:462-463` reassigns it from `impact_feed.accept(last_result, false)` each step, and `race_impact_feed.gd:49-105,451-462` returns a fresh report (sustained contact gives empty `published`, `coalesced=1`). Production consumes it every fixed tick in `race_world.gd:1280,1518-1548` and explicitly rejects events with `tick_index != tick` (`race_world.gd:1537`). `validation.log:698` shows `last_impact_report_coalesced=1`, i.e. a coalesced retry, not a dropped event. The assertion tests per-tick sampling, not a feed defect.

2. **Negative control does not discriminate the claimed defect (major).** `validate_contact_probe.gd:196-203` plus `run_validation.sh:82-86` only confirm that with the wall off, no wall event exists. The two assertions would pass/fail with wall presence regardless of whether `last_impact_report` is behaving correctly, so the control validates attribution, not the omission conclusion.

3. **Source hashes are not load-bearing in the reviewed run (major).** `validate_contact_probe.gd:41-44` merely records `FileAccess.get_sha256` into metrics; no nonempty/expected-value assertion, and `run_validation.sh:51-53,78-88` never checks the manifest. An altered source would still exit PASS. `validation.log:698,703` report `checks=30/27`, whereas `evidence/runner.log:2-3`, `evidence/final.log:698,703` and `evidence/contact-runner.DaKJlw/project/tools/jolt_bridge_contact_probe/validate_contact_probe.gd:44` show a later 12-hash-assertion revision (`checks=42/39`). `COORDINATOR_NOTES.md:1` requested exactly this binding; the reviewed artifact does not have it. `README.md:50-58` also overstates identity: course data, other dependencies and the runner are not hashed (the v2 README at `evidence/contact-runner.DaKJlw/.../README.md:56-59` says so). The README hash values do appear in the log JSON; validity of the archive files is unverified here.

4. **Review log lacks gate evidence (minor).** `run_validation.sh:94-98` writes only concatenated engine output to `LOG_FILE`; PASS/FAIL and gate results go to stdout. `validation.log:703` ends at the no-wall summary with no final runner line. The exit-0 and PASS claims live only in `final-run.log:1-4` / `evidence/runner.log:4`.

5. **Signal cleanup can leave children running (minor).** `run_validation.sh:35-43` tests `pgid == active_pid`, but without job control the background subshell shares the shell's group, so only the subshell is TERMed; `timeout`/`lockf`/Godot can survive while `trap cleanup EXIT` (`:46`) deletes their stage.

6. **Mislabeled geometry and non-identical controls (minor).** `validate_contact_probe.gd:123-130` measures the body origin, not the hull front, though `README.md:45-47` calls it front-plane crossing (origin crossing is conservative, so the control still holds; `COORDINATOR_NOTES.md:4` asked for a front measurement). Initial conditions also differ: `validation.log:698` has `start_front_plane_m=-2.15` vs `-2.25` at `:703`. The `severity_m_s <= 5.0` filter at `validate_contact_probe.gd:167` also remains despite `COORDINATOR_NOTES.md:3`.

**What holds:** wall attribution is specific enough for this run (committed valid event, face point, normal, and ray to the wall's actual collider ID, `validate_contact_probe.gd:164-185`; `RACER_LAYER=2` keeps the ray from hitting the hull). Scratch paths are inside the archive snapshot with private TMPDIR/XDG and a cleanup trap (`run_validation.sh:5-8,29-30,50-59`); the pin check (`run_validation.sh:55,65-67`) matches `validation.log:1`, though it is a version-string check, not a publisher digest.

**Conclusion:** The lab supports only the narrow observation that a tick-144 wall event is not in the per-tick report sampled at the 12-tick bridge return boundary. It does not support the headline claim that `last_impact_report` omits a committed event from consumers or that a production defect was demonstrated.
