# Car livery lab

The lab imports the nine real starter OBJ meshes (three cars with three LODs
each). It checks their exact surface names and source hashes, paints multiple
instances at every LOD, and exercises all four paint choices on each LOD0.
The body material belongs to the painted mesh instance. Glass, trim, tires
and the original resource retain their material bindings. Refused requests
leave the instance intact.

```sh
tools/car_livery_lab/run_validation.sh --godot /path/to/godot --project .
```

The runner requires the pinned Godot and uses a private import cache. Its
deliberate refusal probe exits 3.

The authored-color test compares each paint against the active asphalt,
concrete and gravel bindings of the six course looks. It uses linearized
sRGB relative luminance and a 3:1 threshold. Sunset lighting, specular
reflections and other rendered effects also affect in-game contrast and are
outside that calculation.

The player-cadence lab exercises the live race binding, including distinct
paint choices for identical rival models and the minimap's committed standings.
