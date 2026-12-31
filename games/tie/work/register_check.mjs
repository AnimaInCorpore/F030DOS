/*
 * Compare browser/tie-register.js with the pictures that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py register  records them (build/dos/capture)
 *     python work/dos_capture.py erase
 *     python work/dos_capture.py reg2
 *     node work/register_check.mjs         all three
 *     node work/register_check.mjs erase   one
 *
 * The recording also has the input that the game took for each picture and the
 * half second of its cursor; the reference gets the same, and the pilots' files
 * that the original had.  Every picture has to have the same 64000 bytes and the
 * same 256 colours in the same frame; who is chosen, the page, the number of
 * pilots, how far the display is and the pointer's place are compared too.  At
 * the end the files have to be the ones that the original left.
 */
import { readFileSync, readdirSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-register.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const disc = join(root, "game/SWTieCD/TIECD/RESOURCE");
const find = globalThis.TIEFilm.resources(["REGISTER.LFD", "EMPIRE.LFD", "TIETEXT0.LFD"]
  .map(f => new Uint8Array(readFileSync(join(disc, f)))));
const SIZE = 64768;

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

let failed = 0;
for (const name of process.argv[2] ? [process.argv[2]] : ["register", "erase", "reg2"]) {
  const index = JSON.parse(readFileSync(join(root, `build/dos/capture/${name}.json`)));
  const data = inflateSync(readFileSync(join(root, `build/dos/capture/${name}.bin`)));
  const { before: had, after: left, last, level } = JSON.parse(readFileSync(join(root, `build/dos/capture/${name}.pilots.json`)));
  const files = new Map(had.map(([n, d]) => [n, new Uint8Array(Buffer.from(d, "base64"))]));
  const disk = { names: () => [...files.keys()], read: n => files.get(n) ?? null, write: (n, d) => { files.set(n, d); }, remove: n => { files.delete(n); } };
  const before = { screen: data.subarray(0, 64000), colours: data.subarray(64000, SIZE) };
  let n = 0, bad = 0;
  const input = () => {
    const r = index[Math.min(n, index.length - 1)];
    return { x: r.taken[0], y: r.taken[1], button: r.buttons, key: r.key };
  };
  const blink = () => index[Math.min(n, index.length - 1)].blink;
  const kept = { last, level };
  const room = new globalThis.TIERegister.Room(find, before, input, blink, disk, kept, name !== "reg2");
  for (const p of room.play()) {
    const r = index[n];
    if (!r) { console.log(`${name} ${n}: the recording has no more`); bad += 1; break; }
    const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
    const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
    const now = room.state(), wrong = ["chosen", "first", "pilots", "shown", "drawn"].filter(k => (k !== "drawn" || p.frame) && `${now[k]}` !== `${r[k]}`);
    if (s || c || r.frame !== p.frame || wrong.length) {
      bad += 1;
      if (bad <= 12) {
        console.log(`${name} ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame}): ${s} pixels` +
          (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
          `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}` : "") + wrong.map(k => `; ${k} ${now[k]} for ${r[k]}`).join(""));
      }
    }
    n += 1;
  }
  if (n !== index.length) { console.log(`${n} pictures, the recording has ${index.length}`); bad += 1; }
  const want = new Map(left.map(([k, d]) => [k, d]));
  for (const k of new Set([...files.keys(), ...want.keys()])) {
    const a = files.has(k) ? Buffer.from(files.get(k)).toString("base64") : "none", b = want.get(k) ?? "none";
    if (a !== b) { bad += 1; console.log(`${name}: the file ${k} is not the one of DOS`); }
  }
  console.log(bad ? `${name}: ${bad} differences in ${n} pictures`
    : `${name}: all ${n} pictures and palettes are those of DOS, ${files.size} files too; then state ${room.next()}, ${kept.last}`);
  failed += bad;
}
process.exit(failed ? 1 : 0);
