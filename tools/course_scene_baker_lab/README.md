# Course scene baker laboratory

This directory is the standalone validation laboratory for the bounded
M2.1/M2.4 course scene baker slice. It checks the pure
`CourseSceneBaker` in `src/course/course_scene_baker.gd` against the committed
Riviera Run graybox route as the primary closed input plus the committed open
straight fixture. It proves a scene description only: named nodes, transforms,
mesh references, LOD levels, instancing descriptors, explicit collision
ownership, progress markers, bounds and deterministic rebuilds. It builds no
scene tree, runs no physics, uses no clock or RNG, writes no course file, and
does not modify the road pipeline.

This is provisional M2.1/M2.4 assembly work. It does not instantiate a scene,
create materials, run collision queries, validate clearance or drivability, and
it does not claim M2.1 or milestone acceptance.

## Files

| File | Role |
| --- | --- |
| `course_scene_baker_checks.gd` | Riviera closed, open straight, negative-control and determinism/copy-safety checks |
| `validate_course_scene_baker_lab.gd` | headless `SceneTree` validator entry point |
| `failure_probe.gd` | deliberate failing-check control; exits 3 when detection works |
| `run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Source dependencies

`CourseSceneBaker` consumes an already validated
`RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`), open or
closed. The laboratory builds it through the committed pipeline:

```gdscript
RoadSourceDocument.parse_json(text) -> RoadArcSampler.build_uniform_table(doc, 2.0)
    -> RoadTransportFrame.build_closed_frame_table(table)   # Riviera
    -> RoadTransportFrame.build_open_frame_table(table)     # open fixture
```

The primary input is `content/courses/riviera_run.json` (closed, 18 knots,
about 3600 m, one authored tunnel section). The open case reuses the committed
`tools/course_generators_lab/fixtures/course_generators_open_straight.json`
fixture. The baker re-checks the public frame contract defensively and calls
the committed `RoadStripBaker`, terrain, tunnel, barrier, bridge, tree, cliff,
sign and `CourseProgress` components once each.

## Scene baker API

`CourseSceneBaker` is a `RefCounted` utility class with one static entry point:

```gdscript
CourseSceneBaker.bake(p_table: Variant, p_options: Variant = {}) -> Dictionary
```

On success it returns `{ok:true, code:0, code_name:"none", error:"",
diagnostic:<scene summary>, scene:SceneDescription}`. On failure it returns a
stable `code`, `code_name`, readable `error`, machine-readable `diagnostic`,
`scene:null` and no partial description.

Options are namespaced dictionaries forwarded unchanged to the committed
components: `strip`, `progress`, `terrain`, `tunnel`, `barrier`, `bridge`,
`tree`, `cliff` and `sign`. `shoulder` accepts `width_m` (default 2.0),
`drop_m` (default 0.05) and `max_draw_distance_m` (default 400.0).
`collision_owners` names the required owner categories; the default is
`road`, `shoulder`, `barrier`, `terrain`. An empty list is refused as
`missing_collision_owner`.

The `SceneDescription` carries:

- `nodes`: named `group`, `mesh` and `marker` nodes with unique names, parent
  links, local transforms, a `mesh_ref`, LOD metadata, an instancing
  descriptor and an explicit `collision` owner/shape reference. Road strip
  chunks are one node per `RoadStripBaker` chunk; generator elements are one
  node per element; grid slots, gates and anchors are marker nodes.
- `collision`: the present owners, the caller's required owner list, the node
  names grouped by owner and the ownership policy. `road` owns the strip chunk
  shapes, `shoulder` the derived ribbon, `barrier` the wall shape and instanced
  post mesh, and `terrain` the terrain ribbon shape. Tunnel shells, bridge
  decks/piers and scenery are visual-only. The shoulder ribbon's stored vertex
  normal is the frame up; under Godot's clockwise front-face convention its
  triangle geometric normal is the negated frame up, so the top is the front
  collision face, matching `RoadStripBaker` and the terrain generator.
- `markers`: the `CourseProgress` start grid, ordered gates, sectors and reset
  anchors, with their transported poses.
- `bounds`: the finite world-space union of the route frames, every referenced
  element's LOD-0 bounds, the strip chunk mesh bounds and marker positions.
- `elements`, `shapes`, `strip_bake`, `progress`, `generator_results`:
  references to the committed component outputs, so an integrator can build
  the tree without re-deriving geometry.
- `digest`: SHA-256 over the canonical JSON form of the description, covering
  the road strip digest, every node, marker, owner, bound, element digest and
  policy.

The baker derives only the shoulder ribbon itself. Every other mesh and
instance transform is the committed generator's output, referenced unchanged.

## Validation coverage

The validator runs 4 cases and 1716 checks in one pinned-engine cohort:

- `riviera_closed_primary`: 1450 checks. Closed Riviera identity, node-tree
  uniqueness and parent links, 57 road chunks with per-chunk vertex/triangle
  and collision counts, the derived shoulder ribbon's exact cross-section,
  surface names, per-triangle cross-product/dot-up front-face winding for both
  ribbons and collision shape, terrain/tunnel/barrier/bridge/tree/cliff
  element counts, LOD metadata and sampled instance transforms against fresh
  generator runs, the 601-station/1202-instance barrier, the 38 gates, 74 reset
  anchors, 8 grid slots and 4 sectors from `CourseProgress`, four collision
  owners with shape references, a road-strip geometry digest, finite bounds
  containing the route, and a deterministic rebuild with an identical digest.
- `open_straight`: 231 checks. The open path's identity, node tree, road
  chunks, terrain, null tunnel, barrier, progress markers, collision ownership,
  both shoulder ribbons' winding agreement, bounds and deterministic rebuild.
- `negative_controls`: 24 checks. A null table, non-dictionary options, an
  unknown option, a non-dictionary namespace, the no-collision control
  (`collision_owners: []` refused as `missing_collision_owner`), an unknown
  owner, a bad terrain option, a zero shoulder width, a bad strip option and a
  bad progress option.
- `determinism_and_copy_safety`: 11 checks. Repeated builds serialize
  identically, mutating a returned node copy leaves the digest unchanged,
  element instance copies cannot rewrite the stored element, and the scene
  references its own committed generator result.

The deliberate failure probe prints `COURSE_SCENE_BAKER_FAILURE_PROBE` with two
real negative controls and one intentional failure, then exits the distinctive
rc 3. A zero exit would mean failing checks are not detectable.

Measured Riviera artifact counts at 2 m sampling (1802 frames, 1801 unique
rows): 57 strip chunks, 7204 shoulder vertices/triangles, 12607/21612 terrain
medium vertices/triangles, one 6292-vertex tunnel shell, 21612/21612 barrier
wall vertices/triangles, 601 post stations (1202 instances), one bridge span
with 47 pier stations, 301 tree stations (602 instances), one cliff span, no
authored signs, 38 gates, 74 reset anchors, 8 grid slots and 4 sectors. The
scene has 197 nodes (66 mesh, 120 marker, 11 group).

## Run

From the repository root, using the publisher-pinned engine and the shared
coordinator lock:

```sh
sh tools/course_scene_baker_lab/run_validation.sh \
  --project . --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_scene_baker_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/agents/m2-course-scene-baker/validator.log \
  --summary-out work/agents/m2-course-scene-baker/summary.json \
  --evidence-out work/agents/m2-course-scene-baker/evidence.txt
```

Without `--source-sha`, the runner freezes the selected checkout's current
committed `HEAD`, so a normal run validates the scene baker you actually have
rather than a stale hard-coded revision. `--source-sha COMMIT` (or
`ROADSTORM_COURSE_SCENE_BAKER_SOURCE_SHA`) pins an exact historical candidate.
The resolved source SHA, `project_head_sha`, `source_sha_source`
(`project_head` or `explicit`) and the archive SHA-256 are recorded in the
evidence.

The private stage defaults to the ignored `work/course_scene_baker_lab`
directory; `--work-root`, when supplied, must still resolve under the
repository's ignored `work/` tree. A normal run removes its scratch directory
and only reports PASS when that removal verified successfully. `--keep-scratch`
preserves the frozen stage, logs and private cache.

The runner:

- exports a plain frozen `git archive` source tree without mutating Git;
- overlays only `src/course/course_scene_baker.gd` and
  `tools/course_scene_baker_lab/**` from the selected checkout;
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

The validator prints one `COURSE_SCENE_BAKER_LAB_CASE` line per case, then
`COURSE_SCENE_BAKER_LAB_SUMMARY` and `CHECKS_TOTAL=n CHECKS_FAILED=n`. With
`--summary-out`, the full summary JSON
(`roadstorm.course_scene_baker_lab.summary.v1`) is copied to that path when
validation passes. The probe prints `COURSE_SCENE_BAKER_FAILURE_PROBE`
(`roadstorm.course_scene_baker_lab.failure_probe.v1`) and exits 3.

Runner exit codes:

- `0`: import succeeded, the summary and case gates held with zero failed
  checks, the failure probe exited rc 3 with `pass:false`, and scratch cleanup
  verified (or `--keep-scratch` was given);
- `1`: a validation, summary, probe or cleanup gate failed, or a child had to
  be stopped at the timeout;
- `2`: unsafe arguments, missing tools, an unusable engine, an engine-version
  mismatch, or an archive/overlay failure.

## Limits

This laboratory evaluates a scene description only. It does not build scene
nodes, materials, collision shapes in a physics server, or `ArrayMesh`
resources, and it does not measure rendered appearance, performance, collision
response, scenery placement, clearance, intersections, overpasses, gates,
grid space, safe-anchor legality, recovery legality, course quality or
drivability. The fixtures are committed lab data; Riviera Run is the committed
graybox route, not final art. The scene baker does not claim M2.1 acceptance.
