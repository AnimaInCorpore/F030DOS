import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { sub_004194B0, sub_00419608 } from '../jsFrontier/update.mjs';

function check(path) {
  const directory = dirname(path);
  const fixture = JSON.parse(readFileSync(path, 'utf8'));
  const clock = fixture.functionId === 'sub_00419608';
  assert.ok(clock || fixture.functionId === 'sub_004194B0', 'unsupported update function');
  assert.equal(fixture.cases.length, clock ? 7 : 5);
  for (const [index, test] of fixture.cases.entries()) {
    const memory = new Uint8Array(0x700000);
    for (const [arenaIndex, arena] of fixture.arenas.entries()) {
      const input = readFileSync(join(directory, test.input[arenaIndex]));
      assert.equal(input.length, arena.length);
      memory.set(input, arena.offset);
    }
    if (clock) {
      for (let slot = 0; slot < 21; slot += 1) {
        assert.equal(memory[0x632172 + slot * 8], 0, 'phase-3 callbacks must be disabled');
        assert.equal(memory[0x632171 + slot * 8] & 1, 0, 'elapsed-time callbacks must be disabled');
      }
      assert.ok(memory.subarray(test.context + 1, test.context + 115).every(value => value === 0),
        'object callbacks must be disabled');
      sub_00419608(memory, test.context, 0x4c000);
    } else {
      sub_004194B0(memory, test.context, test.timeLow, test.timeHigh, 0x4c000);
    }
    for (const [arenaIndex, arena] of fixture.arenas.entries()) {
      const expected = readFileSync(join(directory, test.output[arenaIndex]));
      assert.equal(expected.length, arena.length);
      const observed = memory.subarray(arena.offset, arena.offset + arena.length);
      const offset = observed.findIndex((value, cursor) => value !== expected[cursor]);
      assert.equal(offset, -1,
        `case ${index}: memory differs at ${(arena.offset + offset).toString(16)}`);
    }
  }
  console.log(JSON.stringify({
    status: 'PASS', functionId: fixture.functionId, cases: fixture.cases.length,
    scope: fixture.scope,
  }));
}

try {
  assert.equal(process.argv.length, 3, 'Usage: node check_update.mjs UPDATE_CONTRACTS_JSON');
  check(resolve(process.argv[2]));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
