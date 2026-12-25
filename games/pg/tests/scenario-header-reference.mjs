import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import {sub_00037216_header} from '../web/reference/scenario-header.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-scenario-header.json',import.meta.url)));
const arena=e=>new Uint8Array(zlib.inflateSync(Buffer.from(e.arenaZlibBase64,'base64')));
const [entry,exit]=f.events;const state=arena(entry),expected=arena(exit);
const frame=Uint8Array.from(Buffer.from(entry.frameHex,'hex'));
const expectedFrame=Uint8Array.from(Buffer.from(exit.frameHex,'hex'));
let index=0;
const io={read(stream,size,count){const c=f.calls[index++];assert.ok(c);assert.equal(stream,c.stream);assert.equal(size,c.itemSize);assert.equal(count,c.itemCount);return Uint8Array.from(Buffer.from(c.hex,'hex'));}};
sub_00037216_header(state,frame,io);assert.equal(index,f.calls.length);
for(const [o,n] of [[0x1dd68,10],[0x179a8,4],[0x1ddbc,8],[0x2ad9,1],[0x2adf,4],[0x2b81,4],[0x28ef3,1],[0x28ef5,2],[0x1d29c,4],[0x1ddca,2],[0x11b3c,80],[0x108bc,4],[0x2b2d,4],[0xf15c,8],[0x178cc,4]])
  assert.deepEqual(state.slice(o,o+n),expected.slice(o,o+n),`state ${o.toString(16)}`);
for(const [off,n] of [[0x14,2],[0x10,2],[0x18,2],[0x24,4]])
  assert.deepEqual(frame.slice(0x6c-off,0x6c-off+n),expectedFrame.slice(0x6c-off,0x6c-off+n),`local -${off.toString(16)}`);
console.log(`PASS DOS scenario header: ${index} raw reads and selected produced state`);
