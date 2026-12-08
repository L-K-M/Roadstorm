# Windows Jolt budget lab checkpoint

2026-12-08. Reviewer route StepFun plan / OpenCode, Step 5.

Base `17e9af6e0416b0fde6edf4b3e0c1f4d369ee8caf`. Patch SHA-256
`c49ac6a66b23ecf82a1ed17b4436c5cdfef3971c83c6306c5da562e662459405`.

Read-only review of the source snapshot, patch and Windows test logs.
The reviewer inspected existing results. Commands and platform validation
are reported in the [evidence](../../docs/evidence/jolt-windows-budget-20261208.md).

Ranked findings: **none blocking**.

- `tools/four_view_budget_lab/race_world_budget_lab.gd:701-708`: invokes native `powershell.exe` directly with profile/interactivity disabled; `WorkingSet64` bytes are divided by 1024, matching `rss_kb`/POSIX `ps` KiB units. Nonzero exit, missing output, or invalid output becomes `-1`.
- `race_world_budget_lab.gd:551-554`: periodic process-based memory sampling is excluded from the following frame interval.
- `race_world_budget_lab.gd:325-341`: replay is bounded after 121 consecutive frames without tick progress, resets on progress, and returns before timed rendering.
- `tests/presentation/test_four_view_scene_stall.gd:14-24`: the no-op tick override correctly exercises the stall path and checks the tick-0 diagnostic and exit status.
- Evidence: `rss-comparison.log:5-15` shows Windows `ps` failure/`-1` before and working-set `218456` after; `stall-comparison.log:2-9` shows the prior non-completion and candidate diagnostic/pass. CLIXML progress noise does not precede the numeric result in the supplied probe log.
- Diff scope is limited to the lab and test; no runtime game changes.

**VERDICT: PASS**
