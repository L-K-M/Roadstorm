# Tutorial control prompts: Mistral Large 4 review

Route: Mistral Large 4 via Pi, read-only. Scope: `763f028` and the private
candidate's tutorial, UI-flow lab, keyboard input, drift model and test logs.
No tests were run by the reviewer. Verdict: approve.

The reviewer confirmed that Space routes to handbrake, S/Down to brake, and
both handbrake and Standard-assist brake edges can initiate drift. The original
text mislabeled Space and called handbrake inert. The new tests exercise input
routing, both driven scenarios and prompt text. The reviewer suggested making
clear that the speed threshold applies to both inputs; the coordinator applied
that text-only improvement and reran the focused lab. It was not re-reviewed.
Fixed keyboard prompts, arrows not named in the bend step, remapping, actual
controller interaction and human testing remain open. An intermittent audio
shutdown warning was observed and is not treated as proven harmless.
