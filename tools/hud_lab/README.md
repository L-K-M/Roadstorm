# M1.5 speed and drift HUD laboratory

`src/presentation/speed_hud.gd` is a presentation-only `SpeedHud` `Control`
for one eventual local player slot, plus `scenes/ui/speed_hud.tscn`. This
directory contains its headless Godot 4.7.2 validation entry point and bounded
isolated runner. The component is an M1.5 slice, not an integrated race HUD.

## Files

| Path | Role |
| --- | --- |
| `src/presentation/speed_hud.gd` | owned component: speed readout, committed gear indication, independent reverse travel text, five-phase drift cue, qualifying flag forwarding, per-slot scale |
| `scenes/ui/speed_hud.tscn` | standalone scene: panel, labels and owned script |
| `tools/hud_lab/validate_speed_hud.gd` | headless `SceneTree` validation entry point |
| `tools/hud_lab/render_speed_hud_proof.gd` | deterministic graphical capture of the actual scene at 100%, 125% and 150% |
| `tools/hud_lab/run_validation.sh` | pinned-engine wrapper that stages an isolated copy, imports resources, bounds every Godot run, and runs the pass plus deliberate-failure cases |

## Component behaviour

Call `update(state, cue, units)` once per display refresh with a committed
`CarState`, a small `DriftCue` telemetry record (`phase`, `qualifying`,
`slip_deg`) and `SpeedUnit.KM_H` or `SpeedUnit.MPH`. Validation happens before
any widget mutation, so nonfinite state/telemetry, a null record, or an invalid
phase/unit, or a committed `gear_index` outside `-1`/`1..8`, returns false and
leaves the previous display untouched. The numeral is the absolute road-plane
speed converted from m/s; `REVERSE` appears from a small forward-component
deadband and is independent of the gear text. Gear is sourced only from the
committed mirror: `R` for `-1` and `1`..`8` forward, so backward rolling in a
forward gear still shows that gear beside `REVERSE`, while `R` can appear while
stationary and the HUD never infers a shift from speed. Drift text distinguishes
grip, entry, sustained, recovery and airborne, and slip degrees are shown for
the three contact phases. Color and shape duplicate the text cue; no score, points or
reward wording exists. `QUALIFYING DRIFT` forwards the supplier's eligibility
flag only during a sustained drift, so airborne never claims qualification.

The scene instantiates once per player viewport; there is no autoload or global
state. Labels are created once and only their text/visibility changes per
update. All positions, sizes, font sizes and colors are provisional authored
values subject to visual/contrast review; the base layout targets a 960x540
panel (40 px numerals, 32 px gear, 20-22 px labels) and `set_hud_scale()`
scales it. Every label explicitly references the committed
`assets/fonts/roadstorm_ui.ttf`; startup disables system fallback and clears
fallback fonts on that resource. The validator checks the direct font binding,
fallback state, required character resolution, label bounds, representative
text fit, minimum sizes and non-overlap at 100%, 125% and 150%. Required HUD
characters include the runtime drift degree sign, so a font that lacks it
fails loudly even when the separate lexical font-coverage check passes.

Unimplemented seams, explicitly not claimed: race/panel integration,
split-screen cost, localization, accessibility settings beyond redundant text,
art, audio, controller input and M1.5/M1/M5 acceptance.

## Run

From the repository root, with the pinned Godot 4.7.2 binary:

```sh
mkdir -p work/agents/<job-id>/scratch-hud-lab work/agents/<job-id>/logs
tools/hud_lab/run_validation.sh \
    --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
    --private-dir work/agents/<job-id>/scratch-hud-lab/private \
    --log work/agents/<job-id>/logs/hud-lab-run.log \
    --timeout 120
```

The runner checks the engine against `tools/toolchain/pin/engine.txt`, stages a
fresh private copy (excluding `.git`, `.godot`, `work` and Python caches),
redirects XDG/TMP caches into scratch, then runs, all under `timeout`:

1. `godot --headless --path <private> --import`;
2. `godot --headless --fixed-fps 60 --path <private> --script res://tools/hud_lab/validate_speed_hud.gd` (pass case);
3. the same script with `-- --expect-failure` (deliberate-failure proof).

It fails if any invocation logs `SCRIPT ERROR`, `Parse Error`, `ERROR:` or
`USER ERROR:`, if `CHECKS_TOTAL` is absent, if the pass case exits nonzero or
reports failures, or if the deliberate-failure case exits zero without
reporting a failure. An explicit `--private-dir` is create-only and refused if
it already exists; its parent must already exist. Omit it for an auto-cleaned
temporary copy. Direct invocation after an import is also possible:

```sh
godot --headless --fixed-fps 60 --path <isolated-project> \
    --script res://tools/hud_lab/validate_speed_hud.gd
```

Exit code 0 means every check passed; exit 1 means at least one check failed;
exit 2 means the runner refused unsafe input or could not execute the pinned
engine. The validator prints one machine-readable `HUD_RESULT <json>` line and
`CHECKS_TOTAL=<n> CHECKS_FAILED=<n>`.

After staging and importing an isolated project, capture the actual scene with
the pinned graphical engine. Keep the output under ignored `work/`:

```sh
env HOME="$PWD/work/agents/<job-id>/render-home" \
  TMPDIR="$PWD/work/agents/<job-id>/render-tmp" \
  XDG_CACHE_HOME="$PWD/work/agents/<job-id>/render-cache" \
  XDG_CONFIG_HOME="$PWD/work/agents/<job-id>/render-config" \
  XDG_DATA_HOME="$PWD/work/agents/<job-id>/render-data" \
  timeout 120 work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --path work/agents/<job-id>/scratch-hud-lab/private \
  --script res://tools/hud_lab/render_speed_hud_proof.gd -- \
  --output-dir="$PWD/work/agents/<job-id>/speed-hud-proof"
```

The proof uses one `SubViewport`, a representative public `update()` state with
all labels visible, and `RenderingServer.frame_post_draw` before each capture.
It writes three 960x540 PNGs and `speed-hud-proof.json` with source, font and
capture hashes. It does not claim visual approval.

## Scope limits

- The normal validator uses headless dummy display/audio drivers: no rendering,
  visual readability, contrast or device/controller verification.
- The separate proof is static rendered evidence, not a performance or
  readability measurement.
- No `SubViewport` attachment, split-screen exercise or four-player
  performance claim.
- No integrated race wiring, audio, localization or settings persistence.
- Provisional sizing/color choices are documented in the component and were
  checked structurally at 960x540 and 100%/125%/150% scale.
- No M5.5, M1.5 or full M1 acceptance claim; the coordinator integrates and
  judges the component.
