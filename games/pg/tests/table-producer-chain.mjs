// N/A - capture-to-capture dependency check, not an executable game route.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const load=name=>JSON.parse(readFileSync(new URL(`./fixtures/${name}`,import.meta.url)));
const tables=load('dos-table-init.json'),objectives=load('dos-objectives.json');
assert.equal(tables.authority,objectives.authority);
assert.equal(tables.routeSha256,objectives.routeSha256);
const state=new Uint8Array(0x400000),known=new Uint8Array(state.length);
for(const c of tables.cases)for(const s of c.output.stateSpans) {
  const b=Buffer.from(s.hex,'hex');state.set(b,s.offset);known.fill(1,s.offset,s.offset+b.length);
}
const consumer=new Uint8Array(state.length);
for(const s of objectives.cases[0].input.stateSpans)consumer.set(Buffer.from(s.hex,'hex'),s.offset);
let count=0;
for(const [offset,n] of [[0x21be,1],[0x21c0,15],[0xcca1,15],[0xcba0,60],[0xcbec,60],[0xbe04,64]]) {
  assert.ok(known.subarray(offset,offset+n).every(x=>x===1));
  assert.deepEqual(consumer.subarray(offset,offset+n),state.subarray(offset,offset+n),`table dependency ${offset.toString(16)}`);
  count+=n;
}
console.log(`PASS ${count} boot-produced table bytes retained at connected DOS objective entry`);
