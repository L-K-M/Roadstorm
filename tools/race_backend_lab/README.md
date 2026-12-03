# J24 static-world motion laboratory

Run `tools/race_backend_lab/run_validation.sh` with the working directory set to
an isolated archive of the frozen source plus this overlay. Set `GODOT_BIN` to
the pinned engine. The runner imports with private cache/temp directories,
runs the headless Jolt cases, rejects engine errors and missing pass summaries,
then runs the canonical resource scan. `J24_CACHE_DIR` and `J24_TMP_DIR` may
override the private directories, which default beside the isolated project.

The driver accepts `--fail-case=<id>` after its script path. That mode must exit
1 and print `deliberate failure control`; it is not a passing validation run.

`MotionQueryProbe` is a typed `CarContactWorldProbe` implementation. It delegates
to an idle `RaceWorldPhysics.Session.query()` and supplies the planned safe
fraction and wall normal to `CarCarResolver`. The coordinator still owns pair
response and any subsequent correction planning.
