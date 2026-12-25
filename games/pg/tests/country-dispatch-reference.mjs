import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00038FB1_no_dialog} from '../web/reference/equipment-date.mjs';
const fixture=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-country-dispatch-native.json',import.meta.url)));
for(const [i,c] of fixture.cases.entries()) {
  const state=Uint8Array.from(Buffer.from(c.input.stateSpans[0].hex,'hex'));
  const out=sub_00038FB1_no_dialog(state,c.input.eax);
  assert.deepEqual(state.slice(0,0x32d90),Uint8Array.from(Buffer.from(c.output.stateSpans[0].hex,'hex')),`case ${i} arena`);
  assert.equal(out.eax,c.output.eax); assert.equal(out.edx,c.output.edx);
}
console.log(`PASS ${fixture.cases.length} DOS no-dialog country dispatcher calls`);
