import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00046E7D} from '../web/reference/mouse-poll.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-mouse-poll.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
 const state=new Uint8Array(0x33240);state.set(Buffer.from(c.seedBeforeHex,'hex'),0x74f0);
 const expected=state.slice();expected.set(Buffer.from(c.seedAfterHex,'hex'),0x74f0);
 const dest=Uint8Array.from(Buffer.from(c.destinationBeforeHex,'hex'));
 const words=c.sampleWordsHex.map(x=>Buffer.from(x,'hex').readUInt32LE());let calls=0;
 const result=sub_00046E7D(state,dest,c.destination,{sample(){calls++;return words;}});
 assert.equal(calls,1);assert.equal(result.eax,c.registersAfter.EAX);
 assert.deepEqual(dest,Uint8Array.from(Buffer.from(c.destinationAfterHex,'hex')),`case ${i} output`);
 assert.deepEqual(state,expected,`case ${i} seed`);
}
console.log(`PASS ${f.cases.length} DOS mouse sample/format/RNG calls`);
