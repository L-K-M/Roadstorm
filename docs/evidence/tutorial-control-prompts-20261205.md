# Tutorial keyboard control prompts

Base: `763f028`. Practice routes Space to handbrake and S/Down to brake. The
previous Brake prompt incorrectly included Space, and the Drift prompt called
the handbrake inert even though the committed drift model accepts a handbrake
tap. The prompts now name S/Down for braking and Space or assisted braking for
drift, with the speed condition applying to both inputs. Practice uses its
existing Standard assist tuning; no input mapping or physics changed.

The real UI-flow lab now checks the displayed keys against DriveLab keyboard
commands. On the old text, those two assertions failed while the key-routing
checks passed. The same lab drives two 200-tick committed-command scenarios:
one brake-assisted and one using handbrake. Both entered drift, returned to
grip and advanced the prompt; the handbrake scenario observed the explicit
handbrake-entry event. After the text fix, all 163 checks passed. These are
automated scenarios, not human driving or physical-controller evidence.

A clean archive passed pinned-Godot strict import and all seven discovered
engine checks, including failure-exit controls. The reviewer then suggested
moving the speed condition earlier in the sentence to avoid ambiguity. After
that text-only adjustment, the source and test files were byte-compared with
the imported scratch copy, its project name was changed solely to isolate user
data, and the focused 163-check UI lab passed with the expected not-ready
warning and no shutdown leak in that run. A previous passing run did emit the
intermittent two-object audio shutdown warning documented in
[tutorial-drift-recovery-20261205.md](tutorial-drift-recovery-20261205.md).
Full tooling self-tests were not rerun.

Mistral Large 4 independently reviewed the candidate and approved the control
mapping and tests, subject to that wording improvement. It did not rerun the
lab or inspect the final wording adjustment. The second final recheck for this
closely related tutorial checkpoint had timed out, and an alternate GLM route
returned a rate limit; it was waived under the user's instruction rather than
counted as passed. The current Practice prompts still use fixed keyboard keys;
remapped bindings, device-sensitive prompts, a physical-controller check and
human playtesting remain open.
