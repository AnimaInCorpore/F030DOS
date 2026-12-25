import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00046DD5_no_key} from '../web/reference/keyboard-poll.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-keyboard-poll.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
  const state=new Uint8Array(0x33240);state.set(Buffer.from(c.seedBeforeHex,'hex'),0x74f0);
  const expected=state.slice();expected.set(Buffer.from(c.seedAfterHex,'hex'),0x74f0);
  let checks=0;const result=sub_00046DD5_no_key(state,{check(){checks++;return c.nested[1].registers.EAX;}});
  assert.equal(checks,1);assert.equal(result.eax,c.registersAfter.EAX);
  assert.deepEqual(state,expected,`case ${i} state`);
}
assert.throws(()=>sub_00046DD5_no_key(new Uint8Array(0x33240),{check(){return 1;}}),/Unproven/);
console.log(`PASS ${f.cases.length} DOS no-key polls, input check and RNG transition`);
