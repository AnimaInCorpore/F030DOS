// Selected no-key path of DOS sub_00046DD5; real input backend is a seam.
import {sub_0006337B} from './rng.mjs';
export function sub_00046DD5_no_key(state,io) {
  if(io.check()!==0) throw new Error('Unproven: key-present path');
  sub_0006337B(state,0x1e0000);
  return {eax:0};
}

// Observed ordinary/extended key cases; adapter returns original-style getch values.
export function sub_00046DD5(state,io) {
  let key=0;
  if(io.check()!==0) {
    key=io.read()>>>0;
    if((key&65535)===0) key=(io.read()<<8)>>>0;
  }
  sub_0006337B(state,0x1e0000);
  return {eax:key>>>0};
}
