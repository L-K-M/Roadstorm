# Windows Jolt budget lab checkpoint

2026-12-08. Reviewer route La Plateforme / Vibe, mistral-large-4-0-3.

Base `17e9af6e0416b0fde6edf4b3e0c1f4d369ee8caf`. Patch SHA-256
`c49ac6a66b23ecf82a1ed17b4436c5cdfef3971c83c6306c5da562e662459405`.

Read-only review of the source snapshot, patch and Windows test logs.
The reviewer inspected existing results. Commands and platform validation
are reported in the [evidence](../../docs/evidence/jolt-windows-budget-20261208.md).

Review complete. I read the candidate diff, the post-diff lab (`tools/four_view_budget_lab/race_world_budget_lab.gd`, 993 lines), the entry point, the new test, and all three logs — nothing outside this archive, no Git/network/engine runs.

## What the diff changes (scope check)

`render-tool-candidate.diff` touches only two files — no runtime game code:
- `race_world_budget_lab.gd`: (1) stall bound added to `_run_scene` replay loop; (2) comment rewording; (3) Windows branch in `_sample_rss`.
- new `tests/presentation/test_four_view_scene_stall.gd`.

## Log evidence (before/after, Windows)

| Log | Base (17e9af6) | Candidate |
|---|---|---|
| `four-view-render.log` | `ERROR: Could not create child process: ps -o "rss=" -p 2564` at lab line 693, twice from `setup()` (lines 195, 241); run exits 1 | — |
| `rss-comparison.log` | exit 1, `WINDOWS_RSS_TEST {"pass":false,"rss_kb":-1}` (ps spawn fails) | exit 0, `{"pass":true,"rss_kb":218456}` (~213 MB, plausible) |
| `stall-comparison.log` | `completed=False exit=-1` — replay with no progress bound hangs until killed | exit 0, `{"diagnostic":"race stalled during scene replay at tick 0 (paused: false)","pass":true}` |

Both original defects are proven fixed on Windows.

## Checked items

- **Native PowerShell invocation** — `OS.execute("powershell.exe", ["-NoLogo","-NoProfile","-NonInteractive","-Command", query])` at lab line 704. `powershell.exe` is in-box Windows PowerShell 5.1 (not `pwsh`, which isn't guaranteed); all flags valid for 5.1; `Get-Process`/`WorkingSet64` exist there; `-Command` rejoins trailing tokens so Godot's arg quoting is harmless. Correct.
- **Units** — line 703: `WorkingSet64` is the resident working set in **bytes**, `/1024` → KB, matching POSIX `ps -o rss=` (KB). `rss_kb` is comparable across platforms; the line-702 comment is accurate.
- **Failure behavior** — if `powershell.exe` is missing or the process is gone, `-ErrorAction Stop` yields nonzero exit → line 707-708: `reading=""` → `kb=-1`, run continues. Same contract as the POSIX path; no crash, no misparsed number (`is_valid_int()` guards). It also removes the base's engine `ERROR: Could not create child process` spam.
- **Process-based memory timings excluded** — `_collect_frame` line 551-554: after `_sample_rss`, `_last_frame_us = 0`; line 531 then computes `interval = -1.0`, and `_fold` line 592 only records intervals `> 0.0`. The (slower) PowerShell spawn is therefore excluded from `frame_time_ms` on every platform; `_run_scene` line 348 and `_wait_while_undrawn` line 414 reset it too.
- **Replay stall scope** — lines 325, 338-342: per `process_frame`, if the batch of ≤ `REPLAY_TICKS_PER_FRAME` (20, line 62) advanced zero ticks, increment; `> STALL_LIMIT_STEPS` (120, line 65) → `error` + return. Bound ≈120 frames (~2 s at 60 fps); existing `last_step_error`/`is_finished` exits (lines 331-336) retained. Error propagates: `result()` → `pass:false` + diagnostic → entry exit 1 (`race_world_budget_entry.gd:226-234`). Mirrors the lap-mode bound already at lines 276, 310-313.
- **Test correctness** — `test_four_view_scene_stall.gd`: no-op `_advance_one_tick`, `scene_tick=1` → 121 loop iterations, stall fires at tick 0; `begins_with("race stalled during scene replay at tick 0")` (line 21) tolerates the `(paused: false)` suffix; `quit(0/1)` matches the log's exit 0 and exact diagnostic.

## Ranked findings

1. **(Advisory, low) Output parsing reads only `output[0]`** — lab lines 707-708. The enclosed logs themselves show `#< CLIXML` "Preparing modules for first use" progress blocks emitted by redirected PowerShell on this machine. On a fresh profile where the lab's own invocation is the first-ever run, `output[0]` can be `<# CLIXML`, so that one sample silently becomes `-1`. Impact is bounded (worst case one `-1` in `rss_samples`, which nothing pass/fail depends on), but the one-token hardening is to prepend `$ProgressPreference='SilentlyContinue';` to the query (line 703) and/or scan all `output` lines for the first `is_valid_int()` instead of only `output[0]`.
2. **(Info) Stall counter counts frames, not ticks** — lines 338-339 reset on any tick progress, which is the correct semantics (1 tick per 20-tick batch is still progress); zero-progress detection is exact via the `before` snapshot at line 328.
3. **(Info, test perf only) The stall test spawns `_sample_rss("scene_reached")` on each of the 120 non-terminal iterations** — lab line 344, i.e. up to 120 `powershell.exe` spawns on Windows. `stall-comparison.log` proves it completes (exit 0), so not a correctness bug; a lab-side guard would only speed the test.

No runtime game files are touched; no hang path remains in scene replay; memory timings stay clean.

**VERDICT: PASS** — with finding 1 as a recommended (non-blocking) hardening.
