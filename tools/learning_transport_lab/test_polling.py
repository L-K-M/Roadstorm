#!/usr/bin/env python3
"""Exercise the frame-driven JSONL bridge in a disposable imported project.

Provide an isolated, already-imported project and an existing private scratch
parent outside it. This script adds one uniquely created observer script to that
project and removes it on exit. It does not start training or change HOME.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import time

PIN = '4.7.2.stable.official.ed1daf0bf'
MAX_LINE = 1048576


def check(condition, message):
    if not condition:
        raise AssertionError(message)


class Engine:
    def __init__(self, project, godot, script, spool, *, check_buffer=False):
        self.spool = spool
        self.spool.write_bytes(b'')
        self.events = queue.Queue()
        self.lines = []
        env = os.environ.copy()
        if check_buffer:
            env['ROADSTORM_POLL_BUFFER_CHECK'] = '1'
        self.process = subprocess.Popen(
            [str(godot), '--headless', '--fixed-fps', '60', '--path', str(project),
             '--script', 'res://tools/learning_pilot/' + script.name, '--', str(spool)],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
        def read():
            for line in self.process.stdout:
                self.lines.append(line)
                self.events.put(line)
        self.reader = threading.Thread(target=read, daemon=True)
        self.reader.start()

    def append(self, value):
        with self.spool.open('ab') as stream:
            stream.write(value)
            stream.flush()
            os.fsync(stream.fileno())

    def response(self, seconds=30):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            try:
                line = self.events.get(timeout=min(.1, max(.001, end-time.monotonic())))
            except queue.Empty:
                if self.process.poll() is not None:
                    break
                continue
            try:
                value = json.loads(line)
            except ValueError:
                continue
            if isinstance(value, dict) and 'id' in value:
                return value
        raise RuntimeError('response timeout or process exit: ' + ''.join(self.lines[-25:]))

    def request(self, message):
        self.append((json.dumps(message, separators=(',', ':')) + '\n').encode())
        return self.response()

    def no_engine_errors(self):
        check(self.process.poll() is not None, 'engine still running')
        self.reader.join(timeout=2)
        check(not self.reader.is_alive(), 'engine output reader did not finish')
        check(not any(mark in ''.join(self.lines) for mark in
                      ('SCRIPT ERROR:', 'Parse Error:', 'ERROR:')), ''.join(self.lines[-25:]))

    def close(self):
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)
        self.reader.join(timeout=2)
        self.process.stdout.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--project', required=True, type=Path)
    parser.add_argument('--scratch-parent', required=True, type=Path)
    parser.add_argument('--godot', required=True, type=Path)
    args = parser.parse_args()
    project = args.project.resolve(strict=True)
    parent = args.scratch_parent.resolve(strict=True)
    godot = args.godot.resolve(strict=True)
    check((project/'project.godot').is_file(), 'project.godot missing')
    check(not (project/'.git').exists(), 'project must be a disposable source snapshot')
    check(parent.is_dir() and parent != project and project not in parent.parents,
          'scratch parent must exist outside project')
    version = subprocess.run([str(godot), '--version'], text=True, capture_output=True, timeout=15, check=True)
    check(version.stdout.strip() == PIN, 'unexpected Godot version')
    source = project/'tools/learning_pilot/bridge_transport.gd'
    original = source.read_bytes()
    original_hash = hashlib.sha256(original).hexdigest()
    text = original.decode()
    needle = '\tprocess_frame.connect(_poll_spool)\n'
    check(text.count(needle) == 1, 'frame polling hook missing or ambiguous')
    text = text.replace(needle, '\tprocess_frame.connect(_witness_frame, CONNECT_ONE_SHOT)\n' + needle)
    text = text.replace(needle, '\tif OS.has_environment("ROADSTORM_POLL_BUFFER_CHECK"):\n\t\tprocess_frame.connect(_bound_witness)\n' + needle)
    text += '\n\nfunc _witness_frame() -> void:\n\tprint("FRAME_WITNESS")\n\nfunc _bound_witness() -> void:\n\tif _pending_bytes.size() > READ_BYTES_PER_FRAME * 2:\n\t\tprint("BUFFER_BOUND_FAILURE")\n'
    fd, observer_name = tempfile.mkstemp(prefix='polling_observer_', suffix='.gd', dir=source.parent)
    observer = Path(observer_name)
    try:
        with os.fdopen(fd, 'w') as stream:
            stream.write(text)
        with tempfile.TemporaryDirectory(prefix='bridge-polling-', dir=parent) as task:
            task = Path(task)
            e = Engine(project, godot, observer, task/'requests.jsonl')
            try:
                check(e.request({'id':1, 'type':'hello'})['ok'], 'hello failed')
                end = time.monotonic()+5
                while time.monotonic() < end and not any('FRAME_WITNESS' in line for line in e.lines):
                    time.sleep(.01)
                check(any('FRAME_WITNESS' in line for line in e.lines), 'idle engine frame not observed')
                reset = e.request({'id':2, 'type':'reset', 'seed':1101, 'scenario_difficulty':'rookie'})
                check(reset['ok'], 'reset failed')
                before = e.request({'id':3, 'type':'query'})
                step = e.request({'id':4, 'type':'step', 'action':[0.0,0.5,0.0,0.0]})
                after = e.request({'id':5, 'type':'query'})
                check(step['ok'] and after['logical_ticks']-before['logical_ticks'] == 12,
                      'step did not advance exactly 12 logical ticks')
                time.sleep(.2)
                idle = e.request({'id':6, 'type':'query'})
                check((idle['logical_ticks'], idle['episode_steps'], idle['state_digest']) ==
                      (after['logical_ticks'], after['episode_steps'], after['state_digest']),
                      'idle advanced logical state')
                e.append(b'{"id":7,"type":"hel')
                time.sleep(.2)
                check(not any('"id"' in line for line in list(e.events.queue)), 'partial request produced response')
                e.append(b'lo"}\n')
                check(e.response()['id'] == 7, 'split request not completed')
                batch = ''.join(json.dumps({'id':n, 'type':'hello'})+'\n' for n in range(8,14)).encode()
                e.append(batch)
                for n in range(8,14):
                    check(e.response()['id'] == n, 'batch response order changed')
                line = json.dumps({'id':14,'type':'hello','padding':'🙂'}, ensure_ascii=False).encode()+b'\n'
                split = line.index('🙂'.encode())+2
                e.append(line[:split]); time.sleep(.1)
                check(not any('"id"' in x for x in list(e.events.queue)), 'partial UTF-8 produced response')
                e.append(line[split:])
                check(e.response()['id'] == 14, 'split UTF-8 request failed')
                prefix=b'{"id":15,"type":"hello","padding":"'; suffix=b'"}\n'
                e.append(prefix + b'a'*(MAX_LINE-len(prefix)-len(suffix)) + suffix)
                check(e.response()['id'] == 15, 'maximum allowed message failed')
                prefix=b'{"id":16,"type":"hello","padding":"'
                e.append(prefix + b'a'*(MAX_LINE+1-len(prefix)-len(suffix)) + suffix)
                check(e.response()['error'] == 'message_too_large', 'oversized message not refused')
                check(e.process.wait(timeout=5) == 1, 'oversized message exit was not 1')
                e.no_engine_errors()
            finally:
                e.close()
            e = Engine(project, godot, observer, task/'flood.jsonl', check_buffer=True)
            try:
                check(e.request({'id':1,'type':'hello'})['ok'], 'flood hello failed')
                flood = ''.join(json.dumps({'id':n,'type':'hello','padding':'x'*900})+'\n'
                                for n in range(2,130)).encode()
                e.append(flood)
                for n in range(2,130):
                    check(e.response()['id'] == n, 'flood response order changed')
                check(e.request({'id':130,'type':'shutdown'})['shutdown'], 'flood shutdown failed')
                check(e.process.wait(timeout=5) == 0, 'flood process failed')
                e.no_engine_errors()
                check(not any('BUFFER_BOUND_FAILURE' in line for line in e.lines),
                      'buffer grew while complete requests were queued')
            finally:
                e.close()
            e = Engine(project, godot, observer, task/'shutdown.jsonl')
            try:
                check(e.request({'id':1,'type':'shutdown'})['shutdown'], 'shutdown response missing')
                check(e.process.wait(timeout=5) == 0, 'shutdown exit was not 0')
                e.no_engine_errors()
            finally:
                e.close()
        check(hashlib.sha256(source.read_bytes()).hexdigest() == original_hash, 'source changed during test')
        print('BRIDGE_POLLING_PASS frame_idle tick_freeze ordered_partial_utf8 byte_limit flood_bound shutdown source_sha256='+original_hash)
    finally:
        observer.unlink(missing_ok=True)


if __name__ == '__main__':
    main()
