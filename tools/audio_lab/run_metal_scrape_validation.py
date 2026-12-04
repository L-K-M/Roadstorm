#!/usr/bin/env python3
"""Bounded gate for metal-scrape numeric validation.

Fails on: nonzero exit, timeout, missing result line, failed checks, or any
engine SCRIPT ERROR/ERROR line in output (even when exit code is zero).
Uses only caller-provided paths; writes logs/results only under --out-dir.
"""
from __future__ import annotations
import argparse, json, os, pathlib, subprocess, sys, time

# Required validation cases; keep in sync with the Godot validator's CASE_IDS.
FULL_SUITE_CASES = (
    'deterministic_replay', 'invalid_input', 'duration_bounds',
    'speed_intensity_response', 'silence_when_disabled_or_stopped',
    'peak_dc_endpoint_limits', 'seed_independence', 'extreme_finite_tuning',
    'output_gain_behavior', 'zero_fade_endpoints',
)

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--godot', required=True)
    ap.add_argument('--project', required=True)
    ap.add_argument('--out-dir', required=True)
    ap.add_argument('--case', default='all')
    ap.add_argument('--timeout', type=int, default=180)
    ap.add_argument('--expect-exit-zero-error-control', action='store_true',
                    help='Control mode: pass only when gate detects SCRIPT ERROR/ERROR with exit 0.')
    args = ap.parse_args()

    godot = pathlib.Path(args.godot)
    project = pathlib.Path(args.project)
    out_dir = pathlib.Path(args.out_dir)
    if not godot.exists():
        print(f'FAIL: godot not found: {godot}', file=sys.stderr)
        return 2
    if not project.is_dir():
        print(f'FAIL: project not found: {project}', file=sys.stderr)
        return 2
    # out_dir must be a fresh/newly-created child path by caller contract.
    # Refuse existing path (including symlink) to avoid clobber/redirection.
    if out_dir.exists() or out_dir.is_symlink():
        print(f'FAIL: out-dir must not already exist: {out_dir}', file=sys.stderr)
        return 2
    parent = out_dir.parent
    if not parent.exists() or not parent.is_dir() or parent.is_symlink():
        print(f'FAIL: out-dir parent must be existing non-symlink dir: {parent}', file=sys.stderr)
        return 2
    out_dir.mkdir(parents=False, exist_ok=False)

    log_path = out_dir / 'metal_scrape_validation.log'
    json_path = out_dir / 'metal_scrape_validation.json'
    cmd = [str(godot), '--headless', '--fixed-fps', '60', '--path', str(project),
           '--script', 'res://tools/audio_lab/validate_metal_scrape.gd', '--', f'--case={args.case}']
    env = os.environ.copy()
    started = time.time()
    timed_out = False
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                           timeout=args.timeout, env=env)
        text = p.stdout
        rc = p.returncode
    except subprocess.TimeoutExpired as e:
        timed_out = True
        text = (e.stdout or '') if isinstance(e.stdout, str) else ((e.stdout or b'').decode(errors='replace'))
        text += '\nTIMEOUT\n'
        rc = 124
    duration = round(time.time() - started, 3)
    log_path.write_text(text)

    script_errors = []
    for line in text.splitlines():
        if 'SCRIPT ERROR:' in line or line.startswith('ERROR:') or 'ERROR:' in line and 'SCRIPT ERROR' not in line:
            # keep engine ERROR/SCRIPT ERROR lines; ignore normal Godot banner noise.
            if line.startswith('ERROR:') or 'SCRIPT ERROR:' in line:
                script_errors.append(line)
    # de-dupe adjacent? keep all for evidence
    result_lines = [line for line in text.splitlines() if line.startswith('METAL_SCRAPE_LAB_RESULT ')]
    result = None
    result_parse_error = None
    if len(result_lines) > 1:
        result_parse_error = f'duplicate_result_lines={len(result_lines)}'
    elif len(result_lines) == 1:
        try:
            parsed = json.loads(result_lines[0][len('METAL_SCRAPE_LAB_RESULT '):])
            if not isinstance(parsed, dict):
                result_parse_error = 'result_not_object'
            else:
                result = parsed
        except Exception as ex:
            result_parse_error = f'json_parse_error:{ex.__class__.__name__}'

    def _as_nonneg_int(obj, key):
        if key not in obj:
            return None, f'missing_{key}'
        v = obj[key]
        if isinstance(v, bool) or not isinstance(v, int):
            return None, f'bad_type_{key}'
        if v < 0:
            return None, f'negative_{key}'
        return v, None

    gate_failures = []
    if timed_out:
        gate_failures.append('timeout')
    if rc != 0:
        gate_failures.append(f'exit_code={rc}')
    if script_errors:
        gate_failures.append(f'script_or_engine_errors={len(script_errors)}')
    if len(result_lines) == 0:
        gate_failures.append('missing_result_line')
    elif result_parse_error is not None:
        gate_failures.append(result_parse_error)
    else:
        checks_total, err = _as_nonneg_int(result, 'checks_total')
        if err: gate_failures.append(err)
        checks_failed, err = _as_nonneg_int(result, 'checks_failed')
        if err: gate_failures.append(err)
        failed_cases, err = _as_nonneg_int(result, 'failed_cases')
        if err: gate_failures.append(err)
        pass_value = result.get('pass', None)
        is_full_suite = isinstance(result.get('case_results'), list)
        if args.case == 'all' and not is_full_suite:
            gate_failures.append('full_suite_case_results_required')
        elif args.case != 'all' and not is_full_suite and result.get('case') != args.case:
            gate_failures.append('case_result_mismatch')
        if is_full_suite:
            case_results = result.get('case_results')
            if not isinstance(case_results, list) or len(case_results) == 0:
                gate_failures.append('empty_case_results')
                case_results = [] if not isinstance(case_results, list) else case_results
            case_ids = [case.get('id') if isinstance(case, dict) else None for case in case_results]
            expected_ids = list(FULL_SUITE_CASES) if args.case == 'all' else [args.case]
            if (len(case_ids) != len(expected_ids)
                    or any(not isinstance(cid, str) for cid in case_ids)
                    or set(case_ids) != set(expected_ids)):
                gate_failures.append('case_result_mismatch')
            if 'cases' in result:
                cases_count, cerr = _as_nonneg_int(result, 'cases')
                if cerr:
                    gate_failures.append(cerr)
                elif cases_count != len(case_results):
                    gate_failures.append('cases_count_mismatch')
            computed_checks = 0
            computed_failed_checks = 0
            computed_failed_cases = 0
            for idx, case in enumerate(case_results):
                if not isinstance(case, dict):
                    gate_failures.append(f'case_not_object:{idx}')
                    continue
                cid = case.get('id')
                if not isinstance(cid, str) or cid == '':
                    gate_failures.append(f'case_bad_id:{idx}')
                c_checks, cerr = _as_nonneg_int(case, 'checks')
                if cerr:
                    gate_failures.append(f'case_{idx}_{cerr}')
                else:
                    computed_checks += c_checks
                c_pass = case.get('pass')
                if not isinstance(c_pass, bool):
                    gate_failures.append(f'case_bad_pass:{idx}')
                failures = case.get('failures')
                if not isinstance(failures, list) or not all(isinstance(x, str) for x in failures):
                    gate_failures.append(f'case_bad_failures:{idx}')
                    failures = [] if not isinstance(failures, list) else [x for x in failures if isinstance(x, str)]
                computed_failed_checks += len(failures)
                if c_pass is True and len(failures) > 0:
                    gate_failures.append(f'case_pass_true_with_failures:{idx}')
                if c_pass is False and len(failures) == 0:
                    gate_failures.append(f'case_pass_false_without_failures:{idx}')
                if c_pass is not True or len(failures) > 0:
                    computed_failed_cases += 1
            if checks_total is not None and computed_checks != checks_total:
                gate_failures.append('checks_total_mismatch')
            if checks_failed is not None and computed_failed_checks != checks_failed:
                gate_failures.append('checks_failed_mismatch')
            if failed_cases is not None and computed_failed_cases != failed_cases:
                gate_failures.append('failed_cases_mismatch')
            if pass_value is not None and pass_value is not True:
                gate_failures.append('pass_not_true')
        else:
            if pass_value is not True:
                gate_failures.append('pass_not_true')
        if checks_total is not None and checks_total == 0:
            gate_failures.append('checks_total_zero')
        if checks_failed is not None and checks_failed != 0:
            gate_failures.append(f'checks_failed={checks_failed}')
        if failed_cases is not None and failed_cases != 0:
            gate_failures.append(f'failed_cases={failed_cases}')

    summary = {
        'case': args.case,
        'exit_code': rc,
        'timed_out': timed_out,
        'duration_s': duration,
        'script_error_count': len(script_errors),
        'script_errors': script_errors[:20],
        'result_line_count': len(result_lines),
        'result_present': result is not None,
        'result_parse_error': result_parse_error,
        'checks_total': (result or {}).get('checks_total') if isinstance(result, dict) else None,
        'checks_failed': (result or {}).get('checks_failed') if isinstance(result, dict) else None,
        'failed_cases': (result or {}).get('failed_cases') if isinstance(result, dict) else None,
        'gate_failures': gate_failures,
        'gate_pass': len(gate_failures) == 0,
        'log': str(log_path),
    }
    if result is not None:
        json_path.write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n')
    (out_dir / 'gate_summary.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False) + '\n')

    if args.expect_exit_zero_error_control:
        # Pass only if the bad condition was detected: exit zero but script errors present.
        detected = (rc == 0 and len(script_errors) > 0)
        print(json.dumps({'control': 'exit_zero_error_detected', 'detected': detected, 'exit_code': rc, 'script_error_count': len(script_errors)}, ensure_ascii=False))
        return 0 if detected else 1

    print(json.dumps({'gate_pass': summary['gate_pass'], 'checks_total': summary['checks_total'], 'checks_failed': summary['checks_failed'], 'script_error_count': len(script_errors), 'exit_code': rc, 'gate_failures': summary['gate_failures']}, ensure_ascii=False))
    return 0 if summary['gate_pass'] else 1

if __name__ == '__main__':
    sys.exit(main())
