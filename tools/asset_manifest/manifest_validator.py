#!/usr/bin/env python3
"""Roadstorm Racer! asset manifest validator.

Ownership: tools/asset_manifest/** (PLAN.md M0 provenance manifest tooling,
job 6058a51e-ae48-4329-8fb0-52c3c36eddad).

This module is the executable form of the manifest contract in
``provenance/MANIFEST_CONTRACT.md`` ("Creative asset and model manifest
fields") and the release rights gate in ``docs/ASSET_PRODUCTION.md``
("Release rights gate"). For every registered creative asset or learned
model artifact it checks the essential provenance and lineage metadata that
lets a reviewer answer:

* what it is - stable ID, category, source/output paths, SHA-256 hashes;
* where it came from - origin, authoring route, generator, recipe, seed and
  the exact regeneration command;
* what it is made of - lineage: upstream inputs with their licenses and
  evidence, dependency references, superseded outputs;
* who may ship it - license/SPDX identifier, rights record, service terms
  (both resolving to a record that exists in the checkout);
* whether it was reviewed and approved, and on what recorded basis it is
  included in a release (a completed review, or a dated owner approval that
  is recorded as such and never as a review).

Across entries it also enforces the two rules that make the registry usable as
a record rather than a pile of independent claims: every registered output
path has exactly one owning entry, and ``lineage.depends_on`` is acyclic, so
the lineage can be traversed as a production dependency order. At the document
level it rejects repeated JSON members (Python keeps only the last value of a
repeat, which silently overwrites the earlier record) and manifests that are
not valid UTF-8, both as structured findings rather than as tracebacks.

Deliberate limitations (documented in README.md):

* Standard library only, standalone. It does not resolve hashes against a
  network, run the engine, or check technical metadata such as triangle
  counts, LODs, audio meters or model dimensions; those belong to the
  producing pipeline and the review record.
* It cannot make unknown facts known. Missing or ``unknown`` metadata is
  reported, never filled in and never guessed.
* Unknown legal origin is a blocking error, per policy.
* It validates the manifest, not the assets. A manifest entry whose files
  exist and hash correctly can still be an unreviewed or bad asset.

Usage as a library::

    from manifest_validator import validate_manifest
    findings = validate_manifest(Path("assets/manifest.json"), root=Path("."))

Exit codes for the CLI wrapper: 0 = no errors, 1 = validation errors,
2 = the manifest could not be read or the command line was wrong. "Could
not be read" means the read itself failed or the bytes are not a JSON record
at all: a missing/unreadable file, a nonexistent ``--root`` (``bad-root``)
and text that is not JSON (``invalid-json``) all exit 2, while a document
that decodes but violates the contract - including one that is not valid
UTF-8 (``invalid-encoding``) - is a content defect and exits 1.

Original project code under the Unlicense.
"""

from __future__ import annotations

import argparse
import dataclasses
import datetime
import hashlib
import json
import os
import re
import stat
import sys
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence

# ---------------------------------------------------------------------------
# Contract constants
# ---------------------------------------------------------------------------

MANIFEST_ID = "roadstorm-asset-manifest"
SCHEMA_VERSION = "0.1.0"

# Stable semantic ID pattern, reused verbatim from schemas/common.schema.json
# ("stable_id") so manifest IDs and resource IDs share one vocabulary.
STABLE_ID_RE = re.compile(r"^[a-z][a-z0-9_]*(?:\.[a-z0-9_-]+)*$")

# Hash spelling, reused from schemas/common.schema.json ("content_hash").
SHA256_RE = re.compile(r"^sha256:[0-9a-f]{64}$")

# Origin classes from provenance/MANIFEST_CONTRACT.md.
ORIGINS = ("llm_script_generated", "service_generated", "external_cc0")

# Reproducibility classes from provenance/MANIFEST_CONTRACT.md.
REPRODUCIBILITY_CLASSES = (
    "canonical_deterministic",
    "statistical_training",
    "frozen_service_output",
)

# Registry states of this file. "empty" asserts only that no entry is
# registered; it asserts nothing about what content exists in the tree.
REGISTRY_STATUSES = ("empty", "populated")

REVIEW_STATUSES = ("pending", "approved", "rejected")

# Release inclusion has two recorded bases. A completed review is
# ``review.status == "approved"`` with its reviewer, revision, technical and
# perceptual results. The other is a dated owner approval recorded in
# ``review.release_basis``: the owner may accept an asset for release without
# a review (2026-12-07, docs/evidence/owner-decisions-20261207.md, "Anything
# an LLM made is fine to use."). That basis is distinct on purpose: it leaves
# ``review.status`` pending and every open review open, so a reader can always
# tell an owner acceptance from an approval after review.
RELEASE_BASIS_KINDS = ("owner_approval",)
RELEASE_BASIS_KEYS = ("kind", "date", "record", "statement", "scope")
# An owner decision is a dated record in the evidence log or the provenance
# register, never free text inside the manifest.
RELEASE_BASIS_RECORD_DIRS = ("docs/evidence/", "provenance/")
ISO_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")

# Policy-derived license sets (docs/ASSET_PRODUCTION.md "License scope" and
# "External material policy"; licenses/README.md "Scope rule"): first-party
# creative material - artwork sources, creative outputs, weights and
# datasets - is dedicated CC0-1.0, and the only external creative input the
# policy accepts is verified item-level CC0. Unlicense covers executable
# generators, tests, schemas and game/event definitions, which are not
# creative assets and are therefore never listed in this manifest; an entry
# claiming Unlicense is claiming the wrong dedication for a creative asset.
FIRST_PARTY_LICENSES = ("CC0-1.0",)
EXTERNAL_LICENSES = ("CC0-1.0",)

# Records that rights references must resolve to (provenance/MANIFEST_CONTRACT.md,
# "Storage conventions" and "Rights records link to OWNER_AUTHORITY.md and the
# applicable entry in PROVIDER_TERMS.md").
PROVIDER_TERMS_REGISTER = "provenance/PROVIDER_TERMS.md"
PROVIDER_TERMS_SNAPSHOT_DIR = "provenance/provider_terms/"
RIGHTS_RECORD_DIR = "provenance/"

# Placeholder strings that name no terms document. First-party entries record
# "not_applicable" in rights.service_terms_ref because no service produced
# them; a service_generated entry that copies that sentinel - or any other
# placeholder - is claiming terms it does not have.
PLACEHOLDER_TERMS_REFS = (
    "not_applicable",
    "not-applicable",
    "n/a",
    "na",
    "none",
    "tbd",
    "-",
)

# Findings that mean the manifest could not be read (or the command line was
# wrong) rather than that its contents failed validation. The CLI maps these
# to exit code 2, per README.md; everything else that fails is exit 1.
READ_FAILURE_CODES = ("bad-root", "unreadable-manifest", "invalid-json")

# Explicit unknown markers. A field carrying one of these is recorded as
# unknown; it is never treated as a fact.
UNKNOWN_MARKERS = ("", "unknown")

# Top-level manifest fields (all required unless noted).
MANIFEST_REQUIRED_KEYS = ("manifest_id", "schema_version", "registry_status", "assets")
MANIFEST_OPTIONAL_KEYS = ("prepared_utc", "scope", "notes", "open_items")
MANIFEST_KNOWN_KEYS = MANIFEST_REQUIRED_KEYS + MANIFEST_OPTIONAL_KEYS

# Asset entry fields. Required ones carry the essential provenance/lineage
# metadata; the rest are recorded when applicable.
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
ENTRY_OPTIONAL_KEYS = ("display_name", "technical")
ENTRY_KNOWN_KEYS = ENTRY_REQUIRED_KEYS + ENTRY_OPTIONAL_KEYS

AUTHORING_KEYS = ("task", "prompt_ref", "agent", "provider", "model", "date", "route")
# "schema" and "revision" record which definition/revision of the asset's
# format the entry describes (provenance/MANIFEST_CONTRACT.md, Identity
# group). They are recorded, not verified: no per-asset schema exists yet.
IDENTITY_KEYS = ("source_paths", "output_paths", "schema", "revision")
# "technical" is a free-form recorded group: dimensions, triangle/material
# counts, LODs, duration, sample rate/channels, loop settings and model
# dimensions as applicable (contract, Technical group). Its contents belong
# to the producing pipeline and the review record and are not verified here,
# so its members are deliberately not key-checked.
HASHES_KEYS = ()  # hashes is a free-form map: output path -> "sha256:<hex>"
GENERATION_KEYS = (
    "generator",
    "generator_version",
    "recipe_path",
    "seed",
    "input_asset_ids",
    "regeneration_command",
    "tool_versions",
)
RIGHTS_KEYS = (
    "license_spdx",
    "rights_holder_record",
    "rights_basis",
    "service_terms_ref",
    "upstream",
)
REVIEW_KEYS = (
    "status",
    "reviewer",
    "approval_revision",
    "technical_check",
    "perceptual_review",
    "limitations",
    "release_inclusion",
    "release_basis",
)
LINEAGE_KEYS = ("upstream_inputs", "modifications", "superseded_outputs", "depends_on")
UPSTREAM_INPUT_KEYS = ("asset_id", "path", "license", "evidence", "note")

ERROR = "error"
WARNING = "warning"


# ---------------------------------------------------------------------------
# Findings
# ---------------------------------------------------------------------------


@dataclasses.dataclass(frozen=True)
class Finding:
    """One validation result. ``location`` is a JSON-pointer-ish path."""

    level: str
    code: str
    location: str
    message: str

    def render(self) -> str:
        return "[{level}] {code} {location}: {message}".format(
            level=self.level,
            code=self.code,
            location=self.location or "<root>",
            message=self.message,
        )

    def as_dict(self) -> dict[str, str]:
        return dataclasses.asdict(self)


class Findings:
    """Collects findings and answers whether any of them are errors."""

    def __init__(self) -> None:
        self._items: list[Finding] = []

    def add(self, level: str, code: str, location: str, message: str) -> None:
        self._items.append(Finding(level=level, code=code, location=location, message=message))

    def error(self, code: str, location: str, message: str) -> None:
        self.add(ERROR, code, location, message)

    def warning(self, code: str, location: str, message: str) -> None:
        self.add(WARNING, code, location, message)

    def extend(self, other: "Findings") -> None:
        self._items.extend(other._items)

    def __iter__(self) -> Iterable[Finding]:
        return iter(self._items)

    def __len__(self) -> int:
        return len(self._items)

    @property
    def errors(self) -> list[Finding]:
        return [f for f in self._items if f.level == ERROR]

    @property
    def warnings(self) -> list[Finding]:
        return [f for f in self._items if f.level == WARNING]

    @property
    def ok(self) -> bool:
        return not self.errors


# ---------------------------------------------------------------------------
# Small typed helpers
# ---------------------------------------------------------------------------


def _is_unknown(value: Any) -> bool:
    """True when a value explicitly marks an unknown fact."""
    return isinstance(value, str) and value.strip().lower() in UNKNOWN_MARKERS


def _is_mapping(value: Any) -> bool:
    return isinstance(value, dict)


def _is_sequence(value: Any) -> bool:
    return isinstance(value, (list, tuple))


def _is_string(value: Any) -> bool:
    return isinstance(value, str)


def _join(location: str, key: str) -> str:
    return "{}.{}".format(location, key) if location else key


def _check_known_keys(
    findings: Findings,
    location: str,
    obj: Mapping[str, Any],
    known: Sequence[str],
    allow_unknown: bool,
    what: str,
) -> None:
    for key in obj:
        if key not in known:
            message = "unknown {} field '{}' (known fields: {})".format(
                what, key, ", ".join(known)
            )
            if allow_unknown:
                findings.warning("unknown-field", _join(location, key), message)
            else:
                findings.error("unknown-field", _join(location, key), message)


def _require_mapping(
    findings: Findings,
    location: str,
    obj: Any,
    what: str,
    required: bool = True,
) -> Mapping[str, Any] | None:
    if obj is None and not required:
        return None
    if not _is_mapping(obj):
        findings.error("not-an-object", location, "{} must be a JSON object".format(what))
        return None
    return obj


def _require_string(
    findings: Findings,
    location: str,
    value: Any,
    what: str,
    allow_unknown: bool = True,
) -> str | None:
    if not _is_string(value) or not value.strip():
        findings.error(
            "missing-required-field",
            location,
            "{} must be a non-empty string".format(what),
        )
        return None
    if _is_unknown(value) and not allow_unknown:
        findings.error(
            "unknown-value",
            location,
            "{} is marked '{}'; record the fact or resolve the unknown, do not ship it".format(
                what, value
            ),
        )
        return None
    return value


def _require_array(
    findings: Findings,
    location: str,
    value: Any,
    what: str,
    min_items: int = 0,
) -> Sequence[Any] | None:
    if not _is_sequence(value):
        findings.error("not-an-array", location, "{} must be a JSON array".format(what))
        return None
    if len(value) < min_items:
        findings.error(
            "missing-required-field",
            location,
            "{} must list at least {} item(s), found {}".format(what, min_items, len(value)),
        )
        return None
    return value


def _require_bool(findings: Findings, location: str, value: Any, what: str) -> bool | None:
    if not isinstance(value, bool):
        findings.error("not-a-boolean", location, "{} must be a JSON boolean".format(what))
        return None
    return value


def _require_enum(
    findings: Findings,
    location: str,
    value: Any,
    what: str,
    allowed: Sequence[str],
) -> str | None:
    if not _is_string(value) or value not in allowed:
        findings.error(
            "invalid-value",
            location,
            "{} must be one of: {} (got {!r})".format(what, ", ".join(allowed), value),
        )
        return None
    return value


# ---------------------------------------------------------------------------
# Path handling
# ---------------------------------------------------------------------------


# Windows reserved device basenames, which Win32 resolves even with an
# extension or a trailing dot/space removed. Rejected on every platform so the
# manifest spelling rule does not depend on the host filesystem.
_RESERVED_WINDOWS_BASENAMES = frozenset(
    {"CON", "PRN", "AUX", "NUL"}
    | {"COM{}".format(digit) for digit in range(1, 10)}
    | {"LPT{}".format(digit) for digit in range(1, 10)}
)


def _path_spelling_error(value: Any) -> str | None:
    """Return why a manifest path spelling is unacceptable, or ``None``.

    Pure and filesystem-free, so it can gate both existence checks and
    hashing: a path that fails here must never be resolved against the root.
    The rules are deliberately cross-platform: they reject anything that could
    alias another entry on a Windows host - NTFS alternate data streams
    (``name:stream``), trailing dot/space component normalization, embedded
    NUL, and reserved device basenames - while leaving ordinary Godot resource
    spellings alone.
    """
    if not _is_string(value) or not value.strip():
        return "must be a non-empty path string"
    path = value
    if path.startswith("/") or re.match(r"^[A-Za-z]:", path):
        return "must be project-relative, not absolute: {!r}".format(path)
    if "\\" in path:
        return "must use POSIX '/' separators: {!r}".format(path)
    if ":" in path:
        return (
            "must not contain ':' (an NTFS alternate data stream is not a "
            "project-relative path): {!r}".format(path)
        )
    if "\x00" in path:
        return "must not contain an embedded NUL byte: {!r}".format(path)
    parts = path.split("/")
    if any(part in ("", ".", "..") for part in parts):
        return "must be a clean relative path without '', '.' or '..' segments: {!r}".format(
            path
        )
    for part in parts:
        if part != part.rstrip(". "):
            return (
                "must not end a component in '.' or ' ', which Windows "
                "normalizes away: {!r}".format(path)
            )
        basename = part.split(".", 1)[0].upper()
        if basename in _RESERVED_WINDOWS_BASENAMES:
            return (
                "must not use the Windows reserved device name '{}': {!r}".format(
                    part, path
                )
            )
    return None


def _reference_target(reference: str) -> str:
    """Strip an optional ``#anchor`` so a reference may address a register row.

    ``provenance/PROVIDER_TERMS.md`` holds one row per authoring route, so a
    terms reference may name the register and the route row it means. The
    anchor is not part of the path and is not resolved *here*: whether a
    supplied route ID names a real row is decided by the terms-reference
    check (``_check_terms_reference``), which is the only reference whose
    anchor is documented as a route ID. Anchors on other record references
    (for example ``rights_holder_record``) stay unchecked metadata.
    """
    return reference.split("#", 1)[0].strip()


# A register row starts with its backticked route ID in the first table cell,
# for example '| `pi-stepfun` | StepFun (Step Plan); ... |'. Route IDs are
# identifiers, so they are matched exactly - case included.
TERMS_REGISTER_ROW_RE = re.compile(r"^\|\s*`([^`]+)`\s*\|")


def _terms_register_route_ids(root: Path) -> set[str] | None:
    """Route IDs recorded as rows in the provider-terms register.

    Returns ``None`` when the register cannot be read as text - missing,
    unreadable, not a regular file, or reached through a symlinked component -
    so a fragment cannot be resolved against it. The caller reports that like
    any other unresolved record rather than accepting the fragment as
    metadata. The register is only ever read through ``_read_record_text``,
    which validates the path before opening it; a rejected register path is
    never read, here or by the caller.
    """
    text = _read_record_text(root, PROVIDER_TERMS_REGISTER)
    if text is None:
        return None
    routes: set[str] = set()
    for line in text.splitlines():
        match = TERMS_REGISTER_ROW_RE.match(line.strip())
        if match:
            routes.add(match.group(1).strip())
    return routes


def _component_is_link(path: Path) -> bool:
    """Whether ``path`` is a symlink, directory junction or other reparse point.

    ``Path.is_symlink`` alone is not enough on Windows: a directory junction
    carries ``FILE_ATTRIBUTE_REPARSE_POINT`` but is not a symbolic link, so
    ``is_symlink`` returns False for it. ``os.lstat`` exposes
    ``st_file_attributes``, whose reparse bit covers symlinks, junctions and
    mount points alike; on platforms without that attribute the check degrades
    to ``is_symlink`` only.
    """
    if path.is_symlink():
        return True
    if not _FILE_ATTRIBUTE_REPARSE_POINT:
        return False
    try:
        attributes = getattr(os.lstat(path), "st_file_attributes", 0)
    except OSError:
        return False
    return bool(attributes & _FILE_ATTRIBUTE_REPARSE_POINT)


def _symlinked_component(root: Path, relative: str) -> str | None:
    """Return the first component of ``relative`` (under ``root``) that is a link.

    ``is_symlink()`` on the final component alone is not enough: with
    ``assets/generated/fixture/etcdir`` a symlink to a directory outside the
    checkout, the reference ``assets/generated/fixture/etcdir/hosts`` resolves
    to a regular file whose existence and hash the entry does not govern. The
    same holds for an *intermediate* component, and on Windows for a directory
    junction, which ``is_symlink()`` reports as False - hence
    ``_component_is_link``. A reference is only inside the root when every
    component below the root is a real directory and the leaf is a real regular
    file, so each component is checked - for existence checks and for hashing
    alike.
    """
    prefix = Path()
    for part in Path(relative).parts:
        prefix = prefix / part
        if _component_is_link(root / prefix):
            return prefix.as_posix()
    return None


def _record_file_is_readable(root: Path, relative: str) -> bool:
    """Whether ``root/relative`` can be opened as a real file this process reads.

    Every root-relative file this checker reads as a record or hashes goes
    through this predicate first - the provider-terms register, whose rows a
    ``#route-id`` anchor is resolved against, and every ``--check-hashes``
    output. It must be a regular file inside the checkout, reached through real
    directories, that this process may open for reading, so a symlinked,
    missing, special-file, unreadable or outside-the-root path is refused
    rather than read: ``Path.exists`` is True for a FIFO and a device node,
    and opening a FIFO for reading blocks until a writer appears, so "it
    exists" is not "it can be read".

    Spelling is re-checked here because this is the last gate before a path is
    resolved against the root by name.
    """
    if _path_spelling_error(relative) is not None:
        return False
    if _symlinked_component(root, relative) is not None:
        return False
    target = root / relative
    try:
        if not target.is_file():
            return False
        return os.access(target, os.R_OK)
    except OSError:
        return False


# Open-time protections for every file this checker reads: no-follow so a leaf
# swapped for a symlink between the path check and the open is refused, and
# non-blocking so a FIFO or device node swapped in its place is opened without
# blocking. Both are ordinary POSIX flags; on Windows the same guarantees are
# built from CreateFileW instead (see _windows_open_regular_descriptor), and on
# any other platform missing either flag the guarded open fails closed.
_NO_FOLLOW_FLAG = getattr(os, "O_NOFOLLOW", None)
_NON_BLOCK_FLAG = getattr(os, "O_NONBLOCK", None)


def _guarded_open_flags() -> int | None:
    """Flags for an open that cannot follow a leaf or block on a special file.

    Returns ``None`` when the platform is missing either guarantee, so the
    caller refuses to open rather than read a path whose type could change
    underneath it. This is deliberately fail-closed: a missing flag makes the
    whole class of time-of-check/time-of-use swap undetectable at the fd
    level.
    """
    if _NO_FOLLOW_FLAG is None or _NON_BLOCK_FLAG is None:
        return None
    return os.O_RDONLY | _NO_FOLLOW_FLAG | _NON_BLOCK_FLAG


class _WindowsFileApi:
    """Standard-library Win32 adapter used by the Windows guarded open.

    It exposes four file operations and three attribute constants so the
    guard logic stays testable with a fake: ``create_file`` opens the path,
    ``file_attribute_tag`` returns ``(dwFileAttributes, dwReparseTag)`` or
    ``None``, ``file_type`` returns the GetFileType value, ``open_osfhandle``
    bridges a raw handle to a CRT descriptor and ``close_handle`` releases
    one. ``ctypes``/``msvcrt`` are imported only here, so non-Windows imports
    never touch them.

    Exercised on a real Windows host by hosted run 46005883236 at `04015ca`
    for the native output/register controls; manifest-input and spelling
    controls added later await their own rerun. See the README limitation.
    """

    def __init__(self) -> None:
        import ctypes
        from ctypes import wintypes
        import msvcrt

        self._ctypes = ctypes
        self._msvcrt = msvcrt
        self.INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value
        self.GENERIC_READ = 0x80000000
        self.FILE_SHARE_FLAGS = 0x1 | 0x2 | 0x4
        self.OPEN_EXISTING = 3
        self.FILE_ATTRIBUTE_NORMAL = 0x80
        self.FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000
        self.FILE_ATTRIBUTE_DIRECTORY = 0x10
        self.FILE_ATTRIBUTE_REPARSE_POINT = 0x400
        self.FILE_TYPE_DISK = 0x1
        self.FILE_INFO_BY_HANDLE_FILE_ATTRIBUTE_TAG_INFO = 9

        class AttributeTag(ctypes.Structure):
            _fields_ = [
                ("dwFileAttributes", wintypes.DWORD),
                ("dwReparseTag", wintypes.DWORD),
            ]

        self._attribute_tag = AttributeTag
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        create_file = kernel32.CreateFileW
        create_file.restype = ctypes.c_void_p
        create_file.argtypes = [
            wintypes.LPCWSTR,   # lpFileName
            wintypes.DWORD,     # dwDesiredAccess
            wintypes.DWORD,     # dwShareMode
            ctypes.c_void_p,    # lpSecurityAttributes
            wintypes.DWORD,     # dwCreationDisposition
            wintypes.DWORD,     # dwFlagsAndAttributes
            ctypes.c_void_p,    # hTemplateFile
        ]
        attribute_query = kernel32.GetFileInformationByHandleEx
        attribute_query.restype = wintypes.BOOL
        attribute_query.argtypes = [
            ctypes.c_void_p,    # hFile
            wintypes.DWORD,     # FILE_INFO_BY_HANDLE_CLASS
            ctypes.c_void_p,    # lpFileInformation
            wintypes.DWORD,     # dwBufferSize
        ]
        file_type = kernel32.GetFileType
        file_type.restype = wintypes.DWORD
        file_type.argtypes = [ctypes.c_void_p]
        close_handle = kernel32.CloseHandle
        close_handle.restype = wintypes.BOOL
        close_handle.argtypes = [ctypes.c_void_p]
        self._create_file = create_file
        self._attribute_query = attribute_query
        self._file_type = file_type
        self._close_handle = close_handle

    def create_file(self, path: str):
        """Open an existing path read-only, or ``None`` on failure."""
        handle = self._create_file(
            path,
            self.GENERIC_READ,
            self.FILE_SHARE_FLAGS,
            None,
            self.OPEN_EXISTING,
            self.FILE_ATTRIBUTE_NORMAL | self.FILE_FLAG_OPEN_REPARSE_POINT,
            None,
        )
        if handle is None or handle == self.INVALID_HANDLE_VALUE:
            return None
        return handle

    def file_attribute_tag(self, handle):
        """Return ``(dwFileAttributes, dwReparseTag)``, or ``None``."""
        info = self._attribute_tag()
        ok = self._attribute_query(
            handle,
            self.FILE_INFO_BY_HANDLE_FILE_ATTRIBUTE_TAG_INFO,
            self._ctypes.byref(info),
            self._ctypes.sizeof(info),
        )
        if not ok:
            return None
        return info.dwFileAttributes, info.dwReparseTag

    def file_type(self, handle):
        """Return the GetFileType value for ``handle``."""
        return int(self._file_type(handle))

    def open_osfhandle(self, handle):
        """Bridge a raw Win32 handle to a CRT descriptor (owns the handle)."""
        return self._msvcrt.open_osfhandle(handle, os.O_RDONLY | os.O_NOINHERIT)

    def close_handle(self, handle):
        """Release a raw Win32 handle exactly once."""
        return bool(self._close_handle(handle))


_WINDOWS_FILE_API = None


def _windows_file_api() -> "_WindowsFileApi":
    """Lazily build the Win32 adapter; tests replace this to inject a fake."""
    global _WINDOWS_FILE_API
    if _WINDOWS_FILE_API is None:
        _WINDOWS_FILE_API = _WindowsFileApi()
    return _WINDOWS_FILE_API


def _guarded_open_target(root: Path | None, relative: str) -> Path:
    """Resolve a guarded-open target.

    ``root`` is ``None`` for an already absolute path (the manifest input);
    an absolute ``relative`` is used as-is in every case, so callers can pass
    either a root-relative reference or a direct path through the same
    primitive.
    """
    candidate = Path(relative)
    if root is None or candidate.is_absolute():
        return candidate
    return root / candidate


def _windows_open_regular_descriptor(
    root: Path | None, relative: str, api=None
) -> int | None:
    """Windows counterpart of the POSIX guarded open, or ``None``.

    Mirrors the POSIX contract - readable regular file inside the root, or
    ``None`` - using the Win32 primitives the research report proposes:

    * ``CreateFileW`` with ``OPEN_EXISTING`` and
      ``FILE_FLAG_OPEN_REPARSE_POINT`` binds the handle to a leaf reparse point
      instead of following it;
    * ``GetFileInformationByHandleEx(FileAttributeTagInfo)`` rejects a reparse
      leaf (symlink, junction, mount point, DOS device alias) and a directory
      using metadata about that same handle, so a swap between the open and the
      query cannot be followed;
    * ``GetFileType == FILE_TYPE_DISK`` rejects character devices and pipes;
    * ``msvcrt.open_osfhandle`` hands the handle to the CRT descriptor the
      existing readers already use.

    Every rejection closes the raw handle exactly once; on a successful bridge
    ownership moves to the descriptor and the raw handle is not closed again.
    All failures map to ``None``, so callers keep emitting their structured
    findings. Static intermediate links - including directory junctions, which
    ``_symlinked_component`` now recognizes through the reparse attribute - are
    refused before this function runs; a parent directory swapped for a link
    between that check and ``CreateFileW`` remains a narrowable race, not a
    closed one - same residual as the POSIX branch. Hosted run `46005883236`
    at `04015ca` exercised this path for the nine native output/register/
    ACL controls; later manifest-input and spelling controls await their own
    hosted rerun.
    """
    if api is None:
        try:
            api = _windows_file_api()
        except (OSError, ImportError, AttributeError):
            # Even the guarded API cannot be built here: fail closed rather
            # than fall back to an unguarded open.
            return None
    try:
        handle = api.create_file(str(_guarded_open_target(root, relative)))
    except OSError:
        return None
    if handle is None:
        return None
    descriptor = None
    try:
        tag = api.file_attribute_tag(handle)
        if tag is None:
            return None
        attributes, _reparse_tag = tag
        if attributes & (api.FILE_ATTRIBUTE_REPARSE_POINT | api.FILE_ATTRIBUTE_DIRECTORY):
            return None
        if api.file_type(handle) != api.FILE_TYPE_DISK:
            return None
        descriptor = api.open_osfhandle(handle)
    except OSError:
        return None
    finally:
        if descriptor is None:
            # The raw handle is still ours unless the CRT took it; closing it
            # here on every refusal keeps the count exactly one per open.
            api.close_handle(handle)
    return descriptor


def _open_regular_file_descriptor(root: Path | None, relative: str) -> int | None:
    """Open a real regular file through the guarded primitive, or ``None``.

    ``relative`` is interpreted against ``root`` unless it is already
    absolute (or ``root`` is ``None``), which lets the caller-selected manifest
    document use exactly the same open as root-relative records and hash
    files. Callers validate spelling/link components first; this function adds
    what only an open can guarantee. On POSIX the descriptor must describe a
    regular file, so a path swapped for a FIFO or device node between the
    check and here is closed unread; ``O_NOFOLLOW`` refuses a leaf that became
    a symlink and ``O_NONBLOCK`` keeps a swapped-in FIFO from blocking, then
    blocking is restored so the caller's streaming reads behave normally.
    Windows uses ``_windows_open_regular_descriptor`` instead, since those
    flags do not exist there. Any other platform offering neither flag fails
    closed rather than opening unchecked.
    """
    target = _guarded_open_target(root, relative)
    if os.name == "nt":
        return _windows_open_regular_descriptor(root, relative)
    flags = _guarded_open_flags()
    if flags is None:
        # No fd-level protection available: fail closed instead of opening a
        # path that cannot be checked against the filesystem's own answer.
        return None
    try:
        descriptor = os.open(target, flags)
    except OSError:
        return None
    try:
        mode = os.fstat(descriptor).st_mode
    except OSError:
        os.close(descriptor)
        return None
    if not stat.S_ISREG(mode):
        os.close(descriptor)
        return None
    try:
        os.set_blocking(descriptor, True)
    except OSError:
        # Non-blocking mattered for the open itself; a regular file reads fine
        # either way.
        pass
    return descriptor


def _read_record_text(root: Path, relative: str) -> str | None:
    """Read a file this checker treats as text, or ``None`` when unreadable.

    The path is validated immediately before it is opened
    (``_record_file_is_readable``) and the *descriptor* is validated again
    after it (``_open_regular_file_descriptor``): it must describe a regular
    file, so a path swapped for a special file between the two steps is closed
    unread; the open uses ``O_NOFOLLOW`` and ``O_NONBLOCK``, and fails closed
    where those flags do not exist.

    This narrows the window between check and read; it does not close it. The
    path is still resolved by name more than once, so nothing here is
    race-free: a swap that lands between the last check and the ``open`` is
    only caught by the descriptor check, and a swap that lands after the open
    is not caught at all. What is guaranteed is that a path rejected by the
    checks is never opened in the first place.
    """
    if not _record_file_is_readable(root, relative):
        return None
    descriptor = _open_regular_file_descriptor(root, relative)
    if descriptor is None:
        return None
    chunks: list[bytes] = []
    try:
        while True:
            chunk = os.read(descriptor, 1024 * 1024)
            if not chunk:
                break
            chunks.append(chunk)
    except OSError:
        return None
    finally:
        os.close(descriptor)
    try:
        return b"".join(chunks).decode("utf-8")
    except UnicodeDecodeError:
        return None


# Reparse-point attribute bit from the Win32 file attributes exposed by
# os.lstat on Windows. The numeric fallback keeps the check defined on hosts
# where the stat module does not publish it (simulated environments); a real
# POSIX lstat result has no st_file_attributes, so it never fires there.
_FILE_ATTRIBUTE_REPARSE_POINT = getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400)


def _absolute_lexical_path(path: Path) -> Path:
    """Absolute form of ``path`` without resolving links.

    ``os.path.abspath`` normalizes lexically only, so the component checks see
    the same spelling the operator supplied instead of a resolved target.
    """
    return Path(os.path.abspath(os.fspath(path)))


def _manifest_components_to_check(manifest: Path, root: Path) -> list[Path]:
    """Components of the manifest path that must be free of links/reparse points.

    The project root is operator-designated and trusted: every component from
    the root down to the manifest is checked. A caller-supplied manifest
    *outside* that root is accepted when its leaf is a real regular file, but
    only that leaf is inspected - walking arbitrary ancestors would reject
    ordinary paths through platform-standard links such as ``/var`` on macOS.
    A leaf swapped at the open boundary is still refused by the guarded open.
    """
    manifest_abs = _absolute_lexical_path(manifest)
    root_abs = _absolute_lexical_path(root)
    try:
        relative = manifest_abs.relative_to(root_abs)
    except ValueError:
        return [manifest_abs]
    components: list[Path] = []
    prefix = root_abs
    for part in Path(relative).parts:
        prefix = prefix / part
        components.append(prefix)
    return components


def _manifest_input_problem(manifest: Path, root: Path) -> str | None:
    """Why the caller-selected manifest document cannot be read, or ``None``.

    Every checked component must be free of symlinks, junctions and other
    reparse points, and the file itself must exist as a regular file this
    process may read. The actual open is the guarded descriptor shared with
    outputs and the register, so a leaf swapped at the boundary is refused
    there too. A missing/unreadable/non-file/link input all map to a reason;
    the caller reports the structured ``unreadable-manifest`` finding.
    """
    absolute = _absolute_lexical_path(manifest)
    for component in _manifest_components_to_check(manifest, root):
        if _component_is_link(component):
            return (
                "resolves through the link '{}'; the manifest document must be a "
                "regular file reached without following symlinks or junctions".format(
                    component
                )
            )
    try:
        if not absolute.is_file():
            return "is not an existing regular file"
        if not os.access(absolute, os.R_OK):
            return "cannot be read by this process"
    except OSError as exc:
        return "cannot be checked ({})".format(exc)
    return None


def _read_manifest_bytes(manifest: Path, root: Path) -> tuple[bytes | None, str | None]:
    """Read the manifest document through the guarded regular-file descriptor.

    Returns ``(bytes, None)`` on success or ``(None, reason)``. The component
    check runs immediately before the same guarded open used for output and
    register reads: there is no unguarded ``read_bytes()`` and no precheck
    followed by a second, unchecked open.
    """
    problem = _manifest_input_problem(manifest, root)
    if problem is not None:
        return None, problem
    descriptor = _open_regular_file_descriptor(None, str(_absolute_lexical_path(manifest)))
    if descriptor is None:
        return None, "the guarded open refused it as not a readable regular file"
    chunks: list[bytes] = []
    try:
        while True:
            chunk = os.read(descriptor, 1024 * 1024)
            if not chunk:
                break
            chunks.append(chunk)
    except OSError as exc:
        return None, "could not be read ({})".format(exc)
    finally:
        os.close(descriptor)
    return b"".join(chunks), None


class PathChecker:
    """Resolves manifest-relative paths against a project root.

    Manifest paths must be POSIX-style, project-relative, and free of ``..``
    so that a manifest cannot point outside the checkout or hide an absolute
    machine path in the record. Referenced files must additionally be regular
    files reached through real directories: a link at *any* component - the
    leaf or a parent directory, including a Windows junction - can name a file
    outside the checkout that the entry does not govern, so its existence and
    hash would vouch for content the record never accounted for.
    """

    def __init__(self, root: Path | None, file_checks: bool = True, check_hashes: bool = False):
        self.root = root
        self.file_checks = file_checks
        self.check_hashes = check_hashes

    def resolve(self, relative: str) -> Path | None:
        if self.root is None:
            return None
        return self.root / relative

    def check(self, findings: Findings, location: str, value: Any, what: str) -> None:
        """Validate the spelling and (optionally) the existence of a path."""
        problem = _path_spelling_error(value)
        if problem is not None:
            findings.error("invalid-path", location, "{} {}".format(what, problem))
            return
        path = value
        if not self.file_checks:
            return
        target = self.resolve(path)
        if target is None:
            return
        linked = _symlinked_component(self.root, path)
        if linked is not None:
            findings.error(
                "symlinked-path",
                location,
                "{} '{}' resolves through the symlink '{}'; a manifest reference must be a "
                "regular file inside the checkout, reached through real directories, because a "
                "symlink at any component can point at a file outside the root that the entry "
                "does not govern, and its existence and hash would vouch for content the record "
                "never accounted for".format(what, path, linked),
            )
            return
        if not target.exists():
            findings.error(
                "missing-file",
                location,
                "{} references a path that does not exist: {} (resolved against {})".format(
                    what, path, self.root
                ),
            )
        elif not target.is_file():
            findings.error(
                "not-a-file",
                location,
                "{} references a directory, not a file: {}".format(what, path),
            )

    def digest(self, relative: str) -> str | None:
        """Hash a manifest-recorded output, or ``None`` when it cannot be read.

        The path is re-validated here rather than trusted from an earlier
        existence check - spelling, symlinked components, file type and read
        permission - then opened through the same guarded descriptor as
        ``_read_record_text``: no-follow, non-blocking and an ``fstat``
        regular-file check. An unreadable, missing, non-regular or swapped path
        therefore yields ``None`` (never an exception), which the caller reports
        as the structured ``missing-file`` finding; no read error escapes.

        Like every other read in this checker, the parent components are
        resolved by name, so a parent directory swapped for a symlink after the
        component check is still followed: this narrows the window, it is not
        race-free resolution.
        """
        if self.root is None:
            return None
        if _path_spelling_error(relative) is not None:
            # Never resolve an unvalidated spelling against the root: an
            # absolute key such as /etc/hosts would otherwise be hashed.
            return None
        target = self.resolve(relative)
        if target is None or _symlinked_component(self.root, relative) is not None:
            # Re-checked here rather than trusted from an earlier existence
            # check: the file can become a symlink between the two steps, and
            # hashing must never follow one.
            return None
        if not _record_file_is_readable(self.root, relative):
            # Missing, not a regular file (directory, FIFO, device node), or
            # unreadable by this process: refuse before opening anything.
            return None
        descriptor = _open_regular_file_descriptor(self.root, relative)
        if descriptor is None:
            # Swapped for a special file or a symlink at the open boundary, or
            # the platform offers no fd-level protection to check with.
            return None
        hasher = hashlib.sha256()
        try:
            while True:
                chunk = os.read(descriptor, 1024 * 1024)
                if not chunk:
                    break
                hasher.update(chunk)
        except OSError:
            return None
        finally:
            os.close(descriptor)
        return hasher.hexdigest()


# ---------------------------------------------------------------------------
# Document decoding
# ---------------------------------------------------------------------------


class _DuplicateMemberCollector:
    """Counts repeated JSON object members while a document is decoded.

    Python's ``json`` module keeps the *last* value of a repeated member and
    says nothing about the repeat. A manifest is a record, so a member written
    twice (for example a second ``registry_status``, or a second
    ``review.status`` inside one entry) is a contradiction in the record: the
    earlier value is silently overwritten and cannot be reviewed. The
    collector records, per decoded object, which members were repeated so the
    findings can point at the exact location.
    """

    def __init__(self) -> None:
        # id(decoded object) -> {member name: number of repeats}
        self.repeats: dict[int, dict[str, int]] = {}

    def __call__(self, pairs: Sequence[tuple[str, Any]]) -> dict[str, Any]:
        obj: dict[str, Any] = {}
        for key, value in pairs:
            if key in obj:
                repeats = self.repeats.setdefault(id(obj), {})
                repeats[key] = repeats.get(key, 0) + 1
            obj[key] = value
        return obj


_JSON_DECODE_FAILED = object()


def _decode_manifest_document(
    findings: Findings, raw: str, source: Path
) -> Any | None:
    """Decode manifest JSON, reporting duplicate members as findings.

    Returns a unique sentinel when the text is not valid JSON; the caller then stops,
    because nothing else about the document can be trusted.
    """
    collector = _DuplicateMemberCollector()
    try:
        document = json.loads(raw, object_pairs_hook=collector)
    except (json.JSONDecodeError, ValueError) as exc:
        # JSONDecodeError is a ValueError, and the interpreter raises a plain
        # ValueError for an integer literal too long to convert (the digit
        # limit). Both mean "this text is not a JSON record": report the same
        # structured finding instead of letting a traceback escape the CLI.
        findings.error(
            "invalid-json",
            "<manifest>",
            "{} is not valid JSON: {}".format(source, exc),
        )
        return _JSON_DECODE_FAILED
    if collector.repeats:
        _report_duplicate_members(findings, document, collector.repeats)
    return document


def _report_duplicate_members(
    findings: Findings,
    document: Any,
    repeats: Mapping[int, Mapping[str, int]],
) -> None:
    """Emit one finding per repeated member, at any depth in the document."""
    pending = dict(repeats)
    stack: list[tuple[str, Any]] = [("", document)]
    while stack:
        location, value = stack.pop()
        if _is_mapping(value):
            counted = pending.pop(id(value), None)
            if counted:
                for key in sorted(counted):
                    findings.error(
                        "duplicate-json-member",
                        _join(location, key),
                        "JSON member '{}' appears {} times in the same object; JSON keeps only the "
                        "last value, so the earlier record is silently overwritten - list the "
                        "member once with the value that is meant".format(
                            key, counted[key] + 1
                        ),
                    )
            for key in reversed(list(value)):
                stack.append((_join(location, key), value[key]))
        elif _is_sequence(value):
            for index in reversed(range(len(value))):
                stack.append(("{}[{}]".format(location, index), value[index]))


# ---------------------------------------------------------------------------
# Record reference resolution
# ---------------------------------------------------------------------------


def _check_reference_resolves(
    findings: Findings,
    location: str,
    target: str,
    what: str,
    checker: PathChecker,
    require_readable: bool = False,
) -> bool:
    """Report when a reference to a repository record does not resolve.

    Distinct from the asset-path checks: the reference names a record the
    entry relies on (the authority instrument, the provider terms), not an
    output the entry governs. A missing, non-file or symlinked record is
    reported as ``unresolved-reference`` so the gate is greppable, and it is
    skipped under ``--no-file-checks`` like every other existence check.

    Returns ``True`` when the reference names a real regular file inside the
    root (or when no file checks are run, so nothing was decided here), and
    ``False`` when it was rejected. A caller that *reads* the record - the
    terms register, whose rows a ``#route-id`` anchor is resolved against -
    must use that answer: a rejected path must not be opened after it has
    been refused, and ``require_readable=True`` extends the rejection to a
    record this process cannot read.
    """
    if not checker.file_checks:
        return True
    resolved = checker.resolve(target)
    if resolved is None:
        return True
    linked = _symlinked_component(checker.root, target)
    if linked is not None:
        findings.error(
            "unresolved-reference",
            location,
            "{} '{}' resolves through the symlink '{}'; a record reference must name a real "
            "file inside the checkout, because a symlink can point at a record the entry does "
            "not govern".format(what, target, linked),
        )
        return False
    if not resolved.exists():
        findings.error(
            "unresolved-reference",
            location,
            "{} '{}' does not exist (resolved against {}); the reference must resolve to a "
            "record that is actually in the checkout, not to a path that was never "
            "written".format(what, target, checker.root),
        )
        return False
    if not resolved.is_file():
        findings.error(
            "unresolved-reference",
            location,
            "{} '{}' is not a file; the reference must resolve to a record file".format(
                what, target
            ),
        )
        return False
    if require_readable and not _record_file_is_readable(checker.root, target):
        findings.error(
            "unresolved-reference",
            location,
            "{} '{}' exists but cannot be read (resolved against {}); a record the checker "
            "cannot read does not resolve, because a '#route-id' anchor is resolved against "
            "the register's rows, so an unreadable register names no verifiable "
            "terms".format(what, target, checker.root),
        )
        return False
    return True


def _check_terms_reference(
    findings: Findings,
    location: str,
    reference: str,
    checker: PathChecker,
) -> None:
    """A ``service_terms_ref`` must resolve to the terms register or a snapshot.

    The legal origin of a service-generated asset *is* its provider terms, so
    the reference has to name a real record in one of the two documented
    forms:

    * the register itself, ``provenance/PROVIDER_TERMS.md``, optionally with
      a ``#route-id`` anchor - and a supplied anchor must name a row that
      actually exists in the register (route IDs are matched exactly, case
      included), because a fragment invented by the entry names terms the
      record does not hold;
    * a bounded snapshot, ``provenance/provider_terms/<route-id>/<file>`` -
      the documented layout, so a file written directly under
      ``provenance/provider_terms/`` (no route directory), a route directory
      with no file, or deeper nesting does not match, and the route
      directory must be a real directory in the checkout.

    A string that resolves to nothing - or that names a route that was never
    recorded - lets the asset ship without terms, which is exactly what the
    release rights gate blocks. Resolving a reference is not verifying it:
    a located register row or snapshot is still an OPEN/BLOCKING terms
    question, not a legal determination.
    """
    target = _reference_target(reference)
    fragment = reference.split("#", 1)[1].strip() if "#" in reference else None
    problem = _path_spelling_error(target)
    if problem is not None:
        findings.error(
            "invalid-path",
            location,
            "rights.service_terms_ref {}".format(problem),
        )
        return
    if target == PROVIDER_TERMS_REGISTER:
        _check_terms_register_reference(
            findings, location, reference, target, fragment, checker
        )
        return
    if target.startswith(PROVIDER_TERMS_SNAPSHOT_DIR):
        _check_terms_snapshot_reference(
            findings, location, reference, target, fragment, checker
        )
        return
    findings.error(
        "unresolved-reference",
        location,
        "rights.service_terms_ref '{}' does not point at the provider-terms register "
        "({}, optionally with a '#route-id' anchor) or a bounded route snapshot under "
        "{}<route-id>/; the reference must resolve to the record that holds the applicable "
        "terms".format(
            reference, PROVIDER_TERMS_REGISTER, PROVIDER_TERMS_SNAPSHOT_DIR
        ),
    )


def _check_terms_register_reference(
    findings: Findings,
    location: str,
    reference: str,
    target: str,
    fragment: str | None,
    checker: PathChecker,
) -> None:
    """Resolve a register reference, including its optional route anchor.

    The register holds one row per authoring route, so an anchor is a claim
    about a specific row. The row must exist in the register text, matched
    exactly: an invented fragment (``#missing-route``), a wrongly-cased one
    (``#PI-STEPFUN`` against the row ``pi-stepfun``) and a bare ``#`` that
    names nothing are all rejected. Reading the register is part of
    resolving the reference, so it is skipped under ``--no-file-checks``
    like every other existence check.

    The register is read only after the reference itself resolved to a real,
    readable, non-symlinked regular file inside the root, so a rejected
    register path is refused once and never opened. The check and the read
    remain two steps, so this is not race-free resolution; see
    ``_read_record_text`` for what the read still re-validates.
    """
    if fragment is not None and not fragment:
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' ends in a bare '#' that names no route; the "
            "documented anchor is the route ID of the applicable register row (for example "
            "'{}#pi-stepfun'), so an empty anchor names no terms".format(
                reference, PROVIDER_TERMS_REGISTER
            ),
        )
        return
    register_resolves = _check_reference_resolves(
        findings,
        location,
        target,
        "rights.service_terms_ref",
        checker,
        require_readable=True,
    )
    if fragment is None or not checker.file_checks or checker.root is None:
        return
    if not register_resolves:
        # The register reference was rejected above, so its rows are not read.
        # Reading it anyway would follow the symlink, open the special file or
        # read a record outside the root that the check just refused: a
        # fragment cannot be resolved against a register that does not
        # resolve, and the reference error is already reported.
        return
    routes = _terms_register_route_ids(checker.root)
    if routes is None:
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' names route '{}', but {} could not be read as "
            "text, so no register row can be resolved for it; the '#route-id' anchor must "
            "name a real row in the register".format(reference, fragment, PROVIDER_TERMS_REGISTER),
        )
        return
    if fragment not in routes:
        known = ", ".join(sorted(routes)) if routes else "none"
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' names route '{}', but no row for that route exists "
            "in {} (recorded routes: {}); the '#route-id' anchor must name a real register "
            "row, matched exactly and case included, because a fragment for a row that was "
            "never written names terms the record does not hold".format(
                reference, fragment, PROVIDER_TERMS_REGISTER, known
            ),
        )


def _check_terms_snapshot_reference(
    findings: Findings,
    location: str,
    reference: str,
    target: str,
    fragment: str | None,
    checker: PathChecker,
) -> None:
    """Resolve a bounded snapshot reference in the documented layout.

    The documented form is ``provenance/provider_terms/<route-id>/<file>``:
    a route directory that identifies the authoring route, holding the
    captured terms file. Anything else under ``provenance/provider_terms/``
    - a file with no route directory, a route directory with no file, deeper
    nesting, or a fragment - does not name the documented record and is
    rejected instead of resolved by luck. The route directory must then be a
    real directory in the checkout: a missing one, a plain file in its place
    or a symlink (which can point outside the root) is reported.
    """
    if fragment is not None:
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' carries a '#{}' fragment, but the documented "
            "snapshot form {}<route-id>/<file> has no fragment; the route is the directory "
            "name, so a fragment here is an invented reference to a row that was never "
            "written".format(reference, fragment, PROVIDER_TERMS_SNAPSHOT_DIR),
        )
        return
    rest = target[len(PROVIDER_TERMS_SNAPSHOT_DIR):]
    parts = rest.split("/")
    if len(parts) != 2 or not all(part.strip() for part in parts):
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' does not match the documented snapshot layout "
            "{}<route-id>/<file>; a terms snapshot lives in a per-route directory, so a "
            "file written directly under {} (no route directory), a route directory with no "
            "file, and nesting deeper than <route-id>/<file> are all rejected".format(
                reference, PROVIDER_TERMS_SNAPSHOT_DIR, PROVIDER_TERMS_SNAPSHOT_DIR
            ),
        )
        return
    if not checker.file_checks or checker.root is None:
        return
    route_relative = PROVIDER_TERMS_SNAPSHOT_DIR + parts[0]
    route_dir = checker.root / route_relative
    linked = _symlinked_component(checker.root, route_relative)
    if linked is not None:
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' resolves through the symlink '{}'; the route "
            "directory must be a real directory inside the checkout, because a symlink can "
            "point at a terms directory the entry does not govern".format(reference, linked),
        )
        return
    if not route_dir.exists():
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' names the route directory {}, which does not "
            "exist; a snapshot reference must match {}<route-id>/<file> with a real route "
            "directory".format(reference, route_relative, PROVIDER_TERMS_SNAPSHOT_DIR),
        )
        return
    if not route_dir.is_dir():
        findings.error(
            "unresolved-reference",
            location,
            "rights.service_terms_ref '{}' names the route path {}, which is not a "
            "directory; the route component of {}<route-id>/<file> must be a real route "
            "directory".format(reference, route_relative, PROVIDER_TERMS_SNAPSHOT_DIR),
        )
        return
    _check_reference_resolves(
        findings, location, target, "rights.service_terms_ref", checker
    )


def _check_rights_record_reference(
    findings: Findings,
    location: str,
    reference: str,
    checker: PathChecker,
) -> None:
    """A ``rights_holder_record`` must resolve to a record under ``provenance/``.

    The contract requires rights records to link to ``OWNER_AUTHORITY.md``
    (or a recorded contributor entry) and the applicable
    ``PROVIDER_TERMS.md`` entry, so the reference has to name a real file in
    the provenance register. A path to a file that does not exist is not a
    link to an instrument.
    """
    target = _reference_target(reference)
    problem = _path_spelling_error(target)
    if problem is not None:
        findings.error(
            "invalid-path",
            location,
            "rights.rights_holder_record {}".format(problem),
        )
        return
    if not target.startswith(RIGHTS_RECORD_DIR):
        findings.error(
            "unresolved-reference",
            location,
            "rights.rights_holder_record '{}' does not point at a record under {}; the "
            "contract requires rights records to link to provenance/OWNER_AUTHORITY.md (or a "
            "recorded contributor entry) and the applicable provenance/PROVIDER_TERMS.md "
            "entry".format(reference, RIGHTS_RECORD_DIR),
        )
        return
    _check_reference_resolves(
        findings, location, target, "rights.rights_holder_record", checker
    )


# ---------------------------------------------------------------------------
# Manifest validation
# ---------------------------------------------------------------------------


def validate_manifest(
    manifest_path: Path,
    root: Path | None = None,
    file_checks: bool = True,
    check_hashes: bool = False,
    allow_unknown_keys: bool = False,
) -> Findings:
    """Validate one manifest document and return all findings.

    ``root`` is the project root that manifest-relative paths resolve against.
    It defaults to the manifest's grandparent directory (the manifest lives at
    ``<root>/assets/manifest.json``), computed lexically so a link in the path
    is not resolved before the input guard runs.

    The manifest document itself is an operator-supplied path, so it goes
    through the same guarded read as every record and hash file: components
    below ``root`` must be free of symlinks/junctions, the leaf must be a real
    regular file, and the bytes come from the guarded descriptor - never from
    ``Path.read_bytes()``. A caller-supplied manifest outside ``root`` is
    accepted as a real regular file with a guarded leaf (see
    ``_manifest_components_to_check``). Unreadable, non-file and linked inputs
    are the structured ``unreadable-manifest`` finding (exit 2); invalid UTF-8
    stays ``invalid-encoding`` (exit 1).
    """
    findings = Findings()

    manifest_path = Path(manifest_path)
    absolute_manifest = _absolute_lexical_path(manifest_path)
    if root is None:
        root = absolute_manifest.parent.parent
    root = Path(root)
    if not root.is_dir():
        findings.error(
            "bad-root",
            "<root>",
            "project root directory does not exist: {}".format(root),
        )
        return findings

    payload, problem = _read_manifest_bytes(manifest_path, root)
    if payload is None:
        findings.error(
            "unreadable-manifest",
            "<manifest>",
            "cannot read manifest input {}: {} (the manifest document must be opened "
            "as a real regular file through the guarded descriptor, never followed "
            "as a link)".format(absolute_manifest, problem),
        )
        return findings

    try:
        raw = payload.decode("utf-8")
    except UnicodeDecodeError as exc:
        findings.error(
            "invalid-encoding",
            "<manifest>",
            "{} is not valid UTF-8 ({}); the manifest is a UTF-8 JSON document, so it cannot be "
            "read as a record - re-save it as UTF-8".format(manifest_path, exc),
        )
        return findings

    document = _decode_manifest_document(findings, raw, manifest_path)
    if document is _JSON_DECODE_FAILED:
        return findings

    checker = PathChecker(root, file_checks=file_checks, check_hashes=check_hashes)
    _validate_document(findings, document, checker, allow_unknown_keys)
    return findings


def _validate_document(
    findings: Findings,
    document: Any,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> None:
    if not _is_mapping(document):
        findings.error(
            "not-an-object",
            "<root>",
            "the manifest must be a JSON object at the top level",
        )
        return

    _check_known_keys(
        findings, "", document, MANIFEST_KNOWN_KEYS, allow_unknown_keys, "manifest"
    )
    for key in MANIFEST_REQUIRED_KEYS:
        if key not in document:
            findings.error(
                "missing-required-field",
                key,
                "manifest is missing the required field '{}'".format(key),
            )

    if "manifest_id" in document:
        manifest_id = document["manifest_id"]
        if manifest_id != MANIFEST_ID:
            findings.error(
                "invalid-value",
                "manifest_id",
                "manifest_id must be {!r} (got {!r})".format(MANIFEST_ID, manifest_id),
            )

    if "schema_version" in document:
        schema_version = document["schema_version"]
        if schema_version != SCHEMA_VERSION:
            findings.error(
                "unsupported-schema-version",
                "schema_version",
                "schema_version must be {!r} (got {!r}); a changed record format needs a new "
                "schema version recorded with a decision".format(SCHEMA_VERSION, schema_version),
            )

    status = None
    if "registry_status" in document:
        status = _require_enum(
            findings,
            "registry_status",
            document["registry_status"],
            "registry_status",
            REGISTRY_STATUSES,
        )

    entries: Sequence[Any] = []
    if "assets" in document:
        assets = document["assets"]
        entries = _require_array(findings, "assets", assets, "assets") or []

    # An empty registry and a populated registry are different claims; the
    # status must agree with the entry list.
    if status is not None:
        if status == "empty" and entries:
            findings.error(
                "registry-status-mismatch",
                "assets",
                "registry_status is 'empty' but {} asset entr{} registered; an empty manifest "
                "must not claim content that is not registered".format(
                    len(entries), "y is" if len(entries) == 1 else "ies are"
                ),
            )
        if status == "populated" and not entries:
            findings.error(
                "registry-status-mismatch",
                "assets",
                "registry_status is 'populated' but no asset entries are registered",
            )

    if "notes" in document:
        notes = _require_array(findings, "notes", document["notes"], "notes") or []
        for index, note in enumerate(notes):
            if not _is_string(note) or not note.strip():
                findings.error(
                    "invalid-value",
                    "notes[{}]".format(index),
                    "each note must be a non-empty string",
                )

    for key in ("prepared_utc", "scope"):
        if key in document:
            _require_string(findings, key, document[key], key)

    if "open_items" in document:
        open_items = _require_array(findings, "open_items", document["open_items"], "open_items") or []
        for index, item in enumerate(open_items):
            _require_string(
                findings,
                "open_items[{}]".format(index),
                item,
                "each open item reference",
            )

    # Collect IDs first so cross-entry reference checks can run afterwards.
    entry_ids: list[str] = []
    for index, entry in enumerate(entries):
        location = "assets[{}]".format(index)
        if not _is_mapping(entry):
            findings.error("not-an-object", location, "each asset entry must be a JSON object")
            continue
        entry_id = entry.get("id")
        if _is_string(entry_id) and entry_id.strip():
            entry_ids.append(entry_id)

    seen: dict[str, int] = {}
    for index, entry in enumerate(entries):
        location = "assets[{}]".format(index)
        if not _is_mapping(entry):
            continue
        entry_id = entry.get("id")
        if _is_string(entry_id) and entry_id.strip():
            if entry_id in seen:
                findings.error(
                    "duplicate-id",
                    _join(location, "id"),
                    "duplicate stable asset ID {!r} (first seen at assets[{}]); stable IDs must "
                    "be unique because they survive renaming and regeneration".format(
                        entry_id, seen[entry_id]
                    ),
                )
            else:
                seen[entry_id] = index
        _validate_entry(findings, location, entry, checker, allow_unknown_keys, set(entry_ids))

    # Cross-entry checks: they need the whole registry, not one entry.
    _check_output_ownership(findings, entries)
    _check_dependency_cycles(findings, entries)


def _check_output_ownership(findings: Findings, entries: Sequence[Any]) -> None:
    """Enforce one owner per registered output path.

    An output path is the asset the entry stands for: the file its recipe
    writes and the file its hash identifies. Provenance for that file is the
    entry, so a path registered by two entries has two owners, two lineage
    records and (potentially) two hashes for one file. A reviewer can no
    longer tell which entry governs it, and the lineage cannot be traversed
    as a production dependency order. Every output path therefore needs
    exactly one owning entry, and must be listed once inside it.
    """
    owners: dict[str, str] = {}
    for index, entry in enumerate(entries):
        if not _is_mapping(entry):
            continue
        location = "assets[{}]".format(index)
        identity = entry.get("identity")
        if not _is_mapping(identity):
            continue
        output_paths = identity.get("output_paths")
        if not _is_sequence(output_paths):
            continue
        claimed_here: set[str] = set()
        for position, path in enumerate(output_paths):
            if not _is_string(path) or not path.strip():
                continue
            where = "{}.output_paths[{}]".format(location, position)
            if path in claimed_here:
                findings.error(
                    "duplicate-output-path",
                    where,
                    "output path '{}' is listed twice in {}.identity.output_paths; list each "
                    "output path once so the entry names one file per hash".format(path, location),
                )
                continue
            claimed_here.add(path)
            if path in owners:
                findings.error(
                    "duplicate-output-path",
                    where,
                    "output path '{}' is registered by {} as well (first claimed by {}); each "
                    "output path must have exactly one owning entry, otherwise the provenance, "
                    "lineage and hash of that file are ambiguous and the dependency order "
                    "cannot be traversed".format(path, location, owners[path]),
                )
                continue
            owners[path] = location


def _check_dependency_cycles(findings: Findings, entries: Sequence[Any]) -> None:
    """Reject dependency cycles in ``lineage.depends_on``.

    ``depends_on`` is the production dependency order: an entry may only be
    built once the entries it depends on exist. A cycle (A needs B, B needs A;
    or a longer loop) makes that order impossible, so it is an error. Unknown
    or malformed IDs are reported by the per-entry checks and ignored here.
    """
    order: list[str] = []
    rank: dict[str, int] = {}
    edges: dict[str, set[str]] = {}
    for entry in entries:
        if not _is_mapping(entry):
            continue
        entry_id = entry.get("id")
        if not _is_string(entry_id) or not entry_id.strip() or entry_id in rank:
            # Missing, non-string and duplicate IDs are reported elsewhere; a
            # duplicate ID cannot be given a second node in the graph.
            continue
        rank[entry_id] = len(order)
        order.append(entry_id)
        lineage = entry.get("lineage")
        depends_on = lineage.get("depends_on") if _is_mapping(lineage) else None
        successors: set[str] = set()
        if _is_sequence(depends_on):
            for dependency in depends_on:
                if _is_string(dependency) and dependency.strip():
                    successors.add(dependency)
        edges[entry_id] = successors

    for component in _strongly_connected_components(order, rank, edges):
        members = set(component)
        if len(members) == 1:
            node = component[0]
            if node not in edges.get(node, ()):
                continue  # a lone entry without a self-dependency is not a cycle
        cycle = _cycle_path(rank, edges, members)
        first = cycle[0]
        location = "assets[{}].lineage.depends_on".format(rank[first])
        path = " -> ".join(cycle + [cycle[0]])
        message = (
            "dependency cycle in lineage.depends_on: {}; an asset can only be built once the "
            "entries it depends on exist, so a cyclic dependency order cannot be traversed - "
            "record the upstream dependencies so the graph is acyclic".format(path)
        )
        unlisted = sorted(members.difference(cycle), key=lambda node: rank[node])
        if unlisted:
            message += "; the same cycle also involves {}".format(", ".join(unlisted))
        findings.error("dependency-cycle", location, message)


def _cycle_path(
    rank: Mapping[str, int],
    edges: Mapping[str, set[str]],
    members: set[str],
) -> list[str]:
    """Walk one closed cycle out of a strongly connected component.

    The walk starts at the component member that appears first in the manifest
    and always takes the earliest-registered successor inside the component,
    so the reported path is deterministic.
    """
    start = min(members, key=lambda node: rank[node])
    path = [start]
    current = start
    while True:
        successors = sorted(
            (node for node in edges.get(current, ()) if node in members),
            key=lambda node: rank[node],
        )
        if not successors:
            return path  # unreachable inside a strongly connected component
        successor = successors[0]
        if successor in path:
            return path[path.index(successor):]
        path.append(successor)
        current = successor


def _rank_key(rank: Mapping[str, int]):
    """Deterministic traversal order: manifest order, unknown IDs last."""
    return lambda node: rank.get(node, len(rank))


def _strongly_connected_components(
    order: Sequence[str],
    rank: Mapping[str, int],
    edges: Mapping[str, set[str]],
) -> list[list[str]]:
    """Tarjan's algorithm, iterative so deep chains cannot exhaust the stack.

    Only registered IDs are nodes; dependencies on unregistered IDs are
    reported as dangling references by the per-entry checks. Successors are
    visited in manifest order so the traversal is deterministic.
    """
    index: dict[str, int] = {}
    lowlink: dict[str, int] = {}
    on_stack: set[str] = set()
    stack: list[str] = []
    components: list[list[str]] = []
    counter = 0

    for root in order:
        if root in index:
            continue
        index[root] = lowlink[root] = counter
        counter += 1
        stack.append(root)
        on_stack.add(root)
        work: list[tuple[str, Any]] = [
            (root, iter(sorted(edges.get(root, ()), key=_rank_key(rank))))
        ]
        while work:
            node, successors = work[-1]
            descended = False
            for successor in successors:
                if successor not in index:
                    index[successor] = lowlink[successor] = counter
                    counter += 1
                    stack.append(successor)
                    on_stack.add(successor)
                    work.append(
                        (
                            successor,
                            iter(sorted(edges.get(successor, ()), key=_rank_key(rank))),
                        )
                    )
                    descended = True
                    break
                if successor in on_stack:
                    lowlink[node] = min(lowlink[node], index[successor])
            if descended:
                continue
            work.pop()
            if lowlink[node] == index[node]:
                component: list[str] = []
                while True:
                    member = stack.pop()
                    on_stack.discard(member)
                    component.append(member)
                    if member == node:
                        break
                components.append(component)
            if work:
                parent = work[-1][0]
                lowlink[parent] = min(lowlink[parent], lowlink[node])
    return components


def _validate_entry(
    findings: Findings,
    location: str,
    entry: Mapping[str, Any],
    checker: PathChecker,
    allow_unknown_keys: bool,
    known_ids: set[str],
) -> None:
    _check_known_keys(findings, location, entry, ENTRY_KNOWN_KEYS, allow_unknown_keys, "asset entry")
    for key in ENTRY_REQUIRED_KEYS:
        if key not in entry:
            findings.error(
                "missing-required-field",
                _join(location, key),
                "asset entry is missing the required field '{}'".format(key),
            )

    if "display_name" in entry:
        _require_string(findings, _join(location, "display_name"), entry["display_name"], "display_name")

    if "technical" in entry:
        _validate_technical(findings, _join(location, "technical"), entry["technical"])

    if "id" in entry:
        entry_id = entry["id"]
        if _is_string(entry_id) and entry_id.strip():
            if _is_unknown(entry_id):
                findings.error(
                    "unknown-value",
                    _join(location, "id"),
                    "the stable asset ID cannot be 'unknown'; IDs survive renaming and "
                    "regeneration and must be assigned by the producing task",
                )
            elif not STABLE_ID_RE.match(entry_id):
                findings.error(
                    "invalid-id",
                    _join(location, "id"),
                    "stable asset ID {!r} does not match the project stable_id pattern {}".format(
                        entry_id, STABLE_ID_RE.pattern
                    ),
                )
        else:
            findings.error(
                "missing-required-field",
                _join(location, "id"),
                "the stable asset ID must be a non-empty string",
            )

    if "category" in entry:
        _require_string(findings, _join(location, "category"), entry["category"], "category")

    origin = None
    if "origin" in entry:
        origin = _require_enum(
            findings, _join(location, "origin"), entry["origin"], "origin", ORIGINS
        )

    if "authoring" in entry:
        _validate_authoring(findings, _join(location, "authoring"), entry["authoring"], allow_unknown_keys)

    if "identity" in entry:
        _validate_identity(findings, _join(location, "identity"), entry["identity"], checker, allow_unknown_keys)

    if "hashes" in entry:
        _validate_hashes(
            findings,
            _join(location, "hashes"),
            entry["hashes"],
            entry.get("identity", {}).get("output_paths")
            if _is_mapping(entry.get("identity"))
            else None,
            checker,
            allow_unknown_keys,
        )

    if "generation" in entry:
        _validate_generation(
            findings,
            _join(location, "generation"),
            entry["generation"],
            origin,
            checker,
            allow_unknown_keys,
            known_ids,
        )

    if "reproducibility_class" in entry:
        _require_enum(
            findings,
            _join(location, "reproducibility_class"),
            entry["reproducibility_class"],
            "reproducibility_class",
            REPRODUCIBILITY_CLASSES,
        )

    if "rights" in entry:
        _validate_rights(
            findings,
            _join(location, "rights"),
            entry["rights"],
            origin,
            checker,
            allow_unknown_keys,
        )

    if "review" in entry:
        _validate_review(
            findings, _join(location, "review"), entry["review"], checker, allow_unknown_keys
        )

    if "lineage" in entry:
        _validate_lineage(
            findings,
            _join(location, "lineage"),
            entry["lineage"],
            origin,
            checker,
            allow_unknown_keys,
            known_ids,
        )


def _validate_technical(findings: Findings, location: str, value: Any) -> None:
    """Record the Technical group without verifying it.

    The contract's Technical data (dimensions, triangle/material counts, LODs,
    duration, sample rate/channels, loop settings, model dimensions, as
    applicable) is produced by the pipeline and confirmed by the review
    record, not by this validator: it cannot measure an asset. The group is
    therefore free-form - its members are deliberately not key-checked, so a
    producer may record whatever its category needs - but it must be a JSON
    object, so the group cannot silently swallow a malformed record.
    """
    _require_mapping(findings, location, value, "technical")


def _validate_authoring(
    findings: Findings, location: str, value: Any, allow_unknown_keys: bool
) -> None:
    authoring = _require_mapping(findings, location, value, "authoring")
    if authoring is None:
        return
    _check_known_keys(findings, location, authoring, AUTHORING_KEYS, allow_unknown_keys, "authoring")
    for key in AUTHORING_KEYS:
        if key in authoring and authoring[key] is not None:
            _require_string(
                findings,
                _join(location, key),
                authoring[key],
                "authoring.{}".format(key),
                allow_unknown=True,
            )


def _validate_identity(
    findings: Findings,
    location: str,
    value: Any,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> None:
    identity = _require_mapping(findings, location, value, "identity")
    if identity is None:
        return
    _check_known_keys(findings, location, identity, IDENTITY_KEYS, allow_unknown_keys, "identity")
    for key in ("source_paths", "output_paths"):
        if key not in identity:
            findings.error(
                "missing-required-field",
                _join(location, key),
                "identity is missing the required field '{}'".format(key),
            )
            continue
        paths = _require_array(
            findings, _join(location, key), identity[key], "identity.{}".format(key), min_items=1
        )
        if paths is None:
            continue
        for index, path in enumerate(paths):
            checker.check(findings, "{}.{}[{}]".format(location, key, index), path, "identity.{}".format(key))

    # Schema/revision of the asset's own format definition. Recorded, not
    # verified: the project has no per-asset schema files yet, so the field
    # carries the producer's declaration for reviewers to check.
    for key in ("schema", "revision"):
        if key in identity:
            _require_string(
                findings, _join(location, key), identity[key], "identity.{}".format(key)
            )


def _validate_hashes(
    findings: Findings,
    location: str,
    value: Any,
    output_paths: Any,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> None:
    hashes = _require_mapping(findings, location, value, "hashes")
    if hashes is None:
        return
    if _is_sequence(output_paths):
        outputs = [p for p in output_paths if _is_string(p) and p.strip()]
        for path in outputs:
            if path not in hashes:
                findings.error(
                    "missing-hash",
                    location,
                    "no SHA-256 recorded for output path '{}'; every shipped output path needs a "
                    "hash".format(path),
                )
        for path in hashes:
            if path not in outputs:
                findings.error(
                    "unknown-hash",
                    _join(location, path),
                    "a hash is recorded for '{}' but that path is not listed in "
                    "identity.output_paths".format(path),
                )
    for path, digest in hashes.items():
        where = _join(location, path)
        if not _is_string(digest) or not SHA256_RE.match(digest):
            findings.error(
                "invalid-hash",
                where,
                "hash for '{}' must look like 'sha256:<64 lowercase hex>' (got {!r})".format(
                    path, digest
                ),
            )
            continue
        if checker.check_hashes:
            if _path_spelling_error(path) is not None:
                # The key is unchecked by identity when output_paths is
                # malformed, so it is validated here before anything is
                # resolved and hashed.
                findings.error(
                    "invalid-path",
                    where,
                    "hashes key {}; --check-hashes only hashes clean, project-relative paths "
                    "inside the root".format(_path_spelling_error(path)),
                )
                continue
            actual = checker.digest(path)
            if actual is None:
                findings.error(
                    "missing-file",
                    where,
                    "cannot hash '{}' with --check-hashes: the file is missing, unreadable, a "
                    "symlink or outside the root".format(path),
                )
            elif "sha256:" + actual != digest:
                findings.error(
                    "hash-mismatch",
                    where,
                    "recorded hash for '{}' is sha256:{} but the file hashes to sha256:{}".format(
                        path, digest[len("sha256:"):], actual
                    ),
                )


def _validate_generation(
    findings: Findings,
    location: str,
    value: Any,
    origin: str | None,
    checker: PathChecker,
    allow_unknown_keys: bool,
    known_ids: set[str],
) -> None:
    generation = _require_mapping(findings, location, value, "generation")
    if generation is None:
        return
    _check_known_keys(findings, location, generation, GENERATION_KEYS, allow_unknown_keys, "generation")

    if "generator" in generation:
        _require_string(
            findings,
            _join(location, "generator"),
            generation["generator"],
            "generation.generator",
            allow_unknown=False,
        )
    else:
        findings.error(
            "missing-required-field",
            _join(location, "generator"),
            "generation is missing the required field 'generator'",
        )

    if "generator_version" in generation:
        _require_string(
            findings,
            _join(location, "generator_version"),
            generation["generator_version"],
            "generation.generator_version",
        )

    first_party = origin != "external_cc0"
    for key in ("recipe_path", "regeneration_command"):
        if key not in generation:
            if first_party:
                findings.error(
                    "missing-required-field",
                    _join(location, key),
                    "generation is missing the required field '{}' for a first-party generated "
                    "asset; the release rights gate blocks missing source recipes and "
                    "regeneration commands".format(key),
                )
            continue
        if key == "recipe_path":
            checker.check(findings, _join(location, key), generation[key], "generation.recipe_path")
        else:
            _require_string(
                findings,
                _join(location, key),
                generation[key],
                "generation.regeneration_command",
                allow_unknown=False,
            )

    if "seed" in generation and generation["seed"] is not None:
        seed = generation["seed"]
        # bool is a subclass of int in Python, so True would otherwise pass as
        # the integer 1 and record a regeneration seed that was never given.
        if isinstance(seed, bool) or not (_is_string(seed) or isinstance(seed, int)):
            findings.error(
                "invalid-value",
                _join(location, "seed"),
                "generation.seed must be a string, an integer or null (got {!r}); a boolean is "
                "not a seed".format(seed),
            )

    if "input_asset_ids" in generation:
        inputs = _require_array(
            findings,
            _join(location, "input_asset_ids"),
            generation["input_asset_ids"],
            "generation.input_asset_ids",
        )
        if inputs is not None:
            for index, asset_id in enumerate(inputs):
                where = "{}.input_asset_ids[{}]".format(location, index)
                if not _is_string(asset_id) or not asset_id.strip():
                    findings.error(
                        "invalid-value",
                        where,
                        "each input asset ID must be a non-empty string",
                    )
                elif asset_id not in known_ids:
                    findings.error(
                        "dangling-reference",
                        where,
                        "input asset ID '{}' is not registered in this manifest".format(asset_id),
                    )

    if "tool_versions" in generation:
        tools = _require_mapping(
            findings, _join(location, "tool_versions"), generation["tool_versions"], "generation.tool_versions"
        )
        if tools is not None:
            for name, version in tools.items():
                _require_string(
                    findings,
                    "{}.tool_versions.{}".format(location, name),
                    version,
                    "generation.tool_versions.{}".format(name),
                )


def _validate_rights(
    findings: Findings,
    location: str,
    value: Any,
    origin: str | None,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> None:
    rights = _require_mapping(findings, location, value, "rights")
    if rights is None:
        return
    _check_known_keys(findings, location, rights, RIGHTS_KEYS, allow_unknown_keys, "rights")

    for key in ("license_spdx", "rights_holder_record"):
        if key not in rights:
            findings.error(
                "missing-required-field",
                _join(location, key),
                "rights is missing the required field '{}'".format(key),
            )

    license_spdx = None
    if "license_spdx" in rights:
        license_spdx = _require_string(
            findings, _join(location, "license_spdx"), rights["license_spdx"], "rights.license_spdx"
        )
        if license_spdx is not None and _is_unknown(license_spdx):
            findings.error(
                "unknown-legal-origin",
                _join(location, "license_spdx"),
                "unknown legal origin blocks shipping: record the exact license/SPDX identifier or "
                "resolve the rights question before this asset can ship "
                "(provenance/OPEN_ITEMS.md tracks the open authority/terms items)",
            )
        elif license_spdx is not None:
            if origin == "external_cc0":
                if license_spdx not in EXTERNAL_LICENSES:
                    findings.error(
                        "disallowed-license",
                        _join(location, "license_spdx"),
                        "external creative input must be verified item-level CC0-1.0 (got {!r}); "
                        "the asset policy accepts no other external license".format(license_spdx),
                    )
            elif license_spdx not in FIRST_PARTY_LICENSES:
                findings.error(
                    "disallowed-license",
                    _join(location, "license_spdx"),
                    "first-party creative material must be CC0-1.0 (got {!r}); this manifest "
                    "covers creative assets and model artifacts, and Unlicense - the project "
                    "dedication for code, tools, tests, schemas and text definitions - is not "
                    "a creative-asset dedication, so an entry claiming it claims the wrong "
                    "license for what it registers".format(license_spdx),
                )

    if "rights_holder_record" in rights:
        holder = _require_string(
            findings,
            _join(location, "rights_holder_record"),
            rights["rights_holder_record"],
            "rights.rights_holder_record",
        )
        if holder is not None and _is_unknown(holder):
            findings.error(
                "unknown-legal-origin",
                _join(location, "rights_holder_record"),
                "the rights holder/contributor record is unknown; rights records must link to the "
                "owner/contributor authority instrument or a recorded contributor entry "
                "(open item OI-01)",
            )
        elif holder is not None:
            _check_rights_record_reference(
                findings, _join(location, "rights_holder_record"), holder, checker
            )

    if "rights_basis" in rights:
        _require_string(
            findings, _join(location, "rights_basis"), rights["rights_basis"], "rights.rights_basis"
        )

    if "service_terms_ref" in rights and rights["service_terms_ref"] is not None:
        terms = _require_string(
            findings,
            _join(location, "service_terms_ref"),
            rights["service_terms_ref"],
            "rights.service_terms_ref",
        )
        if origin == "service_generated" and terms is not None:
            if _is_unknown(terms):
                findings.error(
                    "unknown-legal-origin",
                    _join(location, "service_terms_ref"),
                    "a service-generated asset must reference the applicable provider/service terms "
                    "entry in provenance/PROVIDER_TERMS.md; unknown or incompatible terms block "
                    "inclusion",
                )
            elif terms.strip().lower() in PLACEHOLDER_TERMS_REFS:
                findings.error(
                    "unknown-legal-origin",
                    _join(location, "service_terms_ref"),
                    "rights.service_terms_ref is the placeholder '{}'; a service-generated asset's "
                    "legal origin *is* its provider terms, so the reference must name the "
                    "applicable terms record, not a placeholder (the first-party 'not_applicable' "
                    "sentinel is only valid for entries no service produced)".format(terms),
                )
            else:
                _check_terms_reference(
                    findings, _join(location, "service_terms_ref"), terms, checker
                )
    if origin == "service_generated" and (
        "service_terms_ref" not in rights or rights["service_terms_ref"] is None
    ):
        # The legal origin of a service-generated asset *is* its provider
        # terms. Omitting the field (or recording null) hides exactly the fact
        # the release rights gate needs, so it is required for this origin
        # rather than merely checked when present.
        findings.error(
            "missing-required-field",
            _join(location, "service_terms_ref"),
            "a service_generated entry must reference the applicable provider/service terms "
            "entry in provenance/PROVIDER_TERMS.md; omitting the reference, or recording it as "
            "null, leaves the asset's legal origin unrecorded and blocks inclusion",
        )

    if origin == "external_cc0":
        upstream_value = rights.get("upstream")
        if "upstream" not in rights or upstream_value is None:
            findings.error(
                "missing-required-field",
                _join(location, "upstream"),
                "an external_cc0 entry must record rights.upstream with the item-level CC0 "
                "evidence (url, date, evidence); omitting it, or recording it as null, leaves the "
                "external material's origin unverifiable and blocks inclusion",
            )
        else:
            upstream = _require_mapping(
                findings, _join(location, "upstream"), upstream_value, "rights.upstream"
            )
            if upstream is not None:
                for key in ("url", "date", "evidence"):
                    if key not in upstream or _is_unknown(upstream.get(key)):
                        findings.error(
                            "missing-required-field",
                            "{}.upstream.{}".format(location, key),
                            "external creative input must record upstream '{}' as item-level CC0 "
                            "evidence".format(key),
                        )
    elif "upstream" in rights and rights["upstream"] is not None:
        _require_mapping(
            findings, _join(location, "upstream"), rights["upstream"], "rights.upstream"
        )


def _calendar_date(text: str) -> datetime.date | None:
    try:
        return datetime.date.fromisoformat(text)
    except ValueError:
        return None


def _validate_release_basis(
    findings: Findings,
    location: str,
    value: Any,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> bool:
    """Validate ``review.release_basis``; return True only for a complete record.

    A release basis is the owner's dated acceptance of the asset for release.
    Every field is required and none may be ``unknown``: an owner approval
    that cannot be traced to its record is not an approval. ``record`` must be
    a file under ``docs/evidence/`` or ``provenance/`` that exists in the
    checkout. The validator cannot judge whether the record says what the
    entry claims; reviewers compare ``statement`` with the record.
    """
    basis = _require_mapping(findings, location, value, "review.release_basis")
    if basis is None:
        return False
    _check_known_keys(
        findings, location, basis, RELEASE_BASIS_KEYS, allow_unknown_keys, "review.release_basis"
    )
    complete = True
    if "kind" not in basis:
        findings.error(
            "missing-required-field",
            _join(location, "kind"),
            "review.release_basis is missing the required field 'kind'",
        )
        complete = False
    elif _require_enum(
        findings, _join(location, "kind"), basis["kind"], "review.release_basis.kind",
        RELEASE_BASIS_KINDS,
    ) is None:
        complete = False
    for key in ("date", "record", "statement", "scope"):
        if key not in basis:
            findings.error(
                "missing-required-field",
                _join(location, key),
                "review.release_basis is missing the required field '{}'".format(key),
            )
            complete = False
            continue
        if _require_string(
            findings, _join(location, key), basis[key], "review.release_basis.{}".format(key),
            allow_unknown=False,
        ) is None:
            complete = False
    date = basis.get("date")
    if _is_string(date) and date.strip() and not _is_unknown(date):
        if not ISO_DATE_RE.match(date) or _calendar_date(date) is None:
            findings.error(
                "invalid-value",
                _join(location, "date"),
                "review.release_basis.date must be a real YYYY-MM-DD calendar date "
                "(got {!r})".format(date),
            )
            complete = False
    record = basis.get("record")
    if _is_string(record) and record.strip() and not _is_unknown(record):
        if not record.startswith(RELEASE_BASIS_RECORD_DIRS):
            findings.error(
                "unresolved-reference",
                _join(location, "record"),
                "review.release_basis.record '{}' must name a decision record under {}".format(
                    record, " or ".join(RELEASE_BASIS_RECORD_DIRS)
                ),
            )
            complete = False
        else:
            before = len(findings.errors)
            checker.check(findings, _join(location, "record"), record, "review.release_basis.record")
            if len(findings.errors) != before:
                complete = False
    return complete


def _validate_review(
    findings: Findings,
    location: str,
    value: Any,
    checker: PathChecker,
    allow_unknown_keys: bool,
) -> None:
    review = _require_mapping(findings, location, value, "review")
    if review is None:
        return
    _check_known_keys(findings, location, review, REVIEW_KEYS, allow_unknown_keys, "review")

    status = None
    if "status" in review:
        status = _require_enum(
            findings, _join(location, "status"), review["status"], "review.status", REVIEW_STATUSES
        )
    else:
        findings.error(
            "missing-required-field",
            _join(location, "status"),
            "review is missing the required field 'status'",
        )

    if "reviewer" in review:
        _require_string(findings, _join(location, "reviewer"), review["reviewer"], "review.reviewer")
    else:
        findings.error(
            "missing-required-field",
            _join(location, "reviewer"),
            "review is missing the required field 'reviewer'",
        )

    if "limitations" in review:
        limitations = _require_array(
            findings, _join(location, "limitations"), review["limitations"], "review.limitations"
        )
        if limitations is not None:
            for index, item in enumerate(limitations):
                if not _is_string(item) or not item.strip():
                    findings.error(
                        "invalid-value",
                        "{}.limitations[{}]".format(location, index),
                        "each review limitation must be a non-empty string",
                    )
    else:
        findings.error(
            "missing-required-field",
            _join(location, "limitations"),
            "review is missing the required field 'limitations'",
        )

    release_inclusion = None
    if "release_inclusion" in review:
        release_inclusion = _require_bool(
            findings,
            _join(location, "release_inclusion"),
            review["release_inclusion"],
            "review.release_inclusion",
        )
    else:
        findings.error(
            "missing-required-field",
            _join(location, "release_inclusion"),
            "review is missing the required field 'release_inclusion'",
        )

    owner_basis = False
    if "release_basis" in review:
        owner_basis = _validate_release_basis(
            findings, _join(location, "release_basis"), review["release_basis"], checker,
            allow_unknown_keys,
        )

    if status is not None and release_inclusion is not None:
        if release_inclusion and status != "approved" and not owner_basis:
            findings.error(
                "unapproved-release",
                _join(location, "release_inclusion"),
                "release_inclusion is true but review.status is {!r} and no complete owner "
                "approval is recorded in review.release_basis; only approved outputs or outputs "
                "the owner approved for release may be marked for release".format(status),
            )
        if status == "rejected" and release_inclusion:
            findings.error(
                "unapproved-release",
                _join(location, "release_inclusion"),
                "review.status is 'rejected' but release_inclusion is true",
            )

    for key in ("approval_revision", "technical_check", "perceptual_review"):
        if key in review:
            _require_string(
                findings, _join(location, key), review[key], "review.{}".format(key)
            )
    # An approved or release-included entry is a shipping claim, and the
    # release rights gate blocks "unapproved outputs". "unknown" records the
    # absence of a fact, so an approval whose reviewer, approval revision or
    # technical check is unknown is not an approval record at all; a capable
    # reviewer's actual record is required (docs/BENCHMARKS.md). A pending
    # entry may still carry unknowns while its review is open.
    #
    # A complete owner release basis is the one exception for a pending entry:
    # the owner accepted the asset without a review, so the review record
    # legitimately stays open (reviewer and approval revision unknown). It
    # must still say what review did or did not happen: perceptual_review is
    # required as a non-empty statement, for example "not performed".
    shipping = status == "approved" or (release_inclusion is True and not owner_basis)
    if release_inclusion is True and owner_basis and status != "approved":
        if "perceptual_review" not in review or review["perceptual_review"] is None:
            findings.error(
                "missing-required-field",
                _join(location, "perceptual_review"),
                "an entry released on an owner approval must still record "
                "review.perceptual_review, stating which visual/audio/model review was or was "
                "not performed; the owner approval is not that review",
            )
    if shipping:
        if _is_unknown(review.get("reviewer")):
            findings.error(
                "unknown-value",
                _join(location, "reviewer"),
                "review.reviewer is 'unknown' on an approved or release-included entry; record "
                "the actual reviewer (a capable independent agent or a human) that approved "
                "this revision",
            )
        for key in ("approval_revision", "technical_check"):
            value = review.get(key)
            what = {
                "approval_revision": "the revision this approval applies to",
                "technical_check": "the actual technical check result",
            }[key]
            if key not in review or value is None:
                findings.error(
                    "missing-required-field",
                    _join(location, key),
                    "an approved or release-included entry must record review.{}; the release "
                    "rights gate blocks unapproved outputs, and an approval without its revision "
                    "and technical check cannot be reviewed".format(key),
                )
            elif _is_unknown(value):
                findings.error(
                    "unknown-value",
                    _join(location, key),
                    "review.{} is 'unknown' on an approved or release-included entry; record {}, "
                    "or keep the entry pending".format(key, what),
                )

        # The contract's Review group requires the visual/audio/model review
        # alongside the technical check. An approval or release claim whose
        # perceptual review is missing or 'unknown' is not a complete review
        # record; a pending entry may still carry the unknown while its
        # review is open.
        if "perceptual_review" not in review or review["perceptual_review"] is None:
            findings.error(
                "missing-required-field",
                _join(location, "perceptual_review"),
                "an approved or release-included entry must record review.perceptual_review "
                "(the contract's Review group requires the visual/audio/model review); record "
                "the result, or 'not applicable' with the reason, or keep the entry pending",
            )
        elif _is_unknown(review.get("perceptual_review")):
            findings.error(
                "unknown-value",
                _join(location, "perceptual_review"),
                "review.perceptual_review is 'unknown' on an approved or release-included entry; "
                "record the visual/audio/model review result (or 'not applicable' with the "
                "reason), or keep the entry pending",
            )


def _validate_lineage(
    findings: Findings,
    location: str,
    value: Any,
    origin: str | None,
    checker: PathChecker,
    allow_unknown_keys: bool,
    known_ids: set[str],
) -> None:
    lineage = _require_mapping(findings, location, value, "lineage")
    if lineage is None:
        return
    _check_known_keys(findings, location, lineage, LINEAGE_KEYS, allow_unknown_keys, "lineage")

    if "upstream_inputs" not in lineage:
        findings.error(
            "missing-required-field",
            _join(location, "upstream_inputs"),
            "lineage is missing the required field 'upstream_inputs'; record [] when the asset "
            "has no upstream inputs",
        )
    else:
        inputs = _require_array(
            findings,
            _join(location, "upstream_inputs"),
            lineage["upstream_inputs"],
            "lineage.upstream_inputs",
        )
        if inputs is not None:
            if origin == "external_cc0" and not inputs:
                # An external asset's evidence trail *is* its upstream inputs:
                # an empty list leaves the CC0 material it derives from
                # unrecorded, so the origin cannot be verified.
                findings.error(
                    "missing-required-field",
                    _join(location, "upstream_inputs"),
                    "an external_cc0 entry must record at least one upstream input with its "
                    "license and item-level CC0 evidence; an empty list leaves the external "
                    "material's lineage unverifiable",
                )
            for index, item in enumerate(inputs):
                _validate_upstream_input(
                    findings,
                    "{}.upstream_inputs[{}]".format(location, index),
                    item,
                    origin,
                    checker,
                    allow_unknown_keys,
                    known_ids,
                )

    for key in ("modifications", "superseded_outputs"):
        if key in lineage:
            items = _require_array(
                findings, _join(location, key), lineage[key], "lineage.{}".format(key)
            )
            if items is not None:
                for index, item in enumerate(items):
                    if not _is_string(item) or not item.strip():
                        findings.error(
                            "invalid-value",
                            "{}.{}[{}]".format(location, key, index),
                            "each {} entry must be a non-empty string".format(key),
                        )

    if "depends_on" in lineage:
        deps = _require_array(
            findings, _join(location, "depends_on"), lineage["depends_on"], "lineage.depends_on"
        )
        if deps is not None:
            for index, asset_id in enumerate(deps):
                where = "{}.depends_on[{}]".format(location, index)
                if not _is_string(asset_id) or not asset_id.strip():
                    findings.error(
                        "invalid-value",
                        where,
                        "each dependency asset ID must be a non-empty string",
                    )
                elif asset_id not in known_ids:
                    findings.error(
                        "dangling-reference",
                        where,
                        "dependency asset ID '{}' is not registered in this manifest".format(asset_id),
                    )


def _validate_upstream_input(
    findings: Findings,
    location: str,
    value: Any,
    origin: str | None,
    checker: PathChecker,
    allow_unknown_keys: bool,
    known_ids: set[str],
) -> None:
    item = _require_mapping(findings, location, value, "upstream input")
    if item is None:
        return
    _check_known_keys(
        findings, location, item, UPSTREAM_INPUT_KEYS, allow_unknown_keys, "upstream input"
    )

    asset_id = item.get("asset_id")
    path = item.get("path")
    if not ((_is_string(asset_id) and asset_id.strip()) or (_is_string(path) and path.strip())):
        findings.error(
            "missing-required-field",
            location,
            "each upstream input needs either an asset_id or a path",
        )
    if _is_string(asset_id) and asset_id.strip() and asset_id not in known_ids:
        findings.error(
            "dangling-reference",
            _join(location, "asset_id"),
            "upstream asset ID '{}' is not registered in this manifest".format(asset_id),
        )
    if _is_string(path) and path.strip():
        checker.check(findings, _join(location, "path"), path, "upstream input path")

    if origin == "external_cc0":
        for key in ("license", "evidence"):
            field = item.get(key)
            if not _is_string(field) or not field.strip() or _is_unknown(field):
                findings.error(
                    "missing-required-field",
                    _join(location, key),
                    "external creative input must record the upstream '{}' with item-level CC0 "
                    "evidence".format(key),
                )

    if "note" in item:
        _require_string(findings, _join(location, "note"), item["note"], "upstream input note")


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="validate_manifest.py",
        description=(
            "Validate a Roadstorm Racer! asset manifest (assets/manifest.json) for the "
            "essential provenance and lineage metadata required by "
            "provenance/MANIFEST_CONTRACT.md and the release rights gate in "
            "docs/ASSET_PRODUCTION.md."
        ),
    )
    parser.add_argument(
        "manifest",
        help="path to the manifest JSON file (default: assets/manifest.json in the project root)",
        nargs="?",
        default=None,
    )
    parser.add_argument(
        "--root",
        default=None,
        help="project root that manifest-relative paths resolve against (default: the parent of "
        "the manifest's directory)",
    )
    parser.add_argument(
        "--no-file-checks",
        action="store_true",
        help="do not check that referenced paths exist (structure-only validation)",
    )
    parser.add_argument(
        "--check-hashes",
        action="store_true",
        help="hash every referenced output file and compare it with the recorded SHA-256",
    )
    parser.add_argument(
        "--allow-unknown-keys",
        action="store_true",
        help="report unrecognized fields as warnings instead of errors",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="print findings as a JSON object instead of text lines",
    )
    parser.add_argument(
        "--quiet",
        action="store_true",
        help="print only the final summary line",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    manifest_arg = args.manifest
    if manifest_arg is None:
        root_guess = Path(args.root) if args.root else Path.cwd()
        manifest_arg = root_guess / "assets" / "manifest.json"
    manifest_path = Path(manifest_arg)

    if args.root:
        root = Path(args.root)
    else:
        # Derived lexically by validate_manifest from the manifest's own
        # location, so a link in that path is refused rather than resolved.
        root = None

    if not manifest_path.is_file():
        print("[error] manifest file not found: {}".format(manifest_path), file=sys.stderr)
        print("usage: validate_manifest.py [--root <dir>] <manifest.json>", file=sys.stderr)
        return 2

    findings = validate_manifest(
        manifest_path,
        root=root,
        file_checks=not args.no_file_checks,
        check_hashes=args.check_hashes,
        allow_unknown_keys=args.allow_unknown_keys,
    )

    # Exit-code contract (README.md): 2 is for a manifest that could not be
    # read, or a wrong command line - a missing/unreadable file, a nonexistent
    # --root, or bytes that are not JSON at all. A document that decodes but
    # breaks the contract (including invalid UTF-8) is a content defect: 1.
    unreadable = any(f.code in READ_FAILURE_CODES for f in findings.errors)
    display_root = (
        Path(root)
        if root is not None
        else _absolute_lexical_path(manifest_path).parent.parent
    )

    if args.as_json:
        payload = {
            "manifest": str(manifest_path),
            "root": str(display_root),
            "errors": [f.as_dict() for f in findings.errors],
            "warnings": [f.as_dict() for f in findings.warnings],
            "result": "pass" if findings.ok else "fail",
        }
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        if not args.quiet:
            print("manifest: {}".format(manifest_path))
            print("root:     {}".format(display_root))
            for finding in findings:
                print(finding.render())
            print("")
        if findings.ok:
            print(
                "asset manifest validation: PASS ({} error(s), {} warning(s))".format(
                    len(findings.errors), len(findings.warnings)
                )
            )
        else:
            print(
                "asset manifest validation: FAIL ({} error(s), {} warning(s))".format(
                    len(findings.errors), len(findings.warnings)
                )
            )

    if unreadable:
        if not args.as_json and not args.quiet:
            print(
                "the manifest could not be read as a JSON record: {}".format(manifest_path),
                file=sys.stderr,
            )
        return 2
    return 0 if findings.ok else 1


if __name__ == "__main__":  # pragma: no cover - CLI entry point
    sys.exit(main())
