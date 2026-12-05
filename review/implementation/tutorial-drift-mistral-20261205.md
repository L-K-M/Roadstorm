# Tutorial drift review: Mistral Large 4

Route: Mistral Large 4 via Pi, read-only. Scope: the `df1432a` baseline,
initial and revised tutorial candidates, UI-flow tests, drift phase model,
DriveLab reset, and coordinator test logs. No tests run by the reviewer.

The initial review confirmed the missing recovery step and false drift
initiation, and identified reset during recovery as an edge case. Its scoped
recheck accepted the revised production logic: committed resets re-baseline
sampled state and require another drift when recovery was interrupted; reset
at the reset step remains idempotent. It noted that any return to GRIP can
satisfy the revised wording and that render-frame sampling may miss a phase.
It also noted the full tutorial sequence injected telemetry rather than driving
the car. After this recheck, the coordinator added a scripted 200-tick
committed-command drift/recovery case and corrected indentation; the reviewer
did not review that final test addition. A human playtest and frame-cadence
coverage remain open.
