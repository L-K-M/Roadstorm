#!/usr/bin/env python3
"""Roadstorm Racer! car handling source-recipe checker (contracts 1.0.0/1.1.0).

Ownership: tools/car_recipe_schema/** and fixtures/car_recipe/** (M0.2
versioned handling-source contract job). Standard library only.

This module is the executable form of the two source-recipe contracts:

* ``schemas/handling_config.schema.json`` (``schema_version`` ``1.0.0``), and
* ``schemas/handling_config_v1_1.schema.json`` (``schema_version`` ``1.1.0``).

It validates a complete recipe document: required members, closed objects,
types, ranges, the null/``unknowns`` honesty rule in both directions, strict
JSON parsing (duplicate members and ``Infinity``/``NaN`` literals rejected),
and the canonical ``content_hash``. For ``1.1.0`` it additionally enforces
the five added motor inputs and their cross-field rule, and accepts the
optional J25 friction group: ``handling.lateral_grip`` and
``handling.drift.rotation`` are optional as a pair, their closed nested
shapes and numeric bounds are validated exactly as
``schemas/handling_config_v1_1.schema.json`` and the typed friction model
declare them, and motor-ready mode refuses a half group just as the
committed mapper does. A ``1.0.0`` recipe carrying either new member is
still rejected by its closed shape.

Version dispatch is exact: ``1.0.0`` and ``1.1.0`` are accepted, anything else
is refused. There is no migration between versions.

Modes:

* ``schema`` checks historical schema validity only. A valid ``1.0.0`` recipe
  passes even though it cannot supply the five motor inputs.
* ``motor-ready`` (default) additionally refuses a recipe whose required motor
  inputs are missing, ``null`` or listed in ``unknowns``, naming their dotted
  paths; refuses a version ``1.1.0`` recipe that supplies only one of the two
  optional friction-group objects (the committed mapper refuses such a half
  group, so a baker would too); requires a version ``1.1.0`` recipe's authored
  ``provenance.source_contract`` to be exactly the versioned contract token
  ``roadstorm.handling_config.1.1.0``, so the future bake manifest's claim
  agrees with the accepted source; and runs the two typed-resource preflight
  checks a baker will make (revision triplet and derived handling identity).
  A ``1.0.0`` recipe is always refused here.

Number handling
---------------

The source decimal to binary64 boundary is defined once, here:

* JSON numbers with a fraction or exponent are parsed as ``decimal.Decimal``,
  so the authored literal survives into validation. Integer literals stay
  Python ``int``.
* Every declared bound is compared against the *exact* decimal value, never
  against a pre-rounded float. ``reverse_trigger_speed_m_s`` of
  ``1.00000000000000001`` is therefore above the maximum of ``1`` even though
  it would round to ``1.0``.
* A literal is refused with a path-level finding when it has no binary64
  representation the source text can be recovered from: out of range
  (``non-finite-number``, for example ``1e999`` or a 400-digit integer) or not
  exactly recoverable (``number-not-representable``). Decimals must be
  round-trip stable (for example ``1.00000000000000001`` or the underflowing
  ``1e-400``); integers must convert back exactly, so an in-range but
  precision-losing integer such as the 309-digit ``10**308`` is refused even
  though ``float(10**308)`` is finite. ``2**300`` is exactly representable and
  accepted.
* ``to_binary64`` is the single place where a parsed decimal becomes a Python
  ``float``. The canonical hash is taken over that converted document, so
  ``30`` and ``30.0`` stay distinct (integer versus floating syntax) while
  ``100.0`` and ``1e2`` agree.
* ``canonical_json`` never emits ``NaN`` or ``Infinity``: it raises
  ``CanonicalizationError`` instead.

Null and unknowns policy
------------------------

A ``null`` in a closed physical subtree must be paired with an ``unknowns``
entry at exactly its dotted path (a declared ancestor path may cover its own
children). The open ``presentation`` subtree is exempt: it is purely cosmetic,
``additionalProperties: true``, and its keys may contain dots or hyphens. Its
nulls are therefore never collected and never require an ``unknowns`` entry.
Keys that are not plain ``[a-z_][a-z0-9_]*`` segments are written as bracketed
quoted segments (``presentation["paint.color"]``) when a path is collected, so
a literal dotted key can never be mistaken for a nested member and an
``unknowns`` path can never falsely explain it.

Deliberate limitations (documented in README.md):

* Standard library only. It does not run the engine, execute a recipe or check
  physics outcomes; those are later motor and benchmark gates.
* It implements the recipe contracts in plain Python, not the full JSON Schema
  draft 2020-12 vocabulary. The schema documents remain the text contracts.
  Finiteness, the null/``unknowns`` pairing and the reverse cross-field rule
  are semantic checks the schema cannot fully express.
* It cannot make unknown facts known. Missing or null values are reported,
  never filled in and never guessed.
* Documents nest at most ``MAX_NESTING_DEPTH`` containers. Deeper input is
  refused with a ``nesting-too-deep`` finding before any recursive traversal or
  canonicalization runs, so a hostile file cannot exhaust the interpreter
  stack. Parse-time ``decimal`` and recursion failures become findings too.
* ``unknowns`` paths are matched as whole strings and their array indices are
  digit-bounded and range-checked before conversion, so a malformed path is
  reported instead of raising.

Usage as a library::

    from validate_car_recipe import validate_recipe_file, validate_recipe_document

Exit codes for the CLI wrapper: 0 = no errors, 1 = validation/content errors,
2 = a path could not be read or the command line was wrong.

Original project code under the Unlicense.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sys
from decimal import Decimal
from pathlib import Path
from typing import Any, Mapping, Sequence

# ---------------------------------------------------------------------------
# Contract constants
# ---------------------------------------------------------------------------

SUPPORTED_VERSIONS = ("1.0.0", "1.1.0")
DEFAULT_MODE = "motor-ready"
MODES = ("schema", "motor-ready")

# The versioned provenance token a motor-ready 1.1.0 recipe must carry. A bake
# manifest records this token for the schema it validated against, so the
# checker refuses a source whose authored provenance contradicts it. The rule
# is deliberately 1.1.0-only: 1.0.0 can never pass motor-ready because its
# five motor inputs are absent, and schema mode keeps the historical optional
# design/benchmark-document meaning.
MOTOR_READY_SOURCE_CONTRACTS = {"1.1.0": "roadstorm.handling_config.1.1.0"}

# Maximum JSON container nesting accepted by the checker. Parsing, traversal,
# canonicalization and hashing all stop at this depth so a pathological file is
# refused instead of exhausting the interpreter stack.
MAX_NESTING_DEPTH = 200

RECIPE_SCHEMA_V1_0_0 = "handling_config.schema.json"
RECIPE_SCHEMA_V1_1_0 = "handling_config_v1_1.schema.json"
MAX_AERODYNAMIC_DRAG_PER_M = 0.002

# Reused verbatim from schemas/common.schema.json.
STABLE_ID_RE = re.compile(r"^[a-z][a-z0-9_]*(?:\.[a-z0-9_-]+)*$")
CONTENT_HASH_RE = re.compile(r"^sha256:[0-9a-f]{64}$")
REVISION_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
# Same grammar as DefinitionIdentity.DEFINITION_ID_PATTERN. It is applied as a
# whole-string match because the typed resource refuses a value that the
# JSON-Schema-style match above would accept, such as a trailing line feed.
DEFINITION_ID_RE = re.compile(r"^[a-z][a-z0-9_]*(?:\.[a-z0-9_-]+)*$")
UNKNOWN_PATH_RE = re.compile(
    r"[a-z_][a-z0-9_]*(?:\[[0-9]+\])?(?:\.[a-z_][a-z0-9_]*(?:\[[0-9]+\])?)*"
)
# Array indices in unknowns paths are bounded before integer conversion, so a
# multi-thousand-digit index cannot reach CPython's int-string limit. Nine
# digits covers any array this process can materialize.
MAX_UNKNOWN_INDEX_DIGITS = 9
# A collected path segment that an unknowns entry can spell. Anything else is
# written as a bracketed quoted segment that no unknowns path can name.
PATH_SEGMENT_RE = re.compile(r"^[a-z_][a-z0-9_]*$")
# The derived typed identity of a car recipe's handling object.
HANDLING_ID_SUFFIX = ".handling"

STATUSES = ("provisional", "measured", "frozen", "superseded", "example")
PROVENANCE_FIELDS = (
    "source_contract",
    "author",
    "model",
    "provider",
    "date_utc",
    "note",
)
UNKNOWN_ENTRY_MEMBERS = frozenset({"path", "reason", "blocking", "until"})
NOTE_KEYS = frozenset({"note", "notes"})
NULL_EXEMPT_SUBTREES = frozenset({"provenance", "unknowns", "content_hash"})

# Keys whose null values are documentation, not undetermined data.
ROOT_REQUIRED = (
    "schema_version",
    "car_id",
    "display_name",
    "revision",
    "status",
    "units",
    "coordinate_frame",
    "dimensions",
    "mass_kg",
    "contact_proxy",
    "engine",
    "handling",
    "upgrades",
    "detachable_parts",
    "unknowns",
    "content_hash",
    "provenance",
)
ROOT_MEMBERS = frozenset(ROOT_REQUIRED) | {"presentation"}

UNITS_MEMBERS = frozenset({"length", "mass", "time", "angle"})
COORDINATE_FRAME_MEMBERS = frozenset({"forward", "up", "origin"})
DIMENSIONS_MEMBERS = frozenset({
    "length_m", "width_m", "height_m", "wheelbase_m", "ground_clearance_m",
    "jump_envelope_m",
})
CONTACT_PROXY_MEMBERS = frozenset({"shape", "derived_from", "roof", "underside"})
ENGINE_MEMBERS = frozenset({"top_speed_kmh", "acceleration_curve"})
DRAG_MEMBERS = frozenset({"aerodynamic", "rolling"})
YAW_GAIN_MEMBERS = frozenset({"grip", "drift"})
LATERAL_DAMPING_MEMBERS = frozenset({"grip_per_s", "drift_per_s"})
DRIFT_MEMBERS = frozenset({
    "entry_min_speed_m_s", "entry_blend_s", "target_slip_deg_min",
    "target_slip_deg_max", "recovery_blend_s", "stability_assist_max_slip_deg",
})
# J25 opt-in friction group, accepted by the closed 1.1.0 shapes only.
# ``lateral_grip`` is an optional ``handling`` member; ``rotation`` is an
# optional member of ``handling.drift``. Units and bounds mirror the schema
# and the typed friction model (src/data/handling_definition.gd) exactly:
# the three lateral limits are m/s^2, the rotation coefficients are
# dimensionless, and the two acceleration caps must be strictly positive.
LATERAL_GRIP_MEMBERS = frozenset({
    "grip_m_s2", "drift_m_s2", "understeer_scrub_m_s2",
})
DRIFT_ROTATION_MEMBERS = frozenset({
    "base", "steer_gain", "throttle_gain", "min",
})
# ``rotation`` joins the closed drift member set only in 1.1.0: a 1.0.0
# recipe that carries either new member is still rejected as unknown.
DRIFT_V1_1_0_MEMBERS = frozenset(DRIFT_MEMBERS) | {"rotation"}
# Optional handling members of the 1.1.0 contract, beyond its required ones.
HANDLING_V1_1_0_OPTIONAL = frozenset({"lateral_grip"})
SURGE_MEMBERS = frozenset({
    "candidate_deltas_m_s", "duration_s", "cooldown_s", "stackable",
    "selected_delta_m_s",
})
DRAFTING_MEMBERS = frozenset({
    "min_gap_m", "max_gap_m", "cone_deg", "lateral_separation_m", "eligible_s",
    "fade_s", "max_drag_reduction", "stackable",
})
AIRBORNE_MEMBERS = frozenset({"gravity_m_s2", "adhesion_bounds"})
CONTACT_CAPS_MEMBERS = frozenset({
    "solver_iterations", "overlap_passes", "max_single_correction_m",
    "max_total_correction_m",
})
SURFACE_MODIFIER_MEMBERS = frozenset({
    "surface_id", "lateral_grip_scale", "drag_scale", "notes",
})
SPEED_ACCELERATION_POINT_MEMBERS = frozenset({"speed_m_s", "acceleration_m_s2"})
DETACHABLE_PART_MEMBERS = frozenset({
    "slot", "mesh_id", "lod_ids", "attachment_transform", "impact_region",
    "thresholds",
})
THRESHOLD_MEMBERS = frozenset({
    "loosen_m_s", "detach_single_m_s", "detach_accumulated_m_s",
})
UPGRADES_MEMBERS = frozenset({
    "levels", "engine", "tires", "chassis", "max_increase_percent",
})
UPGRADE_ENGINE_MEMBERS = frozenset({"acceleration_factors", "top_speed_factors"})
UPGRADE_TIRES_MEMBERS = frozenset({
    "grip_lateral_damping_factors", "drift_exit_blend_divisors",
})
UPGRADE_CHASSIS_MEMBERS = frozenset({
    "yaw_gain_factors", "impact_speed_loss_factors",
})
UPGRADE_MAX_INCREASE_MEMBERS = frozenset({"acceleration", "top_speed"})

HANDLING_V1_0_0_REQUIRED = (
    "acceleration_curve",
    "braking_acceleration_m_s2",
    "drag",
    "yaw_gain",
    "lateral_damping",
    "drift",
    "surge",
    "drafting",
    "airborne",
    "contact_caps",
    "surfaces",
)

FIVE_FIELDS = (
    "max_yaw_rate_rad_s",
    "reverse_trigger_speed_m_s",
    "reverse_hold_time_s",
    "reverse_acceleration_m_s2",
    "reverse_top_speed_m_s",
)

HANDLING_V1_1_0_REQUIRED = HANDLING_V1_0_0_REQUIRED + FIVE_FIELDS

# Required typed-runtime motor inputs, as dotted source paths. The first six
# come from HandlingDefinition's core physical subset; the last five are the
# 1.1.0 additions. A motor-ready recipe must supply every one of them.
MOTOR_CORE_INPUTS = (
    "handling.acceleration_curve",
    "handling.braking_acceleration_m_s2",
    "handling.drag.aerodynamic",
    "handling.drag.rolling",
    "handling.yaw_gain.grip",
    "handling.lateral_damping.grip_per_s",
)
MOTOR_INPUTS = MOTOR_CORE_INPUTS + tuple(f"handling.{field}" for field in FIVE_FIELDS)

# Design bounds mirrored from src/data/handling_definition.gd.
REVERSE_TRIGGER_MAX_M_S = 1.0
REVERSE_HOLD_MIN_S = 0.3


# ---------------------------------------------------------------------------
# Findings
# ---------------------------------------------------------------------------


class Finding:
    """One validation result. ``path`` is '' for document-level findings."""

    __slots__ = ("path", "code", "message", "is_error")

    def __init__(self, path: str, code: str, message: str, is_error: bool = True) -> None:
        self.path = path
        self.code = code
        self.message = message
        self.is_error = is_error

    def __str__(self) -> str:
        location = _safe_text(self.path) or "<document>"
        severity = "ERROR" if self.is_error else "warn"
        return f"{severity} {location}: {self.code}: {_safe_text(self.message)}"

    def __repr__(self) -> str:  # pragma: no cover - debugging aid
        return f"Finding({self.path!r}, {self.code!r}, {self.message!r}, {self.is_error!r})"


# ---------------------------------------------------------------------------
# Strict JSON loading
# ---------------------------------------------------------------------------


def _reject_duplicate_keys(pairs: Sequence[tuple[str, Any]]) -> dict[str, Any]:
    seen: dict[str, Any] = {}
    for key, value in pairs:
        if key in seen:
            raise ValueError(f"duplicate JSON member {key!r}")
        seen[key] = value
    return seen


def _reject_constant(token: str) -> Any:
    raise ValueError(f"non-JSON literal {token!r}")


def load_json_document(path: Path) -> tuple[dict[str, Any] | None, list[Finding]]:
    """Load a JSON object, reporting unreadable/invalid files as findings.

    Numbers carrying a fraction or an exponent are parsed as ``Decimal`` so the
    authored literal is still available for exact bound comparisons; integer
    literals stay Python ``int``. See ``to_binary64`` for the conversion that
    happens later, and the module docstring for the boundary.
    """
    findings: list[Finding] = []
    try:
        raw = path.read_bytes()
    except OSError as exc:
        findings.append(Finding("", "unreadable-file", str(exc)))
        return None, findings
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        findings.append(Finding("", "invalid-encoding", f"not valid UTF-8: {exc}"))
        return None, findings
    try:
        document = json.loads(
            text,
            object_pairs_hook=_reject_duplicate_keys,
            parse_constant=_reject_constant,
            parse_float=Decimal,
        )
    except ValueError as exc:
        findings.append(Finding("", "invalid-json", f"not a strict JSON document: {exc}"))
        return None, findings
    except ArithmeticError as exc:
        # decimal.InvalidOperation from an exponent the decimal machinery cannot
        # construct. It is a boundary defect, not a traceback.
        findings.append(
            Finding("", "invalid-number", f"a number has no usable decimal value: {exc}")
        )
        return None, findings
    except RecursionError:
        findings.append(
            Finding(
                "",
                "nesting-too-deep",
                f"JSON nesting exceeds what the parser can materialize (limit {MAX_NESTING_DEPTH})",
            )
        )
        return None, findings
    if not isinstance(document, dict):
        findings.append(Finding("", "not-an-object", "top-level JSON value is not an object"))
        return None, findings
    return document, findings


# ---------------------------------------------------------------------------
# Canonical hashing (schemas/common.schema.json "content_hash")
# ---------------------------------------------------------------------------


class CanonicalizationError(ValueError):
    """A document has no canonical JSON text.

    Raised instead of emitting a non-JSON token such as ``NaN`` or
    ``Infinity``, instead of losing a decimal literal's value, and instead of
    failing to encode an unpaired surrogate.
    """


def canonical_json(document: Mapping[str, Any]) -> str:
    """Canonical JSON: recursively sorted keys, compact separators, UTF-8 text.

    Number serialization is CPython's: integer literals keep integer syntax and
    everything else is written with ``repr`` of its binary64 value, so ``30`` and
    ``30.0`` differ while ``100.0`` and ``1e2`` agree. Non-finite numbers and
    values that are not JSON numbers at all raise ``CanonicalizationError``
    rather than emitting ``NaN`` or ``Infinity``.
    """
    try:
        return json.dumps(
            document,
            sort_keys=True,
            separators=(",", ":"),
            ensure_ascii=False,
            allow_nan=False,
        )
    except ValueError as exc:
        raise CanonicalizationError(f"cannot canonicalize document: {exc}") from exc
    except TypeError as exc:
        raise CanonicalizationError(f"cannot canonicalize document: {exc}") from exc
    except RecursionError as exc:
        raise CanonicalizationError(
            f"cannot canonicalize document nested deeper than {MAX_NESTING_DEPTH} containers"
        ) from exc


def to_binary64(value: Any) -> Any:
    """Convert parsed decimal literals to Python floats, keeping structure.

    This is the single source decimal to binary64 boundary. Integers stay
    integers (JSON integer syntax is preserved for hashing and typing); a
    ``Decimal`` becomes the ``float`` it rounds to. The conversion is only
    sound for values already accepted by ``_scan_representability``, and it
    raises ``CanonicalizationError`` for anything else instead of silently
    losing a value.
    """
    if isinstance(value, Decimal):
        try:
            converted = float(value)
        except (OverflowError, ValueError) as exc:
            raise CanonicalizationError(f"decimal {value} has no binary64 value: {exc}") from exc
        if not math.isfinite(converted):
            raise CanonicalizationError(f"decimal {value} has no finite binary64 value")
        if not _is_round_trip_stable(value):
            raise CanonicalizationError(
                f"decimal {_number_text(value)} is not recoverable from its binary64 value"
            )
        return converted
    if isinstance(value, dict):
        return {key: to_binary64(item) for key, item in value.items()}
    if isinstance(value, list):
        return [to_binary64(item) for item in value]
    return value


def content_hash_of(document: Mapping[str, Any]) -> str:
    """SHA-256 over canonical JSON of the file with content_hash removed."""
    payload = {key: value for key, value in document.items() if key != "content_hash"}
    try:
        text = canonical_json(to_binary64(payload))
    except RecursionError as exc:
        raise CanonicalizationError(
            f"document is nested deeper than the supported {MAX_NESTING_DEPTH} containers"
        ) from exc
    try:
        encoded = text.encode("utf-8")
    except UnicodeEncodeError as exc:
        raise CanonicalizationError(f"cannot encode canonical document: {exc}") from exc
    return "sha256:" + hashlib.sha256(encoded).hexdigest()


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------


def _number_text(value: Any) -> str:
    """Printable text for a parsed number, quoting the authored decimal.

    Long literals are truncated so one 400-digit integer cannot flood the CLI
    output; the path already identifies the member.
    """
    try:
        text = str(value) if isinstance(value, Decimal) else repr(value)
    except (ValueError, OverflowError):
        # CPython bounds int/str conversion at 4300 digits by default; a direct
        # API caller can still construct a longer integer.
        return f"<{type(value).__name__} too long to print>"
    if len(text) <= 48:
        return text
    return f"{text[:24]}...{text[-16:]} ({len(text)} characters)"


def _safe_text(value: str) -> str:
    """Text safe to print and to build paths from, with surrogates escaped."""
    if not _has_unpaired_surrogate(value):
        return value
    return value.encode("utf-8", "backslashreplace").decode("ascii", "replace")


def _has_unpaired_surrogate(value: str) -> bool:
    """Whether a string carries a code point UTF-8 cannot encode.

    ``json`` combines a ``\\ud83d\\ude00`` escape pair, so anything left here is
    unpaired and cannot be written to UTF-8 or hashed.
    """
    return any(0xD800 <= ord(char) <= 0xDFFF for char in value)


def _finite_float(value: Any) -> float | None:
    """The finite binary64 value of a parsed number, or None if it has none.

    ``float`` of a very large integer raises ``OverflowError`` and of an
    overflowing decimal returns infinity; both mean the literal has no finite
    binary64 value and must be refused with a path finding.
    """
    if isinstance(value, bool) or not isinstance(value, (int, float, Decimal)):
        return None
    try:
        converted = float(value)
    except (OverflowError, ValueError):
        return None
    if not math.isfinite(converted):
        return None
    return converted


def _is_round_trip_stable(value: Decimal) -> bool:
    """Whether the authored decimal is recoverable from its binary64 value.

    A literal is stable when it is either the shortest decimal that rounds to
    its binary64 value (``0.1``, ``1e-07``) or that value written out exactly.
    ``1.00000000000000001`` rounds to ``1.0`` and ``1e-400`` rounds to ``0.0``;
    neither can be recovered, so the source text and the baked value would
    disagree.
    """
    converted = _finite_float(value)
    if converted is None:
        return False
    return value == Decimal(repr(converted)) or value == Decimal(converted)


def _is_exactly_representable_integer(value: int) -> bool:
    """Whether an integer literal survives binary64 conversion unchanged.

    An in-range integer such as ``10**308`` converts to a finite float but not
    back to the same integer, so the typed runtime would silently lose source
    precision. Powers of two and every integer up to ``2**53`` convert exactly.
    """
    converted = _finite_float(value)
    if converted is None:
        return False
    try:
        return int(converted) == value
    except (OverflowError, ValueError):
        return False


def _is_number(value: Any) -> bool:
    return isinstance(value, (int, float, Decimal)) and not isinstance(value, bool)


def _is_finite_number(value: Any) -> bool:
    return _finite_float(value) is not None


def _is_integer(value: Any) -> bool:
    if isinstance(value, bool):
        return False
    if isinstance(value, int):
        return True
    if isinstance(value, Decimal):
        return value.is_finite() and value == value.to_integral_value()
    return _is_finite_number(value) and float(value).is_integer()


def _child(path: str, key: str) -> str:
    return f"{path}.{key}" if path else key


def _index(path: str, index: int) -> str:
    return f"{path}[{index}]"


def _path_segment(key: str) -> str:
    """One collected path segment for an object key.

    Keys that an ``unknowns`` path can spell stay dotted; every other key, such
    as ``paint.color`` or ``paint-id`` in the open presentation subtree, is
    written as a bracketed quoted segment so it can never collide with a
    nested member's path.
    """
    if PATH_SEGMENT_RE.match(key):
        return key
    return '["' + _safe_text(key) + '"]'


def _check_closed(
    mapping: Any,
    path: str,
    allowed: frozenset,
    findings: list[Finding],
    contract: str,
) -> None:
    if not isinstance(mapping, dict):
        return
    for key in mapping:
        if key not in allowed:
            findings.append(
                Finding(
                    _child(path, _path_segment(key)),
                    "unknown-member",
                    f"member {key!r} is not declared by {contract} (additionalProperties: false)",
                )
            )


def _check_number(
    value: Any,
    path: str,
    findings: list[Finding],
    *,
    minimum: float | None = None,
    maximum: float | None = None,
    exclusive_minimum: float | None = None,
    nullable: bool = False,
    code: str = "bad-number",
) -> bool:
    """Check one numeric property; append a finding and return False on defect."""
    if value is None:
        if nullable:
            return True
        findings.append(Finding(path, code, "null is not allowed here; expected a number"))
        return False
    if not _is_number(value):
        findings.append(Finding(path, code, f"expected a number, got {type(value).__name__}"))
        return False
    if _finite_float(value) is None:
        findings.append(Finding(path, code, f"non-finite number {_number_text(value)}"))
        return False
    # Decimal carries the authored JSON literal. Comparing it directly with a
    # binary float bound would compare against that float's expansion (for
    # example, float 0.3 is slightly less than decimal 0.3), admitting a
    # literal below the declared bound. Convert the bound's source spelling.
    exact_exclusive_minimum = (
        Decimal(str(exclusive_minimum)) if isinstance(value, Decimal) and exclusive_minimum is not None
        else exclusive_minimum
    )
    exact_minimum = (
        Decimal(str(minimum)) if isinstance(value, Decimal) and minimum is not None else minimum
    )
    exact_maximum = (
        Decimal(str(maximum)) if isinstance(value, Decimal) and maximum is not None else maximum
    )
    if exact_exclusive_minimum is not None and value <= exact_exclusive_minimum:
        findings.append(
            Finding(path, code, f"{_number_text(value)} must be greater than {exclusive_minimum!r}")
        )
        return False
    if exact_minimum is not None and value < exact_minimum:
        findings.append(Finding(path, code, f"{_number_text(value)} is below the minimum {minimum!r}"))
        return False
    if exact_maximum is not None and value > exact_maximum:
        findings.append(Finding(path, code, f"{_number_text(value)} is above the maximum {maximum!r}"))
        return False
    return True


def _check_number_array(
    value: Any,
    path: str,
    findings: list[Finding],
    *,
    minimum: float | None = None,
    maximum: float | None = None,
    min_items: int | None = None,
    max_items: int | None = None,
    unique: bool = False,
    integer: bool = False,
    code: str = "bad-array",
) -> bool:
    if not isinstance(value, list):
        findings.append(Finding(path, code, f"expected an array, got {type(value).__name__}"))
        return False
    ok = True
    if min_items is not None and len(value) < min_items:
        findings.append(Finding(path, code, f"needs at least {min_items} item(s)"))
        ok = False
    if max_items is not None and len(value) > max_items:
        findings.append(Finding(path, code, f"allows at most {max_items} item(s)"))
        ok = False
    seen: list[Any] = []
    for index, item in enumerate(value):
        item_path = _index(path, index)
        if integer:
            if not _is_integer(item):
                findings.append(Finding(item_path, code, "expected an integer"))
                ok = False
                continue
        elif not _is_finite_number(item):
            findings.append(Finding(item_path, code, "expected a finite number"))
            ok = False
            continue
        exact_minimum = Decimal(str(minimum)) if isinstance(item, Decimal) and minimum is not None else minimum
        exact_maximum = Decimal(str(maximum)) if isinstance(item, Decimal) and maximum is not None else maximum
        if exact_minimum is not None and item < exact_minimum:
            findings.append(Finding(item_path, code, f"{_number_text(item)} is below the minimum {minimum!r}"))
            ok = False
        if exact_maximum is not None and item > exact_maximum:
            findings.append(Finding(item_path, code, f"{_number_text(item)} is above the maximum {maximum!r}"))
            ok = False
        if unique:
            if item in seen:
                findings.append(Finding(item_path, code, f"duplicate entry {_number_text(item)}"))
                ok = False
            else:
                seen.append(item)
    return ok


def _check_string(
    value: Any,
    path: str,
    findings: list[Finding],
    *,
    nullable: bool = False,
    min_length: int = 1,
    code: str = "bad-string",
) -> bool:
    if value is None:
        if nullable:
            return True
        findings.append(Finding(path, code, "null is not allowed here; expected a string"))
        return False
    if not isinstance(value, str):
        findings.append(Finding(path, code, f"expected a string, got {type(value).__name__}"))
        return False
    if len(value) < min_length:
        findings.append(Finding(path, code, f"must be at least {min_length} character(s)"))
        return False
    return True


def _check_boolean(value: Any, path: str, findings: list[Finding], code: str = "bad-boolean") -> bool:
    if not isinstance(value, bool):
        findings.append(Finding(path, code, f"expected a boolean, got {type(value).__name__}"))
        return False
    return True


def _parse_array_index(digits: str) -> int | None:
    """Parse an array-index segment, bounded before integer conversion.

    Returns None for anything that is not a plain ASCII digit string within the
    documented bound, so neither CPython's int-string limit nor a negative or
    otherwise malformed suffix can raise while resolving a path.
    """
    if len(digits) > MAX_UNKNOWN_INDEX_DIGITS or not digits.isascii() or not digits.isdigit():
        return None
    try:
        return int(digits)
    except (ValueError, OverflowError):
        return None


def _has_bounded_array_indices(path: str) -> bool:
    """Whether every ``[index]`` segment fits the documented digit bound."""
    return all(
        len(digits) <= MAX_UNKNOWN_INDEX_DIGITS
        for digits in re.findall(r"\[([0-9]+)\]", path)
    )


def _resolve_path(document: Mapping[str, Any], path: str) -> tuple[Any, bool]:
    """Resolve a dotted path with optional [index] segments; return (value, found)."""
    node: Any = document
    for token in path.split("."):
        name, index = token, None
        if "[" in token:
            name, _, rest = token.partition("[")
            if not rest.endswith("]"):
                return None, False
            index = _parse_array_index(rest[:-1])
            if index is None:
                return None, False
        if isinstance(node, Mapping) and name in node:
            node = node[name]
        elif isinstance(node, list) and name.isdigit() and int(name) < len(node):
            node = node[int(name)]
        else:
            return None, False
        if index is not None:
            if not isinstance(node, list) or index >= len(node):
                return None, False
            node = node[index]
    return node, True


def _collect_null_paths(value: Any, path: str, out: list[str], *, root: bool = False) -> None:
    """Collect dotted paths of JSON null values, skipping documentation-only keys.

    ``root`` marks the document level, where the documentation members and the
    open presentation subtree are skipped. Below that, only ``note``/``notes``
    keys are documentation. Keys are written with ``_path_segment`` so a literal
    dotted key can never be mistaken for a nested member.
    """
    if value is None:
        out.append(path)
        return
    if isinstance(value, dict):
        for key, item in value.items():
            if key in NOTE_KEYS:
                continue
            if root and (key in NULL_EXEMPT_SUBTREES or key == "presentation"):
                continue
            _collect_null_paths(item, _child(path, _path_segment(key)), out)
        return
    if isinstance(value, list):
        for index, item in enumerate(value):
            _collect_null_paths(item, _index(path, index), out)


def _declared_path_covers(declared: str, null_path: str) -> bool:
    """Whether a declared unknowns path names this null or one of its ancestors.

    Only structural segments count. A declared path may cover a child through
    ``a.b`` or ``a.b[0]``, but never a bracketed quoted key segment such as
    ``a["b.c"]``: no unknowns path can spell one, so it must not be silently
    explained by an ancestor.
    """
    if null_path == declared:
        return True
    if null_path.startswith(declared + "."):
        return True
    if null_path.startswith(declared + "["):
        rest = null_path[len(declared) + 1 :]
        return bool(re.match(r"[0-9]+\]", rest))
    return False


def _deepest_nesting(document: Mapping[str, Any]) -> tuple[int, str]:
    """Maximum container nesting and the first path past ``MAX_NESTING_DEPTH``.

    Iterative, so it can measure a document the parser already materialized
    without adding interpreter frames. Descent stops one level past the limit;
    only the measured depth decides whether the document is refused.
    """
    deepest = 0
    limit_path = ""
    stack: list[tuple[Any, str, int, str]] = [(document, "", 0, "")]
    while stack:
        node, path, depth, top_path = stack.pop()
        if depth > deepest:
            deepest = depth
        if depth > MAX_NESTING_DEPTH:
            if not limit_path:
                # Name the top-level member holding the deep subtree, not the
                # 200-index path down to it.
                limit_path = top_path
            continue
        children: list[tuple[Any, str, int, str]] = []
        if isinstance(node, Mapping):
            children = [
                (
                    item,
                    _child(path, _path_segment(key)),
                    depth + 1,
                    top_path or _child(path, _path_segment(key)),
                )
                for key, item in node.items()
            ]
        elif isinstance(node, list):
            children = [
                (
                    item,
                    _index(path, index),
                    depth + 1,
                    top_path or _index(path, index),
                )
                for index, item in enumerate(node)
            ]
        stack.extend(reversed(children))
    return deepest, limit_path


def _scan_representability(value: Any, path: str, findings: list[Finding]) -> None:
    """Refuse, at its own path, anything that has no strict-JSON representation.

    This runs before every semantic check and before hashing, so the defects it
    covers are reported as findings instead of raising during comparison,
    canonicalization or encoding. It covers the whole document, including the
    open presentation subtree, and it is the reason the canonical serializer can
    assume its input is representable.
    """
    if value is None or isinstance(value, bool):
        return
    if isinstance(value, str):
        if _has_unpaired_surrogate(value):
            findings.append(
                Finding(
                    path,
                    "unpaired-surrogate",
                    "string carries an unpaired surrogate escape and cannot be encoded as UTF-8: "
                    f"{_safe_text(value)!r}",
                )
            )
        return
    if isinstance(value, (int, float, Decimal)):
        converted = _finite_float(value)
        if converted is None:
            findings.append(
                Finding(
                    path,
                    "non-finite-number",
                    f"number {_number_text(value)} has no finite binary64 value; JSON has no infinity",
                )
            )
            return
        if isinstance(value, Decimal) and not _is_round_trip_stable(value):
            findings.append(
                Finding(
                    path,
                    "number-not-representable",
                    f"decimal literal {_number_text(value)} is not recoverable from its binary64 "
                    f"value {converted!r}; the source text and the baked value would disagree",
                )
            )
        elif isinstance(value, int) and not _is_exactly_representable_integer(value):
            findings.append(
                Finding(
                    path,
                    "number-not-representable",
                    f"integer literal {_number_text(value)} is not exactly representable as "
                    f"binary64 (it rounds to {converted!r}); the source text and the baked "
                    "value would disagree",
                )
            )
        return
    if isinstance(value, dict):
        for key, item in value.items():
            if _has_unpaired_surrogate(key):
                findings.append(
                    Finding(
                        _child(path, _safe_text(key)),
                        "unpaired-surrogate",
                        "member name carries an unpaired surrogate escape and cannot be encoded "
                        f"as UTF-8: {_safe_text(key)!r}",
                    )
                )
            _scan_representability(item, _child(path, _path_segment(key)), findings)
        return
    if isinstance(value, list):
        for index, item in enumerate(value):
            _scan_representability(item, _index(path, index), findings)


# ---------------------------------------------------------------------------
# Section validators
# ---------------------------------------------------------------------------


def _validate_units(document: Mapping[str, Any], findings: list[Finding]) -> None:
    units = document.get("units")
    if not isinstance(units, dict):
        findings.append(Finding("units", "bad-units", "units must be an object"))
        return
    expected = {"length": "m", "mass": "kg", "time": "s", "angle": "deg"}
    for key, want in expected.items():
        if units.get(key) != want:
            findings.append(
                Finding(_child("units", key), "bad-unit", f"must be {want!r} (got {units.get(key)!r})")
            )
    _check_closed(units, "units", UNITS_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)


def _validate_coordinate_frame(document: Mapping[str, Any], findings: list[Finding]) -> None:
    frame = document.get("coordinate_frame")
    if not isinstance(frame, dict):
        findings.append(Finding("coordinate_frame", "bad-frame", "coordinate_frame must be an object"))
        return
    expected = {
        "forward": "-Z",
        "up": "+Y",
        "origin": "ground_projection_of_axle_midpoint",
    }
    for key, want in expected.items():
        if frame.get(key) != want:
            findings.append(
                Finding(
                    _child("coordinate_frame", key),
                    "bad-frame-axis",
                    f"must be {want!r} (got {frame.get(key)!r})",
                )
            )
    _check_closed(frame, "coordinate_frame", COORDINATE_FRAME_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)


def _validate_dimensions(document: Mapping[str, Any], findings: list[Finding]) -> None:
    dimensions = document.get("dimensions")
    if not isinstance(dimensions, dict):
        findings.append(Finding("dimensions", "bad-dimensions", "dimensions must be an object"))
        return
    _check_closed(dimensions, "dimensions", DIMENSIONS_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    bounds = {
        "length_m": (3.6, 4.8, False),
        "width_m": (1.7, 2.2, False),
        "height_m": (1.0, 1.8, False),
        "wheelbase_m": (None, None, True),
        "ground_clearance_m": (None, None, True),
        "jump_envelope_m": (None, None, True),
    }
    for key, (low, high, nullable) in bounds.items():
        if key not in dimensions:
            findings.append(
                Finding(_child("dimensions", key), "missing-field", "required member is absent")
            )
            continue
        value = dimensions[key]
        kwargs: dict[str, Any] = {"nullable": nullable}
        if low is not None:
            kwargs["minimum"] = low
        if high is not None:
            kwargs["maximum"] = high
        if key == "wheelbase_m":
            kwargs["exclusive_minimum"] = 0.0
            kwargs.pop("minimum", None)
            kwargs.pop("maximum", None)
        elif key in ("ground_clearance_m", "jump_envelope_m"):
            kwargs["minimum"] = 0.0
        _check_number(value, _child("dimensions", key), findings, **kwargs)


def _validate_contact_proxy(document: Mapping[str, Any], findings: list[Finding]) -> None:
    proxy = document.get("contact_proxy")
    if not isinstance(proxy, dict):
        findings.append(Finding("contact_proxy", "bad-contact-proxy", "contact_proxy must be an object"))
        return
    _check_closed(proxy, "contact_proxy", CONTACT_PROXY_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    if proxy.get("shape") not in ("rounded_box", "convex_hull"):
        findings.append(
            Finding(
                "contact_proxy.shape",
                "bad-shape",
                f"must be 'rounded_box' or 'convex_hull' (got {proxy.get('shape')!r})",
            )
        )
    if proxy.get("derived_from") != "declared_dimensions":
        findings.append(
            Finding(
                "contact_proxy.derived_from",
                "bad-derived-from",
                f"must be 'declared_dimensions' (got {proxy.get('derived_from')!r})",
            )
        )
    for key in ("roof", "underside"):
        child = _child("contact_proxy", key)
        if key not in proxy:
            findings.append(Finding(child, "missing-field", "required member is absent"))
        else:
            _check_string(proxy[key], child, findings, nullable=True, min_length=0)


def _validate_speed_acceleration_point(point: Any, path: str, findings: list[Finding]) -> None:
    if not isinstance(point, dict):
        findings.append(Finding(path, "bad-acceleration-point", "point must be an object"))
        return
    _check_closed(point, path, SPEED_ACCELERATION_POINT_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    for key in ("speed_m_s", "acceleration_m_s2"):
        if key not in point:
            findings.append(Finding(_child(path, key), "missing-field", "required member is absent"))
        else:
            _check_number(point[key], _child(path, key), findings, minimum=0.0)


def _validate_acceleration_curve(value: Any, path: str, findings: list[Finding]) -> None:
    if value is None:
        return
    if not isinstance(value, list):
        findings.append(Finding(path, "bad-acceleration-curve", "must be an array or null"))
        return
    for index, point in enumerate(value):
        _validate_speed_acceleration_point(point, _index(path, index), findings)


def _validate_engine(document: Mapping[str, Any], findings: list[Finding]) -> None:
    engine = document.get("engine")
    if not isinstance(engine, dict):
        findings.append(Finding("engine", "bad-engine", "engine must be an object"))
        return
    _check_closed(engine, "engine", ENGINE_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    for key in ("top_speed_kmh", "acceleration_curve"):
        if key not in engine:
            findings.append(Finding(_child("engine", key), "missing-field", "required member is absent"))
    if "top_speed_kmh" in engine:
        _check_number(
            engine["top_speed_kmh"],
            "engine.top_speed_kmh",
            findings,
            minimum=205.0,
            maximum=235.0,
            nullable=True,
        )
    if "acceleration_curve" in engine:
        _validate_acceleration_curve(engine["acceleration_curve"], "engine.acceleration_curve", findings)


def _validate_surface_modifier(item: Any, path: str, findings: list[Finding]) -> None:
    if not isinstance(item, dict):
        findings.append(Finding(path, "bad-surface-modifier", "surface modifier must be an object"))
        return
    _check_closed(item, path, SURFACE_MODIFIER_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    for key in ("surface_id", "lateral_grip_scale", "drag_scale"):
        if key not in item:
            findings.append(Finding(_child(path, key), "missing-field", "required member is absent"))
    if "surface_id" in item:
        _check_string(item["surface_id"], _child(path, "surface_id"), findings)
    for key in ("lateral_grip_scale", "drag_scale"):
        if key in item:
            _check_number(item[key], _child(path, key), findings, minimum=0.0, nullable=True)
    if "notes" in item:
        _check_string(item["notes"], _child(path, "notes"), findings, nullable=True, min_length=0)


def _validate_two_member_numbers(
    obj: Any,
    path: str,
    members: Sequence[str],
    allowed: frozenset,
    findings: list[Finding],
    *,
    maximums: Mapping[str, float] | None = None,
) -> None:
    if not isinstance(obj, dict):
        findings.append(Finding(path, "bad-object", f"{path} must be an object"))
        return
    _check_closed(obj, path, allowed, findings, RECIPE_SCHEMA_V1_0_0)
    for key in members:
        if key not in obj:
            findings.append(Finding(_child(path, key), "missing-field", "required member is absent"))
        else:
            maximum = maximums.get(key) if maximums is not None else None
            _check_number(
                obj[key], _child(path, key), findings,
                minimum=0.0, maximum=maximum, nullable=True,
            )


def _validate_lateral_grip(value: Any, findings: list[Finding]) -> None:
    """Validate the optional 1.1.0 ``handling.lateral_grip`` friction limits.

    Units are m/s^2, not 1/s: the two members are lateral acceleration caps
    and the scrub is an understeer deceleration. Bounds mirror the schema and
    the typed friction model exactly: both caps are strictly positive and the
    scrub is capped at the J25 candidate maximum of 8. ``null`` members mean
    undetermined and are covered by the null/``unknowns`` honesty rule.
    """
    if value is None:
        return
    if not isinstance(value, dict):
        findings.append(
            Finding(
                "handling.lateral_grip",
                "bad-object",
                f"must be an object or null, got {type(value).__name__}",
            )
        )
        return
    _check_closed(
        value, "handling.lateral_grip", LATERAL_GRIP_MEMBERS, findings, RECIPE_SCHEMA_V1_1_0
    )
    for key, kwargs in (
        ("grip_m_s2", {"exclusive_minimum": 0.0}),
        ("drift_m_s2", {"exclusive_minimum": 0.0}),
        ("understeer_scrub_m_s2", {"minimum": 0.0, "maximum": 8.0}),
    ):
        path = _child("handling.lateral_grip", key)
        if key not in value:
            findings.append(Finding(path, "missing-field", "required member is absent"))
            continue
        _check_number(value[key], path, findings, nullable=True, **kwargs)


def _validate_drift_rotation(value: Any, findings: list[Finding]) -> None:
    """Validate the optional 1.1.0 ``handling.drift.rotation`` modulation.

    The coefficients are dimensionless: the motor computes
    ``m = clamp(base + steer_gain*steer_into_turn + throttle_gain*throttle,
    min, 1)``. ``base`` is bounded to [0, 1], both gains are non-negative and
    ``min`` lies in (0, 1] so the modulation floor stays positive, exactly as
    the schema and the typed friction model declare them.
    """
    if value is None:
        return
    if not isinstance(value, dict):
        findings.append(
            Finding(
                "handling.drift.rotation",
                "bad-object",
                f"must be an object or null, got {type(value).__name__}",
            )
        )
        return
    _check_closed(
        value, "handling.drift.rotation", DRIFT_ROTATION_MEMBERS, findings, RECIPE_SCHEMA_V1_1_0
    )
    for key, kwargs in (
        ("base", {"minimum": 0.0, "maximum": 1.0}),
        ("steer_gain", {"minimum": 0.0}),
        ("throttle_gain", {"minimum": 0.0}),
        ("min", {"exclusive_minimum": 0.0, "maximum": 1.0}),
    ):
        path = _child("handling.drift.rotation", key)
        if key not in value:
            findings.append(Finding(path, "missing-field", "required member is absent"))
            continue
        _check_number(value[key], path, findings, nullable=True, **kwargs)


def _validate_handling_common(
    handling: Mapping[str, Any], version: str, findings: list[Finding]
) -> None:
    """Validate the handling members shared by 1.0.0 and 1.1.0."""
    for key in ("acceleration_curve", "braking_acceleration_m_s2"):
        if key not in handling:
            findings.append(Finding(_child("handling", key), "missing-field", "required member is absent"))
    if "acceleration_curve" in handling:
        _validate_acceleration_curve(handling["acceleration_curve"], "handling.acceleration_curve", findings)
    if "braking_acceleration_m_s2" in handling:
        _check_number(
            handling["braking_acceleration_m_s2"],
            "handling.braking_acceleration_m_s2",
            findings,
            minimum=0.0,
            nullable=True,
        )

    _validate_two_member_numbers(
        handling.get("drag"), "handling.drag", ("aerodynamic", "rolling"), DRAG_MEMBERS, findings,
        maximums={"aerodynamic": MAX_AERODYNAMIC_DRAG_PER_M} if version == "1.1.0" else None,
    )
    _validate_two_member_numbers(
        handling.get("yaw_gain"), "handling.yaw_gain", ("grip", "drift"), YAW_GAIN_MEMBERS, findings
    )
    _validate_two_member_numbers(
        handling.get("lateral_damping"),
        "handling.lateral_damping",
        ("grip_per_s", "drift_per_s"),
        LATERAL_DAMPING_MEMBERS,
        findings,
    )

    drift = handling.get("drift")
    if not isinstance(drift, dict):
        findings.append(Finding("handling.drift", "bad-object", "handling.drift must be an object"))
    else:
        # ``rotation`` is a closed drift member only in 1.1.0; the contract
        # named in an unknown-member finding must match the recipe's version.
        if version == "1.1.0":
            drift_members: frozenset = DRIFT_V1_1_0_MEMBERS
            drift_contract = RECIPE_SCHEMA_V1_1_0
        else:
            drift_members = DRIFT_MEMBERS
            drift_contract = RECIPE_SCHEMA_V1_0_0
        _check_closed(drift, "handling.drift", drift_members, findings, drift_contract)
        for key in (
            "entry_min_speed_m_s",
            "entry_blend_s",
            "target_slip_deg_min",
            "target_slip_deg_max",
            "recovery_blend_s",
        ):
            if key not in drift:
                findings.append(Finding(_child("handling.drift", key), "missing-field", "required member is absent"))
            else:
                _check_number(drift[key], _child("handling.drift", key), findings, minimum=0.0)
        if "stability_assist_max_slip_deg" not in drift:
            findings.append(
                Finding(
                    "handling.drift.stability_assist_max_slip_deg",
                    "missing-field",
                    "required member is absent",
                )
            )
        else:
            _check_number(
                drift["stability_assist_max_slip_deg"],
                "handling.drift.stability_assist_max_slip_deg",
                findings,
                minimum=0.0,
                nullable=True,
            )
        if version == "1.1.0" and "rotation" in drift:
            _validate_drift_rotation(drift["rotation"], findings)

    surge = handling.get("surge")
    if not isinstance(surge, dict):
        findings.append(Finding("handling.surge", "bad-object", "handling.surge must be an object"))
    else:
        _check_closed(surge, "handling.surge", SURGE_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("candidate_deltas_m_s", "duration_s", "cooldown_s", "stackable", "selected_delta_m_s"):
            if key not in surge:
                findings.append(Finding(_child("handling.surge", key), "missing-field", "required member is absent"))
        if "candidate_deltas_m_s" in surge:
            _check_number_array(
                surge["candidate_deltas_m_s"],
                "handling.surge.candidate_deltas_m_s",
                findings,
                minimum=0.0,
                min_items=1,
            )
        for key in ("duration_s", "cooldown_s"):
            if key in surge:
                _check_number(surge[key], _child("handling.surge", key), findings, minimum=0.0)
        if "stackable" in surge:
            _check_boolean(surge["stackable"], "handling.surge.stackable", findings)
        if "selected_delta_m_s" in surge:
            _check_number(
                surge["selected_delta_m_s"],
                "handling.surge.selected_delta_m_s",
                findings,
                minimum=0.0,
                nullable=True,
            )

    drafting = handling.get("drafting")
    if not isinstance(drafting, dict):
        findings.append(Finding("handling.drafting", "bad-object", "handling.drafting must be an object"))
    else:
        _check_closed(drafting, "handling.drafting", DRAFTING_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in (
            "min_gap_m",
            "max_gap_m",
            "cone_deg",
            "lateral_separation_m",
            "eligible_s",
            "fade_s",
            "max_drag_reduction",
            "stackable",
        ):
            if key not in drafting:
                findings.append(Finding(_child("handling.drafting", key), "missing-field", "required member is absent"))
        for key in (
            "min_gap_m",
            "max_gap_m",
            "cone_deg",
            "lateral_separation_m",
            "eligible_s",
            "fade_s",
        ):
            if key in drafting:
                _check_number(drafting[key], _child("handling.drafting", key), findings, minimum=0.0)
        if "max_drag_reduction" in drafting:
            _check_number(
                drafting["max_drag_reduction"],
                "handling.drafting.max_drag_reduction",
                findings,
                minimum=0.0,
                maximum=1.0,
            )
        if "stackable" in drafting:
            _check_boolean(drafting["stackable"], "handling.drafting.stackable", findings)

    airborne = handling.get("airborne")
    if not isinstance(airborne, dict):
        findings.append(Finding("handling.airborne", "bad-object", "handling.airborne must be an object"))
    else:
        _check_closed(airborne, "handling.airborne", AIRBORNE_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("gravity_m_s2", "adhesion_bounds"):
            if key not in airborne:
                findings.append(
                    Finding(_child("handling.airborne", key), "missing-field", "required member is absent")
                )
        if "gravity_m_s2" in airborne:
            _check_number(
                airborne["gravity_m_s2"],
                "handling.airborne.gravity_m_s2",
                findings,
                minimum=0.0,
                nullable=True,
            )
        if "adhesion_bounds" in airborne:
            bounds = airborne["adhesion_bounds"]
            if bounds is not None and not isinstance(bounds, dict):
                findings.append(
                    Finding(
                        "handling.airborne.adhesion_bounds",
                        "bad-adhesion-bounds",
                        "must be an object or null",
                    )
                )

    caps = handling.get("contact_caps")
    if not isinstance(caps, dict):
        findings.append(Finding("handling.contact_caps", "bad-object", "handling.contact_caps must be an object"))
    else:
        _check_closed(caps, "handling.contact_caps", CONTACT_CAPS_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in (
            "solver_iterations",
            "overlap_passes",
            "max_single_correction_m",
            "max_total_correction_m",
        ):
            if key not in caps:
                findings.append(
                    Finding(_child("handling.contact_caps", key), "missing-field", "required member is absent")
                )
        for key in ("solver_iterations", "overlap_passes"):
            if key in caps and not _is_integer(caps[key]):
                findings.append(Finding(_child("handling.contact_caps", key), "bad-integer", "expected an integer"))
            elif key in caps and caps[key] < 0:
                findings.append(
                    Finding(_child("handling.contact_caps", key), "bad-integer", "must be >= 0")
                )
        for key in ("max_single_correction_m", "max_total_correction_m"):
            if key in caps:
                _check_number(caps[key], _child("handling.contact_caps", key), findings, minimum=0.0)

    surfaces = handling.get("surfaces")
    if not isinstance(surfaces, list):
        findings.append(Finding("handling.surfaces", "bad-surfaces", "surfaces must be an array"))
    else:
        for index, item in enumerate(surfaces):
            _validate_surface_modifier(item, _index("handling.surfaces", index), findings)


def _validate_max_yaw_rate(value: Any, path: str, findings: list[Finding]) -> None:
    """Finite positive number, null, or the exact {"unlimited": true} object."""
    if value is None:
        return
    if isinstance(value, bool):
        findings.append(Finding(path, "bad-yaw-rate", "booleans are not numbers"))
        return
    if isinstance(value, dict):
        if set(value) != {"unlimited"}:
            findings.append(
                Finding(
                    path,
                    "bad-unlimited-encoding",
                    f"unlimited encoding must be exactly {{\"unlimited\": true}}; got keys {sorted(value)!r}",
                )
            )
            return
        if value["unlimited"] is not True:
            findings.append(
                Finding(
                    path,
                    "bad-yaw-rate",
                    f"unlimited sentinel must be the JSON boolean true; got {value['unlimited']!r}",
                )
            )
        return
    if not _is_number(value):
        findings.append(Finding(path, "bad-yaw-rate", f"expected a number, null or an unlimited object, got {type(value).__name__}"))
        return
    if _finite_float(value) is None:
        findings.append(Finding(path, "bad-yaw-rate", f"non-finite number {_number_text(value)}; use {{\"unlimited\": true}} for INF"))
        return
    if value <= 0:
        findings.append(Finding(path, "bad-yaw-rate", f"{_number_text(value)} must be positive"))


def _validate_handling(
    document: Mapping[str, Any],
    version: str,
    findings: list[Finding],
) -> None:
    handling = document.get("handling")
    if not isinstance(handling, dict):
        findings.append(Finding("handling", "bad-handling", "handling must be an object"))
        return

    if version == "1.1.0":
        required = HANDLING_V1_1_0_REQUIRED
        allowed = frozenset(HANDLING_V1_1_0_REQUIRED) | HANDLING_V1_1_0_OPTIONAL
        contract = RECIPE_SCHEMA_V1_1_0
    else:
        required = HANDLING_V1_0_0_REQUIRED
        allowed = frozenset(HANDLING_V1_0_0_REQUIRED)
        contract = RECIPE_SCHEMA_V1_0_0

    _check_closed(handling, "handling", allowed, findings, contract)
    for key in required:
        if key not in handling:
            findings.append(Finding(_child("handling", key), "missing-field", "required member is absent"))

    _validate_handling_common(handling, version, findings)

    if version != "1.1.0":
        return

    # J25 optional friction group: ``lateral_grip`` is validated here and
    # ``rotation`` with the drift subtree above; both stay optional in 1.1.0.
    _validate_lateral_grip(handling.get("lateral_grip"), findings)

    # Five added motor inputs.
    for field in FIVE_FIELDS:
        path = _child("handling", field)
        if field not in handling:
            continue  # already reported as a missing required member
        value = handling.get(field)
        if value is None:
            if path not in _unknown_paths(document):
                findings.append(
                    Finding(
                        path,
                        "null-without-unknown",
                        "null means unresolved and requires a resolving unknowns entry at this dotted path",
                    )
                )
            continue
        if path in _unknown_paths(document):
            # Also reported by the general resolved-but-unknown rule.
            findings.append(
                Finding(
                    path,
                    "resolved-but-unknown",
                    "a determined value is listed in unknowns; remove the entry or set the value to null",
                )
            )

    _validate_max_yaw_rate(handling.get("max_yaw_rate_rad_s"), "handling.max_yaw_rate_rad_s", findings)

    trigger = handling.get("reverse_trigger_speed_m_s")
    if trigger is not None:
        _check_number(
            trigger,
            "handling.reverse_trigger_speed_m_s",
            findings,
            minimum=0.0,
            maximum=REVERSE_TRIGGER_MAX_M_S,
        )

    hold = handling.get("reverse_hold_time_s")
    if hold is not None:
        _check_number(
            hold,
            "handling.reverse_hold_time_s",
            findings,
            minimum=REVERSE_HOLD_MIN_S,
        )

    acceleration = handling.get("reverse_acceleration_m_s2")
    top_speed = handling.get("reverse_top_speed_m_s")
    if acceleration is not None:
        _check_number(
            acceleration,
            "handling.reverse_acceleration_m_s2",
            findings,
            minimum=0.0,
        )
    if top_speed is not None:
        _check_number(
            top_speed,
            "handling.reverse_top_speed_m_s",
            findings,
            minimum=0.0,
        )

    # Cross-field rule, duplicated from properties.handling.allOf because this
    # stdlib checker does not evaluate allOf/if/then.
    if _is_finite_number(acceleration) and acceleration > 0:
        if top_speed is None:
            findings.append(
                Finding(
                    "handling.reverse_top_speed_m_s",
                    "reverse-cross-field",
                    f"reverse acceleration {_number_text(acceleration)} > 0 requires a present, positive reverse_top_speed_m_s (null is unresolved)",
                )
            )
        elif not _is_finite_number(top_speed) or top_speed <= 0:
            findings.append(
                Finding(
                    "handling.reverse_top_speed_m_s",
                    "reverse-cross-field",
                    f"reverse acceleration {_number_text(acceleration)} > 0 requires a positive reverse_top_speed_m_s (got {_number_text(top_speed)})",
                )
            )


def _validate_upgrades(document: Mapping[str, Any], findings: list[Finding]) -> None:
    upgrades = document.get("upgrades")
    if not isinstance(upgrades, dict):
        findings.append(Finding("upgrades", "bad-upgrades", "upgrades must be an object"))
        return
    _check_closed(upgrades, "upgrades", UPGRADES_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
    for key in ("levels", "engine", "tires", "chassis", "max_increase_percent"):
        if key not in upgrades:
            findings.append(Finding(_child("upgrades", key), "missing-field", "required member is absent"))
    if "levels" in upgrades:
        _check_number_array(
            upgrades["levels"],
            "upgrades.levels",
            findings,
            minimum=0,
            maximum=2,
            min_items=3,
            max_items=3,
            unique=True,
            integer=True,
        )

    engine = upgrades.get("engine")
    if "engine" in upgrades and not isinstance(engine, dict):
        findings.append(Finding("upgrades.engine", "bad-upgrades-engine", "must be an object"))
    elif isinstance(engine, dict):
        _check_closed(engine, "upgrades.engine", UPGRADE_ENGINE_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("acceleration_factors", "top_speed_factors"):
            if key not in engine:
                findings.append(Finding(_child("upgrades.engine", key), "missing-field", "required member is absent"))
            else:
                _check_number_array(
                    engine[key],
                    _child("upgrades.engine", key),
                    findings,
                    minimum=1.0,
                    min_items=3,
                    max_items=3,
                )

    tires = upgrades.get("tires")
    if "tires" in upgrades and not isinstance(tires, dict):
        findings.append(Finding("upgrades.tires", "bad-upgrades-tires", "must be an object"))
    elif isinstance(tires, dict):
        _check_closed(tires, "upgrades.tires", UPGRADE_TIRES_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("grip_lateral_damping_factors", "drift_exit_blend_divisors"):
            if key not in tires:
                findings.append(Finding(_child("upgrades.tires", key), "missing-field", "required member is absent"))
            else:
                _check_number_array(
                    tires[key],
                    _child("upgrades.tires", key),
                    findings,
                    minimum=1.0,
                    min_items=3,
                    max_items=3,
                )

    chassis = upgrades.get("chassis")
    if "chassis" in upgrades and not isinstance(chassis, dict):
        findings.append(Finding("upgrades.chassis", "bad-upgrades-chassis", "must be an object"))
    elif isinstance(chassis, dict):
        _check_closed(chassis, "upgrades.chassis", UPGRADE_CHASSIS_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("yaw_gain_factors", "impact_speed_loss_factors"):
            if key not in chassis:
                findings.append(Finding(_child("upgrades.chassis", key), "missing-field", "required member is absent"))
            elif key == "yaw_gain_factors":
                _check_number_array(
                    chassis[key],
                    _child("upgrades.chassis", key),
                    findings,
                    minimum=1.0,
                    min_items=3,
                    max_items=3,
                )
            else:
                _check_number_array(
                    chassis[key],
                    _child("upgrades.chassis", key),
                    findings,
                    minimum=0.0,
                    maximum=1.0,
                    min_items=3,
                    max_items=3,
                )

    max_increase = upgrades.get("max_increase_percent")
    if "max_increase_percent" in upgrades and not isinstance(max_increase, dict):
        findings.append(
            Finding("upgrades.max_increase_percent", "bad-upgrades-max-increase", "must be an object")
        )
    elif isinstance(max_increase, dict):
        _check_closed(
            max_increase, "upgrades.max_increase_percent", UPGRADE_MAX_INCREASE_MEMBERS, findings,
            RECIPE_SCHEMA_V1_0_0,
        )
        for key in ("acceleration", "top_speed"):
            if key not in max_increase:
                findings.append(
                    Finding(_child("upgrades.max_increase_percent", key), "missing-field", "required member is absent")
                )
            else:
                _check_number(
                    max_increase[key],
                    _child("upgrades.max_increase_percent", key),
                    findings,
                    minimum=0.0,
                )


def _validate_detachable_parts(document: Mapping[str, Any], findings: list[Finding]) -> None:
    parts = document.get("detachable_parts")
    if not isinstance(parts, list):
        findings.append(Finding("detachable_parts", "bad-detachable-parts", "detachable_parts must be an array"))
        return
    if len(parts) > 3:
        findings.append(Finding("detachable_parts", "too-many-parts", "at most 3 detachable parts"))
    for index, part in enumerate(parts):
        path = _index("detachable_parts", index)
        if not isinstance(part, dict):
            findings.append(Finding(path, "bad-detachable-part", "part must be an object"))
            continue
        _check_closed(part, path, DETACHABLE_PART_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        for key in ("slot", "mesh_id", "lod_ids", "attachment_transform", "impact_region", "thresholds"):
            if key not in part:
                findings.append(Finding(_child(path, key), "missing-field", "required member is absent"))
        if part.get("slot") not in ("front_bumper", "rear_bumper", "rear_wing"):
            findings.append(
                Finding(
                    _child(path, "slot"),
                    "bad-slot",
                    f"must be 'front_bumper', 'rear_bumper' or 'rear_wing' (got {part.get('slot')!r})",
                )
            )
        if "mesh_id" in part:
            _check_string(part["mesh_id"], _child(path, "mesh_id"), findings, nullable=True, min_length=0)
        if "lod_ids" in part:
            lods = part["lod_ids"]
            if not isinstance(lods, list):
                findings.append(Finding(_child(path, "lod_ids"), "bad-lod-ids", "must be an array of strings"))
            else:
                for lod_index, lod in enumerate(lods):
                    if not isinstance(lod, str):
                        findings.append(
                            Finding(_index(_child(path, "lod_ids"), lod_index), "bad-lod-id", "must be a string")
                        )
        for key in ("attachment_transform", "impact_region"):
            if key in part and part[key] is not None and not isinstance(part[key], dict):
                findings.append(Finding(_child(path, key), f"bad-{key}", "must be an object or null"))
        if "thresholds" in part:
            thresholds = part["thresholds"]
            if not isinstance(thresholds, dict):
                findings.append(
                    Finding(_child(path, "thresholds"), "bad-thresholds", "thresholds must be an object")
                )
            else:
                _check_closed(thresholds, _child(path, "thresholds"), THRESHOLD_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
                for key in ("loosen_m_s", "detach_single_m_s", "detach_accumulated_m_s"):
                    if key not in thresholds:
                        findings.append(
                            Finding(_child(_child(path, "thresholds"), key), "missing-field", "required member is absent")
                        )
                    else:
                        _check_number(
                            thresholds[key],
                            _child(_child(path, "thresholds"), key),
                            findings,
                            minimum=0.0,
                        )


def _unknown_paths(document: Mapping[str, Any]) -> list[str]:
    """Dotted paths declared in the document's unknowns list (valid entries only)."""
    paths: list[str] = []
    unknowns = document.get("unknowns")
    if not isinstance(unknowns, list):
        return paths
    for entry in unknowns:
        if isinstance(entry, dict):
            candidate = entry.get("path")
            if isinstance(candidate, str):
                paths.append(candidate)
    return paths


def _validate_unknowns(document: Mapping[str, Any], findings: list[Finding]) -> None:
    unknowns = document.get("unknowns")
    if not isinstance(unknowns, list):
        findings.append(Finding("unknowns", "bad-unknowns", "unknowns must be an array"))
        return
    paths: list[str] = []
    for index, entry in enumerate(unknowns):
        path = _index("unknowns", index)
        if not isinstance(entry, dict):
            findings.append(Finding(path, "bad-unknown", "unknown entry must be an object"))
            continue
        _check_closed(entry, path, UNKNOWN_ENTRY_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0)
        unknown_path = entry.get("path")
        if not isinstance(unknown_path, str) or not UNKNOWN_PATH_RE.fullmatch(unknown_path):
            findings.append(
                Finding(_child(path, "path"), "bad-unknown-path", "path must be a dotted path with optional [index] segments")
            )
        elif not _has_bounded_array_indices(unknown_path):
            findings.append(
                Finding(
                    _child(path, "path"),
                    "bad-unknown-path",
                    f"array index may use at most {MAX_UNKNOWN_INDEX_DIGITS} digits",
                )
            )
        else:
            paths.append(unknown_path)
        if not isinstance(entry.get("reason"), str) or not entry.get("reason"):
            findings.append(Finding(_child(path, "reason"), "bad-unknown-reason", "reason must be a non-empty string"))
        if "blocking" in entry and not isinstance(entry["blocking"], bool):
            findings.append(Finding(_child(path, "blocking"), "bad-unknown-blocking", "blocking must be a boolean"))
        if "until" in entry and entry["until"] is not None and not isinstance(entry["until"], str):
            findings.append(Finding(_child(path, "until"), "bad-unknown-until", "until must be a string or null"))

    for candidate in paths:
        value, found = _resolve_path(document, candidate)
        if not found:
            findings.append(
                Finding(
                    "unknowns",
                    "unresolved-unknown",
                    f"unknown path {candidate!r} does not resolve to any member of this document",
                )
            )
        elif value is not None:
            findings.append(
                Finding(
                    "unknowns",
                    "resolved-but-unknown",
                    f"unknown path {candidate!r} resolves to a determined value; an unknown must resolve to null",
                )
            )

    null_paths: list[str] = []
    _collect_null_paths(document, "", null_paths, root=True)
    for null_path in null_paths:
        explained = any(
            _declared_path_covers(candidate, null_path) for candidate in paths
        )
        if not explained:
            findings.append(
                Finding(
                    null_path,
                    "unlisted-null",
                    "null value must be listed in unknowns with a reason; do not leave an undetermined value unexplained",
                )
            )


def _validate_provenance(document: Mapping[str, Any], findings: list[Finding]) -> None:
    provenance = document.get("provenance")
    if not isinstance(provenance, dict):
        findings.append(Finding("provenance", "bad-provenance", "provenance must be an object"))
        return
    _check_closed(provenance, "provenance", frozenset(PROVENANCE_FIELDS), findings, RECIPE_SCHEMA_V1_0_0)
    for key in PROVENANCE_FIELDS:
        value = provenance.get(key)
        if value is not None and not isinstance(value, str):
            findings.append(Finding(_child("provenance", key), "bad-provenance-field", "must be a string or null"))


def _validate_content_hash(document: Mapping[str, Any], findings: list[Finding]) -> None:
    recorded = document.get("content_hash")
    if not isinstance(recorded, str) or not CONTENT_HASH_RE.match(recorded):
        findings.append(Finding("content_hash", "bad-content-hash", "must look like 'sha256:<64 lowercase hex>'"))
        return
    try:
        actual = content_hash_of(document)
    except CanonicalizationError as exc:
        findings.append(
            Finding(
                "content_hash",
                "content-hash-uncomputable",
                f"the document has no canonical JSON text, so no hash can be recorded: {exc}",
            )
        )
        return
    if recorded != actual:
        findings.append(
            Finding(
                "content_hash",
                "content-hash-mismatch",
                f"recorded hash is {recorded} but the file hashes to {actual}; recompute over canonical JSON with the content_hash member removed",
            )
        )


def _validate_presentation(document: Mapping[str, Any], findings: list[Finding]) -> None:
    """The open presentation subtree: an object, nothing more.

    ``presentation`` is cosmetic (``additionalProperties: true`` in both schema
    versions) and never changes contact or handling, so its keys may be
    arbitrary and its values are not typed here. It is still covered by the
    representability scan, and it is exempt from the null/``unknowns`` honesty
    rule; see ``_collect_null_paths``.
    """
    if "presentation" not in document:
        return
    if not isinstance(document["presentation"], dict):
        findings.append(Finding("presentation", "bad-presentation", "presentation must be an object"))


# ---------------------------------------------------------------------------
# Motor-ready mode
# ---------------------------------------------------------------------------


def _validate_friction_group(document: Mapping[str, Any], findings: list[Finding]) -> None:
    """Motor-ready gate: the 1.1.0 friction group is optional as a pair.

    ``handling.lateral_grip`` and ``handling.drift.rotation`` are either both
    supplied or both omitted: the committed mapper refuses a half group
    because a mixture of friction-limited and legacy unlimited handling is
    never a valid bake, and this preflight refuses the same recipes a baker
    would. When both are supplied they must be objects, not ``null``: the
    mapper reads them as required containers and refuses a null half of the
    pair the same way. Schema mode deliberately leaves the historical
    optional meaning alone, exactly as it does for the five motor inputs.
    """
    if document.get("schema_version") != "1.1.0":
        return
    handling = document.get("handling")
    if not isinstance(handling, dict):
        return  # bad-handling already reports the structural defect
    drift = handling.get("drift")
    has_limits = "lateral_grip" in handling
    has_rotation = isinstance(drift, dict) and "rotation" in drift
    if has_limits != has_rotation:
        for path in ("handling.lateral_grip", "handling.drift.rotation"):
            findings.append(
                Finding(
                    path,
                    "missing-friction-group",
                    "lateral_grip and drift.rotation are optional as a pair; "
                    "supply both or omit both (HandlingRecipeMapper refuses a half group)",
                )
            )
        return
    ceiling_path = "handling.drift.stability_assist_max_slip_deg"
    if not has_limits:
        if isinstance(drift, dict) and drift.get("stability_assist_max_slip_deg") is not None:
            findings.append(Finding(ceiling_path, "missing-friction-group", "a finite stability ceiling requires the friction group"))
        return
    for path, value in (
        ("handling.lateral_grip", handling["lateral_grip"]),
        ("handling.drift.rotation", drift["rotation"]),
    ):
        if not isinstance(value, dict):
            findings.append(
                Finding(
                    path,
                    "bad-object",
                    "the supplied friction group must be an object, not null; "
                    "a baker refuses it rather than substituting typed defaults",
                )
            )
    grip_path = "handling.lateral_grip.grip_m_s2"
    drift_path = "handling.lateral_grip.drift_m_s2"
    bounds: tuple[tuple[str, float, float | None], ...] = (
        (grip_path, 10.0, 18.0),
        (drift_path, 8.0, None),
        ("handling.lateral_grip.understeer_scrub_m_s2", 0.0, 8.0),
        ("handling.drift.rotation.base", 0.0, 1.0),
        ("handling.drift.rotation.steer_gain", 0.0, None),
        ("handling.drift.rotation.throttle_gain", 0.0, None),
        ("handling.drift.rotation.min", 0.0, 1.0),
        (ceiling_path, 50.0, 75.0),
        ("handling.yaw_gain.grip", 0.06, 0.20),
        ("handling.yaw_gain.drift", 0.06, 0.20),
        ("handling.lateral_damping.drift_per_s", 1.5, None),
    )
    numbers: dict[str, float] = {}
    for path, minimum, maximum in bounds:
        value, _found = _resolve_path(document, path)
        if _check_number(value, path, findings, minimum=minimum, maximum=maximum):
            numbers[path] = float(value)
    if grip_path in numbers and drift_path in numbers and numbers[drift_path] > numbers[grip_path]:
        findings.append(Finding(drift_path, "bad-number", "drift limit must not exceed grip limit"))
    yaw, _found = _resolve_path(document, "handling.max_yaw_rate_rad_s")
    yaw_rate = _finite_float(yaw)
    if yaw_rate is not None and ceiling_path in numbers:
        stability_floor = 50.0 + math.degrees(yaw_rate / 60.0) - 1e-9
        if numbers[ceiling_path] < stability_floor:
            findings.append(Finding(ceiling_path, "bad-number", "ceiling is below the one-tick stability lag bound"))


def _validate_motor_ready(document: Mapping[str, Any], findings: list[Finding]) -> None:
    unknown_paths = set(_unknown_paths(document))
    for path in MOTOR_INPUTS:
        value, found = _resolve_path(document, path)
        if not found:
            findings.append(
                Finding(
                    path,
                    "motor-input-missing",
                    "required typed motor input has no source property in this recipe",
                )
            )
            continue
        if value is None:
            findings.append(
                Finding(
                    path,
                    "motor-input-unresolved",
                    "required typed motor input is null/unresolved; a baker must refuse rather than substitute a typed default",
                )
            )
            continue
        if path in unknown_paths:
            findings.append(
                Finding(path, "motor-input-unknown", "required typed motor input is listed in unknowns")
            )
            continue
        if path != "handling.acceleration_curve" or not isinstance(value, list):
            continue
        if not value:
            findings.append(
                Finding(path, "motor-input-empty", "acceleration curve needs at least one authored point")
            )
            continue
        previous_speed: float | None = None
        for index, point in enumerate(value):
            speed_value = point.get("speed_m_s") if isinstance(point, dict) else None
            if not _is_finite_number(speed_value):
                # Malformed points are already reported by schema validation;
                # ordering compares the authored finite speeds only.
                continue
            # Compare the binary64 values the mapper will publish, not the
            # authored Python numbers: distinct integers such as 2**53 and
            # 2**53 + 1 collapse to one float and must not pass as strictly
            # increasing. The representability scan has already refused any
            # literal that cannot survive this conversion exactly.
            speed = float(speed_value)
            if previous_speed is not None and speed <= previous_speed:
                findings.append(
                    Finding(
                        f"{_index(path, index)}.speed_m_s",
                        "motor-input-order",
                        f"runtime speed {speed!r} does not strictly exceed previous runtime "
                        f"speed {previous_speed!r} (authored {_number_text(speed_value)})",
                    )
                )
            previous_speed = speed

    _validate_friction_group(document, findings)
    _validate_motor_ready_source_contract(document, findings)


def _validate_motor_ready_source_contract(
    document: Mapping[str, Any], findings: list[Finding]
) -> None:
    """Motor-ready gate: authored provenance must name the accepted contract.

    A bake manifest claims ``roadstorm.handling_config.<schema_version>`` for
    the recipe it validated. Requiring a version 1.1.0 source to carry that
    same token keeps the claim tied to the authored source instead of silently
    overriding a null or contradictory value. ``schema`` mode leaves the
    historical optional meaning alone; unsupported versions are already
    reported by version dispatch.
    """
    expected = MOTOR_READY_SOURCE_CONTRACTS.get(document.get("schema_version"))
    if expected is None:
        return
    provenance = document.get("provenance")
    if not isinstance(provenance, dict):
        return  # bad-provenance already reports the structural defect
    value = provenance.get("source_contract")
    if value is None:
        findings.append(
            Finding(
                "provenance.source_contract",
                "source-contract-missing",
                f"motor-ready recipes must record the versioned source contract "
                f"{expected!r} so the bake manifest claim agrees with the authored source",
            )
        )
    elif value != expected:
        findings.append(
            Finding(
                "provenance.source_contract",
                "source-contract-mismatch",
                f"authored source contract {value!r} disagrees with the declared "
                f"schema_version {document['schema_version']!r}; expected {expected!r}",
            )
        )


def _validate_bake_preflight(document: Mapping[str, Any], findings: list[Finding]) -> None:
    """Typed-resource checks a baker makes, run in motor-ready mode only.

    These are stricter than the source schema on purpose. The source contract
    accepts any nonempty revision and a stable ID under the JSON-Schema match;
    ``DefinitionIdentity`` requires a MAJOR.MINOR.PATCH revision and a
    whole-string match on the derived ``<car_id>.handling`` identity. Reporting
    them here keeps the source documents historical while motor-ready mode
    stops short of promising a complete typed bake: a recipe that passes this
    mode is necessary for baking, not sufficient for it.
    """
    revision = document.get("revision")
    if isinstance(revision, str) and revision and not REVISION_RE.fullmatch(revision):
        findings.append(
            Finding(
                "revision",
                "bad-revision-format",
                f"revision {revision!r} is not MAJOR.MINOR.PATCH without leading zeros; "
                "DefinitionIdentity would refuse the derived typed resource",
            )
        )
    car_id = document.get("car_id")
    if isinstance(car_id, str) and car_id:
        derived = car_id + HANDLING_ID_SUFFIX
        if not DEFINITION_ID_RE.fullmatch(derived):
            findings.append(
                Finding(
                    "car_id",
                    "bad-handling-id",
                    f"derived typed identity {derived!r} would fail DefinitionIdentity's "
                    "whole-string stable-ID match",
                )
            )


# ---------------------------------------------------------------------------
# Document-level validation
# ---------------------------------------------------------------------------


def validate_recipe_document(
    document: Mapping[str, Any],
    *,
    mode: str = DEFAULT_MODE,
) -> list[Finding]:
    """Validate a parsed recipe document and return findings (empty = valid)."""
    findings: list[Finding] = []

    # Structural boundary first: every traversal below is recursive. A
    # document deeper than the policy is refused before representability,
    # canonicalization or hashing can exhaust the interpreter stack.
    depth, deep_path = _deepest_nesting(document)
    if depth > MAX_NESTING_DEPTH:
        findings.append(
            Finding(
                deep_path,
                "nesting-too-deep",
                f"document nesting exceeds the supported maximum of "
                f"{MAX_NESTING_DEPTH} containers; refusing before traversal",
            )
        )
        return findings

    # Refuse unrepresentable values first: they have no canonical text, so no
    # semantic check or hash could be meaningful. This covers the whole
    # document, including the open presentation subtree.
    _scan_representability(document, "", findings)

    for field in ROOT_REQUIRED:
        if field not in document:
            findings.append(Finding(field, "missing-field", "required member is absent"))

    version = document.get("schema_version")
    if version not in SUPPORTED_VERSIONS:
        findings.append(
            Finding(
                "schema_version",
                "unsupported-schema-version",
                f"must be one of {list(SUPPORTED_VERSIONS)} (got {version!r}); versions are never migrated",
            )
        )
        return findings

    _check_closed(document, "", ROOT_MEMBERS, findings, RECIPE_SCHEMA_V1_0_0 if version == "1.0.0" else RECIPE_SCHEMA_V1_1_0)

    if "car_id" in document:
        car_id = document["car_id"]
        if not isinstance(car_id, str) or not STABLE_ID_RE.match(car_id):
            findings.append(Finding("car_id", "bad-car-id", "must be a stable semantic ID matching the common schema pattern"))
    if "display_name" in document:
        _check_string(document["display_name"], "display_name", findings)
    if "revision" in document:
        _check_string(document["revision"], "revision", findings)
    if "status" in document and document["status"] not in STATUSES:
        findings.append(
            Finding("status", "bad-status", f"must be one of {list(STATUSES)} (got {document['status']!r})")
        )

    _validate_presentation(document, findings)
    _validate_units(document, findings)
    _validate_coordinate_frame(document, findings)
    _validate_dimensions(document, findings)
    if "mass_kg" in document:
        _check_number(document["mass_kg"], "mass_kg", findings, exclusive_minimum=0.0)
    _validate_contact_proxy(document, findings)
    _validate_engine(document, findings)
    _validate_handling(document, version, findings)
    _validate_upgrades(document, findings)
    _validate_detachable_parts(document, findings)
    _validate_unknowns(document, findings)
    _validate_provenance(document, findings)
    _validate_content_hash(document, findings)

    if mode == "motor-ready":
        _validate_motor_ready(document, findings)
        _validate_bake_preflight(document, findings)

    return findings


def validate_recipe_file(path: Path, *, mode: str = DEFAULT_MODE) -> list[Finding]:
    """Load and validate one recipe file."""
    document, findings = load_json_document(path)
    if document is None:
        return findings
    findings.extend(validate_recipe_document(document, mode=mode))
    return findings


# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------


def _default_root() -> Path:
    # tools/car_recipe_schema/validate_car_recipe.py -> repository root
    return Path(__file__).resolve().parents[2]


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Validate Roadstorm car handling source recipes against "
            "schemas/handling_config.schema.json (1.0.0) or "
            "schemas/handling_config_v1_1.schema.json (1.1.0)."
        ),
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="recipe files or directories (default: fixtures/car_recipe/positive under the repository root)",
    )
    parser.add_argument(
        "--mode",
        choices=MODES,
        default=DEFAULT_MODE,
        help="schema = historical validity only; motor-ready = also refuse missing/unresolved motor inputs (default)",
    )
    parser.add_argument("--root", type=Path, default=None, help="repository root (default: inferred from this script)")
    args = parser.parse_args(argv)

    root = args.root.resolve() if args.root else _default_root()
    if not root.is_dir():
        print(f"error: root {root} is not a directory", file=sys.stderr)
        return 2

    targets = args.paths or [root / "fixtures" / "car_recipe" / "positive"]

    findings: list[Finding] = []
    checked = 0
    unreadable = False
    for target in targets:
        resolved = target if target.is_absolute() else root / target
        if resolved.is_dir():
            files = sorted(resolved.rglob("*.json"))
            if not files:
                print(f"error: no recipe files in {resolved}", file=sys.stderr)
                return 2
            for path in files:
                file_findings = validate_recipe_file(path, mode=args.mode)
                findings.extend(file_findings)
                if any(f.code == "unreadable-file" for f in file_findings):
                    unreadable = True
                checked += 1
        elif resolved.is_file():
            file_findings = validate_recipe_file(resolved, mode=args.mode)
            findings.extend(file_findings)
            if any(f.code == "unreadable-file" for f in file_findings):
                unreadable = True
            checked += 1
        else:
            print(f"error: {resolved} is not a readable file or directory", file=sys.stderr)
            return 2

    errors = [finding for finding in findings if finding.is_error]
    warnings = [finding for finding in findings if not finding.is_error]
    for finding in findings:
        print(finding)
    print(
        f"checked {checked} recipe file(s) in mode {args.mode!r}: "
        f"{len(errors)} error(s), {len(warnings)} warning(s)"
    )
    if unreadable:
        return 2
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
