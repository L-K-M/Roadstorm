# Practice input lifecycle

Base: `8394d60`. DriveLab previously cleared `OneSlotControls` state on every
node notification. Real physics-frame tests showed digital steering restarting
at 0.0667 each tick and a continuous reset hold never firing. The clear now
runs only for the existing window/application focus-loss cases. Explicit reset
continues to clear both the held-key state and the controls state.

The retained real-scene regression uses synthetic keyboard events and focus
notifications with actual Godot physics frames. Against the old code, four
checks failed: full steering ramp, continuous reset, fresh reset after focus
loss, and an active ramp before explicit reset. The corrected code passes all
18 checks, covering both focus-loss notification types, rear-view release,
reset-key clearing and fresh press, explicit reset and scripted-mode
isolation. A separate coordinator probe also observed 70 live physics callbacks:
steering remained at 0.0667 and reset count was zero on the baseline; after the
fix the first samples were 0.0667, 0.1333, 0.2 and 0.2667 and reset fired once.
This is automated input, not a human or physical-controller test.

A fresh source archive with the fix and test passed pinned Godot strict import
and the project's eight discovered engine checks, including the lifecycle test
and both failure-exit proofs. The scratch project name was changed after import
to isolate Godot user data; source files were compared byte-for-byte. The
existing 20-case DriveLab validator passed 10,977 checks on the same production
change; its headless dummy-audio shutdown reported four ObjectDB instances. The
separate immediate-quit live probe also reported four. Their audio cause is not
established. Full tooling self-tests, real OS focus transitions and actual
controller use were not verified in this slice.

Two independent reviews passed. The first reviewed the 17-check version; its
application-focus coverage, misleading log label and missing UID observations
were addressed. The second reviewed the 18-check version and noted that the
focus case does not prove behavior for a continuing physical hold or repeated
key events, and the one-second reset threshold is not directly asserted. Its
scripted-mode case has an empty schedule. Test labels were corrected after
review to avoid claiming these stronger assertions.

Scope clarification: this evidence covers the DriveLab-backed Tutorial and
legacy Practice host. The current main-menu Practice button opens RaceWorld.
