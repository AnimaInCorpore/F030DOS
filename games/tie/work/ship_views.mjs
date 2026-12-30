/*
 * The Tech Room's ships on the Falcon beside browser/tie-tech.js, from any side:
 * the recordings show each of them for a second only.
 *
 *     node work/ship_views.mjs make  DIR COUNT SEED    DIR/VIEWS.RAW: COUNT views of
 *                                                      each ship, the first as the
 *                                                      room begins, the others at random
 *     node work/ship_views.mjs check DIR               DIR/TAP.LOG against the reference
 *
 * work/falcon_film.py views calls both.  A view is three words: the ship's number
 * and the angles [F6534] and [F6546].  Target artefact: no DOS counterpart; that the
 * reference is right is shown by work/tech_check.mjs.
 */
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-flight.js", "tie-tech.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const files = {};
function open(name) {
  const path = join(root, "game/SWTieCD/TIECD", name);
  return files[name] ??= existsSync(path) ? new Uint8Array(readFileSync(path)) : null;
}
const [what, dir, count, seed] = process.argv.slice(2);
const { ships, View, VIEW } = globalThis.TIETech, list = ships(open);

if (what === "make") {
  let s = +seed, out = [];
  const random = () => (s = Math.imul(s, 1103515245) + 12345 >>> 0) >>> 16;
  list.forEach((ship, n) => {
    for (let i = 0; ship && i < +count; i += 1) { out.push(n, ...i ? [random(), random()] : [0x4C00, 0]); }
  });
  const b = Buffer.alloc(2 * out.length);
  out.forEach((v, i) => b.writeUInt16BE(v, 2 * i));
  writeFileSync(join(dir, "VIEWS.RAW"), b);
  console.log(`${out.length / 3} views`);
  process.exit(0);
}

const views = readFileSync(join(dir, "VIEWS.RAW")), log = readFileSync(join(dir, "TAP.LOG"));
const w = 160, h = VIEW.b - VIEW.t, left = VIEW.l >> 4 << 4, size = 2 + w * h, view = new View(open("Z_TIE__.EXE"));
const canvas = new Uint8Array(64000), seen = new Set();
let n = 0, bad = 0, here = 0;
for (; (n + 1) * size <= log.length && 6 * n < views.length; n += 1) {
  const [ship, a, b] = [0, 2, 4].map(o => views.readUInt16BE(6 * n + o)), good = log.readUInt16BE(n * size);
  if (!seen.has(ship)) { seen.add(ship); view.load(open, list[ship]); }
  view.draw(canvas.fill(0), a, b);
  let d = 0, at = 0;
  for (let i = w * h - 1; i >= 0; i -= 1) {
    const group = n * size + 2 + (i >> 4 << 4), x = i & 15;
    let c = 0;
    for (let p = 0; p < 8; p += 1) { c |= (log[group + 2 * p + (x >> 3)] >> 7 - (x & 7) & 1) << p; }
    if (canvas[(VIEW.t + (i / w | 0)) * 320 + left + i % w] !== c) { d += 1; at = i; }
  }
  here += good === 0xFF;
  if (d || good !== 1 && good !== 0xFF) {
    bad += 1;
    if (bad <= 12) {
      console.log(`view ${n}: ${list[ship].name}, ${a.toString(16)} ${b.toString(16)}: ` +
        (d ? `${d} pixels from ${at % w},${at / w | 0}` : `it was not drawn: ${good.toString(16)}`));
    }
  }
}
if (6 * n !== views.length) { console.log(`${n} views of ${views.length / 6}`); bad += 1; }
console.log(bad ? `${bad} of ${n} views differ` : `${seen.size} ships: all ${n} views are those of the reference; ` +
  (here ? `${here} of them drawn by the 68030` : "the DSP has drawn them"));
process.exit(bad ? 1 : 0);
