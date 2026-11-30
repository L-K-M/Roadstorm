# Development-only learning toolchain

`pin.json` records the intended exact versions, upstream release artifact URLs,
license names and upstream license URLs. Nothing here is imported by Godot,
the game, CI, export preparation, or the demonstration generator. No package is
installed and no virtualenv is created by this directory.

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
compatibility, transitive dependencies, or license-text contents. A future
operator must resolve platform-specific artifacts, record their SHA-256 and
upstream provenance, preserve all upstream notices, and freeze the full
transitive lock before installing. Do not treat this pin as OI-06 closure.

The chosen stack is Python 3.11.9, PyTorch 2.5.1, Stable Baselines3 2.4.0,
Gymnasium 0.29.1 and NumPy 1.26.4. Python is PSF-2.0; PyTorch and NumPy are
BSD-3-Clause; SB3 and Gymnasium are MIT. Upstream dependencies retain their own
licenses. None of these notices is replaced by the project's CC0/Unlicense.
