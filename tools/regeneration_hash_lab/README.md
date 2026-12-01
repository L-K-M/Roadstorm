# Canonical regeneration hash laboratory

M2.1 bounded verification. The lab freezes the committed source, runs Riviera
route generation, `CourseSceneBaker`, `CourseSceneInstance`, all committed
generator outputs and `CourseClearance` in two independent private stages, then
compares normalized SHA-256 hashes. A third independent stage deliberately
changes the first Riviera knot width from 16 m to 17 m and must change the
hashes.

This is not M2.1 acceptance. It covers same-host regeneration only, not the
remaining spline/mesh/collision feature conditions or cross-host semantics.

## Run

From the repository root with Python 3 and the publisher-pinned Godot editor:

```sh
python3 tools/regeneration_hash_lab/run_validation.py \
  --summary-out work/agents/c8d67f6e-4e0d-4cd2-b2d2-3c8ffe1fd1df/summary.json
```

`--godot`, `--project`, `--lock`, `--work-root`, `--source-sha` and `--timeout`
are available; see `--help`. The default source is current committed `HEAD`.
Only `tools/regeneration_hash_lab/**` is overlaid from the working checkout into
the frozen `git archive`; product code and the recipe are committed inputs.
Git commands are read-only. Scratch lives under the checkout's ignored `work/`
tree and is removed before PASS. `--keep-scratch` retains artifacts and logs.

The runner holds `work/agents/coordinator/godot-test.lock` with a nonblocking
`flock` for the whole engine sequence. Each import and collection is bounded by
`--timeout` (default 300 seconds), with process-group termination on timeout.
Every stage gets a distinct `HOME`, `TMPDIR`, XDG cache/config/data directory,
`.godot` import cache and artifact file. The live checkout's cache is untouched.
The engine must print exactly `4.7.2.stable.official.ed1daf0bf`.

## Output and normalization

The summary schema is `roadstorm.regeneration_hash_lab.summary.v1`. It records:

- committed project HEAD and frozen source revision;
- source archive SHA-256 and the owned overlay file hashes/manifest;
- Riviera course SHA-256 and the mutated course SHA-256;
- engine version, host OS/architecture and all generation options;
- 15 normalized SHA-256 values for each independent stage;
- mutation changed-artifact list and mutated-stage hashes;
- 35 named gates, check failures, cleanup status and remaining limitations.

`collect.gd` emits plain data. `run_validation.py` canonicalizes it as UTF-8 JSON
with recursively sorted object keys, preserved array order, no insignificant
whitespace, finite floats only, rounding to six decimal places and negative zero
mapped to positive zero. SHA-256 is over those canonical bytes. This deliberately
does not hash Godot object IDs, resource paths, import-cache data or scratch paths.

The 15 artifacts are route frames, scene description, instantiated built tree,
road-strip bake, clearance summary and ten generator elements: shoulder, terrain,
tunnel, barrier wall, barrier posts, bridge deck, bridge piers, tree, cliff and
sign. The built-tree digest includes node classes/names/transforms/visibility,
metadata, child order, all mesh arrays and concave collision faces. Generator
digests include every LOD's vertices, normals, UVs, indices, surface IDs, LOD
metadata and instance transforms. Clearance includes its complete check records,
not just the pass bit.

The mutation gate requires the route, scene description, built tree and strip
bake hashes to change, plus at least one generator-element hash. The observed
probe changes five generator elements. Some unaffected elements legitimately
retain the same hash.

## Cross-host tolerance

Non-normative note: float32 geometry may differ across hosts. The normalized
equality result applies to independent stages on the host that ran this lab. It
does not claim bit-identical cross-host output and does not ratify a cross-host
tolerance. Cross-host semantic tolerances remain a separate M2.1 condition.

## Exit codes

- `0`: all 35 gates pass, including the mutation probe; summary written.
- `1`: one or more gates fail; summary written when stage collection completes.
- `2`: setup, engine, archive, collection, timeout or output failure.
