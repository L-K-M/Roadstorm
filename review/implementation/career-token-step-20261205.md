Reviewer route: StepFun Step 5 via OpenCode

# Final review: Career token and saved-track validation

Verdict: Approve. No important regression found for legitimate initialized Career or retry. Static review only; no tests were run.

## Findings

- **Legitimate start and retry are preserved.** For a bound active cup, `cup_id`, `round_index`, saved `pending_token`, and `event_results.size()` agree with the context, and the saved token equals `cup_id:event-%012d:round` derived from `next_event_sequence` (`final.diff:15-22`). A DNF or refused result leaves those values unchanged, so the existing `REMATCH` path remains available. If a completed result advanced the profile, the old context is now refused before flow changes, which is the intended stale-token behavior.

- **Missing track is handled atomically.** Trigger: the bound cup is absent from `_solo_profile["cups"]`. The lookup returns `{}`, `event_results` is not an array, and the function returns the stale-token error before flow, attempt, simulation, or `_solo_event_id` changes (`final.diff:17-24`). The probe exercises this at `career_wrong_token_probe.gd:51-55`.

- **Malformed track fields are refused when the track is a dictionary.** Trigger: `event_results` is missing, non-array, or has the wrong size, or `pending_token` is missing or different from the exact expected token. Each condition short-circuits to the same atomic refusal. A null profile session is also explicitly refused.

- **Residual defensive gap, not a legitimate-path regression:** a non-dictionary cup entry or malformed `cups` container can still raise during the typed/dynamic lookup at `final.diff:17` instead of returning the stale-token error. Normal profile binding seals and validates `_solo_profile`, so this is not reachable through a legitimate initialized Career. If direct in-memory corruption is in scope, type-check the container and entry before assignment.

- **Probe coverage is useful but bounded.** It performs real menu-to-Career initialization, then checks foreign token cup, wrong event, wrong round, missing cup, and a restored matching start (`career_wrong_token_probe.gd:19-58`). It verifies flow snapshot, attempt ID, and simulation identity on refusals; only the first refusal also checks `_solo_event_id`. It does not cover retry/rematch, a saved-track token mismatch with an otherwise original context, malformed `event_results`, non-dictionary track/container cases, or null session. Those paths were assessed by inspection.
