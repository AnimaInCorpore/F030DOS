/*
 * What the DSP program for the CD's whole pictures (src/target/falcon/film/stream.asm)
 * gets from the 68030, made here from the player's files, and what has to come out.
 *
 *     node work/stream_dsp.mjs FOLDER [NAME...]     for work/stream_dsp.py: a file for each
 *                                                   file of the ASTREAM folder
 *
 * Longs: how many pictures; for each one the number of its bytes, the bytes, four in a
 * long, and a number for each of the 500 tiles of 16 x 8 pixels of the picture that
 * browser/tie-scene.js makes of them, which work/films_check.mjs compares with DOS.
 * Target artefact: no DOS counterpart.
 */
import { readFileSync, writeFileSync, mkdirSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-scene.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const { streamPicture } = globalThis.TIEScene;
const [out, ...names] = process.argv.slice(2), folder = join(root, "game/SWTieCD/TIECD/ASTREAM");

mkdirSync(out, { recursive: true });
for (const file of readdirSync(folder).filter(f => /\.WRK$/i.test(f))) {
  const name = file.slice(0, -4).toUpperCase();
  if (names.length && !names.includes(name)) { continue; }
  const d = readFileSync(join(folder, file)), count = d.readUInt16LE(2), longs = [count];
  if (d.readUInt16LE(0) !== 2) { continue; }            // A.WRK is something else
  const had = new Uint8Array(64000), now = new Uint8Array(64000);
  for (let n = 0, at = 16; n < count; n += 1) {
    const size = d.readUInt32LE(at), bytes = Buffer.alloc(size + 3 & ~3);
    d.copy(bytes, 0, at + 4, at + 4 + size);
    at += 4 + size;
    streamPicture(new Uint8Array(bytes.buffer, bytes.byteOffset, size), had, now);
    longs.push(size);
    for (let i = 0; i < bytes.length; i += 4) { longs.push(bytes.readUInt32LE(i)); }
    for (let y = 0; y < 200; y += 8) {
      for (let x = 0; x < 320; x += 16) {
        let h = 0x811C9DC5;
        for (let i = 0; i < 128; i += 1) { h = Math.imul(h ^ now[(y + (i >> 4)) * 320 + x + (i & 15)], 0x01000193); }
        longs.push(h >>> 0);
      }
    }
  }
  writeFileSync(join(out, name + ".bin"), new Uint8Array(Uint32Array.from(longs).buffer));
}
