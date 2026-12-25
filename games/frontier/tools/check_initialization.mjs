import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { inflateSync } from 'node:zlib';
import {
  callInitializer, sub_0041934C, sub_004193F0, sub_004193F0_setup, UnimplementedFunction,
} from '../jsFrontier/initialization.mjs';

function firstDifference(actual, expected) {
  return actual.findIndex((value, offset) => value !== expected[offset]);
}

function check(path) {
  const directory = dirname(path);
  const fixture = JSON.parse(readFileSync(path, 'utf8'));
  const code = readFileSync(join(directory, 'initial-code.bin'));
  const globals = readFileSync(join(directory, 'initial-state.bin'));
  const memoryFor = (data) => {
    const memory = new Uint8Array(0x700000);
    memory.set(code, fixture.codeOffset);
    let cursor = 0;
    for (const arena of fixture.arenas) {
      memory.set(data.subarray(cursor, cursor + arena.length), arena.offset);
      cursor += arena.length;
    }
    assert.equal(cursor, data.length, 'packed arena length differs');
    return memory;
  };
  let passed = 0;
  const unresolved = [];
  for (const [index, test] of fixture.cases.entries()) {
    const input = inflateSync(readFileSync(join(directory, test.input)));
    const memory = memoryFor(input);
    try {
      callInitializer(memory, test.functionId, [test.argument]);
    } catch (error) {
      if (!(error instanceof UnimplementedFunction)) throw error;
      unresolved.push({ index, callback: test.functionId, argument: test.argument, dependency: error.address });
      continue;
    }
    const expected = memoryFor(inflateSync(readFileSync(join(directory, test.output))));
    const offset = firstDifference(memory, expected);
    assert.equal(offset, -1,
      `case ${index} sub_${test.functionId.toString(16)}(${test.argument.toString(16)}): byte ${offset.toString(16)}`);
    passed += 1;
  }

  for (const dispatch of fixture.dispatches) {
    const memory = memoryFor(globals);
    const data = new DataView(memory.buffer);
    const table = data.getUint32(0x4d28d4 + dispatch.slot * 4, true);
    assert.equal(data.getUint32(table + dispatch.event * 4, true), dispatch.target,
      `slot ${dispatch.slot} dispatch table target`);
    if (dispatch.target === 0) {
      assert.equal(sub_0041934C(memory, dispatch.slot, dispatch.event, dispatch.argument), 0);
    }
  }

  const prefix = memoryFor(globals);
  sub_004193F0_setup(prefix, 1);
  assert.equal(sub_0041934C(prefix, 0, 0, 0x101), 0x4395ac);
  assert.equal(sub_0041934C(prefix, 1, 0, 0x101), 0);
  const expected = memoryFor(readFileSync(join(directory, 'prefix-before-433fbb.bin')));
  assert.equal(firstDifference(prefix, expected), -1, 'initializer prefix state differs from DOS');
  let stopped;
  try {
    sub_004193F0(memoryFor(globals), 1);
  } catch (error) {
    if (!(error instanceof UnimplementedFunction)) throw error;
    stopped = error;
  }
  console.log(JSON.stringify({
    status: 'PASS', scope: 'implemented initializer contracts',
    passed, total: fixture.cases.length, unresolved: unresolved.length,
    dispatches: fixture.dispatches.length,
    initializerStopsAt: stopped ? `sub_${stopped.address.toString(16)}` : null,
    missing: [...new Set(unresolved.map(({ dependency }) => `sub_${dependency.toString(16)}`))],
  }));
}

try {
  assert.equal(process.argv.length, 3, 'Usage: node check_initialization.mjs INITIALIZER_CONTRACTS_JSON');
  check(resolve(process.argv[2]));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
