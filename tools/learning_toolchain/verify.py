#!/usr/bin/env python3
"""Offline-first verification of the intended development learning pins.

Default: validate the committed pin only; no imports, installation or network.
--remote: fetch the declared upstream JSON/version metadata and require every
exact version to exist. This still does not authenticate artifacts or resolve
transitive dependencies. --venv PATH: additionally inspect an existing venv's
importlib.metadata without installing anything.
"""
import argparse
import json
from pathlib import Path
import sys
import urllib.request

PIN = Path(__file__).with_name("pin.json")
EXPECTED = {"Python": "3.11.9", "PyTorch": "2.5.1",
            "stable-baselines3": "2.4.0", "gymnasium": "0.29.1",
            "numpy": "1.26.4"}
DISTRIBUTIONS = {"Python": None, "PyTorch": "torch",
                 "stable-baselines3": "stable-baselines3",
                 "gymnasium": "gymnasium", "numpy": "numpy"}
REMOTE = {
    "Python": "https://www.python.org/ftp/python/3.11.9/",
    "PyTorch": "https://pypi.org/pypi/torch/2.5.1/json",
    "stable-baselines3": "https://pypi.org/pypi/stable-baselines3/2.4.0/json",
    "gymnasium": "https://pypi.org/pypi/gymnasium/0.29.1/json",
    "numpy": "https://pypi.org/pypi/numpy/1.26.4/json",
}


def fail(message):
    print("FAIL: " + message)
    raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remote", action="store_true",
                        help="query upstream release metadata (network required)")
    parser.add_argument("--venv", type=Path,
                        help="inspect importlib.metadata in an existing venv")
    args = parser.parse_args()
    pin = json.loads(PIN.read_text())
    packages = pin["packages"]
    if pin["schema"] != "roadstorm.learning_toolchain.pin.v1":
        fail("unsupported pin schema")
    if {p["name"]: p["version"] for p in packages} != EXPECTED:
        fail("package/version inventory differs from the reviewed pin")
    if len(packages) != len(EXPECTED):
        fail("duplicate package entries")
    for package in packages:
        for key in ("version", "url", "license", "license_url"):
            if not package.get(key):
                fail(f"{package['name']} lacks {key}")
        if not package["url"].startswith("https://"):
            fail("non-HTTPS upstream URL")
    print(f"PASS: offline pin structure, {len(packages)} exact versions and HTTPS provenance")
    if args.remote:
        for package in packages:
            name = package["name"]
            try:
                with urllib.request.urlopen(REMOTE[name], timeout=30) as response:
                    body = response.read()
                if name != "Python":
                    record = json.loads(body)
                    if record["info"]["version"] != package["version"]:
                        fail(f"{name} upstream version mismatch")
                    if not record["urls"]:
                        fail(f"{name} release has no artifacts")
            except (OSError, ValueError, KeyError) as error:
                fail(f"{name} upstream lookup failed: {error}")
            print(f"PASS: upstream release {name} {package['version']}")
    if args.venv:
        if sys.prefix == sys.base_prefix:
            fail("--venv inspection itself must run inside a venv")
        from importlib import metadata
        for package in packages:
            name = package["name"]
            if name == "Python":
                actual = ".".join(map(str, sys.version_info[:3]))
            else:
                try:
                    actual = metadata.version(DISTRIBUTIONS[name])
                except metadata.PackageNotFoundError:
                    fail(f"{name} is absent from this venv")
            if actual != package["version"]:
                fail(f"{name} installed {actual}, expected {package['version']}")
            print(f"PASS: installed {name} {actual}")
    print("NOT VERIFIED: artifact hashes/signatures and complete transitive lock; see evidence OI-06 closure conditions")


if __name__ == "__main__":
    main()
