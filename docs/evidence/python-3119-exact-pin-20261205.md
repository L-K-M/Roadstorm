# Private exact-pin CPython 3.11.9 candidate

This development environment is an additional candidate; the committed
historical environment record still describes 3.11.18. It does not freeze the
backend, start training or close M4B/OI-06.

## Source and signature

- Source: https://www.python.org/ftp/python/3.11.9/Python-3.11.9.tgz
- Source SHA-256: e7de3240a8bc2b1e1ba5c81bf943f06861ff494b69fda990ce2722a504c6153d
- Detached signature: the corresponding .tgz.asc from python.org, SHA-256
  74af57b4868f33cd72ad61af5dad37709659871f3daab9e840437777e5883451.
- Python.org's OpenPGP metadata links release manager Pablo Galindo Salgado's
  key at https://keybase.io/pablogsal/pgp_keys.asc?fingerprint=a035c8c19219ba821ecea86b64e628f8d684696d.
  The isolated keyring reported primary fingerprint
  A035C8C19219BA821ECEA86B64E628F8D684696D. GPG reported GOODSIG and VALIDSIG
  for signing subkey CFDCA245B1043CF2A5F97865FFE87404168BD847 on 2024-04-02.
  GPG warned the key was not certified by a locally trusted signature; identity
  is tied to the key link obtained over HTTPS from Python.org, not a local web
  of trust. The retrieved Python.org metadata page and a parsed key-link check
  are retained in evidence/python-org-pgp.html and evidence/python-org-key-link.json
  (the latter SHA-256 ec19d16ebab7570c02bcc04a9c05290b77aa976eb6bf785719212e168169c543).
  `verify_source.py` recorded the explicit verify command and hashes
  of source, signature and key before and after verification; its structured
  evidence/source-attestation.json SHA-256 is
  dc6e876731ff49ea3576497b84e1a7703a3e02e5525d485928abc2249bffb059.
- Archive names were checked for absolute paths, parent traversal and unexpected
  top-level names before extraction. The verified source was built in a private
  directory with Apple Clang 21.0.0, `./configure --prefix=<private/install>
  --with-openssl=/opt/homebrew/opt/openssl@3 --with-ensurepip=install`, `make
  -j4`, and `make install`; no global installation was performed.
- The resulting arm64 executable SHA-256 is
  952593e9e77c5d636fd5ab7d8d19ae5f2e4df36f57c37244c617141dd1e40580;
  installed Python LICENSE.txt SHA-256 is
  3b2f81fe21d181c499c59a256c8e1968455d6689d269aa85373bfb6af41da3bf.
  Runtime: macOS 27.0.1 arm64, CPython 3.11.9, OpenSSL 3.5.9 and SQLite 3.54.0.
  `_ssl` dynamically links Homebrew libssl and libcrypto, whose SHA-256 values
  are a9727e1a8d39f34d0ab892d389518555f665bbb3d218dc371832c046194feccf and
  e33ec992b3bb291f26b919a89880f307eef3d15339253fab6ec60464a85f16db.
  Their separate provenance, notices and future changes remain relevant.

## Environment and limits

- A first `pip --require-hashes` private environment imported successfully but
  the audit found a hash and size mismatch for
  `numpy/distutils/__pycache__/conv_template.cpython-311.pyc`; its RECORD also
  contained both unhashed and hashed rows for that path. The mismatch does not
  establish when or why the bytes changed, and the duplicate alone was not the
  reported failure. This failure is retained in evidence/audit.log, not treated
  as a pass.
- A separate `python -m venv --without-pip` environment was populated using
  `uv 0.13.7 pip sync --require-hashes --only-binary :all:` against PyPI and
  the existing requirements.lock SHA-256
  e5ad78df6135c4191d419ba8dfc5d9392516e994eb5c5a1a0dcce1919c199464.
- All 25 uv cache filenames and the SHA-256 values in uv's local cache metadata
  match the recorded environment artifacts. Separately obtained hash-checked
  wheel files match those same 25 hashes; the download log shows that pip used
  its local cache, so this is not claimed to be an independent network download. The uv 0.13.7 cache format is an
  implementation detail, not a stable public attestation format. The extracted
  uv cache payload is not independently hashed as a complete installed tree.
  The structured
  evidence/wheel-attestation-v2.json binds cache paths and metadata hashes,
  wheel hashes, lock and interpreter hashes; its SHA-256 is
  6571353f05ae0ac619f4a9d7e3dd4a6392e88263816547bff2141d98007b030a.
  This is hash and remote metadata verification, not wheel signature verification.
- After importing NumPy, PyTorch, Gymnasium and Stable Baselines3, the existing
  remote audit reported `pass_with_limitations`, 25 packages, 18,207 hashed
  installed RECORD entries, zero failures, and nine warnings. It checked 25
  recorded PyPI artifact metadata records. audit-uv/audit.json SHA-256 is
  2606f0e8975c670845dbdae729e13a4074c9fd85370daee17fdd3ea246464b7b.
  The audit binds recorded artifact data; the separate cache/byte checks above
  establish which wheel filenames and hashes were checked for this candidate.
- The exact direct pins pass tools/learning_toolchain/verify.py, and `uv pip
  check` reports all 25 installed packages compatible. The actual import and
  dependency-check outputs are in evidence/imports-uv.log and
  evidence/dependency-check.log; the verifier output is in
  evidence/verify-uv.log. `verify_environment.py` reran these checks and bound
  their commands, outputs, working directory and interpreter identity in
  evidence/environment-check-attestation.json (SHA-256
  3320bdc612036780aa8f7bc6506e83f4faabeedb09ec32ac00f2a7c41648d4a4).
  The candidate path is
  `work/agents/resume-python3119/venv-uv` in this workspace.
- The warnings concern stale historical checker/smoke text and historical model
  card bindings/absolute paths. The final backend has not been frozen, the
  Gymnasium checker and bounded PPO compatibility smoke have not been rebound
  to it, wheel signatures and complete distribution notices remain open, and
  no model has been trained or selected by this work. The audit's generic
  limitation about a missing uv-managed interpreter archive refers to the old
  environment; this candidate instead has the source attestation above. RECORD
  checks verify listed hashed entries and sizes, not a complete installed-tree
  equivalence or authenticity proof for unlisted or unhashed files.


## Review and retained summaries

The initial [StepFun review](../../review/implementation/python-3119-step-20261205.md)
and two scoped rechecks ([first](../../review/implementation/python-3119-step-recheck-20261205.md),
[second](../../review/implementation/python-3119-step-final-recheck-20261205.md))
identified attribution and evidence limitations. After the second recheck, the
report changed “independently downloaded” to “separately obtained”, and added
the Python.org key-link capture and a command/interpreter-bound environment
check. Those final evidence-only changes were checked by the coordinator. The
reviewer did not independently execute GPG, hash the artifacts or run the audit.
Mistral Large 4 via Pi and GLM 5.4 via Pi timed out without verdicts; the user
authorized waiving unavailable reviews after alternative attempts. This is a
review gap, not an approval or a milestone acceptance.

Sanitized tracked summaries retain the [source signature record](python-3119-source-attestation-20261205.json)
and [wheel hash comparisons](python-3119-wheel-attestation-20261205.json);
they omit private absolute paths. The full local logs, cache metadata and
wheelhouse remain under `work/agents/resume-python3119/` and are not included
in the tracked repository.
