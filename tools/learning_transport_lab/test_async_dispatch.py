#!/usr/bin/env python3
"""Test ordering across a deliberately asynchronous test-only bridge handler."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

PIN = '4.7.2.stable.official.ed1daf0bf'


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--project', required=True, type=Path)
    parser.add_argument('--scratch-parent', required=True, type=Path)
    parser.add_argument('--godot', required=True, type=Path)
    args = parser.parse_args()
    project = args.project.resolve(strict=True)
    parent = args.scratch_parent.resolve(strict=True)
    godot = args.godot.resolve(strict=True)
    check((project/'project.godot').is_file() and not (project/'.git').exists(), 'expected disposable project')
    check(parent.is_dir() and parent != project and project not in parent.parents, 'scratch must be outside project')
    version = subprocess.run([str(godot),'--version'], text=True, capture_output=True, timeout=15, check=True)
    check(version.stdout.strip() == PIN, 'unexpected engine version')
    lab = project/'tools/learning_transport_lab/test_polling.py'
    spec = importlib.util.spec_from_file_location('polling_lab', lab)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    source = project/'tools/learning_pilot/bridge_transport.gd'
    original = source.read_bytes()
    digest = hashlib.sha256(original).hexdigest()
    text = original.decode()
    handler = 'func _handle(request: Variant) -> Dictionary:\n'
    guard = 'if _shutdown or _request_pending:'
    call = 'var response: Dictionary = await _handle(request)'
    check(text.count(handler)==1 and text.count(guard)==1 and text.count(call)==1, 'expected dispatch seams are missing')
    branch = '''\tif request is Dictionary and request.get("type", "") == "delayed_probe":
\t\tfor _i in range(8):
\t\t\tawait process_frame
\t\tawait physics_frame
\t\treturn {"id": int(request.get("id", 0)), "ok": true, "delayed": true}
'''
    text = text.replace(handler, handler+branch)
    with tempfile.TemporaryDirectory(prefix='async-dispatch-', dir=parent) as directory:
        task = Path(directory)
        for mode in ('guarded','unguarded','unawaited'):
            variant = text
            if mode == 'unguarded':
                variant = variant.replace(guard, 'if _shutdown:')
            if mode == 'unawaited':
                variant = variant.replace(call, 'var response: Dictionary = _handle(request)')
            fd, name = tempfile.mkstemp(prefix='async_dispatch_', suffix='.gd', dir=source.parent)
            script = Path(name)
            try:
                with os.fdopen(fd, 'w') as stream:
                    stream.write(variant)
                e = module.Engine(project, godot, script, task/(mode+'.jsonl'))
                try:
                    messages = [{'id':1,'type':'delayed_probe'}, {'id':2,'type':'hello'}]
                    e.append((''.join(json.dumps(row)+'\n' for row in messages)).encode())
                    if mode == 'unawaited':
                        deadline = time.monotonic()+15
                        while time.monotonic()<deadline and not any('SCRIPT ERROR' in line for line in e.lines):
                            time.sleep(.02)
                        output = ''.join(e.lines)
                        check('SCRIPT ERROR' in output and 'await' in output.lower(),
                              'unawaited control did not trigger its expected script error: '+output)
                    else:
                        rows = [e.response() for _ in range(2)]
                        expected = [1,2] if mode == 'guarded' else [2,1]
                        check([row['id'] for row in rows] == expected, mode+' order mismatch: '+repr(rows))
                        check(e.request({'id':3,'type':'shutdown'})['ok'], 'shutdown failed')
                        check(e.process.wait(timeout=5) == 0, 'engine did not exit cleanly')
                        e.no_engine_errors()
                finally:
                    e.close()
            finally:
                script.unlink(missing_ok=True)
    check(hashlib.sha256(source.read_bytes()).hexdigest() == digest, 'source changed during test')
    print('ASYNC_DISPATCH_PASS guarded_order unguarded_overtakes unawaited_error source_sha256='+digest)


if __name__ == '__main__':
    main()
