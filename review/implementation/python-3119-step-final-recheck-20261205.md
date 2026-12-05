Reviewer route: `stepfun/step-5` through Pi.

Second scoped evidence recheck; subsequent wording changes are noted in the evidence.

## Verdict

The remaining findings from `work/agents/resume-python3119-recheck-step/output.log` are **substantially and fairly addressed**. I found no claim that the backend is frozen, training is ready, wheels are signature-verified, or M4B/OI-06 is closed.

One report phrase remains stronger than the supplied evidence, and a few attribution limitations remain.

## Addressed findings

- **Source binding:** `source-attestation.json` now embeds the full GPG status/diagnostics, including `GOODSIG`, `VALIDSIG`, the UID, verification date, primary/subkey fingerprints, and uncertified-key warning. The embedded text matches `evidence/source-reverify.log` by inspection. `verify_source.py` records the exact command and verifies matching source/signature/key hashes before and after verification. This resolves the previous missing-output finding.
- **NumPy cause:** `REPORT.md:44-46` now correctly leaves the cause and timing unknown. It distinguishes the operative hash/size mismatch from the duplicate RECORD rows and does not claim bytecode rewriting.
- **Wheel paths and provenance:** `wheel-attestation-v2.json` now supplies retained-wheel paths, uv cache archive and metadata paths, cache metadata hashes, wheel hashes, recorded URLs, and bindings to the audit, lock, interpreter, sync log, download log, and attestation script. `attest_wheels.py` explains how `uv_cache_selected_sha256` is extracted.
- **Supporting logs:** `imports-uv.log`, `dependency-check.log`, and `verify-uv.log` now directly support the reported imports, compatibility result, and exact-pin checks. `uv-sync.log` and `wheel-download.log` identify the same 25 package versions and the candidate environment/wheelhouse paths.
- **Artifact paths:** The absolute paths in the attestation consistently identify this candidate’s private `wheelhouse` and `uv-cache`. The relative uv environment path also agrees with the candidate path in the report.

## Remaining qualification

1. **“Independently downloaded” is not fully demonstrated.**  
   `REPORT.md:53-54` uses this wording, but `wheel-download.log` repeatedly says **“Using cached …whl”**. The log demonstrates a separate `pip download` operation and saved wheelhouse copies, not necessarily fresh network downloads independent of an existing cache. The invocation, including `--require-hashes`, is also absent. “Separately obtained hash-checked wheel files” would be better supported.

2. **`verify.py` attribution remains indirect.**  
   `verify-uv.log` contains appropriate PASS output, addressing the missing-log finding. However, it does not identify the executable, invocation, working directory, or interpreter. The report’s attribution to `tools/learning_toolchain/verify.py` therefore remains an asserted association rather than something established by the log alone.

3. **The Python.org key-link provenance is still asserted.**  
   The source signature result is now inspectable, but neither the script nor the logs demonstrate retrieval or validation of the HTTPS key link. The report appropriately limits identity trust to that link instead of claiming a local web of trust.

4. **Cache payload bytes are still not directly hashed by the attestation.**  
   `uv_cache_selected_sha256` comes from cache metadata; `retained_wheel_sha256` comes from the wheelhouse file. The script records the resolved archive path but does not hash a cached wheel payload or reconstruct the installed environment from it. The report’s narrower wording about cache filenames and metadata SHA values is accurate; this is a reproducibility limitation, not a contradiction.

## Limitations

Read-only inspection only. I ran no commands and changed no files. I did not recompute hashes, rerun GPG, inspect wheel/archive/venv bytes or uv metadata files, query PyPI or Python.org, rerun imports or checks, or independently validate the audit JSON and its reported counts. Claims depending on those artifacts remain unverified beyond internal consistency of the supplied records.
