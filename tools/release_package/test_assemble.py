#!/usr/bin/env python3
"""Standard-library regressions for the release package assembler and icon.

Run from the repository root:
    python3 -I tools/release_package/test_assemble.py -v

The suite builds synthetic export-smoke outputs (report, inventories, package
directories, a minimal Godot .pck and a fake macOS bundle) around the real
committed notice tooling, then exercises assemble.py end to end. A fake
`codesign` on PATH stands in for the macOS signature check, so the suite runs
on any host. RELEASE_PACKAGE_ASSEMBLE may point at another assemble.py; the
deliberate-failure probe in run_tests.sh uses it to prove that a mutated
assembler fails this suite.
"""
from __future__ import annotations

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock
import xml.etree.ElementTree as ElementTree
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
ASSEMBLE_PATH = Path(os.environ.get("RELEASE_PACKAGE_ASSEMBLE", HERE / "assemble.py")).resolve()
ICON_PATH = HERE / "icon.py"


def load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


assemble = load("release_assemble_under_test", ASSEMBLE_PATH)
icon = load("release_icon_under_test", ICON_PATH)

COMMIT = "0123456789abcdef0123456789abcdef01234567"
OTHER_COMMIT = "fedcba9876543210fedcba9876543210fedcba98"
ENGINE = "4.7.2.stable.official.ed1daf0bf"
APP = "Roadstorm Racer!.app"
DEFAULT_ICON = b"default engine icon bytes"
# The committed stamp. A `git archive` export of the repository substitutes
# these placeholders, so tests must not copy the stamp from REPO.
PLACEHOLDER_STAMP = ('{\n  "schema": "roadstorm.build_stamp.v1",\n  "source_commit": "$Format:%H$",\n'
                     '  "source_commit_date": "$Format:%cI$"\n}\n')
CUSTOM_ICON = b"roadstorm icon bytes"
# A fixture with nothing left to block except what a test changes.
CLEAN_RELEASE = {"purpose": "release", "candidates_packaged": False, "metadata": "matching",
                 "register_icon": True, "bundle_id": "dev.roadstorm.racer"}
PUBLICATION_GATES = ("m9_6_title", "m9_6_destination", "m9_7_publication")
PRERELEASE_GATES = ("m9_2_macos", "m9_2_windows", "m9_2_linux", "m9_3_quarantine", "m8_6_rights_audit")
OWNER_RECORD = "docs/evidence/owner-decisions-20261207.md"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def make_pck(files: dict) -> bytes:
    """Minimal Godot 4.7 PCK accepted by tools/export_smoke/lib/pack_inventory.py."""
    header_size = 112
    body = b""
    entries = []
    for path, data in files.items():
        entries.append((path, len(body), len(data), hashlib.md5(data).digest()))
        body += data
    header = bytearray(header_size)
    header[0:4] = b"GDPC"
    struct.pack_into("<I", header, 4, 3)
    struct.pack_into("<III", header, 8, 4, 7, 2)
    struct.pack_into("<I", header, 20, 2)
    struct.pack_into("<I", header, 24, header_size)
    struct.pack_into("<Q", header, 32, header_size + len(body))
    directory = struct.pack("<I", len(entries))
    for path, offset, size, md5 in entries:
        raw = path.encode("utf-8")
        raw += b"\0" * (-len(raw) % 4)
        directory += struct.pack("<I", len(raw)) + raw + struct.pack("<QQ", offset, size) + md5 + struct.pack("<I", 0)
    return bytes(header) + body + directory


def git(repo: Path, *args: str) -> str:
    """Run git with a fixed identity and dates, ignoring user and system config."""
    env = dict(os.environ, GIT_AUTHOR_DATE="2026-12-06T10:20:30+00:00", GIT_COMMITTER_DATE="2026-12-06T10:20:30+00:00",
               GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid", *args],
                          check=True, capture_output=True, text=True, env=env).stdout


def stamp_bytes(commit: str = COMMIT) -> bytes:
    return (json.dumps({"schema": "roadstorm.build_stamp.v1", "source_commit": commit,
                        "source_commit_date": "2026-12-06T10:20:30+00:00"}, indent=2) + "\n").encode("utf-8")


PRESETS_TEMPLATE = """[preset.0]

name="macOS Apple Silicon"
platform="macOS"

[preset.0.options]

application/bundle_identifier="{bundle}"
application/short_version="{mac}"
application/version="{mac}"

[preset.1]

name="Windows x86-64"
platform="Windows Desktop"

[preset.1.options]

application/file_version="{win}"
application/product_version="{win}"

[preset.2]

name="Linux x86-64"
platform="Linux"

[preset.2.options]

binary_format/architecture="x86_64"
"""


class Fixture:
    """Builds one synthetic smoke output directory.

    The snapshot, its retained `git archive` stand-in (candidate.tar) and the
    report digests are mutually consistent, as run_export_smoke.sh leaves
    them. With repo=True the snapshot content (with the unsubstituted stamp)
    is also committed to a scratch git repository whose commit and tree the
    report names, so `assemble --repo` can check them.
    """

    def __init__(self, root: Path, **options):
        self.root = root
        self.options = {
            "purpose": "smoke", "candidates_packaged": True, "gates_closed": False, "gates_edit": None,
            "metadata": "placeholder", "default_icon": False, "config_name": "Roadstorm Racer!",
            "stamp": None, "pck_stamp": None, "templates": True, "register_icon": False,
            "report_commit": None, "repo": False, "bundle_id": "dev.roadstorm.placeholder", "plist_bundle_id": None,
            "version": "0.1.0-dev", "notes_version": None, "owner_approved_theme": False,
            "registry_edit": None,
        }
        self.options.update(options)
        self.smoke = root / "smoke"
        self.snapshot = self.smoke / "candidate-snapshot"
        self.templates = root / "templates"
        self.archive = self.smoke / ".candidate-snapshot.stage.fixture" / "candidate.tar"
        self.build()

    def write(self, relative: str, data) -> Path:
        path = self.snapshot / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(data, str):
            data = data.encode("utf-8")
        path.write_bytes(data)
        return path

    def build(self) -> None:
        o = self.options
        self.snapshot.mkdir(parents=True)
        for relative in ("LICENSE", "README.md", "tools/export_notices/select.py",
                         "tools/export_smoke/lib/pack_inventory.py"):
            self.write(relative, (REPO / relative).read_bytes())
        shutil.copytree(REPO / "licenses", self.snapshot / "licenses")
        for key in ("macos", "windows_x86_64", "linux_x86_64"):
            relative = "tools/export_notices/selection-%s.json" % key
            self.write(relative, (REPO / relative).read_bytes())
        self.write(assemble.TOOL_RELATIVE, ASSEMBLE_PATH.read_bytes())
        self.write("project.godot", '[application]\n\nconfig/name="%s"\nconfig/version="%s"\n'
                   'config/icon="res://assets/branding/roadstorm_icon.svg"\n' % (o["config_name"], o["version"]))
        # Player documents: the committed guides, plus synthetic release notes
        # whose single section names notes_version (default: the version).
        for name in ("CONTROLS.txt", "KNOWN_ISSUES.txt"):
            self.write(assemble.PLAYER_DOCS_DIR + name, (REPO / assemble.PLAYER_DOCS_DIR / name).read_bytes())
        self.write(assemble.PLAYER_DOCS_DIR + "RELEASE_NOTES.txt",
                   "Fixture notes\n\n## %s (fixture)\n\nFixture build notes.\n" % (o["notes_version"] or o["version"]))
        versions = {"placeholder": ("0.0.0-placeholder", "0.0.0.0"), "matching": ("0.1.0", "0.1.0.0")}[o["metadata"]]
        self.write("export_presets.cfg", PRESETS_TEMPLATE.format(mac=versions[0], win=versions[1], bundle=o["bundle_id"]))
        theme_review = {"release_inclusion": False}
        if o["owner_approved_theme"]:
            theme_review = {"status": "pending", "release_inclusion": True, "release_basis": {
                "kind": "owner_approval", "date": "2026-12-07", "record": OWNER_RECORD,
                "statement": "Anything an LLM made is fine to use.", "scope": "fixture"}}
            self.write(OWNER_RECORD, "# Fixture owner record\n")
        registry = {"assets": [{"id": "audio.theme_candidate", "identity": {"source_paths": [], "output_paths": ["assets/audio/theme.ogg"]},
                                "hashes": {}, "review": theme_review}]}
        if o["register_icon"]:
            registry["assets"].append({"id": "branding.app_icon", "identity": {"source_paths": [], "output_paths": [
                "assets/branding/roadstorm_icon.svg"]}, "hashes": {}, "review": {"status": "approved",
                                                                                 "release_inclusion": True}})
        if o["registry_edit"]:
            o["registry_edit"](registry)
        self.write(assemble.REGISTRY_PATH, json.dumps(registry))
        # Start from the committed gate list, all open, whatever its committed
        # state; gates_closed closes every gate, "publication" only the title,
        # destination and publication gates (the development pre-release case).
        gates = json.loads((REPO / assemble.GATES_PATH).read_text(encoding="utf-8"))
        for gate in gates["gates"]:
            gate["status"], gate["evidence"] = "open", None
        closing = assemble.REQUIRED_GATES if o["gates_closed"] is True else (
            PUBLICATION_GATES if o["gates_closed"] == "publication" else ())
        if closing:
            self.write("docs/evidence/fixture-gate.md", "# Fixture evidence\n")
            for gate in gates["gates"]:
                if gate["id"] in closing:
                    gate["status"], gate["evidence"] = "closed", "docs/evidence/fixture-gate.md"
        if o["gates_edit"]:
            o["gates_edit"](gates)
        self.write(assemble.GATES_PATH, json.dumps(gates))
        self.write(assemble.ENGINE_PIN_PATH, "version_string=%s\n" % ENGINE)
        self.templates.mkdir()
        pins = ["editor_sha256=%s" % sha(b"editor")]
        for platform in assemble.PLATFORM.ALL:
            name, key = assemble.PLATFORM.TEMPLATE_PIN[platform]
            data = ("template " + name).encode("utf-8")
            (self.templates / name).write_bytes(data)
            pins.append("%s=%s" % (key, sha(data)))
        self.write(assemble.TEMPLATE_PIN_PATH, "\n".join(pins) + "\n")
        self.write(assemble.NOTICE_SUMMARY_PATH, json.dumps({"platforms": {"macos": {"members": [
            {"path": assemble.TEMPLATE_DEFAULT_ICON_MEMBER, "sha256": sha(DEFAULT_ICON)}]}}}))

        self.write(assemble.STAMP_PATH, PLACEHOLDER_STAMP)
        if o["repo"]:
            self.repo = self.root / "repo"
            shutil.copytree(self.snapshot, self.repo)
            git(self.repo, "init", "-q")
            git(self.repo, "add", "-A")
            git(self.repo, "commit", "-qm", "fixture candidate")
            self.commit = git(self.repo, "rev-parse", "HEAD").strip()
            self.tree = git(self.repo, "rev-parse", "HEAD^{tree}").strip()
        else:
            self.repo, self.commit, self.tree = None, COMMIT, OTHER_COMMIT
        self.stamp = o["stamp"] if o["stamp"] is not None else stamp_bytes(self.commit)
        self.write(assemble.STAMP_PATH, self.stamp)

        packed = {"project.binary": b"binary", assemble.STAMP_PATH: o["pck_stamp"] or self.stamp,
                  "assets/branding/roadstorm_icon.svg.import": b"[remap]"}
        if o["candidates_packaged"]:
            packed["assets/audio/theme.ogg.import"] = b"[remap]"
        pck = make_pck(packed)
        self.blocks = [self.package(platform, pck, list(packed)) for platform in assemble.PLATFORM.ALL]
        self.seal()

    def seal(self) -> None:
        """(Re)write candidate.tar from the snapshot and a report bound to it."""
        o = self.options
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w", format=tarfile.PAX_FORMAT, pax_headers={"comment": self.commit}) as archive:
            for path in sorted(self.snapshot.rglob("*")):
                if path.is_file() and not path.is_symlink():
                    data = path.read_bytes()
                    info = tarfile.TarInfo(path.relative_to(self.snapshot).as_posix())
                    info.size, info.mode, info.mtime = len(data), 0o644, 0
                    archive.addfile(info, io.BytesIO(data))
        self.archive.parent.mkdir(exist_ok=True)
        self.archive.write_bytes(buffer.getvalue())
        digests = {"archive_sha256": sha(buffer.getvalue()),
                   "presets_sha256": sha((self.snapshot / "export_presets.cfg").read_bytes()),
                   "project_godot_sha256": sha((self.snapshot / "project.godot").read_bytes())}
        candidate = sha("".join("%s=%s\n" % item for item in digests.items()).encode("ascii"))
        header = [
            "# Roadstorm Racer! export smoke report", "# generated: 2026-12-06T00:00:00Z",
            "engine_bin=/opt/homebrew/bin/godot", "engine_version=%s" % ENGINE, "pinned_version=%s" % ENGINE,
            "head_commit=%s" % (o["report_commit"] or self.commit), "head_tree=%s" % self.tree,
            *("%s=%s" % item for item in digests.items()),
            "presets_source=head-commit", "candidate_digest=%s" % candidate,
            "diagnostic_enable_etc2_astc=0", "purpose=%s" % o["purpose"],
            "distribution=NOT_FOR_DISTRIBUTION  # smoke purpose", "launch_probe=headless",
            "requested_platforms= macOS Windows Linux", ""]
        honest = ["", "# Honest status", "notarized=false  # no credentials", "windows_launched=false", "linux_launched=false"]
        (self.smoke / assemble.REPORT_NAME).write_text("\n".join(header + self.blocks + honest) + "\n", encoding="utf-8")

    def edit_report(self, old: str, new: str) -> None:
        path = self.smoke / assemble.REPORT_NAME
        text = path.read_text(encoding="utf-8")
        assert text.count(old) == 1, old
        path.write_text(text.replace(old, new), encoding="utf-8")

    def package(self, platform: str, pck: bytes, pack_paths: list) -> str:
        o = self.options
        root = self.smoke / ("package-" + platform)
        root.mkdir(parents=True)
        key = assemble.PLATFORM.NOTICE_KEY[platform]
        subprocess.run([sys.executable, "-I", str(self.snapshot / "tools/export_notices/select.py"), "--root", str(self.snapshot),
                        "stage", "--platform", key, "--manifest", str(self.snapshot / ("tools/export_notices/selection-%s.json" % key)),
                        "--output", str(root)], check=True, capture_output=True)
        if o["purpose"] == "smoke":
            (root / "NOT_FOR_DISTRIBUTION.txt").write_text("NOT FOR DISTRIBUTION\n", encoding="utf-8")
        components = []
        inventory = {"platform": platform, "verdict": "PASS", "problems": [], "app": None,
                     "pck": {"paths": pack_paths, "entries": len(pack_paths), "sha256": sha(pck)},
                     "policy": {"release_candidates": {"candidates": [] if o["owner_approved_theme"] else [
                         {"asset_id": "audio.theme_candidate", "packaged_paths":
                          ["assets/audio/theme.ogg.import"] if o["candidates_packaged"] else []}]}}}
        if platform == "macOS":
            out = "Roadstorm-macOS-universal.zip"
            plist_version = "0.1.0" if o["metadata"] == "matching" else "0.0.0-placeholder"
            members = {
                APP + "/Contents/Info.plist": plistlib.dumps({"CFBundleIdentifier": o["plist_bundle_id"] or o["bundle_id"], "CFBundleName": "Roadstorm Racer!",
                                                              "CFBundleShortVersionString": plist_version, "CFBundleVersion": plist_version}),
                APP + "/Contents/MacOS/Roadstorm Racer!": b"mach-o placeholder",
                APP + "/Contents/Resources/icon.icns": DEFAULT_ICON if o["default_icon"] else CUSTOM_ICON,
                APP + "/Contents/Resources/Roadstorm Racer!.pck": pck,
                APP + "/Contents/_CodeSignature/CodeResources": b"<plist/>",
            }
            with zipfile.ZipFile(root / out, "w") as archive:
                for name, data in members.items():
                    info = zipfile.ZipInfo(name, date_time=(2026, 12, 6, 0, 0, 0))
                    info.external_attr = ((0o100755 if "/MacOS/" in name else 0o100644) << 16)
                    archive.writestr(info, data)
            components += [{"name": name, "bytes": len(data), "sha256": sha(data)} for name, data in members.items()]
            inventory["app"] = APP
        else:
            out = "Roadstorm-Windows-x86_64.exe" if platform == "Windows" else "Roadstorm-Linux-x86_64"
            (root / out).write_bytes(("%s executable" % platform).encode("utf-8"))
            (root / (Path(out).stem + ".pck")).write_bytes(pck)
            if platform == "Linux" and o["templates"]:
                inventory["template"] = {"template": str(self.templates / "linux_release.x86_64"), "identical": True}
        for path in sorted(root.rglob("*")):
            relative = path.relative_to(root).as_posix()
            if path.is_file() and relative != "NOTICE_SELECTION.json":
                data = path.read_bytes()
                components.append({"name": relative, "bytes": len(data), "sha256": sha(data)})
        inventory["components"] = components
        (self.smoke / ("package-inventory-%s.json" % platform)).write_text(json.dumps(inventory), encoding="utf-8")
        lines = ['platform=%s preset="%s" status=EXPORTED out=%s' % (platform, {"macOS": "macOS Apple Silicon",
                 "Windows": "Windows x86-64", "Linux": "Linux x86-64"}[platform], out),
                 "  notice_selection=PASS", "  package_inventory=PASS components=%d pack_entries=%d md5_verified=%d report=/x" % (
                     len(components), len(pack_paths), len(pack_paths)),
                 "  package_inventory=PASS"]
        if platform == "macOS":
            lines += ["  macos_launch=PASS", "  macos_signature=ad-hoc", "  macos_executable_executed=true"]
        else:
            lines += ["  note=cross-export only; NOT launched (no %s host)." % platform]
        return "\n".join(lines)


class AssemblerTestCase(unittest.TestCase):
    def setUp(self):
        self.temp = Path(tempfile.mkdtemp(prefix="release-package-tests."))
        self.addCleanup(shutil.rmtree, self.temp, ignore_errors=True)
        fake_bin = self.temp / "bin"
        fake_bin.mkdir()
        codesign = fake_bin / "codesign"
        codesign.write_text('#!/bin/sh\nif [ "$1" = "-dv" ]; then echo "Signature=adhoc" >&2; fi\nexit "${FAKE_CODESIGN_EXIT:-0}"\n')
        codesign.chmod(0o755)
        self.saved_env = {key: os.environ.get(key) for key in ("PATH", "FAKE_CODESIGN_EXIT")}
        os.environ["PATH"] = str(fake_bin) + os.pathsep + os.environ.get("PATH", "")
        os.environ.pop("FAKE_CODESIGN_EXIT", None)
        self.addCleanup(self.restore_env)
        self.counter = 0

    def restore_env(self):
        for key, value in self.saved_env.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value

    def fixture(self, **options) -> Fixture:
        self.counter += 1
        return Fixture(self.temp / ("case%d" % self.counter), **options)

    def run_tool(self, *argv) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = assemble.main([str(arg) for arg in argv])
        return code, out.getvalue(), err.getvalue()

    def assemble(self, fixture: Fixture, out_name="out", *extra) -> tuple[int, str, str, Path]:
        out = fixture.root / out_name
        code, stdout, stderr = self.run_tool("assemble", "--smoke-out", fixture.smoke, "--source-commit", fixture.commit, "--out", out, *extra)
        return code, stdout, stderr, out

    @staticmethod
    def blocker_ids(stderr: str) -> set[str]:
        """Blocker ids printed by a refused `--intent distributable` run."""
        return set(re.findall(r"^  \[([^\]]+)\]", stderr, re.M))

    @staticmethod
    def read_member(archive: Path, suffix: str) -> str:
        """Return a member's text with whitespace collapsed (README text is wrapped)."""
        with zipfile.ZipFile(archive) as bundle:
            names = [name for name in bundle.namelist() if name.endswith(suffix)]
            assert len(names) == 1, names
            text = bundle.read(names[0]).decode("utf-8")
        return text if suffix.endswith(".json") else " ".join(text.split())


class PureFunctionTests(unittest.TestCase):
    def test_identity_combines_version_and_short_commit(self):
        identity = assemble.derive_identity("0.1.0-dev", COMMIT)
        self.assertEqual(identity["build_id"], "0.1.0-dev+0123456789ab")
        self.assertEqual(identity["numeric_version"], "0.1.0")
        self.assertTrue(identity["prerelease"])

    def test_identity_refuses_placeholder_or_invalid_versions(self):
        for version in (None, "", "0.0.0-placeholder", "1.0", "v0.1.0", "0.1.0+meta", "01.2.3"):
            with self.subTest(version=version), self.assertRaises(assemble.Refusal):
                assemble.derive_identity(version, COMMIT)
        with self.assertRaises(assemble.Refusal):
            assemble.derive_identity("0.1.0-dev", COMMIT.upper())

    def test_identity_compares_whole_versions_not_substrings(self):
        for version in ("10.0.0", "0.10.0-dev", "1.0.0-rc.1", "2.0.0-placeholders"):
            with self.subTest(version=version):
                self.assertEqual(assemble.derive_identity(version, COMMIT)["version"], version)
        for version in ("0.0.0", "0.0.0-dev", "1.2.3-placeholder", "1.2.3-rc.placeholder"):
            with self.subTest(version=version), self.assertRaisesRegex(assemble.Refusal, "placeholder"):
                assemble.derive_identity(version, COMMIT)

    def test_build_stamp_requires_a_substituted_full_commit(self):
        self.assertEqual(assemble.parse_build_stamp(stamp_bytes())["source_commit"], COMMIT)
        unstamped = json.dumps({"schema": "roadstorm.build_stamp.v1", "source_commit": "$Format:%H$",
                                "source_commit_date": "$Format:%cI$"}).encode()
        with self.assertRaisesRegex(assemble.Refusal, "unstamped"):
            assemble.parse_build_stamp(unstamped)
        for bad in (b"", b"[]", stamp_bytes(COMMIT[:39]), stamp_bytes(COMMIT.upper()),
                    json.dumps({"schema": "x", "source_commit": COMMIT}).encode(),
                    json.dumps({"schema": "roadstorm.build_stamp.v1", "source_commit": COMMIT, "source_commit_date": "2026-12-06"}).encode()):
            with self.subTest(bad=bad), self.assertRaises(assemble.Refusal):
                assemble.parse_build_stamp(bad)

    def test_committed_stamp_is_the_export_subst_placeholder(self):
        data = (REPO / assemble.STAMP_PATH).read_text(encoding="utf-8")
        if "$Format:" in data:
            self.assertEqual(data, PLACEHOLDER_STAMP)
        else:
            # Running from a `git archive` export: the stamp must be substituted.
            self.assertTrue(assemble.FULL_SHA.match(assemble.parse_build_stamp(data.encode("utf-8"))["source_commit"]))
        attributes = (REPO / "assets/branding/.gitattributes").read_text(encoding="utf-8")
        self.assertIn("build_stamp.json export-subst", attributes.splitlines())

    def test_report_parser_keeps_platform_fields_and_strips_comments(self):
        report = assemble.parse_smoke_report(
            "purpose=smoke  # note\nhead_commit=%s\n\nplatform=Linux preset=\"Linux x86-64\" status=EXPORTED out=Roadstorm-Linux-x86_64\n"
            "  package_inventory=PASS components=3 report=/x\n  package_inventory=PASS\n\n# Honest status\nnotarized=false  # none\n" % COMMIT)
        self.assertEqual(report["header"]["purpose"], "smoke")
        self.assertEqual(report["platforms"]["Linux"]["out"], "Roadstorm-Linux-x86_64")
        self.assertEqual(report["platforms"]["Linux"]["fields"]["package_inventory"], ["PASS components=3 report=/x", "PASS"])
        self.assertEqual(report["honest"], {"notarized": "false"})

    def test_unregistered_assets_ignore_build_stamp_and_registered_paths(self):
        paths = ["assets/branding/build_stamp.json", "assets/branding/roadstorm_icon.svg.import", "assets/audio/a.ogg.import",
                 ".godot/imported/a.ogg-1.oggvorbisstr", "src/boot/boot.gdc"]
        self.assertEqual(assemble.unregistered_packaged_assets(paths, {"assets/audio/a.ogg"}), ["assets/branding/roadstorm_icon.svg"])

    def test_quotes_and_disclosure_come_from_committed_documents(self):
        licenses = (REPO / "licenses/README.md").read_text(encoding="utf-8")
        self.assertTrue(assemble.extract_quote(licenses, "Release description").startswith("Original Roadstorm Racer! source is released under the Unlicense."))
        self.assertIn("CC0 1.0 Universal", assemble.extract_quote(licenses, "CC0 asset notice"))
        disclosure = assemble.extract_disclosure((REPO / "README.md").read_text(encoding="utf-8"))
        self.assertTrue(disclosure.startswith("LLM disclosure:"))
        self.assertNotIn("](", disclosure)
        with self.assertRaises(assemble.Refusal):
            assemble.extract_disclosure("# No label here\n")

    def test_distribution_status_allows_only_platform_and_rights_gates_in_a_prerelease(self):
        status = assemble.distribution_status
        self.assertEqual(status([]), "DISTRIBUTION_CANDIDATE")
        allowed = [{"id": "gate:" + gate, "detail": ""} for gate in PRERELEASE_GATES]
        self.assertEqual(status(allowed), "DEVELOPMENT_PRERELEASE")
        for gate in PRERELEASE_GATES:
            self.assertEqual(status([{"id": "gate:" + gate, "detail": ""}]), "DEVELOPMENT_PRERELEASE")
        for other in ["gate:" + gate for gate in PUBLICATION_GATES] + [
                "gate:new_unlisted_gate", "smoke_purpose", "release_excluded_candidates", "unregistered_assets",
                "bundle_identifier", "product_title", "source_repository_unchecked", "prerelease_version",
                "release_notes", "macos_launch", "templates_unverified", "platforms_incomplete"]:
            with self.subTest(blocker=other):
                self.assertEqual(status(allowed + [{"id": other, "detail": ""}]), "NOT_FOR_DISTRIBUTION")
                self.assertEqual(status([{"id": other, "detail": ""}]), "NOT_FOR_DISTRIBUTION")

    def test_release_notes_section_is_found_by_exact_version(self):
        text = "Notes\n\n## 0.1.0-dev.1 (development pre-release)\n\nFirst.\n- item\n\n## 0.1.0-dev\n\nOlder.\n"
        self.assertEqual(assemble.release_notes_section(text, "0.1.0-dev.1"), ["First.", "- item"])
        self.assertEqual(assemble.release_notes_section(text, "0.1.0-dev"), ["Older."])
        self.assertIsNone(assemble.release_notes_section(text, "0.1.0-dev.2"))
        self.assertIsNone(assemble.release_notes_section(text, "0.1.0"))
        self.assertIsNone(assemble.release_notes_section("## 1.0.0\n\n", "1.0.0"), "an empty section is missing")

    def test_zip_writer_is_reproducible_and_keeps_modes(self):
        root = Path(tempfile.mkdtemp(prefix="release-zip."))
        self.addCleanup(shutil.rmtree, root, ignore_errors=True)
        entries = [("top/b.txt", 0o644, b"b"), ("top/a", 0o755, b"a" * 1000)]
        assemble.write_zip(root / "one.zip", entries, (2026, 12, 6, 10, 20, 30))
        assemble.write_zip(root / "two.zip", list(reversed(entries)), (2026, 12, 6, 10, 20, 30))
        self.assertEqual((root / "one.zip").read_bytes(), (root / "two.zip").read_bytes())
        listing = assemble.archive_listing(root / "one.zip")
        self.assertEqual([(item["path"], item["mode"]) for item in listing], [("top/a", "755"), ("top/b.txt", "644")])
        with self.assertRaises(FileExistsError):
            assemble.write_zip(root / "one.zip", entries, (2026, 12, 6, 10, 20, 30))


class AssembleTests(AssemblerTestCase):
    def test_smoke_build_is_labelled_not_for_distribution_with_blockers(self):
        fixture = self.fixture()
        code, stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 0, stderr)
        manifest = json.loads((out / "release-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["distribution_status"], "NOT_FOR_DISTRIBUTION")
        self.assertEqual(manifest["build_id"], "0.1.0-dev+0123456789ab")
        ids = {b["id"] for b in manifest["blockers"]}
        for expected in ("smoke_purpose", "release_excluded_candidates", "gate:m9_7_publication", "gate:m9_6_title",
                         "gate:m9_6_destination", "gate:m9_2_windows", "package_version_metadata", "unregistered_assets",
                         "bundle_identifier", "source_repository_unchecked"):
            self.assertIn(expected, ids)
        self.assertEqual(len(manifest["blockers"]), len(ids), "blocker ids must not repeat")
        candidates = next(b for b in manifest["blockers"] if b["id"] == "release_excluded_candidates")
        self.assertTrue(candidates["detail"].startswith("Linux/Windows/macOS: 1 release_inclusion=false"), candidates)
        self.assertEqual(len(manifest["archives"]), 3)
        for entry in manifest["archives"]:
            self.assertTrue(entry["name"].startswith("Roadstorm-0.1.0-dev-0123456789ab-"))
            self.assertTrue(entry["name"].endswith("-NOT_FOR_DISTRIBUTION.zip"))
            self.assertEqual(entry["checks"]["notice_verify"], "PASS")
            names = {item["path"].split("/", 1)[1] for item in entry["files"]}
            for required in ("README.txt", "NOTICE.txt", "BUILD_INFO.json", "LICENSE", "NOTICE_SELECTION.json",
                             "NOT_FOR_DISTRIBUTION.txt", "licenses/CC0-1.0-legalcode.txt", "licenses/GODOT-LICENSE-MIT.txt"):
                self.assertIn(required, names)
            readme = self.read_member(out / entry["name"], "/README.txt")
            self.assertIn("STATUS: NOT FOR DISTRIBUTION", readme)
            self.assertIn("LLM disclosure:", readme)
            self.assertIn(COMMIT, readme)
            info = json.loads(self.read_member(out / entry["name"], "/BUILD_INFO.json"))
            self.assertEqual(info["distribution_status"], "NOT_FOR_DISTRIBUTION")
            self.assertFalse(info["platform_claims"]["target_os_verified"])
        mac = next(e for e in manifest["archives"] if e["platform"] == "macOS")
        self.assertEqual(mac["checks"]["codesign_verify"], "PASS")
        mac_readme = self.read_member(out / mac["name"], "/README.txt")
        self.assertIn("NOT notarized", mac_readme)
        self.assertIn("Intel (x86_64) slice is untested", mac_readme)
        self.assertIn(("755", "Roadstorm Racer!.app/Contents/MacOS/Roadstorm Racer!"),
                      {(item["mode"], item["path"].split("/", 1)[1]) for item in mac["files"]})
        for platform in ("Windows", "Linux"):
            entry = next(e for e in manifest["archives"] if e["platform"] == platform)
            readme = self.read_member(out / entry["name"], "/README.txt")
            self.assertIn("The packaging tools did not launch it on %s" % platform, readme)
            self.assertIn("nothing about this package has been verified on its target operating system", readme)
        notice = self.read_member(out / mac["name"], "/NOTICE.txt")
        self.assertIn("Original Roadstorm Racer! source is released under the Unlicense.", notice)
        self.assertIn("CC0 1.0 Universal", notice)
        self.assertEqual(manifest["platform_claims"]["macOS"]["notarized"], False)
        sums = (out / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(sums), 5)
        self.assertIn("RELEASE_NOTES.md", {line.split("  ", 1)[1] for line in sums})
        for line in sums:
            digest, name = line.split("  ", 1)
            self.assertEqual(digest, hashlib.sha256((out / name).read_bytes()).hexdigest())
        self.assertEqual(self.run_tool("verify", "--dir", out, "--snapshot", fixture.snapshot)[0], 0)
        self.assertFalse(any(p.name.startswith(".verify.") for p in out.iterdir()))

    def test_assembly_is_byte_reproducible(self):
        fixture = self.fixture()
        first = self.assemble(fixture, "first")
        second = self.assemble(fixture, "second")
        self.assertEqual((first[0], second[0]), (0, 0))
        names = sorted(p.name for p in first[3].iterdir())
        self.assertEqual(names, sorted(p.name for p in second[3].iterdir()))
        for name in names:
            self.assertEqual((first[3] / name).read_bytes(), (second[3] / name).read_bytes(), name)

    def test_distributable_intent_refuses_while_blockers_remain(self):
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable")
        self.assertEqual(code, 1)
        self.assertIn("REFUSED", stderr)
        self.assertIn("gate:m9_7_publication", stderr)
        self.assertFalse(out.exists())

    def test_release_excluded_candidates_alone_block_distribution(self):
        fixture = self.fixture(repo=True, gates_closed=True, **dict(CLEAN_RELEASE, candidates_packaged=True))
        code, _stdout, stderr, _out = self.assemble(fixture, "out", "--intent", "distributable", "--repo", fixture.repo)
        self.assertEqual(code, 1)
        self.assertIn("[release_excluded_candidates] Linux/Windows/macOS", stderr)
        self.assertEqual(self.blocker_ids(stderr), {"release_excluded_candidates"})

    def test_only_a_clean_release_with_closed_gates_becomes_a_candidate(self):
        fixture = self.fixture(repo=True, gates_closed=True, **CLEAN_RELEASE)
        code, stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable", "--repo", fixture.repo)
        self.assertEqual(code, 0, stderr + stdout)
        manifest = json.loads((out / "release-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual((manifest["distribution_status"], manifest["blockers"]), ("DISTRIBUTION_CANDIDATE", []))
        binding = manifest["source"]["binding"]
        self.assertEqual((binding["archive_sha256_verified"], binding["candidate_digest_verified"],
                          binding["repository_verified"], binding["head_tree_verified"]), (True, True, True, True))
        self.assertEqual([record["path"] for record in binding["gate_records"]],
                         [assemble.GATES_PATH, "docs/evidence/fixture-gate.md"])
        code, identity_out, stderr = self.run_tool("identity", "--repo", fixture.repo)
        self.assertEqual(code, 0, stderr)
        self.assertIn("gates_digest=%s" % binding["gates_digest"], identity_out.splitlines())
        for entry in manifest["archives"]:
            self.assertNotIn("NOT_FOR_DISTRIBUTION", entry["name"])
            self.assertNotIn("NOT_FOR_DISTRIBUTION.txt", {item["path"].split("/", 1)[1] for item in entry["files"]})
        mac = next(e for e in manifest["archives"] if e["platform"] == "macOS")
        readme = self.read_member(out / mac["name"], "/README.txt")
        self.assertIn("NOT notarized", readme)
        self.assertNotIn("NEVER launched", readme)
        self.assertEqual(manifest["platform_claims"]["macOS"]["notarized"], False)
        windows = next(e for e in manifest["archives"] if e["platform"] == "Windows")
        self.assertIn("docs/evidence/fixture-gate.md", self.read_member(out / windows["name"], "/README.txt"))
        self.assertEqual(self.run_tool("verify", "--dir", out)[0], 0)

    def test_each_owner_gate_individually_blocks(self):
        for gate_id in assemble.REQUIRED_GATES:
            with self.subTest(gate=gate_id):
                def reopen(gates, gate_id=gate_id):
                    for gate in gates["gates"]:
                        if gate["id"] == gate_id:
                            gate["status"], gate["evidence"] = "open", None
                fixture = self.fixture(repo=True, gates_closed=True, gates_edit=reopen, **CLEAN_RELEASE)
                code, _stdout, stderr, _out = self.assemble(fixture, "out", "--intent", "distributable", "--repo", fixture.repo)
                self.assertEqual(code, 1)
                self.assertEqual(self.blocker_ids(stderr), {"gate:" + gate_id})

    def test_placeholder_or_mismatched_bundle_identifier_blocks_distribution(self):
        for options in ({"bundle_id": "dev.roadstorm.placeholder"}, {"plist_bundle_id": "dev.roadstorm.placeholder"},
                        {"plist_bundle_id": "dev.roadstorm.other"}, {"bundle_id": "org.example.racer"}):
            with self.subTest(**options):
                fixture = self.fixture(gates_closed=True, **dict(CLEAN_RELEASE, **options))
                code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable")
                self.assertEqual(code, 1, stderr)
                self.assertIn("bundle_identifier", self.blocker_ids(stderr))
                self.assertFalse(out.exists())

    def test_default_engine_icon_and_title_and_templates_block(self):
        fixture = self.fixture(purpose="release", candidates_packaged=False, gates_closed=True, metadata="matching",
                               register_icon=True, default_icon=True, config_name="Private Lab Name", templates=False)
        code, _stdout, stderr, _out = self.assemble(fixture, "out", "--intent", "distributable")
        self.assertEqual(code, 1)
        for expected in ("engine_default_icon", "product_title", "templates_unverified"):
            self.assertIn(expected, stderr)

    def test_template_digest_mismatch_is_refused(self):
        fixture = self.fixture()
        (fixture.templates / "macos.zip").write_bytes(b"tampered")
        code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 1)
        self.assertIn("templates differ", stderr)
        self.assertFalse(out.exists())


class PrereleaseTests(AssemblerTestCase):
    """The owner-authorized development pre-release state (2026-12-07)."""

    def prerelease_fixture(self, **options) -> Fixture:
        merged = dict(CLEAN_RELEASE, repo=True, gates_closed="publication", version="0.1.0-dev.1")
        merged.update(options)
        return self.fixture(**merged)

    def test_publication_authorized_with_platform_and_rights_gates_open_is_a_development_prerelease(self):
        # The theme is packaged and released on the owner's approval, not a review.
        fixture = self.prerelease_fixture(owner_approved_theme=True, candidates_packaged=True)
        code, stdout, stderr, out = self.assemble(fixture, "out", "--intent", "prerelease", "--repo", fixture.repo)
        self.assertEqual(code, 0, stderr + stdout)
        manifest = json.loads((out / "release-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["distribution_status"], "DEVELOPMENT_PRERELEASE")
        self.assertEqual({b["id"] for b in manifest["blockers"]}, {"gate:" + gate for gate in PRERELEASE_GATES})
        self.assertEqual([gate["id"] for gate in manifest["open_gates"]], list(PRERELEASE_GATES))
        self.assertEqual(manifest["unverified_platforms"], ["macOS", "Windows", "Linux"])
        self.assertEqual(manifest["owner_approved_assets"]["Linux"], ["audio.theme_candidate"])
        self.assertIn("distribution_status=DEVELOPMENT_PRERELEASE", stdout)
        for entry in manifest["archives"]:
            self.assertNotIn("NOT_FOR_DISTRIBUTION", entry["name"])
            names = {item["path"].split("/", 1)[1] for item in entry["files"]}
            for required in ("DEVELOPMENT_PRERELEASE.txt", "README.txt", "CONTROLS.txt", "KNOWN_ISSUES.txt",
                             "RELEASE_NOTES.txt", "NOTICE.txt", "BUILD_INFO.json"):
                self.assertIn(required, names)
            self.assertNotIn("NOT_FOR_DISTRIBUTION.txt", names)
            readme = self.read_member(out / entry["name"], "/README.txt")
            self.assertIn("STATUS: DEVELOPMENT PRE-RELEASE", readme)
            self.assertIn("It is not the finished game and it is not release-ready", readme)
            self.assertNotIn("distribution candidate", readme)
            for gate in PRERELEASE_GATES:
                self.assertIn("[%s]" % gate, readme)
            for display in assemble.PLATFORM.DISPLAY.values():
                self.assertIn("- %s" % display, readme)
            self.assertIn("1 registered assets in this package are included on the owner's approval", readme)
            stamp = self.read_member(out / entry["name"], "/DEVELOPMENT_PRERELEASE.txt")
            self.assertIn("development pre-release", stamp)
            self.assertIn("m9_2_windows", stamp)
            info = json.loads(self.read_member(out / entry["name"], "/BUILD_INFO.json"))
            self.assertEqual(info["distribution_status"], "DEVELOPMENT_PRERELEASE")
            self.assertEqual(info["open_gates"], list(PRERELEASE_GATES))
            self.assertFalse(info["platform_claims"]["target_os_verified"])
        notes = (out / "RELEASE_NOTES.md").read_text(encoding="utf-8")
        self.assertTrue(notes.startswith("# Roadstorm Racer! 0.1.0-dev.1 (development pre-release)"))
        self.assertIn("It is not the finished game and it is not release-ready", notes)
        self.assertIn("Fixture build notes.", notes)
        self.assertIn("## Open release gates", notes)
        self.assertIn("Not verified on its target operating system (PLAN M9.2).", notes)
        self.assertIn("not notarized", notes)
        self.assertNotIn("Distribution candidate", notes)
        self.assertEqual(manifest["release_notes"]["sha256"], sha(notes.encode("utf-8")))
        self.assertEqual(self.run_tool("verify", "--dir", out, "--snapshot", fixture.snapshot)[0], 0)
        code, _stdout, stderr, refused = self.assemble(fixture, "refused", "--intent", "distributable", "--repo", fixture.repo)
        self.assertEqual(code, 1)
        self.assertIn("status is DEVELOPMENT_PRERELEASE", stderr)
        self.assertFalse(refused.exists())

    def test_open_publication_side_gate_keeps_not_for_distribution(self):
        for gate_id in PUBLICATION_GATES:
            with self.subTest(gate=gate_id):
                def reopen(gates, gate_id=gate_id):
                    for gate in gates["gates"]:
                        if gate["id"] == gate_id:
                            gate["status"], gate["evidence"] = "open", None
                fixture = self.prerelease_fixture(gates_edit=reopen)
                code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "prerelease", "--repo", fixture.repo)
                self.assertEqual(code, 1, stderr)
                self.assertIn("status is NOT_FOR_DISTRIBUTION", stderr)
                self.assertIn("gate:" + gate_id, self.blocker_ids(stderr))
                self.assertFalse(out.exists())
                code, _stdout, stderr, out = self.assemble(fixture, "labelled", "--repo", fixture.repo)
                self.assertEqual(code, 0, stderr)
                manifest = json.loads((out / "release-manifest.json").read_text(encoding="utf-8"))
                self.assertEqual(manifest["distribution_status"], "NOT_FOR_DISTRIBUTION")
                for entry in manifest["archives"]:
                    self.assertTrue(entry["name"].endswith("-NOT_FOR_DISTRIBUTION.zip"))
                    self.assertNotIn("DEVELOPMENT PRE-RELEASE", self.read_member(out / entry["name"], "/README.txt"))

    def test_any_other_blocker_keeps_not_for_distribution(self):
        cases = {
            "release_excluded_candidates": ({"candidates_packaged": True}, True),
            "smoke_purpose": ({"purpose": "smoke"}, True),
            "source_repository_unchecked": ({}, False),
            "bundle_identifier": ({"bundle_id": "dev.roadstorm.placeholder"}, True),
        }
        for blocker, (options, with_repo) in cases.items():
            with self.subTest(blocker=blocker):
                fixture = self.prerelease_fixture(**options)
                extra = ("--repo", fixture.repo) if with_repo else ()
                code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "prerelease", *extra)
                self.assertEqual(code, 1, stderr)
                self.assertIn(blocker, self.blocker_ids(stderr))
                self.assertIn("status is NOT_FOR_DISTRIBUTION", stderr)
                self.assertFalse(out.exists())

    def test_prerelease_requires_a_prerelease_version(self):
        fixture = self.prerelease_fixture(version="0.1.0")
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "prerelease", "--repo", fixture.repo)
        self.assertEqual(code, 1, stderr)
        self.assertIn("prerelease_version", self.blocker_ids(stderr))
        self.assertFalse(out.exists())

    def test_release_notes_must_cover_the_version(self):
        fixture = self.prerelease_fixture(notes_version="0.1.0-dev.0")
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "prerelease", "--repo", fixture.repo)
        self.assertEqual(code, 1, stderr)
        self.assertIn("release_notes", self.blocker_ids(stderr))

    def test_verify_rejects_a_status_its_blockers_do_not_allow(self):
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 0, stderr)
        path = out / "release-manifest.json"
        manifest = json.loads(path.read_text(encoding="utf-8"))
        manifest["distribution_status"] = "DEVELOPMENT_PRERELEASE"
        path.write_text(json.dumps(manifest), encoding="utf-8")
        sums = out / "SHA256SUMS"
        sums.write_text("".join(
            line + "\n" if not line.endswith("  release-manifest.json") else "%s  release-manifest.json\n" % sha(path.read_bytes())
            for line in sums.read_text(encoding="utf-8").splitlines()), encoding="utf-8")
        code, stdout, stderr = self.run_tool("verify", "--dir", out)
        self.assertEqual(code, 1, stdout + stderr)
        self.assertIn("its blockers make it NOT_FOR_DISTRIBUTION", stderr)

    def test_verify_requires_the_release_notes(self):
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 0, stderr)
        (out / "RELEASE_NOTES.md").write_text("tampered\n", encoding="utf-8")
        code, stdout, stderr = self.run_tool("verify", "--dir", out)
        self.assertEqual(code, 1, stdout + stderr)
        self.assertIn("checksum mismatch: RELEASE_NOTES.md", stderr)


class CommittedReleaseStateTests(unittest.TestCase):
    """The committed gate record, version and player documents agree."""

    def test_owner_decisions_close_only_the_publication_side_gates(self):
        gates = {gate["id"]: gate for gate in assemble.parse_gates((REPO / assemble.GATES_PATH).read_bytes())}
        for gate_id in PUBLICATION_GATES:
            self.assertEqual((gates[gate_id]["status"], gates[gate_id]["evidence"]), ("closed", OWNER_RECORD))
        self.assertTrue((REPO / OWNER_RECORD).is_file())
        for gate_id in PRERELEASE_GATES:
            self.assertEqual(gates[gate_id]["status"], "open", gate_id)

    def test_committed_release_notes_cover_the_project_version(self):
        project = (REPO / "project.godot").read_text(encoding="utf-8")
        version = assemble.read_ini_value(project, "application", "config/version")
        notes = (REPO / assemble.PLAYER_DOCS_DIR / "RELEASE_NOTES.txt").read_text(encoding="utf-8")
        self.assertIsNotNone(assemble.release_notes_section(notes, version), version)
        for name in assemble.PLAYER_DOCS:
            self.assertTrue((REPO / assemble.PLAYER_DOCS_DIR / name).is_file(), name)

    def test_bundle_identifier_is_derived_from_the_release_repository(self):
        presets = (REPO / "export_presets.cfg").read_text(encoding="utf-8")
        section = assemble.preset_sections(presets)[assemble.MACOS_PRESET]
        identifier = assemble.read_ini_value(presets, section, "application/bundle_identifier")
        self.assertEqual(identifier, "io.github.l-k-m.roadstorm")
        self.assertTrue(assemble.BUNDLE_ID.match(identifier))
        self.assertFalse(assemble.RESERVED_BUNDLE_LABELS & set(identifier.split(".")))


class RefusalTests(AssemblerTestCase):
    def assert_refused(self, fixture, needle, *extra):
        code, _stdout, stderr, out = self.assemble(fixture, "out", *extra)
        self.assertEqual(code, 1, stderr)
        self.assertIn(needle, stderr)
        self.assertFalse(out.exists(), "a hard refusal must not write output")

    def test_refuses_another_commit(self):
        self.assert_refused(self.fixture(report_commit=OTHER_COMMIT), "not the requested source commit")

    def test_refuses_unstamped_working_tree_build(self):
        unstamped = json.dumps({"schema": "roadstorm.build_stamp.v1", "source_commit": "$Format:%H$",
                                "source_commit_date": "$Format:%cI$"}).encode()
        self.assert_refused(self.fixture(stamp=unstamped), "unstamped")

    def test_refuses_stamp_for_another_commit(self):
        self.assert_refused(self.fixture(stamp=stamp_bytes(OTHER_COMMIT)), "build stamp names")

    def test_refuses_packed_stamp_that_differs(self):
        self.assert_refused(self.fixture(pck_stamp=stamp_bytes(OTHER_COMMIT)), "packed assets/branding/build_stamp.json differs")

    def test_refuses_package_file_changed_after_inventory(self):
        fixture = self.fixture()
        (fixture.smoke / "package-Linux" / "licenses/GODOT-LICENSE-MIT.txt").write_text("tampered", encoding="utf-8")
        self.assert_refused(fixture, "changed after the inventory check")

    def test_refuses_unverified_extra_file(self):
        fixture = self.fixture()
        (fixture.smoke / "package-Windows" / "extra.dll").write_bytes(b"x")
        self.assert_refused(fixture, "was not verified by the inventory")

    def test_refuses_missing_inventory_component(self):
        fixture = self.fixture()
        (fixture.smoke / "package-Linux" / "licenses/notices/linux_x86_64/component-libpng-zlib.txt").unlink()
        self.assert_refused(fixture, "missing inventory components: licenses/notices/linux_x86_64/component-libpng-zlib.txt")

    def test_refuses_artifact_name_outside_the_package(self):
        fixture = self.fixture()
        report = fixture.smoke / assemble.REPORT_NAME
        report.write_text(report.read_text(encoding="utf-8").replace("out=Roadstorm-Linux-x86_64\n", "out=../Roadstorm-Linux-x86_64\n"), encoding="utf-8")
        self.assert_refused(fixture, "unsafe relative path")

    def test_refuses_failed_inventory(self):
        fixture = self.fixture()
        path = fixture.smoke / "package-inventory-macOS.json"
        inventory = json.loads(path.read_text(encoding="utf-8"))
        inventory["verdict"] = "FAIL"
        path.write_text(json.dumps(inventory), encoding="utf-8")
        self.assert_refused(fixture, "inventory verdict")

    def test_refuses_closed_gate_without_evidence_and_missing_gates(self):
        def close_without_evidence(gates):
            gates["gates"][0]["status"] = "closed"
        self.assert_refused(self.fixture(gates_edit=close_without_evidence), "needs a docs/evidence/ record")

        def cite_missing(gates):
            gates["gates"][0]["status"], gates["gates"][0]["evidence"] = "closed", "docs/evidence/missing.md"
        self.assert_refused(self.fixture(gates_edit=cite_missing), "docs/evidence/missing.md")

        def drop_publication(gates):
            gates["gates"] = [g for g in gates["gates"] if g["id"] != "m9_7_publication"]
        self.assert_refused(self.fixture(gates_edit=drop_publication), "missing required gates: m9_7_publication")

    def test_refuses_a_symlinked_directory_in_a_package(self):
        fixture = self.fixture()
        elsewhere = fixture.root / "elsewhere"
        elsewhere.mkdir()
        (elsewhere / "unverified.txt").write_text("not in the inventory", encoding="utf-8")
        (fixture.smoke / "package-Linux" / "linked").symlink_to(elsewhere, target_is_directory=True)
        self.assert_refused(fixture, "symlink")

    def test_inventory_component_count_is_bound_to_the_report(self):
        fixture = self.fixture()
        (fixture.smoke / "package-Windows" / "extra.dll").write_bytes(b"x")
        path = fixture.smoke / "package-inventory-Windows.json"
        inventory = json.loads(path.read_text(encoding="utf-8"))
        inventory["components"].append({"name": "extra.dll", "bytes": 1, "sha256": sha(b"x")})
        path.write_text(json.dumps(inventory), encoding="utf-8")
        self.assert_refused(fixture, "smoke report recorded")

    def test_inventory_pck_and_candidate_records_are_rechecked(self):
        fixture = self.fixture()
        path = fixture.smoke / "package-inventory-Linux.json"
        inventory = json.loads(path.read_text(encoding="utf-8"))
        inventory["pck"]["paths"].remove("assets/audio/theme.ogg.import")
        path.write_text(json.dumps(inventory), encoding="utf-8")
        self.assert_refused(fixture, "pck paths")
        fixture = self.fixture()
        path = fixture.smoke / "package-inventory-Linux.json"
        inventory = json.loads(path.read_text(encoding="utf-8"))
        inventory["policy"]["release_candidates"]["candidates"][0]["packaged_paths"] = []
        path.write_text(json.dumps(inventory), encoding="utf-8")
        self.assert_refused(fixture, "release-candidate record")

    def test_existing_output_is_never_overwritten(self):
        fixture = self.fixture()
        (fixture.root / "out").mkdir()
        code, _stdout, stderr, _out = self.assemble(fixture)
        self.assertEqual(code, 2)
        self.assertIn("already exists", stderr)

    def test_codesign_failure_on_assembled_app_is_fatal_and_marked(self):
        os.environ["FAKE_CODESIGN_EXIT"] = "1"
        code, _stdout, stderr, out = self.assemble(self.fixture())
        self.assertEqual(code, 1)
        self.assertIn("codesign --verify failed", stderr)
        self.assertTrue((out / "ASSEMBLY_FAILED.txt").is_file())
        self.assertFalse((out / "release-manifest.json").exists())

    def test_verify_detects_a_modified_archive(self):
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 0, stderr)
        archive = sorted(out.glob("*.zip"))[0]
        data = bytearray(archive.read_bytes())
        data[-30] ^= 0xFF
        archive.write_bytes(bytes(data))
        code, _stdout, stderr = self.run_tool("verify", "--dir", out)
        self.assertEqual(code, 1)
        self.assertIn("checksum mismatch", stderr)


class RegistryReleaseTests(AssemblerTestCase):
    """A registry entry marked for release needs an approved review or a
    complete owner approval; export_smoke only excludes release_inclusion=false,
    so the assembler must refuse the rest itself (review round 1, 2026-12-07)."""

    def theme_fixture(self, edit):
        def registry_edit(registry):
            edit(registry["assets"][0]["review"])
        return self.fixture(owner_approved_theme=True, registry_edit=registry_edit)

    def assert_refused(self, fixture, needle):
        code, _stdout, stderr, out = self.assemble(fixture, "out")
        self.assertEqual(code, 1, stderr)
        self.assertIn("marks entries for release that no approved review or owner approval allows", stderr)
        self.assertIn(needle, stderr)
        self.assertFalse(out.exists(), "a hard refusal must not write output")

    def test_owner_approved_pending_entry_assembles(self):
        code, _stdout, stderr, _out = self.assemble(self.fixture(owner_approved_theme=True), "out")
        self.assertEqual(code, 0, stderr)

    def test_rejected_entry_marked_for_release_is_refused(self):
        self.assert_refused(self.theme_fixture(lambda review: review.update(status="rejected")),
                            "audio.theme_candidate: review.status is rejected")

    def test_release_inclusion_without_review_or_basis_is_refused(self):
        self.assert_refused(self.theme_fixture(lambda review: review.pop("release_basis")),
                            "no review.release_basis")

    def test_release_basis_record_must_be_in_the_candidate(self):
        self.assert_refused(self.theme_fixture(lambda review: review["release_basis"].update(
            record="docs/evidence/missing.md")), "release_basis.record docs/evidence/missing.md")

    def test_release_basis_fields_must_be_complete(self):
        cases = {
            "kind": ("kind", "owner_said_so", "release_basis.kind"),
            "statement": ("statement", "unknown", "release_basis.statement is missing or unknown"),
            "date": ("date", "2026-02-30", "is not a real YYYY-MM-DD date"),
            "record": ("record", "notes/approval.md", "release_basis.record notes/approval.md"),
        }
        for label, (key, value, needle) in cases.items():
            with self.subTest(label):
                self.assert_refused(self.theme_fixture(
                    lambda review, key=key, value=value: review["release_basis"].update({key: value})), needle)

    def test_pure_rule_matches_the_validator(self):
        present = {"docs/evidence/a.md"}.__contains__
        basis = {"kind": "owner_approval", "date": "2026-12-07", "record": "docs/evidence/a.md",
                 "statement": "yes", "scope": "all"}
        registry = {"assets": [
            {"id": "approved", "review": {"status": "approved", "release_inclusion": True}},
            {"id": "owner", "review": {"status": "pending", "release_inclusion": True, "release_basis": basis}},
            {"id": "excluded", "review": {"status": "rejected", "release_inclusion": False}},
            {"id": "rejected", "review": {"status": "rejected", "release_inclusion": True, "release_basis": basis}},
            {"id": "bare", "review": {"status": "pending", "release_inclusion": True}},
        ]}
        problems = assemble.release_inclusion_problems(registry, present)
        self.assertEqual([problem.split(":", 1)[0] for problem in problems], ["rejected", "bare"])
        self.assertEqual(assemble.release_inclusion_problems({}, present), ["the registry has no assets list"])


class BindingTests(AssemblerTestCase):
    """The snapshot the assembler trusts must be the reviewed commit's bytes."""

    @staticmethod
    def close_gates_in_snapshot(fixture: Fixture, evidence: str = "docs/evidence/forged.md") -> None:
        if not (fixture.snapshot / evidence).exists():
            fixture.write(evidence, "# Written after the smoke run\n")
        path = fixture.snapshot / assemble.GATES_PATH
        gates = json.loads(path.read_text(encoding="utf-8"))
        for gate in gates["gates"]:
            gate["status"], gate["evidence"] = "closed", evidence
        path.write_text(json.dumps(gates), encoding="utf-8")

    @staticmethod
    def reopen_all(gates: dict) -> None:
        for gate in gates["gates"]:
            gate["status"], gate["evidence"] = "open", None

    def test_gates_closed_in_the_snapshot_after_the_smoke_run_are_refused(self):
        fixture = self.fixture(**CLEAN_RELEASE)
        self.close_gates_in_snapshot(fixture)
        code, stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable")
        self.assertEqual(code, 1, stdout + stderr)
        self.assertIn("differs from the committed archive", stderr)
        self.assertFalse(out.exists())

    def test_a_rebuilt_archive_and_report_cannot_close_gates(self):
        # The commit has an evidence file but every gate open; the edited
        # snapshot closes the gates citing it, and the archive and report
        # digests are rebuilt to match.
        fixture = self.fixture(repo=True, gates_closed=True, gates_edit=self.reopen_all, **CLEAN_RELEASE)
        self.close_gates_in_snapshot(fixture, "docs/evidence/fixture-gate.md")
        fixture.seal()
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable")
        self.assertEqual(code, 1)
        self.assertEqual(self.blocker_ids(stderr), {"source_repository_unchecked"})
        self.assertFalse(out.exists())
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--intent", "distributable", "--repo", fixture.repo)
        self.assertEqual(code, 1)
        self.assertIn("release_gates.json differs from the source repository", stderr)
        self.assertFalse(out.exists())
        # Evidence that the commit never had is refused as well.
        fixture = self.fixture(repo=True, **CLEAN_RELEASE)
        self.close_gates_in_snapshot(fixture)
        fixture.seal()
        code, _stdout, stderr, _out = self.assemble(fixture, "out", "--repo", fixture.repo)
        self.assertEqual(code, 1)
        self.assertIn("source repository has no file docs/evidence/forged.md", stderr)

    def test_report_digests_must_match_the_retained_archive(self):
        fixture = self.fixture()
        original = fixture.archive.read_bytes()
        fixture.archive.write_bytes(original + b"\0" * 1024)
        code, _stdout, stderr, out = self.assemble(fixture, "out1")
        self.assertEqual(code, 1)
        self.assertIn("archive_sha256", stderr)
        self.assertFalse(out.exists())
        fixture.archive.write_bytes(original)
        fixture.edit_report("candidate_digest=", "candidate_digest=0")
        code, _stdout, stderr, out = self.assemble(fixture, "out2")
        self.assertEqual(code, 1)
        self.assertIn("candidate_digest", stderr)
        self.assertFalse(out.exists())

    def test_head_tree_is_checked_against_the_repository(self):
        fixture = self.fixture(repo=True)
        fixture.edit_report("head_tree=%s" % fixture.tree, "head_tree=%s" % OTHER_COMMIT)
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--repo", fixture.repo)
        self.assertEqual(code, 1)
        self.assertIn("head_tree", stderr)
        self.assertFalse(out.exists())

    def test_closed_gate_evidence_must_be_a_regular_file_inside_the_snapshot(self):
        for variant in ("file", "directory"):
            with self.subTest(variant=variant):
                fixture = self.fixture(gates_closed=True)
                outside = fixture.root / "outside"
                outside.mkdir()
                (outside / "fixture-gate.md").write_text("# Fixture evidence\n", encoding="utf-8")
                evidence = fixture.snapshot / "docs/evidence/fixture-gate.md"
                if variant == "file":
                    evidence.unlink()
                    evidence.symlink_to(outside / "fixture-gate.md")
                else:
                    shutil.rmtree(evidence.parent)
                    evidence.parent.symlink_to(outside, target_is_directory=True)
                code, _stdout, stderr, out = self.assemble(fixture)
                self.assertEqual(code, 1, stderr)
                self.assertIn("symlink", stderr)
                self.assertFalse(out.exists())


class WriteFailureTests(AssemblerTestCase):
    def test_repeated_platform_is_refused_before_writing(self):
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--platform", "Linux", "--platform", "Linux")
        self.assertEqual(code, 2, stderr)
        self.assertIn("--platform Linux", stderr)
        self.assertFalse(out.exists())

    def test_any_failure_after_writing_starts_is_marked(self):
        fixture = self.fixture()
        with mock.patch.object(assemble, "verify_extracted", side_effect=OSError(28, "No space left on device")):
            code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 2, stderr)
        self.assertIn("No space left on device", (out / "ASSEMBLY_FAILED.txt").read_text(encoding="utf-8"))
        self.assertFalse((out / "release-manifest.json").exists())
        code, stdout, stderr = self.run_tool("verify", "--dir", out)
        self.assertEqual(code, 1, stdout + stderr)

    def test_archives_carry_the_bytes_verified_at_preflight(self):
        fixture = self.fixture()
        target = fixture.smoke / "package-Linux" / "Roadstorm-Linux-x86_64"
        verified = target.read_bytes()
        original = assemble.compute_blockers

        def swap_then_compute(ctx):
            target.write_bytes(b"swapped after the inventory check")
            return original(ctx)
        with mock.patch.object(assemble, "compute_blockers", side_effect=swap_then_compute):
            code, _stdout, stderr, out = self.assemble(fixture, "out", "--platform", "Linux")
        self.assertEqual(code, 0, stderr)
        with zipfile.ZipFile(next(out.glob("*.zip"))) as bundle:
            name = next(n for n in bundle.namelist() if n.endswith("/Roadstorm-Linux-x86_64"))
            self.assertEqual(bundle.read(name), verified)

    def test_missing_codesign_fails_macos_verification(self):
        fixture = self.fixture()
        code, _stdout, stderr, good = self.assemble(fixture, "good")
        self.assertEqual(code, 0, stderr)
        empty = self.temp / "no-codesign"
        empty.mkdir()
        os.environ["PATH"] = str(empty)
        code, _stdout, stderr, out = self.assemble(fixture, "out", "--platform", "macOS")
        self.assertEqual(code, 1, stderr)
        self.assertIn("codesign is not available", stderr)
        self.assertTrue((out / "ASSEMBLY_FAILED.txt").is_file())
        code, stdout, stderr = self.run_tool("verify", "--dir", good, "--snapshot", fixture.snapshot)
        self.assertEqual(code, 1, stdout)
        self.assertIn("codesign is not available", stderr)


class VerifyTests(AssemblerTestCase):
    def assembled(self) -> Path:
        fixture = self.fixture()
        code, _stdout, stderr, out = self.assemble(fixture)
        self.assertEqual(code, 0, stderr)
        return out

    def assert_verify_fails(self, out: Path, needle: str) -> None:
        code, stdout, stderr = self.run_tool("verify", "--dir", out)
        self.assertEqual(code, 1, stdout + stderr)
        self.assertIn("verify %s: FAIL" % out.resolve(), stdout)
        self.assertIn(needle, stderr)

    def test_verify_requires_exactly_one_manifest_checksum(self):
        out = self.assembled()
        sums = out / "SHA256SUMS"
        lines = sums.read_text(encoding="utf-8").splitlines()
        sums.write_text("".join(line + "\n" for line in lines if not line.endswith("  release-manifest.json")), encoding="utf-8")
        self.assert_verify_fails(out, "does not list release-manifest.json")
        manifest_line = next(line for line in lines if line.endswith("  release-manifest.json"))
        sums.write_text("".join(line + "\n" for line in lines + [manifest_line]), encoding="utf-8")
        self.assert_verify_fails(out, "duplicate SHA256SUMS entry: release-manifest.json")

    def test_verify_reports_malformed_sums_lines_as_failures(self):
        out = self.assembled()
        sums = out / "SHA256SUMS"
        lines = sums.read_text(encoding="utf-8").splitlines()
        for bad in ("garbage", "%s *x.zip" % ("0" * 64), "%s  ../escape.zip" % ("0" * 64), ""):
            with self.subTest(bad=bad):
                sums.write_text("".join(line + "\n" for line in lines + [bad]), encoding="utf-8")
                self.assert_verify_fails(out, "malformed SHA256SUMS line %d" % (len(lines) + 1))

    def test_verify_reports_a_missing_manifest_as_a_failure(self):
        out = self.assembled()
        (out / "release-manifest.json").unlink()
        self.assert_verify_fails(out, "release-manifest.json")

    def test_verify_requires_recorded_macos_signature_check(self):
        out = self.assembled()
        path = out / "release-manifest.json"
        manifest = json.loads(path.read_text(encoding="utf-8"))
        next(a for a in manifest["archives"] if a["platform"] == "macOS")["checks"]["codesign_verify"] = "NOT_RUN"
        path.write_text(json.dumps(manifest), encoding="utf-8")
        sums = out / "SHA256SUMS"
        sums.write_text("".join(
            line + "\n" if not line.endswith("  release-manifest.json") else "%s  release-manifest.json\n" % sha(path.read_bytes())
            for line in sums.read_text(encoding="utf-8").splitlines()), encoding="utf-8")
        self.assert_verify_fails(out, "codesign_verify")


class IdentityCommandTests(AssemblerTestCase):
    git = staticmethod(git)

    def test_identity_refuses_a_dirty_tree_and_archive_stamps_the_commit(self):
        repo = self.temp / "repo"
        repo.mkdir()
        self.git(repo, "init", "-q")
        (repo / "project.godot").write_text('[application]\nconfig/version="0.1.0-dev"\n', encoding="utf-8")
        (repo / "assets/branding").mkdir(parents=True)
        (repo / assemble.STAMP_PATH).write_text(PLACEHOLDER_STAMP, encoding="utf-8")
        shutil.copy(REPO / "assets/branding/.gitattributes", repo / "assets/branding/.gitattributes")
        gates_path = repo / assemble.GATES_PATH
        gates_path.parent.mkdir(parents=True)
        # The committed gate list with every gate open: this repository has no
        # evidence files.
        all_open = json.loads((REPO / assemble.GATES_PATH).read_text(encoding="utf-8"))
        for gate in all_open["gates"]:
            gate["status"], gate["evidence"] = "open", None
        gates_path.write_text(json.dumps(all_open), encoding="utf-8")
        self.git(repo, "add", "-A")
        self.git(repo, "commit", "-qm", "fixture")
        head = self.git(repo, "rev-parse", "HEAD").strip()
        code, stdout, stderr = self.run_tool("identity", "--repo", repo)
        self.assertEqual(code, 0, stderr)
        self.assertIn("build_id=0.1.0-dev+%s" % head[:12], stdout)
        open_digest = dict(line.split("=", 1) for line in stdout.splitlines())["gates_digest"]
        self.assertRegex(open_digest, "^[0-9a-f]{64}$")
        archived = subprocess.run(["git", "-C", str(repo), "archive", "HEAD", assemble.STAMP_PATH], check=True, capture_output=True).stdout
        with tempfile.TemporaryDirectory() as unpack:
            subprocess.run(["tar", "-x", "-C", unpack], input=archived, check=True)
            self.assertEqual(assemble.parse_build_stamp((Path(unpack) / assemble.STAMP_PATH).read_bytes())["source_commit"], head)
        (repo / "project.godot").write_text('[application]\nconfig/version="0.2.0-dev"\n', encoding="utf-8")
        code, _stdout, stderr = self.run_tool("identity", "--repo", repo)
        self.assertEqual(code, 1)
        self.assertIn("uncommitted tracked changes", stderr)
        code, stdout, _stderr = self.run_tool("identity", "--repo", repo, "--commit", "HEAD")
        self.assertEqual(code, 0)
        self.assertIn("version=0.1.0-dev", stdout)

        # Closing a gate changes the digest; citing uncommitted evidence is refused.
        self.git(repo, "checkout", "-q", "--", "project.godot")
        gates = json.loads(gates_path.read_text(encoding="utf-8"))
        gates["gates"][0]["status"], gates["gates"][0]["evidence"] = "closed", "docs/evidence/gate.md"
        gates_path.write_text(json.dumps(gates), encoding="utf-8")
        self.git(repo, "commit", "-qam", "close a gate without its evidence")
        code, _stdout, stderr = self.run_tool("identity", "--repo", repo)
        self.assertEqual(code, 1)
        self.assertIn("docs/evidence/gate.md", stderr)
        (repo / "docs/evidence").mkdir(parents=True)
        (repo / "docs/evidence/gate.md").write_text("# Gate evidence\n", encoding="utf-8")
        self.git(repo, "add", "-A")
        self.git(repo, "commit", "-qm", "add the evidence")
        code, stdout, stderr = self.run_tool("identity", "--repo", repo)
        self.assertEqual(code, 0, stderr)
        self.assertNotIn("gates_digest=%s" % open_digest, stdout)


class IconTests(unittest.TestCase):
    def test_generator_is_deterministic_and_matches_the_committed_icon(self):
        self.assertEqual(icon.render_svg(), icon.render_svg())
        committed = REPO / "assets/branding/roadstorm_icon.svg"
        self.assertEqual(committed.read_text(encoding="utf-8"), icon.render_svg())
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(icon.main(["--check", str(committed)]), 0)

    def test_check_fails_on_a_modified_icon(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "icon.svg"
            path.write_text(icon.render_svg().replace("#ffe45c", "#ffe45d"), encoding="utf-8")
            with contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(icon.main(["--check", str(path)]), 1)

    def test_svg_is_self_contained_flat_geometry(self):
        root = ElementTree.fromstring(icon.render_svg().encode("utf-8"))
        allowed = {"svg", "defs", "clipPath", "rect", "g", "polygon"}
        for element in root.iter():
            tag = element.tag.split("}", 1)[-1]
            self.assertIn(tag, allowed)
            for name, value in element.attrib.items():
                self.assertNotIn("href", name)
                self.assertFalse(value.startswith(("http:", "https:", "data:")) and tag != "svg", (tag, name, value))
        self.assertEqual((root.get("width"), root.get("height"), root.get("viewBox")), ("1024", "1024", "0 0 1024 1024"))

    def test_project_uses_the_icon_and_a_prerelease_version(self):
        project = (REPO / "project.godot").read_text(encoding="utf-8")
        self.assertEqual(assemble.read_ini_value(project, "application", "config/icon"), "res://assets/branding/roadstorm_icon.svg")
        version = assemble.read_ini_value(project, "application", "config/version")
        self.assertTrue(assemble.derive_identity(version, COMMIT)["prerelease"])


if __name__ == "__main__":
    unittest.main()
