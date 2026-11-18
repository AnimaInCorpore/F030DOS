// N/A - measured-call resource/allocation adapter and fixture diagnostics.
import * as tables from './table-init.mjs';
function bytes(hex) { return Uint8Array.from(hex.match(/../g) ?? [], x => parseInt(x,16)); }
export function checkTableInit(fixture) {
  const produced=new Map();
  for(const [i,c] of fixture.cases.entries()) {
    const state=new Uint8Array(0x400000);
    for(const s of c.input.stateSpans) {
      const data=bytes(s.hex);
      for(let j=0;j<data.length;j++)if(produced.has(s.offset+j) && produced.get(s.offset+j)!==data[j])throw Error('Table producer/consumer capture differs');
      state.set(data,s.offset);
    }
    const expected=state.slice();
    const excluded=new Uint8Array(state.length);
    for(const s of c.transientSpans) excluded.fill(1,s.offset,s.offset+s.bytes);
    for(const s of c.output.stateSpans) {expected.set(bytes(s.hex),s.offset);excluded.fill(0,s.offset,s.offset+s.hex.length/2);}
    let index=0;
    const take=kind=>{const call=c.calls[index++];if(call?.kind!==kind)throw Error(`Table case ${i} call ${index} ${kind} differs`);return call;};
    const io={
      open(path){const call=take('open');if(path!==call.path)throw Error('Table path differs');return call.eax;},
      read(stream,size,count){const call=take('read');if(stream!==call.stream || size!==call.size || count!==call.count)throw Error('Table read shape differs');return bytes(call.hex);},
      allocate(count,size){const call=take('allocate');if(count!==call.count || size!==call.size)throw Error(`Table allocation shape differs ${count}*${size}`);state.fill(0,call.pointer-0x1e0000,call.pointer-0x1e0000+count*size);return call.pointer;},
      free(pointer){if(pointer!==take('free').pointer)throw Error('Table free pointer differs');},
      close(stream){const call=take('close');if(stream!==call.stream)throw Error('Table close stream differs');return call.eax;}
    };
    const result=c.functionId==='sub_00038817'?tables.sub_00038817(state,bytes(c.selectorDefaults.hex),io):tables.sub_00038C91(state,io);
    if(index!==c.calls.length || result.eax!==c.output.eax)throw Error(`Table case ${i} calls/return differ`);
    for(const s of c.output.stateSpans)for(let j=0;j<s.hex.length/2;j++)produced.set(s.offset+j,state[s.offset+j]);
    for(let j=0;j<state.length;j++)if(!excluded[j] && state[j]!==expected[j])throw Error(`Table case ${i} memory ${j.toString(16)} differs (${state[j]}/${expected[j]})`);
  }
  return fixture.cases.length;
}
