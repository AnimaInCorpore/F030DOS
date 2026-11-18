// N/A - DOS fixture diagnostics outside the semantic layer-reader body.
import * as layers from './layers.mjs';
function bytes(hex) { return Uint8Array.from(hex.match(/../g) ?? [], x => parseInt(x,16)); }
export function checkLayers(fixture) {
  for (const [i,c] of fixture.cases.entries()) {
    const state = new Uint8Array(0x400000);
    for (const span of c.input.stateSpans) state.set(bytes(span.hex),span.offset);
    const expected = state.slice();
    for (const span of c.output.stateSpans ?? [{offset:0xcb88,hex:c.output.scratchHex}])
      expected.set(bytes(span.hex),span.offset);
    const result = layers[c.functionId](state,c.input.eax,c.input.edx,c.input.ebx);
    for (const key of ['eax','edx','ebx'])
      if (result[key] !== c.output[key]) throw Error(`Layer case ${i} ${key} differs from DOS`);
    for (let j=0;j<state.length;j++)
      if (state[j] !== expected[j]) throw Error(`Layer case ${i} memory at ${j.toString(16)} differs from DOS`);
  }
  return fixture.cases.length;
}
