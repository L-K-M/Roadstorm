# CPython archive attestation follow-up

On 2026-12-05, the coordinator verified the retained, previously downloaded
python-build-standalone CPython 3.11.18 archive described in the
[executable provenance record](m4b-interpreter-executable-20261205.md). Its
SHA-256 is `f3e1cd83a7f1d70e58b0d69102c18bd6867d2f973068dc5cbfd5822e445c66df`.
The archive was not executed and the installed environment was not changed.
The attestation was identified during a read-only GLM 5.3 Flash investigation
through Mistral Vibe; the coordinator performed the verification and controls.

GitHub CLI 2.103.3 returned success for this verification:

```sh
gh attestation verify python-candidate.tar.gz \
  --repo astral-sh/python-build-standalone \
  --signer-workflow astral-sh/python-build-standalone/.github/workflows/release.yml \
  --signer-digest fa506e0858ac9f2cc5b289c137b888a2aa24d1ee \
  --source-ref refs/heads/main \
  --cert-oidc-issuer https://token.actions.githubusercontent.com \
  --format json
```

The verified SLSA v1 statement contains the same SHA-256 for
`cpython-3.11.18-aarch64-apple-darwin-install_only_stripped-20261026T1353.tar.gz`.
The verified certificate identifies the publisher repository's release
workflow at the specified commit; the recorded runner environment is
self-hosted. The associated [workflow run](https://github.com/astral-sh/python-build-standalone/actions/runs/40346978420/attempts/3)
and Sigstore transparency timestamp are reported in the verification result.
The release asset's `SHA256SUMS` is a checksum record, not a separately verified
signature.

Two negative controls exited nonzero: an unrelated file had no matching
attestation, and the real archive failed verification when a different signer
workflow was required. The former returned a GitHub API 404, so it demonstrates
absence of an attestation for that file, not a cryptographic corruption test.

The prior record establishes that the archive's interpreter executable matches
the installed executable. It does not establish the historical download
identity or the identity of all installed interpreter files. The intended
3.11.9 versus installed 3.11.18 technical reconciliation, final-backend
checker and smoke rebinding, training prerequisites and OI-06 remain open.
