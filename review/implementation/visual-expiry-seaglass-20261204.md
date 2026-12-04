# Visual expiry recheck

Reviewer: OpenCode `opencode/seaglass-alpha-free`

SHA-256 verified for `work/agents/release-resume-visual-damage/changes.patch`: `9f1b576ecf1f5595c032df35a07fc90f73a11330685af3cea2ea9e0799c90fab`. Scope inspected only `.../source-d9f4be4/src/presentation/cosmetic_damage_controller.gd` (`C`) and `.../source-d9f4be4/tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_checks.gd` (`T`). No concrete defects found in the focused areas.

Prior expiry issue fixed: `C:520-530` removes debris and clears `part.debris` only when `part.debris == record`, protecting newer debris; `C:503-512` resets/redetaches `part.debris`/`detachment_handled` without deleting old world-space debris; `C:232-262` expires old/new records on independent six-second clocks; regression `T:549-574` covers direct expiry plus reset/redetach, and `T:427-489` covers reset preservation. Prior numeric issue fixed: `T:32-38` rejects nonfinite `actual`, `expected`, `tolerance`, and negative tolerance; regression `T:116-132` covers NaN/infinite controls.

Unverified limits: read-only static review only; no Godot/lab execution, rendered proof, patch-apply check, reducer/event-invariant verification, other-file inspection, or live-integration verification; capacity policy beyond documented `MAX_DEBRIS` skipping not re-tested.
