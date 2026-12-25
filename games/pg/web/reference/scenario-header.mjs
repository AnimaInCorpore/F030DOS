// Selected sub_00037216 inline header range 373B9..37700.
// The original function remains canonical; this alias is not a whole loader.
// Requires a successful already-open binary stream and captured normal mode.
export function sub_00037216_header(state,frame,io) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  const fv=new DataView(frame.buffer,frame.byteOffset,frame.byteLength);
  const stream=view.getUint32(0x21a4,true);
  const get=(size,count=1)=>{
    const bytes=io.read(stream,size,count);
    if(bytes.length!==size*count) throw new Error('Unproven: scenario header short read');
    return bytes;
  };
  const into=(offset,size,count=1)=>state.set(get(size,count),offset);
  const local=(negative,size)=>frame.set(get(size),0x6c-negative);
  into(0x1dd68,10);into(0x179a8,4);
  const negative=view.getInt32(0x179a8,true)<0;
  view.setUint16(0x1ddc0,negative?160:0,true);
  view.setUint16(0x1ddbc,negative?60:0,true);
  view.setUint16(0x1ddbe,negative?11:0,true);
  into(0x1ddc2,2);
  for(const o of [0x2ad9,0x2adf,0x2ae0,0x2ae1,0x2ae2,0x2b81,0x2b82,0x2b83,0x2b84]) into(o,1);
  if(state[0x2b3f]!==0 && state[0x28eed]===5 && state[0x2b7e]===1) {
    state[0x2b82]=5;state[0x2b83]=6;state[0x2b84]=40;
  }
  into(0x28ef3,1);state[0x28ef5]=0;into(0x28ef6,1);
  into(0x1d29c,4);into(0x1ddca,2);
  local(0x14,2);local(0x10,2);into(0x11b3c,80);local(0x18,2);
  const entries=fv.getUint16(0x6c-0x18,true);
  if(0x108bc+entries*4>state.length) throw new Error('Unproven: scenario list bounds');
  into(0x108bc,4,entries);local(0x24,4);
  into(0x2b2d,2);into(0x2b2f,2);into(0xf15c,8);
  view.setUint16(0x178ce,fv.getUint16(0x6c-0x22,true),true);
  const value=fv.getUint16(0x6c-0x24,true);
  if(state[0x2b3f]!==0 && state[0x2a66]===0) {
    view.setUint16(0x178cc,(view.getUint16(0x178cc,true)+value)&65535,true);
    if(state[0x28eed]===0x24) view.setUint16(0x178cc,0x7530,true);
  } else view.setUint16(0x178cc,value,true);
}

// Selected setup range 37224..373B9, including the successful GAME001 open.
// Normal Poland configuration only; campaign branches remain unproved.
export function sub_00037216_setup(state,frame,io) {
  if(state[0x2b3f]!==0 || state[0x28eed]!==1)
    throw new Error('Unproven: non-Poland or campaign setup');
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  state[0x1ddc5]=1;state[0x1ddc4]=1;
  state.fill(0,0xf4dc,0xf4dc+0xf0);
  state.fill(0,0x1058c,0x1058c+0xf0);
  state.fill(0,0x11c54,0x11c54+0x4c90);
  const digits=String(state[0x28eed]);
  for(let i=0;i<digits.length;i++)frame[0x6c-0x34+i]=digits.charCodeAt(i);
  frame[0x6c-0x34+digits.length]=0;
  state.set(state.subarray(0x137c,0x137c+17),0xcc28);
  frame[0x6c-8]=digits.length;
  frame[0x6c-12]=digits.length;
  for(let i=0;i<digits.length;i++) state[0xcc28+11-i]=digits.charCodeAt(digits.length-1-i);
  let i=0;while(state[0x1d34c+i]!==0) {state[0x1dd72+i]=state[0x1d34c+i];i++;}
  let j=0;while(state[0xcc28+j]!==0) state[0x1dd72+i++]=state[0xcc28+j++];
  state[0x1dd72+i]=0;
  const path=String.fromCharCode(...state.subarray(0x1dd72,0x1dd72+i));
  const stream=io.open(path,'rb');
  if(!stream) throw new Error('Unproven: scenario open failure');
  view.setUint32(0x21a4,stream,true);
}

// Selected inline range 37C50..37CB3: close GAME001 and build map name.
export function sub_00037216_map_setup(state,frame,io) {
  const v=new DataView(state.buffer,state.byteOffset,state.byteLength);
  const stream=v.getUint32(0x21a4,true);
  if(io.close(stream)!==0) throw new Error('Unproven: scenario close');
  state.set(state.subarray(0x13a4,0x13a4+15),0xcc28);
  state[0x28ed9]=state[0x2b81];
  const n=frame[0x6c-8];
  if(n>3) throw new Error('Unproven: map name digit count');
  for(let i=0;i<n;i++)state[0xcc28+9-i]=frame[0x6c-0x34+n-1-i];
  frame[0x6c-12]=n;
}
