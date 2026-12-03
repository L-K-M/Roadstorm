#!/usr/bin/env python3
"""Frozen-source pinning tests: plain committed archive instead of a Git clone.

Bounded, pure Python, no Godot, trainer or probe launch. A throwaway Git
repository is the "dirty shared source": it carries an untracked sentinel and
a tracked modification when the candidate snapshot is archived.

- The exact archive of the explicit commit excludes both and binds commit,
  tree and archive SHA-256; the extracted tree verifies by bytes.
- Bad SHAs, wrong source identity and any mutated frozen file are refused,
  orchestrator side (``iteration3.verify_snapshot``) and child side
  (``frozen_source.bind_child``).
- The real matrix runner stages exactly the verified archive on the frozen
  route and never copies a working-tree overlay over it.
- The unfrozen development rerun is bound in place and never claims frozen.
"""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import frozen_source  # noqa: E402
import iteration3  # noqa: E402
import ppo_pilot  # noqa: E402

RUNNER = ROOT / "tools/learning_eval_lab/run_intent_matrix.sh"
COMMIT_FILES = {
    "project.godot": "; fixture project\n",
    "src/learning/roadstormer_policy.gd": "extends Node\n",
    "src/race/classic_planner.gd": "class_name ClassicPlanner\n",
    "tools/learning_pilot/m4b_validation_v2.json": "{}\n",
    "tools/learning_eval_lab/validate_intent_matrix.gd": "extends SceneTree\n",
    "tools/learning_eval_lab/learning_eval_lab.gd": "extends RefCounted\n",
}
SENTINEL = "assets/audio/themes/untracked_sentinel.txt"
# A second repository with different content: identical bytes, author, message and
# second would otherwise reproduce the very same commit SHA.
OTHER_FILES = {**COMMIT_FILES, "extra.txt": "another commit\n"}
GIT = ["git", "-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false"]


def git(root: Path, *arguments: str) -> str:
    completed = subprocess.run([*GIT, "-C", str(root), *arguments], text=True, capture_output=True, check=True)
    return completed.stdout.strip()


def make_repository(root: Path, files: dict[str, str]) -> str:
    for relative, content in files.items():
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text(content)
    git(root, "init", "-q")
    git(root, "add", "-A")
    git(root, "commit", "-q", "-m", "fixture")
    return git(root, "rev-parse", "HEAD")


def dirty(root: Path) -> None:
    (root / SENTINEL).parent.mkdir(parents=True, exist_ok=True)
    (root / SENTINEL).write_text("untracked music sentinel\n")
    (root / "src/race/classic_planner.gd").write_text("class_name DirtyWorkingTree\n")


class RepositoryCase(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.base = Path(self.temporary.name)
        self.repo = self.base / "shared"
        self.commit = make_repository(self.repo, COMMIT_FILES)
        dirty(self.repo)

    def tearDown(self) -> None:
        self.temporary.cleanup()


class ArchiveBindingTests(RepositoryCase):
    def test_exact_archive_from_dirty_source_excludes_sentinel_and_binds_identity(self) -> None:
        binding = iteration3.bind_snapshot(self.repo, self.commit, self.base / "run", allow_unfrozen=False)
        self.assertEqual(binding["snapshot_kind"], frozen_source.ARCHIVE_KIND)
        self.assertTrue(binding["frozen"])
        self.assertEqual(binding["source_commit"], self.commit)
        self.assertEqual(binding["tree"], git(self.repo, "rev-parse", f"{self.commit}^{{tree}}"))
        archive = Path(binding["archive_path"]).read_bytes()
        self.assertEqual(binding["archive_sha256"], hashlib.sha256(archive).hexdigest())
        self.assertEqual(frozen_source.archive_comment(archive), self.commit)
        self.assertEqual(binding["file_count"], len(COMMIT_FILES))
        snapshot = Path(binding["snapshot"])
        self.assertFalse((snapshot / SENTINEL).exists())
        self.assertEqual((snapshot / "src/race/classic_planner.gd").read_text(), COMMIT_FILES["src/race/classic_planner.gd"])
        self.assertEqual(sorted(str(p.relative_to(snapshot)) for p in snapshot.rglob("*") if p.is_file()), sorted(COMMIT_FILES))
        self.assertEqual(iteration3.child_source_arguments(binding),
                         ["--frozen-archive", binding["archive_path"], "--frozen-archive-sha256", binding["archive_sha256"]])
        iteration3.verify_snapshot(binding)
        child = frozen_source.bind_child(snapshot, Path(binding["archive_path"]), binding["archive_sha256"], self.commit)
        self.assertTrue(child["frozen"])
        self.assertEqual(child["snapshot_kind"], frozen_source.ARCHIVE_KIND)
        self.assertEqual(ppo_pilot.frozen_matrix_arguments(child),
                         {"frozen_archive": Path(Path(binding["archive_path"]).resolve()),
                          "frozen_archive_sha256": binding["archive_sha256"]})
        # A second commit in the shared source does not change the bound archive.
        (self.repo / "src/race/classic_planner.gd").write_text("class_name Later\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", "later")
        again = iteration3.bind_snapshot(self.repo, self.commit, self.base / "run2", allow_unfrozen=False)
        self.assertEqual(again["archive_sha256"], binding["archive_sha256"])
        self.assertEqual(again["tree"], binding["tree"])

    def test_bad_sha_wrong_source_identity_and_mutated_frozen_source_are_refused(self) -> None:
        binding = iteration3.bind_snapshot(self.repo, self.commit, self.base / "run", allow_unfrozen=False)
        snapshot = Path(binding["snapshot"])
        archive_path = Path(binding["archive_path"])
        archive = archive_path.read_bytes()
        other = make_repository(self.base / "other", OTHER_FILES)
        self.assertNotEqual(other, self.commit)
        with self.assertRaisesRegex(iteration3.SourceRefused, "40-hex"):
            iteration3.bind_snapshot(self.repo, "HEAD", self.base / "x1", allow_unfrozen=False)
        with self.assertRaisesRegex(iteration3.SourceRefused, "not a usable git checkout"):
            iteration3.bind_snapshot(self.repo, "0" * 40, self.base / "x2", allow_unfrozen=False)
        with self.assertRaisesRegex(iteration3.SourceRefused, "toplevel"):
            iteration3.bind_snapshot(self.repo / "src", self.commit, self.base / "x3", allow_unfrozen=False)
        with self.assertRaisesRegex(iteration3.SourceRefused, "not a usable git checkout"):
            iteration3.bind_snapshot(self.base / "plain", self.commit, self.base / "x4", allow_unfrozen=False)
        with self.assertRaisesRegex(iteration3.SourceRefused, "already exists"):
            iteration3.bind_snapshot(self.repo, self.commit, self.base / "run", allow_unfrozen=False)
        # Wrong source identity on the child side: a foreign archive or commit comment.
        with self.assertRaisesRegex(iteration3.SourceRefused, "64-hex"):
            frozen_source.bind_child(snapshot, archive_path, "short", self.commit)
        with self.assertRaisesRegex(iteration3.SourceRefused, "bytes changed"):
            frozen_source.bind_child(snapshot, archive_path, "0" * 64, self.commit)
        with self.assertRaisesRegex(iteration3.SourceRefused, "does not name"):
            frozen_source.bind_child(snapshot, archive_path, binding["archive_sha256"], other)
        foreign = make_repository(self.base / "foreign", OTHER_FILES)
        foreign_archive = subprocess.run([*GIT, "-C", str(self.base / "foreign"), "archive", "--format=tar", foreign],
                                         capture_output=True, check=True).stdout
        foreign_path = self.base / "foreign.tar"
        foreign_path.write_bytes(foreign_archive)
        with self.assertRaisesRegex(iteration3.SourceRefused, "does not name"):
            frozen_source.bind_child(snapshot, foreign_path, hashlib.sha256(foreign_archive).hexdigest(), self.commit)
        with self.assertRaisesRegex(iteration3.SourceRefused, "not the frozen archive"):
            frozen_source.bind_child(snapshot, foreign_path, hashlib.sha256(foreign_archive).hexdigest(), foreign)
        # Mutated frozen source: changed, extra, extra directory and missing files.
        planner = snapshot / "src/race/classic_planner.gd"
        original = planner.read_bytes()
        planner.write_text("class_name Mutated\n")
        with self.assertRaisesRegex(iteration3.SourceRefused, "changed:src/race/classic_planner.gd"):
            iteration3.verify_snapshot(binding)
        planner.write_bytes(original)
        (snapshot / "tools/learning_pilot/json.py").write_text("raise SystemExit('shadow')\n")
        with self.assertRaisesRegex(iteration3.SourceRefused, "extra:tools/learning_pilot/json.py"):
            iteration3.verify_snapshot(binding)
        (snapshot / "tools/learning_pilot/json.py").unlink()
        (snapshot / "tools/learning_pilot/numpy").mkdir()
        with self.assertRaisesRegex(iteration3.SourceRefused, "extra_directory:tools/learning_pilot/numpy"):
            iteration3.verify_snapshot(binding)
        (snapshot / "tools/learning_pilot/numpy").rmdir()
        (snapshot / "src/learning/roadstormer_policy.gd").unlink()
        with self.assertRaisesRegex(iteration3.SourceRefused, "missing:src/learning/roadstormer_policy.gd"):
            frozen_source.bind_child(snapshot, archive_path, binding["archive_sha256"], self.commit)
        (snapshot / "src/learning/roadstormer_policy.gd").write_text(COMMIT_FILES["src/learning/roadstormer_policy.gd"])
        # The child's coordinator lock below work/ is the one tolerated addition.
        (snapshot / "work/agents/coordinator").mkdir(parents=True)
        (snapshot / "work/agents/coordinator/godot-test.lock").write_text("")
        iteration3.verify_snapshot(binding)
        # Mutated archive bytes.
        archive_path.write_bytes(archive + b"\0")
        with self.assertRaisesRegex(iteration3.SourceRefused, "archive bytes changed"):
            iteration3.verify_snapshot(binding)
        archive_path.write_bytes(archive)
        iteration3.verify_snapshot(binding)


class UnfrozenDevelopmentTests(RepositoryCase):
    def test_in_place_rerun_is_bound_to_the_commit_and_never_claims_frozen(self) -> None:
        clean = self.base / "clean"
        clean_commit = make_repository(clean, COMMIT_FILES)
        for repository, commit in ((self.repo, self.commit), (clean, clean_commit)):
            binding = iteration3.bind_snapshot(repository, commit, self.base / f"run-{repository.name}", allow_unfrozen=True)
            self.assertEqual(binding["snapshot_kind"], "in_place_unfrozen_check_only")
            self.assertFalse(binding["frozen"])
            self.assertEqual(binding["snapshot"], str(repository.resolve()))
            self.assertEqual(iteration3.child_source_arguments(binding), ["--allow-unfrozen-source"])
            self.assertEqual(ppo_pilot.frozen_matrix_arguments(binding), {})
        self.assertEqual(self.base.joinpath("run-shared").exists(), False)
        (clean / "later.txt").write_text("later\n")
        git(clean, "add", "-A")
        git(clean, "commit", "-q", "-m", "later")
        with self.assertRaisesRegex(iteration3.SourceRefused, "not the bound commit"):
            iteration3.bind_snapshot(self.repo, git(clean, "rev-parse", "HEAD"), self.base / "run", allow_unfrozen=True)
        with self.assertRaisesRegex(iteration3.SourceRefused, "unknown snapshot kind"):
            iteration3.child_source_arguments({"snapshot_kind": "git_clone_detached_at_commit"})


class FrozenMatrixRunnerTests(RepositoryCase):
    """The real run_intent_matrix.sh on the frozen route, stopped at a fake engine."""

    def setUp(self) -> None:
        super().setUp()
        self.binding = iteration3.bind_snapshot(self.repo, self.commit, self.base / "run", allow_unfrozen=False)
        # A dirty project root and a dirty runner directory: on the frozen route
        # neither may be copied over the archived stage.
        self.project = self.base / "dirty-project"
        shutil.copytree(self.repo, self.project)
        self.fake_godot = self.base / "fake-godot"
        self.fake_godot.write_text('#!/bin/sh\ncase "$1" in --version) echo 4.7.2.stable.official.ed1daf0bf; exit 0;; esac\n'
                                   'echo "FAKE_GODOT_IMPORT_FAILED" >&2; exit 1\n')
        self.fake_godot.chmod(0o755)
        self.actor = self.base / "actor.json"
        self.actor.write_text("{}")

    def runner(self, archive: Path, sha256: str, commit: str) -> subprocess.CompletedProcess:
        environment = dict(os.environ, KEEP_SCRATCH="1")
        return subprocess.run([str(RUNNER), "--project", str(self.project), "--godot", str(self.fake_godot),
                               "--intent-actor", str(self.actor), "--matrix", "midpoint", "--output",
                               str(self.base / "matrix.json"), "--timeout", "30", "--no-lock", "--source-commit", commit,
                               "--source-archive", str(archive), "--source-archive-sha256", sha256,
                               "--stage-dir", str(self.base / "stage"), "--log", str(self.base / "matrix.log")],
                              text=True, capture_output=True, env=environment, cwd=str(self.base))

    def test_frozen_route_stages_the_verified_archive_and_refuses_bad_sha_or_identity(self) -> None:
        archive = Path(self.binding["archive_path"])
        completed = self.runner(archive, self.binding["archive_sha256"], self.commit)
        self.assertEqual(completed.returncode, 1, completed.stdout + completed.stderr)
        self.assertIn("route=verified-archive", completed.stdout)
        self.assertIn("import failed", completed.stdout)
        self.assertIn("FAKE_GODOT_IMPORT_FAILED", completed.stderr)
        # The import failure exits before the runner echoes its scratch path;
        # KEEP_SCRATCH=1 still leaves the stage below --stage-dir.
        stage = next((self.base / "stage").glob("intent-matrix-stage.*"))
        staged = stage / "src"
        self.assertEqual(hashlib.sha256((stage / "source.tar").read_bytes()).hexdigest(), self.binding["archive_sha256"])
        self.assertIn("overlay paths differing from source: none", completed.stdout)
        for relative, content in COMMIT_FILES.items():
            self.assertEqual((staged / relative).read_text(), content, relative)
        self.assertFalse((staged / SENTINEL).exists())
        self.assertNotEqual((staged / "tools/learning_eval_lab/validate_intent_matrix.gd").read_text(),
                            (RUNNER.parent / "validate_intent_matrix.gd").read_text())
        self.assertFalse((staged / "tools/learning_eval_lab/run_intent_matrix.sh").exists())
        shutil.rmtree(stage)
        for sha256, commit, message in (("0" * 64, self.commit, "SHA-256 mismatch"),
                                        (self.binding["archive_sha256"], "f" * 40, "does not name commit")):
            with self.subTest(message=message):
                completed = self.runner(archive, sha256, commit)
                self.assertEqual(completed.returncode, 2)
                self.assertIn(message, completed.stderr)
                self.assertNotIn("scratch: ", completed.stdout)
        environment = dict(os.environ, KEEP_SCRATCH="1")
        completed = subprocess.run([str(RUNNER), "--project", str(self.project), "--godot", str(self.fake_godot),
                                    "--intent-actor", str(self.actor), "--matrix", "midpoint", "--source-commit", self.commit,
                                    "--source-archive", str(archive)], text=True, capture_output=True, env=environment)
        self.assertEqual(completed.returncode, 2)
        self.assertIn("required together", completed.stderr)
        with self.assertRaisesRegex(ValueError, "together"):
            ppo_pilot.run_intent_matrix(self.actor, "midpoint", self.base / "m.json", project=Path(self.binding["snapshot"]),
                                        godot="godot", timeout=60, source_commit=self.commit, frozen_archive=archive)
        with self.assertRaisesRegex(ppo_pilot.TrainingValidationError, "Godot not found"):
            ppo_pilot.run_intent_matrix(self.actor, "midpoint", self.base / "m.json", project=Path(self.binding["snapshot"]),
                                        godot=str(self.base / "no-godot"), timeout=60, source_commit=self.commit,
                                        **ppo_pilot.frozen_matrix_arguments(self.binding))


if __name__ == "__main__":
    unittest.main(verbosity=2)
