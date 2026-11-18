// DOS: sub_000484D8, vaddr 0x484D8..0x485BE, file 0x9077C..0x90862.
// Record: analysis/functions/sub_000484D8.md; route: docs/PORTING-PLAN.md Slice 001.
// Byte-addressed LE arena, pointers retain DOS virtual addresses at base 0x1E0000.
export function sub_000484D8(state, eax, edx, ebx) {
  const view = new DataView(state.buffer, state.byteOffset, state.byteLength);
  const layer = ebx & 255;
  let result = 0xffff;
  if (layer < state[0x21be]) {
    const width = state[0xcca1 + layer];
    if (width === 1 || width === 2) {
      const pointer = view.getUint32(0xcba0 + layer * 4, true);
      view.setUint32(width === 1 ? 0xcb88 : 0xcb8c, pointer, true);
      const stride = (view.getUint16(0xcc90, true) + 1) & 65535;
      const index = (Math.imul(edx & 65535, stride) + (eax & 65535)) >>> 0;
      const address = (pointer + Math.imul(index, width)) >>> 0;
      if (width === 1) {
        result = ((pointer & 0xffff0000) | state[address - 0x1e0000]) >>> 0;
        edx = address;
      } else {
        result = ((address & 0xffff0000) | view.getUint16(address - 0x1e0000, true)) >>> 0;
        edx = pointer;
      }
    }
  }
  return { eax: result, edx: edx >>> 0, ebx: ebx >>> 0 };
}

// DOS sub_00048350, vaddr 0x48350..0x48401; record analysis/functions/sub_00048350.md.
export function sub_00048350(state, eax, edx, ebx) {
  const view = new DataView(state.buffer, state.byteOffset, state.byteLength);
  const layer = edx & 255;
  let result = 0xffff;
  if (layer < state[0x21be]) {
    const width = state[0xcca1 + layer];
    if (width === 1 || width === 2) {
      const pointer = view.getUint32(0xcbec + layer * 4, true);
      view.setUint32(width === 1 ? 0xcbe4 : 0xcbe0, pointer, true);
      const address = (pointer + (eax & 65535) * width) >>> 0;
      if (width === 1) {
        result = state[address - 0x1e0000];
        edx = address;
      } else {
        result = ((address & 0xffff0000) | view.getUint16(address - 0x1e0000, true)) >>> 0;
        edx = pointer;
      }
    }
  }
  return { eax: result, edx: edx >>> 0, ebx: ebx >>> 0 };
}

// DOS sub_000485BE, vaddr 0x485BE..0x4869D; record analysis/functions/sub_000485BE.md.
export function sub_000485BE(state, eax, edx, ebx) {
  const view = new DataView(state.buffer, state.byteOffset, state.byteLength);
  const x = eax & 65535, y = edx & 65535, layer = ebx & 255;
  const maxX = view.getUint16(0xcc90, true);
  let result = 0xffff;
  if (x <= maxX && y <= view.getUint16(0xcc8e, true)) {
    if (layer < state[0x21be]) {
      const selector = state[0x21c0 + layer];
      if (selector !== 0) {
        const pointer = view.getUint32(0xbe04 + selector * 4, true);
        const address = (pointer + (Math.imul((maxX + 1) & 65535, y) + x) * 2) >>> 0;
        const index = view.getUint16(address - 0x1e0000, true);
        return sub_00048350(state, index, layer, ebx);
      }
      return sub_000484D8(state, x, y, layer);
    }
  }
  return { eax: result, edx: edx >>> 0, ebx: ebx >>> 0 };
}
