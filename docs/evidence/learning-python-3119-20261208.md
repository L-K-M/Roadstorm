# Pinned CPython 3.11.9 learning environment

Built the intended CPython 3.11.9 directly from the Python.org source
release on macOS arm64. The archive SHA-256 is
`e7de3240a8bc2b1e1ba5c81bf943f06861ff494b69fda990ce2722a504c6153d`.
GnuPG validated the detached signature before extraction against Python.org's
published 3.11 release key with primary fingerprint
`A035C8C19219BA821ECEA86B64E628F8D684696D`. The signature subkey was
`CFDCA245B1043CF2A5F97865FFE87404168BD847`. [Python 3.11.9 release](https://www.python.org/downloads/release/python-3119/), [Python OpenPGP verification](https://www.python.org/downloads/metadata/pgp/).

The first build's configure probe omitted `_ssl` because its automatic OpenSSL
rpath flag used an equals sign that Apple ld rejected. A fresh source extraction
used `--with-openssl-rpath=no` and the native `-Wl,-rpath,<lib>` linker syntax.
The isolated result imported SSL against OpenSSL 3.5.9. The resulting interpreter
SHA-256 is `e3fa6ad5e5631735c564e2bda4393f3e3583c6baa9cb299e0e4c569b7018cb2c`.

The private environment installed the 25 packages from the committed hash lock
using `uv pip install --require-hashes --only-binary :all:`. The pinned PyTorch
2.5.1, Stable Baselines3 2.4.0, Gymnasium 0.29.1 and NumPy 1.26.4 imports passed.
The installed-file audit checked 25 packages and four historical actor artifacts
with zero failures. Its nine warnings cover stale historical environment notes,
missing lock/environment bindings in the model cards, and absolute paths in
three cards. Package registry metadata and lock hashes were checked. Individual
wheel publisher signatures remain unverified.

The previous 3.11.18 environment and its historical training records were
preserved. Build logs and the private environment path are recorded in
`work/agents/resume-pinned-learning-env/`. No optimizer or training ran. The
production Jolt and handling freeze still gate the training rerun.
