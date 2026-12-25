import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00049DD7_bounded} from '../web/reference/mouse-callback.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-mouse-callback.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
 const state=new Uint8Array(0x33240);
 for(const [key,hex] of Object.entries(c.input))if(key!=='driverHex')state.set(Buffer.from(hex,'hex'),parseInt(key,16));
 const expected=state.slice();
 for(const [key,hex] of Object.entries(c.output))if(key!=='driverHex')expected.set(Buffer.from(hex,'hex'),parseInt(key,16));
 sub_00049DD7_bounded(state,Uint8Array.from(Buffer.from(c.input.driverHex,'hex')));
 assert.deepEqual(state,expected,`case ${i}`);
}
console.log(`PASS ${f.cases.length} DOS mouse/timer callback cases`);
// The bounded alias must refuse a changed button that would call an unported callback.
const unsupported=new Uint8Array(0x33240);
new DataView(unsupported.buffer).setUint32(0xeff0,1,true);
assert.throws(()=>sub_00049DD7_bounded(unsupported,Uint8Array.from([1,0,0,0,0,0])),/Unproven/);
