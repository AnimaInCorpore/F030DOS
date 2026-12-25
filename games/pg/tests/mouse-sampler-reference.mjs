import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00049C59_sample} from '../web/reference/mouse-sampler.mjs';
import {sub_00046E7D} from '../web/reference/mouse-poll.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-mouse-sampler.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
 const state=new Uint8Array(0x33240);state.set(Buffer.from(c.seedBeforeHex,'hex'),0x74f0);
 state.set(Buffer.from(c.sampleLockBeforeHex,'hex'),0xf04c);
 for(const [j,o] of [0xf05c,0xf060,0xf044,0xf08c,0xf048].entries())state.set(Buffer.from(c.sourceGlobalsHex[j],'hex'),o);
 const expected=state.slice();expected.set(Buffer.from(c.seedAfterHex,'hex'),0x74f0);
 expected.set(Buffer.from(c.sampleLockAfterHex,'hex'),0xf04c);
 const dest=Uint8Array.from(Buffer.from(c.destinationBeforeHex,'hex'));let samples=0;
 const out=sub_00046E7D(state,dest,c.destination,{sample(){
  samples++;const values=sub_00049C59_sample(state);
  assert.deepEqual(values,c.sampleWordsHex.map(x=>Buffer.from(x,'hex').readUInt32LE()));return values;
 }});
 assert.equal(samples,1);assert.equal(out.eax,c.registersAfter.EAX);
 assert.deepEqual(dest,Uint8Array.from(Buffer.from(c.destinationAfterHex,'hex')),`case ${i} output`);
 assert.deepEqual(state,expected,`case ${i} state`);
}
console.log(`PASS ${f.cases.length} DOS sampler-to-mouse poll cases`);
