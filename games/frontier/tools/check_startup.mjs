// Independent function-contract checks against private DOS witnesses.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { startupPrefix, sourceMemory } from '../jsFrontier/scenario1.mjs';
import { sub_0044FB78_to_0044FC79, sub_004539F4 } from '../jsFrontier/startup.mjs';

const port = fileURLToPath(new URL('../', import.meta.url));

function check(path) {
  const witnesses = JSON.parse(readFileSync(path, 'utf8'));
  assert.ok(witnesses.keyboard.length >= 6, 'six keyboard boundary witnesses required');
  for (const [index, test] of witnesses.keyboard.entries()) {
    const memory = sourceMemory(test.input);
    const before = memory.slice();
    const result = sub_0044FB78_to_0044FC79(memory, test.scan, test.port61);
    const expected = before.slice();
    for (const span of test.output) {
      expected.set(Buffer.from(span.hex, 'hex'), span.offset);
    }
    assert.deepStrictEqual(memory, expected, `keyboard case ${index}: arena writes differ`);
    assert.equal(result.scan, test.scan);
    assert.equal(result.queued_action, memory[0x655680]);
    assert.deepStrictEqual(result.writes, [[0x61, test.port61 | 0x80], [0x61, test.port61 & 0x7f]]);
  }
  assert.ok(witnesses.random.length > 0, 'random-state witnesses required');
  for (const [index, test] of witnesses.random.entries()) {
    const memory = new Uint8Array(0x700000);
    const view = new DataView(memory.buffer);
    view.setUint32(0x644bc8, test.first, true);
    view.setUint32(0x644bcc, test.second, true);
    const before = memory.slice();
    const result = sub_004539F4(memory);
    assert.equal(result.eax, test.eax, `random case ${index}: EAX differs`);
    assert.equal(result.edx, test.edx, `random case ${index}: EDX differs`);
    const expected = new DataView(before.buffer);
    expected.setUint32(0x644bc8, test.eax, true);
    expected.setUint32(0x644bcc, test.edx, true);
    assert.deepStrictEqual(memory, before, `random case ${index}: arena writes differ`);
  }

  const reference = JSON.parse(readFileSync(resolve(port, 'fixtures/cockpit-v1.json'), 'utf8'));
  assert.deepStrictEqual(witnesses.identity, reference.identity);
  const source = {
    keyboard: witnesses.keyboard[0].input,
    scenario_table: witnesses.initial.scenario_table,
    tick: witnesses.initial.tick,
    port61: witnesses.keyboard[0].port61,
  };
  const checkpoints = startupPrefix(source, [
    { phase: 'intro', key: '1', action: 'press' },
    { phase: 'intro', key: '1', action: 'release' },
  ]);
  assert.deepStrictEqual(checkpoints, reference.checkpoints.slice(0, 4));
  console.log(JSON.stringify({
    status: 'PASS', scope: 'startup function contracts and four-checkpoint prefix',
    keyboard: witnesses.keyboard.length, random: witnesses.random.length, compared: checkpoints.length,
  }));
}

try {
  assert.equal(process.argv.length, 3, 'Usage: node check_startup.mjs PATH_TO_STARTUP_CONTRACTS_JSON');
  check(resolve(process.argv[2]));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
