#!/usr/bin/env python3
"""Focused checks for the candidate asset registry in assets/manifest.json.

Ownership: tools/asset_manifest_lab/** (new lab for the 2026-12-03 candidate
registration task). This is a standard-library companion to the existing
tools/asset_manifest validator. It proves the properties this task requires:

* every entry carries the required contract field groups;
* stable IDs are unique and match the project stable_id pattern;
* every recorded output path exists and has a matching SHA-256;
* every entry excludes itself from release (release_inclusion false);
* rights records resolve and the OI-01/OI-02/OI-03 references stay visible.
* the engine-family entry covers exactly twelve WAV outputs and its manifest;
* engine-family route, recipe, technical metrics and evidence counts agree with
  the committed family manifest and evidence record.

It does not replace the full manifest contract validator and does not verify
legal adequacy, listening quality or runtime behavior.

Usage:
    python3 tools/asset_manifest_lab/check_candidates.py [--root <dir>]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

MANIFEST_ID = "roadstorm-asset-manifest"
SCHEMA_VERSION = "0.1.0"
STABLE_ID_RE = re.compile(r"^[a-z][a-z0-9_]*(?:\.[a-z0-9_-]+)*$")
SHA256_RE = re.compile(r"^sha256:[0-9a-f]{64}$")

ENTRY_REQUIRED_KEYS = (
    "id",
    "category",
    "origin",
    "authoring",
    "identity",
    "hashes",
    "generation",
    "reproducibility_class",
    "rights",
    "review",
    "lineage",
)
AUTHORING_KEYS = ("task", "prompt_ref", "agent", "provider", "model", "date", "route")
OPEN_ITEMS = ("OI-01", "OI-02", "OI-03")
ENGINE_ENTRY_ID = "audio.engine_family_loops_candidate_01"
MUSIC_ENTRY_ID = "music.race_theme_candidate_01"
ENGINE_FAMILIES = ("light_high_rev", "rally_raspy", "muscle_low", "exotic_smooth")
ENGINE_VARIANTS = ("idle", "load", "coast")
ENGINE_MANIFEST_PATH = "assets/audio/engines/engine_family_manifest.json"
ENGINE_EVIDENCE_PATH = "docs/evidence/engine-family-loops-20261203.md"
MUSIC_MANIFEST_PATH = "assets/audio/race_theme_manifest.json"


class Checker:
    def __init__(self, root: Path, manifest_path: Path) -> None:
        self.root = root
        self.manifest_path = manifest_path
        self.failures: list[str] = []

    def fail(self, message: str) -> None:
        self.failures.append(message)

    def load_manifest(self) -> dict:
        try:
            return json.loads(self.manifest_path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            self.fail("cannot read {} as UTF-8 JSON: {}".format(self.manifest_path, exc))
            return {}

    def sha256(self, relative: str) -> str | None:
        path = self.root / relative
        if not path.is_file():
            self.fail("output path is missing or not a regular file: {}".format(relative))
            return None
        return hashlib.sha256(path.read_bytes()).hexdigest()

    def check_engine_family(self, entry: dict, where: str) -> None:
        expected_outputs = {
            "assets/audio/engines/engine_{}_{}.wav".format(family, variant)
            for family in ENGINE_FAMILIES
            for variant in ENGINE_VARIANTS
        }
        expected_outputs.add(ENGINE_MANIFEST_PATH)
        if set(entry.get("identity", {}).get("output_paths", [])) != expected_outputs:
            self.fail("{} must register exactly twelve WAVs and the family manifest".format(where))

        authoring = entry.get("authoring", {})
        expected_authoring = {
            "agent": "pi implementation worker ff26a92c-b073-4cdf-bc35-ed55f5f8fbfc",
            "provider": "opencode",
            "model": "deepseek-v4.1-flash-free",
            "route": "opencode",
        }
        for key, value in expected_authoring.items():
            if authoring.get(key) != value:
                self.fail("{}.authoring.{} must be {!r}".format(where, key, value))

        generation = entry.get("generation", {})
        expected_generation = {
            "generator": "tools/engine_audio_lab/render_engine_loops.py",
            "recipe_path": "tools/engine_audio_lab/engine_family_recipes.json",
            "regeneration_command": "python3 tools/engine_audio_lab/render_engine_loops.py",
            "seed": 20261203,
        }
        for key, value in expected_generation.items():
            if generation.get(key) != value:
                self.fail("{}.generation.{} must be {!r}".format(where, key, value))

        technical = entry.get("technical", {})
        expected_common = {
            "duration_seconds": 2.0,
            "sample_rate_hz": 48000,
            "channels": 1,
            "bit_depth": 16,
            "frames_per_loop": 96000,
            "loop_start_seconds": 0.0,
            "loop_end_seconds": 2.0,
            "sample_peak_dbfs": -1.5,
        }
        for key, value in expected_common.items():
            if technical.get(key) != value:
                self.fail("{}.technical.{} must be {!r}".format(where, key, value))
        if technical.get("evidence") != ENGINE_EVIDENCE_PATH:
            self.fail("{}.technical.evidence must be {!r}".format(where, ENGINE_EVIDENCE_PATH))
        if "1/1" not in technical.get("measured_checks", "") or "9/9" not in technical.get("measured_checks", ""):
            self.fail("{}.technical.measured_checks must record 1/1 and 9/9".format(where))
        try:
            evidence = (self.root / ENGINE_EVIDENCE_PATH).read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            self.fail("cannot read engine-family evidence: {}".format(exc))
        else:
            for fragment in ("CHECKS_TOTAL=1 CHECKS_FAILED=0", '"detected": 9', "repeat_byte_identical` was `true"):
                if fragment not in evidence:
                    self.fail("engine-family evidence is missing result {!r}".format(fragment))

        try:
            family_manifest = json.loads((self.root / ENGINE_MANIFEST_PATH).read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            self.fail("cannot read engine-family manifest: {}".format(exc))
            return
        loops = family_manifest.get("loops", [])
        if len(loops) != 12:
            self.fail("engine-family manifest must contain twelve loops")
        recorded_loops = technical.get("per_loop", [])
        if len(recorded_loops) != len(loops):
            self.fail("{}.technical.per_loop must contain twelve records".format(where))
            return
        recorded_by_path = {}
        for record in recorded_loops:
            if not isinstance(record, dict):
                self.fail("{}.technical.per_loop records must be objects".format(where))
                return
            key = (record.get("family"), record.get("variant"))
            if key in recorded_by_path:
                self.fail("duplicate engine-family technical record: {!r}".format(key))
            recorded_by_path[key] = record
        for loop in loops:
            key = (loop.get("family"), loop.get("variant"))
            record = recorded_by_path.get(key)
            if record is None:
                self.fail("missing engine-family technical record: {!r}".format(key))
                continue
            for field in ("fundamental_hz", "rms_dbfs", "dc_offset", "peak_dbfs"):
                expected = loop.get(field)
                if field == "peak_dbfs":
                    expected = technical.get("sample_peak_dbfs")
                    if abs(expected - loop[field]) > 1e-12:
                        self.fail("engine-family peak mismatch for {!r}".format(key))
                elif record.get(field) != expected:
                    self.fail("engine-family technical mismatch for {!r}: {}".format(key, field))
        if technical.get("manifest_content_sha256") != family_manifest.get("manifest_content_sha256"):
            self.fail("{}.technical.manifest_content_sha256 disagrees with family manifest".format(where))

    def check_music_candidate(self, entry: dict, where: str) -> None:
        technical = entry.get("technical", {})
        try:
            music_manifest = json.loads((self.root / MUSIC_MANIFEST_PATH).read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            self.fail("cannot read race-theme manifest: {}".format(exc))
            return
        sources = music_manifest.get("source_hashes", {})
        if technical.get("source_sha256") != sources:
            self.fail("{}.technical.source_sha256 disagrees with race-theme manifest".format(where))
        if MUSIC_MANIFEST_PATH in sources:
            self.fail("race-theme source_hashes must not contain a self-referential manifest entry")
        unsigned = dict(music_manifest)
        recorded_content = unsigned.pop("manifest_content_sha256", None)
        canonical = (json.dumps(unsigned, indent=2, sort_keys=True) + "\n").encode("utf-8")
        actual_content = hashlib.sha256(canonical).hexdigest()
        if recorded_content != actual_content:
            self.fail("race-theme manifest content hash does not match its bytes")
        if technical.get("manifest_content_sha256") != recorded_content:
            self.fail("{}.technical.manifest_content_sha256 disagrees with race-theme manifest".format(where))

    def check(self) -> None:
        manifest = self.load_manifest()
        if not manifest:
            return

        if manifest.get("manifest_id") != MANIFEST_ID:
            self.fail("manifest_id must be {!r}".format(MANIFEST_ID))
        if manifest.get("schema_version") != SCHEMA_VERSION:
            self.fail("schema_version must be {!r}".format(SCHEMA_VERSION))

        assets = manifest.get("assets")
        if not isinstance(assets, list) or not assets:
            self.fail("assets must be a non-empty list")
            return
        if manifest.get("registry_status") != "populated":
            self.fail("registry_status must be 'populated' when entries exist")

        open_items = manifest.get("open_items")
        if not isinstance(open_items, list):
            self.fail("open_items must be a list")
        else:
            for item in OPEN_ITEMS:
                if item not in open_items:
                    self.fail("open_items must include {}".format(item))

        ids: dict[str, int] = {}
        output_owners: dict[str, int] = {}

        for index, entry in enumerate(assets):
            where = "assets[{}]".format(index)
            if not isinstance(entry, dict):
                self.fail("{} must be a JSON object".format(where))
                continue

            for key in ENTRY_REQUIRED_KEYS:
                if key not in entry:
                    self.fail("{} is missing required field '{}'".format(where, key))

            entry_id = entry.get("id")
            if entry_id == ENGINE_ENTRY_ID:
                self.check_engine_family(entry, where)
            if entry_id == MUSIC_ENTRY_ID:
                self.check_music_candidate(entry, where)
            if not isinstance(entry_id, str) or not STABLE_ID_RE.match(entry_id):
                self.fail("{} has invalid stable ID {!r}".format(where, entry_id))
            elif entry_id in ids:
                self.fail(
                    "duplicate stable ID {!r} at {} and assets[{}]".format(
                        entry_id, where, ids[entry_id]
                    )
                )
            else:
                ids[entry_id] = index

            authoring = entry.get("authoring")
            if not isinstance(authoring, dict):
                self.fail("{}.authoring must be an object".format(where))
            else:
                for key in AUTHORING_KEYS:
                    if key not in authoring:
                        self.fail("{}.authoring is missing '{}'".format(where, key))
                    elif not isinstance(authoring[key], str):
                        self.fail("{}.authoring.{} must be a string".format(where, key))

            identity = entry.get("identity")
            if not isinstance(identity, dict):
                self.fail("{}.identity must be an object".format(where))
                continue
            source_paths = identity.get("source_paths")
            output_paths = identity.get("output_paths")
            if not isinstance(source_paths, list) or not source_paths:
                self.fail("{}.identity.source_paths must be a non-empty list".format(where))
            else:
                for source in source_paths:
                    if not isinstance(source, str) or not (self.root / source).is_file():
                        self.fail("{} source path does not exist: {!r}".format(where, source))
            if not isinstance(output_paths, list) or not output_paths:
                self.fail("{}.identity.output_paths must be a non-empty list".format(where))
                continue

            hashes = entry.get("hashes")
            if not isinstance(hashes, dict):
                self.fail("{}.hashes must be an object".format(where))
                hashes = {}
            for output in output_paths:
                if not isinstance(output, str):
                    self.fail("{} output path must be a string: {!r}".format(where, output))
                    continue
                if output in output_owners:
                    self.fail(
                        "output path {!r} is claimed by assets[{}] and {}".format(
                            output, output_owners[output], where
                        )
                    )
                else:
                    output_owners[output] = index
                digest = hashes.get(output)
                if digest is None:
                    self.fail("{} has no hash for output {!r}".format(where, output))
                elif not isinstance(digest, str) or not SHA256_RE.match(digest):
                    self.fail("{} hash for {!r} is not sha256:<64 hex>".format(where, output))
                else:
                    actual = self.sha256(output)
                    if actual is not None and "sha256:" + actual != digest:
                        self.fail(
                            "{} hash mismatch for {!r}: recorded {}, actual sha256:{}".format(
                                where, output, digest, actual
                            )
                        )
            for recorded in hashes:
                if recorded not in output_paths:
                    self.fail(
                        "{} records a hash for unlisted output {!r}".format(where, recorded)
                    )

            generation = entry.get("generation")
            if not isinstance(generation, dict):
                self.fail("{}.generation must be an object".format(where))
            else:
                for key in ("generator", "recipe_path", "regeneration_command"):
                    value = generation.get(key)
                    if not isinstance(value, str) or not value.strip():
                        self.fail("{}.generation.{} is required".format(where, key))
                recipe = generation.get("recipe_path")
                if isinstance(recipe, str) and not (self.root / recipe).is_file():
                    self.fail("{}.generation.recipe_path does not exist: {!r}".format(where, recipe))

            rights = entry.get("rights")
            if not isinstance(rights, dict):
                self.fail("{}.rights must be an object".format(where))
            else:
                if rights.get("license_spdx") != "CC0-1.0":
                    self.fail("{}.rights.license_spdx must be CC0-1.0".format(where))
                holder = rights.get("rights_holder_record")
                if not isinstance(holder, str) or not holder.startswith("provenance/"):
                    self.fail("{}.rights.rights_holder_record must be under provenance/".format(where))
                elif not (self.root / holder.split("#", 1)[0]).is_file():
                    self.fail("{}.rights.rights_holder_record does not exist".format(where))
                if rights.get("service_terms_ref") in (None, ""):
                    self.fail("{}.rights.service_terms_ref must be recorded".format(where))

            review = entry.get("review")
            if not isinstance(review, dict):
                self.fail("{}.review must be an object".format(where))
            else:
                if review.get("release_inclusion") is not False:
                    self.fail(
                        "{}.review.release_inclusion must be false until rights and required "
                        "reviews are resolved".format(where)
                    )
                if review.get("status") != "pending":
                    self.fail("{}.review.status must be 'pending' for these candidates".format(where))
                limitations = review.get("limitations")
                if not isinstance(limitations, list) or not limitations:
                    self.fail("{}.review.limitations must be a non-empty list".format(where))
                else:
                    text = " ".join(item for item in limitations if isinstance(item, str))
                    if "OI-01" not in text or "OI-02" not in text or "OI-03" not in text:
                        self.fail(
                            "{}.review.limitations must reference OI-01, OI-02 and OI-03".format(
                                where
                            )
                        )

            lineage = entry.get("lineage")
            if not isinstance(lineage, dict):
                self.fail("{}.lineage must be an object".format(where))
            elif not isinstance(lineage.get("upstream_inputs"), list):
                self.fail("{}.lineage.upstream_inputs must be a list".format(where))

        print("checked {} entries, {} unique output paths".format(len(assets), len(output_owners)))
        engine_entries = [entry for entry in assets if isinstance(entry, dict) and entry.get("id") == ENGINE_ENTRY_ID]
        if len(engine_entries) != 1:
            self.fail("exactly one engine-family candidate entry is required")
        else:
            entry = engine_entries[0]
            wav_count = sum(path.endswith(".wav") for path in entry.get("identity", {}).get("output_paths", []))
            family_count = len(entry.get("technical", {}).get("families", []))
            if wav_count != 12 or family_count != 4:
                self.fail("engine-family entry must record four families and twelve WAV outputs")
        print("engine-family evidence: 4 families, 12 WAVs, 1 manifest, 1/1 technical checks, 9/9 deliberate-failure probes")

    def report(self) -> int:
        if self.failures:
            for failure in self.failures:
                print("FAIL: {}".format(failure))
            print("candidate registry checks: FAIL ({} failure(s))".format(len(self.failures)))
            return 1
        print("candidate registry checks: PASS")
        return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="repository root (default: the checkout containing this tool)",
    )
    args = parser.parse_args(argv)
    root = args.root
    manifest_path = root / "assets" / "manifest.json"
    if not manifest_path.is_file():
        print("FAIL: manifest not found at {}".format(manifest_path))
        return 2
    checker = Checker(root, manifest_path)
    checker.check()
    return checker.report()


if __name__ == "__main__":
    sys.exit(main())
