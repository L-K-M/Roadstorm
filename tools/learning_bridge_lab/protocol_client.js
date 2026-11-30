#!/usr/bin/env node
'use strict';
// Python-free protocol client, deterministic replay and bounded throughput run.
// Godot's FileAccess reads regular-file stdin; the complete bounded conversation
// is spooled to a private temporary file. No network or third-party npm package.
const {spawn} = require('node:child_process');
const readline = require('node:readline');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

async function main() {
  const [, , godot, project, stepsArg = '10000'] = process.argv;
  assert(godot && project, 'usage: protocol_client.js GODOT PROJECT [STEPS]');
  const steps = Number(stepsArg);
  assert(Number.isInteger(steps) && steps > 0 && steps <= 100000, 'steps must be in 1..100000');
  const action = [0, 1, -1, -1];
  const requests = [
    {type: 'hello'},
    {type: 'reset', seed: 77},
    {type: 'step', action},
    {type: 'query'},
    {type: 'reset', seed: 77},
    {type: 'step', action},
    {type: 'reset', seed: 77},
  ];
  const firstBenchmarkRequest = requests.length;
  const benchmarkEpisodeSteps = 100;
  let benchmarkResets = 1;
  for (let i = 0; i < steps; i += 1) {
    if (i > 0 && i % benchmarkEpisodeSteps === 0) {
      requests.push({type: 'reset', seed: 77});
      benchmarkResets += 1;
    }
    requests.push({type: 'step', action});
  }
  requests.push({type: 'shutdown'});
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'roadstorm-bridge-client-'));
  const inputPath = path.join(temp, 'requests.jsonl');
  fs.writeFileSync(inputPath, requests.map((request, index) =>
    JSON.stringify({id: index + 1, ...request}) + '\n').join(''), {mode: 0o600});
  const input = fs.openSync(inputPath, 'r');
  const child = spawn(godot, ['--headless', '--path', project, '--script',
    'res://tools/learning_bridge_lab/bridge_server.gd'], {stdio: [input, 'pipe', 'pipe']});
  fs.closeSync(input);
  let stderr = '';
  child.stderr.on('data', chunk => { stderr += chunk.toString(); });
  const responses = [];
  const lines = readline.createInterface({input: child.stdout});
  lines.on('line', line => {
    let value;
    try { value = JSON.parse(line); } catch { return; } // Ignore the engine banner.
    if (value && typeof value === 'object' && 'id' in value) responses.push(value);
  });
  const exited = new Promise(resolve => child.on('exit', (code, signal) => resolve({code, signal})));
  const started = process.hrtime.bigint();
  try {
    const result = await exited;
    const seconds = Number(process.hrtime.bigint() - started) / 1e9;
    assert(result.code === 0, `bridge exit ${JSON.stringify(result)}: ${stderr.slice(-2000)}`);
    assert(responses.length === requests.length, `expected ${requests.length} responses, got ${responses.length}`);
    responses.sort((a, b) => a.id - b.id);
    const hello = responses[0];
    assert(hello.ok && hello.transport === 'stdin_stdout_jsonl' && hello.network_listener === false, 'hello');
    const first = responses[1];
    assert(first.ok && first.elapsed_ticks === 0 && !first.terminated, 'reset');
    observationChecks(first.observation);
    const one = responses[2];
    assert(one.ok && one.consumed_ticks === 12 && one.elapsed_ticks === 12, 'full step');
    observationChecks(one.observation);
    assert(one.reward_revision === hello.reward_revision && Number.isFinite(one.reward), 'reward');
    const frozen = one.state_digest;
    const query = responses[3];
    assert(query.ok && query.state_digest === frozen && query.logical_ticks === 12, 'waiting freeze');
    const repeated = responses[4];
    const replay = responses[5];
    assert(repeated.state_digest === first.state_digest, 'reset digest deterministic');
    assert(replay.state_digest === frozen && replay.observation.observation_id === one.observation.observation_id &&
      replay.reward === one.reward, 'step deterministic');
    const benchmark = responses.slice(firstBenchmarkRequest, -1).filter(r => r.consumed_ticks !== undefined);
    assert(benchmark.length === steps, 'benchmark response count');
    for (let i = 0; i < benchmark.length; i += 1) {
      assert(benchmark[i].ok && benchmark[i].consumed_ticks === 12, `benchmark step ${i}: ${JSON.stringify(benchmark[i])}`);
    }
    const throughput = steps / seconds;
    assert(Number.isFinite(throughput) && throughput > 0, 'throughput is finite');
    assert(responses.at(-1).ok && responses.at(-1).shutdown, 'shutdown');
    console.log('LEARNING_BRIDGE_CLIENT_SUMMARY ' + JSON.stringify({pass: true, checks: 26,
      replay_digest: frozen, benchmark_steps: steps, benchmark_resets: benchmarkResets,
      benchmark_episode_step_cap: benchmarkEpisodeSteps, benchmark_seconds: seconds,
      steps_per_wall_second: throughput, terminal: benchmark.at(-1).terminated}));
  } finally {
    fs.rmSync(temp, {recursive: true, force: true});
    if (child.exitCode === null) child.kill();
  }
}

function observationChecks(obs) {
  assert(obs.schema_version === '1.0.0', 'observation schema');
  assert(obs.observation_layout_revision === 'ai_shared_v1', 'observation layout');
  assert(obs.feature_count === 64 && obs.feature_vector.length === 64, '64 features');
  assert(obs.feature_vector.every(Number.isFinite), 'finite features');
  assert(obs.feature_vector.every(v => v >= -1 && v <= 1), 'clipped features');
  assert(obs.masks.neighbor_slots.length === 4, 'neighbor masks');
  assert(obs.sampled_tick - obs.traffic_snapshot_tick === obs.traffic_age_ticks, 'traffic age');
  assert(obs.normalization.coefficients_revision === 'ai_shared_v1_norm', 'normalization');
}
main().catch(error => { console.error(error.stack || String(error)); process.exitCode = 1; });
