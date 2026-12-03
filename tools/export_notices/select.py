#!/usr/bin/env python3
"""Select, stage and verify deterministic per-platform release notices.

The selection is the committed licenses/notices/index.json content plus the
shared engine Expat text and the project's Unlicense/CC0 texts. It deliberately
does not infer approval from the asset registry or modify any license bytes.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from pathlib import Path, PurePosixPath

VERSION = "4.7.2.stable"
PLATFORMS = ("macos", "windows_x86_64", "linux_x86_64")
INDEX = "licenses/notices/index.json"
PROJECT_NOTICES = (
    ("project.unlicense", "LICENSE", "Unlicense", "Original project code"),
    ("project.cc0", "licenses/CC0-1.0-legalcode.txt", "CC0-1.0", "Original project art/audio dedication"),
)
SHARED_EXPAT = {
    "record_ids": ["component.godot", "component.jolt", "component.brotli", "component.directx_headers"],
    "source": "licenses/GODOT-LICENSE-MIT.txt",
    "license": "Expat",
    "selection_basis": "Shared engine notice for the four Expat inventory records",
}
SELECTION_FILE = "NOTICE_SELECTION.json"


class SelectionError(Exception):
    pass


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_json(value) -> str:
    return json.dumps(value, indent=2, sort_keys=True) + "\n"


def safe_relative(value: str) -> str:
    path = PurePosixPath(value)
    if path.is_absolute() or not path.parts or any(part in ("", ".", "..") for part in path.parts):
        raise SelectionError(f"unsafe relative path: {value!r}")
    if "\\" in value or ":" in value:
        raise SelectionError(f"non-canonical relative path: {value!r}")
    return path.as_posix()


def load_selection(root: Path, platform: str) -> dict:
    if platform not in PLATFORMS:
        raise SelectionError(f"unknown platform: {platform}")
    index_path = root / INDEX
    index = json.loads(index_path.read_text(encoding="utf-8"))
    records = index.get("records")
    if index.get("record_count") != len(records):
        raise SelectionError("notice index record_count does not match records")
    items = []
    for record_id, source, license_name, basis in PROJECT_NOTICES:
        source = safe_relative(source)
        path = root / source
        items.append({
            "record_ids": [record_id], "kind": "project", "source": source,
            "package_path": source, "license": license_name,
            "selection_basis": basis, "sha256": sha256(path),
        })
    expat_source = SHARED_EXPAT["source"]
    items.append({
        **SHARED_EXPAT, "kind": "engine-shared", "package_path": expat_source,
        "sha256": sha256(root / expat_source),
    })
    seen_records = set()
    seen_paths = set()
    package_paths = {item["package_path"] for item in items}
    for record in records:
        if record.get("platform") != platform:
            continue
        source = safe_relative(record["destination"])
        if source in seen_paths:
            raise SelectionError(f"duplicate selected notice path: {source}")
        if not source.startswith(f"licenses/notices/{platform}/"):
            raise SelectionError(f"wrong-platform notice path in index: {source}")
        record_id = f"{record['kind']}.{record['record']}"
        if record_id in seen_records:
            raise SelectionError(f"duplicate selected record: {record_id}")
        seen_records.add(record_id)
        seen_paths.add(source)
        actual = sha256(root / source)
        if actual != record["sha256"]:
            raise SelectionError(f"notice hash differs from index: {source}")
        items.append({
            "record_ids": [record_id], "kind": record["kind"], "source": source,
            "package_path": source, "license": record["license"],
            "selection_basis": "Committed per-platform notice index",
            "sha256": actual,
        })
    for item in items[3:]:
        if item["package_path"] in package_paths:
            raise SelectionError(f"duplicate package path: {item['package_path']}")
        package_paths.add(item["package_path"])
    items.sort(key=lambda item: (item["package_path"], item["record_ids"]))
    expected_index_count = sum(record.get("platform") == platform for record in records)
    if len(seen_records) != expected_index_count:
        raise SelectionError("selected record set is incomplete")
    return {
        "schema_version": 1,
        "godot_version": VERSION,
        "platform": platform,
        "notice_index": INDEX,
        "notice_index_sha256": sha256(index_path),
        "selection_policy": "All committed notices for this platform, shared engine Expat, project Unlicense and CC0",
        "notice_count": len(items),
        "notices": items,
        "limitations": [
            "Selection covers the committed notice index, not a linker-symbol proof of engine contents.",
            "Identical license bytes from different platform directories are indistinguishable after copying; package paths and staged provenance bind the selected platform.",
            "Notice staging is outside Godot's resource pack and does not verify target launch, signing or notarization.",
        ],
    }


def write_manifests(root: Path) -> None:
    for platform in PLATFORMS:
        manifest = load_selection(root, platform)
        (root / "tools/export_notices" / f"selection-{platform}.json").write_text(
            canonical_json(manifest), encoding="utf-8"
        )


def check_manifests(root: Path) -> list[str]:
    failures = []
    for platform in PLATFORMS:
        path = root / "tools/export_notices" / f"selection-{platform}.json"
        expected = canonical_json(load_selection(root, platform))
        if not path.is_file() or path.read_text(encoding="utf-8") != expected:
            failures.append(f"stale or missing selection manifest: {path.relative_to(root)}")
    return failures


def stage(root: Path, platform: str, output: Path, manifest_path: Path | None = None) -> dict:
    expected = load_selection(root, platform)
    if manifest_path is not None and manifest_path.read_bytes() != canonical_json(expected).encode():
        raise SelectionError("selection manifest is stale or has non-canonical bytes")
    if output.exists() and not output.is_dir():
        raise SelectionError(f"package root is not a directory: {output}")
    output.mkdir(parents=True, exist_ok=True)
    for notice in expected["notices"]:
        destination = output / notice["package_path"]
        destination.parent.mkdir(parents=True, exist_ok=True)
        data = (root / notice["source"]).read_bytes()
        if hashlib.sha256(data).hexdigest() != notice["sha256"]:
            raise SelectionError(f"source changed while staging: {notice['source']}")
        try:
            fd = os.open(destination, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
        except FileExistsError as exc:
            raise SelectionError(f"refusing to overwrite packaged notice: {destination}") from exc
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
    selection_destination = output / SELECTION_FILE
    try:
        fd = os.open(selection_destination, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    except FileExistsError as exc:
        raise SelectionError(f"refusing to overwrite packaged selection: {selection_destination}") from exc
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
        stream.write(canonical_json(expected))
    return verify(root, platform, output, manifest_path)


def verify(root: Path, platform: str, package_root: Path, manifest_path: Path | None = None) -> dict:
    expected = load_selection(root, platform)
    if manifest_path is not None and manifest_path.read_bytes() != canonical_json(expected).encode():
        raise SelectionError("selection manifest is stale or has non-canonical bytes")
    if not package_root.is_dir():
        raise SelectionError(f"package root is not a directory: {package_root}")
    missing, corrupt, wrong_platform, provenance = [], [], [], []
    expected_paths = {item["package_path"] for item in expected["notices"]}
    for notice in expected["notices"]:
        path = package_root / notice["package_path"]
        if not path.is_file() or path.is_symlink():
            missing.append(notice["package_path"])
            continue
        if sha256(path) != notice["sha256"]:
            corrupt.append(notice["package_path"])
        other_platforms = [p for p in PLATFORMS if p != platform and f"licenses/notices/{p}/" in notice["package_path"]]
        if other_platforms or f"licenses/notices/{platform}/" not in notice["source"] and notice["kind"] in ("component", "font-mark"):
            wrong_platform.append(notice["package_path"])
    actual = set()
    for directory, dirnames, filenames in os.walk(package_root):
        dirnames.sort()
        for filename in sorted(filenames):
            full = Path(directory) / filename
            relative = full.relative_to(package_root).as_posix()
            if relative == "LICENSE" or relative == SELECTION_FILE or relative.startswith("licenses/"):
                actual.add(relative)
                if any(relative.startswith(f"licenses/notices/{other}/") for other in PLATFORMS if other != platform):
                    wrong_platform.append(relative)
    extra = sorted(actual - expected_paths - {SELECTION_FILE})
    selection_path = package_root / SELECTION_FILE
    if not selection_path.is_file() or selection_path.is_symlink():
        missing.append(SELECTION_FILE)
    elif selection_path.read_bytes() != canonical_json(expected).encode():
        provenance.append(SELECTION_FILE)
    components = []
    for relative in sorted(expected_paths & actual):
        path = package_root / relative
        if path.is_file():
            components.append({"name": relative, "bytes": path.stat().st_size, "sha256": sha256(path)})
    result = {
        "platform": platform, "package_root": str(package_root),
        "expected_count": len(expected_paths), "present_count": len(expected_paths & actual),
        "components": components,
        "missing": sorted(set(missing)), "extra": extra,
        "corrupt": sorted(set(corrupt)), "wrong_platform": sorted(set(wrong_platform)),
        "provenance": sorted(set(provenance)),
        "verdict": "FAIL" if missing or extra or corrupt or wrong_platform or provenance else "PASS",
    }
    return result


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("write")
    sub.add_parser("check")
    stage_parser = sub.add_parser("stage")
    stage_parser.add_argument("--platform", required=True, choices=PLATFORMS)
    stage_parser.add_argument("--output", required=True, type=Path)
    stage_parser.add_argument("--manifest", type=Path)
    verify_parser = sub.add_parser("verify")
    verify_parser.add_argument("--platform", required=True, choices=PLATFORMS)
    verify_parser.add_argument("--package-root", required=True, type=Path)
    verify_parser.add_argument("--manifest", type=Path)
    args = parser.parse_args(argv)
    root = args.root.resolve()
    try:
        if args.command == "write":
            write_manifests(root)
            print("PASS: wrote three deterministic notice selection manifests")
            return 0
        if args.command == "check":
            failures = check_manifests(root)
            if failures:
                raise SelectionError("\n".join(failures))
            print("PASS: three deterministic notice selection manifests match the committed index")
            return 0
        if args.command == "stage":
            result = stage(root, args.platform, args.output.resolve(), args.manifest)
        else:
            result = verify(root, args.platform, args.package_root.resolve(), args.manifest)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0 if result["verdict"] == "PASS" else 1
    except (OSError, ValueError, SelectionError, json.JSONDecodeError) as exc:
        print(f"notice-selection FAIL: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
