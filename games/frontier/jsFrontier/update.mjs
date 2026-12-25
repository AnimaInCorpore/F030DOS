import { sub_0041934C, sub_0041D444 } from './initialization.mjs';

function view(memory) {
  return new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
}

export function sub_00453A54(index, context) {
  return (context + Math.imul(index, 338) + 0x74) >>> 0;
}

export function sub_0041958C(memory, context, elapsed, localOffset) {
  const data = view(memory);
  data.setUint32(0x501ba8, context, true);
  data.setUint32(localOffset + 4, elapsed, true);
  sub_0041D444(memory, 0x37, 0);
  memory[0x648b5a] &= 0xfd;
  for (let index = 114; index > 0; index -= 1) {
    if (!(memory[context + index] & 2)) continue;
    const object = sub_00453A54(index, context);
    data.setUint32(localOffset, object, true);
    memory[object + 0x25] = 0;
    const slot = memory[object + 0x87];
    if (slot !== 0) sub_0041934C(memory, slot, 6, localOffset);
  }
}

export function sub_00419608(memory, context, localOffset) {
  const data = view(memory);
  memory[0x644c18] &= 0xe3;
  for (let slot = 0; slot < 21; slot += 1) {
    if (memory[0x632172 + slot * 8] === 0) continue;
    data.setUint32(0x632164, slot, true);
    sub_0041934C(memory, slot, 3, 0);
  }
  const delta = (data.getUint32(0x644ba4, true) - data.getUint32(0x644bac, true)) >>> 0;
  const elapsed = Math.floor(delta / 0xc22e);
  if (elapsed === 0) return;
  data.setUint32(0x644bac,
    (data.getUint32(0x644bac, true) + Math.imul(elapsed, 0xc22e)) >>> 0, true);
  for (let slot = 0; slot < 21; slot += 1) {
    if (!(memory[0x632171 + slot * 8] & 1)) continue;
    data.setUint32(0x632164, slot, true);
    sub_0041934C(memory, slot, 10, elapsed);
  }
  sub_0041958C(memory, context, elapsed, localOffset);
}

export function sub_004194B0(memory, context, low, high, localOffset) {
  const data = view(memory);
  data.setUint32(localOffset, low, true);
  data.setUint32(localOffset + 4, high, true);
  data.setUint32(0x501ba8, context, true);
  for (let index = 114; index > 0; index -= 1) {
    if (!(memory[context + index] & 1)) continue;
    const object = sub_00453A54(index, context);
    const before = memory[object + 0x8b];
    memory[object + 0x8b] = before - 1;
    if (before !== 0) continue;
    memory[object + 0x8b] = memory[object + 0x8a];
    data.setUint32(localOffset + 8, object, true);
    sub_0041934C(memory, memory[object + 0x87], 5, localOffset);
  }
}
