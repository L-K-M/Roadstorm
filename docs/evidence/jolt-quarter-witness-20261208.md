# A committed Jolt quarter-lap timing probe

An isolated Riviera RaceWorld used the real opt-in Jolt backend with one
Practice driver. A second CourseProgress instance from the same authored
frames supplied four quarter-lap timing stations. The normal RaceState kept
its own ordered gates. The probe reused the existing branch and cross-section
sweep against the car's actual committed motion.

At 900.006761 m, the car crossed the first quarter station in two cast
substeps totaling 0.300720 m. The reported time was 123,319 µs during running
tick 7. No normal RaceState gate witness fired. A control that relabeled the
same segments as corrections earned zero timing crossings. The probe and log
are in `work/agents/resume-jolt-quarter-witness/`.

This verifies the existing course geometry can represent the independent
station without a duplicate interpolation rule. It covers one clean crossing.
Arcade Rush still needs a runtime consumer, timed recovery and contact policy,
and Jolt-measured references before it can use this path.
