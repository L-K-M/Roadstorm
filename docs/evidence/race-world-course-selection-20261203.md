# RaceWorld six-course selection integration evidence

Date: 2026-12-03. Scope: bounded kinematic graybox integration only. This is
not M5/M7, gameplay, visual-quality, export or release acceptance.

## Implementation

- `scenes/main_menu.tscn` and `src/boot/main_menu.gd` add a course OptionButton
  in declared catalog order. Riviera Run is selected by default. Item metadata
  retains stable course IDs while visible text uses display names.
- Catalog failure clears and disables the selector, shows `CourseStatus`, and
  disables race entry. The normal success status is hidden to preserve the
  existing 640x360 logical menu layout.
- `src/presentation/flow_scene.gd` adds transient static
  `selected_course_id`. MainMenu publishes it immediately before changing to
  `race.tscn`. No profile/progression field is read or written.
- `src/presentation/race_world.gd` loads `content/courses/catalog.json` through
  the committed strict `CourseCatalog`, selects by ID, validates the source
  hash/schema/course/revision through that loader, and checks parsed and baked
  identity again. There is no Riviera fallback.
- Progress and baking share authored 80 m gate stations to keep gates out of the
  eight-car grid approach. The default 100 m generated gate made Alpine
  Switchback fail `CourseProgress`; this is the same deterministic policy
  already used by `tools/course_content_lab/validate_course_content_lab.gd`.
- Ownership records course display name, source SHA-256, ID, revision and scene
  digest. Finish and unfinished results use the selected display name.
- The course remains one `CourseSceneInstance`, one simulation, eight matched
  visual/simulation cars, one current camera and zero collision objects. Baker
  collision proxies are removed before the course enters the tree.

## Focused lab

Command:

```sh
python3 tools/race_world_course_lab/run_validation.py --timeout 120
```

Result: PASS, 272 checks, 0 failed, six course round trips and six negative
controls. Engine: `4.7.2.stable.official.ed1daf0bf`. The runner copies the
candidate to a disposable private stage, verifies source/staged SHA-256 equality,
and uses private TMPDIR/XDG directories while inheriting HOME unchanged. It
invokes no Git command.

Artifacts:
`work/agents/3d4b9dd2-bc1b-41ae-a256-4c7c7534e710/course-selection/`

The coordinator independently reran the focused lab after removing the runner's
private HOME override. `work/agents/race-world-course-coordinator/summary.json`
reports the same 272 passing checks, six course round trips and six negative
controls.

| Course ID | Source SHA-256 | Scene digest |
| --- | --- | --- |
| `course.riviera_run` | `036f23bf8ba8665fd812f7ecdcbc336a5c2206b0088f466c4abc3e7971cc89c3` | `11d55365fde897fb525afa123555d8811d6bc15561b36cb450b49ad444fc7b53` |
| `course.alpine_switchback` | `8f98e704f0a2bc2b7b5871f30405fe71b954bb423d755f57e1b6a40139ea8616` | `22b13749cc89455d9a614134216c5e0f19d1b66b9b2d81470e9233a95c1b214d` |
| `course.emerald_rally` | `ac6c6087bc12fe5bd292659b043a3397925594d0b015c066a016f2f56af18cdc` | `7d8d8b0954f6b9726a442df10335b4ed5f3ad83eb5f73bc4d426b943498833b8` |
| `course.canyon_voltage` | `42fdbc7a6a8658095c80eb756a71156b4b3a919bdf0bbc4d8f6546a244526ff6` | `8a3d7cf6f980b0a1605c2c1fda29c8596913343ba348ee2d0c61b9523f9e0e03` |
| `course.metro_sunset` | `ccf66ee3286da9f63791bda3380646dfccfe42fa77ed3e398bd87ae1c52d705f` | `d7cbf86bce0196d0a03343427578445942d29ba456afa4cb8d961a553285a45e` |
| `course.stormpeak_finale` | `ddb36a903e564592290abdde98aa5ad3de365e2805ce526f5ec01048bafa70ca` | `c3a7f4fec61d91fe1ca3808e939901ca81696bdf6141a45725c7852437f30daa` |

Every course passed checks for menu order/metadata/default, pre-scene ID
publication, source hash, identity/revision, scene digest metadata, one course,
one simulation, eight matched cars, one current camera targeting the human, HUD
presence, zero physics objects, course-specific results text, real menu return,
and no surviving RaceWorld or camera.

Negative controls all passed: unknown ID, missing/empty selection, stale source
hash, missing source, provisional release inclusion, and invalid catalog at
menu entry. Each setup refusal had zero course instances, no simulation, no HUD
and no camera. The invalid-catalog menu had an empty disabled selector, visible
failure status, disabled race entry and no scene change.

## Existing regressions

### RaceWorld

The stock runner first failed because it archives `HEAD` and overlays only
`race_world.gd`; concurrent coordinator work advanced `HEAD`, whose staged
`flow_scene.gd` lacked the new selection field. The old runner was not modified.
The same validators were run from a private snapshot of the current candidate:

```sh
rsync -a --exclude=.git --exclude=.godot --exclude=work \
  --exclude=__pycache__ --exclude='*.pyc' "$ROOT"/ "$STAGE"/
# Private TMPDIR/XDG directories; each command under lockf and timeout.
"$GODOT" --headless --path "$STAGE" --import
"$GODOT" --headless --path "$STAGE" --script res://src/presentation/race_world.gd --check-only
"$GODOT" --headless --path "$STAGE" --script res://tools/race_world_lab/validate_race_world_lab.gd --check-only
"$GODOT" --headless --path "$STAGE" --script res://tools/race_world_lab/negative_controls.gd --check-only
"$GODOT" --headless --path "$STAGE" --script res://tools/race_world_lab/render_smoke.gd --check-only
"$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/race_world_lab/validate_race_world_lab.gd
"$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/race_world_lab/negative_controls.gd
"$GODOT" --path "$STAGE" --rendering-method gl_compatibility --script res://tools/race_world_lab/render_smoke.gd
```

Results: five lab cases, 117 checks, 0 failed; nine negative-control checks, 0
failed; four Compatibility render captures passed on Apple M4 Max. Artifacts:
`work/agents/3d4b9dd2-bc1b-41ae-a256-4c7c7534e710/race-world-regression-current/`.

### Menu entry and render

```sh
ROADSTORM_RACE_ENTRY_ARTIFACTS="$PWD/work/agents/3d4b9dd2-bc1b-41ae-a256-4c7c7534e710/race-entry-regression" \
  sh tools/race_entry_lab/run_validation.sh --timeout 120
```

Result: PASS, 29 headless checks, real menu/RaceWorld/menu flow, unchanged
sentinel profile bytes and mtimes, no surviving camera, three render captures
at 100/125/150%, and the injected hidden-entry defect correctly failed.
Artifacts: `work/agents/3d4b9dd2-bc1b-41ae-a256-4c7c7534e710/race-entry-regression/`.

### Menu profile regression

```sh
sh tools/menu_save_lab/run_validation.sh --timeout 120 \
  --log "$PWD/work/agents/3d4b9dd2-bc1b-41ae-a256-4c7c7534e710/menu-profile-regression.log"
```

Result: PASS, 34 checks, deliberate-failure control exited 1 as expected.

## Post-commit stock regressions

After the candidate was committed as `899675a`, the coordinator reran the stock
runners without the private-stage workaround:

- `tools/race_world_lab/run_validation.sh --timeout 120`: exit 0, source SHA
  `899675a8c10301029f7955cc0af5b9039c9464c4`.
- `tools/race_entry_lab/run_validation.sh --timeout 120`: exit 0, 29 checks,
  three menu renders and the injected hidden-entry defect detected.
- `tools/menu_save_lab/run_validation.sh --timeout 120`: exit 0, 34 checks and
  the expected deliberate failure.

Artifacts are under `work/agents/race-entry-postcommit/`,
`work/agents/race-world-stock-postcommit.log` and
`work/agents/menu-save-postcommit.log`.

## Final input hashes

| Path | SHA-256 |
| --- | --- |
| `content/courses/catalog.json` | `d466326d4ab8a368065d3d976588db1b3e19dce528030966eb430c981cf90ec5` |
| `src/course/course_catalog.gd` | `b77910bf77d399c4e6734f40fc5064c9b39a683aad32490c76e43e364eb9431d` |
| `src/presentation/flow_scene.gd` | `e34c5fae2cc7c28131cbb50a6a00732c50bf3336dea24dc011623efe8e01fb6c` |
| `src/presentation/race_world.gd` | `47130eda7757c82f7c3c3e65d97059556d95cf9580e0ef48642aa46619165bb8` |
| `src/boot/main_menu.gd` | `a9202c8100d2fa21bd8174bc3cf3a9f6ff7bdadd69834f752dca4306e5c9b3f4` |
| `scenes/main_menu.tscn` | `2e3e5046b3c1e6eaeddd46cd565b4757211036b294009b435079fadb1a123580` |
| `tools/race_world_course_lab/run_validation.py` | `724689cac9f616cb19c4b8f10a54c707037d22da83ec8ade1d4c00175456ec8a` |
| `tools/race_world_course_lab/validate_course_selection.gd` | `b89635d8a422402ff449c0369354160ab4fea0912545efc8723d6efda1d25c61` |
| `tools/race_world_course_lab/README.md` | `f01415544097d98c498b5a64047bc85fcbbfd5b2cc5364d83aea1b901fe6aa9f` |

## Limitations

- Headless deterministic checks use synthetic menu signals and the existing lab
  driver. They are not human playtests.
- No Jolt car bodies or driving behavior were added. Physics objects remain zero.
- No final art, audio, saves, rewards, controller support or release claims.
- The six-course lab is headless. Compatibility render evidence covers the
  existing Riviera RaceWorld smoke and menu layouts, not all six courses.
- No Git operation mutated state; no files were staged, committed or pushed.
  Concurrent changes outside the owned paths, including `docs/STATUS.md`, were
  left untouched.
