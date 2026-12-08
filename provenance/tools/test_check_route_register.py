#!/usr/bin/env python3
"""Tests for check_route_register.py (standard library only).

Run from anywhere: ``python3 -I provenance/tools/test_check_route_register.py``.
The first test runs the real checkout and is the acceptance check: it fails
when any review report, manifest authoring entry, evidence filename or route
identifier names a route that is not in both PROVIDER_TERMS.md and routes.json.
The other tests build small fixture trees to prove each failure is detected.
"""

from __future__ import annotations

import contextlib
import hashlib
import importlib.util
import io
import json
import pathlib
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[1]

_spec = importlib.util.spec_from_file_location("check_route_register", HERE / "check_route_register.py")
crr = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(crr)

ROUTES = {
    "schema": "roadstorm.route_register.v1",
    "statuses": ["VERIFIED", "COMPATIBLE-WITH-CONDITIONS", "UNKNOWN/BLOCKING"],
    "owner_direction_date": "2026-12-04",
    "resolved_route_open_items": ["OI-02", "OI-03"],
    "families": {"alpha": ["alpha"], "beta": ["beta"]},
    "route_name_lexicon": ["alpha", "beta", "gamma"],
    "routes": [
        {"id": "pi-alpha", "status": "COMPATIBLE-WITH-CONDITIONS", "roles": ["authoring", "review"],
         "family": "alpha", "terms": [], "identifiers": ["pi:alpha", "alpha/model-1"],
         "manifest_keys": [{"provider": "pi-alpha"}], "header_patterns": ["PI_PROVIDER=alpha"]},
        {"id": "beta-cli", "status": "UNKNOWN/BLOCKING", "roles": ["review"],
         "family": "beta", "terms": [], "identifiers": [], "manifest_keys": [],
         "header_patterns": ["Beta CLI"]},
    ],
    "review_attributions": {},
}

REGISTER = """# Register

| Route ID | Service | Verification |
| --- | --- | --- |
| `pi-alpha` | Alpha via Pi | **COMPATIBLE-WITH-CONDITIONS** |
| `beta-cli` | Beta CLI | **UNKNOWN / BLOCKING** |

| Capture directory | Notes |
| --- | --- |
| `not-a-route` | ignored because the first heading is not a route heading |
"""

MANIFEST = {"assets": [{"id": "font.one", "authoring": {"provider": "pi-alpha", "model": "m", "route": "pi"}}]}


class FixtureTree:
    """A minimal repository tree that passes the check until a test breaks it."""

    def __init__(self, base: pathlib.Path):
        self.root = base
        self.routes = json.loads(json.dumps(ROUTES))
        self.write("provenance/PROVIDER_TERMS.md", REGISTER)
        self.write("assets/manifest.json", json.dumps(MANIFEST))
        self.write("review/implementation/m1-check-alpha-1234567.md", "Reviewer: PI_PROVIDER=alpha\n")
        self.write("review/implementation/m1-check-beta-89abcde.md", "Reviewer: Beta CLI\n")
        self.write("docs/evidence/m1-decision-20261203.md", "Reviewed with `alpha/model-1`.\n")
        self.save_routes()

    def write(self, rel: str, text: str) -> pathlib.Path:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def save_routes(self) -> None:
        self.write("provenance/routes.json", json.dumps(self.routes))

    def run(self) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = crr.main(["--root", str(self.root), "--json"])
        return code, out.getvalue()


class LiveCheckout(unittest.TestCase):
    def test_owner_disposition_is_reflected_without_claiming_verification(self):
        _, routes = crr.load_routes(REPO)
        unknown = {"unknown-82923d41", "unknown-j47-glm54"}
        self.assertEqual(set(routes) - unknown,
                         {rid for rid, route in routes.items()
                          if route.status == "COMPATIBLE-WITH-CONDITIONS"})
        self.assertEqual({rid for rid, route in routes.items()
                          if route.status == "UNKNOWN/BLOCKING"}, unknown)
        self.assertNotIn("VERIFIED", {route.status for route in routes.values()})

    def test_live_checkout_has_zero_unregistered_routes(self):
        report = crr.run(REPO)
        details = "\n".join(f"{f['kind']}: {f['where']}: {f['detail']}" for f in report.findings)
        self.assertEqual(report.findings, [], details)
        self.assertGreater(report.counts["review_files"], 0)
        self.assertGreater(report.counts["manifest_assets"], 0)
        self.assertEqual(len(report.attributions),
                         report.counts["review_files"] + report.counts["manifest_assets"])


class FixtureChecks(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tree = FixtureTree(pathlib.Path(self._tmp.name))

    def tearDown(self):
        self._tmp.cleanup()

    def assertFinding(self, kind: str):
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_FINDINGS, out)
        self.assertIn(f'"kind": "{kind}"', out)
        return out

    def test_clean_fixture_passes(self):
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_OK, out)
        self.assertIn("unregistered routes: 0", out)

    def test_review_from_unknown_route_fails(self):
        self.tree.write("review/implementation/m1-check-gamma-0000000.md", "Reviewer: Gamma via Delta\n")
        out = self.assertFinding("review-unattributed")
        self.assertIn("gamma", out)

    def test_ambiguous_review_header_fails(self):
        self.tree.write("review/x-1111111.md", "Reviewer: Beta CLI with PI_PROVIDER=alpha\n")
        self.assertFinding("review-ambiguous")

    def test_documented_attribution_resolves_ambiguity(self):
        self.tree.write("review/x-1111111.md", "Reviewer: Beta CLI with PI_PROVIDER=alpha\n")
        self.tree.routes["review_attributions"] = {
            "review/x-1111111.md": {"route": "beta-cli", "basis": "decision record names Beta"}}
        self.tree.save_routes()
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_OK, out)

    def test_filename_family_must_match_header(self):
        self.tree.write("review/implementation/m1-check-beta-2222222.md", "Reviewer: PI_PROVIDER=alpha\n")
        self.assertFinding("review-unattributed")

    def test_manifest_with_unregistered_provider_fails(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["assets"].append({"id": "audio.two", "authoring": {"provider": "newcode", "model": "x"}})
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-route-unregistered")

    def test_manifest_with_unknown_provider_fails(self):
        manifest = {"assets": [{"id": "model.three", "authoring": {"provider": "unknown"}}]}
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-route-unknown")

    def test_manifest_resolved_open_item_fails(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["open_items"] = ["OI-01", "OI-03"]
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-disposition-stale-open-item")

    def test_manifest_stale_disposition_text_fails(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["notes"] = ["OI-02 and OI-03 remain open."]
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-disposition-stale-text")

    def test_manifest_pending_owner_disposition_fails(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["assets"][0]["review"] = {"limitations": ["Pending owner disposition."]}
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-disposition-stale-text")

    def test_manifest_blanket_unknown_legal_origin_fails(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["notes"] = ["Unknown legal origin remains blocking."]
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-disposition-stale-text")

    def test_manifest_duplicate_disposition_limitations_fail(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["assets"][0]["review"] = {"limitations": [
            "The route is COMPATIBLE-WITH-CONDITIONS; account facts are unknown.",
            "The route is COMPATIBLE-WITH-CONDITIONS; legal facts are unverified."]}
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        self.assertFinding("manifest-disposition-duplicate")

    def test_manifest_current_disposition_passes(self):
        manifest = json.loads(json.dumps(MANIFEST))
        manifest["notes"] = ["Identified routes are COMPATIBLE-WITH-CONDITIONS; "
                             "account and legal facts remain unverified."]
        manifest["open_items"] = ["OI-01"]
        manifest["assets"][0]["review"] = {"limitations": [
            "The route is COMPATIBLE-WITH-CONDITIONS; actual notice and review gates remain."]}
        self.tree.write("assets/manifest.json", json.dumps(manifest))
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_OK, out)

    def test_route_without_register_row_fails(self):
        self.tree.write("provenance/PROVIDER_TERMS.md", REGISTER.replace("| `beta-cli` |", "| beta-cli |"))
        self.assertFinding("register-row-missing")

    def test_register_row_without_routes_entry_fails(self):
        self.tree.write("provenance/PROVIDER_TERMS.md",
                        REGISTER + "\n| Route ID | X |\n| --- | --- |\n| `ghost-route` | UNKNOWN/BLOCKING |\n")
        self.assertFinding("routes-json-missing")

    def test_status_mismatch_fails(self):
        self.tree.write("provenance/PROVIDER_TERMS.md", REGISTER.replace("**UNKNOWN / BLOCKING**", "**VERIFIED**"))
        self.assertFinding("register-status-mismatch")

    def test_evidence_filename_with_unregistered_route_word_fails(self):
        self.tree.write("docs/evidence/m1-gamma-review-20261203.md", "text\n")
        self.assertFinding("filename-route-word-unregistered")

    def test_unregistered_identifier_in_evidence_fails(self):
        self.tree.write("docs/evidence/m1-decision-20261203.md", "Ran with PI_PROVIDER=newprov.\n")
        out = self.assertFinding("identifier-unregistered")
        self.assertIn("pi:newprov", out)

    def test_path_like_identifier_is_ignored(self):
        self.tree.write("docs/evidence/m1-decision-20261203.md", "See provider_terms/pi-longcat/INTAKE.md and longcat/work/x.\n")
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_OK, out)

    def test_capture_hash_mismatch_fails(self):
        capture = self.tree.write("provenance/provider_terms/alpha/terms.html", "<p>terms</p>")
        digest = hashlib.sha256(capture.read_bytes()).hexdigest()
        log = {"captures": [{"file": "terms.html", "sha256": digest}]}
        self.tree.write("provenance/provider_terms/alpha/CAPTURES.json", json.dumps(log))
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_OK, out)
        capture.write_text("<p>changed</p>", encoding="utf-8")
        self.assertFinding("capture-hash-mismatch")

    def test_missing_manifest_is_an_input_error(self):
        (self.tree.root / "assets/manifest.json").unlink()
        code, out = self.tree.run()
        self.assertEqual(code, crr.EXIT_INPUT_ERROR, out)
        self.assertIn("assets/manifest.json", out)

    def add_harness_route(self) -> None:
        # A second route for the same model family, reached through another harness.
        self.tree.routes["routes"].append(
            {"id": "oc-alpha", "status": "COMPATIBLE-WITH-CONDITIONS", "roles": ["review"],
             "family": "alpha", "terms": [], "identifiers": ["alpha-ns/model-1"], "manifest_keys": [],
             "header_patterns": ["Alpha Model 1 (via|through) OC", "alpha-ns/model-1"]})
        self.tree.save_routes()
        self.tree.write("provenance/PROVIDER_TERMS.md", REGISTER
                        + "\n| Route ID | Service | Verification |\n| --- | --- | --- |\n"
                          "| `oc-alpha` | Alpha through OC | **COMPATIBLE-WITH-CONDITIONS** |\n")

    def test_explicit_harness_header_and_identifier_attribute_to_that_route(self):
        self.add_harness_route()
        self.tree.write("review/x-3333333.md", "Reviewer route: Alpha Model 1 via OC\n")
        self.tree.write("review/implementation/x-alpha-4444444.md", "Reviewer: Model 1 (`alpha-ns/model-1`)\n")
        self.tree.write("docs/evidence/m1-decision-20261204.md", "Reviewer route: Alpha Model 1 through OC\n")
        out = self.tree.run()[1]
        self.assertNotIn('"kind"', out)
        attributions = json.JSONDecoder().raw_decode(out)[0]["attributions"]
        self.assertEqual(attributions["review/x-3333333.md"], "oc-alpha")
        self.assertEqual(attributions["review/implementation/x-alpha-4444444.md"], "oc-alpha")

    def test_model_name_alone_does_not_attribute(self):
        self.add_harness_route()
        self.tree.write("review/implementation/x-alpha-5555555.md", "# Alpha Model 1 review rounds\n")
        self.tree.write("review/x-6666666.md", "Alpha Model 1 via an unstated harness\n")
        out = self.assertFinding("review-unattributed")
        self.assertEqual(out.count('"kind": "review-unattributed"'), 2)

    def test_stale_attribution_fails(self):
        self.tree.routes["review_attributions"] = {"review/gone.md": {"route": "beta-cli", "basis": "x"}}
        self.tree.save_routes()
        self.assertFinding("attribution-stale")


if __name__ == "__main__":
    unittest.main(verbosity=2)
