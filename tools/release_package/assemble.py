#!/usr/bin/env python3
"""Assemble candidate release archives from verified export-smoke output.

This tool wraps the output of tools/export_smoke/run_export_smoke.sh. It never
exports, signs, notarizes, uploads or publishes anything. It turns the already
checked per-platform packages into deterministic archives that carry the build
identifier, the selected notices, the project's CC0 dedication, the AI-content
disclosure and an honest README, then writes a JSON manifest and SHA256SUMS.

Refusal model:
  * Hard refusal (exit 1, nothing written): the smoke run is not bound to the
    requested source commit, a snapshot file this tool reads differs from the
    smoke run's retained `git archive` (or, with --repo, from the commit), the
    report's archive, candidate or tree digests do not match, the packaged
    build stamp is missing, unstamped or names another commit, a package
    failed its inventory/notice checks, or a package file differs from what
    the inventory verified.
  * Distribution status, one of three:
      - DISTRIBUTION_CANDIDATE: no blocker at all.
      - DEVELOPMENT_PRERELEASE: the only blockers are open target-platform
        verification gates (M9.2 per platform, M9.3) and the rights audit
        (M8.6). Title, destination and publication gates must be closed with
        evidence, and the version must be a SemVer pre-release. Archives and
        release notes say "development pre-release", list the open gates and
        unverified platforms, and never claim release readiness.
      - NOT_FOR_DISTRIBUTION: every other case (release-excluded candidate
        assets packaged, smoke purpose, publication not authorized, placeholder
        package metadata or bundle identifier, default engine icon, unverified
        templates, a snapshot not checked against the source repository, ...).
    `--intent prerelease` refuses unless the status is DEVELOPMENT_PRERELEASE
    or DISTRIBUTION_CANDIDATE; `--intent distributable` refuses unless it is
    DISTRIBUTION_CANDIDATE. A failure after writing starts leaves
    ASSEMBLY_FAILED.txt and no SHA256SUMS.
  * The macOS package is always described as ad-hoc signed and unnotarized,
    and no platform is described as verified unless its committed gate is
    closed with an evidence record. Windows and Linux packages are never
    described as launched.

Commands:
  identity  --repo DIR [--commit REV]
  assemble  --smoke-out DIR --source-commit SHA --out DIR [--repo DIR]
            [--intent candidate|prerelease|distributable] [--platform P]...
            [--templates-dir DIR]
  verify    --dir DIR [--snapshot DIR]

Exit codes: 0 = success, 1 = refused or verification failed, 2 = usage or
environment error. Standard library only; run with `python3 -I`.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import importlib.util
import io
import json
import os
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import types
import zipfile
from pathlib import Path, PurePosixPath

TOOL_RELATIVE = "tools/release_package/assemble.py"
MANIFEST_SCHEMA = "roadstorm.release_package_manifest.v1"
BUILD_INFO_SCHEMA = "roadstorm.release_build_info.v1"
GATES_SCHEMA = "roadstorm.release_gates.v1"
STAMP_SCHEMA = "roadstorm.build_stamp.v1"
STAMP_PATH = "assets/branding/build_stamp.json"
GATES_PATH = "tools/release_package/release_gates.json"
REGISTRY_PATH = "assets/manifest.json"
ENGINE_PIN_PATH = "tools/toolchain/pin/engine.txt"
TEMPLATE_PIN_PATH = "tools/toolchain/pin/checksums.txt"
NOTICE_SUMMARY_PATH = "tools/export_notices/summary.json"
PACK_INVENTORY_PATH = "tools/export_smoke/lib/pack_inventory.py"
NOTICE_SELECTOR_PATH = "tools/export_notices/select.py"
PRESETS_PATH = "export_presets.cfg"
REPORT_NAME = "export-smoke-report.txt"
SMOKE_STAMP = "NOT_FOR_DISTRIBUTION.txt"
SELECTION_FILE = "NOTICE_SELECTION.json"
MANIFEST_NAME = "release-manifest.json"
SUMS_NAME = "SHA256SUMS"
FAILURE_MARKER = "ASSEMBLY_FAILED.txt"
PRERELEASE_STAMP = "DEVELOPMENT_PRERELEASE.txt"
NOTES_NAME = "RELEASE_NOTES.md"
# Player documents shipped inside every archive (docs/ is not packaged). They
# are committed beside this tool and bound to the commit like every other
# snapshot input.
PLAYER_DOCS_DIR = "tools/release_package/player/"
PLAYER_DOCS = ("CONTROLS.txt", "KNOWN_ISSUES.txt", "RELEASE_NOTES.txt")
# run_export_smoke.sh retains the exact `git archive` bytes it extracted.
CANDIDATE_STAGE_GLOB = ".candidate-snapshot.stage.*"
CANDIDATE_TAR = "candidate.tar"
# Snapshot inputs read or executed here (or by the candidate's notice tooling
# that verify_extracted runs). Each is bound to the committed archive.
BOUND_FILES = ("project.godot", "README.md", "LICENSE", STAMP_PATH, GATES_PATH, REGISTRY_PATH,
               ENGINE_PIN_PATH, TEMPLATE_PIN_PATH, NOTICE_SUMMARY_PATH, PACK_INVENTORY_PATH,
               NOTICE_SELECTOR_PATH)
BOUND_PREFIXES = ("licenses/", "tools/export_notices/", PLAYER_DOCS_DIR)
# `git archive` rewrites these through export-subst, so their committed blobs
# legitimately differ from the archive member.
EXPORT_SUBST_PATHS = frozenset({STAMP_PATH})

WORKING_TITLE = "Roadstorm Racer!"
NOT_FOR_DISTRIBUTION = "NOT_FOR_DISTRIBUTION"
DEVELOPMENT_PRERELEASE = "DEVELOPMENT_PRERELEASE"
DISTRIBUTION_CANDIDATE = "DISTRIBUTION_CANDIDATE"
STATUSES = (NOT_FOR_DISTRIBUTION, DEVELOPMENT_PRERELEASE, DISTRIBUTION_CANDIDATE)
SHORT_COMMIT = 12
TEMPLATE_DEFAULT_ICON_MEMBER = "macos_template.app/Contents/Resources/icon.icns"
# Whole-value placeholder markers: a 0.0.0 version core, a `placeholder`
# pre-release identifier, and reserved (RFC 2606) or placeholder labels in a
# bundle identifier. Substrings never match, so 10.0.0 is a real version.
PLACEHOLDER_VERSION_CORE = "0.0.0"
PLACEHOLDER_LABEL = "placeholder"
RESERVED_BUNDLE_LABELS = frozenset({PLACEHOLDER_LABEL, "example", "invalid", "localhost", "test"})
MACOS_PRESET = "macOS Apple Silicon"
WINDOWS_PRESET = "Windows x86-64"
# Packaged build metadata that is not creative material and therefore has no
# asset-registry record by design.
NON_CREATIVE_ASSET_PATHS = frozenset({STAMP_PATH})

SEMVER = re.compile(
    r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)"
    r"(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?$")
FULL_SHA = re.compile(r"^[0-9a-f]{40}$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")
BUNDLE_ID = re.compile(r"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$")
# One `sha256sum` text-mode line naming a top-level file in the output dir.
SUMS_LINE = re.compile(r"^([0-9a-f]{64})  ([^/\\\x00-\x1f]+)$")


class PLATFORM:
    """Per-platform constants shared with tools/export_smoke."""
    ALL = ("macOS", "Windows", "Linux")
    NOTICE_KEY = {"macOS": "macos", "Windows": "windows_x86_64", "Linux": "linux_x86_64"}
    SLUG = {"macOS": "macos-universal", "Windows": "windows-x86_64", "Linux": "linux-x86_64"}
    DISPLAY = {"macOS": "macOS (universal binary, for Apple Silicon Macs)",
               "Windows": "Windows x86-64", "Linux": "Linux x86-64"}
    TEMPLATE_PIN = {"macOS": ("macos.zip", "templates_macos_zip_sha256"),
                    "Windows": ("windows_release_x86_64.exe", "templates_windows_x86_64_sha256"),
                    "Linux": ("linux_release.x86_64", "templates_linux_x86_64_sha256")}


# Owner and verification gates that must each be recorded in GATES_PATH.
# Closing one requires a committed evidence record; the tool cannot decide them.
REQUIRED_GATES = (
    "m9_6_title", "m9_6_destination", "m9_7_publication",
    "m9_2_macos", "m9_2_windows", "m9_2_linux",
    "m9_3_quarantine", "m8_6_rights_audit",
)
PLATFORM_GATE = {"macOS": "m9_2_macos", "Windows": "m9_2_windows", "Linux": "m9_2_linux"}
# Gates that a development pre-release may leave open: target-platform
# verification and the rights audit. The owner authorized publishing builds
# while these are open, labelled as development pre-releases
# (docs/evidence/owner-decisions-20261207.md). Any other open gate, title,
# destination and publication included, keeps archives NOT_FOR_DISTRIBUTION.
PRERELEASE_OPEN_GATES = frozenset({"m9_2_macos", "m9_2_windows", "m9_2_linux", "m9_3_quarantine",
                                   "m8_6_rights_audit"})
# Release inclusion without an approved review needs a complete owner
# approval (tools/asset_manifest/manifest_validator.py, review.release_basis).
RELEASE_BASIS_KINDS = ("owner_approval",)
RELEASE_BASIS_TEXT_FIELDS = ("date", "record", "statement", "scope")
RELEASE_BASIS_RECORD_DIRS = ("docs/evidence/", "provenance/")


class Refusal(Exception):
    """A hard refusal: the inputs cannot be packaged at all."""


class UsageError(Exception):
    pass


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_json(value) -> str:
    return json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def safe_relative(value: str) -> str:
    """Return a canonical relative POSIX path or raise Refusal."""
    path = PurePosixPath(value)
    if (not value or path.is_absolute() or "\\" in value or ":" in value
            or any(part in ("", ".", "..") for part in path.parts)):
        raise Refusal("unsafe relative path: %r" % value)
    return path.as_posix()


def open_regular_file(root: Path, relative: str, what: str):
    """Open root/relative for reading only if it is a regular file inside root.

    Every component is checked with lstat and the final open uses O_NOFOLLOW,
    so a symlinked file or directory anywhere on the path is refused instead
    of followed to bytes outside root.
    """
    relative = safe_relative(relative)
    parts = relative.split("/")
    current = root
    mode = 0
    for index, part in enumerate(parts):
        current = current / part
        try:
            mode = os.lstat(current).st_mode
        except FileNotFoundError:
            raise Refusal("%s %s does not exist" % (what, relative))
        except OSError as exc:
            raise Refusal("cannot inspect %s %s: %s" % (what, relative, exc))
        if stat.S_ISLNK(mode):
            raise Refusal("%s %s goes through a symlink (%s); only regular files inside %s are accepted"
                          % (what, relative, "/".join(parts[:index + 1]), root.name))
        if index < len(parts) - 1 and not stat.S_ISDIR(mode):
            raise Refusal("%s %s: %s is not a directory" % (what, relative, "/".join(parts[:index + 1])))
    if not stat.S_ISREG(mode):
        raise Refusal("%s %s is not a regular file" % (what, relative))
    try:
        fd = os.open(current, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))
    except OSError as exc:
        raise Refusal("cannot open %s %s: %s" % (what, relative, exc))
    stream = os.fdopen(fd, "rb")
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        stream.close()
        raise Refusal("%s %s is not a regular file" % (what, relative))
    return stream


def read_regular_file(root: Path, relative: str, what: str) -> bytes:
    with open_regular_file(root, relative, what) as stream:
        return stream.read()


def strip_comment(value: str) -> str:
    """Drop a trailing `  # comment` from a report value."""
    index = value.find("  #")
    return (value[:index] if index >= 0 else value).strip()


LIST_MARKER = re.compile(r"^(- |\d+\. )")


def wrap(text: str, width: int = 76) -> list[str]:
    """Greedy word wrap; list items get a hanging indent under their text."""
    marker = LIST_MARKER.match(text)
    hang = " " * len(marker.group(0)) if marker else ""
    lines, current = [], ""
    for word in text.split():
        if current and len(current) + 1 + len(word) > width:
            lines.append(current)
            current = hang + word
        else:
            current = word if not current else current + " " + word
    if current:
        lines.append(current)
    return lines


# ---------------------------------------------------------------------------
# Parsing inputs
# ---------------------------------------------------------------------------

PLATFORM_LINE = re.compile(r'^platform=(\S+) preset="([^"]*)" status=(\S+) out=(.+)$')


def parse_smoke_report(text: str) -> dict:
    """Parse export-smoke-report.txt into header, platforms and honest status.

    Header lines are `key=value`; a platform block starts with `platform=` and
    owns the following indented `key=value` lines (repeated keys keep every
    value in order). Values lose a trailing `  # comment`.
    """
    header: dict[str, str] = {}
    honest: dict[str, str] = {}
    platforms: dict[str, dict] = {}
    current = None
    in_honest = False
    for raw in text.splitlines():
        if not raw.strip():
            continue
        if raw.startswith("# Honest status"):
            in_honest, current = True, None
            continue
        if raw.startswith("#"):
            continue
        match = PLATFORM_LINE.match(raw)
        if match:
            name = match.group(1)
            if name in platforms:
                raise Refusal("smoke report lists platform %s twice" % name)
            current = {"platform": name, "preset": match.group(2), "status": match.group(3),
                       "out": match.group(4).strip(), "fields": {}}
            platforms[name] = current
            continue
        if raw.startswith("  ") and current is not None:
            line = raw.strip()
            if "=" not in line:
                continue
            key, value = line.split("=", 1)
            current["fields"].setdefault(key, []).append(strip_comment(value))
            continue
        if "=" in raw:
            key, value = raw.split("=", 1)
            (honest if in_honest else header)[key.strip()] = strip_comment(value)
            current = None
    return {"header": header, "platforms": platforms, "honest": honest}


def last_field(block: dict, key: str) -> str:
    values = block["fields"].get(key) or [""]
    return values[-1].split(" ", 1)[0] if key == "package_inventory" else values[-1]


def inventory_summary(block: dict) -> dict[str, str]:
    """Counts pack_inventory.py printed into the report when it passed.

    The line reads `package_inventory=PASS components=N pack_entries=M ...`;
    the counts bind package-inventory-<platform>.json to the smoke run.
    """
    for value in block["fields"].get("package_inventory", []):
        tokens = value.split(" ")
        if tokens[0] == "PASS" and any(token.startswith("components=") for token in tokens):
            return dict(token.split("=", 1) for token in tokens[1:] if "=" in token)
    return {}


def read_ini_value(text: str, section: str, key: str) -> str | None:
    """Return an unescaped quoted string value from a Godot .cfg/.godot file."""
    current = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1]
            continue
        if current != section or "=" not in line:
            continue
        name, value = line.split("=", 1)
        if name.strip() != key:
            continue
        value = value.strip()
        if len(value) < 2 or not (value.startswith('"') and value.endswith('"')):
            raise Refusal("%s/%s is not a quoted string: %r" % (section, key, value))
        inner = value[1:-1]
        if '"' in inner or "\\" in inner:
            raise Refusal("%s/%s uses escapes this tool does not interpret: %r" % (section, key, value))
        return inner
    return None


def preset_sections(text: str) -> dict[str, str]:
    """Map preset names to their `[preset.N.options]` section names."""
    names: dict[str, str] = {}
    section = None
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
            continue
        if section and re.fullmatch(r"preset\.\d+", section) and line.startswith("name="):
            names[line.split("=", 1)[1].strip().strip('"')] = section + ".options"
    return names


def parse_pin(text: str) -> dict[str, str]:
    values = {}
    for raw in text.splitlines():
        line = raw.strip()
        if line and not line.startswith("#") and "=" in line:
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip()
    return values


def parse_build_stamp(data: bytes) -> dict:
    """Validate a git-archive build stamp. Raises Refusal when unusable."""
    try:
        stamp = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise Refusal("build stamp is not valid UTF-8 JSON: %s" % exc)
    if not isinstance(stamp, dict) or stamp.get("schema") != STAMP_SCHEMA:
        raise Refusal("build stamp schema is not %s" % STAMP_SCHEMA)
    commit = str(stamp.get("source_commit", ""))
    if commit.startswith("$Format:"):
        raise Refusal("build stamp is unstamped ($Format placeholder): the package was not built from "
                      "`git archive` of a commit, so it may contain uncommitted changes")
    if not FULL_SHA.match(commit):
        raise Refusal("build stamp source_commit is not a full lowercase SHA: %r" % commit)
    date_text = str(stamp.get("source_commit_date", ""))
    try:
        when = _dt.datetime.fromisoformat(date_text.replace("Z", "+00:00"))
    except ValueError:
        raise Refusal("build stamp source_commit_date is not ISO 8601: %r" % date_text)
    if when.tzinfo is None:
        raise Refusal("build stamp source_commit_date has no timezone: %r" % date_text)
    return {"source_commit": commit, "source_commit_date": date_text,
            "commit_time_utc": when.astimezone(_dt.timezone.utc)}


def derive_identity(version: str | None, commit: str) -> dict:
    """Combine the committed project version and the exact source commit."""
    if not version:
        raise Refusal("project.godot has no application/config/version")
    match = SEMVER.match(version)
    if not match:
        raise Refusal("project version %r is not a SemVer version without build metadata" % version)
    core = ".".join(match.group(index) for index in (1, 2, 3))
    prerelease = match.group(4).split(".") if match.group(4) else []
    if core == PLACEHOLDER_VERSION_CORE or PLACEHOLDER_LABEL in prerelease:
        raise Refusal("project version %r is a placeholder" % version)
    if not FULL_SHA.match(commit):
        raise Refusal("source commit %r is not a full lowercase SHA" % commit)
    short = commit[:SHORT_COMMIT]
    return {"version": version, "source_commit": commit, "short_commit": short,
            "build_id": "%s+%s" % (version, short),
            "numeric_version": version.split("-", 1)[0],
            "prerelease": "-" in version}


def distribution_status(blockers: list[dict]) -> str:
    """Map the blocker list to one of the three distribution states.

    A development pre-release is the narrow case the owner authorized: only
    platform-verification and rights-audit gates are open. Everything else
    that blocks, an open publication-side gate included, is
    NOT_FOR_DISTRIBUTION.
    """
    if not blockers:
        return DISTRIBUTION_CANDIDATE
    if all(blocker["id"].startswith("gate:") and blocker["id"][len("gate:"):] in PRERELEASE_OPEN_GATES
           for blocker in blockers):
        return DEVELOPMENT_PRERELEASE
    return NOT_FOR_DISTRIBUTION


def release_notes_section(text: str, version: str) -> list[str] | None:
    """Lines of the `## <version>` section of RELEASE_NOTES.txt, or None.

    A heading may carry a parenthesised label after the version, for example
    `## 0.1.0-dev.1 (development pre-release)`.
    """
    lines = text.splitlines()
    heading = re.compile(r"^## %s(?: \(.*\))?$" % re.escape(version))
    for index, line in enumerate(lines):
        if heading.match(line.strip()):
            body = []
            for raw in lines[index + 1:]:
                if raw.startswith("## "):
                    break
                body.append(raw.rstrip())
            while body and not body[0].strip():
                body.pop(0)
            while body and not body[-1].strip():
                body.pop()
            return body if body else None
    return None


def open_gate_records(gates: list[dict]) -> list[dict]:
    return [{"id": gate["id"], "milestone": gate["milestone"], "description": gate["description"]}
            for gate in gates if gate["status"] != "closed"]


def unverified_platforms(gates: list[dict], platforms) -> list[str]:
    """Packaged platforms whose M9.2 target-OS gate is still open."""
    by_id = {gate["id"]: gate for gate in gates}
    return [platform for platform in PLATFORM.ALL if platform in platforms
            and by_id.get(PLATFORM_GATE[platform], {}).get("status") != "closed"]


def release_basis_problem(basis, record_present) -> str | None:
    """Why ``review.release_basis`` is not a complete owner approval, or None."""
    if not isinstance(basis, dict):
        return "no review.release_basis"
    if basis.get("kind") not in RELEASE_BASIS_KINDS:
        return "release_basis.kind is %r, not one of %s" % (basis.get("kind"), ", ".join(RELEASE_BASIS_KINDS))
    for key in RELEASE_BASIS_TEXT_FIELDS:
        value = basis.get(key)
        if not isinstance(value, str) or value.strip().lower() in ("", "unknown"):
            return "release_basis.%s is missing or unknown" % key
    try:
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", basis["date"]):
            raise ValueError
        _dt.date.fromisoformat(basis["date"])
    except ValueError:
        return "release_basis.date %r is not a real YYYY-MM-DD date" % basis["date"]
    record = basis["record"]
    if not record.startswith(RELEASE_BASIS_RECORD_DIRS) or not record_present(record):
        return "release_basis.record %s is not a decision record under %s in the candidate" % (
            record, " or ".join(RELEASE_BASIS_RECORD_DIRS))
    return None


def release_inclusion_problems(registry, record_present) -> list[str]:
    """Registry entries marked for release that no review or owner approval allows.

    The asset validator enforces the same rule in CI. The assembler repeats the
    part that decides release inclusion, because export_smoke only excludes
    release_inclusion=false entries and a tag can be built without a CI run:
    a rejected entry, or a non-approved one without a complete owner approval
    whose record is in the candidate, must never ship.
    """
    problems = []
    entries = registry.get("assets") if isinstance(registry, dict) else None
    if not isinstance(entries, list):
        return ["the registry has no assets list"]
    for entry in entries:
        review = entry.get("review") if isinstance(entry, dict) else None
        if not isinstance(review, dict) or review.get("release_inclusion") is not True:
            continue
        label = str(entry.get("id", "?"))
        status = review.get("status")
        if status == "rejected":
            problems.append("%s: review.status is rejected but release_inclusion is true" % label)
        elif status != "approved":
            reason = release_basis_problem(review.get("release_basis"), record_present)
            if reason:
                problems.append("%s: release_inclusion is true with review.status %r and %s" % (label, status, reason))
    return problems


def owner_approved_assets(registry: dict, pack_paths: set[str]) -> list[str]:
    """Packaged registry entries released on the owner's approval, not a review."""
    found = []
    for entry in registry.get("assets", []):
        review = entry.get("review") or {}
        basis = review.get("release_basis") or {}
        if review.get("release_inclusion") is not True or basis.get("kind") != "owner_approval" \
                or review.get("status") == "approved":
            continue
        outputs = (entry.get("identity") or {}).get("output_paths") or []
        if any(path in pack_paths or path + ".import" in pack_paths for path in outputs):
            found.append(str(entry.get("id", "")))
    return sorted(found)


def archive_stem(identity: dict, platform: str, status: str) -> str:
    stem = "Roadstorm-%s-%s-%s" % (identity["version"], identity["short_commit"], PLATFORM.SLUG[platform])
    return stem + ("-" + NOT_FOR_DISTRIBUTION if status == NOT_FOR_DISTRIBUTION else "")


def parse_gates(data: bytes) -> list[dict]:
    """Validate the committed gate record. Raises Refusal."""
    try:
        document = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise Refusal("cannot read %s: %s" % (GATES_PATH, exc))
    if not isinstance(document, dict) or document.get("schema") != GATES_SCHEMA or not isinstance(document.get("gates"), list):
        raise Refusal("%s does not follow %s" % (GATES_PATH, GATES_SCHEMA))
    gates, seen = [], set()
    for gate in document["gates"]:
        if not isinstance(gate, dict):
            raise Refusal("%s contains a non-object gate" % GATES_PATH)
        gate_id = str(gate.get("id", ""))
        if not gate_id or gate_id in seen:
            raise Refusal("%s has a missing or duplicate gate id %r" % (GATES_PATH, gate_id))
        seen.add(gate_id)
        status = gate.get("status")
        if status not in ("open", "closed"):
            raise Refusal("gate %s has status %r (expected open or closed)" % (gate_id, status))
        evidence = gate.get("evidence")
        if status == "closed":
            if not isinstance(evidence, str) or not evidence.startswith("docs/evidence/"):
                raise Refusal("closed gate %s needs a docs/evidence/ record" % gate_id)
            evidence = safe_relative(evidence)
        gates.append({"id": gate_id, "milestone": str(gate.get("milestone", "")),
                      "owner": str(gate.get("owner", "")), "status": status,
                      "description": str(gate.get("description", "")),
                      "evidence": evidence if status == "closed" else None})
    missing = [gate_id for gate_id in REQUIRED_GATES if gate_id not in seen]
    if missing:
        raise Refusal("%s is missing required gates: %s" % (GATES_PATH, ", ".join(missing)))
    return gates


def gate_evidence(gates: list[dict]) -> list[str]:
    return sorted({gate["evidence"] for gate in gates if gate["status"] == "closed"})


def gates_digest(records: list[dict]) -> str:
    """SHA-256 over the gate record and every cited evidence file.

    records is [{"path", "sha256"}] for GATES_PATH followed by the sorted
    evidence paths; `identity` computes the same value from the commit.
    """
    return sha256_bytes(canonical_json(records).encode("utf-8"))


def git_blobs(repo: Path, commit: str, paths: list[str]) -> dict[str, bytes]:
    """Read committed file bytes with one `git cat-file --batch`."""
    if not paths:
        return {}
    request = "".join("%s:%s\n" % (commit, path) for path in paths).encode("utf-8")
    completed = subprocess.run(["git", "-C", str(repo), "cat-file", "--batch"], input=request,
                               capture_output=True, check=False)
    if completed.returncode != 0:
        raise Refusal("git cat-file failed: %s" % completed.stderr.decode("utf-8", "replace").strip())
    output, offset, blobs = completed.stdout, 0, {}
    for path in paths:
        end = output.find(b"\n", offset)
        fields = output[offset:end].decode("utf-8", "replace").split(" ") if end >= 0 else []
        if len(fields) != 3 or fields[1] != "blob" or not fields[2].isdigit():
            raise Refusal("source repository has no file %s at %s" % (path, commit))
        size = int(fields[2])
        blobs[path] = output[end + 1:end + 1 + size]
        offset = end + 1 + size + 1
    return blobs


class CandidateSource:
    """The candidate snapshot, bound to the smoke run's retained `git archive`.

    run_export_smoke.sh extracts `git archive <commit>` into candidate-snapshot/,
    keeps the archive as .candidate-snapshot.stage.*/candidate.tar, and reports
    its SHA-256 (archive_sha256) plus a candidate digest over the archive,
    presets and project.godot digests. read() returns a snapshot file only when
    it is a regular file reached without symlinks and byte-identical to the
    archive member, so a snapshot edited after the smoke run (closing gates,
    for example) is refused. The report and the archive share one writable
    directory, so only verify_repository() can show that they were not rebuilt
    together: it binds head_tree and every file read here to the commit.
    """

    def __init__(self, smoke_out: Path, snapshot: Path, header: dict):
        self.snapshot = snapshot
        self.header = header
        self.files: dict[str, str] = {}  # relative path -> SHA-256 of the bytes returned
        for key in ("archive_sha256", "presets_sha256", "project_godot_sha256", "candidate_digest"):
            if not HEX64.match(header.get(key) or ""):
                raise Refusal("smoke report %s is missing or not a SHA-256: %r" % (key, header.get(key)))
        if not FULL_SHA.match(header.get("head_tree") or ""):
            raise Refusal("smoke report head_tree is missing or not a full SHA: %r" % header.get("head_tree"))
        # Same bytes as run_export_smoke.sh's .candidate-digest-input.
        digest_input = "".join("%s=%s\n" % (key, header[key])
                               for key in ("archive_sha256", "presets_sha256", "project_godot_sha256"))
        if sha256_bytes(digest_input.encode("ascii")) != header["candidate_digest"]:
            raise Refusal("smoke report candidate_digest does not match its archive_sha256, presets_sha256 "
                          "and project_godot_sha256")
        stages = sorted(smoke_out.glob(CANDIDATE_STAGE_GLOB))
        if len(stages) != 1:
            raise Refusal("smoke output must retain exactly one %s/%s (found %d)"
                          % (CANDIDATE_STAGE_GLOB, CANDIDATE_TAR, len(stages)))
        self._stream = open_regular_file(smoke_out, "%s/%s" % (stages[0].name, CANDIDATE_TAR), "retained archive")
        try:
            digest = hashlib.sha256()
            for chunk in iter(lambda: self._stream.read(1024 * 1024), b""):
                digest.update(chunk)
            if digest.hexdigest() != header["archive_sha256"]:
                raise Refusal("retained %s does not match the smoke report's archive_sha256" % CANDIDATE_TAR)
            self._stream.seek(0)
            try:
                self._tar = tarfile.open(fileobj=self._stream, mode="r:")
                members = self._tar.getmembers()
            except tarfile.TarError as exc:
                raise Refusal("cannot read the retained %s: %s" % (CANDIDATE_TAR, exc))
            if self._tar.pax_headers.get("comment") != header.get("head_commit"):
                raise Refusal("retained %s was not archived from commit %s" % (CANDIDATE_TAR, header.get("head_commit")))
            self._members: dict[str, tarfile.TarInfo] = {}
            for member in members:
                if member.name in self._members:
                    raise Refusal("retained %s lists %s twice" % (CANDIDATE_TAR, member.name))
                self._members[member.name] = member
        except BaseException:
            self._stream.close()
            raise

    def close(self) -> None:
        self._tar.close()
        self._stream.close()

    def has(self, relative: str) -> bool:
        member = self._members.get(relative)
        return member is not None and member.isreg()

    def read(self, relative: str, what: str = "candidate file") -> bytes:
        relative = safe_relative(relative)
        data = read_regular_file(self.snapshot, relative, what)
        if not self.has(relative):
            raise Refusal("candidate-snapshot/%s is not a regular file in the committed archive" % relative)
        if data != self._tar.extractfile(self._members[relative]).read():
            raise Refusal("candidate-snapshot/%s differs from the committed archive the smoke run exported" % relative)
        self.files[relative] = sha256_bytes(data)
        return data

    def text(self, relative: str) -> str:
        try:
            return self.read(relative).decode("utf-8")
        except UnicodeDecodeError as exc:
            raise Refusal("candidate %s is not UTF-8: %s" % (relative, exc))

    def json(self, relative: str):
        try:
            return json.loads(self.text(relative))
        except json.JSONDecodeError as exc:
            raise Refusal("candidate %s is not JSON: %s" % (relative, exc))

    def read_prefixes(self, prefixes: tuple[str, ...]) -> None:
        for name in sorted(self._members):
            if name.startswith(prefixes) and self._members[name].isreg():
                self.read(name)

    def verify_repository(self, repo: Path) -> None:
        commit = self.header["head_commit"]
        resolved = git(repo, "rev-parse", "--verify", "--quiet", commit + "^{commit}").strip()
        if resolved != commit:
            raise Refusal("source repository %s does not contain commit %s" % (repo, commit))
        tree = git(repo, "rev-parse", "--verify", "--quiet", commit + "^{tree}").strip()
        if tree != self.header["head_tree"]:
            raise Refusal("smoke report head_tree %s is not the tree of %s (%s)" % (self.header["head_tree"], commit, tree))
        paths = sorted(path for path in self.files if path not in EXPORT_SUBST_PATHS)
        blobs = git_blobs(repo, commit, paths + [PRESETS_PATH])
        for path in paths:
            if sha256_bytes(blobs[path]) != self.files[path]:
                raise Refusal("candidate %s differs from the source repository's %s:%s" % (path, commit[:SHORT_COMMIT], path))
        if sha256_bytes(blobs[PRESETS_PATH]) != self.header["presets_sha256"]:
            raise Refusal("smoke report presets_sha256 differs from the source repository's %s" % PRESETS_PATH)


def load_gates(source: CandidateSource) -> tuple[list[dict], list[dict]]:
    """Load the committed gates and bind every cited evidence file."""
    gates = parse_gates(source.read(GATES_PATH))
    records = [{"path": GATES_PATH, "sha256": source.files[GATES_PATH]}]
    for evidence in gate_evidence(gates):
        source.read(evidence, "closed-gate evidence")
        records.append({"path": evidence, "sha256": source.files[evidence]})
    return gates, records


def extract_disclosure(readme_text: str) -> str:
    """Return the standing LLM disclosure from README.md as plain text."""
    for raw in readme_text.splitlines():
        line = raw.lstrip("> ").strip()
        if line.startswith("LLM disclosure:"):
            return re.sub(r"\[`?([^`\]]+)`?\]\([^)]*\)", r"\1", line)
    raise Refusal("README.md has no standing 'LLM disclosure:' line; provider terms require the label")


def extract_quote(markdown: str, heading: str) -> str:
    """Return the first blockquote under a `## heading` as one paragraph."""
    lines = markdown.splitlines()
    try:
        start = lines.index("## " + heading)
    except ValueError:
        raise Refusal("licenses/README.md has no '## %s' section" % heading)
    quote = []
    for raw in lines[start + 1:]:
        if raw.startswith("## "):
            break
        if raw.startswith(">"):
            quote.append(raw[1:].strip())
        elif quote:
            break
    if not quote:
        raise Refusal("licenses/README.md '## %s' has no quoted statement" % heading)
    text = " ".join(part for part in quote if part)
    text = re.sub(r"<(https?://[^>]+)>", r"\1", text)
    return text.strip().strip("“”\"")


# ---------------------------------------------------------------------------
# Package inspection
# ---------------------------------------------------------------------------

def load_pack_inventory(source: CandidateSource):
    """Run the candidate's own pck parser from its bound bytes."""
    data = source.read(PACK_INVENTORY_PATH)
    module = types.ModuleType("roadstorm_pack_inventory")
    module.__file__ = str(source.snapshot / PACK_INVENTORY_PATH)
    exec(compile(data, module.__file__, "exec"), module.__dict__)
    return module


def inspect_pck(pack_module, pck_bytes: bytes) -> tuple[dict, int]:
    """Parse a .pck and verify every entry's MD-5. Returns (pck, base)."""
    try:
        pck = pack_module.parse_pck(pck_bytes)
    except pack_module.PckError as exc:
        raise Refusal("cannot parse the package .pck: %s" % exc)
    base, verified, failures = pack_module.verify_pck(pck_bytes, pck)
    if failures or verified != len(pck["entries"]):
        raise Refusal("package .pck has %d entries failing MD-5 verification" % len(failures))
    return pck, base


def packed_file(pack_module, pck_bytes: bytes, res_path: str) -> bytes:
    """Return one packed entry's stored bytes after verifying every MD-5."""
    pck, base = inspect_pck(pack_module, pck_bytes)
    for entry in pck["entries"]:
        if entry["path"] == res_path:
            return pack_module.stored_entry_bytes(pck_bytes, entry, base)
    raise Refusal("package .pck does not contain %s" % res_path)


def zip_mode(info: zipfile.ZipInfo) -> int:
    return 0o755 if (info.external_attr >> 16) & 0o111 else 0o644


class Package:
    """One verified smoke package and the bytes it contributes to an archive.

    Every file is read once at preflight, checked against the inventory, and
    archived from those same bytes, so a later change on disk cannot reach an
    archive.
    """

    def __init__(self, platform: str, block: dict, smoke_out: Path, inventory: dict, inventory_bytes: bytes):
        self.platform = platform
        self.block = block
        self.root = smoke_out / ("package-" + platform)
        self.inventory = inventory
        self.inventory_sha256 = sha256_bytes(inventory_bytes)
        self.main_name = safe_relative(block["out"])
        self.files: list[tuple[str, int, bytes]] = []  # (relative path, mode, verified bytes)
        self.app_name = inventory.get("app")
        self.info_plist: dict = {}
        self.icon_sha256 = None
        self.pck_bytes = b""
        self.pck_paths: list[str] = []
        self.release_candidates: list[dict] = []


def _walk_package(platform: str, root: Path) -> dict[str, bytes]:
    """Read every package file once; refuse symlinked files and directories."""
    if os.path.islink(root) or not root.is_dir():
        raise Refusal("missing package directory %s" % root.name)
    found = {}
    for directory, dirnames, filenames in os.walk(root):
        for name in dirnames + filenames:
            if os.path.islink(os.path.join(directory, name)):
                raise Refusal("%s package contains a symlink: %s" % (
                    platform, (Path(directory) / name).relative_to(root).as_posix()))
        dirnames.sort()
        for filename in sorted(filenames):
            relative = (Path(directory) / filename).relative_to(root).as_posix()
            found[relative] = read_regular_file(root, relative, "%s package file" % platform)
    return found


def load_package(platform: str, block: dict, smoke_out: Path, source: CandidateSource, pack_module, purpose: str) -> Package:
    """Verify one smoke package against its inventory and collect its bytes."""
    if block["status"] != "EXPORTED":
        raise Refusal("%s export status is %s" % (platform, block["status"]))
    for key in ("notice_selection", "package_inventory"):
        if last_field(block, key) != "PASS":
            raise Refusal("%s %s is %s in the smoke report" % (platform, key, last_field(block, key) or "missing"))
    inv_name = "package-inventory-%s.json" % platform
    inventory_bytes = read_regular_file(smoke_out, inv_name, "inventory")
    try:
        inventory = json.loads(inventory_bytes.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise Refusal("cannot read %s: %s" % (inv_name, exc))
    if not isinstance(inventory, dict) or inventory.get("verdict") != "PASS" or inventory.get("platform") != platform \
            or inventory.get("problems"):
        raise Refusal("%s inventory verdict is not a clean PASS" % platform)
    package = Package(platform, block, smoke_out, inventory, inventory_bytes)
    listed = inventory.get("components") or []
    components = {c["name"]: c for c in listed}
    if len(components) != len(listed):
        raise Refusal("%s inventory lists a component twice" % platform)
    summary = inventory_summary(block)
    if summary.get("components") != str(len(components)):
        raise Refusal("%s inventory lists %d components but the smoke report recorded %s" % (
            platform, len(components), summary.get("components") or "no count"))

    on_disk = _walk_package(platform, package.root)
    selection_bytes = source.read("tools/export_notices/selection-%s.json" % PLATFORM.NOTICE_KEY[platform])
    for relative, data in on_disk.items():
        if relative == SELECTION_FILE:
            if data != selection_bytes:
                raise Refusal("%s %s differs from the candidate's notice selection" % (platform, SELECTION_FILE))
        elif relative not in components:
            raise Refusal("%s package file %s was not verified by the inventory" % (platform, relative))
        elif sha256_bytes(data) != components[relative]["sha256"]:
            raise Refusal("%s package file %s changed after the inventory check" % (platform, relative))
    if SELECTION_FILE not in on_disk:
        raise Refusal("%s package has no %s" % (platform, SELECTION_FILE))
    if package.main_name not in on_disk:
        raise Refusal("%s package has no exported artifact %s" % (platform, package.main_name))
    bundle_prefix = (package.app_name + "/") if package.app_name else None
    absent = sorted(name for name in components if name not in on_disk
                    and not (bundle_prefix and name.startswith(bundle_prefix)))
    if absent:
        raise Refusal("%s package is missing inventory components: %s" % (platform, ", ".join(absent)))

    for relative, data in sorted(on_disk.items()):
        if platform == "macOS" and relative == package.main_name:
            continue
        mode = 0o755 if relative == package.main_name and platform != "Windows" else 0o644
        package.files.append((relative, mode, data))
    if platform == "macOS":
        _load_macos_bundle(package, components, on_disk[package.main_name])
    else:
        pck_name = Path(package.main_name).stem + ".pck"
        if pck_name not in on_disk:
            raise Refusal("%s package has no sidecar %s" % (platform, pck_name))
        package.pck_bytes = on_disk[pck_name]
    _bind_pck(package, pack_module, summary, source, purpose)
    return package


def _bind_pck(package: Package, pack_module, summary: dict, source: CandidateSource, purpose: str) -> None:
    """Tie the inventory's .pck record to the packaged .pck, then recompute
    the release-candidate check from it and the committed asset registry."""
    platform = package.platform
    pck, _base = inspect_pck(pack_module, package.pck_bytes)
    package.pck_paths = sorted(entry["path"] for entry in pck["entries"])
    record = package.inventory.get("pck") or {}
    if record.get("sha256") != sha256_bytes(package.pck_bytes):
        raise Refusal("%s inventory .pck digest does not match the packaged .pck" % platform)
    if sorted(record.get("paths") or []) != package.pck_paths:
        raise Refusal("%s inventory pck paths differ from the packaged .pck" % platform)
    if record.get("entries") != len(package.pck_paths) or summary.get("pack_entries") != str(len(package.pck_paths)):
        raise Refusal("%s .pck has %d entries; the inventory says %s and the smoke report %s" % (
            platform, len(package.pck_paths), record.get("entries"), summary.get("pack_entries")))
    source.read(REGISTRY_PATH)
    recomputed = pack_module.check_release_candidates(str(source.snapshot / REGISTRY_PATH), package.pck_paths, purpose)
    recorded = ((package.inventory.get("policy") or {}).get("release_candidates") or {}).get("candidates")
    if recorded != recomputed["candidates"]:
        raise Refusal("%s inventory release-candidate record differs from a recomputation over the packaged "
                      ".pck and the committed %s" % (platform, REGISTRY_PATH))
    package.release_candidates = recomputed["candidates"]


def _load_macos_bundle(package: Package, components: dict, archive_bytes: bytes) -> None:
    try:
        archive = zipfile.ZipFile(io.BytesIO(archive_bytes))
    except zipfile.BadZipFile as exc:
        raise Refusal("cannot read the macOS export zip: %s" % exc)
    with archive:
        bundle_files = 0
        for info in sorted(archive.infolist(), key=lambda item: item.filename):
            if info.is_dir():
                continue
            name = safe_relative(info.filename)
            if not package.app_name or not name.startswith(package.app_name + "/"):
                raise Refusal("macOS export zip has a member outside the app bundle: %s" % name)
            data = archive.read(info)
            component = components.get(name)
            if component is None or sha256_bytes(data) != component["sha256"]:
                raise Refusal("macOS bundle file %s was not verified by the inventory" % name)
            package.files.append((name, zip_mode(info), data))
            bundle_files += 1
            if name.endswith("/Contents/Info.plist"):
                package.info_plist = plistlib.loads(data)
            elif name.endswith("/Contents/Resources/icon.icns"):
                package.icon_sha256 = sha256_bytes(data)
            elif name.endswith(".pck") and "/Contents/Resources/" in name:
                package.pck_bytes = data
        expected = sum(1 for key in components if key.startswith(str(package.app_name) + "/"))
        if bundle_files != expected:
            raise Refusal("macOS bundle has %d files but the inventory verified %d" % (bundle_files, expected))
    if not package.pck_bytes:
        raise Refusal("macOS bundle has no .pck")


# ---------------------------------------------------------------------------
# Blockers
# ---------------------------------------------------------------------------

def registered_asset_paths(registry: dict) -> set[str]:
    paths = set()
    for entry in registry.get("assets", []):
        identity = entry.get("identity") or {}
        paths.update(identity.get("source_paths") or [])
        paths.update(identity.get("output_paths") or [])
        paths.update((entry.get("hashes") or {}).keys())
    return paths


def unregistered_packaged_assets(pack_paths, registered: set[str]) -> list[str]:
    """Packed assets/ resources with no asset-registry record (T15 accounting)."""
    missing = set()
    for path in pack_paths:
        if not path.startswith("assets/"):
            continue
        source = path[:-len(".import")] if path.endswith(".import") else path
        if source in NON_CREATIVE_ASSET_PATHS or source in registered:
            continue
        missing.add(source)
    return sorted(missing)


def version_metadata_problems(presets_text: str, identity: dict, packages: dict) -> list[str]:
    """Compare OS-visible package versions with the project version."""
    problems = []
    sections = preset_sections(presets_text)
    numeric = identity["numeric_version"]
    checks = {
        "macOS": (MACOS_PRESET, ("application/short_version", "application/version"), {numeric, identity["version"]}),
        "Windows": (WINDOWS_PRESET, ("application/file_version", "application/product_version"), {numeric + ".0"}),
    }
    for platform, (preset, keys, allowed) in checks.items():
        if platform not in packages:
            continue
        section = sections.get(preset)
        if section is None:
            problems.append("%s preset %r is missing from export_presets.cfg" % (platform, preset))
            continue
        for key in keys:
            value = read_ini_value(presets_text, section, key)
            if value not in allowed:
                problems.append("%s %s=%r (expected one of %s)" % (platform, key, value, sorted(allowed)))
    plist = packages["macOS"].info_plist if "macOS" in packages else {}
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        if "macOS" in packages and plist.get(key) not in {numeric, identity["version"]}:
            problems.append("macOS Info.plist %s=%r" % (key, plist.get(key)))
    return problems


def bundle_identifier_problems(presets_text: str, packages: dict) -> list[str]:
    """The macOS bundle identifier must be real, not a placeholder, and the
    same in the preset and the packaged Info.plist."""
    if "macOS" not in packages:
        return []
    section = preset_sections(presets_text).get(MACOS_PRESET)
    preset_value = read_ini_value(presets_text, section, "application/bundle_identifier") if section else None
    plist_value = packages["macOS"].info_plist.get("CFBundleIdentifier")
    problems = []
    for label, value in (("preset application/bundle_identifier", preset_value),
                         ("Info.plist CFBundleIdentifier", plist_value)):
        if not isinstance(value, str) or not BUNDLE_ID.match(value):
            problems.append("%s=%r is not a reverse-DNS identifier" % (label, value))
        elif RESERVED_BUNDLE_LABELS & {part.lower() for part in value.split(".")}:
            problems.append("%s=%r is a placeholder or reserved name, not an owned domain" % (label, value))
    if preset_value != plist_value:
        problems.append("Info.plist CFBundleIdentifier %r differs from the preset's %r" % (plist_value, preset_value))
    return problems


def compute_blockers(ctx: dict) -> list[dict]:
    """Every reason the archives cannot be marked distributable."""
    blockers = []

    def add(blocker_id: str, detail: str) -> None:
        blockers.append({"id": blocker_id, "detail": detail})

    header = ctx["report"]["header"]
    if header.get("purpose") != "release":
        add("smoke_purpose", "exported with --purpose %s; smoke packages are NOT_FOR_DISTRIBUTION by construction"
            % header.get("purpose"))
    missing_platforms = [p for p in PLATFORM.ALL if p not in ctx["packages"]]
    if missing_platforms:
        add("platforms_incomplete", "no package for: %s" % ", ".join(missing_platforms))
    # Per-platform findings are grouped so identical packages give one entry.
    grouped: dict[tuple[str, str], list[str]] = {}
    for platform, package in sorted(ctx["packages"].items()):
        packaged = [c for c in package.release_candidates if c.get("packaged_paths")]
        if packaged:
            detail = "%d release_inclusion=false asset candidates packaged at %d paths: %s" % (
                len(packaged), sum(len(c["packaged_paths"]) for c in packaged),
                ", ".join(c["asset_id"] for c in packaged))
            grouped.setdefault(("release_excluded_candidates", detail), []).append(platform)
        unregistered = unregistered_packaged_assets(package.pck_paths, ctx["registered"])
        if unregistered:
            detail = "%d packaged assets/ paths have no asset-registry record: %s" % (len(unregistered), ", ".join(unregistered))
            grouped.setdefault(("unregistered_assets", detail), []).append(platform)
    for (blocker_id, detail), platforms in grouped.items():
        add(blocker_id, "%s: %s" % ("/".join(platforms), detail))
    for gate in ctx["gates"]:
        if gate["status"] != "closed":
            add("gate:" + gate["id"], "%s %s (%s)" % (gate["milestone"], gate["description"], gate["owner"] or "owner"))
    if ctx["version_problems"]:
        add("package_version_metadata", "; ".join(ctx["version_problems"]))
    if ctx["bundle_problems"]:
        add("bundle_identifier", "; ".join(ctx["bundle_problems"]))
    if ctx["config_name"] != WORKING_TITLE:
        add("product_title", "project config/name is %r, not the product title %r" % (ctx["config_name"], WORKING_TITLE))
    if ctx["release_notes"] is None:
        add("release_notes", "%sRELEASE_NOTES.txt has no '## %s' section for this version"
            % (PLAYER_DOCS_DIR, ctx["identity"]["version"]))
    if not ctx["identity"]["prerelease"] and any(gate["status"] != "closed" for gate in ctx["gates"]):
        add("prerelease_version", "version %s has no SemVer pre-release identifier while release gates are open; "
            "a development pre-release must carry one (for example %s-dev.1)"
            % (ctx["identity"]["version"], ctx["identity"]["numeric_version"]))
    if not ctx["project_icon"]:
        add("project_icon", "project.godot has no application/config/icon")
    macos = ctx["packages"].get("macOS")
    if macos is not None:
        if macos.icon_sha256 is None or macos.icon_sha256 == ctx["template_icon_sha256"]:
            add("engine_default_icon", "macOS icon.icns is the export template's default engine icon")
        if last_field(macos.block, "macos_launch") != "PASS":
            add("macos_launch", "smoke macOS launch result is %s" % (last_field(macos.block, "macos_launch") or "missing"))
    if ctx["templates"]["verdict"] != "MATCH":
        add("templates_unverified", "installed export templates were not hashed against the pin (%s)" % ctx["templates"]["verdict"])
    if not ctx["assembler"]["matches_candidate"]:
        add("assembler_not_from_candidate", "the running assemble.py differs from the candidate's %s" % TOOL_RELATIVE)
    binding = ctx["binding"]
    if not binding["repository_verified"]:
        add("source_repository_unchecked", "head_tree and the %d bound snapshot files (%s and its cited evidence "
            "included) match the retained archive but were not checked against the source commit; pass --repo"
            % (binding["bound_files"], GATES_PATH))
    return blockers


def observe_templates(templates_dir: Path | None, pins: dict, platforms) -> dict:
    """Hash installed templates against tools/toolchain/pin/checksums.txt."""
    result = {"directory_observed": templates_dir is not None, "files": [], "verdict": "NOT_OBSERVED"}
    if templates_dir is None:
        return result
    mismatches = []
    for platform in sorted(platforms):
        name, pin_key = PLATFORM.TEMPLATE_PIN[platform]
        pinned = pins.get(pin_key, "")
        path = templates_dir / name
        observed = sha256_file(path) if path.is_file() else None
        result["files"].append({"name": name, "pinned_sha256": pinned or None, "observed_sha256": observed})
        if not HEX64.match(pinned or "") or observed != pinned:
            mismatches.append(name)
    if mismatches:
        raise Refusal("export templates differ from the pinned digests: %s" % ", ".join(mismatches))
    result["verdict"] = "MATCH"
    return result


# ---------------------------------------------------------------------------
# Documents placed in every archive
# ---------------------------------------------------------------------------

def platform_claims(platform: str, package: Package, gates: dict, header: dict) -> dict:
    gate = gates[PLATFORM_GATE[platform]]
    claims = {"target_os_verified": gate["status"] == "closed", "target_os_evidence": gate["evidence"]}
    if platform == "macOS":
        block = package.block
        claims.update({
            "signature": "ad-hoc" if last_field(block, "macos_signature") == "ad-hoc" else "unknown",
            "notarized": False,
            "build_host_launch": last_field(block, "macos_launch") or "NOT_RUN",
            "build_host_launch_probe": header.get("launch_probe", ""),
            "build_host_executable_executed": last_field(block, "macos_executable_executed") == "true",
            "intel_x86_64_slice": "untested",
        })
    else:
        # The smoke run cross-exports Windows/Linux and never launches them. Only
        # a closed M9.2 gate with committed evidence can add a target-OS claim.
        claims.update({"signature": "unsigned", "build_host_launch": "NOT_RUN (cross-export)"})
    return claims


def launch_steps(platform: str, package: Package) -> list[str]:
    """Numbered first-launch steps for one platform's archive (plain text)."""
    if platform == "macOS":
        app = package.app_name or "the .app bundle"
        return [
            "1. Unzip the archive (double-click it in Finder). Keep %s inside the extracted folder." % app,
            "2. The app is ad-hoc signed and NOT notarized, so macOS Gatekeeper blocks a plain double-click "
            "the first time. Control-click (or right-click) %s, choose Open, then choose Open again in the "
            "warning dialog." % app,
            "3. On macOS 15 or later, if the dialog has no Open button: try to open the app once, then open "
            "System Settings > Privacy & Security, scroll to Security and choose Open Anyway for this app, "
            "and confirm.",
            "4. These steps have not yet been tested with a downloaded, quarantined copy (PLAN M9.3 is open). "
            "Requires an Apple Silicon Mac with macOS 14 or later; Intel Macs are not supported.",
        ]
    sidecar = Path(package.main_name).stem + ".pck"
    if platform == "Windows":
        return [
            "1. Extract the whole archive (right-click it, Extract All). Keep %s next to %s." % (
                sidecar, package.main_name),
            "2. Run %s. The executable is not code-signed: if Windows SmartScreen warns, choose More info, "
            "then Run anyway, only if you trust where the archive came from." % package.main_name,
            "3. These steps have not been verified on Windows 11 (PLAN M9.2 is open).",
        ]
    return [
        "1. Extract the whole archive. Keep %s next to %s." % (sidecar, package.main_name),
        "2. In a terminal in the extracted folder, run ./%s. If the executable bit was lost, run "
        "chmod +x %s first." % (package.main_name, package.main_name),
        "3. These steps have not been verified on Ubuntu 24.04 (PLAN M9.2 is open).",
    ]


def status_paragraph(status: str) -> list[str]:
    if status == NOT_FOR_DISTRIBUTION:
        return ["STATUS: NOT FOR DISTRIBUTION. This is a development candidate archive, not a",
                "release. Do not publish or redistribute it."]
    if status == DEVELOPMENT_PRERELEASE:
        return wrap("STATUS: DEVELOPMENT PRE-RELEASE. This is a development pre-release of %s, published "
                    "for testing. It is not the finished game and it is not release-ready: the release gates "
                    "listed below are open and the platforms listed below have not been verified."
                    % WORKING_TITLE)
    return ["STATUS: distribution candidate. Every recorded gate is closed with evidence;",
            "publication remains an owner action."]


def render_readme(ctx: dict, platform: str, package: Package, status: str, top: str) -> str:
    identity, claims = ctx["identity"], ctx["claims"][platform]
    lines = ["%s %s" % (WORKING_TITLE, identity["build_id"]),
             "Platform: %s" % PLATFORM.DISPLAY[platform], ""]
    lines += status_paragraph(status)
    lines += ["", "Start the game", "--------------"]
    for step in launch_steps(platform, package):
        lines += wrap(step)
    lines += ["", "Controls, known issues and release notes", "----------------------------------------"]
    lines += wrap("- CONTROLS.txt: keyboard and controller controls, and how to join local players.")
    lines += wrap("- KNOWN_ISSUES.txt: known problems and what has not been tested.")
    lines += wrap("- RELEASE_NOTES.txt: what this build contains.")
    lines += [""] + wrap(ctx["disclosure"]) + wrap(
        "The AGENTS.md brief is in the source repository at commit %s. Keep this disclosure and "
        "NOTICE.txt with every copy of this package; do not alter or conceal the labels."
        % identity["source_commit"])
    lines += ["", "Status and verification", "-----------------------"]
    if platform == "macOS":
        launch = claims["build_host_launch"]
        if claims["signature"] == "ad-hoc":
            lines += wrap("- Ad-hoc signed (signature observed by the smoke launch test) and NOT "
                          "notarized. macOS Gatekeeper will warn before the first launch.")
        else:
            lines += wrap("- Code signature not confirmed by the smoke run, and NOT notarized. "
                          "macOS Gatekeeper will warn before the first launch.")
        lines += wrap("- Build-host launch: %s (%s probe on the Apple Silicon build machine, arm64 slice). "
                      "The Intel (x86_64) slice is untested and Intel Macs are not supported by this "
                      "archive." % (launch, claims["build_host_launch_probe"] or "unknown"))
    elif claims["target_os_verified"]:
        lines += wrap("- Cross-exported on the macOS build host. The build tooling did not launch it; "
                      "%s target-OS verification is recorded in %s." % (platform, claims["target_os_evidence"]))
    else:
        lines += wrap("- Cross-exported on the macOS build host. The packaging tools did not launch it on %s, "
                      "and nothing about this package has been verified on its target operating system."
                      % platform)
    if platform == "Windows":
        lines += wrap("- The executable is not code-signed. Windows SmartScreen or antivirus tools may warn.")
    elif platform == "Linux":
        lines += wrap("- The executable is not signed.")
    if platform == "macOS" and claims["target_os_verified"]:
        lines += wrap("- Target-OS verification is recorded in %s." % claims["target_os_evidence"])
    elif not claims["target_os_verified"]:
        lines += wrap("- Target-OS verification (PLAN M9.2) is open for this platform.")
    if status == NOT_FOR_DISTRIBUTION:
        lines += ["", "Why this archive is not for distribution", "----------------------------------------"]
        for blocker in ctx["blockers"]:
            lines += wrap("- [%s] %s" % (blocker["id"], blocker["detail"]))
    elif status == DEVELOPMENT_PRERELEASE:
        lines += ["", "Open release gates", "------------------"]
        for gate in ctx["open_gates"]:
            lines += wrap("- [%s] %s: %s" % (gate["id"], gate["milestone"], gate["description"]))
        lines += ["", "Platforms not verified", "----------------------"]
        for name in ctx["unverified_platforms"]:
            lines += wrap("- %s" % PLATFORM.DISPLAY[name])
    lines += ["", "Known issues", "------------"]
    lines += wrap("- This is a pre-release development build (%s). See KNOWN_ISSUES.txt; open milestone "
                  "gates and known defects are tracked in docs/STATUS.md at source commit %s." % (
                      identity["version"], identity["source_commit"]))
    if ctx["version_problems"]:
        lines += wrap("- OS-visible package metadata (macOS Info.plist, Windows file version) does not "
                      "carry the project version yet; see package_version_metadata above.")
    if any(b["id"].startswith("release_excluded_candidates") for b in ctx["blockers"]):
        lines += wrap("- The game data includes asset candidates whose release review is not complete "
                      "(listed above). They are not approved for release.")
    owner_assets = ctx["owner_approved_assets"].get(platform) or []
    if owner_assets:
        lines += wrap("- %d registered assets in this package are included on the owner's approval of "
                      "2026-12-07 (\"Anything an LLM made is fine to use.\"), not after a listening, visual "
                      "or play review; those reviews have not been done." % len(owner_assets))
    lines += ["", "Licenses and notices", "--------------------"]
    lines += wrap("- %s" % ctx["release_statement"])
    lines += wrap("- NOTICE.txt: release statement, CC0 dedication and AI disclosure.")
    lines += wrap("- LICENSE: the Unlicense for original source.")
    lines += wrap("- licenses/: CC0 1.0 legal code, the Godot Engine MIT license and %d third-party "
                  "notices for this platform, listed in %s." % (
                      sum(1 for name, _mode, _src in package.files if name.startswith("licenses/notices/")),
                      SELECTION_FILE))
    lines += wrap("- The in-game Licenses screen shows every notice offline, with the build "
                  "identifier in its footer.")
    lines += ["", "Build", "-----",
              "Version:        %s" % identity["version"],
              "Build ID:       %s" % identity["build_id"],
              "Source commit:  %s" % identity["source_commit"],
              "Commit date:    %s" % ctx["stamp"]["source_commit_date"],
              "Engine:         Godot %s" % ctx["report"]["header"].get("engine_version", ""),
              "Archive folder: %s" % top,
              "Details:        BUILD_INFO.json"]
    return "\n".join(lines) + "\n"


def render_prerelease_stamp(ctx: dict) -> str:
    lines = ["DEVELOPMENT PRE-RELEASE", ""]
    lines += wrap("%s %s is a development pre-release, published for testing on the owner's authorization "
                  "(docs/evidence/owner-decisions-20261207.md). It is not the finished game and it is not "
                  "release-ready." % (WORKING_TITLE, ctx["identity"]["build_id"]))
    lines += ["", "Open release gates:"]
    for gate in ctx["open_gates"]:
        lines += wrap("- %s %s" % (gate["milestone"], gate["id"]))
    lines += ["", "Platforms not verified:"]
    for name in ctx["unverified_platforms"]:
        lines += wrap("- %s" % PLATFORM.DISPLAY[name])
    lines += ["", "See README.txt."]
    return "\n".join(lines) + "\n"


def render_release_notes(ctx: dict, status: str, archives: list[dict]) -> str:
    """Markdown body for the GitHub release (also written to the output dir)."""
    identity = ctx["identity"]
    label = {NOT_FOR_DISTRIBUTION: "NOT FOR DISTRIBUTION", DEVELOPMENT_PRERELEASE: "development pre-release",
             DISTRIBUTION_CANDIDATE: "distribution candidate"}[status]
    out = ["# %s %s (%s)" % (WORKING_TITLE, identity["version"], label), ""]
    if status == DEVELOPMENT_PRERELEASE:
        out += ["**Development pre-release.** This build of %s is published for testing. It is not the finished "
                "game and it is not release-ready: the release gates below are open and the platforms below have "
                "not been verified." % WORKING_TITLE, ""]
    elif status == NOT_FOR_DISTRIBUTION:
        out += ["**NOT FOR DISTRIBUTION.** These archives must not be published or redistributed. Blockers:", ""]
        out += ["- `%s`: %s" % (blocker["id"], blocker["detail"]) for blocker in ctx["blockers"]] + [""]
    else:
        out += ["Distribution candidate: every recorded gate is closed with evidence.", ""]
    out += ["Build `%s`, source commit `%s` (%s), Godot %s." % (
        identity["build_id"], identity["source_commit"], ctx["stamp"]["source_commit_date"],
        ctx["report"]["header"].get("engine_version", "")), ""]
    out += ["## Downloads", "", "| Platform | Archive | SHA-256 |", "| --- | --- | --- |"]
    for archive in archives:
        out.append("| %s | `%s` | `%s` |" % (PLATFORM.DISPLAY[archive["platform"]], archive["name"], archive["sha256"]))
    out += ["", "Check a download with `shasum -a 256 -c SHA256SUMS --ignore-missing` (macOS, Linux) or "
            "`certutil -hashfile <archive> SHA256` (Windows) against `SHA256SUMS`.", ""]
    if ctx["open_gates"]:
        out += ["## Open release gates", ""]
        out += ["- %s `%s`: %s" % (gate["milestone"], gate["id"], gate["description"]) for gate in ctx["open_gates"]]
        out.append("")
    out += ["## What has and has not been verified", ""]
    for archive in archives:
        platform, claims = archive["platform"], ctx["claims"][archive["platform"]]
        if platform == "macOS":
            text = ("%s: ad-hoc signed and not notarized; launched headless (%s) on the Apple Silicon build "
                    "machine only. The Intel slice is untested, and no downloaded, quarantined copy has been "
                    "tested." % (PLATFORM.DISPLAY[platform], claims["build_host_launch"]))
        else:
            text = "%s: cross-exported on the macOS build host and not signed." % PLATFORM.DISPLAY[platform]
        text += (" Target-OS verification is recorded in %s." % claims["target_os_evidence"]
                 if claims["target_os_verified"] else " Not verified on its target operating system (PLAN M9.2).")
        out.append("- " + text)
    out.append("")
    out += ["## Start the game", ""]
    for archive in archives:
        out += ["### %s" % PLATFORM.DISPLAY[archive["platform"]], ""]
        out += launch_steps(archive["platform"], ctx["packages"][archive["platform"]]) + [""]
    out += ["## What is in this build", ""] + (ctx["release_notes"] or ["(no release notes recorded)"]) + [""]
    out += ["## Known issues", ""] + ctx["known_issues"] + [""]
    owner_assets = sorted({asset for assets in ctx["owner_approved_assets"].values() for asset in assets})
    out += ["## Assets and AI disclosure", "", ctx["disclosure"], ""]
    if owner_assets:
        out += ["%d registered assets are included on the owner's approval of 2026-12-07 (\"Anything an LLM made is "
                "fine to use.\"), not after a listening, visual or play review; those reviews have not been done."
                % len(owner_assets), ""]
    out += ["## Licenses", "", ctx["release_statement"], "",
            "Each archive carries `LICENSE`, `licenses/`, `NOTICE.txt` and `NOTICE_SELECTION.json`. Godot Engine "
            "and its bundled components keep their own licenses.", ""]
    return "\n".join(out)


def render_notice(ctx: dict) -> str:
    lines = ["%s %s notices" % (WORKING_TITLE, ctx["identity"]["build_id"]), "", "Release statement", "-----------------"]
    lines += wrap(ctx["release_statement"])
    lines += ["", "AI-generated content", "--------------------"]
    lines += wrap(ctx["disclosure"])
    lines += ["", "CC0 dedication for original assets", "----------------------------------"]
    lines += wrap(ctx["cc0_dedication"])
    lines += wrap("The full CC0 1.0 legal code is in licenses/CC0-1.0-legalcode.txt.")
    lines += ["", "Original source", "---------------"]
    lines += wrap("Original Roadstorm Racer! code is released under the Unlicense in LICENSE.")
    lines += ["", "Engine and dependencies", "-----------------------"]
    lines += wrap("Godot Engine and its bundled components keep their own licenses. The engine "
                  "license is in licenses/GODOT-LICENSE-MIT.txt and the per-platform third-party "
                  "notices are under licenses/notices/, selected and hash-verified as listed in "
                  "%s. The executable is not wholly public domain." % SELECTION_FILE)
    return "\n".join(lines) + "\n"


def build_info(ctx: dict, platform: str, status: str) -> str:
    identity = ctx["identity"]
    return canonical_json({
        "schema": BUILD_INFO_SCHEMA,
        "product_working_title": WORKING_TITLE,
        "version": identity["version"],
        "build_id": identity["build_id"],
        "source_commit": identity["source_commit"],
        "source_commit_date": ctx["stamp"]["source_commit_date"],
        "engine_version": ctx["report"]["header"].get("engine_version"),
        "candidate_digest": ctx["report"]["header"].get("candidate_digest"),
        "gates_digest": ctx["binding"]["gates_digest"],
        "platform": platform,
        "distribution_status": status,
        "blockers": [b["id"] for b in ctx["blockers"]],
        "open_gates": [gate["id"] for gate in ctx["open_gates"]],
        "unverified_platforms": ctx["unverified_platforms"],
        "owner_approved_assets_packaged": len(ctx["owner_approved_assets"].get(platform) or []),
        "platform_claims": ctx["claims"][platform],
    })


# ---------------------------------------------------------------------------
# Deterministic archives
# ---------------------------------------------------------------------------

def zip_timestamp(commit_time: _dt.datetime) -> tuple:
    floor = _dt.datetime(1980, 1, 1, tzinfo=_dt.timezone.utc)
    when = max(commit_time, floor)
    return (when.year, when.month, when.day, when.hour, when.minute, when.second - when.second % 2)


def write_zip(path: Path, entries: list[tuple[str, int, bytes]], timestamp: tuple) -> None:
    """Write a byte-reproducible zip: sorted names, fixed time and modes."""
    names = [name for name, _mode, _data in entries]
    if len(set(names)) != len(names):
        raise Refusal("duplicate archive member names in %s" % path.name)
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    with os.fdopen(fd, "wb") as stream, zipfile.ZipFile(stream, "w") as archive:
        for name, mode, data in sorted(entries, key=lambda item: item[0]):
            info = zipfile.ZipInfo(name, date_time=timestamp)
            info.create_system = 3
            info.external_attr = (0o100000 | mode) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)


def archive_listing(path: Path) -> list[dict]:
    files = []
    with zipfile.ZipFile(path) as archive:
        for info in archive.infolist():
            data = archive.read(info)
            files.append({"path": info.filename, "bytes": len(data), "sha256": sha256_bytes(data),
                          "mode": "%o" % ((info.external_attr >> 16) & 0o777)})
    return files


def verify_extracted(archive: Path, snapshot: Path, platform: str, top: str, work: Path) -> dict:
    """Extract an archive and re-run notice selection and (macOS) codesign."""
    target = work / platform
    target.mkdir(parents=True)
    with zipfile.ZipFile(archive) as bundle:
        for info in bundle.infolist():
            name = safe_relative(info.filename)
            if not name.startswith(top + "/"):
                raise Refusal("%s member outside %s/: %s" % (archive.name, top, name))
            destination = target / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(bundle.read(info))
            os.chmod(destination, (info.external_attr >> 16) & 0o777)
    key = PLATFORM.NOTICE_KEY[platform]
    selector = snapshot / NOTICE_SELECTOR_PATH
    notice = subprocess.run(
        [sys.executable, "-I", str(selector), "--root", str(snapshot), "verify", "--platform", key,
         "--package-root", str(target / top), "--manifest", str(snapshot / "tools/export_notices" / ("selection-%s.json" % key))],
        capture_output=True, text=True, check=False)
    result = {"notice_verify": "PASS" if notice.returncode == 0 else "FAIL", "codesign_verify": "NOT_APPLICABLE"}
    if notice.returncode != 0:
        try:
            verdict = json.loads(notice.stdout)
            detail = "; ".join("%s=%s" % (key, verdict[key]) for key in ("missing", "extra", "corrupt", "wrong_platform", "provenance") if verdict.get(key))
        except (json.JSONDecodeError, AttributeError):
            detail = (notice.stdout + notice.stderr).strip()
        raise Refusal("%s notice verification failed on the assembled archive: %s" % (platform, detail))
    if platform == "macOS":
        # A macOS archive is only reported after its signature verifies; a
        # skipped check is a failure, never NOT_RUN.
        codesign = shutil.which("codesign")
        if codesign is None:
            raise Refusal("codesign is not available on this host, so the assembled macOS app's signature cannot "
                          "be verified")
        apps = sorted(p for p in (target / top).iterdir() if p.suffix == ".app")
        if len(apps) != 1:
            raise Refusal("%s must hold exactly one top-level .app bundle (found %d)" % (archive.name, len(apps)))
        check = subprocess.run([codesign, "--verify", "--deep", "--strict", str(apps[0])],
                               capture_output=True, text=True, check=False)
        describe = subprocess.run([codesign, "-dv", str(apps[0])], capture_output=True, text=True, check=False)
        if check.returncode != 0:
            raise Refusal("codesign --verify failed on the assembled macOS app: %s" % check.stderr.strip())
        result["codesign_verify"] = "PASS"
        result["codesign_signature"] = "adhoc" if "Signature=adhoc" in describe.stderr else "other"
    return result


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

def git(repo: Path, *args: str) -> str:
    completed = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=False)
    if completed.returncode != 0:
        raise Refusal("git %s failed: %s" % (" ".join(args), completed.stderr.strip()))
    return completed.stdout


def cmd_identity(args) -> int:
    """Print the build identity of a committed revision; refuse a dirty HEAD."""
    repo = args.repo.resolve()
    revision = args.commit or "HEAD"
    commit = git(repo, "rev-parse", "--verify", "--quiet", revision + "^{commit}").strip()
    if args.commit is None:
        dirty = git(repo, "status", "--porcelain", "--untracked-files=no").strip()
        if dirty:
            raise Refusal("working tree has uncommitted tracked changes; the build identity describes committed "
                          "content only (commit first, or pass --commit <rev>):\n" + dirty)
    project = git(repo, "show", "%s:project.godot" % commit)
    identity = derive_identity(read_ini_value(project, "application", "config/version"), commit)
    gates_bytes = git_blobs(repo, commit, [GATES_PATH])[GATES_PATH]
    evidence = gate_evidence(parse_gates(gates_bytes))
    blobs = git_blobs(repo, commit, evidence)
    records = [{"path": GATES_PATH, "sha256": sha256_bytes(gates_bytes)}]
    records += [{"path": path, "sha256": sha256_bytes(blobs[path])} for path in evidence]
    for key in ("version", "build_id", "source_commit"):
        print("%s=%s" % (key, identity[key]))
    print("gates_digest=%s" % gates_digest(records))
    return 0


def cmd_assemble(args) -> int:
    smoke_out = args.smoke_out.resolve()
    snapshot = smoke_out / "candidate-snapshot"
    if not FULL_SHA.match(args.source_commit or ""):
        raise UsageError("--source-commit must be a full 40-character lowercase SHA")
    repeated = sorted({p for p in args.platform or [] if args.platform.count(p) > 1})
    if repeated:
        raise UsageError("--platform %s is repeated; give each platform once" % ", ".join(repeated))
    out = args.out
    if out.exists() or out.is_symlink():
        raise UsageError("--out already exists; refusing to overwrite: %s" % out)

    # ---- preflight: read-only checks before anything is written ----------
    report_bytes = read_regular_file(smoke_out, REPORT_NAME, "smoke report")
    try:
        report = parse_smoke_report(report_bytes.decode("utf-8"))
    except UnicodeDecodeError as exc:
        raise Refusal("%s is not UTF-8: %s" % (REPORT_NAME, exc))
    header = report["header"]
    if header.get("head_commit") != args.source_commit:
        raise Refusal("smoke run built %s, not the requested source commit %s" % (header.get("head_commit"), args.source_commit))
    if header.get("diagnostic_enable_etc2_astc") != "0":
        raise Refusal("smoke run used the diagnostic project-setting patch")
    if os.path.islink(snapshot) or not snapshot.is_dir():
        raise Refusal("smoke output has no candidate-snapshot directory (or it is a symlink)")
    source = CandidateSource(smoke_out, snapshot, header)
    try:
        return _assemble(args, smoke_out, source, report, report_bytes)
    finally:
        source.close()


def _assemble(args, smoke_out: Path, source: CandidateSource, report: dict, report_bytes: bytes) -> int:
    header, snapshot, out = report["header"], source.snapshot, args.out
    project_bytes = source.read("project.godot")
    if sha256_bytes(project_bytes) != header["project_godot_sha256"]:
        raise Refusal("candidate project.godot does not match the smoke report's project_godot_sha256")
    # export_presets.cfg is the committed copy the smoke run overlays; it is
    # bound by presets_sha256 (and, with --repo, by the commit's blob).
    presets_bytes = read_regular_file(snapshot, PRESETS_PATH, "candidate file")
    if sha256_bytes(presets_bytes) != header["presets_sha256"]:
        raise Refusal("candidate %s does not match the smoke report's presets_sha256" % PRESETS_PATH)
    pins = parse_pin(source.text(ENGINE_PIN_PATH))
    if not header.get("engine_version") or header.get("engine_version") != pins.get("version_string") \
            or header.get("pinned_version") != pins.get("version_string"):
        raise Refusal("smoke engine %r does not match the candidate pin %r" % (header.get("engine_version"), pins.get("version_string")))

    stamp_bytes = source.read(STAMP_PATH)
    stamp = parse_build_stamp(stamp_bytes)
    if stamp["source_commit"] != args.source_commit:
        raise Refusal("build stamp names %s, not %s" % (stamp["source_commit"], args.source_commit))
    try:
        project_text = project_bytes.decode("utf-8")
        presets_text = presets_bytes.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise Refusal("candidate project settings are not UTF-8: %s" % exc)
    identity = derive_identity(read_ini_value(project_text, "application", "config/version"), args.source_commit)
    for relative in BOUND_FILES:
        source.read(relative)
    source.read_prefixes(BOUND_PREFIXES)
    gates, gate_records = load_gates(source)

    requested = [p for p in (args.platform or PLATFORM.ALL) if p in report["platforms"]]
    if args.platform and len(requested) != len(args.platform):
        raise Refusal("smoke report has no block for: %s" % ", ".join(sorted(set(args.platform) - set(requested))))
    if not requested:
        raise Refusal("smoke report has no platform packages")
    pack_module = load_pack_inventory(source)
    packages = {}
    for platform in requested:
        package = load_package(platform, report["platforms"][platform], smoke_out, source, pack_module,
                               header.get("purpose", ""))
        if packed_file(pack_module, package.pck_bytes, STAMP_PATH) != stamp_bytes:
            raise Refusal("%s package's packed %s differs from the candidate stamp" % (platform, STAMP_PATH))
        packages[platform] = package

    template_icon = None
    for member in _walk_members(source.json(NOTICE_SUMMARY_PATH)):
        if member.get("path") == TEMPLATE_DEFAULT_ICON_MEMBER:
            template_icon = member.get("sha256")
    if not template_icon:
        raise Refusal("%s does not record the template's default icon" % NOTICE_SUMMARY_PATH)
    templates_dir = args.templates_dir
    if templates_dir is None:
        linux_template = ((packages.get("Linux") and packages["Linux"].inventory.get("template")) or {}).get("template")
        templates_dir = Path(linux_template).parent if linux_template else None
    template_pins = parse_pin(source.text(TEMPLATE_PIN_PATH))
    candidate_tool = source.files.get(TOOL_RELATIVE)
    if candidate_tool is None and source.has(TOOL_RELATIVE):
        source.read(TOOL_RELATIVE)
        candidate_tool = source.files[TOOL_RELATIVE]
    registry = source.json(REGISTRY_PATH)
    registry_problems = release_inclusion_problems(registry, source.has)
    if registry_problems:
        raise Refusal("%s marks entries for release that no approved review or owner approval allows:\n  %s" % (
            REGISTRY_PATH, "\n  ".join(registry_problems)))
    # Bind every owner approval record, so --repo checks it against the commit.
    for entry in registry.get("assets", []):
        basis = (entry.get("review") or {}).get("release_basis")
        if isinstance(basis, dict) and isinstance(basis.get("record"), str) and source.has(basis["record"]):
            source.read(basis["record"], "owner approval record")
    if args.repo is not None:
        source.verify_repository(args.repo.resolve())
    ctx = {
        "report": report, "identity": identity, "stamp": stamp, "packages": packages, "gates": gates,
        "registered": registered_asset_paths(source.json(REGISTRY_PATH)),
        "version_problems": version_metadata_problems(presets_text, identity, packages),
        "bundle_problems": bundle_identifier_problems(presets_text, packages),
        "config_name": read_ini_value(project_text, "application", "config/name") or "",
        "project_icon": read_ini_value(project_text, "application", "config/icon") or "",
        "template_icon_sha256": template_icon,
        "template_pins": template_pins,
        "templates": observe_templates(templates_dir, template_pins, packages),
        "assembler": {"tool": TOOL_RELATIVE, "running_sha256": sha256_file(Path(__file__).resolve()),
                      "candidate_sha256": candidate_tool},
        "binding": {"archive_sha256_verified": True, "candidate_digest_verified": True,
                    "repository_verified": args.repo is not None, "head_tree_verified": args.repo is not None,
                    "bound_files": len(source.files), "gates_digest": gates_digest(gate_records),
                    "gate_records": gate_records},
        "disclosure": extract_disclosure(source.text("README.md")),
        "release_statement": extract_quote(source.text("licenses/README.md"), "Release description"),
        "cc0_dedication": extract_quote(source.text("licenses/README.md"), "CC0 asset notice"),
    }
    ctx["assembler"]["matches_candidate"] = ctx["assembler"]["running_sha256"] == ctx["assembler"]["candidate_sha256"]
    gate_map = {gate["id"]: gate for gate in ctx["gates"]}
    ctx["claims"] = {p: platform_claims(p, packages[p], gate_map, header) for p in packages}
    ctx["player_docs"] = {name: source.read(PLAYER_DOCS_DIR + name, "player document") for name in PLAYER_DOCS}
    try:
        notes_text = ctx["player_docs"]["RELEASE_NOTES.txt"].decode("utf-8")
        known_text = ctx["player_docs"]["KNOWN_ISSUES.txt"].decode("utf-8")
    except UnicodeDecodeError as exc:
        raise Refusal("a player document is not UTF-8: %s" % exc)
    ctx["release_notes"] = release_notes_section(notes_text, identity["version"])
    ctx["known_issues"] = [line.rstrip() for line in known_text.splitlines()]
    ctx["open_gates"] = open_gate_records(gates)
    ctx["unverified_platforms"] = unverified_platforms(gates, packages)
    ctx["owner_approved_assets"] = {p: owner_approved_assets(registry, set(packages[p].pck_paths)) for p in packages}
    ctx["blockers"] = compute_blockers(ctx)
    status = distribution_status(ctx["blockers"])
    allowed = {"candidate": STATUSES, "prerelease": (DEVELOPMENT_PRERELEASE, DISTRIBUTION_CANDIDATE),
               "distributable": (DISTRIBUTION_CANDIDATE,)}[args.intent]
    if status not in allowed:
        print("REFUSED: --intent %s, but the status is %s with %d blocker(s):" % (
            args.intent, status, len(ctx["blockers"])), file=sys.stderr)
        for blocker in ctx["blockers"]:
            print("  [%s] %s" % (blocker["id"], blocker["detail"]), file=sys.stderr)
        return 1

    # ---- write ------------------------------------------------------------
    out.mkdir(parents=True, exist_ok=False)
    try:
        return _write_outputs(args, ctx, out, status, requested, header, pins, report_bytes, template_icon)
    except BaseException as exc:
        # Any failure, OSError included, marks the directory unusable; no
        # SHA256SUMS is written, so `verify` fails on it as well.
        try:
            _create_text(out / FAILURE_MARKER, "Assembly failed after writing started; nothing here is usable.\n"
                         "%s: %s\n" % (type(exc).__name__, exc))
        except OSError:
            pass  # keep the original failure
        raise


def _write_outputs(args, ctx, out, status, requested, header, pins, report_bytes, template_icon) -> int:
    identity, stamp, packages, report = ctx["identity"], ctx["stamp"], ctx["packages"], ctx["report"]
    snapshot = args.smoke_out.resolve() / "candidate-snapshot"
    timestamp = zip_timestamp(stamp["commit_time_utc"])
    archives = []
    with tempfile.TemporaryDirectory(prefix=".verify.", dir=out) as work:
        for platform in requested:
            package = packages[platform]
            top = archive_stem(identity, platform, status)
            entries = [(top + "/" + name, mode, data) for name, mode, data in package.files]
            entries.append((top + "/README.txt", 0o644, render_readme(ctx, platform, package, status, top).encode("utf-8")))
            entries.append((top + "/NOTICE.txt", 0o644, render_notice(ctx).encode("utf-8")))
            entries.append((top + "/BUILD_INFO.json", 0o644, build_info(ctx, platform, status).encode("utf-8")))
            for name in PLAYER_DOCS:
                entries.append((top + "/" + name, 0o644, ctx["player_docs"][name]))
            if status == NOT_FOR_DISTRIBUTION and not any(name == SMOKE_STAMP for name, _m, _s in package.files):
                entries.append((top + "/" + SMOKE_STAMP, 0o644, (
                    "NOT FOR DISTRIBUTION\n\nAssembled by %s while release blockers remain; see README.txt.\n"
                    % TOOL_RELATIVE).encode("utf-8")))
            elif status == DEVELOPMENT_PRERELEASE:
                entries.append((top + "/" + PRERELEASE_STAMP, 0o644, render_prerelease_stamp(ctx).encode("utf-8")))
            path = out / (top + ".zip")
            write_zip(path, entries, timestamp)
            listing = archive_listing(path)
            expected = {name: sha256_bytes(data) for name, _mode, data in entries}
            if {item["path"]: item["sha256"] for item in listing} != expected:
                raise Refusal("%s does not read back with the bytes that were written" % path.name)
            checks = verify_extracted(path, snapshot, platform, top, Path(work))
            archives.append({"name": path.name, "platform": platform, "top_directory": top,
                             "bytes": path.stat().st_size, "sha256": sha256_file(path),
                             "inventory": {"sha256": package.inventory_sha256,
                                           "components": len(package.inventory.get("components") or []),
                                           "pck_entries": len(package.pck_paths)},
                             "checks": checks, "files": listing})
            print("archive %s sha256=%s files=%d notice_verify=%s codesign_verify=%s" % (
                path.name, archives[-1]["sha256"], len(listing), checks["notice_verify"], checks["codesign_verify"]))

    manifest = {
        "schema": MANIFEST_SCHEMA,
        "product_working_title": WORKING_TITLE,
        "project_config_name": ctx["config_name"],
        "version": identity["version"],
        "build_id": identity["build_id"],
        "source": {"commit": identity["source_commit"], "tree": header.get("head_tree"),
                   "commit_date": stamp["source_commit_date"], "archive_sha256": header.get("archive_sha256"),
                   "presets_sha256": header.get("presets_sha256"), "project_godot_sha256": header.get("project_godot_sha256"),
                   "candidate_digest": header.get("candidate_digest"), "binding": ctx["binding"]},
        "engine": {"version": header.get("engine_version"), "pinned_version": pins.get("version_string"),
                   "pinned_editor_sha256": ctx["template_pins"].get("editor_sha256")},
        "templates": ctx["templates"],
        "smoke_run": {"purpose": header.get("purpose"), "report_sha256": sha256_bytes(report_bytes),
                      "launch_probe": header.get("launch_probe"), "platforms": requested,
                      "honest_status": report["honest"]},
        "intent": args.intent,
        "distribution_status": status,
        "blockers": ctx["blockers"],
        "open_gates": ctx["open_gates"],
        "unverified_platforms": ctx["unverified_platforms"],
        "owner_approved_assets": ctx["owner_approved_assets"],
        "gates": ctx["gates"],
        "platform_claims": ctx["claims"],
        "package_metadata": {"macOS_info_plist": {k: packages["macOS"].info_plist.get(k) for k in (
            "CFBundleIdentifier", "CFBundleName", "CFBundleShortVersionString", "CFBundleVersion")} if "macOS" in packages else None,
            "macOS_icon_icns_sha256": packages["macOS"].icon_sha256 if "macOS" in packages else None,
            "template_default_icon_sha256": template_icon},
        "assembler": ctx["assembler"],
        "archives": archives,
    }
    notes = render_release_notes(ctx, status, archives)
    _create_text(out / NOTES_NAME, notes)
    manifest["release_notes"] = {"name": NOTES_NAME, "sha256": sha256_bytes(notes.encode("utf-8"))}
    _create_text(out / MANIFEST_NAME, canonical_json(manifest))
    sums = [(a["sha256"], a["name"]) for a in archives] + [(sha256_file(out / MANIFEST_NAME), MANIFEST_NAME),
                                                           (sha256_file(out / NOTES_NAME), NOTES_NAME)]
    _create_text(out / SUMS_NAME, "".join("%s  %s\n" % item for item in sorted(sums, key=lambda item: item[1])))
    print("distribution_status=%s blockers=%d build_id=%s" % (status, len(ctx["blockers"]), identity["build_id"]))
    for blocker in ctx["blockers"]:
        print("  blocker [%s] %s" % (blocker["id"], blocker["detail"]))
    print("manifest=%s" % (out / MANIFEST_NAME))
    return 0


def _walk_members(value):
    """Yield every dict in a JSON value that has a `path` key."""
    if isinstance(value, dict):
        if "path" in value:
            yield value
        for child in value.values():
            yield from _walk_members(child)
    elif isinstance(value, list):
        for child in value:
            yield from _walk_members(child)


def _create_text(path: Path, text: str) -> None:
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)


def cmd_verify(args) -> int:
    """Re-check an assembled directory against its SHA256SUMS and manifest.

    Every problem, unreadable or malformed inputs included, is reported as a
    `FAIL ...` line followed by `verify <dir>: FAIL`.
    """
    directory = args.dir.resolve()
    failures: list[str] = []
    archives = _verify_directory(directory, args.snapshot, failures)
    for failure in failures:
        print("FAIL %s" % failure, file=sys.stderr)
    print("verify %s: %s (%d archives)" % (directory, "PASS" if not failures else "FAIL", archives))
    return 0 if not failures else 1


def _read_sums(directory: Path, failures: list[str]) -> dict[str, str]:
    try:
        text = read_regular_file(directory, SUMS_NAME, "checksum file").decode("utf-8")
    except (Refusal, UnicodeDecodeError) as exc:
        failures.append("cannot read %s: %s" % (SUMS_NAME, exc))
        return {}
    sums: dict[str, str] = {}
    for number, line in enumerate(text.split("\n")[:-1] if text.endswith("\n") else text.split("\n"), 1):
        match = SUMS_LINE.match(line)
        if not match or match.group(2) in (".", ".."):
            failures.append("malformed %s line %d: %r" % (SUMS_NAME, number, line))
            continue
        digest, name = match.groups()
        if name in sums:
            failures.append("duplicate %s entry: %s" % (SUMS_NAME, name))
            continue
        sums[name] = digest
    for required in (MANIFEST_NAME, NOTES_NAME):
        if required not in sums:
            failures.append("%s does not list %s" % (SUMS_NAME, required))
    return sums


def _verify_directory(directory: Path, snapshot: Path | None, failures: list[str]) -> int:
    if os.path.lexists(directory / FAILURE_MARKER):
        failures.append("%s is present: the assembly that wrote this directory failed" % FAILURE_MARKER)
    sums = _read_sums(directory, failures)
    for name, digest in sorted(sums.items()):
        try:
            with open_regular_file(directory, name, "listed file") as stream:
                actual = hashlib.sha256(stream.read()).hexdigest()
        except Refusal as exc:
            failures.append(str(exc))
            continue
        if actual != digest:
            failures.append("checksum mismatch: %s" % name)
    try:
        manifest = json.loads(read_regular_file(directory, MANIFEST_NAME, "manifest").decode("utf-8"))
        if not isinstance(manifest, dict) or not isinstance(manifest.get("archives"), list):
            raise ValueError("not a manifest object with an archives list")
    except (Refusal, UnicodeDecodeError, ValueError) as exc:
        failures.append("cannot read %s: %s" % (MANIFEST_NAME, exc))
        return 0
    if manifest.get("schema") != MANIFEST_SCHEMA:
        failures.append("manifest schema is not %s" % MANIFEST_SCHEMA)
    status = manifest.get("distribution_status")
    if status not in STATUSES:
        failures.append("manifest distribution_status %r is unknown" % status)
    blockers = manifest.get("blockers")
    if not isinstance(blockers, list) or not all(isinstance(b, dict) and isinstance(b.get("id"), str) for b in blockers):
        failures.append("manifest blockers are not a list of {id, detail} records")
    elif status in STATUSES and distribution_status(blockers) != status:
        failures.append("manifest claims %s but its blockers make it %s" % (status, distribution_status(blockers)))
    notes = manifest.get("release_notes") or {}
    if notes.get("name") != NOTES_NAME or not HEX64.match(str(notes.get("sha256", ""))):
        failures.append("manifest does not record %s and its SHA-256" % NOTES_NAME)
    elif sums.get(NOTES_NAME) != notes["sha256"]:
        failures.append("%s digest differs between the manifest and %s" % (NOTES_NAME, SUMS_NAME))
    try:
        listed = [entry["name"] for entry in manifest["archives"]]
    except (KeyError, TypeError) as exc:
        failures.append("manifest archive entry without a name: %s" % exc)
        return 0
    present = sorted(p.name for p in directory.glob("*.zip"))
    summed = sorted(set(sums) - {MANIFEST_NAME, NOTES_NAME})
    if sorted(listed) != present or sorted(listed) != summed or len(set(listed)) != len(listed):
        failures.append("archive set differs: manifest=%s sums=%s present=%s" % (sorted(listed), summed, present))
    for entry in manifest["archives"]:
        try:
            _verify_archive(directory, entry, status, snapshot, failures)
        except (KeyError, TypeError, ValueError, Refusal) as exc:
            failures.append("manifest entry %r cannot be checked: %s" % (entry.get("name") if isinstance(entry, dict) else entry, exc))
    return len(listed)


def _verify_archive(directory: Path, entry: dict, status, snapshot: Path | None, failures: list[str]) -> None:
    name = entry["name"]
    if "/" in safe_relative(name) or not os.path.isfile(directory / name) or os.path.islink(directory / name):
        failures.append("archive %s is missing or not a regular file" % name)
        return
    path = directory / name
    if sha256_file(path) != entry["sha256"]:
        failures.append("manifest hash mismatch: %s" % name)
    try:
        listing = archive_listing(path)
    except (zipfile.BadZipFile, zipfile.LargeZipFile, KeyError, ValueError, EOFError, OSError) as exc:
        failures.append("unreadable archive %s: %s" % (name, exc))
        return
    if listing != entry["files"]:
        failures.append("member listing differs from the manifest: %s" % name)
    if (status == NOT_FOR_DISTRIBUTION) != name.endswith("-%s.zip" % NOT_FOR_DISTRIBUTION):
        failures.append("archive name does not carry the %s label: %s" % (status, name))
    members = {item["path"].split("/", 1)[-1] for item in listing}
    marker = {NOT_FOR_DISTRIBUTION: SMOKE_STAMP, DEVELOPMENT_PRERELEASE: PRERELEASE_STAMP}.get(status)
    if marker is not None and marker not in members:
        failures.append("%s archive %s has no %s" % (status, name, marker))
    for stray in {SMOKE_STAMP, PRERELEASE_STAMP} - {marker}:
        if stray in members:
            failures.append("%s archive %s carries %s" % (status, name, stray))
    for document in PLAYER_DOCS:
        if document not in members:
            failures.append("archive %s has no %s" % (name, document))
    checks = entry.get("checks") or {}
    required = {"notice_verify": "PASS"}
    if entry["platform"] == "macOS":
        required["codesign_verify"] = "PASS"
    for key, value in required.items():
        if checks.get(key) != value:
            failures.append("%s records %s=%s, not %s" % (name, key, checks.get(key), value))
    if snapshot is not None:
        with tempfile.TemporaryDirectory(prefix="rs-release-verify.") as work:
            try:
                verify_extracted(path, snapshot.resolve(), entry["platform"], entry["top_directory"], Path(work))
            except Refusal as exc:
                failures.append(str(exc))


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    identity = sub.add_parser("identity", help="print the build identity of a committed revision")
    identity.add_argument("--repo", type=Path, required=True)
    identity.add_argument("--commit")
    assemble = sub.add_parser("assemble", help="build candidate release archives from smoke output")
    assemble.add_argument("--smoke-out", type=Path, required=True)
    assemble.add_argument("--source-commit", required=True)
    assemble.add_argument("--out", type=Path, required=True)
    assemble.add_argument("--intent", choices=("candidate", "prerelease", "distributable"), default="candidate")
    assemble.add_argument("--platform", action="append", choices=PLATFORM.ALL)
    assemble.add_argument("--templates-dir", type=Path)
    assemble.add_argument("--repo", type=Path,
                          help="source repository holding --source-commit; binds head_tree and the snapshot to it")
    verify = sub.add_parser("verify", help="re-verify an assembled directory")
    verify.add_argument("--dir", type=Path, required=True)
    verify.add_argument("--snapshot", type=Path)
    args = parser.parse_args(argv)
    try:
        return {"identity": cmd_identity, "assemble": cmd_assemble, "verify": cmd_verify}[args.command](args)
    except Refusal as exc:
        print("REFUSED: %s" % exc, file=sys.stderr)
        return 1
    except UsageError as exc:
        print("usage error: %s" % exc, file=sys.stderr)
        return 2
    except OSError as exc:
        print("error: %s" % exc, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
