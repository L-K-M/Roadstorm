#!/usr/bin/env python3
"""Exercise a development-only Jolt spool in a disposable imported project."""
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


def check(condition, message):
    if not condition:
        raise AssertionError(message)


class Client:
    def __init__(self, project, godot, script, spool):
        self.spool = spool
        spool.write_text('')
        self.events = queue.Queue()
        self.lines = []
        self.process = subprocess.Popen(
            [str(godot), '--headless', '--fixed-fps', '60', '--path', str(project),
             '--script', 'res://tools/jolt_spool_lab/' + script.name, '--', str(spool)],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        def read():
            for line in self.process.stdout:
                self.lines.append(line)
                self.events.put(line)
        self.reader = threading.Thread(target=read, daemon=True)
        self.reader.start()

    def send(self, items):
        with self.spool.open('a') as stream:
            stream.write(''.join(json.dumps(item, separators=(',', ':'))+'\n' for item in items))
            stream.flush()
            os.fsync(stream.fileno())

    def receive(self):
        deadline = time.monotonic()+60
        while time.monotonic() < deadline:
            try:
                line = self.events.get(timeout=.1)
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
        raise RuntimeError('engine exited or timed out: '+''.join(self.lines[-25:]))

    def finish(self, expected):
        check(self.process.wait(timeout=10) == expected, 'unexpected engine exit')
        self.reader.join(timeout=2)
        check(not self.reader.is_alive(), 'output reader did not finish')
        check(not any(marker in ''.join(self.lines) for marker in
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


def positive(project, godot, script, task):
    c = Client(project, godot, script, task/'positive.jsonl')
    try:
        c.send([{'id':1,'type':'hello'}])
        check(c.receive()['ok'], 'hello failed')
        c.send([{'id':2,'type':'reset','seed':73}, {'id':3,'type':'query'},
                {'id':4,'type':'step','action':[0.0,1.0,-1.0,-1.0]}, {'id':5,'type':'query'}])
        result = [c.receive() for _ in range(4)]
        check([row['id'] for row in result] == [2,3,4,5], 'pipelined order changed: '+repr(result))
        check(all(row['ok'] for row in result), 'pipelined request refused: '+repr(result))
        check(result[0]['body_count'] == 8 and result[1]['logical_ticks'] == 0, 'setup mismatch')
        check(result[2]['consumed_ticks'] == 12 and result[3]['logical_ticks'] == 12, 'decision mismatch')
        time.sleep(.25)
        c.send([{'id':6,'type':'query'}]); idle=c.receive()
        check(idle['logical_ticks'] == 12 and idle['digest'] == result[3]['digest'], 'idle state changed')
        c.send([{'id':7,'type':'reset','seed':73},{'id':8,'type':'query'},{'id':9,'type':'shutdown'}])
        result = [c.receive() for _ in range(3)]
        check([row['id'] for row in result] == [7,8,9] and all(row['ok'] for row in result),
              'reset/shutdown order changed: '+repr(result))
        check(result[0]['body_count'] == 8 and result[1]['logical_ticks'] == 0, 'reset mismatch')
        c.finish(0)
    finally:
        c.close()


def negative(project, godot, script, task):
    text = script.read_text()
    needle = 'if _busy or _stopping:'
    check(text.count(needle) == 1, 'busy guard control cannot be generated')
    fd, name = tempfile.mkstemp(prefix='jolt_unserialized_', suffix='.gd', dir=script.parent)
    control = Path(name)
    try:
        with os.fdopen(fd, 'w') as stream:
            stream.write(text.replace(needle, 'if _stopping:'))
        c = Client(project, godot, control, task/'negative.jsonl')
        try:
            c.send([{'id':1,'type':'hello'}]); check(c.receive()['ok'], 'control hello failed')
            c.send([{'id':2,'type':'reset','seed':73}, {'id':3,'type':'query'},
                    {'id':4,'type':'step','action':[0.0,1.0,-1.0,-1.0]}, {'id':5,'type':'query'}])
            rows = [c.receive() for _ in range(4)]
            check([row['id'] for row in rows] != [2,3,4,5] and
                  any(row.get('error') == 'not_ready' for row in rows),
                  'unserialized negative control did not expose overtaking: '+repr(rows))
            check(not any(marker in ''.join(c.lines) for marker in
                          ('SCRIPT ERROR:', 'Parse Error:', 'ERROR:')), ''.join(c.lines[-25:]))
        finally:
            c.close()
    finally:
        control.unlink(missing_ok=True)


def configuration_refusal(project, godot, script, task):
    text = script.read_text()
    needle = 'var configured := _configure_bridge(candidate_scene.progress)'
    check(text.count(needle) == 1, 'configuration failure control cannot be generated')
    fd, name = tempfile.mkstemp(prefix='jolt_refused_', suffix='.gd', dir=script.parent)
    control = Path(name)
    try:
        with os.fdopen(fd, 'w') as stream:
            stream.write(text.replace(needle, 'var configured := {"ok": false, "error": "injected"}'))
        c = Client(project, godot, control, task/'refusal.jsonl')
        try:
            c.send([{'id':1,'type':'reset'}, {'id':2,'type':'reset'},
                    {'id':3,'type':'query'}, {'id':4,'type':'shutdown'}])
            rows = [c.receive() for _ in range(4)]
            check([row['id'] for row in rows] == [1,2,3,4], 'refusal responses out of order')
            check([row.get('error') for row in rows[:3]] == ['bridge_failed','bridge_failed','not_ready'],
                  'configuration refusal was not safely retryable: '+repr(rows))
            check(rows[3]['ok'], 'refusal shutdown failed')
            c.finish(0)
        finally:
            c.close()
    finally:
        control.unlink(missing_ok=True)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--project', required=True, type=Path)
    parser.add_argument('--scratch-parent', required=True, type=Path)
    parser.add_argument('--godot', required=True, type=Path)
    args=parser.parse_args()
    project=args.project.resolve(strict=True)
    parent=args.scratch_parent.resolve(strict=True)
    godot=args.godot.resolve(strict=True)
    check((project/'project.godot').is_file() and not (project/'.git').exists(), 'expected disposable source snapshot')
    check(parent.is_dir() and parent != project and project not in parent.parents, 'scratch must be outside source')
    version=subprocess.run([str(godot),'--version'],capture_output=True,text=True,timeout=15,check=True)
    check(version.stdout.strip()==PIN, 'unexpected Godot version')
    script=project/'tools/jolt_spool_lab/jolt_spool_probe.gd'
    digest=hashlib.sha256(script.read_bytes()).hexdigest()
    with tempfile.TemporaryDirectory(prefix='jolt-spool-',dir=parent) as dirname:
        task=Path(dirname)
        positive(project,godot,script,task)
        negative(project,godot,script,task)
        configuration_refusal(project,godot,script,task)
    check(hashlib.sha256(script.read_bytes()).hexdigest()==digest, 'probe source changed')
    print('JOLT_SPOOL_LAB_PASS eight_bodies queued_reset_step_reset idle_freeze overtaking_control retry_refusal sha256='+digest)


if __name__ == '__main__':
    main()
