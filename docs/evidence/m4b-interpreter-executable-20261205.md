# CPython executable provenance follow-up

On 2026-12-05 the coordinator downloaded the `20261026` python-build-standalone
macOS arm64 CPython 3.11.18 `install_only_stripped` archive from:

https://github.com/astral-sh/python-build-standalone/releases/download/20261026/cpython-3.11.18%2B20261026-aarch64-apple-darwin-install_only_stripped.tar.gz

Its SHA-256 was `f3e1cd83a7f1d70e58b0d69102c18bd6867d2f973068dc5cbfd5822e445c66df`,
matching the same release's published SHA256SUMS file. Streaming its
`python/bin/python3.11` member through `shasum -a 256` produced
`2dbdd6e2fd14df61c675551e8409243fbfbf3910d48cc5c1617a697c81ff6b9a`,
the same digest as `work/learning-venv/bin/python`. No interpreter from the
archive was executed and no installed environment was modified.

This establishes a SHA-256 match for the interpreter executable to a currently
published archive, not the identity of the originally downloaded archive or
all files in the installed environment. The archive checksum is not a publisher
signature; none was verified. The original intended 3.11.9 source pin and the
installed 3.11.18 binary still require the documented technical reconciliation,
and the final-backend, environment and training prerequisites remain open.
