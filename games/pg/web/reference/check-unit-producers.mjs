// N/A - fixture diagnostics; expected outputs originate solely in DOS.
import { sub_0002A980, sub_00037216_unit_finalize, sub_00037216_units } from './unit-producers.mjs';
const bytes=hex=>Uint8Array.from(hex.match(/../g)??[],x=>parseInt(x,16));
export function checkUnitProducers(fixture) {
  for(const [i,c] of fixture.cases.entries()) {
    const state=new Uint8Array(0x400000);
    for(const s of c.input.stateSpans)state.set(bytes(s.hex),s.offset);
    const expected=state.slice();
    for(const s of c.output.stateSpans)expected.set(bytes(s.hex),s.offset);
    if(c.functionId==='sub_0002A980') {
      const actual=sub_0002A980(state,c.input.eax,c.input.edx,c.input.ebx,c.input.nameTemporary);
      for(const k of ['eax','edx','ebx'])if(actual[k]!==c.output[k])throw Error(`Name case ${i} ${k} differs ${actual[k].toString(16)}/${c.output[k].toString(16)}`);
    } else if(c.slice==='unit-records') {
      let index=0;
      const io={read(stream,size,count){
        const call=c.calls[index++];
        if(!call || stream!==call.stream || size!==call.size || count!==call.count)throw Error('Unit field read order/shape differs');
        return bytes(call.hex);
      }};
      sub_00037216_units(state,bytes(c.input.activeCountsHex),bytes(c.input.reserveCountsHex),c.input.eax,io);
      if(index!==c.calls.length)throw Error('Unit field read count differs');
    } else sub_00037216_unit_finalize(state,c.input.slot,c.input.side,c.input.reserve);
    for(let j=0;j<state.length;j++)if(state[j]!==expected[j])throw Error(`Unit case ${i} ${c.slice} memory ${j.toString(16)} differs (${state[j]}/${expected[j]})`);
  }
  return fixture.cases.length;
}
