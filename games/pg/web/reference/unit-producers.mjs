// DOS PANZER.EXE 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
// Records: analysis/functions/sub_0002A980.md and sub_00037216.md.
// Temporary address is the logical DOS stack-buffer identity, not host memory.
export function sub_0002A980(state,eax,edx,ebx,nameTemporary) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  const slot=eax&255,side=edx&255;
  const record=0x11c54+slot*98+side*49;
  const equipment=0x179b0+view.getUint16(record+0x15,true)*50;
  const ordinal=(slot+1)&255;
  const name=new Uint8Array(20);
  const digits=String(ordinal);
  let length=digits.length;
  for(let i=0;i<length;i++)name[i]=digits.charCodeAt(i);
  const last=Math.trunc(ordinal/10)%10===1?0:ordinal%10;
  let source=0xc18+(last>=1 && last<=3?last:0)*4;
  while(state[source]!==0)name[length++]=state[source++];
  let index=0;
  while(length+index<19 && state[equipment+index]!==0) {
    name[length+index]=state[equipment+index];index=(index+1)&255;
  }
  length+=index;
  for(let i=0;i<=length;i++)state[record+i]=name[i];
  return {eax:(0x1e0000+record)>>>0,edx:(nameTemporary+((length+1)&~1))>>>0,ebx:ebx>>>0};
}
// Canonical DOS function sub_00037216; implementation alias for its inline
// 378B3..37A17 active / 37B56..37C46 reserve finalization ranges only.
// This alias is not a new DOS function or a complete scenario loader.
export function sub_00037216_unit_finalize(state,slot,side,reserve,sub_0003AF00) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  slot&=255;side&=255;
  const record=0x11c54+slot*98+side*49;
  if(reserve || side!==0 || state[0x2b3f]===0 || state[0x2a66]!==0) {
    sub_0002A980(state,slot,side,0,0);
    if(!reserve && state[0x2a66]>1 && slot<80 && side===0 && state[record+0x1f]!==0 && state[record+0x28]!==0)
      sub_0003AF00(state,slot);
  }
  const equipment=0x179b0+view.getUint16(record+0x15,true)*50;
  state[record+0x24]=state[equipment+0x26];
  state[record+0x23]=state[equipment+0x25];
  if(state[record+0x23]===0 && view.getUint16(record+0x17,true)!==0)
    state[record+0x23]=state[0x179d5+view.getUint16(record+0x17,true)*50];
  state[record+0x26]=0;state[record+0x20]=state[record+0x26];
  state[record+0x27]=0;state[record+0x2d]=state[record+0x27];
  view.setUint16(record+0x2e,0,true);state[record+0x2b]=0;
  if(view.getUint16(record+0x19,true)!==0) {
    if(reserve || side!==0 || state[0x2b3f]===0) {
      state[record+0x22]=2;
      const counter=state[0x179d2+view.getUint16(record+0x19,true)*50]===1?0x2b31:0x2b33;
      state[counter+side]=(state[counter+side]-1)&255;
    } else {view.setUint16(record+0x19,0,true);state[record+0x22]=0;}
  } else state[record+0x22]=0;
}

// Canonical sub_00037216, inline 37722..37C50 only. Selected normal-scenario
// record destination path; campaign side-0 discard destination remains Unproven.
// Counts and an already-open binary stream come from the preceding DOS header.
export function sub_00037216_units(state,activeCounts,reserveCounts,stream,io) {
  for(let i=0;i<4;i++)state[0x2b31+i]=state[0x2b2d+i];
  const fields=[[0x15,2],[0x17,2],[0x14,1],[0x19,2],[0x1b,2],[0x1d,2],[0x1f,1],[0x25,1],[0x28,1]];
  for(let side=0;side<2;side++) {
    for(let slot=0;slot<activeCounts[side];slot=(slot+1)&255) {
      const record=0x11c54+slot*98+side*49;
      for(const [offset,size] of fields)state.set(io.read(stream,size,1),record+offset);
      sub_00037216_unit_finalize(state,slot,side,false);
    }
    for(let slot=80;slot<80+reserveCounts[side];slot=(slot+1)&255) {
      const record=0x11c54+slot*98+side*49;
      for(const [offset,size] of fields)state.set(io.read(stream,size,1),record+offset);
      sub_00037216_unit_finalize(state,slot,side,true);
    }
  }
}
