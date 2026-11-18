// DOS sub_00039244, vaddr 0x39244..0x39451; analysis/functions/sub_00039244.md.
// Overflow's DOS fatal-exit dependency is Unproven; no supported overflow route.
import { sub_000485BE } from './layers.mjs';
export function sub_00039244(state, eax, edx, ebx, sub_00063D41, readLayer = sub_000485BE) {
  const view = new DataView(state.buffer, state.byteOffset, state.byteLength);
  state[0x28eec] = 0;
  state.fill(0, 0x1d372, 0x1d372 + 0x9f6);
  state.fill(0, 0x1d320, 0x1d324);
  state[0x28ef9] = 0;
  state.fill(0, 0x28dda, 0x28dda + 255);
  let x = 1;
  for (; (x & 65535) < view.getUint16(0xcc90, true); x = (x + 1) >>> 0) {
    for (let y = 1; (y & 65535) < view.getUint16(0xcc8e, true); y = (y + 1) >>> 0) {
      if ((readLayer(state, x & 65535, y & 65535, 4).eax & 65535) !== 0) {
        const value = readLayer(state, x & 65535, y & 65535, 6).eax & 255;
        const row = 0x1d372 + state[0x28eec] * 10;
        view.setUint16(row, x, true);
        view.setUint16(row + 2, y, true);
        state[row + 4] = value;
        let index = 0;
        while (view.getUint16(0x11b3c + index * 4, true) !== 65535) {
          if (view.getUint16(0x11b3c + index * 4, true) === (x & 65535) &&
              view.getUint16(0x11b3e + index * 4, true) === (y & 65535)) {
            state[row + 5] = 1;
            if ((readLayer(state, x & 65535, y & 65535, 5).eax & 65535) < 2) {
              const owner = readLayer(state, x & 65535, y & 65535, 5).eax & 65535;
              const offset = 0x1d320 + owner * 2;
              view.setUint16(offset, view.getUint16(offset, true) + 1, true);
            }
            break;
          }
          index = (index + 1) & 255;
        }
        if ((readLayer(state, x & 65535, y & 65535, 5).eax & 65535) === 0) {
          const index = state[0x28ef9];
          state[0x28ef9] = (index + 1) & 255;
          state[0x28dda + index] = state[0x28eec];
        }
        state[0x28eec] = (state[0x28eec] + 1) & 255;
        if (state[0x28eec] >= 255) sub_00063D41(1);
      }
    }
  }
  return { eax: x >>> 0, edx: edx >>> 0, ebx: ebx >>> 0 };
}
