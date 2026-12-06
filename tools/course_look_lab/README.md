# Course look laboratory

Real-renderer gate for course surface materials, road markings and per-course
environments (`src/course/course_look.gd`, applied by
`src/course/course_scene_instance.gd`). It replaces the near-white,
default-material graybox courses with a limited, per-course palette and proves
the result on actual GL Compatibility captures.

## What is built

- `content/courses/palettes/base_palette.json`
  (`roadstorm.course_base_palette.v1`): the shared material palette. Its
  `max_colors` budget must equal 32 and it holds at most 32 distinct named
  sRGB colours (currently exactly 32).
- `content/courses/palettes/<slug>.json` (`roadstorm.course_look.v1`): one look
  per catalogued course plus `default.json`. Every key in
  `CourseLook.SURFACE_KEYS` (road surfaces, markings, shoulder, terrain, tunnel,
  barrier wall/posts, bridge deck/piers, trees, cliffs, signs) maps to a base
  colour *name*, so material colours cannot leave the 32-colour set. The
  `environment` block (sky, ground, ambient, fog, sun colour/energy/angle,
  shadows, tonemapper, exposure) is lighting and uses hex values. The
  `road_luminance_band` is the authored band the road must render inside; its
  upper bound must be below 0.6. Unknown, missing or malformed keys are refused.
- Road: one shader material per course (plus one for the closure chunk) draws
  inset edge lines, a dashed centre line and a checkered start/finish band at
  station 0 from the strip UVs `(lateral, station)`. Surface ids select asphalt,
  concrete or gravel per fragment; gravel has no markings.
- Shoulder: kerb stripes on the road-side 40 % of each ribbon with a small
  self-illumination term (0.5 of albedo) so the edge stays readable in shadow
  and in tunnels.
- Generator elements: one vertex-colour material per element key. Each vertex
  takes the look colour of its generator surface name (`tree_trunk`,
  `tree_canopy`, `barrier_top`, ...). Meshes are neither split nor rebuilt
  geometrically; only a colour array is added.

## Integration hook (for the RaceWorld owner)

`CourseSceneInstance.instantiate_with_look(description, course_id)` is the
one-call hook. An empty `course_id` uses the `default` palette; a non-empty id
must match `description.course_id` and have a palette document, otherwise the
call is refused (`look_refused`) rather than silently defaulted.

```gdscript
var built := CourseInstance.instantiate_with_look(baked["scene"], course_id)
if not bool(built["ok"]):
	setup_error = "CourseSceneInstance failed: " + str(built["error"])
	return false
_course = built["root"]            # same tree and summary digest as before
# ...existing metadata and StaticBody3D removal...
add_child(_course)
_environment = built["environment"]  # replaces the GrayboxEnvironment block
add_child(_environment)
add_child(built["sun"])              # replaces the hand-made Sun
```

The caller owns `root`, `environment` and `sun`. The scene summary (and so
`race_world_course_scene_digest`) is identical with and without a look. The
root also carries `course_look_palette_id` and `course_look_digest` metadata.
`CourseSceneInstance.instantiate(description)` without a look is unchanged.

## Gate

`capture_course_look.gd` builds each of the six catalogued courses exactly as
RaceWorld does (catalog source, 8 m sampling, RaceWorld's gate stations),
removes collision bodies as RaceWorld does, and renders three pre-declared
stations into a 960x540 SubViewport: `start` (14 m behind the line, looking
across the band), one third and two thirds of the lap. Each view is rendered
twice: shaded, then with flat unshaded class materials (road red, shoulder
green, all else black, black background, no fog) to classify pixels.

| Assertion | Definition | Threshold |
| --- | --- | --- |
| `no_default_material` | visible MeshInstance3D nodes whose `get_active_material()` is null on any surface | 0 per course |
| `bright_fraction_below_limit` | pixels with luma >= 0.97 (Rec. 709 weights over display-encoded sRGB) | < 10 % per capture |
| `road_luma_below_ceiling` | mean luma of road-mask pixels (>= 2000 px) | < 0.6 |
| `road_luma_in_authored_band` | same mean against the look's `road_luminance_band` | inside the band |
| `road_shoulder_deuteranopia_contrast` | Machado et al. (2009) deuteranopia, severity 1.0, on linearised sRGB; ratio of mean relative luminances `(Lmax + 0.05) / (Lmin + 0.05)`, shoulder >= 200 px | >= 3.0 (WCAG 2.x non-text contrast) |
| `pairwise_palette_distance` | mean OKLab distance over 12 signature roles (road asphalt, shoulder verge and kerb, terrain, tree canopy, barrier top and outer, cliff face, sky top and horizon, fog, sun) | >= 0.06 for all 15 pairs (about three times a 0.02 OKLab just-noticeable difference) |

The run also fails unless the renderer is `gl_compatibility` with a real
display server. A mean-image OKLab distance per course pair and draw calls per
view are recorded but not gated. `shaded_render` records the shaded frame's
draw calls, triangles and objects (`draw_calls` is read after the mask frame).

`course_look_checks.gd` (headless) covers the builder and binding contracts:
the 32-colour budget, all seven looks, determinism, environment nodes, 21
builder/binder refusal controls, the palette-distance gate on the documents, and for every
course that the looked tree has the same summary digest, tree, transforms,
metadata, vertex/normal/UV/index arrays and collision faces as the plain tree,
with a material on every mesh instance and vertex colours equal to the look.

## Negative controls

- `--mode=unmaterialed`: the current source instantiated without a look and lit
  with a copy of RaceWorld's graybox environment. It must fail.
- Pre-look build: the runner archives `--control-sha` (default `3e3061f`, the
  last commit before this work), overlays only this lab and runs
  `--mode=look`. The lab finds no `course_look.gd`, records
  `course_look_unavailable`, renders unmaterialed and must fail. The runner
  refuses a control commit that already contains `course_look.gd`.

## Run

```sh
python3 tools/course_look_lab/run_validation.py \
  --artifact-dir work/course_look_lab/artifacts \
  --summary-out work/course_look_lab/summary.json
```

Options: `--source-sha`, `--control-sha`, `--no-overlay` (test the committed
source only), `--lock` (default `work/agents/coordinator/godot-test.lock`),
`--lock-wait`, `--timeout` (per engine run, default 600 s), `--work-root`,
`--keep-scratch`. The runner archives the sources read-only, overlays the
J04-owned paths from the working tree (mirroring deletions), imports each stage
with private HOME/TMPDIR/XDG directories and `.godot` caches, and runs one
engine at a time. Captures open a Godot window. It then re-evaluates every
capture assertion in Python from the raw metrics and the staged palette
documents and requires agreement with the engine's verdicts.

Exit 0: headless checks pass, the failure probe exits 3, the look capture
passes, and both negative controls fail with `no_default_material`,
`pairwise_palette_distance` and `road_luma_in_authored_band` among their
failures. Exit 1: an expectation failed. Exit 2: input, engine, archive, lock or
timeout failure. A full run takes about 4.5 minutes on the reference host.

## Limits

- One host and adapter (Apple M4 Max, macOS, GL Compatibility). Other GPUs and
  drivers may render different values; thresholds were not cross-host checked.
- No current course bakes a sign element, so sign colours are validated as data
  but never rendered.
- Tunnel readability relies on the shoulder self-illumination; there are no
  tunnel lights.
- The palettes are provisional art direction, not M5/M7 visual acceptance.
  With LOD visibility ranges the individual-instance path renders about
  390-820 draw calls per view here (523-1590 before); see
  `docs/evidence/lod-visibility-20261206.md`.
- RaceWorld does not call the hook yet; until it does, the game still shows the
  graybox look.
