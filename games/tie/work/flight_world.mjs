/*
 * What the flight's 68030 program (src/target/falcon/flight) draws a recorded frame
 * from: the game's own state out of the recordings of work/dos_flight.py, and nothing that the
 * reference has worked out.
 *
 *     node work/flight_world.mjs RECORDING FILE test|real       for work/falcon_flight16.py
 *
 * The file: tables of Z_TIE__.EXE and the stars; the types; the resources of the types that the recording has,
 * SHIP records and pictures as they are; then for each frame with its own memory `globals`, objects, shots and what
 * belongs to a craft (all with the original's offsets, but big-endian: src/target/falcon/flight/vars.s names them),
 * the cockpit's outline and the borders of the frame before.  Beside it FILE.want: what the picture has to be
 * (flight16_dsp.mjs), the back buffer, the stars, and what was asked about the order of surfaces.
 * Target artefact: no DOS counterpart.
 */
import { writeFileSync } from "node:fs";
import { AT, frames, real, stretches } from "./flight16_dsp.mjs";

const OBJECTS = 0xE38BC, OBJECT = 88, SHOTS = 0xEA6D6, SHOT = 18, TYPES = 0xA0, TYPE = 22, CRAFT = 0x21C, CRAFTS = 48, STRETCHES = 4096;
const [name, file, mode] = process.argv.slice(2);

/* big-endian */
class Out {
  constructor() { this.parts = []; this.length = 0; }
  add(b) { this.parts.push(b); this.length += b.length; }
  words(...v) { const b = Buffer.alloc(2 * v.length); v.forEach((x, i) => b.writeUInt16BE(x & 0xFFFF, 2 * i)); this.add(b); }
  longs(...v) { const b = Buffer.alloc(4 * v.length); v.forEach((x, i) => b.writeUInt32BE(x >>> 0, 4 * i)); this.add(b); }
  even() { if (this.length & 3) { this.add(Buffer.alloc(4 - (this.length & 3))); } }
}
/* a record with its words and longs turned round */
function turned(memory, at, size, words, longs = []) {
  const b = Buffer.from(memory.subarray(at, at + size));
  for (const o of words) { b.writeUInt16BE(memory.readUInt16LE(at + o), o); }
  for (const o of longs) { b.writeUInt32BE(memory.readUInt32LE(at + o), o); }
  return b;
}
const range = (from, to) => Array.from({ length: (to - from) / 2 }, (_, k) => from + 2 * k);

const body = new Out(), want = [];
let longest = 0, used = new Map(), state = null, count = 0;

/* DOS: 0x8BA84; record: flight.md#models */
function resource(memory, data, handle) {
  const i32 = a => memory.readInt32LE(a), t = i32(0xD2F84 + data);
  const base = i32(t + (handle >> 12) * 16), entry = i32(t + 0x102) + 8 * ((handle & 0xFFF) - 1);
  const offset = i32(entry);
  let end = offset + 0x10000;                                 // up to the next one
  for (let k = -400; k < 400; k += 1) {
    const o = i32(entry + 8 * k);
    if (o > offset && o < end) { end = o; }
  }
  return memory.subarray(base + offset, base + end);
}

function type(memory, data, t, sky) {
  if (used.has(t)) { return; }
  const at = 0xCBBC8 + data + TYPE * t, handle = memory.readUInt16LE(at + 4), states = memory.readInt32LE(at + 6);
  const own = t >= 0x89 ? memory.readInt32LE(0xCCEE8 + data + 4 * t) : 0;
  if (own) { used.set(t, [2, Buffer.from(memory.subarray(own, own + 0x400))]); return; }
  if (!handle) { return; }
  const r = resource(memory, data, handle);
  const pictures = sky || states && !(memory.readUInt16LE(states) < 0x8000) && r.readInt32LE(0x10) > 0x10 && r.readInt32LE(0x10) < r.length;
  used.set(t, [pictures ? 1 : 0, Buffer.from(r)]);
}

function globals(memory, data, frame) {
  const g8 = a => memory[a + data], g16 = a => memory.readUInt16LE(a + data), g32 = a => memory.readInt32LE(a + data), out = new Out();
  if (g16(0xD4C1E) !== AT.VIEW_W || g16(0xD4C20) !== AT.VIEW_H || g8(0xEB771) !== 8 || g32(0xEB140) !== 128 || g32(0xEB13C) !== 256 ||
      g16(0xEB72C) !== 0xE8BA || g16(0xEB144) !== 1 || g32(0xEB148) !== 320 || g32(0xEB14C) !== 200) { throw Error("another window"); }
  out.longs(frame, g32(0xEC170), g32(0xE2D8C), g32(0xE2D90), g32(0xE2D94), g32(0xEB25A), g32(0xEB25E), g32(0xEB262));
  out.longs(g16(0xEBF1E) * 4, g8(0xD404E));
  out.words(g16(0xE2D98), g16(0xEB160), (g32(0xEB158) - OBJECTS - data) / OBJECT, g16(0xE2DA0), g16(0xE2DA2), g16(0xE2DA4));
  out.words(0, 0, 0, 0, 0, 0, 0, 0, 0, g32(0xD401C), g32(0xD4018), g32(0xD4014));
  out.words(g16(0xEB71E), g16(0xEB16A), g16(0xEB718), g16(0xEB724), g16(0xEB732), g16(0xEB730), g16(0xEB734), g8(0xEB74A));
  out.words(g8(0xEB775), g8(0xEB776), g8(0xEB168), g8(0xE2DA6), g16(0xCD180), g16(0xEB712), g8(0xEB74B), g16(0xC7A00), g32(0xD0E08) ? 1 : 0, 0);
  return out.parts;
}

function snapshot(memory, data, frame) {
  const g32 = a => memory.readInt32LE(a + data), crafts = [], out = new Out();
  for (const b of globals(memory, data, frame)) { out.add(b); }
  for (let i = 0; i < 0x78; i += 1) {
    const at = OBJECTS + data + OBJECT * i, b = turned(memory, at, OBJECT, [0x1E, 0x20, 0x22, ...range(0x3A, 0x40), ...range(0x42, 0x54)], [6, 0xA, 0xE]);
    const craft = memory.readInt32LE(at + 0x54), kind = memory[at + 3];
    let k = -1;
    if (memory[at + 4] && (kind <= 5 || kind === 0xE)) {
      k = crafts.indexOf(craft);
      if (k < 0) { k = crafts.push(craft) - 1; }
    }
    b.writeInt32BE(k < 0 ? -1 : CRAFT * k, 0x54);
    out.add(b);
    if (memory[at + 4]) {
      type(memory, data, memory[at + 4]);
      if (memory[at + 4] === 0x59) { type(memory, data, memory[at + 0x32]); }
    }
  }
  if (crafts.length > CRAFTS) { throw Error("crafts"); }
  for (let i = 0; i < 0x40; i += 1) {
    const at = SHOTS + data + SHOT * i;
    out.add(turned(memory, at, SHOT, [2, 4, 6]));
    if (memory[at + 1]) { type(memory, data, memory[at + 1]); }
  }
  for (let k = 0; k < CRAFTS; k += 1) {
    out.add(k < crafts.length ? turned(memory, crafts[k], CRAFT, [0x2C, 0x3E], [0xE, 0x12, 0x16]) : Buffer.alloc(CRAFT));
  }
  for (const t of memory.subarray(0xC16F4 + data, 0xC16F4 + 64 + data)) { type(memory, data, t, true); }     // the sky's pictures
  for (let t = 0x6E; t < 0x89; t += 1) { type(memory, data, t, true); }     // and those of glows, shots, explosions: what the mission has loaded
  return out.parts;
}

function table(memory, data) {
  const out = new Out(), at = a => a + data, swap = (a, bytes) => turned(memory, at(a), bytes, range(0, bytes));
  out.add(swap(0xCD200, 1026));
  out.add(swap(0xCD904, 0x204));
  out.add(swap(0xCDB08, 0x204));
  for (const a of [0xC7564, 0xC7788, 0xC7676]) { out.add(swap(a, 0x112)); }
  out.add(swap(0xC1618, 0xDC));
  out.add(memory.subarray(at(0xC1BEB), at(0xC1BEB) + 0xA5));
  out.add(Buffer.alloc(1));
  out.add(memory.subarray(at(0xC7884), at(0xC7884) + 18));
  out.add(memory.subarray(at(0xC190C), at(0xC190C) + 1024));
  out.add(memory.subarray(at(0xDC424), at(0xDC424) + 768));
  out.add(memory.subarray(at(0xC16F4), at(0xC16F4) + 128));
  out.add(swap(0xC1774, 12));
  out.add(memory.subarray(at(0xDE7C4), at(0xDE7C4) + 1536));
  out.add(swap(0xC7B84, 236 * 20));
  for (let t = 0; t < TYPES; t += 1) { out.add(turned(memory, at(0xCBBC8) + TYPE * t, TYPE, [0, 2, 4, 10, 12, 16, 18, 20], [6])); }
  for (let t = 0; t < TYPES; t += 1) {
    const s = memory.readInt32LE(at(0xCBBC8) + TYPE * t + 6);
    out.add(s > 0x10000 && s < 0x1B00000 ? turned(memory, s, 32, range(0, 32)) : Buffer.alloc(32));
  }
  const { flat, ramp } = mode === "real" ? real(memory, data) : { flat: c => c, ramp: (r, i) => 0x1000 + 32 * r + i };
  for (let r = 0; r < 64; r += 1) { for (let i = 0; i < 32; i += 1) { out.words(ramp(r, i)); } }
  for (let c = 0; c < 256; c += 1) { out.words(flat(c)); }
  for (let c = 0; c < 256; c += 1) { out.words(mode === "real" ? flat(c) : 0x4000 | c); }
  out.even();
  return out;
}

let head = null;
const ears = (n, memory, data) => {
  const i32 = a => memory.readInt32LE(a), W = AT.VIEW_W;
  if (!head) { head = table(memory, data); }
  for (const b of snapshot(memory, data, n)) { body.add(b); }
  const picture = new Uint32Array(W * AT.VIEW_H), asked = [];
  let left = 0;
  state = { n, memory, data, picture, asked, left: () => left };
  return new Proxy({
    picture(top, lines) { if (lines < 1) { left += 1; } },
    scan(l, r, mask, rise, w, H) {
      const ends = stretches(memory, mask, w, H);
      const list = [];
      for (const a of [l, r]) { for (let y = 0; y < 192; y += 1) { list.push(y < H ? i32(a + 4 * y) : 0); } }
      longest = Math.max(longest, ends.length);
      body.longs(ends.length, 0, AT.MASK, ...ends, ...Array(STRETCHES - ends.length).fill(0), 0, AT.BORDERS, ...list);
    },
    plane(p, second) { asked.push(...p[0], ...p[2], second ? 1 : 0); },
    flat(y, from, to, c, empty) { if (c || empty) { picture.fill(c ? 0x1000000 + c : 0x2000000, y * W + from, y * W + to); } },
    shaded(y, from, to, c, start, by) {
      for (let x = from; x < to; x += 1, start += by) { picture[y * W + x] = (by ? 0x3000000 : 0x4000000) + (c << 16) + (Math.max(0, Math.min(0x7E00, start)) + 0x1FF >> 10); }
    },
  }, { get: (t, k) => t[k] ?? (k === "first" ? 0 : () => {}) });
};
for (const n of frames(name, ears)) {
  const { memory, data, picture, asked } = state, g32 = a => memory.readInt32LE(a + data), BACK = g32(0xD4C0C) >>> 0, stars = [];
  for (let k = 0; k < picture.length; k += 1) { if (picture[k] === 0x2000000) { picture[k] += memory[BACK + k]; } }
  for (let p = g32(0xC7A08); memory.readInt32LE(p) !== -1; p += 4) { stars.push(memory.readInt32LE(p), memory[g32(0xC7A04) + memory.readInt32LE(p)]); }
  want.push(n, state.left(), stars.length / 2, ...stars, asked.length / 7, ...asked);
  for (const v of picture) { want.push(v); }
  body.longs(asked.length / 7, ...asked, ...Array(7 * 128 - asked.length).fill(0));
  count += 1;
}
const out = new Out();
for (const b of head.parts) { out.add(b); }
out.longs(used.size);
for (const [t, [what, bytes]] of [...used].sort((a, b) => a[0] - b[0])) {
  const size = bytes.length + 3 & ~3;
  out.longs(t, what, size);
  out.add(bytes);
  out.even();
}
writeFileSync(file, Buffer.concat([...out.parts, ...body.parts]));
writeFileSync(file + ".want", Buffer.from(Uint32Array.from(want).buffer));
if (process.env.FLIGHT_WORDS) {
  console.log(name, "tables", head.length, "resources", out.length - head.length, "a frame", body.length / count, "stretches", longest, [...used].map(([t, [w, b]]) => `${t.toString(16)}:${w}:${b.length}`).join(" "));
}
