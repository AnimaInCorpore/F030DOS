/*
 * Compare browser/tie-film.js with the pictures that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py logo      records them (build/dos/capture)
 *     node work/film_check.mjs [--dump DIR]
 *
 * Every picture has to have the same 64000 bytes and the same 256 colours, in
 * the same order, in the same film frame.  --dump writes the reference's
 * pictures, for a native version to be compared with.
 */
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
vm.runInThisContext(readFileSync(join(root, "browser/tie-film.js"), "utf8"), "tie-film.js");
const { Film, resources } = globalThis.TIEFilm;
const disc = join(root, "game/SWTieCD/TIECD/RESOURCE");
const find = resources(["LOGO.LFD", "EMPIRE.LFD"].map(f => new Uint8Array(readFileSync(join(disc, f)))));
const film = new Film(find, "logo_f", find("PLTT", "standard"));

const index = JSON.parse(readFileSync(join(root, "build/dos/capture/logo.json")));
const data = inflateSync(readFileSync(join(root, "build/dos/capture/logo.bin")));
const SIZE = 64768;
let n = 0, bad = 0;
const dump = process.argv.indexOf("--dump"), out = [], list = [];

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

for (const p of film.play()) {
  const r = index[n];
  if (dump > 0) {
    out.push(Buffer.from(p.screen), Buffer.from(p.colours));
    list.push({ frame: p.frame, step: p.step });
  }
  if (!r) { console.log(`picture ${n}: the recording has no more`); bad += 1; break; }
  const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
  const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
  if (s || c || r.frame !== p.frame + 1) {
    bad += 1;
    if (bad <= 12) {
      console.log(`picture ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame - 1}): ${s} pixels` +
        (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
        `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}: ${p.colours[cAt]} for ${data[n * SIZE + 64000 + cAt]}` : ""));
    }
  }
  n += 1;
}
if (n !== index.length) { console.log(`${n} pictures, the recording has ${index.length}`); bad += 1; }
if (dump > 0) {
  mkdirSync(process.argv[dump + 1], { recursive: true });
  writeFileSync(join(process.argv[dump + 1], "logo.ref"), Buffer.concat(out));
  writeFileSync(join(process.argv[dump + 1], "logo.ref.json"), JSON.stringify(list));
}
console.log(bad ? `${bad} of ${n} pictures differ` : `logo_f: all ${n} pictures and palettes are those of DOS`);
process.exit(bad ? 1 : 0);
