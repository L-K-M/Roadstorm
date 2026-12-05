# Jolt contact focused recheck

Reviewer route: `opencode/hy4-flash-free`.

**Findings: no new blocker. All five items are preserved in the final artifacts.**

- Per-tick semantics intact: omission is framed at the 12-tick boundary only, reported empty ≠ event dropped (`validate_contact_probe.gd:118`, `README.md:137-140`, `jolt-decision-contact-20261205.md:13-15`); final-v3 event tick 144 < boundary 155, `published=[]`, `coalesced=1`.
- No-wall ledger assertion present and wired into the control gate (`validate_contact_probe.gd:98-99`); final-v3 no-wall `ledger_event_count=0`, not among the two expected failures.
- Source-hash limits disclosed: partial 12-file manifest, version pin ≠ provenance (`README.md:50-59`, decision doc `26-34`); all 12 emitted hashes match current files.
- Origin labeling corrected: `start/end_origin_plane_m`; both runs start at -2.25 m, matching decision doc `50-51`.
- Runner cleanup tests hold: version/scratch controls pass (`test_runner.sh:23-48`); interrupt control left empty stage dirs and no live PIDs; claim scoped to tested process chain.

**Minor, non-blocking:** README `21-22` points to `work/jolt_bridge_contact_probe/validation.log`, absent in this checkout; README `78-126` initial counts (30/27) differ from final 42/40 but are labeled initial with the reason given.

**Scope:** read-only inspection of the three targets plus corroborating evidence dirs and review docs; no edits, no network, no Godot rerun.
