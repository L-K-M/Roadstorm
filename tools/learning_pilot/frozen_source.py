"""Plain committed archive snapshot for the frozen iteration 3 route.

The frozen source is no longer a Git clone. It is the exact ``git archive``
tar of the explicit commit, read from a Git repository that may
itself be dirty (working-tree and untracked files never enter an archive of a
commit). The tar is kept beside the run, extracted into the run's ``source``
directory and verified by bytes:

- ``bind`` records commit, tree, archive SHA-256 and the extracted tree.
- ``verify`` re-reads the archive and refuses any archive byte, commit
  comment or extracted file byte that differs, before a child process or a
  resume.
- ``bind_child`` is the child's side: it proves that the tree it runs from
  is exactly the verified archive for the bound commit.

Git is only ever read (``rev-parse``, ``archive``) with ``GIT_OPTIONAL_LOCKS=0``;
nothing here writes to a repository. Standard library only.
"""
from __future__ import annotations

import hashlib
import io
import os
import subprocess
import tarfile
from pathlib import Path

ARCHIVE_KIND = "git_archive_extracted"
ARCHIVE_NAME = "source.tar"
SNAPSHOT_NAME = "source"
# The child's PreparedProject opens the coordinator lock below <root>/work.
# Nothing else may appear in a frozen tree that the archive does not contain.
ALLOWED_EXTRA_PREFIXES = ("work",)
_GIT_ENVIRONMENT = {"GIT_OPTIONAL_LOCKS": "0"}


class SourceRefused(RuntimeError):
    pass


def is_commit(value: object) -> bool:
    return isinstance(value, str) and len(value) == 40 and all(c in "0123456789abcdef" for c in value)


def is_sha256(value: object) -> bool:
    return isinstance(value, str) and len(value) == 64 and all(c in "0123456789abcdef" for c in value)


def git_readonly(root: Path, *arguments: str) -> str:
    """Run one read-only Git command in ``root``; any failure refuses the source."""
    completed = subprocess.run(["git", "-C", str(root), *arguments], text=True, capture_output=True,
                               env=dict(os.environ, **_GIT_ENVIRONMENT))
    if completed.returncode:
        raise SourceRefused(f"source is not a usable git checkout: git {' '.join(arguments)}: "
                            f"{completed.stderr.strip()[:500]}")
    return completed.stdout


def archive_commit(source_repo: Path, commit: str) -> tuple[bytes, str]:
    """Return ``(tar bytes, tree)`` of exactly ``commit`` from a read-only repository.

    The repository must be its own toplevel and know the commit. Its HEAD and
    working tree are irrelevant: ``git archive <commit>`` reads objects only.
    """
    if not is_commit(commit):
        raise SourceRefused("--source-commit must be the exact 40-hex commit SHA")
    root = Path(source_repo).resolve()
    toplevel = Path(git_readonly(root, "rev-parse", "--show-toplevel").strip()).resolve()
    if toplevel != root:
        raise SourceRefused(f"source root {root} is not its own git toplevel ({toplevel})")
    resolved = git_readonly(root, "rev-parse", "--verify", f"{commit}^{{commit}}").strip()
    if resolved != commit:
        raise SourceRefused(f"commit {commit} resolved to {resolved}")
    tree = git_readonly(root, "rev-parse", "--verify", f"{commit}^{{tree}}").strip()
    completed = subprocess.run(["git", "-C", str(root), "archive", "--format=tar", commit], capture_output=True,
                               env=dict(os.environ, **_GIT_ENVIRONMENT))
    if completed.returncode:
        raise SourceRefused(f"git archive {commit} failed: {completed.stderr.decode(errors='replace').strip()[:500]}")
    return completed.stdout, tree


def archive_comment(archive: bytes) -> str | None:
    """Commit id ``git archive`` records in the tar's pax global header."""
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        first = tar.next()
        return first.pax_headers.get("comment") if first is not None else None


def archive_members(archive: bytes) -> tuple[dict[str, str], set[str]]:
    """Return ``(file sha256 by relative path, directory paths)``; anything else refuses."""
    files: dict[str, str] = {}
    directories: set[str] = set()
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        for member in tar:
            path = Path(member.name)
            if path.is_absolute() or ".." in path.parts:
                raise SourceRefused(f"archive member escapes the snapshot: {member.name}")
            if member.isdir():
                directories.add(str(path))
                continue
            if not member.isfile():
                raise SourceRefused(f"archive member is not a regular file: {member.name}")
            stream = tar.extractfile(member)
            files[str(path)] = hashlib.sha256(stream.read() if stream else b"").hexdigest()
    return files, directories


def disk_members(root: Path) -> tuple[dict[str, str], set[str]]:
    files: dict[str, str] = {}
    directories: set[str] = set()
    for directory, dirnames, filenames in os.walk(root):
        for name in dirnames:
            path = Path(directory) / name
            relative = str(path.relative_to(root))
            if path.is_symlink():
                files[relative] = "symlink"
            else:
                directories.add(relative)
        for name in filenames:
            path = Path(directory) / name
            files[str(path.relative_to(root))] = (hashlib.sha256(path.read_bytes()).hexdigest()
                                                 if path.is_file() and not path.is_symlink() else "symlink-or-special")
    return files, directories


def tree_failures(files: dict[str, str], directories: set[str], root: Path,
                  *, allowed_extra_prefixes: tuple[str, ...] = ALLOWED_EXTRA_PREFIXES) -> list[str]:
    """Differences between an archive's ``(files, directories)`` and the tree at ``root``."""
    on_disk, disk_directories = disk_members(root)
    failures = [f"missing:{path}" for path in sorted(files) if path not in on_disk]
    failures += [f"changed:{path}" for path in sorted(files) if path in on_disk and on_disk[path] != files[path]]

    def allowed(path: str) -> bool:
        return any(path == prefix or path.startswith(prefix + "/") for prefix in allowed_extra_prefixes)

    failures += [f"extra:{path}" for path in sorted(on_disk) if path not in files and not allowed(path)]
    failures += [f"extra_directory:{path}" for path in sorted(disk_directories)
                 if path not in directories and not allowed(path)]
    return failures


def extract(archive: bytes, destination: Path) -> None:
    destination.mkdir(parents=True, exist_ok=False)
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        try:
            tar.extractall(destination, filter="data")
        except TypeError as error:
            raise SourceRefused(f"this Python cannot extract safely: {error}") from error


def _read_archive(binding: dict) -> bytes:
    path = Path(binding["archive_path"])
    if not path.is_file():
        raise SourceRefused(f"source archive is absent: {path}")
    archive = path.read_bytes()
    if hashlib.sha256(archive).hexdigest() != binding["archive_sha256"]:
        raise SourceRefused(f"source archive bytes changed: {path}")
    if archive_comment(archive) != binding["source_commit"]:
        raise SourceRefused("source archive does not name the bound commit")
    return archive


def bind(source_repo: Path, commit: str, run_dir: Path) -> dict:
    """Archive ``commit`` read-only, keep the tar in ``run_dir``, extract and verify it."""
    run_dir = Path(run_dir)
    archive, tree = archive_commit(source_repo, commit)
    if archive_comment(archive) != commit:
        raise SourceRefused("git archive did not record the requested commit")
    archive_path = run_dir / ARCHIVE_NAME
    snapshot = run_dir / SNAPSHOT_NAME
    run_dir.mkdir(parents=True, exist_ok=True)
    if archive_path.exists() or snapshot.exists():
        raise SourceRefused(f"snapshot already exists below {run_dir}")
    archive_path.write_bytes(archive)
    extract(archive, snapshot)
    binding = {"source_commit": commit, "tree": tree, "root": str(Path(source_repo).resolve()),
               "archive_path": str(archive_path), "archive_sha256": hashlib.sha256(archive).hexdigest(),
               "snapshot": str(snapshot), "snapshot_kind": ARCHIVE_KIND, "frozen": True}
    verify(binding)
    files, _ = archive_members(archive)
    return {**binding, "file_count": len(files)}


def verify(binding: dict) -> None:
    """Refuse unless the archive bytes, its commit and every extracted byte are unchanged."""
    archive = _read_archive(binding)
    files, directories = archive_members(archive)
    failures = tree_failures(files, directories, Path(binding["snapshot"]))
    if failures:
        raise SourceRefused(f"frozen snapshot differs from {binding['archive_sha256'][:12]}: {failures[:20]}")


def bind_child(root: Path, archive_path: Path, archive_sha256: str, commit: str) -> dict:
    """Child side: prove ``root`` is exactly the verified archive of ``commit`` or refuse."""
    if not is_commit(commit):
        raise SourceRefused("--source-commit must be the exact 40-hex commit SHA")
    if not is_sha256(archive_sha256):
        raise SourceRefused("--frozen-archive-sha256 must be a 64-hex SHA-256")
    root = Path(root).resolve()
    binding = {"source_commit": commit, "archive_path": str(Path(archive_path).resolve()),
               "archive_sha256": archive_sha256}
    archive = _read_archive(binding)
    files, directories = archive_members(archive)
    failures = tree_failures(files, directories, root)
    if failures:
        raise SourceRefused(f"running tree {root} is not the frozen archive: {failures[:20]}")
    return {**binding, "root": str(root), "snapshot": str(root), "snapshot_kind": ARCHIVE_KIND,
            "frozen": True, "file_count": len(files)}
