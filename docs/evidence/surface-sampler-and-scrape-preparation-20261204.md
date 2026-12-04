# Surface sampling and scrape synthesis preparation

This development slice adds a bounded Jolt road-surface sampler and a
procedural metal-scrape PCM generator. Neither is connected to the live race.
The sampler runs only during a physics frame, uses the static-world mask,
rejects non-static and animated bodies, and performs no second ray after a
rejection. A hit may therefore hide road geometry behind it. It does not
support PhysicsServer-only bodies. The audio generator is numeric only: no
listener, mix, voice budget or live playback is included. Listening, release
clearance for the creative source (OI-02), and race integration remain open.

## Validation

The coordinator tested the combined source on top of `bd30879` using the
pinned Godot `4.7.2.stable.official.ed1daf0bf`:

- The real-Jolt surface lab passed 14 cases and 155 checks. Its runner safety
  controls passed 19 checks, including symlink and existing-output protection.
- The scrape numeric lab passed 105 checks with no script or engine errors.
  A real single-case run passed five checks. The Python gate regression suite
  and its 16 runner safety checks passed.
- A coordinator regression demonstrated that an `all` request could accept a
  single-case report. Another showed that an incomplete case list was
  accepted. Both now fail closed, while a structured single-case report is
  accepted for the corresponding single-case request. The full-suite gate
  checks the ten named validator cases; keep its case list synchronized with
  the Godot validator when changing the suite.

## Reviews and limitations

The [GLM surface review](../../review/implementation/surface-sampler-initial-glm-20261204.md)
and [Iceman surface review](../../review/implementation/surface-sampler-initial-iceman-20261204.md)
cover the earlier sampler patch `2319bd38`, not the final corrected source.
Their findings led to the static-collider and runner-safety fixes. The
[GLM scrape review](../../review/implementation/metal-scrape-earlier-glm-20261204.md)
found a real aborted test in earlier patch `c06e147f`; the validator and gate
were subsequently corrected and re-tested. These reports are not final-source
approvals.

The final recheck attempts hit a Z.ai rate limit. Replacement attempts either
timed out, crossed their assigned scratch boundary, or returned no verdict.
Two further replacement Command Code models returned insufficient credits
before reviewing. The user explicitly authorized waiving unavailable
required reviews after trying alternatives. Accordingly, the final independent
reviews for this preparatory slice are **waived, not passed**. The coordinator
inspected the final gate and ran the checks above. No gameplay, perceptual,
performance, four-player, platform or release acceptance is implied.
