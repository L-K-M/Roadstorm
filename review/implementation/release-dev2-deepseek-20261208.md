# DeepSeek v4 pro review rounds, release 0.1.0-dev.2 preparation (2026-12-08)

## Round 1

### Findings

- **minor** `tools/release_package/player/RELEASE_NOTES.txt:15-16` — "change every keyboard and controller action" overclaims slightly. Controller steering, accelerating and braking stay on the left stick and triggers and are not remappable, and some keys/buttons keep fixed jobs (CONTROLS.txt:104-109; docs/STATUS.md:2616-2619). Consider "change every racing action" and the stick/trigger caveat.
- **minor** `tools/release_package/player/RELEASE_NOTES.txt:20-21` — "in Time Attack a reset ends the run" is loose. A reset is a reset DNF that discards the attempt and restarts the run-up; it does not leave the race (CONTROLS.txt:60-61; docs/STATUS.md:2515-2516). "restarts the run" would be more accurate.

### Verified

- Version bump is complete and consistent: `project.godot:15,17` (comment example and `config/version` both 0.1.0-dev.2). `scripts/release.sh`, `.github/workflows/release.yml` and `assemble.py` all read `config/version` dynamically; `release_notes_section` (assemble.py:455-475) matches the `## 0.1.0-dev.2 (development pre-release)` heading. Remaining `0.1.0-dev.1` strings are historical examples/fixtures (README.md, assemble.py docstring, test_assemble.py, release.sh/release.yml comments, dev.1 evidence/status/review records) and must not change.
- Every other claim in the new section is true and non-overclaiming against commits.txt, STATUS.md and the evidence: Controls screen (659240a), unified controls (c951beb), per-seat settings and solo FOV 70 to 75 (a06df08), five-course spectacles and doubled sailboats (36ff109, spectacles-courses-20261208.md), scenery fit (b14c970, scenery-fit-20261207.md), quit sound drain (fe74ced). "Classic AI" and "default kinematic" disclaimers are correct (cfad6f6).
- Replaced KNOWN_ISSUES items are accurate against evidence: scenery stops at the finish and Metro ship chase-camera readability (spectacles-courses-20261208.md), stepped far coastline and bridge-end ramp sky gap (scenery-fit-20261207.md item 4 and Limits). Rest of KNOWN_ISSUES.txt and CONTROLS.txt are current (unified C/X camera, R/Y reset, Controls screen, per-seat lobby settings all reflected).
- README.txt is generated at assemble time from current identity/gates (assemble.py:1203-1290), not stale.
- No em dashes in the changed files. Local checks: `release_package unittest rc=0`, `identity version=0.1.0-dev.2`; `ci.sh all` had not finished at review time (rc.txt records only unittest + identity).

VERDICT: PASS

## Round 2

### Findings

- **minor** `tools/release_package/player/RELEASE_NOTES.txt:39-40` — "waits briefly for race sound to stop" is now accurate (AppQuit drains up to 500 ms, `src/boot/app_quit.gd:32,121-127`); the "briefly" qualifier from round 1 correctly stops short of guaranteeing release.
- **minor** `tools/release_package/player/RELEASE_NOTES.txt:14-45` — the four-view shadow-draw reduction (`880772a`, 7-30% fewer shadow draws in split-screen) is not mentioned. It is a split-screen performance change, and KNOWN_ISSUES.txt:20-21 makes no performance claim, so the omission is defensible but is the one notable player-visible change since dev.1 not reflected.
- **minor** `work/agents/rel2/rc.txt:1-2` — no `all rc=` result is recorded; the full local `ci.sh all` is still running. The text-relevant checks pass: `release_package unittest rc=0` (including `test_committed_release_notes_cover_the_project_version`, test_assemble.py:807-811) and `identity version=0.1.0-dev.2`. Confirm the `all` result before tagging.

### Verified

- All round-1 required fixes are correctly applied: the Controls bullet now says "racing keys and controller buttons" with the stick/trigger caveat (CONTROLS.txt:108-109); the local-race prompt says "in a local race they show the host's" (STATUS.md:2612-2614); Time Attack says "makes the lap invalid and starts a new run-up" (CONTROLS.txt:60-61); the quit bullet says "waits briefly"; the memory-fix and Canyon rail-bridge bullets are added.
- Every new-section claim is true and non-overclaiming against commits.txt, STATUS.md and evidence: Controls (659240a/remap), unified controls (c951beb/race-controls), per-seat settings and solo FOV 70->75 (a06df08/seat-assists), five-course spectacles and doubled sailboats (36ff109/spectacles-courses), scenery fit (b14c970/scenery-fit), memory fix (a47e0ed/race-memory), quit drain (fe74ced). "Classic AI" and "default kinematic" disclaimers are correct.
- Replaced KNOWN_ISSUES items are accurate: scenery stops at the finish and the Metro ship is hard to see from the chase camera (spectacles-courses-20261208.md:543-569); stepped far coastline and deck-end ramp sky gap (scenery-fit-20261207.md:360-363).
- `release_notes_section` (assemble.py:455-475) matches the `## 0.1.0-dev.2 (development pre-release)` heading; `config/version` and its comment example are both 0.1.0-dev.2.
- No em dashes in the changed files; wording is plain and direct.

VERDICT: PASS
