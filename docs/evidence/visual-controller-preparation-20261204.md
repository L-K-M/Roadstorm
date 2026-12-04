# Preparatory cosmetic visual controller

The isolated controller assembles prepared car parts, follows the intact car,
and consumes committed impact records through the existing damage reducer.
Repair restores the car while previously detached debris expires naturally.
The expiry fix clears a part reference only when it still belongs to the
expiring fragment, and the lab numeric helper rejects nonfinite values.

Patch SHA-256: `9f1b576ecf1f5595c032df35a07fc90f73a11330685af3cea2ea9e0799c90fab`.
The exact source passed 14 cases and 329 visual checks, the 120-check reducer
lab and the strict build. The earlier nine-image renderer proof predates the
final test-helper guard; the desktop was held by another session at final check.
Two scoped independent rechecks are in `review/implementation/visual-expiry-seaglass-20261204.md` and `review/implementation/visual-expiry-mistral-20261204.md`.

This component is not wired into the race. Its assets remain release-excluded.
At capacity it skips new debris instead of recycling the oldest off-screen
fragment; it lacks camera visibility tracking, static-world debris collision,
sparks, audio, split-screen readability and full-race performance validation.
Race integration must synchronize assemblies after the current frame's car poses.
No milestone, perceptual or release acceptance is claimed.
