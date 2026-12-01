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

# Recorded embedded font/mark identities, established offline on 2026-12-01 from
# the pinned templates. The font family was read from the WOFF2 name table
# after an offline Brotli decompression; reconcile.py itself only verifies the
# stream SHA-256 values and never decompresses or extracts a template. See
# docs/evidence/engine-font-mark-notices-20261201.md for the method and limits.
OPEN_SANS_SEMIBOLD_WOFF2_SHA256 = "55809808749613ed9ef9ad4f61424a14d2aa265d74369ad43403b9761aa6bac4"
OPEN_SANS_SEMIBOLD_FAMILY = "Open Sans SemiBold"
GODOT_LOGO_PNG_SHA256 = "bc626acf7b04ab704d55911d955f83959ee5921c5f3914d89c5bc1d8332159f7"
GODOT_LOGO_ICNS_SHA256 = "779ff524928785811d6d4c61f47a26491160b1092db9b610e85fcdfd9b2d2b2a"

# Engine-bundled font and mark candidates. Each entry is
# (asset, kind, inventory pattern, license, copyright, woff2 sha256, png sha256,
#  oi04 component). A null hash means the tool has no recorded embedded stream.
FONT_MARK_CANDIDATES = (
    ("open_sans_semibold", "font", "thirdparty/fonts/OpenSans*.woff2", "OFL-1.1", "2020, The Open Sans Project Authors", OPEN_SANS_SEMIBOLD_WOFF2_SHA256, None, "open_sans"),
    ("droid_sans", "font", "thirdparty/fonts/DroidSans*.woff2", "Apache-2.0", "2008, The Android Open Source Project", None, None, "droid_sans"),
    ("inter", "font", "thirdparty/fonts/Inter*.woff2", "OFL-1.1", "2016, The Inter Project Authors", None, None, "inter"),
    ("jetbrains_mono", "font", "thirdparty/fonts/JetBrainsMono_Regular.woff2", "OFL-1.1", "2020, JetBrains s.r.o.", None, None, "jetbrains_mono"),
    ("noto_sans", "font", "thirdparty/fonts/NotoSans*.woff2", "OFL-1.1", "2012, Google Inc.", None, None, "noto_sans"),
    ("vazirmatn", "font", "thirdparty/fonts/Vazirmatn*.woff2", "OFL-1.1", "2015, The Vazirmatn Project Authors.", None, None, "vazirmatn"),
    ("godot_logo", "mark", "misc/logo/*", "CC-BY-4.0", "2017, Andrea Calabró", None, "bc626acf7b04ab704d55911d955f83959ee5921c5f3914d89c5bc1d8332159f7", None),
)

# Expected deliberate-probe record counts per omitted notice.
PROBE_COUNTS = {"Expat": 12, "OFL-1.1": 3, "CC-BY-4.0": 3}

NOTICE_ROOT = "licenses/notices"
COMBINED_LICENSE_PARTS = {
    "BSD-3-clause and IJG": ("BSD-3-clause", "IJG"),
    "Unlicense or MIT-0": ("Unlicense", "MIT-0"),
}


def license_parts(license_name):
    """Return the inventory's atomic legal-text paragraph names."""
    return COMBINED_LICENSE_PARTS.get(license_name, (license_name,))


def has_license_text(license_name, license_texts):
    return all(part in license_texts for part in license_parts(license_name))


def legal_text_paragraphs(text):
    """Locate standalone inventory legal-text paragraphs without altering them."""
    paragraphs = {}
    pattern = re.compile(r"(?m)^License:[^\n]*(?:\n(?!\s*\n)[^\n]*)*")
    for match in pattern.finditer(text):
        if match.start() and not re.search(r"\n[ \t]*\n$", text[:match.start()]):
            continue
        paragraph = match.group(0)
        name = paragraph.splitlines()[0].removeprefix("License: ").strip()
        paragraphs.setdefault(name, []).append({
            "text": paragraph,
            "start_line": text.count("\n", 0, match.start()) + 1,
            "end_line": text.count("\n", 0, match.end()) + 1,
        })
    return paragraphs


def notice_path(platform, record_kind, identity, license_name):
    slug = re.sub(r"[^a-z0-9]+", "-", license_name.lower()).strip("-")
    return f"{NOTICE_ROOT}/{platform}/{record_kind}-{identity}-{slug}.txt"


def candidate_notice_records():
    for platform in PLATFORMS:
        for name, _, license_name, _ in COMPONENTS:
            yield platform, "component", name, license_name
        for asset, _, _, license_name, *_ in FONT_MARK_CANDIDATES:
            yield platform, "font-mark", asset, license_name


def load_record_notices(root, omitted_notices=(), simulated_notices=()):
    """Map each platform record to its separate notice copy.

    Simulation is confined to memory so missing-notice probes can demonstrate
    present-to-missing transitions without changing licenses/.
    """
    omitted = set(omitted_notices)
    simulated = set(simulated_notices)
    records = {}
    for platform, kind, identity, license_name in candidate_notice_records():
        parts = set(license_parts(license_name))
        if parts & omitted:
            continue
        if license_name == "Expat":
            path = "licenses/GODOT-LICENSE-MIT.txt"
            if parts & simulated or (root / path).is_file():
                records[(platform, kind, identity)] = path
            continue
        path = notice_path(platform, kind, identity, license_name)
        if parts & simulated or (root / path).is_file():
            records[(platform, kind, identity)] = path
    return records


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


def find_woff2_streams(data):
    """Return bounded WOFF2 streams found in a bytes buffer.

    Only the header fields and the SHA-256 of the declared stream are read;
    the stream is never decompressed or written to disk.
    """
    streams = []
    start = 0
    while True:
        offset = data.find(b"wOF2", start)
        if offset < 0:
            return streams
        start = offset + 1
        if offset + 24 > len(data):
            continue
        length = int.from_bytes(data[offset + 8:offset + 12], "big")
        if length < 48 or length > 8 * 1024 * 1024 or offset + length > len(data):
            continue
        stream = data[offset:offset + length]
        streams.append({
            "offset": offset,
            "length": length,
            "sha256": hashlib.sha256(stream).hexdigest(),
            "flavor": data[offset + 4:offset + 8].hex(),
            "num_tables": int.from_bytes(data[offset + 12:offset + 14], "big"),
            "total_sfnt_size": int.from_bytes(data[offset + 16:offset + 20], "big"),
            "total_compressed_size": int.from_bytes(data[offset + 20:offset + 24], "big"),
        })


def _png_end(data, offset):
    """Return the offset just past the IEND chunk, or None if malformed."""
    i = offset + 8
    while i + 12 <= len(data):
        length = int.from_bytes(data[i:i + 4], "big")
        ctype = data[i + 4:i + 8]
        if length > len(data) - i:
            return None
        i += 12 + length
        if ctype == b"IEND":
            return i
    return None


def find_png_streams(data):
    """Return bounded PNG streams found in a bytes buffer, with dimensions."""
    streams = []
    start = 0
    while True:
        offset = data.find(b"\x89PNG\r\n\x1a\n", start)
        if offset < 0:
            return streams
        start = offset + 1
        if offset + 24 > len(data) or data[offset + 12:offset + 16] != b"IHDR":
            continue
        width = int.from_bytes(data[offset + 16:offset + 20], "big")
        height = int.from_bytes(data[offset + 20:offset + 24], "big")
        if width > 100000 or height > 100000:
            continue
        end = _png_end(data, offset)
        if end is None:
            continue
        stream = data[offset:end]
        streams.append({
            "offset": offset,
            "width": width,
            "height": height,
            "byte_length": len(stream),
            "sha256": hashlib.sha256(stream).hexdigest(),
        })


def font_mark_records(platform, woff2_streams, png_streams, icon_members, blocks, license_texts, notices, record_notices=None):
    """Build the per-platform engine font/mark reconciliation rows.

    Presence is decided only from observed embedded streams and icon
    resources. A font candidate without a matching embedded stream is
    "not_observed"; this is a bounded observation, not proof of absence.
    """
    records = []
    for asset, kind, pattern, license_name, copyright, woff2_sha256, png_sha256, oi04_component in FONT_MARK_CANDIDATES:
        block = blocks.get(pattern)
        evidence = []
        presence = "not_observed"
        if kind == "font":
            matching = [s for s in woff2_streams if woff2_sha256 and s["sha256"] == woff2_sha256]
            if matching:
                presence = "embedded"
                for stream in matching:
                    evidence.append(f"embedded_woff2_offset:{stream['offset']}")
                    evidence.append(f"embedded_woff2_sha256:{stream['sha256']}")
            else:
                evidence.append("no_matching_embedded_woff2_stream")
        else:
            matching = [s for s in png_streams if png_sha256 and s["sha256"] == png_sha256]
            for stream in matching:
                presence = "embedded"
                evidence.append(f"embedded_png_{stream['width']}x{stream['height']}_offset:{stream['offset']}")
                evidence.append(f"embedded_png_sha256:{stream['sha256']}")
            for member in icon_members:
                presence = "embedded"
                evidence.append(f"zip_member:{member['path']}")
                evidence.append(f"zip_member_sha256:{member['sha256']}")
            if presence == "not_observed":
                evidence.append("no_matching_embedded_png_or_icon_resource")
        if presence == "embedded":
            if record_notices is None:
                notice_source = notices.get(license_name)
            else:
                notice_source = record_notices.get((platform, "font-mark", asset))
            notice_status = "present" if notice_source else "missing"
            notice_action = "retain separate notice copy" if notice_source else f"add {notice_path(platform, 'font-mark', asset, license_name)} with applicable copyright and license text"
        else:
            notice_status = "not_applicable"
            notice_source = None
            notice_action = "unresolved: verify actual exported contents before waiving notice"
        record = {
            "asset": asset,
            "kind": kind,
            "platform": platform,
            "inventory_source": f"licenses/GODOT-COPYRIGHT-INVENTORY.txt: Files: {pattern}",
            "inventory_copyright": copyright,
            "license": license_name,
            "presence": presence,
            "evidence": evidence,
            "inventory_status": "matched" if block and block[0] == license_name else "missing",
            "inventory_legal_text_status": "present" if has_license_text(license_name, license_texts) else "missing",
            "notice_status": notice_status,
            "notice_source": notice_source,
            "notice_action": notice_action,
            "oi04_component": oi04_component,
        }
        if kind == "font" and presence == "embedded":
            record["identified_family"] = OPEN_SANS_SEMIBOLD_FAMILY
            record["identification_method"] = "offline WOFF2 name-table read; reconcile.py verifies the stream SHA-256"
        elif kind == "font":
            record["note"] = "No embedded WOFF2 stream matches this inventory entry. The OI-04 literal marker is from the embedded copyright inventory table, not font data."
        elif presence == "embedded":
            record["identified_mark"] = "Godot Engine logo"
            record["attribution"] = "Godot Engine logo, 2017 Andrea Calabró, CC-BY-4.0; record modifications"
        records.append(record)
    return records


def probe_affected(result, license_name):
    """Return the rows a deliberate missing-notice probe must flip, and a label."""
    if license_name == "Expat":
        rows = [r for platform in result["platforms"].values() for r in platform["components"] if r["license"] == license_name and r["applicability"] == "applicable"]
        return rows, "component records"
    rows = [r for platform in result["platforms"].values() for r in platform["fonts_and_marks"] if r["license"] == license_name and r["presence"] == "embedded"]
    return rows, "font/mark records"


def parse_inventory(text):
    paragraphs = re.split(r"\n\s*\n", text)
    blocks = {}
    for paragraph in paragraphs:
        files = re.findall(r"^Files:\s*(.+)$", paragraph, re.M)
        names = re.findall(r"^License:\s*(.+)$", paragraph, re.M)
        if files and names:
            for pattern in files[0].splitlines():
                blocks[pattern.strip().removeprefix("Files: ")] = (names[0].strip(), paragraph)
    return blocks, set(legal_text_paragraphs(text))


def source_paths(root):
    template = root / "work/agents/coordinator/toolchain-m01/prefix/export_templates" / VERSION
    return template / "version.txt", template / "macos.zip", template / "windows_release_x86_64.exe", template / "linux_release.x86_64"


def component_records(platform, hits_by_component, blocks, license_texts, notices, record_notices=None):
    records = []
    for name, pattern, license_name, markers in COMPONENTS:
        hits = hits_by_component.get(name, [])
        applicable = bool(hits) or name not in WINDOWS_ONLY | LINUX_ONLY or (platform == "windows_x86_64" and name in WINDOWS_ONLY) or (platform == "linux_x86_64" and name in LINUX_ONLY)
        block = blocks.get(pattern.removeprefix("Files: "))
        if record_notices is None:
            notice_source = notices.get(license_name) if applicable else None
        else:
            notice_source = record_notices.get((platform, "component", name)) if applicable else None
        legal_text_present = has_license_text(license_name, license_texts)
        entry = {
            "component": name,
            "inventory_status": "matched" if block and block[0] == license_name else "missing",
            "inventory_legal_text_status": "present" if legal_text_present else "missing",
            "applicability": "applicable" if applicable else "not_applicable",
            "evidence": "literal_marker_match" if hits else "not_verified_by_literal_scan",
            "markers": hits,
            "license": license_name if applicable else None,
            "inventory_source": f"licenses/GODOT-COPYRIGHT-INVENTORY.txt: {pattern}",
            "notice_source": notice_source,
            "notice_action": ("retain separate notice copy" if notice_source else f"add {notice_path(platform, 'component', name, license_name)} with applicable copyright and license text") if applicable else "not applicable",
        }
        if not applicable:
            status = "not_applicable"
        elif block and block[0] == license_name and legal_text_present and notice_source:
            status = "present"
        else:
            status = "missing"
        entry["notice_status"] = status
        records.append(entry)
    return records


def build(root, omitted_notices=(), simulated_notices=()):
    version_path, mac_zip, windows, linux = source_paths(root)
    inventory_path = root / "licenses/GODOT-COPYRIGHT-INVENTORY.txt"
    mit_path = root / "licenses/GODOT-LICENSE-MIT.txt"
    if version_path.read_text().strip() != VERSION:
        raise ValueError(f"Unexpected template version in {version_path}")
    blocks, license_texts = parse_inventory(inventory_path.read_text())
    record_notices = load_record_notices(root, omitted_notices, simulated_notices)
    result = {
        "schema_version": 1,
        "godot_version": VERSION,
        "version_file": {"path": f"work/agents/coordinator/toolchain-m01/prefix/export_templates/{VERSION}/version.txt", "sha256": sha_file(version_path)},
        "version_sha256": sha_file(version_path),
        "inventory_sha256": sha_file(inventory_path),
        "limitations": [
            "Component list is a bounded candidate set with literal marker evidence, not a linked-symbol inventory.",
            "A missing marker or resource signature is not proof of component or asset absence.",
            "Embedded resources are scanned in memory and never extracted; embedded font file names cannot be enumerated.",
            "Only Open Sans SemiBold and the Godot logo have pinned embedded stream hashes; other font candidates remain unverified.",
            "macOS archive contains release and debug universal executables; this reconciliation does not establish which slice an export selects.",
            "Inventory paragraph coverage and shipped notice coverage are tracked separately.",
        ],
        "platforms": {},
    }
    for platform, binary in (("macos", mac_zip), ("windows_x86_64", windows), ("linux_x86_64", linux)):
        if platform == "macos":
            hits_by_component = {name: set() for name, *_ in COMPONENTS}
            members = []
            woff2_streams = []
            png_streams = []
            icon_members = []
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
                        with archive.open(info) as stream:
                            data = stream.read()
                        woff2_streams.extend(find_woff2_streams(data))
                        png_streams.extend(find_png_streams(data))
                    elif info.filename.endswith("icon.icns") and digest == GODOT_LOGO_ICNS_SHA256:
                        icon_members.append({"path": info.filename, "sha256": digest})
                    members.append({"path": info.filename, "size": info.file_size, "sha256": digest})
            hits_by_component = {name: sorted(hits) for name, hits in hits_by_component.items()}
            files = [{"path": binary.name, "size": binary.stat().st_size, "sha256": sha_file(binary)}]
            records = component_records(platform, hits_by_component, blocks, license_texts, {}, record_notices)
        else:
            all_markers = tuple({m for *_, markers in COMPONENTS for m in markers})
            with binary.open("rb") as stream:
                digest = sha_stream(stream)
            with binary.open("rb") as stream:
                hits = set(scan_stream(stream, all_markers))
            with binary.open("rb") as stream:
                data = stream.read()
            woff2_streams = find_woff2_streams(data)
            png_streams = find_png_streams(data)
            icon_members = []
            hits_by_component = {name: sorted(hits.intersection(markers)) for name, _, _, markers in COMPONENTS}
            records = component_records(platform, hits_by_component, blocks, license_texts, {}, record_notices)
            files = [{"path": binary.name, "size": binary.stat().st_size, "sha256": digest}]
            members = []
        font_marks = font_mark_records(platform, woff2_streams, png_streams, icon_members, blocks, license_texts, {}, record_notices)
        # Ensure the primary MIT notice itself exists; this is checked even if
        # the inventory parser finds the broad Expat paragraph.
        if not mit_path.is_file():
            for record in records:
                if record["component"] == "godot":
                    record["notice_status"] = "missing"
        counts = {status: sum(r["notice_status"] == status for r in records) for status in ("present", "missing", "not_applicable")}
        font_mark_counts = {status: sum(r["notice_status"] == status for r in font_marks) for status in ("present", "missing", "not_applicable")}
        result["platforms"][platform] = {
            "files": files,
            "archive_members": members,
            "components": records,
            "fonts_and_marks": font_marks,
            "notice_counts": counts,
            "font_mark_notice_counts": font_mark_counts,
            "observed_woff2_stream_count": len(woff2_streams),
            "observed_png_stream_count": len(png_streams),
        }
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
    lines += ["", "## Engine fonts and marks", "", "`embedded` requires a pinned WOFF2/PNG stream hash or the pinned macOS icon resource hash. `not_observed` is not proof of absence. A separate copied notice is required for each embedded row; embedded inventory legal text alone is not a shipped notice copy.", "", "| Asset | Kind | Presence | License | Status | Evidence | Required action | OI-04 component |", "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    for item in data["fonts_and_marks"]:
        evidence = "; ".join(item["evidence"])
        lines.append(f"| {item['asset']} | {item['kind']} | {item['presence']} | {item['license']} | **{item['notice_status']}** | `{evidence}` | {item['notice_action']} | {item['oi04_component'] or '-'} |")
    lines += ["", f"Observed bounded resource signatures: {data['observed_woff2_stream_count']} WOFF2 streams, {data['observed_png_stream_count']} PNG streams. Font/mark notice counts: {data['font_mark_notice_counts']['present']} present, {data['font_mark_notice_counts']['missing']} missing, {data['font_mark_notice_counts']['not_applicable']} not applicable.", "", "Template metadata: `version.txt` is recorded in the JSON summary. macOS archive members above are metadata members, not extracted files. The universal executable contains release and debug templates; this reconciliation does not establish which slice an export selects.", ""]
    return "\n".join(lines)


def check(root, require_complete=False):
    expected = build(root)
    failures = []
    if require_complete:
        incomplete = [(platform, "component", r["component"], r["license"]) for platform in PLATFORMS for r in expected["platforms"][platform]["components"] if r["notice_status"] == "missing"]
        incomplete += [(platform, "font/mark", r["asset"], r["license"]) for platform in PLATFORMS for r in expected["platforms"][platform]["fonts_and_marks"] if r["notice_status"] == "missing"]
        if incomplete:
            failures.append(f"release notice gate: {len(incomplete)} component/font/mark records lack a separate notice copy")
            failures.extend(f"missing notice: {platform} {kind} {identity} ({license_name})" for platform, kind, identity, license_name in incomplete)
    for platform in PLATFORMS:
        path = root / "tools/export_notices" / f"{platform}.md"
        if not path.is_file() or path.read_text() != render(expected, platform):
            failures.append(f"stale manifest: {path.relative_to(root)}")
    summary = root / "tools/export_notices" / "summary.json"
    if not summary.is_file() or json.loads(summary.read_text()) != expected:
        failures.append("stale summary: tools/export_notices/summary.json")
    if any(r["inventory_status"] == "missing" for p in expected["platforms"].values() for r in p["components"] + p["fonts_and_marks"]):
        failures.append("one or more candidate inventory paragraphs are missing")
    for license_name, expected_count in PROBE_COUNTS.items():
        simulated = build(root, simulated_notices=(license_name,))
        simulated_rows, _ = probe_affected(simulated, license_name)
        probe = build(root, omitted_notices=(license_name,))
        rows, label = probe_affected(probe, license_name)
        if len(rows) != expected_count or len(simulated_rows) != expected_count or any(r["notice_status"] != "present" for r in simulated_rows) or any(r["notice_status"] != "missing" for r in rows):
            failures.append(f"missing-notice probe {license_name}: expected {expected_count} present-to-missing {label}")
    return expected, failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--require-complete", action="store_true", help="Fail the check when separate notice copies are missing")
    parser.add_argument("--probe-missing", choices=tuple(PROBE_COUNTS), help="Deliberately omit a notice and require failure")
    args = parser.parse_args()
    root = args.root.resolve()
    if args.probe_missing:
        simulated = build(root, simulated_notices=(args.probe_missing,))
        present, label = probe_affected(simulated, args.probe_missing)
        result = build(root, omitted_notices=(args.probe_missing,))
        affected, label = probe_affected(result, args.probe_missing)
        expected_count = PROBE_COUNTS[args.probe_missing]
        if len(affected) != expected_count or len(present) != expected_count or any(r["notice_status"] != "present" for r in present) or any(r["notice_status"] != "missing" for r in affected):
            print("PROBE FAILED: missing notice was not detected", file=sys.stderr)
            return 2
        print(f"PROBE detected missing notice for {args.probe_missing}: {len(affected)} {label} ({expected_count} simulated present-to-missing)")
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
            fm_counts = result["platforms"][platform]["font_mark_notice_counts"]
            print(f"{platform}: components {counts['present']} present, {counts['missing']} missing, {counts['not_applicable']} not applicable; fonts/marks {fm_counts['present']} present, {fm_counts['missing']} missing, {fm_counts['not_applicable']} not applicable")
        if failures:
            print("\n".join(failures), file=sys.stderr)
            return 1
        print("PASS: version pin, 3 platform manifests, JSON summary, inventory coverage, 3 deliberate missing-notice probes (9 checks)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
