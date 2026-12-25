import assert from 'node:assert/strict';
import fs from 'node:fs';
import {sub_00049DD7_bounded} from '../web/reference/mouse-callback.mjs';
import {sub_00049C59_sample} from '../web/reference/mouse-sampler.mjs';
import {sub_00046E7D} from '../web/reference/mouse-poll.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-mouse-callback-chain.json',import.meta.url)));
for(const [i,c] of f.cases.entries()) {
 const state=new Uint8Array(0x33240), poll=c.poll;
 for(const [k,h] of Object.entries(c.input))if(k!=='driverHex')state.set(Buffer.from(h,'hex'),parseInt(k,16));
 state.set(Buffer.from(poll.seedBeforeHex,'hex'),0x74f0);
 sub_00049DD7_bounded(state,Uint8Array.from(Buffer.from(c.input.driverHex,'hex')));
 for(const [k,h] of Object.entries(c.output))if(k!=='driverHex')assert.deepEqual(state.slice(parseInt(k,16),parseInt(k,16)+4),Uint8Array.from(Buffer.from(h,'hex')),`callback ${i} ${k}`);
 const dest=Uint8Array.from(Buffer.from(poll.destinationBeforeHex,'hex'));let count=0;
 const out=sub_00046E7D(state,dest,poll.destination,{sample(){count++;return sub_00049C59_sample(state);}});
 assert.equal(count,1);assert.equal(out.eax,poll.registersAfter.EAX);
 assert.deepEqual(dest,Uint8Array.from(Buffer.from(poll.destinationAfterHex,'hex')));
 assert.deepEqual(state.slice(0x74f0,0x74f4),Uint8Array.from(Buffer.from(poll.seedAfterHex,'hex')));
 for(const [k,h] of Object.entries(poll.stateAfter))if(k!=='driverHex')assert.deepEqual(state.slice(parseInt(k,16),parseInt(k,16)+4),Uint8Array.from(Buffer.from(h,'hex')),`poll ${i} ${k}`);
}
console.log(`PASS ${f.cases.length} DOS callback-to-mouse-poll chains`);
