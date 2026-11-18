// N/A - compare semantic body and all arena writes against retained DOS outputs.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { sub_000484D8 } from '../web/reference/layers.mjs';
const fixture = JSON.parse(readFileSync(new URL('./fixtures/dos-layers.json', import.meta.url)));
for (const [i, c] of fixture.cases.entries()) {
  const state = new Uint8Array(0x400000);
  for (const span of c.input.stateSpans) state.set(Buffer.from(span.hex, 'hex'), span.offset);
  const expected = state.slice();
  expected.set(Buffer.from(c.output.scratchHex, 'hex'), 0xcb88);
  const result = sub_000484D8(state, c.input.eax, c.input.edx, c.input.ebx);
  assert.deepEqual(result, { eax:c.output.eax, edx:c.output.edx, ebx:c.output.ebx }, `registers case ${i}`);
  assert.deepEqual(state, expected, `memory case ${i}`);
}
console.log(`PASS ${fixture.cases.length} DOS direct-layer cases, full EAX/EDX/EBX and all arena writes`);
