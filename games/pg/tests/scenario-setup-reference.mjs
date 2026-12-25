import assert from 'node:assert/strict';
import fs from 'node:fs';
import zlib from 'node:zlib';
import {sub_00037216_setup} from '../web/reference/scenario-header.mjs';
const f=JSON.parse(fs.readFileSync(new URL('./fixtures/dos-scenario-setup.json',import.meta.url)));
const decode=e=>new Uint8Array(zlib.inflateSync(Buffer.from(e.arenaZlibBase64,'base64')));
const state=decode(f.entry),expected=decode(f.exit);
const frame=Uint8Array.from(Buffer.from(f.entry.frameHex,'hex')),end=Uint8Array.from(Buffer.from(f.exit.frameHex,'hex'));
let opens=0;
sub_00037216_setup(state,frame,{open(path,mode){opens++;assert.equal(path,f.open.path);assert.equal(mode,f.open.mode);return f.open.registersAfter.EAX;}});
assert.equal(opens,1);
for(const [o,n] of [[0x1ddc4,2],[0xf4dc,0xf0],[0x1058c,0xf0],[0x11c54,0x4c90],[0xcc28,17],[0x1dd72,20],[0x21a4,4]])
 assert.deepEqual(state.slice(o,o+n),expected.slice(o,o+n),`state ${o.toString(16)}`);
for(const [o,n] of [[0x6c-0x34,2],[0x6c-8,1],[0x6c-12,1]])
 assert.deepEqual(frame.slice(o,o+n),end.slice(o,o+n),`frame ${o.toString(16)}`);
console.log('PASS DOS scenario setup, path and successful open');
