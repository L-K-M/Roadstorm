# Jolt host preparation lab

Real pinned-Godot/Jolt validation for the opt-in `JoltTrainingHost` preparation
seam. The lab is candidate-only and does not modify the shared checkout.

## Controls and runner classification

`run_validation.sh` runs four modes and requires exactly one
`JOLT_PREPARATION_SUMMARY` line per mode:

| Mode | Classification |
|---|---|
| `positive` | Must exit 0 with `pass:true` and `failed:0`. |
| `changed-actual-body` | Expected negative control: exit 1, `pass:false`, exact planar-anchor failure. |
| `accept-off-line` | Expected negative control: exit 1, `pass:false`, exact off-line refusal failure. |
| `pending-actual-body` | Positive control: the pending body is displaced and the host must reject it; exit 0, `pass:true`, `failed:0`. |

The `pending-actual-body` summary with `failed:0` is a pass, not a failure. Its
assertions succeeded and the host rejected the displacement.

## Planar anchor only

`0.01 m` is a **planar world-anchor** tolerance. It compares the actual body
origin against the interpolated route frame used by `place_on_route`. It is not
route-coordinate parity and does not claim training or full parity.

`RouteProjection.project` projects onto cached polyline chords. In the committed
Riviera preparation case:

- requested station `420.0`, lateral `1.2` projects to lateral
  `1.17820727825165` (`0.0217927 m` discrepancy);
- the maximum observed lateral projection discrepancy is `0.0434504859149456 m`;
- the maximum station projection discrepancy is `0.00921703265669294 m`.

Projection station/lateral values are diagnostics only. The backend writes the
projected station/lateral back into `runtime.station_m` / `runtime.lateral_m`
after a step, so the requested coordinates are not preserved into the first
decision. The validator records this as a documented limitation and makes no
request-survival assertion.

## Conservative corridor

Preparation rejects positions outside `width/2 - 1.4 m` on each side. The
backend's legal clamp is `width/2 - 0.9 m`, so the preparation corridor is
intentionally `0.5 m` narrower on each side. The error text says
`conservative preparation corridor`, not `legal corridor`.

## Bounded integrity checks

The host captures the bridge episode id, reset generation and race phase before
the trusted callback and rejects changes. For every car it rejects non-finite
`distance_m`, `car.position_m`, `car.velocity_m_s` and `car.heading_rad`, and
rejects a car position that disagrees with logical `station_m` / `lateral_m`.

These checks intentionally allow the traffic-arrangement changes to distance,
progress, gates and velocity. They do not compare those fields to their
pre-callback values.

## Trusted callback limits

The preparation callback is trusted project code, not a sandbox. The checks are
bounded integrity assertions over the fields listed above. They do not attempt
to contain arbitrary mutation of unlisted caller/bridge fields, unbounded
resource allocation, or re-entrant behavior beyond the explicit cancellation
checks. Callers must keep preparation deterministic and side-effect bounded.

## Private execution

The runner requires an explicit new output directory and private stage root
inside the selected task, outside the source checkout. It freezes the selected
source bytes, uses private `TMPDIR` / `XDG_*` directories under the stage, and
never changes `HOME` or Git state. The pinned engine is
`4.7.2.stable.official.ed1daf0bf`. `HOME` is inherited unchanged and is not an
identity token. `/tmp` is not used.

## Bounded process supervision

`run_validation.sh` uses a private FIFO and `supervised_run.py` (adapted from
`work/agents/resume-ranking-final/source/tools/jolt_ranking_reuse_lab/`; see the
helper's provenance header). The shell never sends PID or process-group signals
and never scans/enumerates processes. HUP, INT and TERM are deferred during the
asynchronous launch-before-`$!` assignment window, then forwarded as tokens over
the FIFO after the direct-child handle is saved; the shell waits for that child.

Python `Popen` is the ownership token. Timeout or forwarded interruption sends
TERM only to its still-unreaped direct child, waits at most the remaining
five-second grace, then kills only that same unreaped child and waits/reaps it.
Once reaped, no saved numeric PID is used for signalling. `start_new_session`
is only terminal job-control isolation; it is not used for group signalling.
The supervisor/`run_bounded` returns 143 for timeout, or 129/130/143 for
HUP/INT/TERM; the top-level runner reports a timeout as exit 1.

**Limit: descendants are unsupervised.** Grandchildren and other descendants of
the engine are not enumerated, signalled or reaped by this helper. A descendant
can outlive its direct parent and must expire on its own. Session isolation is
not descendant containment, and a normal direct-child exit does not prove that
all descendants have exited.

## Fake-engine regression tests

From the lab directory, with an existing absolute task-private directory outside
the source checkout:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 test_runner.py /absolute/private/test-parent
```

The tests never invoke real Godot. They build disposable minimal source snapshots
and cover normal four-mode classification, exact-version/nonzero-version/import
gates, version timeout, interruption, and deterministically injected HUP/INT/TERM
at the launch-before-`$!` pause. Both the fixed fixture and a legacy fixture run
for each signal. The legacy fixture pauses after the asynchronous launch but
never saves the supervisor handle: it forwards the token and exits without the
supervisor wait, so its stage is cleaned while the gated fake child is still
alive. The fixed fixture is observed waiting before that same child is released.
Each case prints explicit before/after evidence and its safe/unsafe result.

The private injection FIFO is opened `O_RDWR|O_NONBLOCK` by the test and written
with a deadline; the fixture's shell read is also time-bounded. The harness
signals only its owned unreaped direct runner through `Popen.send_signal` (and
`Popen.kill` only for outer-bound cleanup); PID files are evidence only. Fake
engines install handlers, bound the private signal gate, and self-expire after
four seconds. The SIGTERM control uses a separate eight-second runner timeout,
versus one second for the timeout control, and rejects timeout log evidence.
Outer test waits are bounded (15 seconds per ordinary invocation, at most 12
seconds for hang controls, 10 seconds for launch cases, 6 seconds for fixture
cleanup, and 3–4 seconds for markers). Scratch files are removed on success and
on ordinary assertion failure. The complete original lab entry set and every
file hash are compared before and after, including detection of additions and
deletions.

These are supervision regression tests, not real-Jolt validation. The existing
positive/negative real-run evidence applies to its frozen source bytes and does
not retroactively prove interruption safety. No real Godot, training, Git,
`HOME`/`CODEX_HOME` mutation, `/tmp`, arbitrary signals, or quarantined watchdog
inspection is used.