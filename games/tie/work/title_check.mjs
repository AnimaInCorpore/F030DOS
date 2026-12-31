/*
 * Compare browser/tie-title.js with the title that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py title     records it (build/dos/capture)
 *     node work/title_check.mjs [PICTURES DIR]
 *
 * Every picture has to have the same 64000 bytes and the same 256 colours, in
 * the same order and in the same frame.
 */
import { readFileSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-title.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const open = f => new Uint8Array(readFileSync(join(root, "game/SWTieCD/TIECD", f)));
const SIZE = 64768, recorded = join(root, "build/dos/capture/title");
const index = JSON.parse(readFileSync(recorded + ".json")), data = inflateSync(readFileSync(recorded + ".bin"));

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

let n = 0, bad = 0;
const title = new globalThis.TIETitle.Title(open, { screen: data.subarray(0, 64000), colours: data.subarray(64000, SIZE) });
for (const p of title.play()) {
  const r = index[n];
  if (!r) { bad += 1; n += 1; continue; }
  const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
  const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
  if (s || c || r.frame !== p.frame) {
    bad += 1;
    if (bad <= 12) {
      console.log(`  picture ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame}): ${s} pixels` +
        (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
        `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}: ${p.colours[cAt]} for ${data[n * SIZE + 64000 + cAt]}` : ""));
    }
  }
  n += 1;
}
if (n !== index.length) { console.log(`  ${n} pictures, the recording has ${index.length}`); bad += 1; }
console.log(bad ? `the title: ${bad} of ${n} pictures differ` : `the title: all ${n} pictures and palettes are those of DOS`);
process.exit(bad ? 1 : 0);
