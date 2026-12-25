// Connect original header reads -> two country calls -> original unit reads.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import {sub_00037216_header} from '../web/reference/scenario-header.mjs';
import {sub_00038FB1_no_dialog} from '../web/reference/equipment-date.mjs';
import {sub_00037216_units} from '../web/reference/unit-producers.mjs';
const read=name=>JSON.parse(fs.readFileSync(new URL(`./fixtures/${name}`,import.meta.url)));
const header=read('dos-scenario-header.json'), units=read('dos-unit-producer-chain.json');
const e=header.events[0],state=new Uint8Array(zlib.inflateSync(Buffer.from(e.arenaZlibBase64,'base64')));
const frame=Uint8Array.from(Buffer.from(e.frameHex,'hex'));
let h=0;const headerIo={read(stream,size,count){const c=header.calls[h++];assert.equal(stream,c.stream);assert.equal(size,c.itemSize);assert.equal(count,c.itemCount);return Uint8Array.from(Buffer.from(c.hex,'hex'));}};
sub_00037216_header(state,frame,headerIo);assert.equal(h,25);
for(const side of [0,1])sub_00038FB1_no_dialog(state,side);
const fixture=units.cases[0], unitEntry=units.entry;
const active=frame.slice(0x6c-0x14,0x6c-0x12), reserve=frame.slice(0x6c-0x10,0x6c-0x0e);
assert.deepEqual(active,Uint8Array.from(Buffer.from(unitEntry.activeCountsHex,'hex')));
assert.deepEqual(reserve,Uint8Array.from(Buffer.from(unitEntry.reserveCountsHex,'hex')));
assert.deepEqual(state.slice(0x11c54,0x11c54+200*98),Uint8Array.from(Buffer.from(unitEntry.unitsHex,'hex')));
assert.deepEqual(state.slice(0x2b2d,0x2b35),Uint8Array.from(Buffer.from(unitEntry.countersHex,'hex')));
for(const span of fixture.input.stateSpans) {
  if(span.offset===0x21a4)continue; // runtime stream handles can differ across captures
  const expected=Uint8Array.from(Buffer.from(span.hex,'hex'));
  assert.deepEqual(state.slice(span.offset,span.offset+expected.length),expected,`unit input ${span.offset.toString(16)}`);
}
let u=0;const stream=new DataView(state.buffer,state.byteOffset,state.byteLength).getUint32(0x21a4,true);
const unitIo={read(handle,size,count){const c=fixture.calls[u++];assert.equal(handle,stream);assert.equal(size,c.size);assert.equal(count,c.count);return Uint8Array.from(Buffer.from(c.hex,'hex'));}};
sub_00037216_units(state,active,reserve,stream,unitIo);assert.equal(u,198);
for(const span of fixture.output.stateSpans) {
  const expected=Uint8Array.from(Buffer.from(span.hex,'hex'));
  assert.deepEqual(state.slice(span.offset,span.offset+expected.length),expected,`unit output ${span.offset.toString(16)}`);
}
console.log('PASS DOS header -> country dispatch -> 22 unit records, 223 original reads');
