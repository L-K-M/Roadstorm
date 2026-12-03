# Coastal Cup car meshes

Trailbox and Longshot use original lofted body meshes with three detail
levels. Trailbox has an upright rally cabin, roof rails and square lamps.
Longshot has a lower, wider profile, a long front deck and a hood scoop.
The race uses their LOD0 meshes. Each car has four body paints.

StepFun 5 Preview via Pi authored the procedural recipes and extended the
generator. The coordinator added paints and verified the race path. The
inputs are the versioned visual recipes and committed handling definitions.
The [asset registry](../../assets/manifest.json) records input provenance,
dimensions, output hashes, exact regeneration and release exclusion.
All fifteen pre-existing starter recipe, material and mesh files kept
their original bytes.

- The pinned Godot mesh lab passed 708 checks, including dimension and
  axle bounds, material slots, normals, winding and LOD budgets. Two
  regenerations matched byte for byte. The intentional failure probe
  exited as expected.
- The livery lab passed 560 checks. Minimum palette contrast against the
  authored road materials was 3.267564:1. The test compares color values.
- The windowed GL witness passed 169 checks on Apple M4 Max. Real menu
  selection used both reward meshes in the four-view race. The captured
  frame showed the cars from ordinary chase cameras with distinct cabin
  and rear profiles. The capture uses simulated input fixtures.
- The asset manifest passed validation including all output hashes.

The software contact sheet and runtime witness are retained under
`work/agents/continuation-20261203/j42-integrator/`. Detachable parts,
damage states, in-motion art review, dynamic LOD selection and the
provider rights disposition remain open.
