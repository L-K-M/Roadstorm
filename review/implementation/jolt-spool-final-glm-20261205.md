Reviewer route: GLM 5.3 Flash through Vibe (`zai-glm-5-3-flash`).

# Static review: serialized Jolt spool probe and harness

Reviewed, read-only, no edits, no tests executed:

- `source/tools/jolt_spool_lab/jolt_spool_probe.gd` sha256 `280e0afa5acc30ccd8cab51dc247012c3fdcadb2a053fa2214179439423b6a52` (121 lines)
- `source/tools/jolt_spool_lab/test_jolt_spool.py` sha256 `f19065c846984e80ff68da97cb5121a97021a51da95e0d1cfe6267fb305c2ea2` (182 lines)

Evidence inspected: `evidence/lab-retry.log`, `evidence/refusal-before.log`, `evidence/lab.log`, `evidence/probe.log`, `evidence/unserialized-control.log`, `source/tools/jolt_spool_lab/README.md`, base script `source/tools/jolt_training_host_lab/validate_jolt_training_host.gd`.

## Verdict

No blocking findings. The probe's await-window serialization is sound; the refusal retry is safe; the harness's negative control is intentional and correctly asserted. Three minor, non-blocking observations below.

## Serialized async handling (probe)

Correct. `_poll` guards re-entry with `_busy or _stopping` (lines 29-30) and sets `_busy = true` before `_dispatch` (line 52); `_busy` is cleared only in `_respond` (line 121). The `reset` branch awaits `_host.reset(seed)` / `_host.setup(...)` (lines 82, 84); because `_busy` stays true across the await, no request can enter `_dispatch` until `_respond` completes. Responses are emitted in request order; the harness's pipelined order assertion (`test_jolt_spool.py:89`, ids `[2,3,4,5]`) and `evidence/probe.log` (`ids=1..9`) confirm this at runtime.

Oversized input is capped twice: a newline-less buffer quit at 1 MiB (lines 40-43) and a per-line 1 MiB cap before slicing (lines 44-47). Invalid JSON (`JSON.parse_string` returning null) is refused as `invalid_request` with `id: 0` (lines 58-60), so a malformed line cannot wedge the `_busy` state: `_respond` always runs on the error path, clearing the flag.

## Injected configuration failure retry (harness)

The `configuration_refusal` control (test lines 132-154) replaces the single `_configure_bridge` call with an always-failing dictionary literal. The needle is unambiguous: `text.count(needle) == 1` is asserted first (line 135). Expected responses for two resets, one query, one shutdown are `['bridge_failed', 'bridge_failed', 'not_ready', ok]` (lines 147-148), which matches the probe's paths: bridge configuration failure returns `bridge_failed` without creating `_host` (probe lines 73-75), a later query sees `_host == null` and returns `not_ready` (probe lines 103-105), and shutdown still succeeds. `evidence/refusal-before.log` documents the pre-fix behavior this test pins: a nil-host `is_ready` script error on the second reset (`jolt_old_refusal_c0_3npkf.gd:81`). The current probe never reaches a host call with `_host == null` on this path. The `lab-retry.log` pass line's sha256 (`280e0afa...`) matches the reviewed source exactly, so the evidence corresponds to this revision.

## Negative control is intentional (Nemotron misread)

`unserialized-control.log` is a deliberate negative control, not a defect. `negative()` (test lines 106-129) regenerates the probe with the busy guard weakened (`if _busy or _stopping:` replaced by `if _stopping:`, asserted unique at line 109), then requires overtaking to manifest: responses out of request order plus a `not_ready` error (lines 121-123). The log shows exactly that: requests 3 and 4 answered while the reset was pending, then id 2. The Python traceback at the end of that log is the older `probe.py` asserting in-order ids and failing on purpose during that reproduction run; it is the observed pre-fix failure, not a harness bug. The `README.md` states this design ("A test-generated variant removes the busy guard and must exhibit a later request overtaking a pending setup").

## Process and path cleanup (harness)

Adequate for a development-only lab:

- Engine child: `Client.close()` (test lines 69-78) terminates, falls back to `kill()` after a 5 s timeout, then joins the reader. It runs in `finally` for every client (test lines 103, 127, 152), so assertion failures do not leak the child.
- Paths: control variants are `mkstemp` files inside the disposable snapshot (`script.parent`, required for `res://` loading) and are unlinked in `finally` with `missing_ok=True` (test line 129); spool and scratch JSONL live in a `TemporaryDirectory` cleaned by the context manager (test line 172). No `HOME` writes; the harness validates the snapshot is disposable and outside the scratch parent (test line 167).
- Residual risk (accepted, documented): if the Python process itself is SIGKILLed between `Popen` and `close()`, the headless engine orphans; the README's "engine descendants are not contained" covers this honestly.

## Minor, non-blocking

1. `Client.__init__` runs after `Popen` (queue, reader thread start, test lines 26-37); a failure there would leak the engine child, since the enclosing `try` begins only after construction. Narrow window, dev-only.
2. `close()` joins the reader with a 2 s timeout (test line 77) without checking `is_alive()` afterward; a wedged reader would be abandoned silently on interpreter exit. The daemon flag makes this harmless.
3. `positive()` and the other test bodies construct the `Client` outside the `try` (test line 82 and equivalents); only the narrow post-`Popen` failure window from finding 1 is affected.

## Cross-check of assertions against behavior

`positive()` expectations are internally consistent with the probe: reset reports `body_count == 8` (eight production hulls) and `logical_ticks == 0`; the post-step query reports 12 logical ticks with a stable idle digest (test lines 91-95); the second reset reuses the configured bridge and returns `body_count == 8` with `logical_ticks == 0` (test line 100), matching the reset branch's snapshot fields.
