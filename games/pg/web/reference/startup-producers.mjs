// Selected successful DOS startup paths; see analysis/equipment-country-producers.md.
// state is the little-endian DOS object-2 arena; io is an explicit stream adapter.
import { sub_00060907, sub_00060926 } from './strings.mjs';
const base = 0x1e0000;
const mapping = Uint8Array.from([0,5,12,0,0,0,6,4,13,8,11,0,2,5,0,3,0,10,0,7,0,0,1,9]);

export function sub_000382DC(state, io) {
  const view = new DataView(state.buffer,state.byteOffset,state.byteLength);
  state.fill(0,0x179b0,0x179b0+0x57e4);
  state.set(state.subarray(0x13b3,0x13b3+18),0xcc28);
  sub_00060907(state,0x1dd72,state,0x1d34c);
  sub_00060926(state,0x1dd72,state,0xcc28);
  let end=0x1dd72;
  while(state[end]!==0) end++;
  const stream=io.open(String.fromCharCode(...state.subarray(0x1dd72,end)));
  if(!stream) throw new Error('Unproven: equipment open failure');
  view.setUint32(0x21a4,stream,true);
  const countBytes=io.read(stream,2,1);
  if(countBytes.length!==2) throw new Error('Unproven: equipment count read');
  const count=countBytes[0]|(countBytes[1]<<8);
  if(count*50>0x57e4) throw new Error('Unproven: equipment table overflow');
  const bytes=io.read(stream,50,count);
  if(bytes.length!==count*50) throw new Error('Unproven: equipment row read');
  state.set(bytes,0x179b0);
  if(io.close(stream)!==0) throw new Error('Unproven: equipment close');
  view.setUint32(0x21a4,0,true);
  for(let i=0;i<count;i++) {
    const row=0x179b0+i*50, type=state[row+20];
    if(type>10 && type!==15) state[row+40]=1;
  }
  return {eax:count};
}

export function sub_000370CE(state) {
  const view = new DataView(state.buffer,state.byteOffset,state.byteLength);
  state.set(mapping,0x1067c);
  let word=0, lists=0;
  while(true) {
    if(0x24a4+word*2+2>state.length) throw new Error('Unproven: country stream bounds');
    if(view.getUint16(0x24a4+word*2,true)===0xfffe) break;
    if(lists>=168) throw new Error('Unproven: country pointer table bounds');
    view.setUint32(0xf23c+lists*4,base+0x24a4+word*2,true);
    lists++;
    while(true) {
      if(0x24a4+word*2+2>state.length) throw new Error('Unproven: unterminated country list');
      if(view.getUint16(0x24a4+word++*2,true)===0xffff) break;
    }
  }
  return {eax:word*2};
}
