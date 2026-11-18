// DOS PANZER.EXE 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
// Successful contracts only; failure/short-read branches remain Unproven.
// io supplies binary streams and zeroed logical allocations, never decoded tables.
import { sub_00060907, sub_00060926 } from './strings.mjs';
// sub_00038817, vaddr 0x38817..0x38C2C; analysis/functions/sub_00038817.md.
export function sub_00038817(state, selectorDefaults, io) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  state.fill(255,0xba94,0xba94+240);
  state.set(selectorDefaults,0x21c0);
  state.set(state.subarray(0x1469,0x1469+16),0xcc28);
  sub_00060907(state,0x1dd72,state,0x1d338);
  sub_00060926(state,0x1dd72,state,0xcc28);
  let end=0x1dd72;
  while(state[end]!==0) end++;
  const stream=io.open(String.fromCharCode(...state.subarray(0x1dd72,end)));
  state[0x21bf]=io.read(stream,1,1)[0];
  state[0xba84+state[0x21b9]]=state[0x21bf];
  state[0xccb4]=io.read(stream,1,1)[0];
  const countBytes=io.read(stream,2,1);
  const count=countBytes[0]|(countBytes[1]<<8);
  const temporary=io.allocate(count<<3,2);
  state.set(io.read(stream,2,count<<3),temporary-0x1e0000);
  io.free(temporary);
  const flags=io.read(stream,15,1),names=io.read(stream,300,1),widths=io.read(stream,15,1);
  for(let i=0;i<state[0x21bf];i++) {
    const layer=state[0x21be];
    state[0xba94+state[0x21b9]*15+i]=layer;
    state[0xcc92+layer]=flags[i];
    sub_00060907(state,0xca54+layer*20,names,i*20);
    state[0xcca1+layer]=widths[i];
    state[0x21be]=(layer+1)&255;
  }
  for(let i=0;i<state[0x21bf];i++) {
    const layer=state[0xba94+state[0x21b9]*15+i];
    const width=state[0xcca1+layer];
    if(state[0xcc92+layer]!==0 && (width===1 || width===2)) {
      const pointer=io.allocate(count+1,width);
      view.setUint32(width===1?0xcbe4:0xcbe0,pointer,true);
      state.set(io.read(stream,width,count),pointer-0x1e0000);
      if(state[0x21c0+layer]!==0) view.setUint32(0xcbec+layer*4,pointer,true);
      else io.free(pointer);
    }
  }
  return {eax:io.close(stream)>>>0};
}
// sub_00038C91, vaddr 0x38C91..0x38EC6; analysis/functions/sub_00038C91.md.
export function sub_00038C91(state,io) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  state.fill(0,0xcba0,0xcba0+60);
  state.fill(0,0xbe44,0xbe44+64);
  state.fill(0,0xbe04,0xbe04+64);
  const cells=()=>Math.imul(view.getUint16(0xcc90,true)+1,view.getUint16(0xcc8e,true)+1)>>>0;
  for(let i=0;i<state[0x21be];i=(i+1)&255) {
    const layer=state[0xba94+state[0x21b9]*15+i],width=state[0xcca1+layer];
    if(state[0x21c0+layer]===0 && (width===1 || width===2))
      view.setUint32(0xcba0+layer*4,io.allocate(cells(),width),true);
  }
  const map=io.allocate(cells(),2);
  view.setUint32(0x17934,map,true);
  view.setUint32(0xbe44+state[0x21b9]*4,map,true);
  const stm=io.allocate(cells(),2);
  view.setUint32(0xcb84,stm,true);
  view.setUint32(0xbe04+state[0x21b9]*4,stm,true);
  return {eax:(state[0x21b9]*4)>>>0};
}
