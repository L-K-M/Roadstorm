# StepFun step-5 review rounds, release 0.1.0-dev.2 preparation (2026-12-08)

## Round 1

- important: `tools/release_package/player/RELEASE_NOTES.txt:18` says race prompts name "your own" keys and buttons. Local-race prompts always use the host seat's preset, not each player's (`src/presentation/race_world.gd:2851-2858`; `tools/release_package/player/CONTROLS.txt:117-119`). Qualify solo and local behaviour.
- important: `work/agents/rel2/ci-all.log:785` stops when the tooling self-test starts, and `work/agents/rel2/rc.txt:1-2` records no `all` result. Full local CI completion is not yet evidenced.
- minor: `tools/release_package/player/RELEASE_NOTES.txt:35` promises that quitting waits for race sound to stop. `AppQuit` quits after 500 ms even if audio was not released (`src/boot/app_quit.gd:20-25`, `src/boot/app_quit.gd:121-127`). State the drain and its limit instead of guaranteeing completion.
- minor: `tools/release_package/player/RELEASE_NOTES.txt:14-36` omits the player-visible session-memory fix (`docs/evidence/race-memory-20261207.md:66-79`) and Canyon's visible rail-bridge redesign (`docs/evidence/spectacles-courses-20261208.md:83-94`). Add brief, unquantified mentions if this section is intended to cover notable changes.

The version bump, exact notes-section lookup, tag rule and pre-release labelling are consistent. The replaced scenery issues match the evidence, and the new player text contains no em dashes.

VERDICT: CHANGES REQUIRED: local-race prompt claim is false and full CI completion is not recorded.

## Round 2

No important or minor findings.

The new release-notes section matches the commits, STATUS entries and evidence. The remapping qualifications, host-prompt behaviour, Time Attack reset, bounded quit wait, memory fix and Canyon bridge redesign are accurate. The scenery claims and replacement known issues are supported, including their remaining limits. No important player-visible change appears missing or misdescribed.

The round-1 edits introduce no new errors. Player wording is plain and contains no em dashes. The version, exact notes-heading lookup and development pre-release labelling remain consistent.

Validation: `work/agents/rel2/rc.txt:3` records `all rc=0`; `work/agents/rel2/ci-all.log:1009-1011` records all 47 checks passing with two surfaced, non-fatal engine warnings.

VERDICT: PASS
