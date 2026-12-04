# Independent scoped implementation checkpoint result

Candidate ref: `95075da` (frozen source snapshot; no `.git` metadata in checkout, so only the short ref is available)
Date: 2026-12-04
Model/provider: Beam independent checkpoint reviewer via Command Code (Command Code session on macOS ARM64)
Source directory: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/playable-95075da-beam-independent/source`

## Scope and method

Reviewed frozen Roadstorm source for Local Cup Garage behavior, stock/local routing, Metro/Stormpeak landmark geometry, terrain/collision ownership, per-car frozen receipt integrity, Guest/Stock defaults, and no-rewards/no-profile-write behavior. Ran the pinned Godot 4.7.2 headless labs against an isolated scratch copy created with `tools/ci/ci.sh import`; no shared `.godot/` cache was written. No Git calls, network, GUI, profile writes, or edits to project source were made.

## Validation outcomes

- `tools/local_cup_lab/validate_local_cup_garage.gd`: PASS, 159 checks, 0 failures, clean exit.
- `tools/local_cup_lab/validate_local_cup_garage_live.gd`: PASS, 88 checks, 0 failures, clean exit.
- `tools/local_cup_lab/validate_local_cup.gd`: PASS, 914 checks, 0 failures, clean exit.
- `tools/local_cup_lab/validate_local_cup_rounds.gd`: PASS, 49 checks, 0 failures, clean exit.
- `tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd`: PASS, 42 checks, 0 failures, clean exit.
- `tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd`: PASS, 52 checks, 0 failures, clean exit.

Commands (all run with `/Applications/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /tmp/scratchpad/ci-out/project-copy`):

- `--script res://tools/local_cup_lab/validate_local_cup_garage.gd`
- `--script res://tools/local_cup_lab/validate_local_cup_garage_live.gd`
- `--script res://tools/local_cup_lab/validate_local_cup.gd`
- `--script res://tools/local_cup_lab/validate_local_cup_rounds.gd`
- `--script res://tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd`
- `--script res://tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd`

Observed lab behavior:

- The two-round Garage cup used eight cars and two human slots, three laps per round, and committed both rounds.
- Human motor and paint matched frozen loadout receipts in both rounds; a between-round switch to `car.balanced_starter` updated only that human's frozen grid entry.
- Profile mutation, grid mutation, and receipt mutation did not spread back into the cup snapshot.
- Stock mode retained all twelve loaners with `0/0/0` upgrades and the original row/snapshot shape.
- Garage mode required a valid saved profile, used only unlocked cars, and refused unknown modes/cars/AI selection.
- Pending withdrawal retained live control and loadout, refused car switching, required DNF classification, and converted the withdrawn entrant to AI with retained car/loadout at the boundary.
- Metro passed 42 checks with three meshes, 3,372 triangles and 21 material surfaces; bridge clearance was 12.274 m.
- Stormpeak passed 52 checks with five meshes, 2,544 triangles and 20 material surfaces.

## Ranked applicable findings

1. (Low, verified as designed) Landmark geometry remains visual-only: Metro and Stormpeak landmark labs report `collision_bodies: 0`, and `CourseLandmarkBuilder` documents that landmarks never add collision or change road/checkpoint data. Terrain/collision ownership stays with `CourseSceneInstance`/course baking. No defect found in scoped evidence; physical collision clearance and four-view performance remain unverified.
2. (Low, verified) Per-car frozen receipt integrity held across both rounds in the real Garage lab, including a between-round human car switch and a replacement profile snapshot. No introduced blocker found.
3. (Low, verified) Guest/Stock defaults behaved as documented: Stock defaults to twelve zero-upgrade loaners; Garage requires a valid saved profile and exposes only unlocked cars; guests/default profiles cannot select Garage; profile defaults remain starter-only.
4. (Low, verified) No rewards or profile writes were observed in the Local Cup path: result text and flow state report no Career rewards, and the cup service documents no profile writes. No profile write path was exercised by these labs.
5. (Medium, pre-existing/open, not reproduced here) A deferred host-authority issue affecting existing withdrawal after disconnect remains known and open. It is an original/pre-existing behavior relative to this scoped Local Cup slice and was not changed, redacted, or counted as an introduced blocker by this checkpoint.

## Pass/changes required/not verified

- Pass: pure Garage snapshot contracts (159/0); real two-round Garage lab (88/0); pure stock Local Cup rules (914/0); real two-round stock/local routing (49/0); Metro landmarks (42/0); Stormpeak landmarks (52/0).
- Changes required: none confirmed from this scoped run.
- Not verified: physical controllers and four-human driving; Jolt 4.0 ms/performance gates; final visuals, audio and provenance; M4B/release acceptance criteria; broader milestone suites; deferred host-authority withdrawal-after-disconnect behavior; hardware/platform launch.