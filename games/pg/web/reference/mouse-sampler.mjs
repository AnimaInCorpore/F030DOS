// Selected non-null five-output sub_00049C59 sample path. The caller's
// hardware/interrupt producer remains a separate dependency.
export function sub_00049C59_sample(state) {
  const view=new DataView(state.buffer,state.byteOffset,state.byteLength);
  view.setUint32(0xf04c,(view.getUint32(0xf04c,true)+1)>>>0,true);
  const sample=[0xf05c,0xf060,0xf044,0xf08c,0xf048].map(o=>view.getUint32(o,true));
  view.setUint32(0xf04c,(view.getUint32(0xf04c,true)-1)>>>0,true);
  return sample;
}
