# DriveLab keyboard presets and tutorial prompts

Base: `6ad09b0`. The DriveLab-backed Tutorial and legacy Practice host read
the validated profile's keyboard preset using the existing keyboard fingerprint
and `BindingPreset` contract.
Missing or unvalidated snapshots use explicit defaults. A malformed validated
snapshot or unusable preset is refused with a diagnostic. Bindings are copied
and checked before changing the active controls; `KEY_NONE` is refused in this
host because it cannot identify a usable key. The shared schema remains
unchanged. This consumes saved presets; it does not provide a remapping editor.

DriveLab continues to own the single normalized driving command. During active
DriveLab play, the game host forwards bound driving keys before GUI focus can
consume them; unbound UI keys remain available. Pause is handled at the host
using the installed binding. Escape may be assigned to driving while active;
it remains a menu back action when paused. The pause boundary suspends and
clears keyboard input so an old ramp or a key pressed during pause does not
enter the first resumed command. Multiple rear-view aliases remain active until
the last bound key is released. This priority means a key bound to driving is
not also delivered to a focused tutorial control while racing. Gamepad routing
and controller-only navigation remain outside this slice. The main menu's
current Practice button opens RaceWorld, not this DriveLab host; that separate
route is unchanged.

Bindings now use physical key positions, matching `LocalRaceControls`, with a
logical-code fallback when an event has no physical code. This intentionally
changes Practice behavior on layouts where physical and logical key codes
differ. Desktop tutorial and pause labels use Godot's active-layout mapping;
headless runs fall back to the physical-code label. See the official
[Godot DisplayServer documentation](https://docs.godotengine.org/en/4.6/classes/class_displayserver.html#class-displayserver-method-keyboard-get-label-from-physical).
A bounded macOS OpenGL probe on the current layout printed physical Y as Z and
physical Z as Y and matched the helper's labels. It compares the helper with
Godot's mapping API; it is not a real-keyboard, rendered-tutorial or other-OS
verification.

A fresh archive of `6ad09b0` with the exact candidate files passed strict
pinned-engine import and all eight discovered engine checks, including failure
exit proofs. Scratch project names were changed only after import to isolate
Godot user data. Direct bounded focused runs passed the 88-check preset lab,
19-check lifecycle test, 11-check pause test, 3-check rear-alias test, 7-check
physical-code test, 4-check zero-key test, 9-check paused-input test and
7-check focused-GUI test. An additional eight-check test delivered synthetic
physical keyboard events through the focused scene tree. The default parity
probe on the earlier same-default implementation matched the base; full
DriveLab and UI flow validators passed 10,977 and 167 checks respectively.
The UI flow's deliberate not-ready refusal emitted a warning.

Before-fix controls reproduced the original worker draft's six pause-routing
failures and rear-alias failure; the physical-key draft failed four of seven
layout checks; zero bindings failed four of four checks; the pause lifecycle
failed three checks and a subsequent isolation check failed two; and focused
GUI handling failed two of six. Each corrected focused test passed. Input
and focus events in those headless labs were synthetic. Headless runs reported intermittent ObjectDB
shutdown warnings: four to eight audio-related objects in these labs; the
DriveLab and UI validators also reported four. This does not establish clean
audio shutdown, audible quality, physical control behavior or release readiness.

Initial full reviews by Mistral Large 4 and GLM 5.3 Flash accepted the earlier
candidate with gaps; the Step 5 physical follow-up review requested fixes for
GUI input and pause isolation, addressed in the final candidate. The worker's
original report describes a `pause_requested` signal from its earlier draft;
the final implementation routes pause at the host input seam instead. The
initial GLM review also described a focused test as proving Escape drove the
car; that test proved the host did not pause, not an actual physical drive.

The final candidate additionally pauses an active Practice attempt on window
or application focus loss, stops lab ticking and calls its playback stop path, clears keyboard
state, and requires explicit resume. The synthetic focus-pause regression
failed seven of nine checks on the preceding candidate and passes all nine
with the change. The complete focused set, DriveLab and UI validators were
rerun on this version. Those headless tests do not establish real OS focus
behavior; the macOS window probe below separately checks focus loss.

The final Mistral recheck incorrectly described the macOS label result as a
QWERTY-like layout where Y and Z mapped to themselves. Its cited log actually
shows physical Y -> Z and physical Z -> Y; the coordinator verified those
lines directly. The lab still does not demonstrate a real physical keypress or
a rendered tutorial on that layout. The worker's older report and candidate
snapshot are not the integrated source.

A separate macOS OpenGL probe created Practice after its private window had
focus, started the lab, then activated another application. The actual window
lost focus, Practice entered pause, automatic ticking and the lab running flag
stopped, and the attempt clock remained unchanged over the sampled interval.
The probe then programmatically returned focus and confirmed the session stayed
paused; a synthetic Escape event resumed it and the clock advanced again. The
probe exited successfully and the desktop was restored. It used synthetic
setup and the Dummy audio driver, not a physical keypress or an audible check.
An earlier immediate-start run was already paused before its measurement and
was inconclusive; creating the scene after focus settled started unpaused.
Other operating systems remain unverified. See the retained
`macos_focus_probe.gd` for reproduction.

Two scoped rechecks by Step 5 and Mistral Large 4 accepted the focus handler.
A GLM focus review timed out without a verdict. After these reviews, only a
misleading test label and a stale source comment were corrected, and the
focused suite passed again. The later macOS focus probe was added separately.
The two rechecks noted that startup before focus, teardown and submitted-state
notifications were not directly covered by their scoped synthetic test.
