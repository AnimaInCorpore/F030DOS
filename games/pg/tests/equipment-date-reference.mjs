import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00038EC6} from '../web/reference/equipment-date.mjs';
const fixture=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-equipment-date.json',import.meta.url)));
for(const [i,c] of fixture.cases.entries()) {
  const state=new Uint8Array(0x33240);
  state.set(Buffer.from(c.dateHex,'hex'),0x2b82);
  state.set(Buffer.from(c.rowBefore,'hex'),0x179b0+50);
  const before=state.slice();
  const out=sub_00038EC6(state,c.registersBefore.EAX);
  before.set(Buffer.from(c.rowAfter,'hex'),0x179b0+50);
  assert.deepEqual(state,before,`case ${i} arena`);
  assert.equal(out.eax>>>0,c.registersAfter.EAX>>>0,`case ${i} EAX`);
}
console.log(`PASS ${fixture.cases.length} DOS availability/date cases`);
