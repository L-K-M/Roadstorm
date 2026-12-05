#!/usr/bin/env python3
"""Exercise the opt-in Jolt JSONL laboratory; never starts policy training."""
import argparse
import json
import os
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import time


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--godot', required=True, help='verified pinned Godot executable')
    args = parser.parse_args()
    project = args.project.resolve(strict=True)
    require((project / 'project.godot').is_file(), 'project.godot is missing')
    script = 'res://tools/learning_jolt_transport_lab/jolt_transport.gd'
    with tempfile.TemporaryDirectory(prefix='roadstorm-jolt-protocol-') as temporary:
        spool = Path(temporary) / 'requests.jsonl'
        spool.touch(mode=0o600)
        process = subprocess.Popen([args.godot, '--headless', '--fixed-fps', '60', '--path',
            str(project), '--script', script, '--', str(spool)], stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        rows = queue.Queue()
        lines = []
        overall_deadline = time.monotonic() + 180.0

        def read_output():
            for line in process.stdout:
                lines.append(line)
                rows.put(line)

        reader = threading.Thread(target=read_output, daemon=True)
        reader.start()

        def send(*requests):
            with spool.open('a', encoding='utf-8') as stream:
                for item in requests:
                    stream.write(json.dumps(item, allow_nan=False) + '\n')
                stream.flush()
                os.fsync(stream.fileno())

        def receive(expected_id):
            deadline = min(overall_deadline, time.monotonic() + 90.0)
            while time.monotonic() < deadline:
                try:
                    line = rows.get(timeout=0.1)
                except queue.Empty:
                    if process.poll() is not None:
                        break
                    continue
                try:
                    response = json.loads(line)
                except ValueError:
                    continue
                if isinstance(response, dict) and 'id' in response:
                    require(response['id'] == expected_id, f'out-of-order response {response}')
                    return response
            raise RuntimeError('engine timed out or exited: ' + ''.join(lines[-20:]))

        def recipe(family, difficulty):
            value = {'family': family, 'scenario_seed': 1101, 'difficulty': difficulty,
                     'station_m': 420, 'gap_m': 18, 'lateral_fraction': 0.3, 'personality_id': 1}
            if family == 'off_line_recovery':
                value['off_corridor_edge_m'] = 0.8
            return value

        def reset(ident, family, difficulty):
            return {'id': ident, 'type': 'reset', 'seed': 1101, 'scenario_family': family,
                    'scenario_difficulty': difficulty, 'action_mode': 'intent', 'style': 'surge',
                    'style_inputs': [1.0, 0.0], 'recipe': recipe(family, difficulty)}

        try:
            raw = reset(10, 'slower_lead', 'racer')
            raw.update(action_mode='raw', style='none', style_inputs=None)
            switched = reset(13, 'faster_pursuer', 'rookie')
            switched.update(style='switch', style_inputs=[0.0, 1.0])
            send({'id': 1, 'type': 'hello'}, {'id': 2, 'type': 'query'},
                 reset(3, 'slower_lead', 'rookie'), {'id': 4, 'type': 'step_intent', 'action': [0.0] * 4},
                 {'id': 5, 'type': 'query'}, reset(6, 'faster_pursuer', 'racer'),
                 reset(7, 'off_line_recovery', 'expert'), {'id': 8, 'type': 'step_intent', 'action': [0.0] * 4},
                 {'id': 9, 'type': 'query'}, raw, {'id': 11, 'type': 'step', 'action': [0.0, 1.0, -1.0, -1.0]},
                 {'id': 12, 'type': 'query'}, switched,
                 {'id': 14, 'type': 'step_intent', 'action': [0.0] * 4}, {'id': 15, 'type': 'query'},
                 {'id': 16, 'type': 'reset', 'seed': 1101, 'scenario_family': 'slower_lead',
                  'scenario_difficulty': 'invalid', 'action_mode': 'intent', 'style': 'surge',
                  'style_inputs': [1.0, 0.0]}, {'id': 17, 'type': 'query'})
            replies = [receive(ident) for ident in range(1, 18)]
            require(replies[0].get('backend') == 'jolt_experimental', 'unexpected backend')
            require(replies[1].get('error') == 'not_ready', 'query before reset was accepted')
            require(all(row.get('ok') for i, row in enumerate(replies, 1) if i not in (2, 16)), 'valid request refused')
            require(replies[15].get('error') == 'invalid_scenario', 'invalid difficulty accepted')
            require(replies[16].get('state_digest') == replies[14].get('state_digest'), 'invalid reset changed state')
            require(replies[4].get('body_count') == 8 and replies[4].get('logical_ticks') == 12,
                    'Jolt body count or tick budget differs')
            require(replies[9].get('action_mode') == 'raw' and replies[11].get('logical_ticks') == 12,
                    'raw mode failed')
            require(replies[12].get('action_mode') == 'intent' and replies[14].get('logical_ticks') == 12,
                    'intent mode failed')
            ids = [replies[i].get('episode_id') for i in (2, 9, 12)]
            require(all(isinstance(value, str) and value for value in ids) and len(set(ids)) == 3,
                    'episode ID reused across mode switches')
            for index, family in ((2, 'slower_lead'), (5, 'faster_pursuer'), (6, 'off_line_recovery')):
                require(replies[index].get('realized_recipe', {}).get('family') == family, 'wrong family')
            bad = reset(18, 'slower_lead', 'racer')
            bad['recipe']['station_m'] = 'bad'
            invalid_style = reset(20, 'slower_lead', 'racer')
            invalid_style.update(action_mode='raw', style='none', style_inputs=[0.0, 1.0])
            default = {'id': 22, 'type': 'reset', 'seed': 1101, 'scenario_family': '',
                       'scenario_difficulty': '', 'action_mode': 'raw', 'style': 'none', 'style_inputs': None}
            send(bad, {'id': 19, 'type': 'query'}, invalid_style, {'id': 21, 'type': 'query'}, default,
                 {'id': 23, 'type': 'query', 'include_physics': True},
                 {'id': 24, 'type': 'step', 'action': [0.0, 1.0, -1.0, -1.0]},
                 {'id': 25, 'type': 'query', 'include_physics': True},
                 {'id': 26, 'type': 'query', 'include_physics': 'yes'}, {'id': 27, 'type': 'shutdown'})
            require(receive(18).get('error') == 'invalid_recipe_field', 'invalid station accepted')
            require(receive(19).get('state_digest') == replies[14].get('state_digest'), 'invalid recipe changed state')
            require(receive(20).get('error') == 'invalid_style_inputs', 'invalid raw style accepted')
            require(receive(21).get('state_digest') == replies[14].get('state_digest'), 'invalid style changed state')
            require(receive(22).get('ok'), 'default raw reset refused')
            initial = receive(23).get('physics_snapshot', {})
            require(initial.get('body_count') == 8 and initial.get('logical_ticks') == 0, 'missing initial physical snapshot')
            require(receive(24).get('consumed_ticks') == 12, 'default raw decision failed')
            moved = receive(25).get('physics_snapshot', {})
            require(moved.get('logical_ticks') == 12 and moved.get('bodies') != initial.get('bodies'),
                    'physical snapshot did not track the decision')
            require(receive(26).get('error') == 'invalid_query_option', 'invalid query option accepted')
            require(receive(27).get('ok'), 'shutdown refused')
            require(process.wait(timeout=10) == 0, 'Godot exited unsuccessfully')
            reader.join(timeout=2)
            require(not any(marker in ''.join(lines) for marker in ('SCRIPT ERROR:', 'Parse Error:', 'ERROR:')),
                    'Godot reported an error: ' + ''.join(lines[-20:]))
            print('JOLT_PROTOCOL_SUMMARY pass=true requests=27 families=3 training=false')
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)
            reader.join(timeout=2)
            process.stdout.close()


if __name__ == '__main__':
    main()
