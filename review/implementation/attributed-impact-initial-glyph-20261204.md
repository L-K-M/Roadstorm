# Attributed impact earlier review

Reviewer: Command Code `stealth/glyph-cluster:free`

## Scope

Read-only review of `work/agents/release-resume-attributed-impact/attributed-impact.patch` (SHA256 recorded as `ab5f1ee1bbad64f76466524ffffe8c3fcb5835f486ae219c5224e980d75a692b` in `work/agents/release-resume-attributed-impact/SHA256SUMS`; I could not execute `sha256sum` because shell commands are permission-denied in this session). I inspected the patch, `REPORT.md`/`COORDINATOR_NOTES.md`, the candidate full code in `work/agents/release-resume-attributed-impact/source/` (especially `src/race/race_ordered_impact_adapter.gd`, `src/race/race_impact_feed.gd`), the base `src/race/race_impact_feed.gd` at `0c944e7`, and the existing/added labs (`tools/impact_feed_lab/validate_impact_feed_lab.gd`, `tools/attributed_impact_lab/*`). No files were edited, no agents spawned, no Git state mutated.

I did not run Godot/tests (no shell execution permission), so behavior below is from static inspection against the stated contracts.

## Findings

### 1. Medium — ordered refusals leak `_next_contact` (contact-id epoch mutation on fail-closed paths)
- `work/agents/release-resume-attributed-impact/source/src/race/race_impact_feed.gd:122-170` allocates a new ordered contact id by incrementing `_next_contact` during candidate construction (`_ordered_pair_candidates`), before final commit/preflight success.
- `work/agents/release-resume-attributed-impact/source/src/race/race_impact_feed.gd:171-224` preflights/publishes later; refusal exits (`_bind_ordered_refusal`) bind tick/fingerprint/refusals and leave ledger/active identities unchanged, but they do not restore `_next_contact`.
- Reproducible impact: a committed multi-pair tick that is refused after candidate allocation (e.g. per-tick capacity refusal, or an event-build/validation refusal after increment, or a sustained-identity ambiguity encountered after an earlier pair in the same candidate loop incremented) advances the contact-id sequence. A subsequent accepted ordered tick will mint different `ordered.contact.N` ids than it would have without the refused attempt. This contradicts the report’s “fail closed without mutating…” / “no epoch mutation” claim (`REPORT.md:43`, coordinator note in `COORDINATOR_NOTES.md:2`) and makes contact identity depend on refused-attempt history.
- Evidence gap: `conservative_refusals` covers atomic ledger refusal on capacity (`tools/attributed_impact_lab/validate_attributed_impact_lab.gd:1303-1311`) but does not assert `_next_contact` unchanged.

### 2. High — ordered->single-pair/wall transition leaves stale ordered-active state, causing false “missing tick” refusals
- Ordered commit stores ordered identity state (`_ordered_active`, `_ordered_active_tick`) and clears only single-pair active state: `source/src/race/race_impact_feed.gd:215-217`.
- The non-ordered commit path (`_commit_candidates`, used for single-pair and wall-only/mixed-with-single-pair commits) updates only `_active`/tick/fingerprint and never clears `_ordered_active`/`_ordered_active_tick`: `source/src/race/race_impact_feed.gd:382-428` (notably `422-427`).
- `_ordered_pair_candidates` treats any non-empty ordered-active state older than the immediately previous tick as ambiguous: `source/src/race/race_impact_feed.gd:126-129`.
- Reproducible impact: tick `T` multi-pair commits (ordered active set to `T`); tick `T+1` single-pair/wall commits through `_commit_candidates` (ordered active still `T`); tick `T+2` legitimate multi-pair arrives and is refused as `ordered contact identity is ambiguous after a missing tick` because `T < (T+2 - 1)`. The feed then remains stuck refusing ordered ticks until a clear tick/reset clears ordered state. This breaks the requested transition safety (ordered -> single-pair/wall -> ordered).
- The clear-tick path does clear ordered state (`source/src/race/race_impact_feed.gd:73-81`), so only non-clear single-pair/wall transitions are affected. No added test covers this transition.

### 3. Medium — same-tick refusal binding is missing on non-ordered refusal paths (outside ordered branch)
- The ordered branch binds refusals via `_bind_ordered_refusal` (`source/src/race/race_impact_feed.gd:102-120`, used on adapter/candidate/commit refusals).
- The non-ordered path returns `_refuse(...)` only (`_refuse` sets `_last_reason` but not `_last_tick/_last_fingerprint/_last_refusals`: `source/src/race/race_impact_feed.gd:647-651`). This includes single-pair trace/candidate refusals and the “response witnesses lack attributable impact candidates” fallback (`source/src/race/race_impact_feed.gd:96-100`, `303-381`), and also capacity/duplicate/ledger refusals in `_commit_candidates` (`382-428`).
- Reproducible impact: a committed tick `N` that is refused by the non-ordered path does not bind `N` as a refused same-tick fingerprint. A later same-tick submission with different content is not routed through the same-tick retry/conflict path (`accept` only checks same-tick when `result.tick_index == _last_tick`, `56-63`) and can be processed as a fresh tick; if the modified payload is now valid, it can publish. That is a same-tick refusal/retry binding hole outside the ordered branch (the coordinator note asked to check these paths). Existing rollback/conflict tests cover successful-publish same-tick mutation (`tools/impact_feed_lab/validate_impact_feed_lab.gd:225-248`), not refused-then-modified-retry.
- Related atomicity note: `_commit_candidates` also publishes incrementally and increments `_next_contact` before publish outcomes (`382-428`); on a late ledger refusal it would have partial side effects and no binding. The patch improves atomicity only for the ordered branch via probe preflight.

## What looks consistent (static)

- Adapter enforces the intended conservative boundary for multi-pair attribution: committed/detached-trace/digest checks, no wall/world-clamp/late-overlap/island/unresolved signals, canonical pair identity, single-contact-per-participant (`contact_count == 1`) before using committed imparted motion, continuous ordered samples, and pre/post velocity agreement with committed outcomes (`source/src/race/race_ordered_impact_adapter.gd:14-187`).
- Ordered commit preflights the complete batch in a probe ledger before mutating the real ledger (`source/src/race/race_impact_feed.gd:198-214`), which addresses ordered-branch atomic publication better than the legacy path.
- Same-tick ordered refusal binding is explicitly tested for the ordered branch (`tools/attributed_impact_lab/validate_attributed_impact_lab.gd:1318-1337`), and sustained identity / no-inferred-epoch cases are present (`1338-1411`).
- I saw no changes to authoritative physics files in the patch (`src/simulation/car_car_resolver.gd`, `src/race/race_motion_tick.gd` not in diff); that matches the report’s claim.

## Limitations

- No test/build execution (shell/tool execution permission denied). I cannot confirm the reported pass logs, determinism/timing evidence, or whether the new labs fail on the unpatched edge cases above.
- I did not independently compute patch/file hashes; I only observed the recorded SHA256 in `SHA256SUMS`.
- I did not review `ImpactEvent`/reducer internals beyond what the feed/tests reference, nor full `RaceMotionTick`/resolver implementation; findings focus on the patch’s feed/adapter contract and the requested refusal/identity/transition risks.
- No release-readiness claim. This review is limited to the inspected patch/source/tests and static reasoning.
