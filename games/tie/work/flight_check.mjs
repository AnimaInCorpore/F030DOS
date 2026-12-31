/*
 * Compare browser/tie-flight.js with the flights that Z_TIE__.EXE was recorded in.
 *
 *     python work/dos_flight.py record b8m6dm --memory 25     records one (build/dos/flight)
 *     node work/flight_check.mjs                       every recording with memory, every frame
 *     node work/flight_check.mjs b8m6dm-mem25            one of them
 *     node work/flight_check.mjs b8m6dm-mem25 75 80      its frames 75 to 80, with the first difference
 *
 *     BIG=1 node work/flight_check.mjs ...             the flights in 640 x 480 (build/dos/flight640,
 *                                                      python translate/record.py all)
 *
 * A recording has the machine's whole memory at the start of some frames, and
 * for every frame what the original did, step by step, its state and its
 * screen.  The reference draws in that memory.  Every step has to be the same
 * with the same values in the same order: the objects, parts, meshes, faces and
 * edges, each run of pixels and how it is filled.  Then the screen's pixels.
 *
 * The frames after a kept memory are drawn too, in turn: each gets its state
 * (camera, objects, shots) from the recording, all else is what the reference
 * itself left behind.  What the game changes elsewhere meanwhile, in a ship's
 * own block, is not known then.  Such a frame can differ although nothing is
 * wrong, and is counted apart from those with their own memory: "drifted".
 */
import { readFileSync, readdirSync, existsSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import vm from "node:vm";

const file = fileURLToPath(import.meta.url), root = join(dirname(file), ".."), dir = join(root, "build/dos/flight" + (+process.env.BIG ? "640" : ""));
const SCREEN = 0xA0000, STATE = 0xE2D8C, OUTLINE = 0xCDDE6, POOL = 0xEAC64, WIDTH = 0xD4C1E, HEIGHT = 0xD4C20;
// the hooks of dos_flight.py in their order, and how many values each notes
const HOOKS = Object.entries({ view: 0, object: 1, near: 2, part: 0, mesh: 6, visible: 3, far: 1, project: 0,
  project2: 0, face: 1, line: 0, edge: 0, sprite: 7, blit: 2, run: 6, flat: 1, shaded: 4, even: 4, stars: 1 });

let kept = {};                          // the recording that this worker had last

/** the frames `list` of a recording, drawn from the memory kept at the first of them */
function draw({ name, shot, list, tell }) {
  if (!globalThis.TIEFlight) { vm.runInThisContext(readFileSync(join(root, "browser/tie-flight.js"), "utf8"), "tie-flight.js"); }
  if (kept.name !== name) {
    const read = end => readFileSync(join(dir, name + end));
    kept = { name, head: JSON.parse(read(".json")), bin: read(".bin"), mem: read(".mem"), memory: kept.memory ?? new Uint8Array(0x1C00000) };
  }
  const { head, bin, mem, memory } = kept, out = [];
  shot.pages.forEach(([at, n], i) => memory.set(inflateSync(mem.subarray(at, at + n)), i * 0x10000));
  const view = new DataView(memory.buffer), at = a => a + head.data;
  let before = null;
  for (const f of list) {
    const e = head.frames[f];
    let from = e.at;
    const [log, state, screen] = e.sizes.map(n => inflateSync(bin.subarray(from, from += n)));
    if (f !== shot.frame) { memory.set(state, at(STATE)); memory.set(before, SCREEN); }
    before = screen;
    const rows = new Int32Array(log.buffer.slice(log.byteOffset, log.byteOffset + log.length));
    let k = 0, error = null;
    while (k < rows.length && HOOKS[rows[k] - 1][0] !== "view") { k += 8; }
    const steps = (rows.length - k) / 8, first = k;
    const say = r => r < rows.length ? HOOKS[rows[r] - 1][0] + " " + rows.slice(r + 1, r + 1 + HOOKS[rows[r] - 1][1]).join(" ") : "the end";
    const wrong = what => { throw new Error(`step ${(k - first) / 8} of ${steps}: ${what}, DOS ${say(k)}`); };
    const check = (what, ...v) => {
      if (k >= rows.length || HOOKS[rows[k] - 1][0] !== what) { wrong(what + " " + v.join(" ")); }
      if (what === "flat") { if (v[0] !== (rows[k + 1] & 255)) { wrong(what + " " + v[0]); } }   // DOS has it in a byte
      else { for (let i = 0; i < v.length; i++) { if ((v[i] | 0) !== rows[k + 1 + i]) { wrong(what + " " + v.join(" ")); } } }
      k += 8;
    };
    try {
      new globalThis.TIEFlight.Flight(memory, head.data, check).draw();
      if (k !== rows.length) { wrong("the end"); }
      const n = pixels(memory, view, at, screen, f === shot.frame, head.width ?? 320);
      if (n) { error = n + " pixels differ"; }
    } catch (x) { error = x.message; if (tell) { error += "\n" + x.stack.split("\n").slice(1, 9).join("\n"); } }
    out.push({ name, f, own: f === shot.frame, steps, error });
  }
  return out;
}

/** how many pixels differ: all of the screen's, or of those in the cockpit's window */
function pixels(memory, view, at, screen, all, line) {
  let n = 0;
  if (all) { for (let i = 0; i < screen.length; i++) { n += memory[SCREEN + i] !== screen[i]; } return n; }
  const w = view.getUint16(at(WIDTH), true), h = view.getUint16(at(HEIGHT), true);
  let p = view.getInt32(at(POOL), true) + view.getUint16(at(OUTLINE), true);
  for (let y = 0; y < h; y++) {
    let open = !(memory[p++] & 0x80), x = 0;
    while (x < w) {
      let a = memory[p++];
      if (!a) { a = memory[p++]; if (!a) { a = memory[p++] + 0x100; } a += 0xFF; }
      for (const end = Math.min(x + a, w); x < end; x++) { n += open && memory[SCREEN + line * y + x] !== screen[line * y + x]; }
      open = !open;
    }
  }
  return n;
}

if (!isMainThread) { parentPort.on("message", job => parentPort.postMessage(draw(job))); }
else {
  const names = process.argv[2] ? [process.argv[2]]
    : existsSync(dir) ? readdirSync(dir).filter(f => f.endsWith(".mem")).map(f => f.slice(0, -4)) : [];
  if (!names.length) { console.log("no recordings: python work/dos_flight.py record b8m6dm --memory 25"); process.exit(1); }
  const lo = +(process.argv[3] ?? 0), hi = +(process.argv[4] ?? process.argv[3] ?? 1e9), jobs = [], results = [];
  for (const name of names) {
    const { memory, frames } = JSON.parse(readFileSync(join(dir, name + ".json")));
    memory.forEach((shot, i) => {
      const list = [];
      for (let f = shot.frame; f < (memory[i + 1]?.frame ?? frames.length) && f <= hi; f++) { list.push(f); }
      if (list.length && list.at(-1) >= lo) { jobs.push({ name, shot, list, tell: process.argv.length > 3 }); }
    });
  }
  await Promise.all(Array.from({ length: Math.min(jobs.length, Math.max(1, availableParallelism() >> 1)) }, () => new Promise((done, fail) => {
    const worker = new Worker(file);
    const next = () => { const job = jobs.shift(); if (job) { worker.postMessage(job); } else { worker.terminate(); done(); } };
    worker.on("message", r => { results.push(...r.filter(x => x.f >= lo)); next(); });
    worker.on("error", fail);
    next();
  })));
  let bad = 0;
  for (const name of names) {
    const r = results.filter(x => x.name === name).sort((a, b) => a.f - b.f), own = r.filter(x => x.own);
    const drifted = r.filter(x => !x.own && x.error);
    for (const x of [...own.filter(x => x.error), ...drifted].slice(0, 8)) { console.log(`${name} ${x.f}${x.own ? "" : " (drifted)"}: ${x.error}`); }
    bad += own.filter(x => x.error).length;
    console.log(`${name}: ${own.filter(x => !x.error).length} of ${own.length} frames with their own memory the same, ` +
      `${r.length - own.length - drifted.length} of ${r.length - own.length} that follow; ${r.reduce((n, x) => n + x.steps, 0).toLocaleString("en")} steps`);
  }
  process.exit(bad ? 1 : 0);
}
