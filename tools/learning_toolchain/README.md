# Development-only learning toolchain

`pin.json` records the intended exact versions, upstream release artifact URLs,
license names and upstream license URLs. Nothing here is imported by Godot,
the game, CI, export preparation, or the demonstration generator. This directory
does not install packages or create a virtualenv.

The existing private `work/learning-venv` is a resolved development environment,
not an exact match to the interpreter pin. It uses uv-managed CPython 3.11.18;
`pin.json` still records the intended CPython 3.11.9. The 25 installed package
versions match `tools/learning_pilot/requirements.lock`. Interpreter
reconciliation, publisher-signature review where available, environment-record
refresh and distribution notice reconciliation remain open under OI-06.
Historical Gymnasium checker and bounded SB3/PPO smoke evidence exists, but must
be rebound after the interpreter and production-backend reconciliation.

## Verify before any future installation

Python 3.11.9 is the interpreter pin; use an existing Python 3.11+ only to run
this standard-library verifier. From the repository root:

```sh
python3 tools/learning_toolchain/verify.py
python3 tools/learning_toolchain/verify.py --remote
# Optional, only after an operator has independently created a private venv:
path/to/venv/bin/python tools/learning_toolchain/verify.py --venv
```

The default is a network-free structural check. `--remote` checks the exact
upstream release metadata, not artifact hashes, publisher signatures, platform
compatibility, transitive dependencies, or license-text contents. Do not treat
this pin as OI-06 closure.

## Audit the existing isolated environment

Run inside the private venv, from the repository root:

```sh
work/learning-venv/bin/python tools/learning_toolchain/audit_environment.py \
  --venv work/learning-venv --output work/learning-environment-audit --remote
work/learning-venv/bin/python -m unittest discover \
  -s tools/learning_toolchain -p 'test_audit_environment.py' -v
```

The audit is read-only with respect to installed packages. It compares the lock,
`environment.json` and installed metadata; verifies installed `RECORD` hashes;
checks selected artifact metadata against public PyPI JSON when `--remote` is
used; copies license/notice texts into the new output directory; and validates
the four committed model actors' tensor checksums and model-card bindings. It
does not install, download wheels, train, optimize, verify publisher signatures,
or approve redistribution. The output must be new or empty.

The intended stack remains Python 3.11.9, PyTorch 2.5.1, Stable Baselines3 2.4.0,
Gymnasium 0.29.1 and NumPy 1.26.4. Python is PSF-2.0; PyTorch and NumPy are
BSD-3-Clause; SB3 and Gymnasium are MIT. Upstream dependencies retain their own
licenses. None of these notices is replaced by the project's CC0/Unlicense.
