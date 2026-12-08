# REVIEW.md — Independent scoped Roadstorm checkpoint review

- Review ID: roadstorm-checkpoint-menu-r2-route-register-1
- Reviewer model: Mistral Vibe, zai-glm-5-3-flash
- Date: 2026-12-08
- Reviewed snapshot: checkout at review.BUwk35MQ/source, stated as commit ff923ca plus two applied patches (candidate-r2.diff on the menu files, route-register.diff on provenance files). The directory is not a git repository, so this could not be confirmed with git; it was confirmed by hash comparison and direct inspection of the applied files.
- Files actually inspected: review-inputs/ (candidate-r1.diff, candidate-r2.diff, coordinator-verdict.json, route-register.diff, r2-direct-results.txt, r2-final.log, r2-long-focus.log, long-before.log, PNG hashes only); src/boot/main_menu.gd; scenes/main_menu.tscn; provenance/routes.json (extracted route entries); provenance/tools/check_route_register.py; provenance/tools/test_check_route_register.py; 11 sampled files under review/implementation/.
- Verification limitations: I did not run Godot, did not execute the renderer, the provenance checker, or any tests, and did not view PNG contents (hashes only). All execution evidence below is coordinator-provided material present in review-inputs/ and is reported as such. Short artifacts in review-inputs/ were read before any corpus file.

## Hash verification

- `shasum -a 256 review-inputs/candidate-r2.diff` = 16c5a9b52df64aa1af0ed656352540074b7f13605fd1ee65e26f7002c311a281 — matches the expected menu r2 hash.
- `shasum -a 256 review-inputs/route-register.diff` = 1d8fdc9c3017b4cb3987bac76d41293c12775b297df7b4777b5b726ad7440d8b — matches the expected route-register hash.
- The expected hashes correspond to the patch files in review-inputs/, not to the applied source files. Applied-file hashes recorded: src/boot/main_menu.gd = b03834b0…, scenes/main_menu.tscn = a0ef5926…, provenance/routes.json = 919a0858…, provenance/tools/test_check_route_register.py = 1f938bd2…. No expected values were supplied for these; their consistency with the patches was verified by inspection: the applied src/boot/main_menu.gd:179-240 and scenes/main_menu.tscn (Center node, Panel size flags) contain exactly the candidate-r2.diff hunks; the applied provenance/routes.json and test file contain exactly the route-register.diff hunks.

## Scope 1: Menu r2 (main menu responsive layout)

### Delta r1 → r2

The r1 → r2 delta is exactly three things, all in src/boot/main_menu.gd plus the scene:

1. `$Center` changes from CenterContainer to ScrollContainer (scenes/main_menu.tscn:31-35), with `follow_focus = true`, `horizontal_scroll_mode = 0`, and Panel pinned with `size_flags_horizontal/vertical = 4` (scenes/main_menu.tscn:37-39). Original child paths (`Center/Panel/...`) are unchanged, so `@onready var` unique-name lookups and `_garage_panel` relationships are untouched.
2. New `_center_visible_menu()` (src/boot/main_menu.gd:226-240): sizes and centers the ScrollContainer from the panel's combined minimum size, adds the vertical scrollbar width when overflowing, and calls `ensure_control_visible(focus)` when the focused control belongs to the panel and the content overflows.
3. Wiring additions in `_prepare_responsive_layout()` (src/boot/main_menu.gd:196-197): `resized` and `panel.minimum_size_changed` both connect to `_center_visible_menu` with CONNECT_DEFERRED; `_update_menu_layout()` ends with `_center_visible_menu()` (src/boot/main_menu.gd:223).
4. One conservative tightening vs r1: the action-button width floor becomes `minf(216.0 / scale_factor, width)` (src/boot/main_menu.gd:220), so buttons can never be wider than the panel.

The theme isolation (`panel.theme = theme.duplicate()`), body-text sizing, garage exclusion, and desktop-size restoration logic are byte-identical to r1.

### Code verification

- Resize handling: `get_window().size_changed`, `resized`, and `panel.minimum_size_changed` all route to deferred updates (src/boot/main_menu.gd:195-198). `_update_menu_layout` and `_center_visible_menu` both guard with `is_inside_tree()` (lines 202, 227), so deferred calls firing after teardown are safe. In Godot 4, connections whose target object is freed are pruned automatically, and all three signals target methods of the menu itself (the window connection's callable belongs to the menu), so scene changes do not leave dangling connections. `_update_menu_layout` returns early on non-positive scale (line 207).
- Node lifetime: `_menu_font_sizes` / `_menu_button_minima` hold references only to live descendants captured in `_ready` after all panels are built (line 179 follows `_build_garage_controls` at 160-166). No disconnects are needed because the menu owns its lifetime end.
- Focus handling: `_profile_slot.grab_focus()` runs before the deferred first layout; on overflow `_center_visible_menu` scrolls the focused control into view (lines 236-239) and the ScrollContainer's `follow_focus = true` (scenes/main_menu.tscn:33) covers subsequent keyboard focus moves.
- Pending-result data flow: untouched by r2 and verified intact in the applied file. Digest arming on first Quit press (`_on_quit_pressed`, src/boot/main_menu.gd:1491-1499), banner-driven arm/disarm (`_refresh_pending_banner`, lines 1070-1092), mutual disarming on refusals and retry/export/discard (`_refuse_while_pending` 1095-1103, `_on_pending_retry_pressed` 1105-1115, `_on_pending_export_pressed` 1117-1121, `_on_pending_discard_pressed` 1124-1133). The r2 button-sizing loop intentionally exempts `_save_button` from the action-button floor (line 218), and Save/Export/Discard refusals still surface through `_profile_status.text` with the PENDING_REFUSAL text.
- Mode reachability: all original handlers are still connected in `_ready` (src/boot/main_menu.gd:169-181): quick race, time attack, arcade rush, practice, local lobby, tutorial, licenses, garage, profile slot selection, save, quit. r2 changes no signal wiring and no button creation, only geometry.

### Judging the geometry claims

- long-before.log: at 960x540 armed state, `quit_rect [P: (743.0, 1076.5), S: (432.0, 36.0)]` at canvas scale 0.5 — off the 540-px canvas, consistent with the coordinator's confirmed r1 clipping.
- r2-long-focus.log: armed state at 960x540 shows `quit_focused: true`, `scroll: 65`, `quit_rect [P: (739.0, 1044.0), S: (432.0, 36.0)]` — y1044-1080 as claimed; at scale 0.5 this lands at screen y522-540, fully visible. The 960x540 pending capture shows `scroll: 0` with the quit rect below the fold, which the focus/scroll path addresses when Quit is focused; the armed capture demonstrates that path works.
- r2-final.log: all three window sizes show sane, centered geometry in ordinary, pending, and armed states; at 1920x1080 requested (window 1920x928) the panel is 640 wide and the quit rect ends at y828-828+25, inside the 928 window.
- r2-direct-results.txt lists seven focused tests (test_controls_panel, test_pending_quit_guard, test_profile_slot_guard, menu_profile_checks, profile_runtime_checks, race_entry_lab, ui_flow_lab), each with result 0. I report these as recorded coordinator results; I did not execute them.

### Limits

I did not run the renderer, so I cannot independently confirm the PNG captures depict the geometry in the logs, and I cannot rule out visual regressions (overlap, truncation at intermediate sizes, scrollbar appearance at 1280x800 pending) that JSON rects do not capture. The 960x540 pending state is only verifiably complete after a focus event; an unfocused overflowing panel sits below the fold by design.

### Verdict

Scope 1 verdict: PASS

## Scope 2: Route register (provenance attribution patterns)

### Applied state

provenance/routes.json and provenance/tools/test_check_route_register.py contain exactly the route-register.diff hunks. Attribution mechanics (provenance/tools/check_route_register.py): review files are attributed solely by `header_patterns` regex-searched (case-insensitive) against the first `HEADER_LINES = 60` lines (lines 55, 140, 326-338); filename families narrow the candidates; multiple candidate matches produce a `review-ambiguous` finding rather than silent attribution (lines 333-343). `identifiers` play no role in review attribution — they matter for other checks — so each new identifier was correctly mirrored into `header_patterns` (e.g. `alpha-ns/model-1` in the new tests, `stepfun-ai-step-plan/step-5` for opencode-stepfun).

### Pattern safety

- No bare model names were added as identifiers or patterns. `step-5` alone attributes nothing; both StepFun routes require either a fully-qualified model id (`stepfun/step-5` for pi-stepfun, `stepfun-ai-step-plan/step-5` for opencode-stepfun) or an explicit harness phrase (`(via|through) Pi`, `via OpenCode`).
- Cross-harness collision (pi-stepfun vs opencode-stepfun): the added `StepFun Step 5 (via|through) Pi` and `Step 5 via OpenCode` patterns are disjoint, and the explicit route-id literals (`` `pi-stepfun` ``, `` `vibe-zai-glm` ``, `` `pi-mistral` ``) are unambiguous. If a header ever matched both routes, the tool reports `review-ambiguous` (check_route_register.py:341-343) instead of misattributing — the failure mode is visible, not silent.
- Greedy patterns (`Mistral Large 4 review of.*?via Vibe`, `StepFun Step 5 review of.*?via OpenCode`) are lazy and newline-bounded (`.` does not match newline; `_header` normalizes whitespace but the regex still requires the "via Vibe"/"via OpenCode" tail). They still require an explicit harness mention, so over-attribution risk is low. `.` not matching newline is mitigated by the header normalization joining the first 60 lines into one line.

### Test correctness

The two new tests (provenance/tools/test_check_route_register.py:249-278) do assert the claimed behavior:

- `test_explicit_harness_header_and_identifier_attribute_to_that_route` builds a second route for the same model family through another harness, then asserts both an explicit harness header and an identifier-bearing header attribute to `oc-alpha`, with no findings (`assertNotIn('"kind"', out)`).
- `test_model_name_alone_does_not_attribute` asserts two files whose headers carry only the model name (one with a family-matching filename, one saying "via an unstated harness") both remain `review-unattributed` (count == 2). This directly covers the over-attribution risk of the new identifier-style patterns.
- The test runs against the real checker (crr), not a stub, per the existing suite's pattern. I did not execute it.

### Attribution spot-check

I sampled 11 of the 52 entries in coordinator-verdict.json, covering all five routes, against the first lines of each named file under review/implementation/. Every sampled header explicitly names its route within the pattern set:

| File | Claimed route | Header evidence |
| --- | --- | --- |
| career-token-glm-20261205.md | vibe-zai-glm | "Reviewer route: GLM 5.3 Flash via Mistral Vibe" |
| ci-watchdog-initial-step-20261205.md | pi-stepfun | "StepFun Step 5 via `pi-stepfun`" |
| committed-drift-event-step-5-20261208.md | opencode-stepfun | "StepFun Step 5 review of ... via OpenCode" |
| jolt-style-scoring-mistral-large-4-20261208.md | vibe-mistral | "Mistral Large 4 review of ... via Vibe" |
| open-grid-motion-mistral-20261205.md | pi-mistral | "Mistral Large 4 via `pi-mistral`" |
| planning-rollback-step-20261205.md | pi-stepfun | "StepFun Step 5 through Pi (`pi-stepfun`)" |
| practice-input-glm-20261205.md | vibe-zai-glm | "GLM 5.3 Flash via Vibe" |
| record-guard-step-20261205.md | opencode-stepfun | "Reviewer route: StepFun Step 5 via OpenCode" |
| route-cache-step-20261205.md | pi-stepfun | "StepFun Step 5 through Pi (`pi-stepfun`)" |
| committed-drift-event-mistral-large-4-20261208.md | vibe-mistral | "Mistral Large 4 review of ... via Vibe `mistral-large-4-0-3`" |
| tutorial-drift-step-20261205.md | pi-stepfun | "Route: StepFun Step 5 via Pi" |

No false attribution found in the sample. Arithmetic checks on coordinator-verdict.json: by-route counts sum to 52 (6+15+10+16+5), consistent with the claimed total; `remaining_kinds` shows only `review-unattributed: 121`, consistent with the claimed 176 → 121 reduction and zero new findings. The claims "all 380 previous attributions unchanged", "3 explicit StepFun identifier faults resolved", and "the live zero-finding test still fails on residual historical records" could not be verified because running the checker was out of scope for this review; nothing in the inspected files contradicts them.

### Limits

I inspected the register data, the checker source, and the new tests statically. I did not execute the checker or its test suite, so the reported counts (176/121/52/0) rest on coordinator-verdict.json and the sampled consistency, not on my own run.

### Verdict

Scope 2 verdict: PASS
