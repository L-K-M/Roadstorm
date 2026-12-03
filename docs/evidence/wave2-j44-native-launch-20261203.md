# Hosted native package boot checks

The CI export job builds the pinned Linux and Windows packages once. The
dependent native jobs download the digest-checked artifact from that run
and exercise the Linux x86-64 package on Ubuntu 24.04 and the Windows x86-64
package on Windows Server 2025. Each run uses private user data, checks the
binary and adjacent PCK hashes, and requires an ordinary headless boot through
the exact menu-ready marker with exit status zero. The missing-PCK control
uses a separate directory and requires refusal before process startup.

The two workflow definitions passed `actionlint`. The launcher passed an
actual headless export run and the missing-PCK control on the coordinator's
macOS machine with the earlier `fdaf315` smoke package. Hosted evidence comes
from the jobs for the exact CI export SHA. Windows 11, windowed rendering,
GPU behavior and physical controls have separate release gates.

The native runner labels are documented in
[GitHub's hosted runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
The artifact download action is pinned to
[its v8.0.2 release](https://github.com/actions/download-artifact/releases/tag/v8.0.2).
