Reviewer route: `nvidia/nemotron-3-ultra-550b-a55b:free` via Pi and OpenRouter.

# Frame-Polling Change Review: bridge_transport.gd

## Source SHAs
- **Tracked (baseline)**: `7a8bf0f00d355aa4699732705c3ed7cfd457d4a4d1cc8fa4964a2e2db886cfda` — `tools/learning_pilot/bridge_transport.gd`
- **Candidate (frame-polling)**: `7df71975adb5893bbb5bf7ee3f5060d28e50ee26090bb281340a114e9b1bd236` — `work/agents/resume-pilot-nonblocking/source/tools/learning_pilot/bridge_transport.gd`

## Change Summary
Replaces a blocking `while` loop in `_init()` with a `process_frame` signal handler (`_poll_spool`) that reads up to `READ_BYTES_PER_FRAME` (16 KiB) per frame, accumulates into `_pending_bytes`, and processes complete newline-delimited JSONL lines.

## Findings

### 1. Real Godot SceneTree Signal ✅
- Uses `process_frame.connect(_poll_spool)` in `_init()`.
- `process_frame` is a genuine `SceneTree` signal emitted once per rendered frame. No synthetic timers or `call_deferred` chains.

### 2. File EOF / Growth Handling ✅
- Computes `available = maxi(0, input.get_length() - input.get_position())` each frame.
- If the spool file grows (parent appends), `get_length()` reflects the new size and additional bytes are read next frame.
- At EOF (`available == 0`) with no pending newline, yields via `OS.delay_msec(1)` and returns, allowing the next frame to re-check.

### 3. Partial / Multibyte Lines ✅
- `_pending_bytes` (PackedByteArray) accumulates across frames until a `0x0A` (LF) byte is found.
- Partial lines split across frames or `get_buffer` calls are correctly reassembled.
- Full line is decoded once via `get_string_from_utf8()` — no mid-stream UTF-8 decoding, so multi-byte code points are never split.

### 4. Limits ✅
- `MAX_LINE_BYTES = 1_048_576` (1 MiB): enforced when (a) no newline and buffer ≥ limit, and (b) newline found but `newline + 1 > MAX_LINE_BYTES`.
- `READ_BYTES_PER_FRAME = 16_384` (16 KiB): caps per-frame `get_buffer` read, bounding per-frame work and memory growth.

### 5. Response IDs / Order / Shutdown ✅
- `next_id` increments once per completed request (identical to baseline).
- Requests processed strictly sequentially: `_poll_spool` returns after handling one line, so at most one response per frame.
- `"shutdown"` sets `_shutdown = true`; next frame `_poll_spool` exits early and calls `quit(0)`.
- No re-entrancy or out-of-order responses possible.

### 6. Side Effects ✅
- **CPU**: Baseline spun a tight loop with 1 ms delay; candidate yields to the engine every frame, enabling physics (`_physics_process`) and rendering to proceed — required for future Jolt host placement.
- **Memory**: `_pending_bytes` grows until a newline arrives (max 1 MiB). No leak; buffer sliced after each line.
- **Latency**: One extra frame of latency per request (poll → process → respond). Acceptable for development spool transport.

### 7. Performance ✅
- Per-frame work bounded by 16 KiB read + single `find(10)` + one JSON parse.
- No allocation spikes; `PackedByteArray.append_array` and `slice` are efficient.
- `OS.delay_msec(1)` only when spool empty, avoiding busy-wait.

### 8. Preserved Transport Contracts ✅ (evidenced by `coordinator-probe-expanded.log`)
| Contract | Log Evidence |
|---|---|
| Ordered protocol, idle ticks, baseline parity | `PASS` |
| Split-write handling (partial JSONL frames) | `split-write regression: baseline fails, candidate passes` |
| Batch order, split UTF-8, byte limit, failure exit | `PASS` |
| Frame yield while idle | `baseline frame while idle: False` → `candidate frame while idle: True` |
| No spurious response on partial write | `candidate partial write produced response: False` |

All protocol invariants (JSONL framing, response IDs, error codes, hello/reset/step/step_intent/query/shutdown semantics) are identical to baseline — only the I/O loop changed.

## Conclusion
The frame-polling change is correct, safe, and fulfills the non-blocking requirement while preserving every transport contract. No defects found in static inspection.
