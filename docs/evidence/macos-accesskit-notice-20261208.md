# macOS AccessKit notice selection

Both slices of the published macOS dev.2 executable define the text
symbol `_accesskit_affine_determinant`. The arm64 address is
`0x100005944` and the x86-64 address is `0x1000038f7`. The checked ZIP
has SHA-256
`5ed16c4dea08f46042adbda06331aeb6e93c5aeb6fee8c6917fa948cf7590544`.

The PCK verifier checked all 885 entries in that exact ZIP. The packed
`licenses/GODOT-COPYRIGHT-INVENTORY.txt` matches the pinned source byte for
byte. It already contains the AccessKit attribution. The published ZIP
has no separately selected AccessKit notice.

The new macOS selection carries a standalone notice with the AccessKit
inventory record and the verbatim standalone Expat grant. The index binds
the two inventory line ranges and the complete notice to separate SHA-256
hashes. The notice SHA-256 is
`5e534ae726e14ecc72fad26b0b50ac943a0d9015c884b5d940651790086e11bd`.
The macOS selection contains 30 notices and the Windows x86-64 and Linux
x86-64 selections contain 26 each. The published dev.2 ZIP is unchanged.

The exact PCK result, symbol lines and coordinator logs are in
`work/agents/resume-accesskit-notice/` and
`work/agents/resume-template-notice-audit/`. The observed symbols apply
to the checked macOS binary. Full linked-component reconciliation and
final release verification remain open.

## Review and tests

The independent checks covered the exact candidate patch
`c02b1ee176b564115d90f2cbd53d50549c961dc2a0df6a53a7d766e088611631`
against `0bee22d`. Both reviews accepted the candidate. The coordinator
ran 18 export-notice tests, 70 release-package tests and 279 offline
Licenses assertions. The Mistral report assigns the Python totals to
individual source files. They are suite totals.
[GLM 5.4](../../review/implementation/jolt-seam-accesskit-glm54-20261208.md),
[Mistral Medium 3.5](../../review/implementation/jolt-seam-accesskit-mistral-medium-20261208.md).
