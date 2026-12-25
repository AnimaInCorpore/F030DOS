// Selected sub_00046E7D formatting/RNG contract. Platform samples are an
// explicit adapter; this does not model driver coordinates, queues or timing.
import {sub_0006337B} from './rng.mjs';
export function sub_00046E7D(state,destination,virtualDestination,io) {
  const words=io.sample();
  if(words.length!==5)throw new Error('Unproven: mouse sample shape');
  const result=new Uint8Array(5);
  result[0]=(words[2]+2*words[3])&255;
  result[1]=words[0]&255;result[2]=(words[0]>>>8)&255;
  result[3]=words[1]&255;result[4]=(words[1]>>>8)&255;
  sub_0006337B(state,0x1e0000);
  destination.set(result);
  return {eax:virtualDestination>>>0};
}
