# GDScript inference parity lab

This bounded M4B.4 laboratory compares the original GDScript actor in
`src/learning/roadstormer_inference.gd` with
`tools/learning_pilot/pilot.py:numpy_inference`. It does not train a model,
integrate a rival into a race, or establish M4B acceptance.

## Run

```sh
tools/learning_inference_lab/run_validation.sh
```

Optional selectors are `--project DIR`, `--godot BIN`, `--python BIN`,
`--work-root DIR`, and `--keep-scratch`. The defaults use `godot` from `PATH`
(or the recorded coordinator toolchain) and `work/learning-venv/bin/python`.
The runner requires the pinned engine version
`4.7.2.stable.official.ed1daf0bf` and its recorded SHA-256
`c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.

The runner creates a private plain-source archive containing only the actor,
inference source, pilot oracle, committed corpus and lab entry points. It
extracts that archive into a private scratch directory, generates references,
and runs Godot headlessly there. It never imports the live `.godot/` cache and
never mutates Git. Successful runs remove the scratch directory unless
`--keep-scratch` is supplied.

## Contract and evidence

- Corpus: the committed `classic_demonstrations.jsonl`, verified against its
  committed metadata by `pilot.load_corpus`.
- Split: `pilot.deterministic_split` validation seeds. Both pre-transition and
  post-transition observations are included: 5,400 held-out transitions and
  10,800 observations.
- Comparison: all four actions for every observation, maximum absolute error
  at most `1e-4`, matching `docs/OPPONENT_AI.md`.
- Determinism: every observation is evaluated twice and the packed outputs
  must match exactly.
- Counts on a passing run: 10,800 cases, 43,200 parity checks, 43,200
  finite/range checks, 10,800 determinism checks, and 6 setup checks, for
  97,206 checks total.
- Failure probe: a zeroed checksum and a corrupted first tensor shape must
  both be refused. The probe exits 75 only after both refusals are observed.

The GDScript loader validates schema, architecture, tensor names and shapes,
parameter count, finite float32 values, normalization/action constants and the
canonical tensor SHA-256. Predictions accept exactly 64 finite features and
return finite clipped or tanh-postprocessed actions in steer/throttle/brake/
handbrake order.

The export is written by Python with sorted keys. The checksum implementation
removes whitespace outside strings from the raw `tensors` JSON value, preserving
the original decimal tokens. Re-serializing parsed binary floats can change
their final decimal digits and would incorrectly reject a valid actor.

This is numerical inference evidence only. Runtime rival integration, safety
handling, style behavior, held-out tactical evaluation and the other M4B gates
remain outside this laboratory.
