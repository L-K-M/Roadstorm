#!/usr/bin/env python3
"""Safety regression for test_metal_scrape_gate.py work-dir handling.

Proves: running the portable gate regression suite under an explicit work-parent
leaves pre-existing sentinel files and symlink targets untouched, and two runs
create distinct fresh child directories (no reuse/deletion of caller data).
No hardcoded paths; no deletion of caller-provided paths.
"""
from __future__ import annotations

import argparse, json, os, pathlib, subprocess, sys


def fail(msg: str) -> int:
    print(f'FAIL: {msg}', file=sys.stderr)
    return 2


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--suite', required=True, help='Path to test_metal_scrape_gate.py')
    ap.add_argument('--gate', required=True, help='Path to gate under test')
    ap.add_argument('--work-parent', required=True, help='Existing non-symlink dir; must contain no pre-existing gate-regressions-* children for this test.')
    ap.add_argument('--old-gate', default='', help='Optional old gate')
    args = ap.parse_args()

    suite = pathlib.Path(args.suite).resolve()
    gate = pathlib.Path(args.gate).resolve()
    raw_parent = pathlib.Path(args.work_parent)
    old_gate = pathlib.Path(args.old_gate).resolve() if args.old_gate else None
    for p, name in ((suite, 'suite'), (gate, 'gate')):
        if not p.exists():
            return fail(f'missing {name}: {p}')
    if raw_parent.is_symlink():
        return fail(f'work-parent must not be symlink: {raw_parent}')
    if not raw_parent.exists():
        return fail(f'missing work-parent: {raw_parent}')
    if not raw_parent.is_dir():
        return fail('work-parent must be non-symlink directory')
    parent = raw_parent.resolve()
    if old_gate is not None and not old_gate.is_file():
        return fail(f'missing old-gate: {old_gate}')
    if not parent.is_dir() or parent.is_symlink():
        return fail('work-parent must be non-symlink directory')

    sentinel = parent / 'SENTINEL_KEEP.txt'
    target = parent / 'SYMLINK_TARGET_KEEP.txt'
    link = parent / 'SYMLINK_KEEP'
    # Do not overwrite existing sentinel/link names.
    for p in (sentinel, target, link):
        if p.exists() or p.is_symlink():
            return fail(f'refusing to overwrite existing path: {p}')
    sentinel.write_text('sentinel')
    target.write_text('target')
    link.symlink_to(target)

    def run_once() -> tuple[int, str, pathlib.Path | None]:
        cmd = [sys.executable, str(suite), '--gate', str(gate), '--work-parent', str(parent)]
        if old_gate is not None:
            cmd += ['--old-gate', str(old_gate)]
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        run_root = None
        for line in p.stdout.splitlines():
            if line.startswith('{"run_root":'):
                try:
                    run_root = pathlib.Path(json.loads(line)['run_root'])
                except Exception:
                    pass
        return p.returncode, p.stdout, run_root

    rc1, out1, root1 = run_once()
    rc2, out2, root2 = run_once()

    checks = []
    def ok(name: str, cond: bool, detail: str = ''):
        checks.append({'name': name, 'ok': cond, 'detail': detail})
        return cond

    ok('first_run_exit_zero', rc1 == 0, f'rc={rc1}')
    ok('second_run_exit_zero', rc2 == 0, f'rc={rc2}')
    ok('first_run_root_reported', root1 is not None)
    ok('second_run_root_reported', root2 is not None)
    ok('distinct_run_roots', root1 != root2, f'{root1} vs {root2}')
    ok('run_root_1_under_parent', bool(root1 and root1.parent == parent), str(root1))
    ok('run_root_2_under_parent', bool(root2 and root2.parent == parent), str(root2))
    ok('run_root_1_exists', bool(root1 and root1.exists()), str(root1))
    ok('run_root_2_exists', bool(root2 and root2.exists()), str(root2))
    ok('sentinel_untouched', sentinel.exists() and sentinel.read_text() == 'sentinel')
    ok('symlink_target_untouched', target.exists() and target.read_text() == 'target')
    ok('symlink_untouched', link.is_symlink() and os.readlink(link) == str(target))
    ok('no_unexpected_deletions', parent.exists() and parent.is_dir())

    # Symlink work-parent leaf must be refused and must not create children at target.
    symlink_parent = parent / 'SYMLINK_PARENT'
    symlink_target_parent = parent / 'SYMLINK_PARENT_TARGET'
    if symlink_target_parent.exists() or symlink_parent.exists() or symlink_parent.is_symlink():
        return fail('unexpected preexisting symlink-parent test paths')
    symlink_target_parent.mkdir(parents=False, exist_ok=False)
    symlink_parent.symlink_to(symlink_target_parent)
    cmd = [sys.executable, str(suite), '--gate', str(gate), '--work-parent', str(symlink_parent)]
    if old_gate is not None:
        cmd += ['--old-gate', str(old_gate)]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    ok('symlink_parent_refused_rc', p.returncode != 0, f'rc={p.returncode}')
    ok('symlink_parent_refused_msg', 'must not be symlink' in p.stdout, p.stdout.strip()[-200:])
    ok('symlink_parent_target_unchanged', list(symlink_target_parent.iterdir()) == [], str(list(symlink_target_parent.iterdir())))

    all_ok = all(c['ok'] for c in checks)
    print(json.dumps({'all_ok': all_ok, 'checks': checks}, ensure_ascii=False))
    return 0 if all_ok else 1


if __name__ == '__main__':
    raise SystemExit(main())
