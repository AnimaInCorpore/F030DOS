// DOS identities and contracts are recorded in analysis/functions/startup.md.
// Memory uses the DOS DS offsets and little-endian serialized fields.
export function sub_0044FB78_to_0044FC79(memory, scan, port61) {
  const view = new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
  const writes = [[0x61, port61 | 0x80], [0x61, port61 & 0x7f]];
  view.setUint32(0x6559ac, scan, true);
  if (scan === 0xe0) {
    memory[0x6559a8] |= 1;
    return { eip: 0x44fc79, scan, queued_action: memory[0x655680], writes };
  }

  const code = scan & 0x7f;
  let extended = 0;
  if (memory[0x6559a8] & 1) {
    memory[0x6559a8] &= 0xfe;
    extended = 0x80;
  }
  memory[0x5014cc + code + extended] = scan & 0x80;
  if (!(scan & 0x80)) {
    const lastKey = code | extended;
    if (lastKey !== memory[0x6559a9]) {
      view.setUint32(0x5014c8, 1, true);
      memory[0x6559a9] = lastKey;
    }
    const shifted = memory[0x5014f6] & memory[0x501502];
    view.setUint32(0x6559b0, code | shifted, true);
    const action = memory[0x5013c4 + (code | shifted)];
    if (action !== 0xff && memory[0x5014c4] === 0) {
      memory[0x655680] = action;
    }
  }
  return { eip: 0x44fc79, scan, queued_action: memory[0x655680], writes };
}

// Inlined INC at 0044FFDB inside the IRQ0 handler sub_0044FFAC.
export function sub_0044FFAC_increment(memory) {
  const view = new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
  const before = view.getUint32(0x5015dc, true);
  const after = (before + 1) >>> 0;
  view.setUint32(0x5015dc, after, true);
  return { eip: 0x44ffdb, before, after };
}

// Numbered-start branch 0043C72F..0043C740 in the DOS main loop.
export function numberedStart(memory, action, previous) {
  const key = action & 0xff;
  if (key < 0x31 || key > 0x35) return previous;
  const view = new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
  return view.getUint32(0x4eebf8 + key * 4, true);
}

export function sub_004539F4(memory) {
  const view = new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
  const first = view.getUint32(0x644bc8, true);
  const second = (view.getUint32(0x644bcc, true) ^ 0x1234567f) >>> 0;
  const ecx = ((second << 25) | (second >>> 7)) >>> 0;
  const edx = ((first << 13) | (first >>> 19)) >>> 0;
  const eax = (first + ecx) >>> 0;
  view.setUint32(0x644bc8, eax, true);
  view.setUint32(0x644bcc, edx, true);
  return { eax, ecx, edx };
}
