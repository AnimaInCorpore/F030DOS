// sub_00038EC6, bounded to observed equipment/date contract.
// DOS virtual pointer bits are retained in the EAX return.
const signed8=x=>x<128?x:x-256;
export function sub_00038EC6(state,eax) {
  const row=0x179b0+(eax&65535)*50;
  if(row+50>state.length) throw new Error('Unproven: equipment index outside arena');
  let [day,month,year]=state.subarray(0x2b82,0x2b85);
  while(signed8(day)>30) { day=(day-30)&255; month=(month+1)&255; }
  while(signed8(month)>12) { month=(month-12)&255; year=(year+1)&255; }
  const current=(signed8(year)*12+signed8(month))&65535;
  const start=(state[row+47]*12+state[row+46])&65535;
  const value=current<start?0:(signed8(year)>state[row+48]?2:1);
  const result=value===1&&state[row+40]===0?1:0;
  state[row+40]=value;
  return {eax:((0x1e0000+row)&0xffffff00)|result};
}

// sub_00038FB1, no-dialog path only; input pointer values are DOS virtual.
export function sub_00038FB1_no_dialog(state,side) {
  side &= 255;
  if(side>1) throw new Error('Unproven: country side');
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  view.setUint32(0x178fc,view.getUint32(0xf22c+side*4,true),true);
  let slot=0;
  while(true) {
    const country=state[0x1dd68+slot*2+side];
    if(country===0 || slot>=5) break;
    const group=state[0x1067b+country];
    for(let list=0;list<12;list++) {
      let address=view.getUint32(0xf23c+group*48+list*4,true)-0x1e0000;
      while(true) {
        if(address<0||address+2>state.length) throw new Error('Unproven: country list pointer');
        const index=view.getUint16(address,true); address+=2;
        if(index===0xffff) break;
        sub_00038EC6(state,index);
      }
    }
    slot++;
  }
  return {eax:slot*2+side,edx:side};
}
