# Learning wheel artifact review

Reviewer route: `stepfun/step-5` through Pi.

## Verdict

**The recorded artifact result is substantiated, but the downloader’s bounds are not.** The current 25/25 pass is valid for the inspected bytes and cached metadata; it should not be treated as proof that the downloader reliably enforces its advertised limits.

### Local verification

Without network, installation, or mutations, I independently confirmed:

- All 25 selected wheel files recompute to their manifest and `audit.json` SHA-256 hashes.
- File sizes total **117,464,007 bytes**, matching the report.
- All 25 manifest packages occur in `requirements.lock` at the same versions, with each selected wheel hash present.
- Each of the 25 cached PyPI JSON records contains exactly one matching filename; its URL and SHA-256 match the manifest.
- No selected PyPI file is marked yanked.
- Current input files still match the SHA-256 values recorded in `audit.json`.

### Important findings

1. **Lock versions are discarded rather than checked.**
   `work/agents/resume-learning-wheel-audit/wheel_artifact_audit/audit_wheels.py:166-190,279-299`
   `parse_lock()` extracts only hashes; the parsed version is never retained or compared with the manifest. Consequently, `status: pass` does not actually establish lock-version agreement. The supplied lock currently agrees for all 25 packages, so this is a tooling defect rather than a discrepancy in the recorded result.

2. **The wall deadline does not bound a blocked read.**
   `audit_wheels.py:108-117`
   The deadline is checked only before `response.read(want)`. A read can block for the socket timeout and overshoot the deadline. A local fake-response test with a 0.01-second deadline took 0.084 seconds before rejection; sustained slow reads can keep extending execution. This contradicts the “bounded per-artifact wall deadlines” statement in `REPORT.md:7`.

3. **The total byte cap excludes failed and partial downloads.**
   `audit_wheels.py:301-313,322-326`
   `total_used` increases only after a complete successful artifact. Bytes received before an error or cap rejection are not counted, so cumulative downloaded bytes can exceed the advertised 2 GiB total cap.

### Scope assessment

`REPORT.md` appropriately limits the result to source-artifact evidence and explicitly disclaims signatures and installed-file equivalence. Nothing reviewed supports those stronger claims, and the report does not make them.

**Narrow verdict:** accept the existing 25/25 hash, lock-membership, and cached-PyPI result for these files. Correct or qualify the downloader’s version checking and download-bound claims before relying on the tool’s `pass` status as enforcement evidence.
