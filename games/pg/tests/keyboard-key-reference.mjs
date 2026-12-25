import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00046DD5} from '../web/reference/keyboard-poll.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-keyboard-key.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
 const state=new Uint8Array(0x33240);state.set(Buffer.from(c.seedBeforeHex,'hex'),0x74f0);
 const expected=state.slice();expected.set(Buffer.from(c.seedAfterHex,'hex'),0x74f0);
 let checks=0,reads=0;
 const out=sub_00046DD5(state,{check(){checks++;return c.checkStatus??1;},read(){return c.reads[reads++];}});
 assert.equal(checks,1);assert.equal(reads,c.reads.length);assert.equal(out.eax,c.registersAfter.EAX);
 assert.deepEqual(state,expected,`case ${i} arena`);
}
console.log(`PASS ${f.cases.length} DOS ordinary and extended key polls`);
