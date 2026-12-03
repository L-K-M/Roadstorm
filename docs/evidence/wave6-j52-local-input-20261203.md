# Local seat input adapter

The adapter validates the typed lobby handoff again at construction and
keeps one command record per joined slot. It preserves sparse slot IDs,
ownership, host and input presets. Lifecycle suspension returns neutral
commands for the whole tick, including when a later slot presses Pause.
Held inputs require a fresh neutral sample after an interruption. The
gamepad's configured deadzone is applied once to its own raw steering.

The isolated pinned-engine lab passed 176 checks and produced the intended
exit 1 in its refusal probe. The original adapter crashed when the OS
sampling path tried to route a pad at device index 2 through a device-0-only
mapper. It also let held throttle through an explicit pause and resume
when no samples were taken during the pause. Both failures reproduced before
the repair. Checks also cover sparse ownership, input isolation, hotplug
state changes with synthetic devices and timestamp-independent fixed samples.

Physical controllers, camera panels and the real lobby-to-race launch have
separate verification. Logs are under
`work/agents/continuation-20261203/j52-local-seats/`.
