#!/usr/bin/env python3
"""Reconcile pinned desktop export templates against the Godot notice inventory.

Stdlib only. ZIP members are streamed for hashes and searched for literal
component markers; nothing is extracted or executed. Literal marker matches
establish presence, not exhaustive component absence. Source-tree entries in
GODOT-COPYRIGHT-INVENTORY.txt are not themselves shipped notice files.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import zipfile
from pathlib import Path

VERSION = "4.7.2.stable"
PLATFORMS = ("macos", "windows_x86_64", "linux_x86_64")
CHUNK = 1024 * 1024

# Explicitly bounded candidate set. Platform gates follow Godot's desktop
# backends, but the scan remains conservative: no marker means unverified,
# never proof that the component is absent from a linked binary.
COMPONENTS = (
    ("godot", "Files: *", "Expat", ("Inter Project", "Godot Engine")),
    ("jolt", "Files: thirdparty/jolt_physics/*", "Expat", ("Jorrit Rouwe", "Jolt Physics")),
    ("icu4c", "Files: thirdparty/icu4c/*", "Unicode", ("ICU",)),
    ("droid_sans", "Files: thirdparty/fonts/DroidSans*.woff2", "Apache-2.0", ("DroidSans", "Droid Sans")),
    ("inter", "Files: thirdparty/fonts/Inter*.woff2", "OFL-1.1", ("Inter Project",)),
    ("jetbrains_mono", "Files: thirdparty/fonts/JetBrainsMono_Regular.woff2", "OFL-1.1", ("JetBrains Mono",)),
    ("noto_sans", "Files: thirdparty/fonts/NotoSans*.woff2", "OFL-1.1", ("Noto Sans",)),
    ("open_sans", "Files: thirdparty/fonts/OpenSans*.woff2", "OFL-1.1", ("Open Sans",)),
    ("vazirmatn", "Files: thirdparty/fonts/Vazirmatn*.woff2", "OFL-1.1", ("Vazirmatn",)),
    ("basis_universal", "Files: thirdparty/basis_universal/*", "Apache-2.0", ("basisu", "Basis Universal")),
    ("brotli", "Files: thirdparty/brotli/*", "Expat", ("Brotli",)),
    ("astcenc", "Files: thirdparty/astcenc/*", "Apache-2.0", ("astcenc", "ASTC Encoder")),
    ("freetype", "Files: thirdparty/freetype/*", "FTL", ("FreeType", "freetype")),
    ("harfbuzz", "Files: thirdparty/harfbuzz/*", "HarfBuzz", ("HarfBuzz", "harfbuzz")),
    ("libpng", "Files: thirdparty/libpng/*", "Zlib", ("libpng",)),
    ("libjpeg_turbo", "Files: thirdparty/libjpeg-turbo/*", "BSD-3-clause and IJG", ("libjpeg-turbo",)),
    ("libwebp", "Files: thirdparty/libwebp/*", "BSD-3-clause", ("WebP", "libwebp")),
    ("libogg", "Files: thirdparty/libogg/*", "BSD-3-clause", ("Ogg", "libogg")),
    ("libvorbis", "Files: thirdparty/libvorbis/*", "BSD-3-clause", ("Vorbis", "libvorbis")),
    ("libtheora", "Files: thirdparty/libtheora/*", "BSD-3-clause", ("Theora", "libtheora")),
    ("dr_libs", "Files: thirdparty/dr_libs/*", "Unlicense or MIT-0", ("dr_wav", "dr_mp3", "dr_flac")),
    ("tinyexr", "Files: thirdparty/tinyexr/*", "BSD-3-clause", ("tinyexr", "TinyEXR")),
    ("vulkan", "Files: thirdparty/vulkan/*", "Apache-2.0", ("Vulkan",)),
    ("angle", "Files: thirdparty/angle/*", "BSD-3-clause", ("ANGLE",)),
    ("directx_headers", "Files: thirdparty/directx_headers/*", "Expat", ("DirectX-Headers", "directx_headers")),
)
WINDOWS_ONLY = {"angle", "directx_headers"}
LINUX_ONLY = {"vulkan"}


def sha_stream(stream):
    digest = hashlib.sha256()
    while True:
        data = stream.read(CHUNK)
        if not data:
            return digest.hexdigest()
        digest.update(data)


def sha_file(path):
    with path.open("rb") as stream:
        return sha_stream(stream)


def marker_hits(data, markers):
    return sorted({m for m in markers if m.encode() in data})


def scan_stream(stream, markers):
    # Retain a small overlap so markers spanning read boundaries are found.
    hits = set()
    overlap = b""
    max_marker = max(map(len, markers))
    while True:
        data = stream.read(CHUNK)
        if not data:
            return sorted(hits)
        hits.update(marker_hits(overlap + data, markers))
        overlap = (overlap + data)[-(max_marker + 1):]


def parse_inventory(text):
    paragraphs = re.split(r"\n\s*\n", text)
    blocks = {}
    licenses = set()
    for paragraph in paragraphs:
        files = re.findall(r"^Files:\s*(.+)$", paragraph, re.M)
        names = re.findall(r"^License:\s*(.+)$", paragraph, re.M)
        if files and names:
            for pattern in files[0].splitlines():
                blocks[pattern.strip().removeprefix("Files: ")] = (names[0].strip(), paragraph)
        if not files and names and "License:" in paragraph:
            # Standalone paragraphs beginning with License: contain legal text.
            licenses.add(names[0].strip())
    return blocks, licenses


def source_paths(root):
    template = root / "work/agents/coordinator/toolchain-m01/prefix/export_templates" / VERSION
    return template / "version.txt", template / "macos.zip", template / "windows_release_x86_64.exe", template / "linux_release.x86_64"


def component_records(platform, hits_by_component, blocks, license_texts, notices):
    records = []
    for name, pattern, license_name, markers in COMPONENTS:
        hits = hits_by_component.get(name, [])
        applicable = bool(hits) or name not in WINDOWS_ONLY | LINUX_ONLY or (platform == "windows_x86_64" and name in WINDOWS_ONLY) or (platform == "linux_x86_64" and name in LINUX_ONLY)
        block = blocks.get(pattern.removeprefix("Files: "))
        entry = {
            "component": name,
            "inventory_status": "matched" if block and block[0] == license_name else "missing",
            "inventory_legal_text_status": "present" if license_name in license_texts else "missing",
            "applicability": "applicable" if applicable else "not_applicable",
            "evidence": "literal_marker_match" if hits else "not_verified_by_literal_scan",
            "markers": hits,
            "license": license_name if applicable else None,
            "inventory_source": f"licenses/GODOT-COPYRIGHT-INVENTORY.txt: {pattern}",
            "notice_source": notices.get(license_name) if applicable else None,
        }
        if not applicable:
            status = "not_applicable"
        elif block and block[0] == license_name and license_name in license_texts and license_name in notices:
            status = "present"
        else:
            status = "missing"
        entry["notice_status"] = status
        records.append(entry)
    return records


def build(root, omitted_notices=()):
    version_path, mac_zip, windows, linux = source_paths(root)
    inventory_path = root / "licenses/GODOT-COPYRIGHT-INVENTORY.txt"
    mit_path = root / "licenses/GODOT-LICENSE-MIT.txt"
    if version_path.read_text().strip() != VERSION:
        raise ValueError(f"Unexpected template version in {version_path}")
    blocks, license_texts = parse_inventory(inventory_path.read_text())
    notices = {} if "Expat" in omitted_notices else {"Expat": "licenses/GODOT-LICENSE-MIT.txt"}
    for name in sorted(license_texts - {"Expat"}):
        path = root / "licenses" / f"GODOT-INVENTORY-{name}.txt"
        # Only a separately copied legal text counts as a shipped notice.
        if path.is_file():
            notices[name] = str(path.relative_to(root))
    result = {
        "schema_version": 1,
        "godot_version": VERSION,
        "version_file": {"path": f"work/agents/coordinator/toolchain-m01/prefix/export_templates/{VERSION}/version.txt", "sha256": sha_file(version_path)},
        "version_sha256": sha_file(version_path),
        "inventory_sha256": sha_file(inventory_path),
        "limitations": [
            "Component list is a bounded candidate set with literal marker evidence, not a linked-symbol inventory.",
            "A missing marker is not proof of component absence.",
            "Embedded resources are not extracted; embedded font file names cannot be enumerated.",
            "Inventory paragraph coverage and shipped notice coverage are tracked separately.",
        ],
        "platforms": {},
    }
    for platform, binary in (("macos", mac_zip), ("windows_x86_64", windows), ("linux_x86_64", linux)):
        if platform == "macos":
            hits_by_component = {name: set() for name, *_ in COMPONENTS}
            members = []
            all_markers = tuple({m for *_, markers in COMPONENTS for m in markers})
            with zipfile.ZipFile(binary) as archive:
                for info in archive.infolist():
                    if info.is_dir():
                        continue
                    with archive.open(info) as stream:
                        digest = sha_stream(stream)
                    if info.filename.endswith("universal"):
                        with archive.open(info) as stream:
                            hits = set(scan_stream(stream, all_markers))
                        for name, _, _, markers in COMPONENTS:
                            hits_by_component[name].update(hits.intersection(markers))
                    members.append({"path": info.filename, "size": info.file_size, "sha256": digest})
            hits_by_component = {name: sorted(hits) for name, hits in hits_by_component.items()}
            files = [{"path": binary.name, "size": binary.stat().st_size, "sha256": sha_file(binary)}]
            records = component_records(platform, hits_by_component, blocks, license_texts, notices)
        else:
            all_markers = tuple({m for *_, markers in COMPONENTS for m in markers})
            with binary.open("rb") as stream:
                digest = sha_stream(stream)
            with binary.open("rb") as stream:
                hits = set(scan_stream(stream, all_markers))
            hits_by_component = {name: sorted(hits.intersection(markers)) for name, _, _, markers in COMPONENTS}
            records = component_records(platform, hits_by_component, blocks, license_texts, notices)
            files = [{"path": binary.name, "size": binary.stat().st_size, "sha256": digest}]
            members = []
        # Ensure the primary MIT notice itself exists; this is checked even if
        # the inventory parser finds the broad Expat paragraph.
        if not mit_path.is_file():
            for record in records:
                if record["component"] == "godot":
                    record["notice_status"] = "missing"
        counts = {status: sum(r["notice_status"] == status for r in records) for status in ("present", "missing", "not_applicable")}
        result["platforms"][platform] = {"files": files, "archive_members": members, "components": records, "notice_counts": counts}
    return result


def render(result, platform):
    data = result["platforms"][platform]
    lines = [f"# {platform} export notice manifest ({VERSION})", "", "Generated by `python3 tools/export_notices/reconcile.py --check`; do not edit by hand.", "", "## Files", "", "| File | Bytes | SHA-256 |", "| --- | ---: | --- |"]
    for item in data["files"] + data["archive_members"]:
        lines.append(f"| `{item['path']}` | {item['size']} | `{item['sha256']}` |")
    lines += ["", "## Component reconciliation", "", "`present` means the matching inventory paragraph, license text and separate notice copy exist. It is not proof that the component is shipped. Literal scans establish presence only.", "", "| Component | Applicability | Evidence | License | Status | Notice source |", "| --- | --- | --- | --- | --- | --- |"]
    for item in data["components"]:
        evidence = ", ".join(item["markers"]) or "unverified"
        lines.append(f"| {item['component']} | {item['applicability']} | `{evidence}` | {item['license'] or '-'} | **{item['notice_status']}** | {item['notice_source'] or '-'} |")
    lines += ["", "Template metadata: `version.txt` is recorded in the JSON summary. macOS archive members above are metadata members, not extracted files. The universal executable contains release and debug templates; this reconciliation does not establish which slice an export selects.", ""]
    return "\n".join(lines)


def check(root, require_complete=False):
    expected = build(root)
    failures = []
    if require_complete:
        incomplete = [(platform, r["component"]) for platform in PLATFORMS for r in expected["platforms"][platform]["components"] if r["notice_status"] == "missing"]
        if incomplete:
            failures.append(f"release notice gate: {len(incomplete)} component records lack a separate notice copy")
    for platform in PLATFORMS:
        path = root / "tools/export_notices" / f"{platform}.md"
        if not path.is_file() or path.read_text() != render(expected, platform):
            failures.append(f"stale manifest: {path.relative_to(root)}")
    summary = root / "tools/export_notices" / "summary.json"
    if not summary.is_file() or json.loads(summary.read_text()) != expected:
        failures.append("stale summary: tools/export_notices/summary.json")
    if any(r["inventory_status"] == "missing" for p in expected["platforms"].values() for r in p["components"]):
        failures.append("one or more candidate inventory paragraphs are missing")
    probe = build(root, omitted_notices=("Expat",))
    godot_rows = [r for p in probe["platforms"].values() for r in p["components"] if r["component"] == "godot"]
    if len(godot_rows) != 3 or any(r["notice_status"] != "missing" for r in godot_rows):
        failures.append("missing-notice probe did not detect all three missing engine notices")
    return expected, failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--require-complete", action="store_true", help="Fail the check when separate notice copies are missing")
    parser.add_argument("--probe-missing", choices=("Expat",), help="Deliberately omit the engine notice and require failure")
    args = parser.parse_args()
    root = args.root.resolve()
    if args.probe_missing:
        result = build(root, omitted_notices=(args.probe_missing,))
        affected = [r for p in result["platforms"].values() for r in p["components"] if r["license"] == args.probe_missing and r["applicability"] == "applicable"]
        if len(affected) != 12 or any(r["notice_status"] != "missing" for r in affected):
            print("PROBE FAILED: missing notice was not detected", file=sys.stderr)
            return 2
        print(f"PROBE detected missing notice for {args.probe_missing}: {len(affected)} component records")
        return 1
    if args.write:
        result = build(root)
        for platform in PLATFORMS:
            (root / "tools/export_notices" / f"{platform}.md").write_text(render(result, platform))
        (root / "tools/export_notices/summary.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    if args.check:
        result, failures = check(root, require_complete=args.require_complete)
        for platform in PLATFORMS:
            counts = result["platforms"][platform]["notice_counts"]
            print(f"{platform}: {counts['present']} present, {counts['missing']} missing, {counts['not_applicable']} not applicable")
        if failures:
            print("\n".join(failures), file=sys.stderr)
            return 1
        print("PASS: 3 platform manifests, 1 JSON summary, version pin, inventory coverage, deliberate missing-notice probe (6 checks)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
