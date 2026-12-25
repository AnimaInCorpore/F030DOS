import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import { sub_000370CE, sub_000382DC } from '../web/reference/startup-producers.mjs';
const fixture=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-startup-producers.json',import.meta.url)));
const state=e=>new Uint8Array(zlib.inflateSync(Buffer.from(e.arenaZlibBase64,'base64')));
const [equipIn,equipOut,countryIn,countryOut]=fixture.events.map(state);
const expectedCalls=fixture.calls;
let call=0;
const io={
  open(path) {
    const e=expectedCalls[++call]; assert.equal(e.kind,'open'); assert.equal(path,e.path);
    return e.registersAfter.EAX;
  },
  read(stream,size,count) {
    const e=expectedCalls[++call]; assert.match(e.kind,/^read-/);
    assert.equal(stream,e.registersBefore.ECX); assert.equal(size,e.registersBefore.EDX);
    assert.equal(count,e.registersBefore.EBX); return Uint8Array.from(Buffer.from(e.dataHex,'hex'));
  },
  close(stream) {
    const e=expectedCalls[++call]; assert.equal(e.kind,'close');
    assert.equal(stream,e.registersBefore.EAX); return e.registersAfter.EAX;
  },
};
const r1=sub_000382DC(equipIn,io);
assert.equal(call,4);
assert.equal(r1.eax,fixture.events[1].registers.EAX);
for(const [start,length] of [[0x179b0,0x57e4],[0xcc28,18],[0x1dd72,40],[0x21a4,4]])
  assert.deepEqual(equipIn.slice(start,start+length),equipOut.slice(start,start+length));
const r2=sub_000370CE(countryIn);
assert.equal(r2.eax,fixture.events[3].registers.EAX);
for(const [start,length] of [[0x1067c,24],[0xf23c,168*4]])
  assert.deepEqual(countryIn.slice(start,start+length),countryOut.slice(start,start+length));
console.log('Two DOS startup producer contracts and successful stream sequence match');
