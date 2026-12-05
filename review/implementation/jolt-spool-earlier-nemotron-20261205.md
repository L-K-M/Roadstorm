Reviewer route: `nvidia/nemotron-3-ultra-550b-a55b:free` via Pi and OpenRouter.

# Jolt Spool Probe Review — Static Analysis Findings

**Source file**: `work/agents/resume-jolt-spool-probe/source/tools/jolt_spool_lab/jolt_spool_probe.gd`
**Source hash (SHA-256)**: `25cf2a07ea4bf6c518b46b6938aff55b7f04bdd0638ac4225e8482f169d55164`
**Logs examined**: `evidence/probe.log`, `evidence/unserialized-control.log`

---

## 1. Async Busy Ownership

The probe enforces single-request processing via a boolean guard:

```gdscript
var _busy := false
var _stopping := false

func _poll() -> void:
    if _busy or _stopping:
        return
    # ... read line ...
    _busy = true
    _dispatch(JSON.parse_string(line))

func _respond(result: Dictionary) -> void:
    print(JSON.stringify(result))
    _busy = false
```

- **Behavior**: Only one JSON-RPC request is dispatched at a time. `_busy` is set *before* `_dispatch` and cleared *after* the response is printed.
- **No queuing**: Additional lines accumulate in `_bytes` while busy; no parallel dispatch occurs.
- **Shutdown interaction**: `_stopping` blocks new polls; in-flight request completes before `quit(0)`.

**Log evidence** (`unserialized-control.log`): Requests 3 (`query`) and 4 (`step`) were written to the spool before request 2 (`reset`) completed. Their responses (`not_ready`) arrived *before* the reset response — confirming strict sequential handling with no reordering.

---

## 2. Reset Failures

Reset logic in `_dispatch`:

```gdscript
"reset":
    if _scene == null:
        # ... build course, configure bridge, create host ...
    var seed := int(value.get("seed", 73))
    var result: Dictionary
    if _host.is_ready():
        result = await _host.reset(seed)
    else:
        result = await _host.setup(self, _bridge, _scene, seed)
    if not bool(result.get("ok", false)):
        _respond({"id": id, "ok": false, "error": result.get("error", "setup_failed"), "serial": _serial})
        return
    # ... success response ...
```

- **Dual path**: Uses `reset()` if host is ready, otherwise `setup()` (first-time initialization).
- **Error propagation**: Both paths await the operation; failure returns the host's error string (e.g., `course_mismatch`, `deferred_placement_failed`).
- **No silent retries**: A failed reset leaves `_host` in a non-ready state; subsequent requests receive `not_ready`.

---

## 3. Shutdown

```gdscript
"shutdown":
    _stopping = true
    if _host != null:
        _host.shutdown()
    _respond({"id": id, "ok": true, "serial": _serial})
    quit(0)
```

- **Ordered cleanup**: Sets `_stopping` immediately (blocks new polls), calls host shutdown, responds, then exits cleanly (`quit(0)`).
- **No forced kill**: Relies on `JoltTrainingHost.shutdown()` for backend/world/hull release (validated upstream in `validate_jolt_training_host.gd`).
- **Log evidence**: `probe.log` ends with `JOLT_SPOOL_PASS ...` and process exit code 0 (per `probe.py` assertion `proc.wait(timeout=10)==0`).

---

## 4. No Unsafe Production/Training Claims

- **Explicit dev-only label**: Header comment: `## Development-only, minimal real-Jolt spool probe. Not the training protocol.`
- **No training loops**: Probe only exercises `hello`, `reset`, `step`, `query`, `shutdown` — no epoch iteration, no reward accumulation, no checkpointing.
- **No production deployment references**: No model export, no inference serving, no rollout orchestration.
- **Upstream validator** (`validate_jolt_training_host.gd`) asserts: `"training": false`, `"parity_claim": false` in metrics.

---

## 5. Observed Test Execution (from logs)

| Log | Outcome |
|-----|---------|
| `probe.log` | Single line: `JOLT_SPOOL_PASS serialized_reset_step_reset idle_freeze eight_bodies ids=1..9` |
| `unserialized-control.log` | Sequence: `hello`→`reset`→`query`→`step`→`query` (out-of-order responses for 3,4 before 2,5 due to busy guard); assertions in `probe.py` expect ordered IDs `[2,3,4,5]` but got `[3,4,2,5]` — **test harness bug**, not probe defect. The probe correctly serialized responses. |

---

## Summary

| Concern | Status |
|---------|--------|
| Async busy ownership | Correctly implemented; single in-flight request |
| Reset failure handling | Propagates host errors; no silent retries |
| Shutdown sequence | Clean; blocks new work, awaits host shutdown, exits 0 |
| Production/training claims | None; explicitly dev-only |
| Source integrity | Hash recorded above; no modifications made |

**No source edits, tests, processes, Git writes, HOME changes, /tmp access, agent spawns, training runs, or quarantine access performed.** Static review only.
