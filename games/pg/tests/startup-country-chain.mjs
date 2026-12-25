// Direct startup producers -> raw scenario header -> two connected country calls.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import {sub_000382DC,sub_000370CE} from '../web/reference/startup-producers.mjs';
import {sub_00038FB1_no_dialog} from '../web/reference/equipment-date.mjs';
const startup=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-startup-producers.json',import.meta.url)));
const country=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-country-dispatch-native.json',import.meta.url)));
const state=new Uint8Array(zlib.inflateSync(Buffer.from(startup.events[0].arenaZlibBase64,'base64')));
let call=0;
const io={
 open(path){const c=startup.calls[++call];assert.equal(c.kind,'open');assert.equal(path,c.path);return c.registersAfter.EAX;},
 read(stream,size,count){const c=startup.calls[++call];assert.match(c.kind,/^read-/);assert.equal(stream,c.registersBefore.ECX);assert.equal(size,c.registersBefore.EDX);assert.equal(count,c.registersBefore.EBX);return Uint8Array.from(Buffer.from(c.dataHex,'hex'));},
 close(stream){const c=startup.calls[++call];assert.equal(c.kind,'close');assert.equal(stream,c.registersBefore.EAX);return c.registersAfter.EAX;},
};
sub_000382DC(state,io);assert.equal(call,4);sub_000370CE(state);
const first=Uint8Array.from(Buffer.from(country.cases[0].input.stateSpans[0].hex,'hex'));
// Check all existing providers against the later consumer; inject only the
// two captured scenario header fields and existing initial selected pointer.
for(const [o,n] of [[0x179b0,0x57e4],[0x24a4,1240],[0xf23c,672],[0xf22c,8],[0x1067b,25]])
  assert.deepEqual(state.slice(o,o+n),first.slice(o,o+n),`producer continuity at ${o.toString(16)}`);
for(const [o,n] of [[0x1dd68,10],[0x2b82,3],[0x178fc,4]]) state.set(first.subarray(o,o+n),o);
for(const [side,c] of country.cases.entries()) {
  const expectedIn=Uint8Array.from(Buffer.from(c.input.stateSpans[0].hex,'hex'));
  const expectedOut=Uint8Array.from(Buffer.from(c.output.stateSpans[0].hex,'hex'));
  for(const [o,n] of [[0x179b0,0x57e4],[0x178fc,4]])
    assert.deepEqual(state.slice(o,o+n),expectedIn.slice(o,o+n),`side ${side} input ${o.toString(16)}`);
  const result=sub_00038FB1_no_dialog(state,side);
  assert.equal(result.eax,c.output.eax);assert.equal(result.edx,c.output.edx);
  for(const [o,n] of [[0x179b0,0x57e4],[0x178fc,4]])
    assert.deepEqual(state.slice(o,o+n),expectedOut.slice(o,o+n),`side ${side} output ${o.toString(16)}`);
}
console.log('PASS startup -> captured GAME001 fields -> two DOS country-dispatch outputs');
