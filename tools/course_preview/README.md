# Course preview laboratory

Bounded, deterministic preview tooling for the M2.6 slice. It consumes a
transported `RoadTransportFrame.FrameTable` (open or closed) and its
`RoadStripBaker` strip bake and produces:

- a flythrough camera path as data, plus a headless software renderer that
  writes a bounded set of PNG frames and a contact sheet;
- a top-down minimap as data and PNG, with checkpoint gate marks;
- a bounded car turntable pose sequence as data (the car mesh is later
  content);
- an asset-manifest fragment describing the generated artifacts and their
  source hashes.

This is provisional preview/minimap work. It does not claim M2.6 acceptance.
The full flythrough review and manifest integration are separate. It builds no
shipped car mesh, material, paint or lighting; it does not run physics, time a
race, integrate with the scene tree or certify drivability.

## Files

| File | Role |
| --- | --- |
| `course_preview_util.gd` | shared deterministic helpers: JSON, SHA-256, image writing, frame orthonormalization |
| `course_preview_sampling.gd` | deterministic pose interpolation over a frame table |
| `course_preview_flythrough.gd` | `CoursePreviewFlythrough.build_path()` camera path data |
| `course_preview_minimap.gd` | `CoursePreviewMinimap.build_minimap()` plan-view centreline and gate data |
| `course_preview_turntable.gd` | `CoursePreviewTurntable.build_turntable()` bounded yaw pose sequence |
| `course_preview_raster.gd` | deterministic software rasterizer, contact sheet and minimap PNG |
| `course_preview_manifest.gd` | `CoursePreviewManifest.build_fragment()` artifact/source hash fragment |
| `course_preview_lab_data.gd` | loads the committed fixtures and builds the real arc/frame/bake/progress inputs |
| `course_preview_generator.gd` | writes the bounded artifact set into an output directory |
| `course_preview_checks.gd` | independent checks over the generated data, PNG bytes, manifest and refusals |
| `validate_course_preview.gd` | headless `SceneTree` entry point |
| `failure_probe.gd` | deliberate failing-check control; exits the distinctive rc 3 |
| `fixtures/preview_car_placeholder.json` | original laboratory placeholder car dimensions |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Inputs and dependencies

The preview components consume only the public frame table, strip bake and
course-progress results. The lab builds those inputs from the committed
original road-source fixtures in `tools/road_frame_lab/fixtures/` through the
existing read-only pipeline:

```text
RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame
    -> RoadStripBaker -> CourseProgress
```

`src/course/road_transport_frame.gd`, `src/course/road_strip_baker.gd`,
`src/course/course_progress.gd`, `src/course/road_arc_sampler.gd` and
`src/course/road_source.gd` are read-only dependencies. This directory never
modifies them.

The renderer is a flat-shaded, z-buffered software rasterizer. Godot's
`--headless` mode has no rasterizing renderer, so the tooling draws the strip
triangles into `Image` buffers itself and writes PNG through Godot's
`Image.save_png`. There is no anti-aliasing, texture, engine renderer, scene
tree or physics in the preview path.

## Flythrough path

`CoursePreviewFlythrough.build_path(table, options)` samples uniform stations
from `0` to `total_length_m` inclusive. Open tables clamp at their endpoints;
closed tables wrap by station. Each pose interpolates the transported frame
at its station and looks at the road point `look_ahead_m` ahead, raised by
`look_height_m`. The camera position is the road centreline plus road `up`
times `camera_height_m` plus road `right` times `lateral_offset_m`. The camera
basis is right-handed with columns `(right, up, -forward)`.

Options: `pose_count` (default 64, 2..256), `camera_height_m` (3),
`look_ahead_m` (12), `look_height_m` (0.5), `fov_deg` (60),
`aspect_ratio` (16/9), `lateral_offset_m` (0), `smoothing_passes` (0..4).

## Minimap

`CoursePreviewMinimap.build_minimap(table, progress, options)` projects the
centreline orthographically: `image_x = offset_x + (x - min_x) * scale` and
`image_y = offset_y + (max_z - z) * scale`, so world `-Z` (road forward) points
up the image. The uniform scale fits the centreline bounds inside the pixel
margin. Each gate from `CourseProgress` is drawn as a tick through its
centreline point, perpendicular to the road in world XZ; the seam gate uses the
start colour.

Options: `image_width` (512), `image_height` (512), `margin_px` (24),
`point_count` (256), `line_width_px` (3), `gate_tick_length_px` (14), and the
four colours.

## Turntable

`CoursePreviewTurntable.build_turntable(definition, options)` consumes a plain
car definition (`car_id`, `revision`, `length_m`, `width_m`, `height_m`, optional
`wheelbase_m`). It emits a bounded yaw sequence about local `+Y` with a fixed
front three-quarter preview camera. The framing radius is half the diagonal of
the declared length/width; the default camera distance is
`max(6 m, 2.5 * max(length, width))`. The car mesh itself is later content, so
no mesh is loaded or rendered.

Options: `yaw_step_deg` (15), `pose_count` (0 = auto), `camera_height_m`
(1.2), `camera_distance_m` (0 = auto), `camera_elevation_deg` (12),
`target_height_m` (0 = half height), `fov_deg` (45).

## Renderer

`CoursePreviewRaster.render_flythrough(bake, path, options)` flattens every
strip-bake chunk's triangles, checks the bounded triangle budget, selects at
most `max_frames` evenly spaced poses and rasterizes each into a 640x360
`Image`. Triangles crossing the near plane are skipped, not clipped. Frames
are shaded by a fixed light direction with ambient plus diffuse terms.

`render_contact_sheet(frames, options)` lays the frames out in a grid.
`render_minimap_image(minimap, options)` draws the polyline and gate ticks.

## Manifest fragment

`CoursePreviewManifest.build_fragment(...)` hashes every written artifact and
every source file from disk and emits `roadstorm.course_preview_manifest_fragment.v1`.
Artifact and frame-table source paths are stored relative to the fragment
(`base_dir` is `.`); `res://` and absolute paths are stored as-is, so the
fragment is byte-identical wherever the artifact directory is copied. It
follows the field groups of `provenance/MANIFEST_CONTRACT.md` without claiming
shipped rights or release review. The fragment records the generator, engine
version, reproducibility class, source paths and hashes, artifact paths, kinds,
byte counts, dimensions and per-artifact source hashes, plus explicit
limitations. It is a development preview record, not `assets/manifest.json`.

## Validation coverage

The headless validator generates the artifact set, then independently verifies
it. One pinned-engine run reports **12 cases / 767 checks / 0 failed**:

- `generation_and_files`: 35 files, per-file SHA-256, positive counts;
- `open_straight_flythrough_path`: 32 poses, monotonic stations, camera height,
  look-ahead, right-handed basis, exact exported bytes;
- `open_banked_bend_flythrough_path`: authored bank tilts road up;
- `closed_rounded_flythrough_path`: seam closure and forward continuity;
- `minimap_data`: bounds, point count, ordered gates, non-zero ticks, exact
  exported bytes;
- `minimap_png`: dimensions, non-blank, byte-deterministic PNG;
- `flythrough_frames`: 6 frames per case, dimensions, non-blank, byte-deterministic;
- `contact_sheets`: 960x360 grid, non-blank, byte-deterministic;
- `turntable`: 24 monotonic yaw poses, framing radius, custom pose count;
- `manifest_fragment`: 34 artifacts, source and artifact hashes recomputed;
- `invalid_input_refusals`: wrong types, unknown options, course mismatch,
  missing artifact;
- `determinism_repeat`: a second full generation into a scratch directory
  matches every artifact byte, including the manifest fragment.

`failure_probe.gd` runs one real refusal and one deliberate failure, prints
`COURSE_PREVIEW_FAILURE_PROBE` with `pass:false`, and exits rc 3.

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/course_preview/run_validation.sh \
  --project . \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_preview \
  --out-dir work/course_preview/out \
  --artifacts-out work/course_preview/artifacts \
  --lock-wait 300 --outer-timeout 180 \
  --log work/course_preview/validator.log \
  --summary-out work/course_preview/summary.json \
  --evidence-out work/course_preview/evidence.txt \
  --keep-scratch
```

`--out-dir` and `--artifacts-out` must resolve under the ignored `work/` tree.
`--artifacts-out` receives a verbatim copy whose hashes the runner re-checks.
A normal run removes its scratch directory and only reports PASS when that
removal succeeded; `--keep-scratch` preserves the frozen stage, logs and private
cache.

The runner exports a plain frozen `git archive` of the current committed `HEAD`
(or `--source-sha`), overlays only `tools/course_preview/**`, imports that
private copy with private `HOME`/`TMPDIR`/XDG directories, verifies the pinned
engine string, serializes every engine call on the shared lock with
`lockf`, bounds each call with `timeout -k 5`, and never mutates Git.

## Output contract and exit codes

The validator prints one `COURSE_PREVIEW_CASE` line per case, then
`COURSE_PREVIEW_SUMMARY` (`roadstorm.course_preview_lab.summary.v1`) and
`CHECKS_TOTAL=n CHECKS_FAILED=n`. With `--summary-out` it writes the structured
summary when the run passes.

Runner exit codes:

- `0`: import succeeded, all cases and checks passed, the failure probe exited
  rc 3, artifact copies hashed identically, and scratch cleanup verified;
- `1`: a validation, summary, probe, artifact-hash or cleanup gate failed;
- `2`: unsafe arguments, missing tools, an unusable or mismatched engine, or an
  archive/overlay failure.

## Limits

- Development preview data only; no M2.6 acceptance, no full flythrough review
  and no manifest integration into `assets/manifest.json`.
- The software rasterizer is flat-shaded with no anti-aliasing, texture,
  lighting model or engine renderer; it is a geometry/line-readability preview,
  not a visual-quality claim.
- The turntable exports poses only; the car mesh, materials and paints are later
  content.
- The minimap is a plan-view centreline with gate marks; it is not the in-game
  HUD minimap and makes no screen-space claim.
- The manifest fragment stores artifact and frame-table source paths relative
  to itself, so it is byte-identical wherever the artifact directory is copied;
  `res://` and absolute paths are kept as-is.
- The fixtures are original lab data, not the Riviera Run route.
