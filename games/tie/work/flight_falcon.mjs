/*
 * The frames of the recorded flights for the Falcon's program: what DOS had in its memory
 * when it began to draw each of them, for src/target/falcon/film/ftest.s, and the picture
 * that it drew.
 *
 *     node work/flight_falcon.mjs OUT [RECORDING ...]        for work/falcon_flight.py
 *
 * With BIG=1 in the environment those of 640 x 480.
 * OUT/RECORDING/C/FLIGHT.RAW is as ftest.s says it; OUT/RECORDING/want.bin has a byte a pixel
 * for each frame: the picture of browser/tie-flight.js, which work/flight_check.mjs has
 * compared with DOS, and where the cockpit is before it the display as it was when that
 * cockpit began; OUT/RECORDING/frames.json which frames of the recording they are.
 *
 * Of the memory outside of the data segment only what the reference reads and what is
 * near it is taken: a mesh is compiled with faces that nobody looks at.  All of it is made
 * from the player's own game and stays in build/.  Target artefact: no DOS counterpart.
 */
import { readFileSync, readdirSync, writeFileSync, mkdirSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { Worker, isMainThread, parentPort } from "node:worker_threads";
import vm from "node:vm";

const file = fileURLToPath(import.meta.url), root = join(dirname(file), ".."), recordings = join(root, "build/dos", +(process.env.BIG ?? 0) ? "flight640" : "flight");
const SEGMENT = 0x80000000, FROM = 0xC1000, TO = 0xED000, SCREEN = 0xA0000, [WIDTH, HEIGHT] = +(process.env.BIG ?? 0) ? [640, 480] : [320, 200];

/* the reference, telling T what it reads */
function instrumented() {
  let src = readFileSync(join(root, "browser/tie-flight.js"), "utf8").replace(/\r\n/g, "\n");
  for (const [name, args, n] of [["u8", "a", 1], ["i8", "a", 1], ["u16", "a", 2], ["i16", "a", 2], ["i32", "a", 4]]) {
    const a = `function ${name}(${args}) { return`, c = src.split(a).length - 1;
    if (c !== 1) { throw new Error(c + " times: " + a); }
    src = src.replace(a, () => `function ${name}(${args}) { T(a, ${n}); return`);
  }
  vm.runInThisContext(src, "tie-flight.js");
}

function record(memory, out, name) {
  const read = end => readFileSync(join(recordings, name + end)), head = JSON.parse(read(".json")), mem = read(".mem"), data = head.data;
  const shots = head.memory.filter(s => s.frame < head.frames.length), touched = new Uint8Array(memory.length), v = new DataView(memory.buffer);
  const load = s => s.pages.forEach(([at, n], i) => memory.set(inflateSync(mem.subarray(at, at + n)), i * 0x10000));
  const g8 = a => memory[a + data], g16 = a => v.getUint16(a + data, true), g32 = a => v.getUint32(a + data, true);
  const pictures = [];
  let display = null, outline = "";
  globalThis.T = (a, n) => { for (let i = 0; i < n; i += 1) { touched[a + i] = 1; } };
  for (const s of shots) {
    load(s);
    const W = g16(0xD4C1E), H = g16(0xD4C20), before = memory.slice(SCREEN, SCREEN + WIDTH * HEIGHT), open = new Uint8Array(WIDTH * HEIGHT);
    let q = g32(0xEAC64) + g16(0xCDDE6), a = q;
    for (let y = 0; y < H; y += 1) {
      let covered = memory[q++] & 0x80;
      for (let e = 0; e < W; covered = !covered) {
        let n = memory[q++];
        if (!n) { n = memory[q++]; if (!n) { n = memory[q++] + 0x100; } n += 0xFF; }
        if (!covered) { open.fill(1, y * WIDTH + e, y * WIDTH + Math.min(e + n, W)); }
        e += n;
      }
    }
    const key = Buffer.from(memory.subarray(a, q)).toString("latin1"), fresh = key !== outline;
    if (fresh) { outline = key; display = before.map((c, i) => open[i] ? 0xFB : c); }
    new globalThis.TIEFlight.Flight(memory, data, () => {}).draw();
    pictures.push({ fresh, first: before[0], display, want: display.map((c, i) => open[i] ? memory[SCREEN + i] : c) });
  }
  /* what is read outside of the data segment, in pieces of longs */
  const pieces = [];
  for (let a = 0x100000; a < touched.length; a += 1) {
    if (!touched[a] || a >= data + FROM && a < data + TO) { continue; }
    let last = a;
    for (let b = a; b < last + 4096 && b < touched.length; b += 1) { if (touched[b] && !(b >= data + FROM && b < data + TO)) { last = b; } }
    pieces.push([a & ~3, (last + 2048 & ~3) - (a & ~3)]);
    a = last;
  }
  const from = pieces[0][0] & ~0xFFFF, to = Math.max(...pieces.map(([a, n]) => a + n)) + 0x20000;
  const parts = [], long = (...l) => { const b = Buffer.alloc(4 * l.length); l.forEach((x, i) => b.writeUInt32BE(x >>> 0, 4 * i)); return b; };
  parts.push(long(from, to));
  let had = null;
  shots.forEach((s, k) => {
    load(s);
    const now = [], where = [];
    /* a pointer: where it is in the original */
    const pointer = a => {
      const p = v.getUint32(a, true), at = a >= data + FROM && a < data + TO ? (a - data | SEGMENT) : a;
      if (p >= data + FROM && p < data + TO) { where.push(at, p - data | SEGMENT); }
      else if (p >= from && p < to) { where.push(at, p); }
    };
    const table = g32(0xD2F84);
    for (const a of [0xD2F84, 0xEAC64, 0xEB158, 0xD4C0C]) { pointer(a + data); }
    for (let i = 0; i < 0x78; i += 1) { pointer(0xE38BC + 88 * i + 0x54 + data); }
    /* the meshes of the types from 0x85 on, whose places are where the smaller ones' would
       be; the films of the types, and behind them those meshes again */
    for (let i = 0x85; i < 198; i += 1) { pointer(0xCCEE8 + 4 * i + data); }
    for (let i = 0; i < 160; i += 1) { pointer(0xCBBCE + 22 * i + data); }
    for (let i = 0; i < 16; i += 1) { pointer(table + 16 * i); }
    pointer(table + 0x102);
    const mine = pieces.map(([a, n]) => Buffer.from(memory.slice(a, a + n))), send = [[FROM | SEGMENT, Buffer.from(memory.slice(data + FROM, data + TO))]];
    mine.forEach((b, i) => { if (!had || !b.equals(had[i])) { send.push([pieces[i][0], b]); } });
    /* a piece that comes again has its pointers as they were */
    had = mine;
    now.push(long(pictures[k].first * 256 + (pictures[k].fresh ? 1 : 0)));
    if (pictures[k].fresh) { now.push(Buffer.from(pictures[k].display)); }
    now.push(long(send.length), ...send.flatMap(([a, b]) => [long(a, b.length), b]), long(where.length / 2, ...where));
    const all = Buffer.concat(now);
    parts.push(long(all.length), all);
  });
  parts.push(long(0));
  mkdirSync(join(out, name, "C"), { recursive: true });
  writeFileSync(join(out, name, "C/FLIGHT.RAW"), Buffer.concat(parts));
  writeFileSync(join(out, name, "want.bin"), Buffer.concat(pictures.map(p => Buffer.from(p.want))));
  writeFileSync(join(out, name, "frames.json"), JSON.stringify(shots.map(s => s.frame)));
  return pictures.length;
}

if (!isMainThread) {
  const memory = new Uint8Array(0x1C00000);
  instrumented();
  parentPort.on("message", ({ out, name }) => parentPort.postMessage(record(memory, out, name)));
} else {
  const [out, ...only] = process.argv.slice(2), names = only.length ? only : readdirSync(recordings).filter(f => f.endsWith(".mem")).map(f => f.slice(0, -4));
  let pictures = 0;
  await Promise.all(Array.from({ length: Math.min(names.length, Math.max(1, availableParallelism() >> 1)) }, () => new Promise((done, fail) => {
    const w = new Worker(file), next = () => { const name = names.shift(); if (name) { w.postMessage({ out, name }); } else { w.terminate(); done(); } };
    w.on("message", n => { pictures += n; next(); });
    w.on("error", fail);
    next();
  })));
  console.log(pictures + " pictures");
}
