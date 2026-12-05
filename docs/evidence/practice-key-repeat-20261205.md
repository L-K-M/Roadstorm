# Practice focus-loss key repeat

Base: `d4378aa`. Practice cleared held keys on focus loss, but accepted a
subsequent auto-repeat event as a fresh press. After two physics ticks, a
synthetic repeated reset key re-latched the cleared input and triggered a
reset without a fresh press. DriveLab now ignores key-repeat events; ordinary
presses and releases still update the held state.

A real-scene, synthetic-input regression against the old source failed three
checks: the repeat restored the key, a reset fired, and the subsequent fresh
press produced an extra reset. The candidate passes all 19 checks, including
ordinary steering, reset hold, focus clearing, fresh press, explicit reset and
scripted isolation. Both runs used a pinned Godot scratch project with a
90-second timeout, checked exit and one result sentinel, and no engine errors
or warnings. The scratch project name was changed for user-data isolation.
These tests do not establish genuine OS focus or repeat delivery.

Mistral Large 4 via Vibe and Step 5 independently reviewed the exact source
and regression and found no blocking issue. After review, only the test
header was updated to describe the new case. The Step review notes that the
candidate run did not inject camera or rear-view repeats specifically. Two
free Command Code routes were unavailable due to insufficient credits.

Scope clarification: this evidence covers the DriveLab-backed Tutorial and
legacy Practice host. The current main-menu Practice button opens RaceWorld.
