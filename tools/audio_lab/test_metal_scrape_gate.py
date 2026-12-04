#!/usr/bin/env python3
"""Portable regression suite for tools/audio_lab/run_metal_scrape_validation.py.

Safety/portability contract:
- No hardcoded workspace paths.
- Never deletes caller-provided paths. Creates one atomic fresh child directory
  under an explicit --work-parent and writes only inside that child.
- --work-parent must be an existing non-symlink directory; --work-dir is not
  supported (would invite deletion). For unattended use pass a task-private
  parent (e.g. inherited TMPDIR that points at a task-private dir).
- --old-gate is optional. When omitted, validates current gate only (fresh
  checkout friendly). When provided, also records old-gate before behavior.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile


def fail(msg: str) -> int:
    print(f'FAIL: {msg}', file=sys.stderr)
    return 2


def write_fake(path: pathlib.Path, content: str) -> pathlib.Path:
    path.write_text(content)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


def run_gate(gate: pathlib.Path, fake: pathlib.Path, project: pathlib.Path, out_dir: pathlib.Path, timeout: int = 30, case: str = 'all') -> tuple[int, str, dict | None]:
    # out_dir must not pre-exist; gate enforces this too. Never rmtree.
    cmd = [sys.executable, str(gate), '--godot', str(fake), '--project', str(project), '--out-dir', str(out_dir), '--case', case, '--timeout', str(timeout)]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    summary = None
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith('{') and '"gate_pass"' in line:
            try:
                summary = json.loads(line)
            except Exception:
                summary = None
    return p.returncode, p.stdout, summary


def case_result(name: str, expect_pass: bool, old_rc: int | None, old_summary: dict | None, new_rc: int, new_summary: dict | None) -> dict:
    old_pass = None if old_summary is None and old_rc is None else bool(old_summary and old_summary.get('gate_pass') is True and old_rc == 0)
    new_pass = bool(new_summary and new_summary.get('gate_pass') is True and new_rc == 0)
    ok = (new_pass == expect_pass)
    # Cases that must show failing-before/fixed-after when an old gate is provided.
    # malformed_json was accepted by the 961ea gate; schema-consistency cases were
    # accepted by the final3 gate. If old gate already rejects, don't fail the run.
    must_show_old_accept = {
        'malformed_json',
        'empty_case_results_with_positive_total',
        'case_pass_false_without_failures',
        'inconsistent_totals',
    }
    if name in must_show_old_accept and old_rc is not None and old_pass is True:
        # good: demonstrates before/after
        pass
    elif name in must_show_old_accept and old_rc is not None and old_pass is False:
        # old gate already rejects this case (different baseline); record only.
        pass
    entry = {
        'case': name,
        'expect_gate_pass': expect_pass,
        'new_rc': new_rc,
        'new_gate_pass': (new_summary.get('gate_pass') if new_summary else None),
        'new_gate_failures': (new_summary.get('gate_failures') if new_summary else None),
        'ok': ok,
    }
    if old_rc is not None:
        entry['old_rc'] = old_rc
        entry['old_gate_pass'] = (old_summary.get('gate_pass') if old_summary else None)
        entry['old_checks_total'] = (old_summary.get('checks_total') if old_summary else None)
        if name in must_show_old_accept:
            entry['old_accepted_before_fix'] = old_pass is True
    return entry


def ensure_safe_parent(parent: pathlib.Path) -> str | None:
    if not parent.exists():
        return f'work-parent does not exist: {parent}'
    if parent.is_symlink():
        return f'work-parent must not be symlink: {parent}'
    if not parent.is_dir():
        return f'work-parent must be directory: {parent}'
    # Probe writability without deleting existing content.
    probe = parent / f'.gate-probe-{os.getpid()}'
    try:
        fd = os.open(str(probe), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        os.close(fd)
        probe.unlink()
    except Exception as ex:
        return f'work-parent not writable safely: {parent} ({ex})'
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--gate', required=True, help='Gate under test.')
    ap.add_argument('--old-gate', default='', help='Optional old gate for before/after demonstration.')
    ap.add_argument('--work-parent', required=True, help='Existing non-symlink directory where a fresh child run dir will be atomically created. No existing paths are deleted.')
    args = ap.parse_args()

    gate = pathlib.Path(args.gate).resolve()
    if not gate.is_file():
        return fail(f'missing gate: {gate}')
    old_gate = pathlib.Path(args.old_gate).resolve() if args.old_gate else None
    if old_gate is not None and not old_gate.is_file():
        return fail(f'missing old-gate: {old_gate}')

    raw_parent = pathlib.Path(args.work_parent)
    if raw_parent.is_symlink():
        return fail(f'work-parent must not be symlink: {raw_parent}')
    parent = raw_parent.resolve()
    err = ensure_safe_parent(parent)
    if err:
        return fail(err)

    # Atomic fresh child; never reuse or delete existing paths.
    root = pathlib.Path(tempfile.mkdtemp(prefix='gate-regressions-', dir=str(parent)))

    fakebin = root / 'fakebin'
    fakebin.mkdir(parents=False, exist_ok=False)
    project = root / 'project'
    project.mkdir(parents=False, exist_ok=False)
    (project / 'project.godot').write_text('[application]\nconfig/name="gate-test"\n')

    required_cases = [
        'deterministic_replay', 'invalid_input', 'duration_bounds',
        'speed_intensity_response', 'silence_when_disabled_or_stopped',
        'peak_dc_endpoint_limits', 'seed_independence', 'extreme_finite_tuning',
        'output_gain_behavior', 'zero_fade_endpoints',
    ]
    ok_suite = json.dumps({'case_results': [{'id': cid, 'checks': 1, 'pass': True, 'failures': []} for cid in required_cases], 'checks_total': len(required_cases), 'checks_failed': 0, 'failed_cases': 0})
    short_suite = json.dumps({'case_results': [{'id': required_cases[0], 'checks': 1, 'pass': True, 'failures': []}], 'checks_total': 1, 'checks_failed': 0, 'failed_cases': 0})
    cases = [
        ('malformed_json', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {not-json}'\nexit 0\n", False),
        ('missing_result', "#!/bin/sh\necho 'hello'\nexit 0\n", False),
        ('missing_pass_case_mode', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"all\",\"checks_total\":105,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('missing_counters', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case_results\":[],\"pass\":true}'\nexit 0\n", False),
        ('wrong_types', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case_results\":[],\"checks_total\":\"105\",\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('zero_checks', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case_results\":[],\"checks_total\":0,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('false_pass_case_mode', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"all\",\"pass\":false,\"checks_total\":105,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('false_pass_zero_counters', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"all\",\"pass\":false,\"checks_total\":105,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('duplicate_result', f"#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {ok_suite}'\necho 'METAL_SCRAPE_LAB_RESULT {ok_suite}'\nexit 0\n", False),
        ('exit_zero_script_error', "#!/bin/sh\necho 'SCRIPT ERROR: boom'\necho 'METAL_SCRAPE_LAB_RESULT {\"case_results\":[],\"checks_total\":105,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('empty_case_results_with_positive_total', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"schema\":\"s\",\"cases\":0,\"checks_total\":105,\"checks_failed\":0,\"failed_cases\":0,\"case_results\":[],\"measured\":{},\"limitations\":[]}'\nexit 0\n", False),
        ('case_pass_false_without_failures', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"schema\":\"s\",\"cases\":1,\"checks_total\":10,\"checks_failed\":0,\"failed_cases\":0,\"case_results\":[{\"id\":\"deterministic_replay\",\"checks\":10,\"pass\":false,\"failures\":[]}]}'\nexit 0\n", False),
        ('inconsistent_totals', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"schema\":\"s\",\"cases\":1,\"checks_total\":99,\"checks_failed\":0,\"failed_cases\":0,\"case_results\":[{\"id\":\"deterministic_replay\",\"checks\":10,\"pass\":true,\"failures\":[]}]}'\nexit 0\n", False),
        ('valid_full_suite', f"#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {ok_suite}'\nexit 0\n", True),
        ('incomplete_full_suite', f"#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {short_suite}'\nexit 0\n", False),
        ('valid_single_structured_case', f"#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {short_suite}'\nexit 0\n", True),
        ('full_suite_returned_single_case', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"intentional_failure\",\"pass\":true,\"checks_total\":1,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('single_case_wrong_identity', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"other\",\"pass\":true,\"checks_total\":1,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", False),
        ('valid_case_mode', "#!/bin/sh\necho 'METAL_SCRAPE_LAB_RESULT {\"case\":\"intentional_failure\",\"pass\":true,\"checks_total\":1,\"checks_failed\":0,\"failed_cases\":0}'\nexit 0\n", True),
    ]

    results = []
    all_ok = True
    for name, script, expect_pass in cases:
        fake = write_fake(fakebin / f'fake-{name}.sh', script)
        old_rc = old_summary = None
        if old_gate is not None:
            old_rc, _old_out, old_summary = run_gate(old_gate, fake, project, root / f'old-{name}')
        case_arg = 'intentional_failure' if name in ('valid_case_mode', 'single_case_wrong_identity') else ('deterministic_replay' if name == 'valid_single_structured_case' else 'all')
        new_rc, _new_out, new_summary = run_gate(gate, fake, project, root / f'new-{name}', case=case_arg)
        entry = case_result(name, expect_pass, old_rc, old_summary, new_rc, new_summary)
        results.append(entry)
        all_ok = all_ok and entry['ok']
        print(json.dumps(entry, ensure_ascii=False))

    # Symlink out-dir refusal (new gate).
    real = root / 'realsink'
    real.mkdir(parents=False, exist_ok=False)
    link = root / 'symlink-out'
    link.symlink_to(real)
    fake = write_fake(fakebin / 'fake-symlink.sh', '#!/bin/sh\necho hi\nexit 0\n')
    p = subprocess.run([sys.executable, str(gate), '--godot', str(fake), '--project', str(project), '--out-dir', str(link), '--case', 'all', '--timeout', '5'], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    symlink_ok = p.returncode != 0 and 'must not already exist' in p.stdout
    entry = {'case': 'symlink_out_dir_refused', 'ok': symlink_ok, 'rc': p.returncode, 'stdout': p.stdout.strip()}
    results.append(entry)
    all_ok = all_ok and symlink_ok
    print(json.dumps(entry, ensure_ascii=False))

    # Evidence for this run.
    (root / 'summary.json').write_text(json.dumps({'all_ok': all_ok, 'results': results, 'root': str(root), 'old_gate_provided': old_gate is not None}, indent=2, ensure_ascii=False) + '\n')
    print(json.dumps({'run_root': str(root), 'old_gate_provided': old_gate is not None}, ensure_ascii=False))
    print('ALL_OK=' + str(all_ok))
    return 0 if all_ok else 1


if __name__ == '__main__':
    raise SystemExit(main())
