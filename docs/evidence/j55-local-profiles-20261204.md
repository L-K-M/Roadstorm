# Four local profiles and Guest

The main menu can select four separate saved profiles or a temporary Guest.
Slot 1 retains the existing profile identity, primary and backup paths,
and legacy migration. Each other slot has separate identity, files,
progression and settings. The selected slot stays bound during a race
and is restored when the menu returns.

StepFun 5 Preview via Pi authored the selector, backing stores and
initial fixture. The coordinator reproduced three integration failures.
A corrupt newly selected slot showed the previous profile's data in
the menu and published snapshot. Guest also handed an unsealed profile
to the local lobby. Slot activation now starts from its own defaults.
Guest publishes a sealed in-memory profile and can enter the local
lobby or Time Attack with no writable session.

The pinned Godot menu-save runner passed 92 recovery checks, 44 existing
menu checks and 37 local profile checks with all three deliberate
failure controls. Its real scene checks cover a race-bound write,
separate slot files, corrupt and stale refusal, guest Time Attack and
local lobby entry, unchanged saved bytes and the old slot's preservation.
The guest fixture verifies the save guard and scene transitions.
