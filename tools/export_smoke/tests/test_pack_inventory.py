#!/usr/bin/env python3
"""Focused regressions for lib/pack_inventory.py.

Covers pack-entry path validation, create-only outputs, notice and candidate
checks, the packed legal texts the Licenses screen reads, and the
release/smoke purposes.

Reproduces the Sol finding that a synthetic ``../sentinel`` PCK entry matched
a sibling snapshot file and passed policy. Every entry path must be a
canonical, safe res://-relative spelling BEFORE the dev-only policy runs or a
snapshot path is joined; malformed entries fail closed with a clear reason and
never count as a source match.

Run:  python3 tools/export_smoke/tests/test_pack_inventory.py
Exit: 0 = every assertion passed, 1 = at least one failed.
Original project code under the Unlicense.
"""

import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
LIB_DIR = os.path.join(TESTS_DIR, "..")
PACK_INVENTORY = os.path.join(LIB_DIR, "lib", "pack_inventory.py")

with open(PACK_INVENTORY, "rb") as _fh:
    _module = {"__name__": "pack_inventory_test_subject"}
    exec(compile(_fh.read(), PACK_INVENTORY, "exec"), _module)
inspect_resource_path = _module["inspect_resource_path"]
canonical_resource_path = _module["canonical_resource_path"]
check_pack_contents = _module["check_pack_contents"]
PckError = _module["PckError"]
check_legal_texts = _module["check_legal_texts"]
parse_pck = _module["parse_pck"]
LEGAL_FLOOR = _module["LEGAL_FLOOR"]
REPO_ROOT = os.path.abspath(os.path.join(TESTS_DIR, "..", "..", ".."))


def build_pck(entries):
    """Build a minimal Godot 4 PCK. entries: list of (raw_path_bytes, payload).

    Path bytes are stored verbatim (including any NULs), so malformed names can
    be exercised through the real parser.
    """
    header_size = 112
    payload = bytearray()
    directory = bytearray()
    offsets = []
    for raw_path, data in entries:
        offsets.append(header_size + len(payload))
        payload += data
    directory += struct.pack("<I", len(entries))
    for (raw_path, data), offset in zip(entries, offsets):
        md5 = hashlib.md5(data).digest()
        directory += struct.pack("<I", len(raw_path)) + raw_path
        directory += struct.pack("<QQ", offset, len(data)) + md5 + struct.pack("<I", 0)
    header = struct.pack(
        "<4sIIIIIIIQ",
        b"GDPC",
        2,        # format version
        4, 7, 2,  # engine version
        0,        # flags
        0,        # file base
        0,        # reserved
        header_size + len(payload),
    )
    header += b"\x00" * (header_size - len(header))
    return bytes(header) + bytes(payload) + bytes(directory)


class PackPathValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        parent = os.environ.get("PACK_INV_TEST_WORK") or os.environ.get("TMPDIR")
        if parent and not os.path.isdir(parent):
            os.makedirs(parent, exist_ok=True)
        cls.work = tempfile.mkdtemp(prefix="pack-inv-tests.", dir=parent or None)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.work, ignore_errors=True)

    def setUp(self):
        self.case_dir = tempfile.mkdtemp(prefix="case.", dir=self.work)
        self.addCleanup(shutil.rmtree, self.case_dir, ignore_errors=True)

    def _write(self, name, data):
        path = os.path.join(self.case_dir, name)
        with open(path, "wb") as fh:
            fh.write(data)
        return path

    def _run_list(self, pck_path):
        return subprocess.run(
            [sys.executable, PACK_INVENTORY, "list", "--pck", pck_path],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )

    # -- positive: legitimate pinned-style entries are accepted --------------

    LEGIT = (
        "project.binary",
        "scenes/boot.tscn.remap",
        "scenes/game.tscn.remap",
        "scenes/main_menu.tscn.remap",
        "src/boot/boot.gdc",
        "src/boot/game.gdc",
        "src/boot/main_menu.gdc",
        ".godot/global_script_class_cache.cfg",
        ".godot/uid_cache.bin",
        ".godot/exported/main.scn",
        "assets/art/car.png",
    )

    def test_legitimate_entries_parse_and_pass_path_validation(self):
        entries = [(name.encode("utf-8"), ("payload:" + name).encode("utf-8"))
                   for name in self.LEGIT]
        pck_path = self._write("legit.pck", build_pck(entries))
        result = self._run_list(pck_path)
        self.assertEqual(result.returncode, 0, result.stderr)
        for name in self.LEGIT:
            self.assertIn("entry=%s " % name, result.stdout)
        pck = _module["parse_pck"](open(pck_path, "rb").read())
        policy = check_pack_contents(pck, None)
        self.assertEqual(policy["invalid_paths"], [])
        self.assertEqual(policy["source_match"]["compared"], 0)

    # -- negative: each unsafe spelling is rejected with a diagnostic --------

    BAD_PATHS = {
        "../sentinel": "dot component",
        "a/../../b": "dot component",
        "/etc/passwd": "absolute or scheme-qualified",
        "res://scenes/x.tscn": "absolute or scheme-qualified",
        "C:/windows/x": "drive-qualified",
        "a\\b.tscn": "backslash",
        "./scenes/x.tscn": "dot component",
        "scenes//x.tscn": "empty component",
        "scenes/x.tscn/": "empty component",
        "scenes/\x01x.tscn": "control characters",
        "assets/a.png:stream": "colon",
        "assets/foo.": "trailing dot or space",
        "assets/foo ": "trailing dot or space",
        "CON": "reserved device name",
        "con.png": "reserved device name",
        "LPT9.tar": "reserved device name",
    }

    def test_each_unsafe_spelling_fails_closed(self):
        for bad, needle in self.BAD_PATHS.items():
            with self.subTest(path=bad):
                raw = bad.encode("utf-8")
                pck_path = self._write("bad.pck", build_pck([(raw, b"data")]))
                result = self._run_list(pck_path)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("pack-inventory FAIL:", result.stderr)
                self.assertIn(needle, result.stderr)

    def test_check_command_fails_on_parent_entry(self):
        """The end-to-end `check` command, not just `list`, must fail closed."""
        payload = b"sibling sentinel bytes"
        sibling_dir = os.path.join(self.case_dir, "snap-parent")
        snap = os.path.join(sibling_dir, "snapshot")
        os.makedirs(snap)
        with open(os.path.join(sibling_dir, "sentinel"), "wb") as fh:
            fh.write(payload)
        main = os.path.join(self.case_dir, "dummy-main")
        with open(main, "wb") as fh:
            fh.write(b"not a real binary\n")
        bad_pck = self._write(
            "check-bad.pck",
            build_pck([(b"../sentinel", payload)]),
        )
        result = subprocess.run(
            [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
             "--main", main, "--pck", bad_pck, "--snapshot", snap],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("pack-inventory FAIL:", result.stderr)
        self.assertIn("dot component", result.stderr)

    def test_nul_and_non_utf8_paths_fail_closed(self):
        cases = {
            b"good\x00bad": "embedded NUL",
            b"\xff\xfe": "not valid UTF-8",
        }
        for raw, needle in cases.items():
            with self.subTest(raw=raw):
                pck_path = self._write("bad-raw.pck", build_pck([(raw, b"data")]))
                result = self._run_list(pck_path)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(needle, result.stderr)

    def test_empty_and_dot_paths_are_rejected_by_validator(self):
        for raw, needle in ((b"", "empty"), (b".", "dot component"),
                            (b"..", "dot component"),
                            (b"...", "trailing dot or space")):
            path, problem = inspect_resource_path(raw, 3)
            self.assertIsNone(path)
            self.assertIn(needle, problem)

    # -- the original escape repro: policy/source match must not happen -------

    def test_parent_entry_cannot_match_sibling_or_feed_policy(self):
        sibling_dir = os.path.join(self.work, "snap-parent")
        snap = os.path.join(sibling_dir, "snapshot")
        os.makedirs(snap)
        payload = b"sibling sentinel bytes"
        with open(os.path.join(sibling_dir, "sentinel"), "wb") as fh:
            fh.write(payload)
        self.addCleanup(shutil.rmtree, sibling_dir, ignore_errors=True)

        pck = {"entries": [{
            "path": "../sentinel",
            "offset": 0,
            "size": len(payload),
            "md5": hashlib.md5(payload).hexdigest(),
        }]}
        policy = check_pack_contents(pck, snap)
        self.assertIn("invalid_paths", policy)  # required by verdict_for
        self.assertEqual(len(policy["invalid_paths"]), 1)
        self.assertIn("../sentinel", policy["invalid_paths"][0]["path"])
        self.assertEqual(policy["source_match"]["compared"], 0)
        self.assertEqual(policy["source_match"]["matched"], 0)
        self.assertEqual(policy["dev_only"], [])
        verdict = _module["verdict_for"](0, 1, [], policy)
        self.assertTrue(any("unsafe/non-canonical" in p for p in verdict), verdict)

    def test_godot_prefixed_entries_remain_valid(self):
        for name in (".godot/global_script_class_cache.cfg",
                     ".godot/uid_cache.bin",
                     ".godot/exported/main.scn"):
            path, problem = inspect_resource_path(name, 0)
            self.assertIsNone(problem, (name, problem))
            self.assertEqual(path, name)

    def test_import_metadata_is_engine_generated_but_source_bound(self):
        """Exports rewrite <asset>.import; the source asset must still exist."""
        snap = os.path.join(self.case_dir, "snap-import")
        os.makedirs(os.path.join(snap, "assets"))
        with open(os.path.join(snap, "assets", "song.wav"), "wb") as fh:
            fh.write(b"RIFF source")
        with open(os.path.join(snap, "assets", "song.wav.import"), "wb") as fh:
            fh.write(b"[remap]\n[deps]\n[params]\n")
        packed = b"[remap]\npath=res://.godot/imported/song.wav-0.sample\n"
        pck = {"entries": [
            {"path": "assets/song.wav.import", "offset": 0, "size": len(packed),
             "md5": hashlib.md5(packed).hexdigest()},
            {"path": "assets/orphan.ogg.import", "offset": 0, "size": len(packed),
             "md5": hashlib.md5(packed).hexdigest()},
        ]}
        policy = check_pack_contents(pck, snap)
        self.assertEqual(policy["source_match"]["mismatched"], [])
        self.assertEqual(policy["source_match"]["engine_generated"], 2)
        self.assertEqual(policy["source_match"]["absent"], ["assets/orphan.ogg"])

    def test_malformed_entry_does_not_satisfy_required_runtime(self):
        pck = {"entries": [{"path": "../project.binary", "offset": 0,
                            "size": 1, "md5": "0" * 32}]}
        policy = check_pack_contents(pck, None)
        self.assertIn("project.binary", policy["required_missing"])
        self.assertEqual(policy["invalid_paths"][0]["path"], "../project.binary")


class InventoryOutputReservationTests(unittest.TestCase):
    """--report/--json are create-only; --sums keeps its append contract."""

    @classmethod
    def setUpClass(cls):
        parent = os.environ.get("PACK_INV_TEST_WORK") or os.environ.get("TMPDIR")
        if parent and not os.path.isdir(parent):
            os.makedirs(parent, exist_ok=True)
        cls.work = tempfile.mkdtemp(prefix="pack-inv-out.", dir=parent or None)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.work, ignore_errors=True)

    def setUp(self):
        self.case_dir = tempfile.mkdtemp(prefix="case.", dir=self.work)
        self.addCleanup(shutil.rmtree, self.case_dir, ignore_errors=True)
        self.main = os.path.join(self.case_dir, "main.bin")
        with open(self.main, "wb") as fh:
            fh.write(b"dummy main\n")
        self.pck = os.path.join(self.case_dir, "good.pck")
        entries = [(n.encode("utf-8"), ("payload:" + n).encode("utf-8"))
                   for n in PackPathValidationTests.LEGIT]
        with open(self.pck, "wb") as fh:
            fh.write(build_pck(entries))

    def _run(self, report=None, json_out=None, sums=None):
        cmd = [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
               "--main", self.main, "--pck", self.pck]
        if report is not None:
            cmd += ["--report", report]
        if json_out is not None:
            cmd += ["--json", json_out]
        if sums is not None:
            cmd += ["--sums", sums]
        return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True)

    def test_existing_report_fails_without_changing_bytes(self):
        report = os.path.join(self.case_dir, "report.txt")
        with open(report, "wb") as fh:
            fh.write(b"existing-report-bytes\n")
        json_out = os.path.join(self.case_dir, "out.json")
        result = self._run(report=report, json_out=json_out)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("cannot create output exclusively", result.stderr)
        with open(report, "rb") as fh:
            self.assertEqual(fh.read(), b"existing-report-bytes\n")
        self.assertFalse(os.path.exists(json_out), "second output must not appear after refusal")

    def test_existing_json_fails_without_changing_bytes(self):
        report = os.path.join(self.case_dir, "report.txt")
        json_out = os.path.join(self.case_dir, "out.json")
        with open(json_out, "wb") as fh:
            fh.write(b'{"existing":"json"}\n')
        result = self._run(report=report, json_out=json_out)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("cannot create output exclusively", result.stderr)
        with open(json_out, "rb") as fh:
            self.assertEqual(fh.read(), b'{"existing":"json"}\n')

    def test_symlink_report_is_never_followed(self):
        target = os.path.join(self.case_dir, "target.txt")
        with open(target, "wb") as fh:
            fh.write(b"target-bytes\n")
        link = os.path.join(self.case_dir, "report-link.txt")
        os.symlink(target, link)
        result = self._run(report=link)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertTrue(os.path.islink(link), "symlink itself must remain")
        with open(target, "rb") as fh:
            self.assertEqual(fh.read(), b"target-bytes\n")

    def test_dangling_symlink_report_is_refused(self):
        link = os.path.join(self.case_dir, "dangling.txt")
        os.symlink(os.path.join(self.case_dir, "nowhere"), link)
        result = self._run(report=link)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertTrue(os.path.islink(link))
        self.assertFalse(os.path.exists(os.path.join(self.case_dir, "nowhere")))

    def test_directory_report_is_refused(self):
        dirpath = os.path.join(self.case_dir, "report-dir")
        os.makedirs(dirpath)
        result = self._run(report=dirpath)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertTrue(os.path.isdir(dirpath))

    def test_same_name_collision_reserves_nothing_written(self):
        both = os.path.join(self.case_dir, "same-output.txt")
        result = self._run(report=both, json_out=both)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("cannot create output exclusively", result.stderr)
        # The first reservation is left empty; no verdict/report content leaks.
        self.assertTrue(os.path.exists(both))
        self.assertEqual(os.path.getsize(both), 0)

    def test_fresh_outputs_are_created_and_sums_still_appends(self):
        report = os.path.join(self.case_dir, "report.txt")
        json_out = os.path.join(self.case_dir, "out.json")
        sums = os.path.join(self.case_dir, "SHA256SUMS.txt")
        with open(sums, "wb") as fh:
            fh.write(b"pre-existing-line\n")
        result = self._run(report=report, json_out=json_out, sums=sums)
        self.assertNotEqual(result.returncode, 2, result.stderr)
        with open(report, encoding="utf-8") as fh:
            self.assertIn("# Roadstorm Racer! package inventory", fh.read())
        with open(json_out, encoding="utf-8") as fh:
            payload = json.load(fh)
        self.assertIn(payload["verdict"], ("PASS", "FAIL"))
        with open(sums, encoding="utf-8") as fh:
            sums_text = fh.read()
        self.assertTrue(sums_text.startswith("pre-existing-line\n"), "append contract")
        self.assertIn("\n", sums_text[len("pre-existing-line\n"):])


class ReleaseCandidateTests(unittest.TestCase):
    def test_external_notice_selection_is_verified_by_package_check(self):
        root = os.path.abspath(os.path.join(TESTS_DIR, "..", "..", ".."))
        selector = os.path.join(root, "tools", "export_notices", "select.py")
        manifest = os.path.join(root, "tools", "export_notices", "selection-linux_x86_64.json")
        with tempfile.TemporaryDirectory(prefix="pack-notices.") as work:
            main = os.path.join(work, "main.bin")
            with open(main, "wb") as fh:
                fh.write(b"main\n")
            entries = [(name.encode(), ("payload:" + name).encode())
                       for name in PackPathValidationTests.LEGIT]
            pck = os.path.join(work, "game.pck")
            with open(pck, "wb") as fh:
                fh.write(build_pck(entries))
            staged = subprocess.run(
                [sys.executable, selector, "--root", root, "stage", "--platform",
                 "linux_x86_64", "--manifest", manifest, "--output", work],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            self.assertEqual(staged.returncode, 0, staged.stderr)
            command = [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
                       "--main", main, "--pck", pck, "--package-root", work,
                       "--notice-manifest", manifest]
            passed = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            self.assertEqual(passed.returncode, 0, passed.stderr)
            selected = json.loads(open(manifest, encoding="utf-8").read())["notices"][0]
            os.unlink(os.path.join(work, selected["package_path"]))
            failed = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            self.assertEqual(failed.returncode, 1, failed.stderr)
            self.assertIn("notice missing", failed.stderr)

    def test_release_excluded_candidate_output_fails_closed(self):
        with tempfile.TemporaryDirectory(prefix="pack-candidates.") as work:
            registry = os.path.join(work, "assets.json")
            with open(registry, "w", encoding="utf-8") as fh:
                json.dump({"assets": [{
                    "id": "font.candidate",
                    "review": {"release_inclusion": False},
                    "identity": {"output_paths": ["assets/fonts/candidate.ttf"]},
                }]}, fh)
            result = _module["check_release_candidates"](
                registry, {"assets/fonts/candidate.ttf"})
            self.assertEqual(result["verdict"], "FAIL")
            self.assertEqual(result["present"][0]["asset_id"], "font.candidate")
            imported = _module["check_release_candidates"](
                registry, {".godot/imported/candidate-abcd.fontdata"})
            self.assertEqual(imported["verdict"], "FAIL")
            payload = _module["check_release_candidates"](
                registry, {".godot/imported/candidate.ttf-0123abcd.fontdata"})
            self.assertEqual(payload["verdict"], "FAIL")
            self.assertEqual(payload["present"][0]["path"],
                             ".godot/imported/candidate.ttf-0123abcd.fontdata")
            absent = _module["check_release_candidates"](registry, {"project.binary"})
            self.assertEqual(absent["verdict"], "PASS")

    def test_package_check_reports_candidate_asset(self):
        with tempfile.TemporaryDirectory(prefix="pack-candidate-cli.") as work:
            main = os.path.join(work, "main.bin")
            with open(main, "wb") as fh:
                fh.write(b"main\n")
            entries = [(name.encode(), ("payload:" + name).encode())
                       for name in PackPathValidationTests.LEGIT]
            entries.append((b"assets/fonts/candidate.ttf", b"candidate"))
            pck = os.path.join(work, "game.pck")
            with open(pck, "wb") as fh:
                fh.write(build_pck(entries))
            registry = os.path.join(work, "assets.json")
            with open(registry, "w", encoding="utf-8") as fh:
                json.dump({"assets": [{
                    "id": "font.candidate",
                    "review": {"release_inclusion": False},
                    "identity": {"output_paths": ["assets/fonts/candidate.ttf"]},
                }]}, fh)
            result = subprocess.run(
                [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
                 "--main", main, "--pck", pck, "--asset-registry", registry],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn("release-excluded candidate asset(s) packaged", result.stderr)
            self.assertIn("font.candidate", result.stderr)


def _legal_tree(root, extra=None):
    """Write a minimal legal source tree; returns {relative: bytes}."""
    files = {name: ("text of %s\n" % name).encode() for name in LEGAL_FLOOR}
    files["licenses/notices/macos/component-x.txt"] = b"macos notice\n"
    files["licenses/notices/linux_x86_64/component-x.txt"] = b"linux notice\n"
    files["licenses/deep/nested/extra.txt"] = b"nested legal text\n"
    files.update(extra or {})
    for relative, data in files.items():
        path = os.path.join(root, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fh:
            fh.write(data)
    # Not selected by the include filter: README text and the JSON index.
    with open(os.path.join(root, "licenses", "README.md"), "wb") as fh:
        fh.write(b"readme\n")
    return files


def _runtime_entries():
    return [(name.encode("utf-8"), ("payload:" + name).encode("utf-8"))
            for name in PackPathValidationTests.LEGIT]


class LegalTextTests(unittest.TestCase):
    """LICENSE and licenses/**/*.txt must be inside the .pck (J05)."""

    def setUp(self):
        self.work = tempfile.mkdtemp(prefix="pack-legal.")
        self.addCleanup(shutil.rmtree, self.work, ignore_errors=True)
        self.snap = os.path.join(self.work, "snap")
        os.makedirs(self.snap)

    def _check(self, entries, snapshot):
        data = build_pck(entries)
        pck = parse_pck(data)
        return check_legal_texts(pck, data, 0, snapshot)

    def test_snapshot_legal_texts_packed_byte_equal_pass(self):
        files = _legal_tree(self.snap)
        entries = _runtime_entries() + [(k.encode(), v) for k, v in sorted(files.items())]
        result = self._check(entries, self.snap)
        self.assertEqual(result["verdict"], "PASS", result)
        self.assertEqual(result["required_by"], "snapshot")
        self.assertEqual(sorted(files), result["expected"])
        self.assertNotIn("licenses/README.md", result["expected"])

    def test_missing_legal_text_fails(self):
        files = _legal_tree(self.snap)
        for dropped in ("LICENSE", "licenses/notices/macos/component-x.txt",
                        "licenses/deep/nested/extra.txt"):
            with self.subTest(dropped=dropped):
                entries = _runtime_entries() + [
                    (k.encode(), v) for k, v in sorted(files.items()) if k != dropped]
                result = self._check(entries, self.snap)
                self.assertEqual(result["verdict"], "FAIL")
                self.assertEqual(result["missing"], [dropped])

    def test_changed_legal_bytes_fail(self):
        files = _legal_tree(self.snap)
        entries = _runtime_entries() + [
            (k.encode(), v + (b"tampered" if k == "licenses/GODOT-LICENSE-MIT.txt" else b""))
            for k, v in sorted(files.items())]
        result = self._check(entries, self.snap)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result["mismatched"], ["licenses/GODOT-LICENSE-MIT.txt"])

    def test_snapshot_without_floor_text_fails(self):
        files = _legal_tree(self.snap)
        os.unlink(os.path.join(self.snap, "licenses", "CC0-1.0-legalcode.txt"))
        entries = _runtime_entries() + [(k.encode(), v) for k, v in sorted(files.items())]
        result = self._check(entries, self.snap)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertTrue(any("CC0-1.0-legalcode.txt" in p for p in result["source_problems"]), result)

    def test_no_snapshot_and_no_licenses_screen_is_not_required(self):
        result = self._check(_runtime_entries(), None)
        self.assertEqual(result["verdict"], "NOT_REQUIRED")

    def test_packaged_licenses_screen_requires_floor_and_indexed_notices(self):
        notice = b"indexed notice\n"
        index = json.dumps({"record_count": 1, "records": [{
            "destination": "licenses/notices/macos/component-y.txt",
            "sha256": hashlib.sha256(notice).hexdigest()}]}).encode()
        reader = [(b"src/presentation/licenses_screen.gdc", b"reader")]
        bare = self._check(_runtime_entries() + reader, None)
        self.assertEqual(bare["verdict"], "FAIL")
        self.assertEqual(bare["required_by"], "licenses-screen")
        self.assertIn("LICENSE", bare["missing"])
        self.assertIn("licenses/notices/index.json", bare["missing"])
        floor = [(name.encode(), b"floor text\n") for name in LEGAL_FLOOR]
        full = _runtime_entries() + reader + floor + [
            (b"licenses/notices/index.json", index),
            (b"licenses/notices/macos/component-y.txt", notice)]
        self.assertEqual(self._check(full, None)["verdict"], "PASS")
        tampered = full[:-1] + [(b"licenses/notices/macos/component-y.txt", b"other\n")]
        result = self._check(tampered, None)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result["mismatched"], ["licenses/notices/macos/component-y.txt"])

    def test_committed_legal_tree_is_required_in_full(self):
        """The real checkout: every committed legal text, nothing less."""
        found, symlinks = _module["legal_source_paths"](REPO_ROOT)
        self.assertEqual(symlinks, [])
        for name in LEGAL_FLOOR:
            self.assertIn(name, found)
        with open(os.path.join(REPO_ROOT, "licenses", "notices", "index.json"), encoding="utf-8") as fh:
            index = json.load(fh)
        for record in index["records"]:
            self.assertIn(record["destination"], found)
        entries = _runtime_entries()
        for relative in sorted(found):
            with open(os.path.join(REPO_ROOT, relative), "rb") as fh:
                entries.append((relative.encode(), fh.read()))
        self.assertEqual(self._check(entries, REPO_ROOT)["verdict"], "PASS")
        result = self._check([e for e in entries if e[0] != b"LICENSE"], REPO_ROOT)
        self.assertEqual(result["missing"], ["LICENSE"])

    def test_check_cli_reports_missing_legal_texts(self):
        _legal_tree(self.snap)
        main = os.path.join(self.work, "main.bin")
        with open(main, "wb") as fh:
            fh.write(b"main\n")
        pck = os.path.join(self.work, "main.pck")
        with open(pck, "wb") as fh:
            fh.write(build_pck(_runtime_entries()))
        report = os.path.join(self.work, "report.txt")
        result = subprocess.run(
            [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
             "--main", main, "--pck", pck, "--snapshot", self.snap, "--report", report],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("legal text(s) required by the snapshot are not packaged", result.stderr)
        with open(report, encoding="utf-8") as fh:
            text = fh.read()
        self.assertIn("legal_missing_path=LICENSE", text)
        self.assertIn("legal_verdict=FAIL", text)


class PurposeTests(unittest.TestCase):
    """release fails closed on candidates; smoke records them under a stamp."""

    REGISTRY = {"assets": [
        {"id": "font.candidate", "review": {"release_inclusion": False},
         "identity": {"output_paths": ["assets/fonts/candidate.ttf"]}},
        {"id": "model.unpacked", "review": {"release_inclusion": False},
         "identity": {"output_paths": ["tools/model/actor.json"]}},
        {"id": "approved.asset", "review": {"release_inclusion": True},
         "identity": {"output_paths": ["assets/approved.png"]}},
    ]}

    def setUp(self):
        self.work = tempfile.mkdtemp(prefix="pack-purpose.")
        self.addCleanup(shutil.rmtree, self.work, ignore_errors=True)
        self.registry = os.path.join(self.work, "assets.json")
        with open(self.registry, "w", encoding="utf-8") as fh:
            json.dump(self.REGISTRY, fh)
        self.root = os.path.join(self.work, "package")
        os.makedirs(self.root)
        self.main = os.path.join(self.root, "main.bin")
        with open(self.main, "wb") as fh:
            fh.write(b"main\n")
        self.pck = os.path.join(self.root, "main.pck")
        with open(self.pck, "wb") as fh:
            fh.write(build_pck(_runtime_entries() + [(b"assets/fonts/candidate.ttf", b"candidate")]))
        self.manifest = os.path.join(REPO_ROOT, "tools", "export_notices", "selection-linux_x86_64.json")
        staged = subprocess.run(
            [sys.executable, os.path.join(REPO_ROOT, "tools", "export_notices", "select.py"),
             "--root", REPO_ROOT, "stage", "--platform", "linux_x86_64",
             "--manifest", self.manifest, "--output", self.root],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.assertEqual(staged.returncode, 0, staged.stderr)

    def _run(self, purpose, report_name, package_root=True):
        cmd = [sys.executable, PACK_INVENTORY, "check", "--platform", "Linux",
               "--main", self.main, "--pck", self.pck, "--asset-registry", self.registry,
               "--report", os.path.join(self.work, report_name)]
        if package_root:
            cmd += ["--package-root", self.root, "--notice-manifest", self.manifest]
        if purpose:
            cmd += ["--purpose", purpose]
        return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def _stamp(self, text=b"NOT FOR DISTRIBUTION\nsmoke build\n"):
        with open(os.path.join(self.root, "NOT_FOR_DISTRIBUTION.txt"), "wb") as fh:
            fh.write(text)

    def test_candidate_lists_every_excluded_entry(self):
        check = _module["check_release_candidates"]
        packed = {"assets/fonts/candidate.ttf"}
        release = check(self.registry, packed, "release")
        smoke = check(self.registry, packed, "smoke")
        self.assertEqual(release["verdict"], "FAIL")
        self.assertEqual(smoke["verdict"], "ALLOWED_NOT_FOR_DISTRIBUTION")
        self.assertEqual(release["excluded_assets_checked"], 2)
        self.assertEqual([c["asset_id"] for c in smoke["candidates"]],
                         ["font.candidate", "model.unpacked"])
        self.assertEqual(smoke["candidates"][1]["packaged_paths"], [])
        self.assertEqual(check(self.registry, set(), "smoke")["verdict"], "PASS")

    def test_release_is_the_default_and_fails_closed(self):
        self._stamp()
        for purpose in (None, "release"):
            with self.subTest(purpose=purpose):
                result = self._run(purpose, "release-%s.txt" % purpose)
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("release-excluded candidate asset(s) packaged", result.stderr)
                self.assertIn("font.candidate", result.stderr)
                self.assertIn("release purpose refuses a package root stamped NOT_FOR_DISTRIBUTION.txt",
                              result.stderr)
                with open(os.path.join(self.work, "release-%s.txt" % purpose), encoding="utf-8") as fh:
                    text = fh.read()
                self.assertIn("purpose=release", text)
                self.assertIn("candidate_policy=fail-closed", text)
                self.assertNotIn("NOT_FOR_DISTRIBUTION  #", text)
        os.unlink(os.path.join(self.root, "NOT_FOR_DISTRIBUTION.txt"))
        unstamped = self._run("release", "release-unstamped.txt")
        self.assertEqual(unstamped.returncode, 1, unstamped.stdout)
        self.assertIn("release-excluded candidate asset(s) packaged", unstamped.stderr)
        self.assertNotIn("refuses a package root stamped", unstamped.stderr)

    def test_smoke_records_candidates_and_requires_the_stamp(self):
        missing = self._run("smoke", "smoke-nostamp.txt")
        self.assertEqual(missing.returncode, 1, missing.stdout)
        self.assertIn("smoke purpose requires NOT_FOR_DISTRIBUTION.txt", missing.stderr)
        self._stamp(b"just a file\n")
        wrong = self._run("smoke", "smoke-wrongstamp.txt")
        self.assertEqual(wrong.returncode, 1, wrong.stdout)
        self.assertIn("does not say NOT FOR DISTRIBUTION", wrong.stderr)
        os.unlink(os.path.join(self.root, "NOT_FOR_DISTRIBUTION.txt"))
        self._stamp()
        passed = self._run("smoke", "smoke.txt")
        self.assertEqual(passed.returncode, 0, passed.stderr)
        with open(os.path.join(self.work, "smoke.txt"), encoding="utf-8") as fh:
            text = fh.read()
        self.assertIn("purpose=smoke", text)
        self.assertIn("distribution=NOT_FOR_DISTRIBUTION", text)
        self.assertIn("candidate_verdict=ALLOWED_NOT_FOR_DISTRIBUTION", text)
        self.assertIn("candidate_packaged=font.candidate (assets/fonts/candidate.ttf)", text)
        self.assertIn("candidate_registry_entry=model.unpacked packaged_paths=0", text)
        self.assertIn("stamp_verdict=PASS", text)
        self.assertIn("component=NOT_FOR_DISTRIBUTION.txt", text)

    def test_smoke_without_package_root_is_a_usage_error(self):
        result = self._run("smoke", "smoke-noroot.txt", package_root=False)
        self.assertEqual(result.returncode, 2, result.stdout)
        self.assertIn("--purpose smoke needs --package-root", result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
