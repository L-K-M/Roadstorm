#!/usr/bin/env python3
from __future__ import annotations

import base64
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest


HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("audit_environment", HERE / "audit_environment.py")
audit_environment = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(audit_environment)


class DistributionFixture:
    def __init__(self, root: Path, files: dict[str, bytes], record: list[tuple[str, str, str]]) -> None:
        self.root = root
        self._files = files
        self.record = record
        self.metadata = {"Name": "fixture"}

    def locate_file(self, relative: str | Path) -> Path:
        return self.root / relative

    def read_text(self, name: str) -> str:
        if name != "RECORD":
            raise KeyError(name)
        lines = [",".join(row) for row in self.record]
        return "\n".join(lines) + "\n"

    @property
    def files(self) -> list[Path]:
        return [Path(name) for name in self._files]


class AuditTests(unittest.TestCase):
    def test_lock_parser_preserves_all_hashes_and_canonical_names(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.lock"
            path.write_text(
                "# comment\n"
                "Foo_Bar==1.2.3 \\\n"
                "    --hash=sha256:" + "a" * 64 + " \\\n"
                "    --hash=sha256:" + "b" * 64 + "\n"
                "other==2.0.0 --hash=sha256:" + "c" * 64 + "\n"
            )
            packages = audit_environment.parse_lock(path)
        self.assertEqual(set(packages), {"foo-bar", "other"})
        self.assertEqual(packages["foo-bar"]["version"], "1.2.3")
        self.assertEqual(packages["foo-bar"]["hashes"], ["a" * 64, "b" * 64])

    def test_lock_parser_refuses_duplicate_and_hashless_packages(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.lock"
            for content in (
                "foo==1.0 --hash=sha256:" + "a" * 64 + "\nfoo==2.0 --hash=sha256:" + "b" * 64 + "\n",
                "foo==1.0\n",
            ):
                path.write_text(content)
                with self.assertRaises(ValueError):
                    audit_environment.parse_lock(path)

    def test_direct_pin_parser_canonicalizes_names_and_refuses_duplicates(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.in"
            path.write_text("# direct pins\nPyTorch==2.5.1\nstable_baselines3==2.4.0\n")
            self.assertEqual(
                audit_environment.parse_direct_pins(path),
                {"pytorch": "2.5.1", "stable-baselines3": "2.4.0"},
            )
            path.write_text("stable_baselines3==2.4.0\nstable-baselines3==2.4.0\n")
            with self.assertRaises(ValueError):
                audit_environment.parse_direct_pins(path)

    def test_record_verification_detects_mismatch_missing_and_escape(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            data = b"fixture\n"
            (root / "payload.txt").write_bytes(data)
            encoded = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
            distribution = DistributionFixture(
                root,
                {"payload.txt": data},
                [("payload.txt", "sha256=" + encoded, str(len(data))), ("missing.txt", "", "")],
            )
            result = audit_environment.verify_record(distribution, root)
            self.assertEqual(result["checked"], 1)
            self.assertEqual(result["missing"], ["missing.txt"])
            distribution.record.append(("../escape.txt", "", ""))
            result = audit_environment.verify_record(distribution, root)
            self.assertEqual(len(result["unsafe"]), 1)
            distribution.record.pop()
            result = audit_environment.verify_record(distribution, root)
            self.assertEqual(result["unsafe"], [])

    def test_record_verification_detects_changed_bytes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            data = b"original\n"
            path = root / "payload.txt"
            path.write_bytes(data)
            encoded = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
            distribution = DistributionFixture(root, {"payload.txt": data}, [("payload.txt", "sha256=" + encoded, "")])
            path.write_bytes(b"changed\n")
            result = audit_environment.verify_record(distribution, root)
            self.assertEqual(len(result["mismatches"]), 1)

    def test_record_verification_reports_invalid_size_without_raising(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            data = b"fixture\n"
            (root / "payload.txt").write_bytes(data)
            encoded = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
            distribution = DistributionFixture(
                root,
                {"payload.txt": data},
                [("payload.txt", "sha256=" + encoded, "not-an-int")],
            )
            result = audit_environment.verify_record(distribution, root)
            self.assertEqual(result["checked"], 1)
            self.assertEqual(result["mismatches"][0]["reason"], "invalid recorded size")

    def test_output_directory_guard_refuses_files_and_nonempty_directories(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            output_file = root / "output.txt"
            output_file.write_text("keep\n")
            with self.assertRaisesRegex(ValueError, "must be a directory"):
                audit_environment.ensure_output_directory(output_file)
            nonempty = root / "nonempty"
            nonempty.mkdir()
            (nonempty / "keep.txt").write_text("keep\n")
            with self.assertRaisesRegex(ValueError, "new or empty"):
                audit_environment.ensure_output_directory(nonempty)
            empty = root / "empty"
            audit_environment.ensure_output_directory(empty)
            self.assertTrue(empty.is_dir())

    def test_source_input_guard_lists_missing_files(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            present = root / "present.txt"
            present.write_text("present\n")
            with self.assertRaisesRegex(ValueError, "missing.txt"):
                audit_environment.require_source_inputs(root, [present, root / "missing.txt"])

    def test_notice_candidates_copy_text_but_exclude_code(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            files = {
                "fixture.dist-info/licenses/LICENSE": b"license\n",
                "fixture.dist-info/NOTICE": b"notice\n",
                "fixture/licenses/_spdx.py": b"SPDX = {}\n",
            }
            for relative, data in files.items():
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            distribution = DistributionFixture(root, files, [])
            notices, excluded = audit_environment.notice_candidates(distribution, root)
            self.assertEqual([item["path"] for item in notices], ["fixture.dist-info/NOTICE", "fixture.dist-info/licenses/LICENSE"])
            self.assertEqual(excluded, ["fixture/licenses/_spdx.py"])

    def test_actor_checksum_requires_finite_data_only_tensors(self) -> None:
        tensors = [{"name": "weight", "shape": [1, 1], "values": [0.5]}]
        model = {"tensors": tensors, "checksum": audit_environment.canonical_json(tensors).hex()}
        self.assertEqual(audit_environment.tensor_checksum(model), hashlib.sha256(audit_environment.canonical_json(tensors)).hexdigest())
        model["tensors"][0]["values"] = [float("nan")]
        with self.assertRaises(ValueError):
            audit_environment.tensor_checksum(model)
        model["tensors"][0]["values"] = [0.5]
        model["tensors"][0]["code"] = "raise SystemExit(1)"
        with self.assertRaises(ValueError):
            audit_environment.tensor_checksum(model)

    def test_model_audit_binds_actor_card_and_summary_hashes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            tensors = [{"name": "weight", "shape": [1, 1], "values": [0.5]}]
            actor = {
                "schema": "fixture.actor.v1",
                "architecture": {"parameter_count": 1},
                "tensors": tensors,
                "checksum": hashlib.sha256(audit_environment.canonical_json(tensors)).hexdigest(),
            }
            actor_path = root / "actor.json"
            actor_path.write_text(json.dumps(actor))
            digest = audit_environment.sha256_file(actor_path)
            card_path = root / "model_card.json"
            card_path.write_text(json.dumps({"model_sha256": digest, "license": "CC0", "source_sha256": {"requirements.lock": "a" * 64}}))
            summary_path = root / "summary.json"
            summary_path.write_text(json.dumps({"artifact_hashes": {"actor.json": digest}}))
            result = audit_environment.audit_model_artifact(actor_path, card_path, summary_path)
            self.assertTrue(result["checksum_matches"])
            self.assertTrue(result["card_model_matches"])
            self.assertTrue(result["has_lock_hash"])
            self.assertFalse(result["has_environment_hash"])
            self.assertEqual(result["summary_artifact_hashes"]["actor.json"]["actual"], digest)


if __name__ == "__main__":
    unittest.main(verbosity=2)
