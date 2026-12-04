#!/usr/bin/env python3
from __future__ import annotations

import argparse
import base64
import csv
from datetime import datetime, timezone
import hashlib
import importlib.metadata
import json
import math
from pathlib import Path
import platform
import re
import shutil
import sys
import sysconfig
import urllib.request


SCHEMA = "roadstorm.learning_toolchain.environment_audit.v1"
HASH_RE = re.compile(r"--hash=sha256:([0-9a-f]{64})")
PACKAGE_RE = re.compile(r"^([A-Za-z0-9_.-]+)==([^\s\\]+)")
NOTICE_SUFFIXES = {".txt", ".md", ".rst", ".license"}


def canonical_name(name: str) -> str:
    return re.sub(r"[-_.]+", "-", name).lower()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_json(value: object) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode("utf-8")


def load_json(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8"))


def ensure_output_directory(path: Path) -> None:
    if path.exists() and not path.is_dir():
        raise ValueError("--output must be a directory")
    if path.exists() and any(path.iterdir()):
        raise ValueError("--output must be new or empty")
    path.mkdir(parents=True, exist_ok=True)


def require_source_inputs(source: Path, paths: list[Path]) -> None:
    missing = [str(path.relative_to(source)) for path in paths if not path.is_file()]
    if missing:
        raise ValueError("missing source inputs: " + ", ".join(missing))


def parse_lock(path: Path) -> dict[str, dict[str, object]]:
    packages: dict[str, dict[str, object]] = {}
    current: dict[str, object] | None = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = PACKAGE_RE.match(line)
        if match:
            name, version = canonical_name(match.group(1)), match.group(2)
            if name in packages:
                raise ValueError(f"duplicate locked package: {name}")
            current = {"name": name, "version": version, "hashes": []}
            packages[name] = current
            line = line[match.end():]
        if current is None:
            raise ValueError(f"lock content before a package: {raw}")
        for digest in HASH_RE.findall(line):
            current["hashes"].append(digest)
    if not packages:
        raise ValueError("empty requirements lock")
    for name, package in packages.items():
        if not package["hashes"]:
            raise ValueError(f"locked package has no SHA-256 values: {name}")
    return packages


def parse_direct_pins(path: Path) -> dict[str, str]:
    pins: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        match = re.fullmatch(r"([A-Za-z0-9_.-]+)==([^\s]+)", line)
        if not match:
            raise ValueError(f"unsupported direct pin: {raw}")
        name = canonical_name(match.group(1))
        if name in pins:
            raise ValueError(f"duplicate direct pin: {name}")
        pins[name] = match.group(2)
    return pins


def safe_installed_path(distribution: importlib.metadata.Distribution, relative: str, root: Path) -> Path:
    candidate = Path(relative)
    if candidate.is_absolute():
        raise ValueError(f"unsafe installed path: {relative}")
    target = Path(distribution.locate_file(candidate)).resolve()
    try:
        target.relative_to(root.resolve())
    except ValueError as error:
        raise ValueError(f"installed path escapes venv: {relative}") from error
    return target


def verify_record(distribution: importlib.metadata.Distribution, root: Path) -> dict[str, object]:
    record = distribution.read_text("RECORD")
    if record is None:
        raise ValueError(f"{distribution.metadata['Name']} has no RECORD")
    result: dict[str, object] = {"checked": 0, "unhashed": 0, "missing": [], "mismatches": [], "unsafe": []}
    for row in csv.reader(record.splitlines()):
        if not row:
            continue
        relative = row[0]
        expected = row[1] if len(row) > 1 else ""
        expected_size = row[2] if len(row) > 2 else ""
        try:
            path = safe_installed_path(distribution, relative, root)
        except ValueError as error:
            result["unsafe"].append(str(error))
            continue
        if not path.is_file():
            result["missing"].append(relative)
            continue
        if not expected:
            result["unhashed"] += 1
            continue
        algorithm, separator, encoded = expected.partition("=")
        if algorithm != "sha256" or not separator:
            result["mismatches"].append({"path": relative, "reason": f"unsupported hash {algorithm}"})
            continue
        data = path.read_bytes()
        actual = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
        if actual != encoded:
            result["mismatches"].append({"path": relative, "expected": encoded, "actual": actual})
        if expected_size:
            try:
                recorded_size = int(expected_size)
            except ValueError:
                result["mismatches"].append({"path": relative, "reason": "invalid recorded size", "expected": expected_size})
            else:
                if recorded_size != len(data):
                    result["mismatches"].append({"path": relative, "reason": "size mismatch", "expected": recorded_size, "actual": len(data)})
        result["checked"] += 1
    return result


def notice_candidates(distribution: importlib.metadata.Distribution, root: Path) -> tuple[list[dict[str, str]], list[str]]:
    notices: list[dict[str, str]] = []
    excluded_code: list[str] = []
    for item in distribution.files or []:
        relative = str(item)
        lowered = relative.lower()
        if not any(part in lowered for part in ("license", "copying", "notice")):
            continue
        path = safe_installed_path(distribution, relative, root)
        if path.suffix.lower() in {".py", ".pyc", ".pyo", ".so", ".dylib", ".dll"}:
            excluded_code.append(relative)
            continue
        if path.suffix.lower() not in NOTICE_SUFFIXES and not any(
            marker in path.name.lower() for marker in ("license", "copying", "notice")
        ):
            excluded_code.append(relative)
            continue
        if path.is_file():
            notices.append({"path": relative, "sha256": sha256_file(path)})
    return sorted(notices, key=lambda item: item["path"]), sorted(excluded_code)


def canonical_license(raw: str) -> str | None:
    if not raw:
        return None
    try:
        from packaging.licenses import canonicalize_license_expression
        return str(canonicalize_license_expression(raw))
    except (ImportError, ValueError):
        return None


def fetch_pypi_artifact(name: str, version: str, selected: dict[str, str]) -> dict[str, object]:
    url = f"https://pypi.org/pypi/{name}/{version}/json"
    with urllib.request.urlopen(url, timeout=30) as response:
        metadata = json.load(response)
    if metadata["info"]["version"] != version:
        raise ValueError(f"PyPI version mismatch for {name}")
    matches = [item for item in metadata["urls"] if item["filename"] == selected["filename"]]
    if len(matches) != 1:
        raise ValueError(f"selected PyPI artifact is not unique for {name}: {selected['filename']}")
    artifact = matches[0]
    checks = {
        "url_matches": artifact["url"] == selected["url"],
        "sha256_matches": artifact["digests"]["sha256"] == selected["sha256"],
        "not_yanked": not artifact.get("yanked", False),
    }
    if not all(checks.values()):
        raise ValueError(f"PyPI artifact metadata mismatch for {name}: {checks}")
    return {
        "metadata_url": url,
        "filename": artifact["filename"],
        "url": artifact["url"],
        "sha256": artifact["digests"]["sha256"],
        "yanked": bool(artifact.get("yanked", False)),
        "license_expression": metadata["info"].get("license_expression"),
        "license": metadata["info"].get("license"),
        "checks": checks,
    }


def interpreter_record() -> dict[str, object]:
    stdlib = Path(sysconfig.get_path("stdlib"))
    candidates = [stdlib / "LICENSE.txt", stdlib / "LICENSE", Path(sys.base_prefix) / "LICENSE.txt"]
    records = []
    for path in candidates:
        records.append({"path": str(path), "exists": path.is_file(), "sha256": sha256_file(path) if path.is_file() else None})
    return {
        "implementation": platform.python_implementation(),
        "version": platform.python_version(),
        "version_info": list(sys.version_info),
        "executable": sys.executable,
        "base_executable": sys._base_executable,
        "prefix": sys.prefix,
        "base_prefix": sys.base_prefix,
        "compiler": platform.python_compiler(),
        "platform": platform.platform(),
        "machine": platform.machine(),
        "executable_sha256": sha256_file(Path(sys._base_executable)),
        "license_candidates": records,
    }


def tensor_checksum(model: dict[str, object]) -> str:
    tensors = model.get("tensors")
    if not isinstance(tensors, list):
        raise ValueError("actor has no tensor list")
    for tensor in tensors:
        if not isinstance(tensor, dict) or set(tensor) != {"name", "shape", "values"}:
            raise ValueError("actor tensor must contain only name, shape and values")
        if not isinstance(tensor["values"], list) or not all(
            isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)
            for value in tensor["values"]
        ):
            raise ValueError("actor tensor contains nonnumeric or nonfinite values")
    return sha256_bytes(canonical_json(tensors))


def audit_model_artifact(path: Path, card_path: Path | None, summary_path: Path | None) -> dict[str, object]:
    model = load_json(path)
    if not isinstance(model, dict):
        raise ValueError(f"actor root is not an object: {path}")
    checksum = tensor_checksum(model)
    card = load_json(card_path) if card_path and card_path.is_file() else None
    summary = load_json(summary_path) if summary_path and summary_path.is_file() else None
    result: dict[str, object] = {
        "path": str(path),
        "sha256": sha256_file(path),
        "schema": model.get("schema"),
        "parameter_count": model.get("architecture", {}).get("parameter_count"),
        "tensor_count": len(model.get("tensors", [])),
        "tensor_checksum": checksum,
        "checksum_matches": model.get("checksum") == checksum,
        "data_only_tensor_contract": True,
        "card_path": str(card_path) if card_path else None,
        "card_sha256": sha256_file(card_path) if card_path and card_path.is_file() else None,
        "summary_path": str(summary_path) if summary_path else None,
        "summary_sha256": sha256_file(summary_path) if summary_path and summary_path.is_file() else None,
    }
    if isinstance(card, dict):
        result["card_schema"] = card.get("schema")
        result["card_model_sha256"] = card.get("model_sha256")
        result["card_model_matches"] = card.get("model_sha256") == result["sha256"]
        result["license_statement"] = card.get("license")
        result["status"] = card.get("status") or card.get("intended_use")
        result["has_lock_hash"] = "requirements.lock" in card.get("source_sha256", {})
        result["has_environment_hash"] = bool(card.get("environment_sha256"))
        result["absolute_source_paths"] = [
            value for value in card.get("initialization", {}).values() if isinstance(value, str) and value.startswith("/")
        ] if isinstance(card.get("initialization"), dict) else []
        exclusions = card.get("exclusions", [])
        if isinstance(exclusions, list) and card.get("corpus_transitions", 0) >= 20000:
            result["stale_exclusions"] = [item for item in exclusions if "below 20,000" in str(item)]
    if isinstance(summary, dict):
        hashes = summary.get("artifact_hashes", {})
        if isinstance(hashes, dict):
            result["summary_artifact_hashes"] = {
                name: {"expected": digest, "actual": sha256_file(path.parent / name) if (path.parent / name).is_file() else None}
                for name, digest in hashes.items()
            }
    return result


def write_notices_index(output: Path, interpreter: dict[str, object], packages: list[dict[str, object]]) -> None:
    lines = [
        "# Learning environment notice evidence",
        "",
        "Development-only evidence. This index does not approve redistribution or close OI-06.",
        "Texts are copied byte-for-byte from the inspected isolated environment.",
        "",
        "## Interpreter",
        "",
        f"- CPython {interpreter['version']}",
        f"- Base executable SHA-256: `{interpreter['executable_sha256']}`",
    ]
    for candidate in interpreter["license_candidates"]:
        if candidate["exists"]:
            lines.append(f"- License source: `{candidate['path']}`")
            lines.append(f"- License SHA-256: `{candidate['sha256']}`")
    lines.extend([
        "",
        "## Packages",
        "",
        "| Package | Version | License metadata | SPDX expression | Notice files |",
        "| --- | --- | --- | --- | ---: |",
    ])
    for package in packages:
        raw = str(package.get("license") or "").replace("\n", " ")[:100]
        lines.append(
            f"| {package['name']} | {package['version']} | {raw} | {package.get('spdx_expression') or 'unresolved'} | "
            f"{len(package['notices'])} |"
        )
    lines.extend([
        "",
        "PyTorch, NumPy, Matplotlib and Pillow bundle additional components. Their copied",
        "license files contain the component notices; a top-level SPDX expression alone",
        "is not a complete redistribution review.",
        "",
    ])
    (output / "NOTICES.md").write_text("\n".join(lines), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="Audit the isolated learning environment without installing or training")
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--venv", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--remote", action="store_true", help="verify selected artifact metadata against public PyPI JSON")
    args = parser.parse_args()
    if sys.prefix == sys.base_prefix:
        raise SystemExit("run this audit inside the isolated learning venv")
    root = Path(args.venv).resolve()
    if Path(sys.prefix).resolve() != root:
        raise SystemExit("--venv must name the interpreter environment running this audit")
    try:
        ensure_output_directory(args.output)
    except ValueError as error:
        raise SystemExit(str(error)) from error
    source = args.source.resolve()
    failures: list[str] = []
    warnings: list[str] = []
    input_paths = [
        source / "tools/learning_toolchain/pin.json",
        source / "tools/learning_pilot/requirements.in",
        source / "tools/learning_pilot/requirements.lock",
        source / "tools/learning_pilot/artifacts/environment.json",
        source / "docs/OPPONENT_AI.md",
        source / "docs/evidence/m4b-experiment-plan-v2-20261203.md",
        source / "tools/learning_pilot/m4b_experiment_v2.json",
        source / "tools/learning_pilot/ITERATION3.md",
        source / "provenance/DEPENDENCIES.md",
        source / "provenance/OPEN_ITEMS.md",
    ]
    try:
        require_source_inputs(source, input_paths)
    except ValueError as error:
        raise SystemExit(str(error)) from error
    inputs = {str(path.relative_to(source)): sha256_file(path) for path in input_paths}
    pin = load_json(source / "tools/learning_toolchain/pin.json")
    direct = parse_direct_pins(source / "tools/learning_pilot/requirements.in")
    pin_direct = {
        "torch" if package["name"] == "PyTorch" else canonical_name(package["name"]): package["version"]
        for package in pin["packages"]
        if package["name"] != "Python"
    }
    if direct != pin_direct:
        failures.append("direct requirements.in pins differ from pin.json")
    locked = parse_lock(source / "tools/learning_pilot/requirements.lock")
    environment = load_json(source / "tools/learning_pilot/artifacts/environment.json")
    environment_packages = {canonical_name(item["name"]): item for item in environment["packages"]}
    distributions = {
        canonical_name(dist.metadata["Name"]): dist
        for dist in importlib.metadata.distributions()
        if dist.metadata["Name"]
    }
    if set(locked) != set(distributions):
        failures.append(f"lock/install set differs: lock-only={sorted(set(locked) - set(distributions))}, install-only={sorted(set(distributions) - set(locked))}")
    if set(locked) != set(environment_packages):
        failures.append(f"lock/environment set differs: lock-only={sorted(set(locked) - set(environment_packages))}, environment-only={sorted(set(environment_packages) - set(locked))}")
    interpreter = interpreter_record()
    expected_python = next(package["version"] for package in pin["packages"] if package["name"] == "Python")
    interpreter["pin_expected"] = expected_python
    interpreter["pin_matches"] = interpreter["version"] == expected_python
    if not interpreter["pin_matches"]:
        warnings.append(f"interpreter pin drift: intended {expected_python}, actual {interpreter['version']}")
    license_candidate = next((item for item in interpreter["license_candidates"] if item["exists"]), None)
    if license_candidate is None:
        failures.append("CPython license text was not found at the checked standard locations")
    else:
        interpreter_license = args.output / "notices" / f"cpython-{interpreter['version']}" / "LICENSE.txt"
        interpreter_license.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(license_candidate["path"], interpreter_license)
        interpreter["license_copy"] = str(interpreter_license.relative_to(args.output))
        interpreter["license_copy_sha256"] = sha256_file(interpreter_license)
    packages: list[dict[str, object]] = []
    for name in sorted(locked):
        dist = distributions.get(name)
        if dist is None:
            continue
        version = dist.version
        if locked[name]["version"] != version:
            failures.append(f"{name} installed {version}, locked {locked[name]['version']}")
        recorded = environment_packages.get(name)
        if recorded is None:
            failures.append(f"{name} missing from environment.json")
            continue
        if recorded["version"] != version:
            failures.append(f"{name} environment.json {recorded['version']}, installed {version}")
        selected = recorded["artifact"]
        if selected["sha256"] not in locked[name]["hashes"]:
            failures.append(f"{name} selected artifact hash is absent from requirements.lock")
        record_result = verify_record(dist, root)
        if record_result["missing"] or record_result["mismatches"] or record_result["unsafe"]:
            failures.append(f"{name} installed RECORD verification failed")
        notices, excluded_code = notice_candidates(dist, root)
        if not notices:
            failures.append(f"{name} has no copied license/notice text")
        for notice in notices:
            source_path = safe_installed_path(dist, notice["path"], root)
            destination = args.output / "notices" / f"{name}-{version}" / notice["path"]
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source_path, destination)
            notice["copy"] = str(destination.relative_to(args.output))
            notice["copy_sha256"] = sha256_file(destination)
        recorded_notices = {item["path"]: item["sha256"] for item in recorded.get("license_files", [])}
        for relative, digest in recorded_notices.items():
            path = safe_installed_path(dist, relative, root)
            if not path.is_file() or sha256_file(path) != digest:
                failures.append(f"{name} environment.json notice hash mismatch: {relative}")
        raw_license = dist.metadata.get("License-Expression") or dist.metadata.get("License") or ""
        package: dict[str, object] = {
            "name": name,
            "version": version,
            "artifact": selected,
            "wheel_tags": recorded.get("wheel_tags", []),
            "license": raw_license,
            "spdx_expression": canonical_license(raw_license),
            "notices": notices,
            "excluded_code_paths": excluded_code,
            "record_verification": record_result,
            "environment_license_files": recorded.get("license_files", []),
        }
        if args.remote:
            try:
                package["pypi_metadata"] = fetch_pypi_artifact(name, version, selected)
            except (OSError, ValueError, KeyError) as error:
                failures.append(f"{name} remote artifact metadata verification failed: {error}")
        packages.append(package)
    remaining = environment.get("oi06_remaining", [])
    if any("Gymnasium checker" in str(item) for item in remaining):
        warnings.append("environment.json oi06_remaining is stale: checker and bounded PPO smoke are recorded in docs/evidence/ppo-pilot-20261201.md")
    artifacts_root = source / "tools/learning_pilot/artifacts"
    model_specs = [
        ("bc", artifacts_root / "actor.json", artifacts_root / "model_card.json", artifacts_root / "summary.json"),
        ("ppo", artifacts_root / "ppo/actor.json", artifacts_root / "ppo/model_card.json", artifacts_root / "ppo/summary.json"),
        ("surge", artifacts_root / "styles/surge/actor.json", artifacts_root / "styles/surge/model_card.json", artifacts_root / "styles/surge/summary.json"),
        ("switch", artifacts_root / "styles/switch/actor.json", artifacts_root / "styles/switch/model_card.json", artifacts_root / "styles/switch/summary.json"),
    ]
    models = []
    for label, actor_path, card_path, summary_path in model_specs:
        model = audit_model_artifact(actor_path, card_path, summary_path)
        model["label"] = label
        if not model["checksum_matches"] or not model.get("card_model_matches", False):
            failures.append(f"{label} actor tensor checksum or model-card binding failed")
        if model.get("stale_exclusions"):
            warnings.append(f"{label} model card has stale exclusions: {model['stale_exclusions']}")
        if not model.get("has_lock_hash") or not model.get("has_environment_hash"):
            warnings.append(f"{label} model card does not bind both lock and environment hashes")
        if model.get("absolute_source_paths"):
            warnings.append(f"{label} model card contains absolute source paths")
        models.append(model)
    report = {
        "schema": SCHEMA,
        "status": "fail" if failures else "pass_with_limitations",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "source": str(source),
        "inputs_sha256": inputs,
        "interpreter": interpreter,
        "package_count": len(packages),
        "packages": packages,
        "models": models,
        "failures": failures,
        "warnings": warnings,
        "limitations": [
            "No package was installed, downloaded, imported for training, or optimized.",
            "PyPI metadata verification authenticates registry records, not publisher signatures or downloaded wheel bytes.",
            "The exact uv-managed interpreter archive URL, digest and signature status are not recorded by the existing evidence.",
            "The interpreter reconciliation and OI-06 closure remain open.",
            "Model artifacts are historical development evidence, not release-accepted checkpoints.",
            "Production contact, backend, handling-freeze, measurement-derived preregistration and the existing plan's technical review prerequisites remain open; user authorization already covers training within the plan.",
        ],
    }
    (args.output / "audit.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    write_notices_index(args.output, interpreter, packages)
    print(f"{report['status']}: {len(packages)} packages, {len(models)} model artifacts, {len(failures)} failures, {len(warnings)} warnings")
    for failure in failures:
        print(f"FAIL: {failure}")
    for warning in warnings:
        print(f"WARN: {warning}")
    print(f"evidence: {args.output}")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
