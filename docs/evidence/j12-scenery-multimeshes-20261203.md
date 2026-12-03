# Spatial scenery instancing

The opt-in course instantiator groups repeated trees, barrier posts and
signs into spatial MultiMeshes. Each group retains the authored
transforms, variation indices, material bindings, mesh LOD definitions
and collision ownership. Only LOD 0 is visible. Existing scene callers
retain their individual-instance path while race performance and visual
comparisons are pending.

On the pinned engine the Riviera validator passed 31,098 headless checks
and 31,099 checks in GL Compatibility on Apple M4 Max. The real renderer
read back all 2,406 instance transforms in 283 groups. It reported two
349,524-byte texture teardown diagnostics. The exact unmodified
`2e735f4` baseline emitted the same two diagnostics in the same test,
with 22,588 checks passed. This verifies transforms and materials.
It provides no frame-time or dynamic LOD evidence.

The candidate and negative-control logs are under
`work/agents/continuation-20261203/j12-scenery-instancing/`.
