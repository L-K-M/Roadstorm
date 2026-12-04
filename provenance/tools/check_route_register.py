#!/usr/bin/env python3
"""Cross-check authoring and review routes against the provenance route register.

The register is two files that must agree: the human-readable
``provenance/PROVIDER_TERMS.md`` (one table row per route, with its terms
status) and the machine-readable ``provenance/routes.json`` (attribution rules
for the same routes). A route counts as registered only when it appears in
both with the same status.

Sources checked:

* ``assets/manifest.json`` authoring fields (provider/model/route) and
  disposition notes/limitations against the recorded owner-direction status;
* every review report under ``review/`` (filename route tokens plus the
  report's own self-identification in its first lines, or an explicit,
  documented attribution in ``routes.json``);
* evidence filenames under ``docs/evidence/`` (route-name words);
* route identifiers written in reviews, evidence, ``docs/STATUS.md`` and
  ``docs/IMPLEMENTATION_LOG.md`` (``PI_PROVIDER=x``, ``VIBE_ACTIVE_MODEL=x``,
  ``codex exec -m x``, ``claude --model x`` and namespaced model IDs such as
  ``opencode/<model>``);
* the SHA-256 of every terms capture listed in a ``CAPTURES.json`` under
  ``provenance/provider_terms/``.

Exit status: 0 when no route is unregistered and the register is consistent,
1 when any finding is reported, 2 when a required input is missing or invalid.
Standard library only. This tool attributes routes and checks manifest text
against the recorded disposition; it verifies no terms and grants no rights.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import sys
from dataclasses import dataclass, field

EXIT_OK = 0
EXIT_FINDINGS = 1
EXIT_INPUT_ERROR = 2

ROUTES_PATH = "provenance/routes.json"
REGISTER_PATH = "provenance/PROVIDER_TERMS.md"
MANIFEST_PATH = "assets/manifest.json"
REVIEW_DIR = "review"
EVIDENCE_DIR = "docs/evidence"
EXTRA_LOGS = ("docs/STATUS.md", "docs/IMPLEMENTATION_LOG.md")
TERMS_DIR = "provenance/provider_terms"

# Reviews identify themselves near the top; later text often cites other
# reviewers' reports, so attribution reads only this many leading lines.
HEADER_LINES = 60

# First-column headings of PROVIDER_TERMS.md tables whose rows are routes.
REGISTER_TABLE_HEADINGS = {"route id", "route"}
ROUTE_ID_CELL = re.compile(r"^`([a-z0-9]+(?:-[a-z0-9]+)*)`$")

NAMESPACES = (
    "opencode", "zai-coding-plan", "stepfun-ai-step-plan", "venice", "longcat",
    "stepfun", "openrouter", "zai", "openai", "anthropic", "mistral", "deepseek",
    "codex-longcat",
)
FILE_SUFFIXES = (".md", ".json", ".txt", ".html", ".py", ".gd", ".log", ".sh")
IDENTIFIER_PATTERNS = (
    ("pi", re.compile(r"PI_PROVIDER=([A-Za-z0-9_.-]+)")),
    ("vibe", re.compile(r"VIBE_ACTIVE_MODEL=([A-Za-z0-9_.-]+)")),
    ("codex", re.compile(r"codex exec\b[^\n`]*?\s-m\s+([A-Za-z0-9_.-]+)")),
    ("claude-cli", re.compile(r"\bclaude\s+(?:-p\s+)?--model\s+([A-Za-z0-9_.-]+)")),
    (None, re.compile(
        r"(?<![\w/.-])(" + "|".join(re.escape(n) for n in NAMESPACES)
        + r")/([A-Za-z0-9][A-Za-z0-9._-]*)(?![\w/])")),
)


class InputError(Exception):
    """A required input is missing or malformed; the check cannot run."""


@dataclass
class Route:
    id: str
    status: str
    roles: list
    family: str | None
    terms: list
    identifiers: set
    manifest_keys: list
    header_patterns: list


@dataclass
class Report:
    findings: list = field(default_factory=list)
    unregistered: list = field(default_factory=list)
    attributions: dict = field(default_factory=dict)
    counts: dict = field(default_factory=dict)

    def finding(self, kind: str, where: str, detail: str, unregistered: bool = False) -> None:
        item = {"kind": kind, "where": where, "detail": detail}
        self.findings.append(item)
        if unregistered:
            self.unregistered.append(item)


def _normalize_status(text: str) -> str:
    return re.sub(r"\s*/\s*", "/", text.replace("*", "")).upper()


def _read_text(root: pathlib.Path, rel: str) -> str:
    path = root / rel
    if not path.is_file():
        raise InputError(f"required input missing: {rel}")
    return path.read_text(encoding="utf-8")


def load_routes(root: pathlib.Path) -> tuple[dict, dict]:
    try:
        data = json.loads(_read_text(root, ROUTES_PATH))
    except json.JSONDecodeError as exc:
        raise InputError(f"{ROUTES_PATH} is not valid JSON: {exc}") from exc
    if data.get("schema") != "roadstorm.route_register.v1":
        raise InputError(f"{ROUTES_PATH}: unexpected schema {data.get('schema')!r}")

    statuses = set(data.get("statuses", []))
    families = data.get("families", {})
    routes = {}
    for raw in data.get("routes", []):
        rid = raw.get("id")
        if not rid or rid in routes:
            raise InputError(f"{ROUTES_PATH}: missing or duplicate route id {rid!r}")
        if raw.get("status") not in statuses:
            raise InputError(f"{ROUTES_PATH}: route {rid} has unknown status {raw.get('status')!r}")
        family = raw.get("family")
        if family is not None and family not in families:
            raise InputError(f"{ROUTES_PATH}: route {rid} has unknown family {family!r}")
        try:
            patterns = [re.compile(p, re.I) for p in raw.get("header_patterns", [])]
        except re.error as exc:
            raise InputError(f"{ROUTES_PATH}: route {rid} has an invalid pattern: {exc}") from exc
        routes[rid] = Route(
            id=rid,
            status=raw["status"],
            roles=list(raw.get("roles", [])),
            family=family,
            terms=list(raw.get("terms", [])),
            identifiers={i.lower() for i in raw.get("identifiers", [])},
            manifest_keys=list(raw.get("manifest_keys", [])),
            header_patterns=patterns,
        )
    return data, routes


def parse_register_rows(text: str) -> dict:
    """Return {route_id: [row text, ...]} from route tables in PROVIDER_TERMS.md."""
    rows: dict = {}
    in_route_table = False
    previous_was_table = False
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|"):
            in_route_table = False
            previous_was_table = False
            continue
        cells = [c.strip() for c in stripped.strip("|").split("|")]
        if not previous_was_table:
            in_route_table = cells[0].lower() in REGISTER_TABLE_HEADINGS
            previous_was_table = True
            continue
        previous_was_table = True
        if not in_route_table or set(cells[0]) <= set("-: "):
            continue
        match = ROUTE_ID_CELL.match(cells[0])
        if match:
            rows.setdefault(match.group(1), []).append(stripped)
    return rows


def check_register(root: pathlib.Path, routes: dict, report: Report) -> None:
    rows = parse_register_rows(_read_text(root, REGISTER_PATH))
    for rid, route in routes.items():
        if rid not in rows:
            report.finding("register-row-missing", REGISTER_PATH,
                           f"route {rid} has no {REGISTER_PATH} row", unregistered=True)
            continue
        wanted = _normalize_status(route.status)
        if not any(wanted in _normalize_status(r) for r in rows[rid]):
            report.finding("register-status-mismatch", REGISTER_PATH,
                           f"no {rid} row states status {route.status}")
        for term in route.terms:
            if not (root / term).is_file():
                report.finding("terms-intake-missing", ROUTES_PATH,
                               f"route {rid} cites missing terms record {term}")
    for rid in sorted(set(rows) - set(routes)):
        report.finding("routes-json-missing", ROUTES_PATH,
                       f"{REGISTER_PATH} row {rid} has no {ROUTES_PATH} entry")
    report.counts["register_rows"] = len(rows)


def check_manifest_disposition(manifest: dict, data: dict, report: Report) -> None:
    resolved = set(data.get("resolved_route_open_items", []))
    if not resolved:
        return
    for item in manifest.get("open_items", []):
        if item in resolved:
            report.finding("manifest-disposition-stale-open-item", MANIFEST_PATH,
                           f"{item} is listed open but its route disposition is resolved")

    stale = (
        re.compile(r"\bOI-0[23]\b[^.\n]{0,120}\bremain(?:s)? open\b", re.I),
        re.compile(r"\bremain(?:s)? open\b[^.\n]{0,120}\bOI-0[23]\b", re.I),
        re.compile(r"\bpending owner disposition\b", re.I),
        re.compile(r"\bunknown legal origin remains blocking\b", re.I),
    )
    entries = [(MANIFEST_PATH, "notes", manifest.get("notes", []))]
    for asset in manifest.get("assets", []):
        entries.append((f"{MANIFEST_PATH}:{asset.get('id', '<no id>')}", "limitations",
                        (asset.get("review") or {}).get("limitations", [])))
    for where, field, values in entries:
        disposition_notes = 0
        for value in values:
            if not isinstance(value, str):
                continue
            if "COMPATIBLE-WITH-CONDITIONS" in value:
                disposition_notes += 1
            if any(pattern.search(value) for pattern in stale):
                report.finding("manifest-disposition-stale-text", f"{where}:{field}",
                               f"text conflicts with the {data.get('owner_direction_date', 'recorded')} "
                               f"route disposition: {value}")
        if disposition_notes > 1:
            report.finding("manifest-disposition-duplicate", f"{where}:{field}",
                           "multiple route-disposition limitations repeat the same decision")


def check_manifest(root: pathlib.Path, data: dict, routes: dict, report: Report) -> None:
    try:
        manifest = json.loads(_read_text(root, MANIFEST_PATH))
    except json.JSONDecodeError as exc:
        raise InputError(f"{MANIFEST_PATH} is not valid JSON: {exc}") from exc
    assets = manifest.get("assets")
    if not isinstance(assets, list):
        raise InputError(f"{MANIFEST_PATH}: 'assets' is not a list")

    for asset in assets:
        aid = asset.get("id", "<no id>")
        authoring = asset.get("authoring") or {}
        where = f"{MANIFEST_PATH}:{aid}"
        described = ", ".join(f"{k}={authoring.get(k)!r}" for k in ("provider", "model", "route"))
        if str(authoring.get("provider", "unknown")).lower() == "unknown":
            report.finding("manifest-route-unknown", where,
                           f"authoring provider is unknown ({described})", unregistered=True)
            continue
        matches = [
            r for r in routes.values()
            for key in r.manifest_keys
            if all(authoring.get(k) == v for k, v in key.items())
        ]
        matched_ids = sorted({r.id for r in matches})
        if not matched_ids:
            report.finding("manifest-route-unregistered", where,
                           f"no registered route matches {described}", unregistered=True)
        elif len(matched_ids) > 1:
            report.finding("manifest-route-ambiguous", where,
                           f"{described} matches {matched_ids}")
        else:
            route = routes[matched_ids[0]]
            if "authoring" not in route.roles:
                report.finding("manifest-route-role", where,
                               f"route {route.id} is not registered for authoring")
            report.attributions[where] = route.id
    report.counts["manifest_assets"] = len(assets)
    check_manifest_disposition(manifest, data, report)


def _tokens(stem: str) -> list:
    return [t for t in re.split(r"[-_.]+", stem.lower()) if t]


def _families_in(tokens: list, families: dict) -> set:
    return {fam for fam, words in families.items() for t in tokens if t in words}


def _header(path: pathlib.Path) -> str:
    with path.open(encoding="utf-8") as handle:
        lines = [next(handle, "") for _ in range(HEADER_LINES)]
    return re.sub(r"\s+", " ", "".join(lines).replace("**", ""))


def _check_lexicon(rel: str, tokens: list, data: dict, report: Report) -> None:
    family_words = {w for words in data["families"].values() for w in words}
    for token in tokens:
        if token in data.get("route_name_lexicon", []) and token not in family_words:
            report.finding("filename-route-word-unregistered", rel,
                           f"route word {token!r} maps to no registered route family",
                           unregistered=True)


def check_reviews(root: pathlib.Path, data: dict, routes: dict, report: Report) -> None:
    review_root = root / REVIEW_DIR
    if not review_root.is_dir():
        raise InputError(f"required input missing: {REVIEW_DIR}/")
    overrides = data.get("review_attributions", {})
    for rel, entry in overrides.items():
        if not (root / rel).is_file():
            report.finding("attribution-stale", ROUTES_PATH, f"attribution names missing file {rel}")
        if entry.get("route") not in routes:
            report.finding("attribution-route-unknown", ROUTES_PATH,
                           f"{rel} is attributed to unregistered route {entry.get('route')!r}",
                           unregistered=True)
        if not entry.get("basis"):
            report.finding("attribution-basis-missing", ROUTES_PATH, f"{rel} has no recorded basis")

    files = sorted(p for p in review_root.rglob("*.md"))
    for path in files:
        rel = path.relative_to(root).as_posix()
        tokens = _tokens(path.stem)
        families = _families_in(tokens, data["families"])
        _check_lexicon(rel, tokens, data, report)

        if rel in overrides:
            rid = overrides[rel].get("route")
            if rid in routes:
                report.attributions[rel] = rid
            continue

        header = _header(path)
        matches = [r for r in routes.values() if any(p.search(header) for p in r.header_patterns)]
        candidates = [r for r in matches if r.family in families] if families else matches
        if len(candidates) == 1:
            report.attributions[rel] = candidates[0].id
        elif not candidates:
            hint = f"; header matched {[r.id for r in matches]}" if matches else ""
            report.finding("review-unattributed", rel,
                           f"no registered route self-identifies in the first {HEADER_LINES} lines"
                           f" (filename families {sorted(families)}){hint}", unregistered=True)
        else:
            report.finding("review-ambiguous", rel,
                           f"header matches several routes {[r.id for r in candidates]};"
                           " add a documented review_attributions entry")
    report.counts["review_files"] = len(files)


def check_evidence_filenames(root: pathlib.Path, data: dict, report: Report) -> None:
    evidence_root = root / EVIDENCE_DIR
    if not evidence_root.is_dir():
        raise InputError(f"required input missing: {EVIDENCE_DIR}/")
    files = sorted(evidence_root.rglob("*.md"))
    for path in files:
        _check_lexicon(path.relative_to(root).as_posix(), _tokens(path.stem), data, report)
    report.counts["evidence_files"] = len(files)


def _identifiers(text: str):
    for lineno, line in enumerate(text.splitlines(), 1):
        for prefix, pattern in IDENTIFIER_PATTERNS:
            for match in pattern.finditer(line):
                if prefix is None:
                    model = match.group(2).rstrip(".-")
                    if model.lower().endswith(FILE_SUFFIXES):
                        continue
                    yield lineno, f"{match.group(1)}/{model}".lower()
                else:
                    yield lineno, f"{prefix}:{match.group(1).rstrip('.')}".lower()


def check_identifiers(root: pathlib.Path, routes: dict, report: Report) -> None:
    known = {i: r.id for r in routes.values() for i in r.identifiers}
    paths = sorted((root / REVIEW_DIR).rglob("*.md")) + sorted((root / EVIDENCE_DIR).rglob("*.md"))
    paths += [root / p for p in EXTRA_LOGS if (root / p).is_file()]
    seen = 0
    for path in paths:
        rel = path.relative_to(root).as_posix()
        for lineno, ident in _identifiers(path.read_text(encoding="utf-8")):
            seen += 1
            if ident not in known:
                report.finding("identifier-unregistered", f"{rel}:{lineno}",
                               f"route identifier {ident!r} is not registered", unregistered=True)
    report.counts["identifiers"] = seen


def check_captures(root: pathlib.Path, report: Report) -> None:
    checked = 0
    for log in sorted((root / TERMS_DIR).rglob("CAPTURES.json")):
        rel_dir = log.parent
        try:
            entries = json.loads(log.read_text(encoding="utf-8"))["captures"]
        except (json.JSONDecodeError, KeyError, TypeError) as exc:
            report.finding("capture-log-invalid", log.relative_to(root).as_posix(), str(exc))
            continue
        for entry in entries:
            target = rel_dir / entry.get("file", "")
            where = target.relative_to(root).as_posix()
            if not target.is_file():
                report.finding("capture-missing", where, "listed capture file is absent")
                continue
            digest = hashlib.sha256(target.read_bytes()).hexdigest()
            if digest != entry.get("sha256"):
                report.finding("capture-hash-mismatch", where,
                               f"sha256 {digest} != recorded {entry.get('sha256')}")
            checked += 1
    report.counts["captures"] = checked


def run(root: pathlib.Path) -> Report:
    data, routes = load_routes(root)
    report = Report()
    check_register(root, routes, report)
    check_manifest(root, data, routes, report)
    check_reviews(root, data, routes, report)
    check_evidence_filenames(root, data, report)
    check_identifiers(root, routes, report)
    check_captures(root, report)
    usage: dict = {}
    for rid in report.attributions.values():
        usage[rid] = usage.get(rid, 0) + 1
    report.counts["route_usage"] = dict(sorted(usage.items()))
    return report


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", default=pathlib.Path(__file__).resolve().parents[2],
                        type=pathlib.Path, help="repository root (default: this checkout)")
    parser.add_argument("--json", action="store_true", help="print the full report as JSON")
    args = parser.parse_args(argv)

    try:
        report = run(args.root.resolve())
    except InputError as exc:
        print(f"route-register: input error: {exc}", file=sys.stderr)
        return EXIT_INPUT_ERROR

    if args.json:
        print(json.dumps({"counts": report.counts, "attributions": report.attributions,
                          "findings": report.findings}, indent=2))
    else:
        for key, value in report.counts.items():
            if key != "route_usage":
                print(f"{key}: {value}")
        for rid, count in report.counts["route_usage"].items():
            print(f"  attributed to {rid}: {count}")
        for item in report.findings:
            print(f"FINDING {item['kind']}: {item['where']}: {item['detail']}")
    print(f"unregistered routes: {len(report.unregistered)}")
    print(f"register findings: {len(report.findings)}")
    return EXIT_FINDINGS if report.findings else EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
