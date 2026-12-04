# Metro Sunset and Stormpeak Finale landmarks

Metro has a container harbour with a stationary cargo ship, a
suspension bridge and a sunset skyline. Stormpeak has a dam and three
spillways, the tunnel exit portal, a storm vista, the turbine ridge and
the summit silhouettes. The additions are original visual geometry
built at the existing authored scenery anchors.

Pinned Godot 4.7.2 verified the real Practice scenes and detached
canonical rebuilds. The tests checked the landmark footprints, road,
gates and start grid. Metro passed 42 checks with three meshes,
3,372 triangles and 21 material surfaces. Stormpeak passed 52 checks
with five meshes, 2,544 triangles and 20 material surfaces. The sampled
road and shoulder envelopes clear the Metro bridge by 12.274 m and the
Stormpeak portal by 9.096 m. Deliberate reductions of both overhead
clearances refused scene setup with the specified clearance error.

The Apple M4 Max Compatibility captures were reviewed at 1280 × 720.
The road-facing Metro bridge now shows both cable curves. The Stormpeak
captures show the dam on approach, the tunnel opening, and the storm
and turbine silhouettes after the tunnel. Summit colors were then
consolidated into two materials. Riviera, Alpine, Emerald and Canyon
passed their 25, 26, 33 and 33 adjacent assertions. The existing Riviera
lab emitted a headless audio-object warning at exit.

This checks the static landmarks in one viewport. The Metro cargo ship,
Stormpeak spillways and rotor animation, spectacle audio, LODs and
four-view performance remain to be verified.
