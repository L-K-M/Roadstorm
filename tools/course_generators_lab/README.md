# Course generators laboratory

This directory is the standalone validation laboratory for the bounded M2.4
terrain, tunnel and barrier generator slice. It checks the pure generators in
`src/course/generators/**` against the committed Riviera Run route as the
primary input plus two original open fixtures. It proves plain mesh and
scenery data: vertex and triangle counts, bounds, LOD reduction, tunnel caps
and barrier spacing. It builds no scene, runs no physics, uses no clock or RNG,
writes no course file, and does not modify the road pipeline.

This is provisional M2.4 generator work. It implements the terrain, tunnel and
barrier generators and a shared instancing/LOD descriptor only. It does not
implement trees, cliffs, signs, bridges, road mesh baking, collision, materials,
scene nodes, gates, grid, sectors, AI hints, minimap, course-quality gates or
drivability, and it does not claim M2.4 or milestone acceptance.

## Files

| File | Role |
| --- | --- |
| `fixtures/course_generators_open_straight.json` | original 40 m open straight, no tunnel |
| `fixtures/course_generators_open_tunnel.json` | original 120 m open straight with a tagged 60 m tunnel section |
| `course_generators_checks.gd` | Riviera, open, tunnel-cap, negative-control and determinism checks |
| `validate_course_generators_lab.gd` | headless `SceneTree` validator entry point |
| `failure_probe.gd` | deliberate failing-check control; exits 3 when detection works |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Source dependencies

The generators consume an already validated
`RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`), open or
closed. The laboratory builds it through the committed pipeline:

```gdscript
RoadSourceDocument.parse_json(text) -> RoadArcSampler.build_uniform_table(doc, 2.0)
    -> RoadTransportFrame.build_closed_frame_table(table)   # Riviera
    -> RoadTransportFrame.build_open_frame_table(table)     # open fixtures
```

The primary input is `content/courses/riviera_run.json` (closed, 18 knots,
about 3600 m, one authored tunnel section). The open fixtures are original lab
data. The generators re-check the public frame contract defensively and refuse
a non-table, a schema/header mismatch, a missing or nonfinite frame field,
non-unit or non-right-handed axes, a nonpositive width, nonmonotonic stations,
or a closed seam that does not coincide in position, tangent and width within
the transport slice's documented tolerances.

## Generator API

All three generators are `RefCounted` utility classes with one static entry
point. On success each returns `{ok:true, code:0, code_name:"none", error:"",
diagnostic:<summary>, <result_key>:<result object>}`. On failure each returns a
stable `code`, `code_name`, readable `error`, machine-readable `diagnostic` and
the result key set to `null`, with no partial mesh.

```gdscript
CourseTerrainGenerator.generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary
CourseTunnelGenerator.generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary
CourseBarrierGenerator.generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary
```

Shared refusal codes: `bad_table`, `table_inconsistent`, `bad_frame`,
`nonmonotonic_stations`, `tiny_interval`, `bad_frame_axes`, `bad_width`,
`bad_id`, `nonfinite_derived_state`, `closed_seam_mismatch`, `bad_options`,
`degenerate_geometry`.

### Terrain

`CourseTerrainGenerator` sweeps a lateral cross-section along the transported
frames. The ribbon spans `-(half_width + margin_m)` to
`+(half_width + margin_m)` in each frame's right direction, and every vertex is
placed at `position + right * offset - up * sink_m`. The documented margin
(`margin_m`, default 24 m) is the ground beyond the road edge; `sink_m`
(default 0.08 m) keeps the ribbon just below the driving surface. The medium
level uses every unique frame row and `medium_cross_section_count` (default 7)
lateral samples; the low level uses every `low_frame_stride`-th (default 4)
unique row, always including the final row, and
`low_cross_section_count` (default 3) samples. A closed table is laid out as a
cycle of its unique rows (the seam pair minus the duplicate seam-end row).

### Tunnel

`CourseTunnelGenerator` finds maximal contiguous ranges of frames tagged as
tunnel and sweeps a hollow half-cylinder shell over each range. A frame is
tagged when its `section_id` is in the explicit `tunnel_section_ids` option or,
when that option is empty, when a case-insensitive `tunnel` substring appears in
its `section_id` or `surface_id`. Riviera's `riviera.12_cliff_tunnel` matches.
A run of fewer than two frames is refused as `degenerate_geometry`; a range
that crosses a closed seam is represented as two capped shells rather than one
cyclic shell, so every shell keeps its caps.

The shell cross-section uses inner radius `width_m/2 + wall_clearance_m`
(default 1 m) and outer radius `inner + wall_thickness_m` (default 0.6 m),
sampled into `arch_segments` (default 12) panels from the right springline at
road level to the left springline. It emits an interior surface facing the
road centre, an exterior surface, two springline lips, a flat annular entrance
cap facing `-forward` and a flat annular exit cap facing `+forward`. The shell
follows the frame elevation, grade and bank. When no frame is tagged, the
generator succeeds with `tunnel.element == null` and `run_count == 0`.

### Barrier

`CourseBarrierGenerator` sweeps a low rectangular wall along both road edges
and emits a second element for the posts. The barrier centreline sits at
`width_m/2 + edge_offset_m` (default 1 m) from the frame origin in the frame's
right direction. The wall is `wall_width_m` (default 0.4 m) by
`wall_height_m` (default 0.9 m) and sits on the frame elevation; its medium
level uses every unique row and its low level uses the strided row subset. The
posts are `post_width_m` (default 0.3 m) by `post_height_m` (default 1.05 m)
boxes placed at exact multiples of `post_spacing_m` (default 6 m) from `s=0`.
A closed table excludes the station at `total_length_m` because it coincides
with `s=0`; an open table includes it when it lands exactly on the final
station. Each post pose is interpolated between the bracketing frame rows and
re-orthonormalized, so the centreline spacing is the requested spacing rather
than a frame-quantized approximation.

### Shared instancing/LOD descriptor

`CourseGeneratorElement` is the shared descriptor. It carries an ordered LOD
set (`lod(0)` is the most detailed), strictly increasing switch distances whose
last entry is the maximum draw distance, and a list of instance dictionaries
with a `Transform3D` and an integer `variation`. `bounds_for_lod(level)` is the
exact world-space union of the mesh vertices transformed by every instance. The
terrain and barrier wall elements use one identity instance and two LOD levels;
the barrier posts element uses one post mesh and one instance transform per
post. `CourseGeneratorMesh` is plain triangle data (vertices, normals, UVs,
indices and per-vertex surface ids) with no `ArrayMesh`, `Resource`, `Node` or
scene dependency. Godot renders a clockwise triangle as the front face, so the
builder orients every quad so the stored outward normal is the front-face side.

## Validation coverage

The validator runs 5 cases and 1575 checks in one pinned-engine cohort:

- `riviera_closed_primary`: 1184 checks. Riviera closed frame table; terrain
  medium/low exact counts, bounds, LOD reduction, per-sample elevation and
  winding; one tunnel run with interior/exterior/springline/entrance/exit
  surfaces, cap planes and normals and inward interior normals; barrier wall
  and post counts, fixed post spacing, post placement on both barrier lines,
  wall bounds, inner/outer face normal directions; deterministic rebuild
  checksums.
- `open_straight`: 123 checks. Open terrain and barrier counts and bounds, LOD
  reduction, elevation and winding, seven post stations, and a null tunnel
  element with zero runs.
- `open_tunnel_caps`: 151 checks. The tagged 60 m open tunnel run, its section
  ids and stations, entrance and exit cap planes and normals, and inward
  interior normals.
- `negative_controls`: 93 checks. Null tables; unknown, negative, zero and
  inconsistent options; missing, nonfinite, degenerate-axis, zero-width,
  nonmonotonic and empty-id frames; a broken closed seam; a single-frame tunnel
  run; and the mesh container's own refusal of empty or out-of-range data.
- `determinism_and_copy_safety`: 24 checks. Repeated builds serialize
  identically, returned vertex and instance copies cannot rewrite a stored
  element, and mutating a local frame copy cannot change a later generation.

The deliberate failure probe prints `COURSE_GENERATORS_FAILURE_PROBE` with one
real negative control and one intentional failure, then exits the distinctive
rc 3. A zero exit would mean failing checks are not detectable.

Measured Riviera artifact counts at 2 m sampling (1802 frames, 1801 unique
rows):

| Artifact | Vertices | Triangles |
| --- | --- | --- |
| terrain medium | 12607 | 21612 |
| terrain low | 1353 | 1804 |
| tunnel shell (240-frame run) | 6292 | 12476 |
| barrier wall medium | 21612 | 21612 |
| barrier post mesh | 8 | 10 |

The barrier places 601 stations (1202 instances) on the 3600.027 m loop. The
open straight fixture produces 147/240 terrain medium vertices/triangles, 18/20
low, and 7 post stations; the open tunnel fixture produces 427/720 terrain
medium vertices/triangles and an 858/1608 tunnel shell.

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/course_generators_lab/run_validation.sh \
  --project . --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_generators_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/agents/m24-course-generators-longcat-20261130/validator.log \
  --summary-out work/agents/m24-course-generators-longcat-20261130/summary.json \
  --evidence-out work/agents/m24-course-generators-longcat-20261130/evidence.txt
```

Without `--source-sha`, the runner freezes the selected checkout's current
committed `HEAD`, so a normal run validates the generators you actually have
rather than a stale hard-coded revision. `--source-sha COMMIT` (or
`ROADSTORM_COURSE_GENERATORS_SOURCE_SHA`) pins an exact historical candidate.
The resolved source SHA, `project_head_sha`, `source_sha_source`
(`project_head` or `explicit`) and the archive SHA-256 are recorded in the
evidence.

The private stage defaults to the ignored `work/course_generators_lab`
directory; `--work-root`, when supplied, must still resolve under the
repository's ignored `work/` tree. A normal run removes its scratch directory
and only reports PASS when that removal verified successfully. `--keep-scratch`
preserves the frozen stage, logs and private cache.

The runner:

- exports a plain frozen `git archive` source tree without mutating Git;
- overlays only `src/course/generators/**` and `tools/course_generators_lab/**`
  from the selected checkout;
- records the source SHA, archive SHA-256, per-file overlay SHA-256 values and
  the combined overlay-manifest SHA-256, and verifies staged overlay hashes
  match the source overlay;
- uses private `HOME`, `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and
  `XDG_DATA_HOME` directories and never writes the live checkout's `.godot/`;
- verifies the engine prints the publisher-pinned
  `4.7.2.stable.official.ed1daf0bf`;
- serializes the bounded version/import/validator/probe sequence on the shared
  coordinator lock, closing the lock fd in every child and watchdog;
- bounds every engine call with `timeout -k 5` and stops only the exact
  recorded Godot child PID at the outer timeout, failing rather than passing;
- verifies the validator schema, case counts, per-case passes and zero failed
  checks, then requires the probe's distinctive rc 3 and `pass:false`;
- removes the scratch directory and verifies the removal before PASS.

## Output contract and exit codes

The validator prints one `COURSE_GENERATORS_LAB_CASE` line per case, then
`COURSE_GENERATORS_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON
(`roadstorm.course_generators_lab.summary.v1`) is copied to that path when
validation passes. The probe prints `COURSE_GENERATORS_FAILURE_PROBE`
(`roadstorm.course_generators_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, the summary and case gates held with zero failed
  checks, the failure probe exited rc 3 with `pass:false`, and scratch cleanup
  verified (or `--keep-scratch` was given);
- `1`: a validation, summary, probe or cleanup gate failed, or a child had to
  be stopped at the timeout;
- `2`: unsafe arguments, missing tools, an unusable engine, an engine-version
  mismatch, or an archive/overlay failure.

## Limits

This laboratory evaluates plain generator data only. It does not build scene
nodes, materials, collision or `ArrayMesh` resources, and it does not measure
rendered appearance, performance, collision response, scenery placement,
clearance, intersections, overpasses, gates, grid space, safe anchors,
recovery legality, course-quality or drivability. Trees, cliffs, signs and
bridges are separate M2.4 work. The fixtures are original lab data; Riviera Run
is the committed graybox route, not final art.
