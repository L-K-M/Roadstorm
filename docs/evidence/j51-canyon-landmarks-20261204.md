# Canyon Voltage roadside landmarks

Ten road-facing turbines, an elevated freight trestle, and four tapered
mesas add ochre, red rock and electric-teal silhouettes to the course.
The authored stations resolve at 634 m, 2,656 m and 3,856 m through the
canonical 2 m course frames. The three batched meshes total 3,000
triangles and 13 material surfaces.

The real Canyon Practice validator passed 33 checks. The shared bridge
clearance check measures the lowest beam over the road and shoulder
against the recipe's 22 m envelope. A deliberately lowered rail bridge
refused setup. The existing Emerald, Alpine and Riviera suites passed
33, 26 and 25 checks. The Canyon lab also checked existing road bodies,
masks, gates and grid against a detached rebuild.

Eight 1280 × 720 GL Compatibility captures were reviewed on the Apple
M4 Max, including the forward and rearward approaches. The clear
road-forward references were station 454 m for the wind farm, 2,536 m
for the trestle, and 3,536 m for the overlook. The aimed captures check
the turbine silhouette, pier footing and rock layers. The freight cars
and rotors are static in this slice. Animation, audio and moving
four-view performance remain open.

Run the scene check with the pinned engine in a private imported project:

```sh
godot --headless --script res://tools/canyon_landmarks_lab/validate_canyon_landmarks_lab.gd
```
