// Compare DOS oracle captures and independently produced checkpoints.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { isDeepStrictEqual, parseArgs } from 'node:util';

const port = fileURLToPath(new URL('../', import.meta.url));
const oracle = join(port, 'work', 'oracle');
const screens = new Set(['first_cockpit', 'after_f2', 'after_f1']);
const checkpointCount = 11;
const inputs = [
  { phase: 'intro', key: '1', action: 'press' },
  { phase: 'intro', key: '1', action: 'release' },
  { phase: 'presentation', update: 2, key: 'F2', action: 'press' },
  { phase: 'presentation', update: 4, key: 'F2', action: 'release' },
  { phase: 'presentation', update: 4, key: 'F1', action: 'press' },
  { phase: 'presentation', update: 6, key: 'F1', action: 'release' },
];

function readJson(path) {
  return JSON.parse(readFileSync(path, 'utf8'));
}

function verifyScreen(directory, key, expected) {
  const indexed = readFileSync(join(directory, `${key}.indexed`));
  const palette = readFileSync(join(directory, `${key}.dac-rgb6`));
  assert.equal(indexed.length, 320 * 200, `${key}: indexed frame length`);
  assert.equal(palette.length, 256 * 3, `${key}: RGB6 palette length`);
  assert.ok(palette.every(component => component <= 63), `${key}: invalid RGB6 palette component`);
  assert.equal(createHash('sha256').update(indexed).digest('hex'), expected.indexed_sha256,
    `${key}: indexed frame hash`);
  assert.equal(createHash('sha256').update(palette).digest('hex'), expected.dac_rgb6_sha256,
    `${key}: RGB6 palette hash`);
}

function verifyCapture(directory, reference) {
  const observed = readJson(join(directory, 'fixture.json'));
  assert.ok(isDeepStrictEqual(observed.identity, reference.identity), 'DOS build, profile, or display identity differs');
  assert.ok(Array.isArray(observed.checkpoints), 'capture has no checkpoint array');

  const expectedKeys = reference.checkpoints.map(({ key }) => key);
  const seen = new Set(expectedKeys);
  assert.ok(seen.size === checkpointCount && [...screens].every(key => seen.has(key)),
    'reference must have 11 distinct checkpoints including the three screens');

  for (let index = 0; index < checkpointCount; index += 1) {
    const expected = reference.checkpoints[index];
    const actual = observed.checkpoints[index];
    const label = `checkpoint ${index + 1} (${expected.key})`;
    assert.equal(actual?.key, expected.key, `${label}: out of order or missing`);
    assert.deepStrictEqual(actual.state, expected.state, `${label}: state differs from DOS`);
    if (screens.has(expected.key)) {
      verifyScreen(directory, expected.key, expected.state.observed);
    }
  }
  assert.equal(observed.checkpoints.length, checkpointCount, 'capture has extra checkpoints');
}

async function runModule(modulePath, directory, identity, sourceInputs) {
  const { replay } = await import(pathToFileURL(resolve(modulePath)).href);
  assert.equal(typeof replay, 'function', 'JavaScript module must export a replay function');
  mkdirSync(oracle, { recursive: true });
  mkdirSync(directory);
  const checkpoints = await replay({
    inputs,
    identity: { ...identity },
    outputDirectory: directory,
    sourceInputs,
  });
  writeFileSync(join(directory, 'fixture.json'),
    JSON.stringify({ identity, checkpoints }, null, 2) + '\n', { flag: 'wx' });
}

async function main() {
  const { values } = parseArgs({
    options: {
      help: { type: 'boolean', short: 'h' },
      capture: { type: 'string' },
      replay: { type: 'string' },
      oracle: { type: 'boolean' },
      'source-inputs': { type: 'string' },
      python: { type: 'string', default: process.platform === 'win32' ? 'python' : 'python3' },
    },
  });
  if (values.help) {
    console.log('Usage: node replay_cockpit.mjs [--source-inputs FILE] [--replay MODULE | --capture DIRECTORY | --oracle]');
    console.log('Run the independent JavaScript reference by default. --oracle explicitly starts the DOS oracle.');
    return;
  }
  assert.ok([values.capture !== undefined, values.replay !== undefined, values.oracle === true]
    .filter(Boolean).length <= 1, '--capture, --replay, and --oracle are mutually exclusive');

  const reference = readJson(join(port, 'fixtures', 'cockpit-v1.json'));
  assert.equal(reference.checkpoints?.length, checkpointCount, 'reference must have 11 checkpoints');
  const mode = values.capture !== undefined ? 'saved-capture'
    : values.oracle ? 'dos-oracle' : 'javascript-module';
  const capture = mode === 'saved-capture' ? resolve(values.capture)
    : join(oracle, `cockpit-${mode === 'javascript-module' ? 'js' : 'node'}-${randomUUID()}`);
  try {
    if (mode === 'javascript-module') {
      await runModule(values.replay ?? join(port, 'jsFrontier/scenario1.mjs'), capture,
        reference.identity, values['source-inputs']
          ? resolve(values['source-inputs']) : join(port, 'fixtures/startup-inputs.json'));
    } else if (mode === 'dos-oracle') {
      const result = spawnSync(values.python, [
        '-B', join(port, 'tools', 'capture_first_cockpit.py'), '--out', capture,
      ], { cwd: port, stdio: 'inherit' });
      if (result.error) throw result.error;
      assert.equal(result.status, 0, `DOS oracle exited with ${result.signal ?? result.status}`);
    }
    verifyCapture(capture, reference);
  } catch (error) {
    console.error(`Capture directory: ${capture}`);
    throw error;
  }
  console.log(JSON.stringify({ status: 'PASS', compared: checkpointCount, frames: screens.size, mode, capture }));
}

try {
  await main();
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
