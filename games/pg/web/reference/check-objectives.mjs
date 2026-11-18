// N/A - fixture diagnostics outside the recovered function.
import { sub_00039244 } from './objectives.mjs';
import { sub_000485BE } from './layers.mjs';
function bytes(hex) { return Uint8Array.from(hex.match(/../g) ?? [], x => parseInt(x,16)); }
export function checkObjectives(fixture) {
  for (const [i,c] of fixture.cases.entries()) {
    const state=new Uint8Array(0x400000);
    for (const span of c.input.stateSpans) state.set(bytes(span.hex),span.offset);
    const expected=state.slice();
    for (const span of c.output.stateSpans) expected.set(bytes(span.hex),span.offset);
    let calls=0;
    const reader=(arena,eax,edx,ebx)=>{
      const actual={eax,edx,ebx},expectedCall=c.layerCalls?.[calls++];
      if(c.layerCalls && (!expectedCall || Object.keys(actual).some(k=>actual[k]!==expectedCall.input[k]))) throw Error(`Objective case ${i} layer call order differs`);
      const result=sub_000485BE(arena,eax,edx,ebx);
      if(expectedCall && Object.keys(result).some(k=>result[k]!==expectedCall.output[k])) throw Error(`Objective case ${i} layer result differs`);
      return result;
    };
    const result=sub_00039244(state,c.input.eax,c.input.edx,c.input.ebx,undefined,reader);
    if(c.layerCalls && calls!==c.layerCalls.length)throw Error('Objective layer call count differs');
    for (const key of ['eax','edx','ebx']) if (result[key]!==c.output[key]) throw Error(`Objective case ${i} ${key} differs`);
    for (let j=0;j<state.length;j++) if (state[j]!==expected[j]) throw Error(`Objective case ${i} memory ${j.toString(16)} differs`);
  }
  return fixture.cases.length;
}
