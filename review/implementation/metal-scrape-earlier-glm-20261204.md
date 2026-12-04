# Independent final review: metal scrape synth loop-endpoint candidate

- Reviewed by: opencode CLI, model `zai-coding-plan/glm-5.3-flash` (GLM-5.3-Flash). Single main-thread review; no subagents.
- Date: 2026-12-04.
- Candidate: `work/agents/resume-scrape-loop-fix/out/metal_scrape_patch.patch`
- Candidate SHA256 (verified): `c06e147f44aca2d199f4f59692ac7a5d42b40f8bccffbec4036c4b98c9478aae`
- Base: `42b6832` = `42b683207c753a6005e81e5653cf19ed2d7f71c3` (resolved read-only via `git rev-parse`; shared HEAD has since moved, irrelevant to this review).
- Working scope: only `work/agents/resume-scrape-final-review-glm/**` (private prepared copy in `source/`, scratch copy in `private/scratch`, all logs in `out/`). No patch/git-apply executed anywhere, no shared-checkout writes, no `/tmp` use, no HOME or CODEX_HOME override, no Git mutation.
- Engine: pinned `4.7.2.stable.official.ed1daf0bf` at `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`, binary SHA256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf` matches `tools/toolchain/pin/checksums.txt` `editor_sha256`.
- Inputs read: both prior reviews (`work/agents/resume-scrape-review-{glm,seaglass}/REVIEW.md`) and the candidate REPORT (`work/agents/resume-scrape-loop-fix/out/REPORT.md`), plus the implementer's evidence logs under `work/agents/resume-scrape-loop-fix/private/out/`.

## Verdict

**NOT ACCEPTABLE AS SHIPPED; one surgical fix required, then acceptable.** The synth module itself is correct on every reviewed focus area and I verified its behavior independently (86/86 probe checks pass), including the LOOP-mode zero-fade endpoints that the shipped regression test fails to exercise. But the patch's headline deliverable, the `zero_fade_endpoints` validator case, aborts mid-run on a script error, silently reports `pass=true` with EXIT 0, and never executes its LOOP-mode or determinism assertions. The REPORT.md describes coverage that did not actually run and does not disclose the script error that its own quoted `checks_total=95` proves. The fix is one line (`validate_metal_scrape.gd:379`: `int(seg.metadata["fade_s"])` -> `seg.fade_s`), plus a re-run and a REPORT correction. Everything else in the patch verified clean.

## Identity and scope verification

- Candidate patch SHA256 matches the assignment and the REPORT.
- The prepared private copy at `source/` is **exactly base `42b6832` plus the three patch files and nothing else**:
  - I reconstructed the expected content of all three files directly from the patch text (all hunks are `--- /dev/null` additions; no `patch` or `git apply` was run) and byte-compared: `MATCH` for all three.
    - `src/audio/metal_scrape_synth.gd` 441 lines, sha256 `354b17fb6a134a641e393dadceee444ce14279e9fcc495106bd426934a16b90f`
    - `tools/audio_lab/metal_scrape_driver.gd` 137 lines, sha256 `f37efa7a2c09e1d52fc854620f3bb46a84e19af82343b783f750647c32ec6462`
    - `tools/audio_lab/validate_metal_scrape.gd` 412 lines, sha256 `6fdcb824267fce5bbdb85fb0709e9231ebd71af62d28504d523c66b270b4c732`
  - `diff -rq` of a `git archive 42b6832` extraction against `source/` shows exactly three "Only in source" entries (those files); no other difference, no stray files, no `.godot/`.
- `tools/audio_lab/render_metal_scrape_preview.gd` is absent from both the patch and the copy: the unsafe/non-compiling preview tool from the original candidate was **withdrawn**, consistent with the REPORT. This resolves the prior reviews' preview findings (parse errors, write-safety gaps) by removal rather than repair.
- Frozen predecessor patches unchanged (read-only hashes match REPORT records): `c9091669...50eb` (resume-scrape-synth), `0241dcf5...cb6b7` (resume-scrape-preview-fix).
- Shared checkout untouched: `git status --porcelain` shows the same 12 pre-existing untracked entries throughout and `git diff` is empty. The delivered `source/` copy was re-diffed after all testing and remains pristine (all engine runs used `private/scratch` and ci.sh's own scratch under `out/ci-out`).

## Focus-area findings

### Finding A (important, the only blocking defect): the `zero_fade_endpoints` regression case aborts mid-run, LOOP-mode assertions never execute, and the harness reports green

`tools/audio_lab/validate_metal_scrape.gd:379` reads `int(seg.metadata["fade_s"])`. The segment `metadata` dictionary has no top-level `fade_s` key (its keys are `slide_speed_m_s`, `speed_normalized`, `input_intensity`, `enabled`, `effective_intensity`, `tuning`; the effective fade lives in the **field** `seg.fade_s`, set at `metal_scrape_synth.gd:392`). The engine aborts the case function on the invalid Dictionary access:

```
SCRIPT ERROR: Invalid access to property or key 'fade_s' on a base object of type 'Dictionary'.
          at: _case_zero_fade_endpoints (res://tools/audio_lab/validate_metal_scrape.gd:379)
```

Reproduced independently three times on the pinned engine (full `--case=all` runs A and B, plus isolated `--case=zero_fade_endpoints`; all EXIT 0). Consequences, all measured:

- The case runs **7 of its intended 17 checks** (JSON `"checks":7`, `measured:{}`). It completes only the ONE_SHOT-mode prefix (render, first/last endpoint, interior, peak, finite, DC) and aborts at line 379 during the first loop iteration. The LOOP-mode endpoint assertions (lines 372-379, second iteration) and the zero-fade determinism check (line 384) **never execute**.
- Intended total is 105 checks (74 original + 14 `output_gain_behavior` + 17 `zero_fade_endpoints`); observed total is 95. The REPORT's quoted `checks_total=95` is itself the fingerprint of this abort.
- Because `driver.failures` is empty when the function aborts, the case reports `pass=true`, `checks_failed=0`, and the process exits 0. The script error appears only on stderr and is absent from the result JSON and exit code. An exit-code-only consumer sees green.
- REPORT.md line 22 claims the case asserts endpoints "for ONE_SHOT and LOOP". That is not what executed, and the REPORT does not disclose the script error. The implementer's own log (`resume-scrape-loop-fix/private/out/metal_scrape_validation.log`) contains the identical SCRIPT ERROR, so the defect was present in the reported run.

Impact: the patch's stated purpose is a regression test for endpoint pinning in both loop modes; as shipped, the test does not guard the LOOP half of that contract. A future regression in LOOP-mode endpoint pinning would pass `ci.sh` and this validator. This is also a concrete instance of an explicit-failure-handling gap: a mid-case script error degrades silently to a pass.

### Verified-good areas (independently tested on the pinned engine)

1. **Output gain behavior (prior dead-knob defect resolved).** `st.output_gain` is applied per sample (`metal_scrape_synth.gd:263`) before DC removal/limiter. Validator case `output_gain_behavior` (14 checks, passes): zero gain renders exactly silent (peak 0, RMS 0), gain 0.1 is non-silent, below base, and roughly proportional (measured `gain_ratio_low=0.1000015`), gain 4 with components at 1.0 stays bounded and deterministic. My probe additionally confirms gain 1.0 vs 4.0 produces **different** PCM (knob is live), 4.0 peak is bounded by the downward limiter (validator `peak_dc_endpoint_limits`: `pre_limit_peak=5.7445`, `gain_applied=0.15493`, `post_peak=0.89000005`), `gain_applied` never exceeds 1, and non-default-gain renders replay byte-identically.
2. **Endpoint silence, zero and positive fades, both modes.** The synth fix itself is correct: `_apply_fade` (`metal_scrape_synth.gd:397-411`) runs the raised-cosine fade when `fade_frames>0` and then unconditionally pins `samples[0]` and `samples[size-1]` to exactly 0.0, before the post-finite/peak re-measurement and PCM encode, so the pins survive to the PCM. My probe verified, via both raw PCM words (`pcm[0..1]`, `pcm[2n-2..2n-1]` all exactly 0) and `float_at`, exact-zero endpoints for `fade_s=0` **and** `fade_s=0.015` in **both** `LoopMode.ONE_SHOT` and `LoopMode.LOOP` (the LOOP half is precisely what the shipped validator fails to exercise, per Finding A), for odd frame counts (2205 at 0.05 s/44100 Hz), for duration clamped from 1e308, and for `fade_s=1e308` (capped at `size/2`, deterministic). Interior is not flattened; with the default 15 ms fade the first few PCM samples quantize to zero inside the ramp (benign; ramp verified present and attenuated at frames 50-150). The prior defect is real and fixed: the implementer's failure-before control log on frozen `0241dcf5` shows both modes with nonzero endpoints (`first=0.05926694540239 last=0.01290932950835`, `BAD=2`), corroborating both prior reviews' independent observations of the same defect. I could not re-run the frozen predecessor myself (patch application is out of scope for this review), so the before-value rests on that log plus the two prior independent observations.
3. **RNG seed normalization/documentation.** RNG seed is normalized via `seed_value & 0xFFFFFFFF` (`metal_scrape_synth.gd:231,436-437`); `segment.seed` stores the requested value, and the comment at lines 380-384 documents the 32-bit aliasing accurately. Verified behaviorally: seeds `0`, `2^32`, and `2*2^32` produce byte-identical PCM; `-1` and `2^32-1` produce byte-identical PCM; `segment.seed` retains `0`, `4294967296`, `-1` respectively as documented metadata. Gap: the shipped validator has no regression test for this documented aliasing (`seed_independence` tests only 1 vs 2 and replay); my probe covers it. Minor.
4. **Parameter validation and bounds.** All my edge probes rejected as documented: `fade_s` of `-0.1`, `NaN`, `INF`; `output_gain` of `4.0001`, `NaN`; sample rates `7999`/`48001`; `min_speed >= max_speed`; ring Hz `25000`. Duration clamps verified (`0.001` -> 0.05 s, `99` -> 2 s, `1e308` -> clamped with `duration_clamped=true`, frame cap 192000). Huge-but-finite values are safe and deterministic (`fade_s=1e308`, duration `1e308`). Note: `fade_s` still has no explicit upper validation bound; it is effectively capped at `size/2` frames by `mini(...)` and the effective value is reported via `seg.fade_s`, so behavior is safe and observable, but the contract would be clearer with a bound or a documented cap (carried over from the seaglass review; unchanged).
5. **No unsafe preview.** The preview writer is absent from the patch and the tree. Static scan of all three shipped files finds no `FileAccess`, `DirAccess`, `ResourceSaver`/`ResourceLoader`, `AudioStream*`, `get_tree`/`add_child`, `randomize`/global `randf`/`randi`/`seed()`, `store_*`, `make_dir`, or `Time.*` (the only hits are comments and the local `rng.seed` property). The validator reads only argv/env and `Engine.get_version_info()`. Nothing in the patch writes the filesystem or touches the scene/simulation. The prior compile failure also cannot recur: canonical `tools/ci/ci.sh ... all` now **passes** (EXIT 0) on the patched tree, where the seaglass review measured `CI_ALL_EXIT=1` on the original candidate.
6. **Explicit failure handling (harness).** Intentional-failure proof exits 1 with `checks_failed=1`; unknown case exits 2; failures propagate to exit 1 through the JSON counters. Good, except for the Finding A silent-partial-pass path, and the minor `_finish` redundancy at `validate_metal_scrape.gd:406` (`report.get("checks_failed", report.get("checks_failed", 0))` - functional but sloppy).
7. **Numeric regression quality.** Deterministic across processes: validator runs A and B produced byte-identical `METAL_SCRAPE_LAB_RESULT` lines. All 8 original cases pass with their historical per-case counts (5/18/8/7/10/13/6/7), `output_gain_behavior` passes with 14. Test gaps that remain (all covered by my probe, all passing): no `fade_s` validation tests, no seed+2^32 test, no huge-finite-duration test, LOOP-mode zero-fade (Finding A). The driver still ships `expected_intensity`, a deliberate oracle duplicating the intensity formula (mildly contradicts its "does not re-implement synthesis" docstring; unchanged, minor). `ScrapeSegment.float_at` remains unbounded (invalid index raises an engine error) and `peak_amplitude` remains the post-fade float peak rather than `max(float, encoded)`; both carried over unchanged, cosmetic in this slice.
8. **Determinism/purity.** Global RNG purity verified (re-seeded `randf()` sequence unaffected by a render); `ScrapeParams` and `ScrapeTuning` objects verified unmutated by `render_scrape`; LOOP vs ONE_SHOT with identical inputs produce identical PCM (loop mode is metadata-only), with `loop_mode` correctly recorded on the segment.

## Commands and actual results

Environment for every engine call: `timeout` bounded; `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME` set to review-private directories; `HOME` inherited; no `/tmp`; runner script `run.sh` in this review dir; all logs under `out/`.

| Step | Command (abridged) | Result |
| --- | --- | --- |
| Patch hash | `shasum -a 256 .../metal_scrape_patch.patch` | `c06e147f...78aae`, matches |
| Copy identity | patch-text reconstruction + `diff -rq` vs `git archive 42b6832` | 3 files MATCH; tree = base + exactly 3 files |
| Engine pin | `shasum -a 256 $GODOT; $GODOT --version` | `c7cccbf8...18ccf`; `4.7.2.stable.official.ed1daf0bf` |
| Import | `godot --headless --path private/scratch --import` | EXIT 0, no script errors |
| Validator all (A) | `... validate_metal_scrape.gd -- --case=all` | EXIT 0; `checks_total=95 checks_failed=0`; **SCRIPT ERROR at validate_metal_scrape.gd:379**; `zero_fade_endpoints checks=7 measured={}` |
| Validator all (B) | same | EXIT 0; result line byte-identical to A |
| Isolated zero-fade case | `-- --case=zero_fade_endpoints` | EXIT 0; 7 checks; SCRIPT ERROR backtrace captured |
| Intentional failure | `-- --case=intentional_failure` | EXIT 1; `checks_failed=1` |
| Unknown case | `-- --case=nonsense_case` | EXIT 2 |
| Independent probe | `--script <review>/private/probes/scrape_final_probe.gd` | EXIT 0; `PROBE_CHECKS_TOTAL 86 PROBE_CHECKS_FAILED 0` |
| Canonical CI | `ci.sh --project <scratch> --godot $GODOT --out out/ci-out all` | EXIT 0 (`all: PASS`); 1 accepted warning (nested `tools/tick_probe` project notice) |
| Static API scan | grep over the 3 files | no forbidden APIs |
| Shared checkout | `git status --porcelain`, `git diff` | unchanged (12 pre-existing untracked entries; empty diff) |

Probe coverage (86 checks, all passing): zero-fade endpoints exact (PCM words + `float_at`) in both modes; positive-fade endpoints exact in both modes with effective-fade verification; odd frame count 2205; seed aliasing `0/2^32/2*2^32` and `-1/2^32-1` byte-identical with requested-value `segment.seed`; output-gain live/silent-at-0/proportional(0.1)/bounded-and-deterministic(4.0); global RNG purity; tuning bounds (`fade_s`, `output_gain`, sample rate, min/max speed, ring Hz); `fade_s=1e308` and duration `1e308` bounded and deterministic; params/tuning immutability; loop-mode metadata-only.

## Required fixes before acceptance

1. `validate_metal_scrape.gd:379`: replace `int(seg.metadata["fade_s"])` with `seg.fade_s` (effective fade field). Re-run `--case=all` (expect `checks_total=105`, `zero_fade_endpoints checks=17`, populated `measured`, no SCRIPT ERROR) and amend REPORT.md to describe what actually ran. Optionally harden the harness so a mid-case script error cannot yield a green result (e.g. per-case expected-check minimums or an error counter in the result JSON); not strictly required for this slice.

## Minor / carried-over notes (non-blocking)

- No regression tests in the patch for: `fade_s` tuning validation, seed+2^32 aliasing, huge-finite duration (all verified good by my probe).
- `ScrapeSegment.float_at` unbounded; `peak_amplitude` semantics; `fade_s` upper-bound cap undocumented; `_finish` nested `get` redundancy; driver `expected_intensity` oracle duplication.
- No `.uid` files in the patch; the repo's committed convention is mixed (`music_loop.gd.uid` exists, `vehicle_feedback_synth.gd` has none). Match whichever applies at integration time.

## Not established by this review

- **No audible-quality or listening claims.** Pure-kernel numeric evidence only; PCM never reached an audio device. Loop "seamlessness" beyond exact zero endpoints (amplitude dip at the wrap remains by design) is a listening-gate item per `docs/BENCHMARKS.md`.
- **No live integration:** no AudioStreamPlayer, director wiring, voice budget, race/debris/director/T17 behavior was exercised or claimed.
- **Provenance:** original in-repo procedural code, no external samples; LongCat creative-source clearance (OI-02) remains open per the REPORT and is not resolved here. Coefficients remain provisional.
- The failure-before control on frozen `0241dcf5` was not re-executed by me (patch application out of scope); it is corroborated by the implementer's log and two prior independent reviews, not reproduced here.
- On macOS the engine may touch user-level Library paths regardless of XDG overrides; HOME was inherited per instructions, so zero-writes-outside-assignment cannot be asserted at OS level. No project-tree or shared-checkout writes occurred (verified).

## Bottom line

Every focus area of the assignment was independently exercised on the pinned engine against a verified-identity private copy. The synth's behavior is correct: output gain live and bounded, exact-zero endpoints for zero and positive fades in both modes, documented seed normalization matching actual behavior, strict input validation, no preview code shipped, deterministic numerics with honest failure exits. The single blocking defect is the aborted `zero_fade_endpoints` regression case (Finding A) and the REPORT's inaccurate description of its coverage; fix the one line, re-run, and amend the REPORT. Not release-ready, no gameplay or audio-quality claims made or implied.
