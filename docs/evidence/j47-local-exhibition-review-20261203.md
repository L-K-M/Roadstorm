# Local exhibition checkpoint at 6ad623e

Two independent reviews accepted the scoped launch, input isolation, shared
simulation, views, basic pause/reconnect and no-credit exhibition behavior.
Mistral Large 4 repeated the exact 155-check exhibition and 374-check
presentation-host labs. GLM 5.4 independently tested sparse seat routing,
per-seat camera and driving inputs, resume/rematch and reward isolation.
Its custom probe recorded one incorrect test expectation: all drivers
held input through the global pause and each correctly needed a neutral
sample afterward.

- [Mistral Large 4](../../review/implementation/j47-local-exhibition-6ad623e-mistral-large-4.md)
- [GLM 5.4](../../review/implementation/j47-local-exhibition-6ad623e-glm-5-4.md)

The GLM review recorded a mismatched pause label/keyboard behavior and a
reconnect message that can appear after a refused transition. Its trigger
axis finding is a boundary risk for the OS adapter, demonstrated with a
synthetic invalid value. The keyboard fallback for a disconnected pad
host, explicit replacement and retirement, and indistinguishable pad
identity require M3 follow-up and a physical-controller check. The visible
flow controls overlap the first viewport and there is no release-input
hint after pause.

This checkpoint covers J47's playable exhibition path. Full multi-human
finishes, local cups, stereo output, four-view frame measurements and the
M3 milestone gate remain open. The exact 688810b archive repeated the
155-check exhibition after Time Attack ghost integration.
