# Bounded vehicle-feedback teardown probe

On macOS with pinned Godot 4.7.2, a muted, frame-driven 50-cycle probe tracked
100 streams and 100 playback objects via weak references. One Dummy and one
CoreAudio run each reported no live tracked objects after a 500 ms drain,
restored node and orphan counts, and exited without warnings. Each cycle plays
100 ms loops at the component's minimum 8 kHz sample rate and waits on a 120 ms
scene timer before teardown; playback position and loop wraps are not measured.
A supervisor checked the process status, exactly one result, expected driver,
and engine errors and warnings for both positive runs.

Three deliberate controls retained a player node, a stream, and a playback
object respectively. Each returned failure and reported the retained objects;
the node control also reported three extra nodes. This shows the checks can
detect those particular faults, not every possible resource leak.

Immediate teardown followed by process exit has separately reproduced an
intermittent audio ObjectDB warning. This probe changes no production code and
does not establish audible quality, RaceWorld mix behavior, other platforms,
or multi-hour stability. The immediate-exit warning remains open.

Independent [Step](../../review/implementation/audio-teardown-step-20261205.md)
and [Mistral](../../review/implementation/audio-teardown-mistral-20261205.md)
rechecks supported this limited conclusion. The final script differs from the
reviewed v3 only in its introductory comment. The Step review identified a
loose supervisor boolean check; the final supervisor requires actual boolean
results. Mistral's description of a 0.55 s drain per cycle is imprecise: each
cycle waits 0.05 s after teardown and the probe waits 0.5 s once at the end.
The controls exercise Dummy only, and the timing uses scene timers rather than
measured playback positions or a wall-clock release deadline.
