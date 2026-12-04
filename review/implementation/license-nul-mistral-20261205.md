All evidence gathered. Here is the full review report.

---

# Independent review: Roadstorm license decoder NUL fix

**Patch:** `work/agents/resume-license-nul/evidence/license-nul.patch`, SHA-256 `4e4cde53ca74551d438a134ed522f37ee8c9cc65163c2381d22f668389568b1e` — **matches the stated hash exactly** (verified with `sha256sum`).
**Base:** `a7b555f` (`a7b555f665a3f43563ef3509a23ef6da9bd47d11`, current HEAD of the main checkout).
**Candidate tree:** `work/agents/resume-license-nul/after/`. **Review mode:** strictly read-only. No writes, no deletes, no test/import execution, no network, no git mutations (only `git apply --check`, `git hash-object`, `git ls-tree` — all non-mutating), never touched `/tmp` or `/var/folders`.

## 1. Artifact integrity

- `git apply --check` of the patch against the checkout at `a7b555f` passes; the checkout's two files hash to the patch pre-images (`a6462d55…` licenses_screen.gd, `77fbafb5…` licenses_checks.gd).
- `git hash-object` on the `after/` files yields exactly the patch post-images: `d24f10808beef529…` (licenses_screen.gd), `8d32f2701bb3d083…` (licenses_checks.gd). The patch fully describes the source change.
- `before/` copies of both files are byte-identical to the `a7b555f` blobs.
- Full-tree comparison of `after/` vs `a7b555f` (excluding `.godot/`, `*.uid`, `*.import` regeneration artifacts): exactly three files differ — the two patched files plus `tools/licenses_lab/unicode_guard_check.gd`, which is **not in base and not in the patch** (an ad-hoc guard script the working agent added as evidence tooling; see finding F4).

## 2. Root cause (confirmed)

The pre-fix code at `src/presentation/licenses_screen.gd:72` used `text.contains("\u0000")`. In GDScript source, a `\u0000` escape cannot produce U+0000: the parser emits "Unexpected NUL character" and substitutes U+FFFD. Evidence: `before-import.log` contains exactly two such notices, and the `before/` tree contains exactly two real `\u0000` escapes in `.gd` files (`licenses_screen.gd:72` and `licenses_checks.gd:134`; the third `u0000` hit in `road_source_checks.gd:1092` is an escaped-backslash literal and produces no notice). So `text.contains("\u0000")` compiled to `text.contains(U+FFFD)` — rejecting valid U+FFFD while the real-NUL rejection was only accidental (NUL is valid UTF-8, so it survived `_valid_utf8` and was caught by the round-trip size check after the engine rewrote NUL to U+FFFD). The repo's own docs corroborate the engine behavior (`tools/car_recipe_bake/README.md`: "a JSON `\u0000` becomes U+FFFD in the engine round trip"). `before-typed.log` matches this mechanism exactly: real NUL `[0x61,0x00,0x62]` rejected (`nul_rejected:true`), valid U+FFFD `[0x61,0xef,0xbf,0xbd,0x62]` rejected (`valid_replacement_accepted:false`, `pass:false`).

## 3. Fix review

**Byte-validation ordering** (`after/src/presentation/licenses_screen.gd:66-74`): `oversized` (size > limit) → `bytes.has(0) or not _valid_utf8(bytes)` → `corrupt` → decode → round-trip size check → ok. Moving NUL detection to the byte level before decoding is the only reliable place: NUL is valid UTF-8, so `_valid_utf8` can never catch it, and a GDScript string literal cannot express U+0000. Order between `has(0)` and `_valid_utf8` is immaterial (both yield `corrupt`). The `"corrupt"` explanation text ("is not valid UTF-8 text or contains NUL") remains accurate.

**UTF-8 correctness:** `_valid_utf8` (unchanged by the patch) is a correct strict validator by manual audit: rejects stray continuation leads (0x80-0xBF), 0xC0/0xC1, overlong 3/4-byte forms (code < 0x800 / < 0x10000), surrogates U+D800-DFFF, codepoints > U+10FFFF (0xF4 0x90+), 0xF5-0xFF, and EOF-truncated sequences (`index + count >= bytes.size()` boundary is exact for count 1/2/3). U+FFFD (0xEF 0xBF 0xBD → 0xFFFD) is correctly accepted. `PackedByteArray.has(int)` exists in Godot 4.7. The post-decode round-trip check is now redundant defense-in-depth (strict pre-validation plus no-NUL guarantees exact round-trip) — harmless, kept.

**Truncation/NUL behavior:** `_read_committed` still reads `get_buffer(limit + 1)` so oversized files are detected as `oversized`, not silently truncated; exact-limit files are accepted; NUL at any byte offset → `corrupt`; truncated multibyte at EOF → `corrupt`; empty file → ok. No committed file under `licenses/` or `LICENSE` currently contains NUL or U+FFFD bytes (scanned), so the bug was latent for current data but would reject any future notice legitimately containing U+FFFD.

**Regression quality** (`after/tools/licenses_lab/licenses_checks.gd:131-136`): the old line `"a\u0000b".to_utf8_buffer()` was semantically wrong — due to the parser substitution it actually produced U+FFFD bytes, so "rejects NUL" really asserted "rejects U+FFFD" and would have passed even if real NUL were accepted. The fix replaces it with byte-explicit `PackedByteArray([0x61, 0x00, 0x62])` → `corrupt` and adds the positive case `PackedByteArray([0x61, 0xef, 0xbf, 0xbd, 0x62])` → `ok`, alongside the retained invalid-UTF-8, oversized-boundary, and exact-limit checks. This is a genuine regression test for both directions of the bug.

## 4. Exact findings

- **F1 (info, positive):** Patch hash verified; applies cleanly to `a7b555f`; post-image blob hashes match `after/` exactly; `before/` == base. Diff is minimal (2 files, 4 lines changed) and style-consistent.
- **F2 (info, positive):** Root cause correctly identified and fixed at the right layer (byte level, pre-decode); `_valid_utf8` audited correct; error messages still accurate.
- **F3 (minor):** The post-decode round-trip size check is now unreachable given strict pre-validation; kept as defense-in-depth. Not a defect.
- **F4 (minor, disclosure):** `tools/licenses_lab/unicode_guard_check.gd` exists in the candidate tree but is in neither base nor the patch, so `before-typed.log`/`after-test.log` are not reproducible from the patch alone. The patch's own coverage in `licenses_checks.gd` (run by `run_validation.sh`'s headless stage) is sufficient; the guard is extra evidence only.
- **F5 (info):** `after/` contains regenerated `.godot/`, `*.uid`, `*.import` artifacts differing from base — engine/editor run artifacts, not source changes, and not in the patch.
- **F6 (info):** `before-import.log`'s two NUL notices are warnings, not matching the runner's `ERROR_RE` gate, so the import gate passed even before the fix; `after-import.log` has zero NUL notices and zero `ERROR_RE` lines (before-import.log also has zero `ERROR_RE` lines). Claim "two → zero" verified by grep counts (2 vs 0).
- **F7 (info):** `before-test.log` shows a parse error of the guard script (untyped var at line 8) from an earlier intermediate state; the guard file in both `before/` and `after/` is typed and identical — explains the log, not a patch issue.
- **F8 (optional gap, not a defect):** No explicit test for an EOF-truncated multibyte sequence (e.g. `[0x61, 0xef, 0xbf]` → `corrupt`); the boundary logic covers it (manually verified) and `[0xff, 0xfe]` covers invalid leads.
- **No important findings.** No correctness, security, or behavioral defects found in the patch.

## 5. Evidence log audit (static only)

- `before-typed.log`: `LICENSE_UNICODE_GUARD {"nul_rejected":true,"pass":false,"valid_replacement_accepted":false}` + 3 NUL parse notices — consistent with the root cause (the 3rd notice is unattributed; only 2 source escapes exist, likely a stale cached script in that run's `.godot`; does not affect the conclusion).
- `after-test.log`: `{"nul_rejected":true,"pass":true,"valid_replacement_accepted":true}`, no parse notices — both behaviors correct.
- `licenses-lab.log`: `LICENSES_HEADLESS_SUMMARY {"checks":267,"checks_failed":0,"failures":[],"indexed_records":69.0,"pass":true}` — 267 checks, 0 failures; 69 matches the index `record_count` asserted in the checks. Note the log contains only the headless summary, not the render pass/failure case lines.
- `before-import.log` vs `after-import.log`: 2 vs 0 "Unexpected NUL character" lines, as claimed.

## 6. Verdict

**APPROVE — the fix is correct and the regression coverage is sound.** The change moves NUL rejection to the raw-byte layer (`bytes.has(0)`) where it is actually enforceable, removes the string-level `"\u0000"` check that the GDScript parser silently rewrote into a U+FFFD test, and replaces a misleading test with byte-explicit negative and positive cases. Byte-validation ordering, UTF-8 strictness, truncation and oversized handling are all correct on manual audit. No important findings; only minor disclosures (F3, F4, F8).

## 7. Model

Reviewer: Mistral Vibe CLI agent (this session; no explicit model id is exposed in my in-context configuration, so I report it as Mistral Vibe rather than a specific model name).

## 8. Tests I did NOT run

Per the read-only constraint I executed no engine or suite at all. Specifically not run: the Godot binary itself, `tools/licenses_lab/run_validation.sh` (headless checks, render pass case, deliberate-failure case), `unicode_guard_check.gd`, any headless `--import`, `scripts/build.sh` / `tools/ci/ci.sh` (doctor/import/validate/test/export-prep), `tools/export_smoke/run_export_smoke.sh`, the `fixtures/`, `schemas/`, `tools/python_pin/` contract suites, and any CI/PR pipeline. All conclusions about runtime behavior are from static audit of the code plus the provided logs; the log contents themselves (267-check pass, guard JSON, import notices) were inspected as files but not reproduced.
