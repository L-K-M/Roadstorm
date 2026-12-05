# CPython installation comparison

This is a development-environment investigation, not a version-pin or release
approval. The existing `work/learning-venv` uses uv-managed CPython 3.11.18;
the planned learning-toolchain pin remains 3.11.9. No training was run. The
original download identity and publisher signature remain unverified.

## Archive and installed tree

The previously downloaded python-build-standalone `20261026` macOS arm64
`install_only_stripped` archive was rehashed as
`f3e1cd83a7f1d70e58b0d69102c18bd6867d2f973068dc5cbfd5822e445c66df`,
matching its line in the retained release `SHA256SUMS` file. The sums file's
SHA-256 is `39af6e3d3c712476893409f714a3b9ab795a861a89ec1628cbc99b45d1271a73`.
This is checksum agreement with the retained published list, not signature
verification or proof that the installed tree came from that original download.
[Earlier executable evidence](m4b-interpreter-executable-20261205.md) records
the archive URL and its interpreter executable match.

The archive has 2,043 headers: 2,033 regular files and 10 symlinks. Of the
regular files, 2,027 had matching size and SHA-256 content in the installed
tree. Their permission bits differed: 1,976 changed from `0664` to `0600`
and 51 from `0775` to `0700`. The remaining six files differed: the shared
library, sysconfig data and four cached bytecode files. All ten symlink texts
matched and their lexical targets remained within the archive's `python/`
root. This check did not compare ownership, timestamps, ACLs, flags, extended
attributes or resource forks.

The installed tree contained 391 additional paths: 361 bytecode files, 28
`__pycache__` directories, `BUILD`, and `EXTERNALLY-MANAGED`. The last two
files matched a fresh private uv installation byte-for-byte. Their presence
and the permission differences are consistent with installation and use, but
are not proof of their history.

## Relocation and cached code

Using uv 0.13.7 with an isolated cache, install directory, `--no-bin`,
`--offline`, and a `file://` mirror, the same verified archive was installed
into two private copies. The second run's diagnostic log records the local
archive URL. Comparing the installed sysconfig data against either private
copy found all 957 top-level values equal after replacing the fresh root path
in string values. The installed file differs from the archive in 54 values;
this comparison is with uv reproductions, not an archive byte match. The
parser requires exactly one literal dictionary assignment and never executes
that file. An extra-statement negative control failed as intended. The current
[upstream uv implementation](https://github.com/astral-sh/uv/blob/main/crates/uv-python/src/managed.rs)
describes patching sysconfig and the macOS library install name; that mutable
source is corroboration, not proof of the historical installation procedure.

The archive library uses install name `@rpath/libpython3.11.dylib`; the
installed library uses its absolute installed path. After restoring the archive
install name **in private copies** and excluding only the code-signature blob,
its size field and the `__LINKEDIT` file-size field, archive, installed and
fresh-library normalized bytes share SHA-256
`53851035d67dbca5423d318c5ed9aac56d180eb763d39df105da6d1b85a7498a`.
The `__LINKEDIT` file offset remains included in that comparison; its bounds
and the signature's bounds were checked. A changed-byte negative control
failed. The archive and installed libraries' ad-hoc signatures pass local
`codesign --verify --strict`; ad-hoc signatures do not identify a publisher.
The signature blobs are excluded from the normalized comparison.

The four changed archive bytecode files plus 361 extra bytecode files were
checked under the existing venv's CPython 3.11.18, whose base executable SHA-256
is `2dbdd6e2fd14df61c675551e8409243fbfbf3910d48cc5c1617a697c81ff6b9a`.
Each source was rehashed against its archive match, except sysconfig, which
was rehashed against the separately reproduced configuration above. All 365
had matching timestamp/size headers, code-object equality, and matching
explicitly compared code fields after recompilation. This is same-interpreter
self-consistency; recompilation deliberately uses each cached object's own
`co_filename` and therefore does not independently validate that filename.
Only 262 marshalled payloads were byte-identical to recompilation; the causes
of the other 103 serialization differences were not established. Changed
source, invalid bytecode header and wrong-interpreter negative controls failed
as intended.

## Remaining decisions

This evidence does not authenticate the archive publisher, establish the
original archive's identity, verify every filesystem attribute, reconcile the
3.11.9 versus 3.11.18 pin, validate distribution notices, or establish
production-backend training readiness. The learning plan's frozen-backend,
measured-throughput, demonstration, disjoint-seed and compute-cap requirements
remain open. The observations and private scripts are retained under ignored
`work/agents/resume-interpreter-full-audit/`.

Independent StepFun Step 5 and Mistral Large 4 reviews and scoped rechecks
confirmed the recorded arithmetic and inference limits. Both asked for a
retained wrong-interpreter control; the CPython 3.15.2 control subsequently
exited nonzero with the expected diagnostic. The first StepFun review
mistook the intentionally masked `__LINKEDIT` file-size field for a file-offset
mistake; its recheck and the separate Mistral recheck confirmed that the file
offset remains included. The StepFun recheck's printed installed-file total
was eight bytes low; the actual checked bounds and Mistral recheck give
17,344,136 bytes for the installed/fresh copies and 17,344,128 for the archive.
