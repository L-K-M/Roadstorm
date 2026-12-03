#!/usr/bin/env python3
# Roadstorm Racer! - export package inventory, component checksums and
# pack-content policy checks.
# Ownership: tools/export_smoke/** (PLAN.md "How agents execute the plan").
#
# WHY THIS EXISTS
#   Review findings E3 and E4 (review/implementation/
#   m0-checkpoint-opus-recheck-4803d848-c82b-4902-97d7-feee789a5b7b.md):
#     E3 - the export result hashed only the main file. The Windows and Linux
#          presets write a separate sidecar .pck (embed_pck is false), and for
#          Linux the main binary is the untouched pinned stock template, so its
#          digest identifies no game content at all.
#     E4 - with export_filter="all_resources" and an empty exclude filter, the
#          packages contained development-only tooling: tools/**, fixtures/**,
#          schemas/** and assets/manifest.json.
#   This tool closes both: it enumerates EVERY produced package component and
#   checksums it (including the .pck, embedded or sidecar), and it reads the
#   actual res:// tree inside the .pck to prove that no development-only path
#   was packaged and that every required runtime resource still is.
#
# WHAT IT VERIFIES
#   * every component of the produced package (the distributed archive/executable
#     and, for macOS, every file inside the .app bundle) is present, non-empty
#     and recorded with its size and SHA-256;
#   * the .pck directory parses, the file table is self-consistent, and every
#     entry's stored MD-5 matches the bytes stored for it in the pack;
#   * no development-only path (tools/, fixtures/, schemas/, docs/, plan/,
#     review/, work/, .github/, tests/, *.py, *.sh, assets/manifest.json) is
#     inside the package;
#   * the required runtime resources are still inside the package, so the
#     exclude filter did not drop a runtime dependency;
#   * optionally (--snapshot) that every entry whose path also exists in the
#     frozen candidate is byte-identical to it;
#   * that the legal texts the Licenses screen reads at runtime (LICENSE and
#     every licenses/**/*.txt) are inside the .pck: with --snapshot every such
#     snapshot file must be packed with an identical SHA-256; without it, when
#     the package ships the Licenses screen, the floor texts and every notice
#     listed in the packed licenses/notices/index.json must be packed with the
#     SHA-256 that index records;
#   * the build purpose (--purpose): release (the default) fails closed on any
#     review.release_inclusion=false registry output; smoke records every such
#     output instead and requires the package root to carry the
#     NOT_FOR_DISTRIBUTION.txt stamp.
#
# WHAT IT DOES NOT VERIFY
#   * that the package launches on its target OS. Windows and Linux are
#     cross-exports with no host here; only the macOS package is launched, by
#     tools/export_smoke/launch_macos_app.sh, and only headless (or with a
#     bounded windowed probe when that is asked for);
#   * the code signature, notarization or Developer ID identity: the macOS
#     package is ad-hoc signed and UNNOTARIZED (no credentials exist);
#   * gameplay, final M0 content, target launch, signing or notarization;
#   * release approval: candidate registry outputs fail closed when present
#     (release purpose) or are recorded under a NOT_FOR_DISTRIBUTION stamp
#     (smoke purpose), and external notice selection is checked only when a
#     manifest/package root is supplied;
#   * that the excluded development tooling still works, or that the game's
#     logic is correct. It checks package CONTENT, not behaviour.
#
# Usage:
#   pack_inventory.py list --pck <file.pck> [--format text|json]
#   pack_inventory.py check --platform macOS|Windows|Linux --main <file>
#                         [--pck <file.pck>] [--snapshot <dir>]
#                         [--purpose release|smoke]
#                         [--report <file>] [--sums <file>] [--json <file>]
#                         [--format text|json]
#
# Exit codes: 0 = every check passed, 1 = a check failed,
#             2 = the tool could not run.
# Original project code under the Unlicense.

import argparse
import fnmatch
import hashlib
import json
import os
import struct
import sys
import tempfile
import zipfile
import importlib.util
from pathlib import Path, PurePosixPath

PCK_MAGIC = b"GDPC"
# Godot 4.7 PCK header: magic, format version, engine major/minor/patch,
# pack flags, file_base, one reserved u32, then the directory offset as u64.
# The file table is at the END of the pack and starts with a u32 file count.
HEADER_FIXED = 112

# Development-only content that must never reach a runtime package (E4).
DEV_ONLY_PATTERNS = (
    "tools/*",
    "fixtures/*",
    "schemas/*",
    "docs/*",
    "plan/*",
    "review/*",
    "work/*",
    ".github/*",
    "tests/*",
    "*.py",
    "*.sh",
    # Asset registry maintained by tools/asset_manifest; the game never reads it.
    "assets/manifest.json",
)

# Runtime resources the M0 shell needs. This is a FLOOR, not a full list:
# update it when the project's runtime resources change, otherwise the check
# fails loudly instead of silently shipping a package that cannot boot.
REQUIRED_RUNTIME = (
    "project.binary",
    "scenes/boot.tscn.remap",
    "scenes/game.tscn.remap",
    "scenes/main_menu.tscn.remap",
    "src/boot/boot.gdc",
    "src/boot/game.gdc",
    "src/boot/main_menu.gdc",
    ".godot/global_script_class_cache.cfg",
    ".godot/uid_cache.bin",
)
REQUIRED_RUNTIME_PREFIXES = (
    ".godot/exported/",
)

# Legal texts the Licenses screen (src/presentation/licenses_screen.gd) reads
# from res:// at runtime. Godot's "all_resources" filter does not export plain
# text, so export_presets.cfg adds include_filter="LICENSE,licenses/*.txt,
# licenses/notices/*/*.txt" to every preset. Godot's "*" crosses "/", so the
# packed set is LICENSE plus every licenses/**/*.txt; LEGAL_FLOOR is the part
# the screen opens by fixed path and must exist in any legal source.
LEGAL_FLOOR = (
    "LICENSE",
    "licenses/CC0-1.0-legalcode.txt",
    "licenses/GODOT-COPYRIGHT-INVENTORY.txt",
    "licenses/GODOT-LICENSE-MIT.txt",
)
LEGAL_INDEX = "licenses/notices/index.json"
# Packed forms of the Licenses screen. When either ships, its documents must
# ship too, even without a frozen snapshot to compare against (ci.sh export).
LEGAL_READERS = (
    "src/presentation/licenses_screen.gdc",
    "scenes/licenses.tscn.remap",
)

# Build purposes. release fails closed on release-excluded candidates; smoke
# records them and requires the package root to carry STAMP_FILE.
PURPOSE_RELEASE = "release"
PURPOSE_SMOKE = "smoke"
STAMP_FILE = "NOT_FOR_DISTRIBUTION.txt"
STAMP_TEXT = "NOT FOR DISTRIBUTION"

# Pack entries the engine derives at export time. They have no source file at
# the same path in the frozen candidate, or they are regenerated caches whose
# content legitimately changes when the exclude filter removes tooling, so they
# are not compared byte-for-byte against the candidate.
ENGINE_GENERATED_EXACT = (
    "project.binary",
    ".godot/global_script_class_cache.cfg",
    ".godot/uid_cache.bin",
)


# Import metadata is engine-generated too: no <asset>.import file is committed
# (the export's own import pass writes them into the frozen snapshot), and the
# exporter packs a rewritten copy that keeps only the [remap] section. The
# snapshot copy therefore never matches; check_pack_contents instead requires
# the imported source asset itself to exist in the frozen candidate.
IMPORT_METADATA_SUFFIX = ".import"


def is_engine_generated(path):
    if path in ENGINE_GENERATED_EXACT:
        return True
    return path.endswith(".remap") or path.endswith(".gdc") or path.endswith(IMPORT_METADATA_SUFFIX)

NOT_VERIFIED = (
    "launch on the target OS (Windows and Linux are cross-exports with no host here;",
    "  only the macOS package is launched, by tools/export_smoke/launch_macos_app.sh)",
    "the code signature chain, notarization or Developer ID identity (the macOS",
    "  package is ad-hoc signed and UNNOTARIZED - no credentials exist)",
    "gameplay, final M0 content, target launch, signing or notarization",
    "release approval: candidate outputs fail closed (release purpose) or are",
    "  recorded under a NOT_FOR_DISTRIBUTION stamp (smoke purpose); notice selection",
    "  is checked only inside the supplied package root",
    "that the excluded development tooling still works, or that the game logic is",
    "  correct: this checks package CONTENT, not behaviour",
)


def die(code, message):
    sys.stderr.write("pack-inventory FAIL: %s\n" % message)
    sys.exit(code)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


# --------------------------------------------------------------------------
# PCK parsing
# --------------------------------------------------------------------------

class PckError(Exception):
    pass


# Base names Windows reserves regardless of extension (CON.txt, COM1, ...).
WINDOWS_RESERVED_NAMES = frozenset(
    ["CON", "PRN", "AUX", "NUL", "CLOCK$"]
    + ["COM%d" % i for i in range(1, 10)]
    + ["LPT%d" % i for i in range(1, 10)]
)


def inspect_resource_path(raw, index):
    """Validate one pack-entry path. Returns (canonical_path_or_None, problem).

    A canonical Godot resource path is relative, uses only "/", and has no
    empty, "." or ".." components. Absolute/drive/scheme forms, host-specific
    separators (backslash), NUL/control characters and non-UTF-8 bytes are
    rejected, so neither the dev-only policy nor a snapshot join can be fed a
    spelling that escapes the frozen candidate.
    """
    if isinstance(raw, str):
        path = raw
    else:
        trimmed = raw.rstrip(b"\x00")
        if b"\x00" in trimmed:
            return None, "entry %d path contains an embedded NUL byte" % index
        try:
            path = trimmed.decode("utf-8")
        except UnicodeDecodeError:
            return None, "entry %d path is not valid UTF-8" % index
    if path == "":
        return None, "entry %d has an empty path" % index
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in path):
        return None, "entry %d path contains control characters: %r" % (index, path)
    if "\\" in path:
        return None, "entry %d path uses a non-canonical separator (backslash): %r" % (index, path)
    if path.startswith("/") or "://" in path:
        return None, "entry %d path is absolute or scheme-qualified: %r" % (index, path)
    if len(path) >= 2 and path[1] == ":":
        return None, "entry %d path looks drive-qualified: %r" % (index, path)
    if ":" in path:
        return None, ("entry %d path contains a colon (NTFS alternate-data-stream "
                      "or host-specific spelling): %r") % (index, path)
    for part in path.split("/"):
        if part == "":
            return None, "entry %d path has an empty component: %r" % (index, path)
        if part in (".", ".."):
            return None, "entry %d path is not canonical (dot component): %r" % (index, path)
        if part != part.rstrip(". "):
            return None, ("entry %d path component has a trailing dot or space "
                          "(Windows alias spelling): %r") % (index, path)
        stem = part.split(".", 1)[0].upper()
        if stem in WINDOWS_RESERVED_NAMES:
            return None, ("entry %d path uses a Windows reserved device name: %r"
                          ) % (index, part)
    return path, None


def canonical_resource_path(raw, index):
    path, problem = inspect_resource_path(raw, index)
    if problem:
        raise PckError(problem)
    return path


def parse_pck(data):
    """Parse a Godot 4.7 PCK. Returns a dict describing header and entries.

    Entry layout (verified against a Godot 4.7.2 export):
        u32 path_length, path bytes (NUL padded), u64 offset, u64 size,
        16-byte MD-5, u32 tail (0).
    The directory is preceded by a u32 file count and is located by the u64
    directory offset in the header; offsets are relative to file_base when the
    PACK_REL_FILEBASE flag (2) is set.
    """
    if len(data) < HEADER_FIXED:
        raise PckError("file is only %d bytes; too small for a PCK header" % len(data))
    if data[0:4] != PCK_MAGIC:
        raise PckError("bad magic %r; not a Godot PCK" % data[0:4])
    (fmt_version,) = struct.unpack_from("<I", data, 4)
    major, minor, patch = struct.unpack_from("<III", data, 8)
    (flags,) = struct.unpack_from("<I", data, 20)
    (file_base,) = struct.unpack_from("<I", data, 24)
    (dir_offset,) = struct.unpack_from("<Q", data, 32)
    if dir_offset + 4 > len(data):
        raise PckError("directory offset %d is past the end of the file" % dir_offset)
    (count,) = struct.unpack_from("<I", data, dir_offset)

    entries = []
    pos = dir_offset + 4
    for index in range(count):
        if pos + 4 > len(data):
            raise PckError("truncated file table at entry %d" % index)
        (path_len,) = struct.unpack_from("<I", data, pos)
        if path_len == 0 or path_len > 4096:
            raise PckError("implausible path length %d at entry %d" % (path_len, index))
        raw_path = data[pos + 4:pos + 4 + path_len]
        path = canonical_resource_path(raw_path, index)
        q = pos + 4 + path_len
        if q + 36 > len(data):
            raise PckError("truncated entry %d (%s)" % (index, path))
        offset, size = struct.unpack_from("<QQ", data, q)
        md5 = data[q + 16:q + 32]
        (tail,) = struct.unpack_from("<I", data, q + 32)
        entries.append({
            "path": path,
            "offset": offset,
            "size": size,
            "md5": md5.hex(),
            "tail": tail,
        })
        pos = q + 36
    if pos != len(data):
        raise PckError("file table ends at %d but the file is %d bytes" % (pos, len(data)))
    return {
        "format_version": fmt_version,
        "engine": "%d.%d.%d" % (major, minor, patch),
        "flags": flags,
        "file_base": file_base,
        "dir_offset": dir_offset,
        "count": count,
        "entries": entries,
    }


def verify_pck(data, pck):
    """Verify every entry's MD-5 against the bytes stored for it.

    Returns (base_used, verified_count, failures). The base is chosen by
    trying the header's file_base and 0 and keeping whichever verifies more
    entries, so a future format tweak is reported instead of silently passing.
    """
    best = None
    for base in (pck["file_base"], 0):
        ok = 0
        failures = []
        for entry in pck["entries"]:
            start = entry["offset"] + base
            end = start + entry["size"]
            if start < 0 or end > len(data):
                failures.append((entry["path"], "stored bytes out of range"))
                continue
            if hashlib.md5(data[start:end]).hexdigest() == entry["md5"]:
                ok += 1
            else:
                failures.append((entry["path"], "MD-5 mismatch"))
        if best is None or ok > best[1]:
            best = (base, ok, failures)
        if ok == len(pck["entries"]):
            break
    base, ok, failures = best
    return base, ok, failures


def find_embedded_pck(data):
    """Return the offset of a trailing/embedded PCK in a binary, or None.

    Only used when no sidecar .pck exists (embed_pck style exports). Every
    "GDPC" occurrence is tried from the end; a candidate is accepted only when
    its file table walks to exactly the end of the file.
    """
    start = data.rfind(PCK_MAGIC)
    while start != -1:
        try:
            blob = data[start:]
            pck = parse_pck(blob)
            return start, pck
        except PckError:
            start = data.rfind(PCK_MAGIC, 0, start)
    return None, None


# --------------------------------------------------------------------------
# Package component enumeration
# --------------------------------------------------------------------------

def macos_components(zip_path, workdir):
    """Unpack a macOS export .zip and return (components, pck_bytes, app_name).

    components: list of dicts {name, path, bytes} for every file in the bundle.
    """
    try:
        archive = zipfile.ZipFile(zip_path)
    except zipfile.BadZipFile as exc:
        raise PckError("cannot read %s as a zip: %s" % (zip_path, exc))
    names = archive.namelist()
    apps = sorted({n.split("/")[0] for n in names if n.endswith(".app/") or ".app/" in n})
    if not apps:
        raise PckError("no .app bundle inside %s" % zip_path)
    app_name = apps[0]
    root = os.path.join(workdir, "extracted")
    archive.extractall(root)
    app_dir = os.path.join(root, app_name)
    if not os.path.isdir(app_dir):
        raise PckError(".app bundle %s not found after extraction" % app_name)
    components = []
    pck_bytes = None
    for dirpath, dirnames, filenames in os.walk(app_dir):
        dirnames.sort()
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, root)
            with open(full, "rb") as fh:
                blob = fh.read()
            components.append({"name": rel, "bytes": len(blob), "sha256": sha256_bytes(blob)})
            if name.endswith(".pck") and pck_bytes is None:
                pck_bytes = blob
    components.sort(key=lambda c: c["name"])
    return components, pck_bytes, app_name


def template_identity(main_path, platform):
    """Best-effort: report whether the main binary is the pinned stock template.

    The Linux export copies the stock template verbatim, so its digest says
    nothing about the game content; the Windows export rewrites the
    executable. Knowing which is which keeps the report honest.
    """
    candidates = []
    ver = None
    for base in (os.path.join(os.path.expanduser("~"), "Library", "Application Support", "Godot", "export_templates"),
                 os.path.join(os.path.expanduser("~"), ".local", "share", "godot", "export_templates")):
        if os.path.isdir(base):
            versions = sorted(os.listdir(base))
            if versions:
                ver = versions[-1]
                candidates.append(os.path.join(base, ver))
    names = {
        "Linux": "linux_release.x86_64",
        "Windows": "windows_release_x86_64.exe",
    }
    if platform not in names or not candidates:
        return {"checked": False, "note": "no export template directory found; template identity not checked"}
    for directory in candidates:
        template = os.path.join(directory, names[platform])
        if os.path.isfile(template):
            same = sha256_file(template) == sha256_file(main_path)
            return {
                "checked": True,
                "template": template,
                "identical": same,
                "note": ("main binary is byte-identical to the pinned stock template; "
                         "its digest identifies no game content"
                         if same else
                         "main binary differs from the pinned stock template (engine export patched it)"),
            }
    return {"checked": False, "note": "template %s not found; template identity not checked" % names[platform]}


# --------------------------------------------------------------------------
# Checks
# --------------------------------------------------------------------------

def is_dev_only(path):
    for pattern in DEV_ONLY_PATTERNS:
        if fnmatch.fnmatch(path, pattern):
            return pattern
    return None


def check_pack_contents(pck, snapshot):
    """Apply the E4 policy to the parsed pack. Returns a result dict.

    Every entry path is validated BEFORE any dev-only policy decision or
    snapshot path join. Malformed spellings are reported separately and never
    counted as a source match.
    """
    dev_only = []
    invalid_paths = []
    valid_entries = []
    for index, entry in enumerate(pck["entries"]):
        _canonical, problem = inspect_resource_path(entry["path"], index)
        if problem:
            invalid_paths.append({"path": entry["path"], "reason": problem})
        else:
            valid_entries.append(entry)
    paths = [entry["path"] for entry in valid_entries]
    required_missing = [r for r in REQUIRED_RUNTIME if r not in paths]
    for prefix in REQUIRED_RUNTIME_PREFIXES:
        if not any(p.startswith(prefix) for p in paths):
            required_missing.append(prefix + "*")
    for entry in valid_entries:
        pattern = is_dev_only(entry["path"])
        if pattern:
            dev_only.append({"path": entry["path"], "matched": pattern})

    source = {"compared": 0, "matched": 0, "engine_generated": 0, "absent": [], "mismatched": []}
    if snapshot:
        for entry in valid_entries:
            path = entry["path"]
            if is_engine_generated(path):
                source["engine_generated"] += 1
                if path.endswith(IMPORT_METADATA_SUFFIX):
                    asset = path[:-len(IMPORT_METADATA_SUFFIX)]
                    if not os.path.isfile(os.path.join(snapshot, asset)):
                        source["absent"].append(asset)
                continue
            candidate = os.path.join(snapshot, path)
            if not os.path.isfile(candidate):
                source["absent"].append(path)
                continue
            source["compared"] += 1
            with open(candidate, "rb") as fh:
                digest = hashlib.md5(fh.read()).hexdigest()
            if digest == entry["md5"]:
                source["matched"] += 1
            else:
                source["mismatched"].append(path)
    return {
        "dev_only": dev_only,
        "required_missing": required_missing,
        "invalid_paths": invalid_paths,
        "source_match": source,
    }


def load_notice_selection():
    """Load the sibling stdlib selector without executing its CLI."""
    path = Path(__file__).resolve().parents[2] / "export_notices" / "select.py"
    spec = importlib.util.spec_from_file_location("roadstorm_export_notice_selection", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load notice selector: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_notice_package(source_root, platform, package_root, manifest_path):
    selector = load_notice_selection()
    platform_key = {"macOS": "macos", "Windows": "windows_x86_64", "Linux": "linux_x86_64"}[platform]
    return selector.verify(Path(source_root), platform_key, Path(package_root), Path(manifest_path))


def legal_source_paths(root):
    """Return the legal texts the presets' include filter selects under root.

    Mirrors include_filter="LICENSE,licenses/*.txt,licenses/notices/*/*.txt"
    with Godot's matching, where "*" also crosses "/": LICENSE plus every
    licenses/**/*.txt regular file. Symlinks are reported separately because
    the export would pack their target bytes, not the link.
    """
    base = Path(root)
    found, symlinks = set(), []
    candidates = [base / "LICENSE"]
    licenses = base / "licenses"
    if licenses.is_dir() and not licenses.is_symlink():
        candidates.extend(sorted(licenses.rglob("*.txt")))
    for path in candidates:
        relative = path.relative_to(base).as_posix()
        if path.is_symlink():
            symlinks.append(relative)
        elif path.is_file():
            found.add(relative)
    return found, symlinks


def stored_entry_bytes(pck_bytes, entry, base):
    start = entry["offset"] + base
    return pck_bytes[start:start + entry["size"]]


def check_legal_texts(pck, pck_bytes, base, snapshot):
    """Require the Licenses screen's documents inside the pack.

    With a frozen snapshot, every legal text in it must be packed with an
    identical SHA-256. Without one, the rule applies only when the package
    ships the Licenses screen: the floor texts must be packed and every notice
    in the packed index must match the SHA-256 the index records.
    """
    entries = {}
    for index, entry in enumerate(pck["entries"]):
        if inspect_resource_path(entry["path"], index)[1] is None:
            entries[entry["path"]] = entry
    readers = [path for path in LEGAL_READERS if path in entries]
    result = {"required_by": "none", "source": None, "expected": [],
              "missing": [], "mismatched": [], "source_problems": [],
              "readers_packaged": readers}
    expected = {}
    if snapshot:
        result["required_by"] = "snapshot"
        result["source"] = str(snapshot)
        found, symlinks = legal_source_paths(snapshot)
        for relative in symlinks:
            result["source_problems"].append("legal source is a symlink: %s" % relative)
        for relative in LEGAL_FLOOR:
            if relative not in found:
                result["source_problems"].append("legal floor text missing from the snapshot: %s" % relative)
        for relative in sorted(found):
            expected[relative] = sha256_file(os.path.join(snapshot, relative))
    elif readers:
        result["required_by"] = "licenses-screen"
        result["source"] = "packed %s" % LEGAL_INDEX
        for relative in LEGAL_FLOOR:
            expected[relative] = None
        index_entry = entries.get(LEGAL_INDEX)
        if index_entry is None:
            result["missing"].append(LEGAL_INDEX)
        else:
            try:
                index = json.loads(stored_entry_bytes(pck_bytes, index_entry, base).decode("utf-8"))
                for record in index["records"]:
                    expected[str(record["destination"])] = str(record["sha256"])
            except (UnicodeDecodeError, ValueError, KeyError, TypeError) as exc:
                result["source_problems"].append("packed %s is unreadable: %s" % (LEGAL_INDEX, exc))
    else:
        result["verdict"] = "NOT_REQUIRED"
        return result
    for relative in sorted(expected):
        entry = entries.get(relative)
        if entry is None:
            result["missing"].append(relative)
            continue
        data = stored_entry_bytes(pck_bytes, entry, base)
        digest = expected[relative]
        if not data or (digest is not None and sha256_bytes(data) != digest):
            result["mismatched"].append(relative)
    result["expected"] = sorted(expected)
    problems = result["missing"] or result["mismatched"] or result["source_problems"]
    result["verdict"] = "FAIL" if problems else "PASS"
    return result


def check_release_candidates(registry_path, pack_paths, purpose=PURPOSE_RELEASE):
    """Check every registered output whose review excludes release.

    Release purpose fails closed when one is packaged. Smoke purpose records
    them (verdict ALLOWED_NOT_FOR_DISTRIBUTION); cmd_check then requires the
    NOT_FOR_DISTRIBUTION stamp. Every release_inclusion=false registry entry
    is listed with its packaged paths, packaged or not.
    """
    registry = json.loads(Path(registry_path).read_text(encoding="utf-8"))
    present = []
    candidates = []
    checked = 0
    for asset in registry.get("assets", []):
        if asset.get("review", {}).get("release_inclusion") is not False:
            continue
        checked += 1
        asset_paths = []
        for output in asset.get("identity", {}).get("output_paths", []):
            matched = []
            if output in pack_paths:
                matched.append(output)
            import_metadata = output + ".import"
            if import_metadata in pack_paths:
                matched.append(import_metadata)
            # Godot commonly omits the source bytes and ships only the
            # imported payload. The pinned 4.7.2 names it
            # .godot/imported/<file name>-<hash>.<type> (for example
            # race_theme_candidate.wav-<md5>.sample); the bare <stem>-<hash>
            # spelling is matched too. Matching is conservative: a collision
            # fails closed in release purpose and is recorded in smoke purpose.
            prefixes = (PurePosixPath(output).name + "-", PurePosixPath(output).stem + "-")
            for pack_path in sorted(pack_paths):
                name = PurePosixPath(pack_path).name
                if pack_path.startswith(".godot/imported/") and name.startswith(prefixes):
                    matched.append(pack_path)
            for path in matched:
                present.append({"asset_id": asset.get("id"), "path": path})
                asset_paths.append(path)
        candidates.append({"asset_id": asset.get("id"), "packaged_paths": asset_paths})
    if not present:
        verdict = "PASS"
    elif purpose == PURPOSE_SMOKE:
        verdict = "ALLOWED_NOT_FOR_DISTRIBUTION"
    else:
        verdict = "FAIL"
    return {"registry": str(registry_path), "excluded_assets_checked": checked,
            "candidates": candidates, "present": present, "purpose": purpose,
            "verdict": verdict}


def check_stamp(package_root):
    """Smoke purpose: the distribution root must carry the stamp file."""
    path = os.path.join(package_root, STAMP_FILE)
    if os.path.islink(path) or not os.path.isfile(path):
        return None, "smoke purpose requires %s in the package root %s" % (STAMP_FILE, package_root)
    with open(path, "rb") as fh:
        data = fh.read()
    if STAMP_TEXT.encode("ascii") not in data:
        return None, "%s does not say %s" % (path, STAMP_TEXT)
    return {"name": STAMP_FILE, "bytes": len(data), "sha256": sha256_bytes(data)}, None


def _shorten(items, limit=8):
    """Render a path list for a one-line problem message, truncated."""
    if len(items) <= limit:
        return ", ".join(items)
    return "%s, ... (%d total; see the report)" % (", ".join(items[:limit]), len(items))


def verdict_for(base_used, verified, failures, policy):
    problems = []
    if failures:
        problems.append("%d pack entr%s failed MD-5 verification: %s" % (
            len(failures), "y" if len(failures) == 1 else "ies", _shorten([f[0] for f in failures])))
    if policy["invalid_paths"]:
        problems.append("%d pack entr%s ha%s an unsafe/non-canonical path: %s" % (
            len(policy["invalid_paths"]),
            "y" if len(policy["invalid_paths"]) == 1 else "ies",
            "s" if len(policy["invalid_paths"]) == 1 else "ve",
            _shorten(["%s (%s)" % (d["path"], d["reason"]) for d in policy["invalid_paths"]])))
    if policy["dev_only"]:
        problems.append("%d development-only path(s) are inside the package: %s" % (
            len(policy["dev_only"]), _shorten([d["path"] for d in policy["dev_only"]])))
    if policy["required_missing"]:
        problems.append("required runtime resource(s) missing: %s" % _shorten(policy["required_missing"]))
    if policy["source_match"]["mismatched"]:
        problems.append("%d entr%s differ from the frozen candidate: %s" % (
            len(policy["source_match"]["mismatched"]),
            "y" if len(policy["source_match"]["mismatched"]) == 1 else "ies",
            _shorten(policy["source_match"]["mismatched"])))
    if policy["source_match"]["absent"]:
        problems.append("%d pack entr%s are not in the frozen candidate: %s" % (
            len(policy["source_match"]["absent"]),
            "y is" if len(policy["source_match"]["absent"]) == 1 else "ies are",
            _shorten(policy["source_match"]["absent"])))
    notices = policy.get("notices")
    if notices and notices.get("verdict") != "PASS":
        for field in ("missing", "extra", "corrupt", "wrong_platform", "provenance"):
            if notices.get(field):
                problems.append("notice %s: %s" % (field, _shorten(notices[field])))
    candidates = policy.get("release_candidates")
    if candidates and candidates.get("verdict") == "FAIL" and candidates.get("present"):
        problems.append("release-excluded candidate asset(s) packaged: %s" % _shorten(
            ["%s (%s)" % (item["asset_id"], item["path"]) for item in candidates["present"]]))
    legal = policy.get("legal_texts")
    if legal and legal.get("verdict") == "FAIL":
        if legal["missing"]:
            problems.append("%d legal text(s) required by the %s are not packaged: %s" % (
                len(legal["missing"]), legal["required_by"], _shorten(legal["missing"])))
        if legal["mismatched"]:
            problems.append("%d packaged legal text(s) differ from the %s: %s" % (
                len(legal["mismatched"]), legal["required_by"], _shorten(legal["mismatched"])))
        for problem in legal["source_problems"]:
            problems.append(problem)
    return problems


# --------------------------------------------------------------------------
# Reporting
# --------------------------------------------------------------------------

def render_report(lines):
    return "\n".join(lines) + "\n"


def reserve_exclusive(path):
    """Create-only reservation of a caller-selected output.

    Uses O_CREAT|O_EXCL|O_WRONLY on the final pathname, so an existing regular
    file, directory, symlink (dangling included) or a concurrent reservation
    fails without changing existing bytes or following a link. The caller keeps
    the descriptor and writes through it; nothing is ever truncated here.
    """
    return os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)


def build_lines(platform, main_path, components, pck_info, policy, problems, base_used, template):
    lines = []
    add = lines.append
    add("# Roadstorm Racer! package inventory and component checksums")
    add("# tool: tools/export_smoke/lib/pack_inventory.py (E3: checksum every")
    add("#       component including the .pck; E4: no development-only content)")
    add("platform=%s" % platform)
    add("main=%s" % os.path.basename(main_path))
    purpose = policy.get("purpose", PURPOSE_RELEASE)
    add("purpose=%s" % purpose)
    if purpose == PURPOSE_SMOKE:
        add("distribution=NOT_FOR_DISTRIBUTION  # smoke purpose: release_inclusion=false candidates may be packaged")
    add("")
    add("## Components (every produced package component)")
    for comp in components:
        add("component=%s bytes=%d sha256=%s" % (comp["name"], comp["bytes"], comp["sha256"]))
    add("component_count=%d" % len(components))
    add("empty_components=%d" % sum(1 for c in components if c["bytes"] == 0))
    add("")
    if template.get("checked"):
        add("## Main binary vs pinned export template")
        add("template=%s" % template["template"])
        add("identical_to_template=%s" % ("yes" if template["identical"] else "no"))
        add("template_note=%s" % template["note"])
        add("")
    if pck_info is None:
        add("## Pack contents")
        add("pck=NONE FOUND (this package carries no resource pack)")
        add("")
    else:
        pck = pck_info["pck"]
        entries = pck_info["entries"]
        add("## Pack contents (the res:// tree inside the .pck)")
        add("pck=%s" % pck_info["name"])
        add("pck_bytes=%d" % pck_info["bytes"])
        add("pck_sha256=%s" % pck_info["sha256"])
        add("pck_format_version=%d" % pck["format_version"])
        add("pck_engine=%s" % pck["engine"])
        add("pck_flags=%d" % pck["flags"])
        add("pck_file_base=%d" % pck["file_base"])
        add("pck_offset_base_used=%d" % base_used)
        add("pck_entries=%d" % pck["count"])
        add("pck_md5_verified=%d" % pck_info["verified"])
        add("pck_md5_failed=%d" % len(pck_info["failures"]))
        for path, reason in pck_info["failures"]:
            add("pck_md5_failure=%s (%s)" % (path, reason))
        add("")
        for entry in pck["entries"]:
            add("entry=%s bytes=%d md5=%s" % (entry["path"], entry["size"], entry["md5"]))
        add("")
        add("## Policy checks (E4)")
        add("invalid_pack_paths=%d" % len(policy.get("invalid_paths", [])))
        for item in policy.get("invalid_paths", []):
            add("invalid_pack_path=%s (%s)" % (item["path"], item["reason"]))
        add("dev_only_present=%d" % len(policy["dev_only"]))
        for item in policy["dev_only"]:
            add("dev_only_path=%s (matched %s)" % (item["path"], item["matched"]))
        add("required_runtime_missing=%d" % len(policy["required_missing"]))
        for item in policy["required_missing"]:
            add("required_runtime_missing_path=%s" % item)
        match = policy["source_match"]
        if match["compared"] or match["engine_generated"] or match["absent"]:
            add("frozen_candidate_entries_compared=%d" % match["compared"])
            add("frozen_candidate_entries_identical=%d" % match["matched"])
            add("frozen_candidate_entries_engine_generated=%d (derived at export: .remap/.gdc/.import/project.binary/.godot caches; an .import entry still needs its source asset in the candidate)"
                % match["engine_generated"])
            add("frozen_candidate_entries_not_in_candidate=%d" % len(match["absent"]))
            for path in match["absent"]:
                add("frozen_candidate_missing_path=%s" % path)
            add("frozen_candidate_entries_different=%d" % len(match["mismatched"]))
            for path in match["mismatched"]:
                add("frozen_candidate_different_path=%s" % path)
        notices = policy.get("notices")
        if notices:
            add("## External notice selection")
            add("notice_platform=%s" % notices["platform"])
            add("notice_verdict=%s" % notices["verdict"])
            add("notice_expected=%d" % notices["expected_count"])
            add("notice_present=%d" % notices["present_count"])
            for field in ("missing", "extra", "corrupt", "wrong_platform", "provenance"):
                add("notice_%s=%d" % (field, len(notices[field])))
                for item in notices[field]:
                    add("notice_%s_path=%s" % (field, item))
            add("")
        candidates = policy.get("release_candidates")
        if candidates:
            add("## Release-excluded asset candidates")
            add("candidate_registry=%s" % candidates["registry"])
            add("candidate_policy=%s" % (
                "allow-and-record (smoke purpose; package stamped NOT_FOR_DISTRIBUTION)"
                if purpose == PURPOSE_SMOKE else "fail-closed (release purpose)"))
            add("candidate_excluded_assets_checked=%d" % candidates["excluded_assets_checked"])
            add("candidate_present=%d" % len(candidates["present"]))
            add("candidate_verdict=%s" % candidates["verdict"])
            for item in candidates.get("candidates", []):
                add("candidate_registry_entry=%s packaged_paths=%d" % (
                    item["asset_id"], len(item["packaged_paths"])))
            for item in candidates["present"]:
                add("candidate_packaged=%s (%s)" % (item["asset_id"], item["path"]))
            add("")
        stamp = policy.get("stamp")
        if stamp:
            add("## Distribution stamp")
            add("stamp=%s" % stamp.get("name", STAMP_FILE))
            add("stamp_verdict=%s" % stamp["verdict"])
            add("")
        legal = policy.get("legal_texts")
        if legal:
            add("## Packed legal texts (Licenses screen runtime documents)")
            add("legal_required_by=%s" % legal["required_by"])
            add("legal_source=%s" % (legal["source"] or "-"))
            add("legal_readers_packaged=%s" % (",".join(legal["readers_packaged"]) or "none"))
            add("legal_expected=%d" % len(legal["expected"]))
            add("legal_missing=%d" % len(legal["missing"]))
            for item in legal["missing"]:
                add("legal_missing_path=%s" % item)
            add("legal_mismatched=%d" % len(legal["mismatched"]))
            for item in legal["mismatched"]:
                add("legal_mismatched_path=%s" % item)
            for item in legal["source_problems"]:
                add("legal_source_problem=%s" % item)
            add("legal_verdict=%s" % legal["verdict"])
            add("")
    add("## What this verifies")
    add("every produced package component is present, non-empty and checksummed")
    add("(SHA-256, size), including the .pck - embedded or sidecar")
    add("the .pck file table parses, is self-consistent and every entry's MD-5")
    add("matches the bytes stored for it in the pack")
    add("no development-only path (tools/, fixtures/, schemas/, docs/, plan/,")
    add("review/, work/, .github/, tests/, *.py, *.sh, assets/manifest.json)")
    add("is inside the package")
    add("the required runtime resources are still inside the package, so the")
    add("exclude filter did not drop a runtime dependency")
    add("when requested, external notice selection hashes and platform identity")
    add("when requested, release_inclusion=false registry outputs are absent")
    add("(release purpose) or recorded under a NOT_FOR_DISTRIBUTION stamp (smoke)")
    add("LICENSE and every licenses/**/*.txt are packed byte-identical to the")
    add("frozen snapshot, or, without one, the Licenses screen's floor texts and")
    add("indexed notices are packed with the SHA-256 the packed index records")
    add("")
    add("## What this does NOT verify")
    for line in NOT_VERIFIED:
        add(line)
    add("")
    add("## Verdict")
    add("verdict=%s" % ("FAIL" if problems else "PASS"))
    for problem in problems:
        add("problem=%s" % problem)
    return lines


# --------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------

def cmd_list(args):
    with open(args.pck, "rb") as fh:
        data = fh.read()
    try:
        pck = parse_pck(data)
    except PckError as exc:
        die(1, "%s: %s" % (args.pck, exc))
    base, verified, failures = verify_pck(data, pck)
    payload = {
        "file": args.pck,
        "bytes": len(data),
        "sha256": sha256_bytes(data),
        "format_version": pck["format_version"],
        "engine": pck["engine"],
        "flags": pck["flags"],
        "file_base": pck["file_base"],
        "offset_base_used": base,
        "entries": pck["count"],
        "md5_verified": verified,
        "md5_failed": len(failures),
        "paths": [e["path"] for e in pck["entries"]],
    }
    if args.format == "json":
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        print("file=%s bytes=%d sha256=%s" % (args.pck, len(data), payload["sha256"]))
        print("format_version=%d engine=%s flags=%d file_base=%d entries=%d"
              % (pck["format_version"], pck["engine"], pck["flags"], pck["file_base"], pck["count"]))
        print("md5_verified=%d md5_failed=%d (offset base %d)" % (verified, len(failures), base))
        for entry in pck["entries"]:
            print("entry=%s bytes=%d md5=%s" % (entry["path"], entry["size"], entry["md5"]))
    return 0 if not failures else 1


def cmd_check(args):
    if not os.path.isfile(args.main):
        die(2, "package not found: %s" % args.main)
    platform = args.platform
    if platform not in ("macOS", "Windows", "Linux"):
        die(2, "unknown platform %r (expected macOS, Windows or Linux)" % platform)
    if args.purpose == PURPOSE_SMOKE and not args.package_root:
        die(2, "--purpose smoke needs --package-root to verify the %s stamp" % STAMP_FILE)

    components = []
    pck_bytes = None
    pck_name = None
    app_name = None
    workdir = None
    try:
        if platform == "macOS":
            workdir = tempfile.mkdtemp(prefix="rs-packinv.")
            components, pck_bytes, app_name = macos_components(args.main, workdir)
            embedded = [c["name"] for c in components if c["name"].endswith(".pck")]
            pck_name = ("%s (embedded in the .app bundle)" % embedded[0]) if embedded else "<none>"
            # The distributed archive itself is a component too.
            components.insert(0, {
                "name": os.path.basename(args.main),
                "bytes": os.path.getsize(args.main),
                "sha256": sha256_file(args.main),
            })
        else:
            main_bytes = os.path.getsize(args.main)
            components.append({
                "name": os.path.basename(args.main),
                "bytes": main_bytes,
                "sha256": sha256_file(args.main),
            })
            sidecar = args.pck
            if sidecar is None:
                guess = os.path.splitext(args.main)[0] + ".pck"
                if os.path.isfile(guess):
                    sidecar = guess
            if sidecar and os.path.isfile(sidecar):
                with open(sidecar, "rb") as fh:
                    pck_bytes = fh.read()
                pck_name = os.path.basename(sidecar)
                components.append({
                    "name": pck_name,
                    "bytes": len(pck_bytes),
                    "sha256": sha256_bytes(pck_bytes),
                })
            else:
                # embed_pck style: the pack is appended to the executable.
                with open(args.main, "rb") as fh:
                    data = fh.read()
                offset, _pck = find_embedded_pck(data)
                if offset is not None:
                    pck_bytes = data[offset:]
                    pck_name = "%s+%d (embedded pack appended to the executable)" % (
                        os.path.basename(args.main), offset)
    finally:
        if workdir and os.path.isdir(workdir):
            import shutil
            shutil.rmtree(workdir, ignore_errors=True)

    empty = [c["name"] for c in components if c["bytes"] == 0]
    if empty:
        die(1, "empty package component(s): %s" % ", ".join(empty))

    pck_info = None
    problems = []
    base_used = 0
    if pck_bytes is None:
        problems.append("no .pck found in the %s package" % platform)
    else:
        try:
            pck = parse_pck(pck_bytes)
        except PckError as exc:
            die(1, "cannot parse the .pck: %s" % exc)
        base_used, verified, failures = verify_pck(pck_bytes, pck)
        pck_info = {
            "pck": pck,
            "entries": [e["path"] for e in pck["entries"]],
            "name": pck_name,
            "bytes": len(pck_bytes),
            "sha256": sha256_bytes(pck_bytes),
            "verified": verified,
            "failures": failures,
        }
        policy = check_pack_contents(pck, args.snapshot)
        policy["purpose"] = args.purpose
        policy["legal_texts"] = check_legal_texts(pck, pck_bytes, base_used, args.snapshot)
        pack_paths = {entry["path"] for entry in pck["entries"]}
        if bool(args.notice_manifest) != bool(args.package_root):
            die(2, "--notice-manifest and --package-root must be supplied together")
        if args.notice_manifest:
            source_root = args.snapshot or str(Path(__file__).resolve().parents[3])
            try:
                policy["notices"] = check_notice_package(
                    source_root, platform, args.package_root, args.notice_manifest)
                components.extend(policy["notices"]["components"])
            except (OSError, ValueError, RuntimeError) as exc:
                policy["notices"] = {"platform": platform, "expected_count": 0,
                    "present_count": 0, "missing": [], "extra": [], "corrupt": [],
                    "wrong_platform": [], "provenance": [], "components": [],
                    "verdict": "FAIL", "error": str(exc)}
                problems.append("notice selection could not be verified: %s" % exc)
        registry = args.asset_registry
        if registry is None and args.snapshot:
            registry = os.path.join(args.snapshot, "assets", "manifest.json")
        if registry:
            try:
                policy["release_candidates"] = check_release_candidates(
                    registry, pack_paths, args.purpose)
            except (OSError, ValueError, json.JSONDecodeError) as exc:
                policy["release_candidates"] = {"registry": registry,
                    "excluded_assets_checked": 0, "candidates": [], "present": [],
                    "purpose": args.purpose, "verdict": "FAIL", "error": str(exc)}
                problems.append("candidate release exclusion could not be verified: %s" % exc)
        if args.purpose == PURPOSE_SMOKE:
            stamp_component, stamp_problem = check_stamp(args.package_root)
            policy["stamp"] = {"name": STAMP_FILE,
                               "verdict": "FAIL" if stamp_problem else "PASS"}
            if stamp_problem:
                problems.append(stamp_problem)
            else:
                components.append(stamp_component)
        elif args.package_root and os.path.lexists(os.path.join(args.package_root, STAMP_FILE)):
            # A smoke-stamped distribution root never passes a release check.
            policy["stamp"] = {"name": STAMP_FILE, "verdict": "FAIL"}
            problems.append("release purpose refuses a package root stamped %s" % STAMP_FILE)
        problems.extend(verdict_for(base_used, verified, failures, policy))
    if pck_info is None:
        policy = {"purpose": args.purpose, "dev_only": [], "required_missing": [], "invalid_paths": [],
                  "source_match": {"compared": 0, "matched": 0, "engine_generated": 0,
                                   "absent": [], "mismatched": []}}

    template = {"checked": False, "note": "not applicable to this platform"}
    if platform in ("Linux", "Windows"):
        template = template_identity(args.main, platform)

    lines = build_lines(platform, args.main, components, pck_info, policy, problems, base_used, template)

    # Reserve every caller-selected output create-only BEFORE writing content,
    # so a failure on the second reservation cannot leave a half-written pair.
    report_fd = None
    json_fd = None
    try:
        if args.report:
            report_fd = reserve_exclusive(args.report)
        if args.json:
            json_fd = reserve_exclusive(args.json)
    except OSError as exc:
        for held in (report_fd, json_fd):
            if held is not None:
                os.close(held)
        die(2, "cannot create output exclusively (existing file/directory/symlink "
               "or concurrent reservation): %s (%s)" % (exc.filename or "?", exc))

    try:
        if report_fd is not None:
            with os.fdopen(report_fd, "w") as fh:
                fh.write(render_report(lines))
            report_fd = None
        if args.sums:
            with open(args.sums, "a") as fh:
                for comp in components:
                    fh.write("%s  %s\n" % (comp["sha256"], comp["name"]))
        if json_fd is not None:
            with os.fdopen(json_fd, "w") as fh:
                json.dump({
                "platform": platform,
                "main": os.path.basename(args.main),
                "app": app_name,
                "components": components,
                "pck": None if pck_info is None else {
                    "name": pck_info["name"],
                    "bytes": pck_info["bytes"],
                    "sha256": pck_info["sha256"],
                    "entries": pck_info["pck"]["count"],
                    "md5_verified": pck_info["verified"],
                    "md5_failed": len(pck_info["failures"]),
                    "paths": pck_info["entries"],
                },
                "purpose": args.purpose,
                "distribution": "NOT_FOR_DISTRIBUTION" if args.purpose == PURPOSE_SMOKE else None,
                "policy": {
                    "dev_only": policy["dev_only"],
                    "required_missing": policy["required_missing"],
                    "invalid_paths": policy.get("invalid_paths", []),
                    "source_match": policy["source_match"],
                    "notices": policy.get("notices"),
                    "release_candidates": policy.get("release_candidates"),
                    "legal_texts": policy.get("legal_texts"),
                    "stamp": policy.get("stamp"),
                },
                "template": template,
                "problems": problems,
                "verdict": "FAIL" if problems else "PASS",
                }, fh, indent=2, sort_keys=True)
            json_fd = None
    except OSError as exc:
        for held in (report_fd, json_fd):
            if held is not None:
                os.close(held)
        die(2, "could not write reserved output: %s" % exc)

    if args.format == "json":
        print(json.dumps({"verdict": "FAIL" if problems else "PASS", "problems": problems}, indent=2))
    elif args.quiet:
        # One-line summary for the shell runner; the full report is in --report.
        if problems:
            print("package_inventory=FAIL problems=%d report=%s" % (len(problems), args.report or "-"))
            for problem in problems:
                sys.stderr.write("pack-inventory FAIL: %s\n" % problem)
        else:
            print("package_inventory=PASS components=%d pack_entries=%d md5_verified=%d report=%s" % (
                len(components),
                0 if pck_info is None else pck_info["pck"]["count"],
                0 if pck_info is None else pck_info["verified"],
                args.report or "-"))
    else:
        for line in lines:
            print(line)
        if problems:
            for problem in problems:
                sys.stderr.write("pack-inventory FAIL: %s\n" % problem)
            return 1
        print("pack-inventory: PASS (%d components, %d pack entries, %d MD-5 verified)"
              % (len(components), 0 if pck_info is None else pck_info["pck"]["count"],
                 0 if pck_info is None else pck_info["verified"]))
    return 1 if problems else 0


def main(argv):
    parser = argparse.ArgumentParser(description="Roadstorm export package inventory and checksums")
    sub = parser.add_subparsers(dest="command")

    p_list = sub.add_parser("list", help="list and verify the contents of a .pck")
    p_list.add_argument("--pck", required=True)
    p_list.add_argument("--format", choices=("text", "json"), default="text")
    p_list.set_defaults(func=cmd_list)

    p_check = sub.add_parser("check", help="checksum and policy-check a produced package")
    p_check.add_argument("--platform", required=True, choices=("macOS", "Windows", "Linux"))
    p_check.add_argument("--main", required=True, help="the produced package (zip/exe/binary)")
    p_check.add_argument("--pck", help="sidecar .pck (default: <main-without-ext>.pck)")
    p_check.add_argument("--snapshot", help="frozen candidate dir, to compare pack entries against")
    p_check.add_argument("--notice-manifest", help="selected notice manifest to verify in the package root")
    p_check.add_argument("--package-root", help="distribution root containing the main artifact and external notices")
    p_check.add_argument("--asset-registry", help="asset registry for release_inclusion=false enforcement (default: <snapshot>/assets/manifest.json)")
    p_check.add_argument("--purpose", choices=(PURPOSE_RELEASE, PURPOSE_SMOKE), default=PURPOSE_RELEASE,
                         help="release (default) fails closed on release_inclusion=false outputs; "
                              "smoke records them and requires %s in --package-root" % STAMP_FILE)
    p_check.add_argument("--report", help="create-only human-readable report (fails if the path exists)")
    p_check.add_argument("--sums", help="append SHA256SUMS lines here (separate append contract; "
                                         "unlike --report/--json this may target an existing file)")
    p_check.add_argument("--json", help="create-only JSON report (fails if the path exists)")
    p_check.add_argument("--format", choices=("text", "json"), default="text")
    p_check.add_argument("--quiet", action="store_true",
                         help="print only the one-line summary; the full report goes to --report")
    p_check.set_defaults(func=cmd_check)

    args = parser.parse_args(argv)
    if not getattr(args, "func", None):
        parser.print_help()
        return 2
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
