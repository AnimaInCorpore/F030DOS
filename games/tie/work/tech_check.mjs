/*
 * Compare browser/tie-tech.js with the pictures that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py tech      records them (build/dos/capture)
 *     python work/dos_capture.py ships     and every ship
 *     node work/tech_check.mjs             both
 *     node work/tech_check.mjs ships       one
 *
 * The recording also has the input that the game took for each frame; the
 * reference gets the same.  Every picture has to have the same 64000 bytes and
 * the same 256 colours in the same frame; the ship, how far its text is and the
 * two angles are compared too.  The room fades from what was on the display
 * before it, which is the first record.
 */
import { readFileSync, existsSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-flight.js", "tie-tech.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const files = {};
export function open(name) {
  const path = join(root, "game/SWTieCD/TIECD", name);
  return files[name] ??= existsSync(path) ? new Uint8Array(readFileSync(path)) : null;
}
const SIZE = 64768;

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

let failed = 0;
for (const name of process.argv[2] ? [process.argv[2]] : ["tech", "ships"]) {
  const index = JSON.parse(readFileSync(join(root, `build/dos/capture/${name}.json`)));
  const data = inflateSync(readFileSync(join(root, `build/dos/capture/${name}.bin`)));
  const before = { screen: data.subarray(0, 64000), colours: data.subarray(64000, SIZE) };
  const input = new Map(index.map(r => [r.frame, { x: r.taken[0], y: r.taken[1], button: r.buttons !== 0 }]));
  const room = new globalThis.TIETech.Room(open, true, before, f => input.get(f) ?? input.get(0));
  const seen = new Set();
  let n = 0, bad = 0;
  for (const p of room.play()) {
    const r = index[n];
    if (!r) { console.log(`picture ${n}: the recording has no more`); bad += 1; break; }
    const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
    const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
    const now = room.state(), same = now.ship === r.ship && now.written === r.written && `${now.angles}` === `${r.angles}`;
    seen.add(now.ship);
    if (s || c || r.frame !== p.frame || !same) {
      bad += 1;
      if (bad <= 12) {
        console.log(`${name} ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame}), ship ${now.ship}: ${s} pixels` +
          (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
          `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}` : "") +
          (same ? "" : `; ${JSON.stringify(now)} for ${JSON.stringify({ ship: r.ship, written: r.written, angles: r.angles })}`));
      }
    }
    n += 1;
  }
  if (n !== index.length) { console.log(`${n} pictures, the recording has ${index.length}`); bad += 1; }
  console.log(bad ? `${name}: ${bad} of ${n} pictures differ`
    : `${name}: all ${n} pictures and palettes are those of DOS, ${seen.size} ships; then state ${room.next()}`);
  failed += bad;
}
process.exit(failed ? 1 : 0);
