# Race replay runner nested-export repair

Date: 2026-12-03

The independent follow-up review of `54e31e2` exported the candidate under the
repository's ignored `work/agents/` tree and ran the replay lab with that export
as `--project`. The runner called `git -C "$PROJECT" archive` from the nested
directory. Git resolved the parent repository but applied the nested path as an
archive prefix, so the stage contained no tracked project files. Godot then
failed with "no main scene defined" or waited until the runner timeout.

The runner now resolves `git rev-parse --show-toplevel`, archives from that
root, writes the archive to a private file before extraction, normalizes the
stage root to an absolute path, and refuses an empty stage. The source SHA is
still the repository HEAD supplied by the caller's project path.

Coordinator reproduction used an independent `git archive 54e31e2` export under
`work/agents/coordinator/`, with both relative and absolute `--stage-root`
paths. The final runner passed 9/9 cases and 38/38 checks, with the deliberate
failure probe exiting 3 as expected. `sh -n` and `git diff --check` passed.

This repairs frozen-source test execution only. It does not change replay
capture, restoration, simulation behavior or M4 acceptance.
