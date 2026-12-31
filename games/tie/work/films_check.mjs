/*
 * Compare browser/tie-scene.js with the animations that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py films [STATE...]   records them (build/dos/capture)
 *     node work/films_check.mjs [STATE...]          all that are recorded, or these
 *
 * Every picture has to have the same 64000 bytes and the same 256 colours, in
 * the same order, in the same film frame, and a frame the same time.  A film
 * begins with what the display had: the recording's first picture.
 */
import { readFileSync, existsSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { Worker, isMainThread, workerData, parentPort } from "node:worker_threads";
import { availableParallelism } from "node:os";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-scene.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const { Scene, films, playable } = globalThis.TIEScene;
const disc = join(root, "game/SWTieCD/TIECD");
const open = f => existsSync(join(disc, f)) ? new Uint8Array(readFileSync(join(disc, f))) : null;
const list = films(open("Z_TIE__.EXE"), open, 1);
const SIZE = 64768, recorded = s => join(root, `build/dos/capture/film-${s}`);
const ranks = [1, 3, 9];                // films 390 and 420 are recorded for these: work/dos_capture.py --order

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

function check(name) {
  const [state, order] = name.split("-").map(Number), f = films(open("Z_TIE__.EXE"), open, order)[state], out = [];
  const index = JSON.parse(readFileSync(recorded(name) + ".json"));
  const data = inflateSync(readFileSync(recorded(name) + ".bin"));
  const before = { screen: data.subarray(0, 64000), colours: data.subarray(64000, SIZE) };
  const film = new Scene(open, state, before, { order });
  let n = 0, bad = 0;
  for (const p of film.play()) {
    if (p.turned) { continue; }
    const r = index[n];
    if (!r) { out.push(`  picture ${n}: the recording has no more`); bad += 1; break; }
    const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
    const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
    if (s || c || r.frame !== p.frame + 1 || r.rate !== f.ticks) {
      bad += 1;
      if (bad <= 6) {
        out.push(`  picture ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame - 1}, ${r.rate} ticks): ${s} pixels` +
          (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
          `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}: ${p.colours[cAt]} for ${data[n * SIZE + 64000 + cAt]}` : ""));
      }
    }
    n += 1;
  }
  if (n !== index.length) { out.push(`  ${n} pictures, the recording has ${index.length}`); bad += 1; }
  return { state, name, film: f.film, n, bad, out };
}

if (isMainThread) {
  const asked = process.argv.slice(2).map(Number);
  const states = asked.length ? asked : Object.keys(list).map(Number);
  const todo = states.flatMap(s => s === 390 || s === 420 ? ranks.map(r => `420-${r}`) : `${s}`).filter(s => existsSync(recorded(s) + ".json"));
  const never = states.filter(s => existsSync(join(disc, "RESOURCE", list[s].files[0].toUpperCase())) && !playable(open, list[s]));
  const count = todo.length, results = [];
  await Promise.all(Array.from({ length: Math.min(count, 8, availableParallelism()) }, async () => {
    while (todo.length) {
      const state = todo.shift();
      results.push(await new Promise(done => {
        const w = new Worker(fileURLToPath(import.meta.url), { workerData: state });
        w.on("message", done);
        w.on("error", e => done({ state: parseInt(state), name: state, film: list[parseInt(state)].film, n: 0, bad: 1, out: ["  " + e.message] }));
      }));
    }
  }));
  results.sort((a, b) => a.state - b.state);
  for (const r of results.filter(r => r.bad)) { console.log([`${r.name} ${r.film}: ${r.bad} of ${r.n} pictures differ`, ...r.out].join("\n")); }
  const right = results.filter(r => !r.bad);
  console.log(`${right.length} of ${count} films: all ${right.reduce((n, r) => n + r.n, 0)} pictures and palettes are those of DOS` +
    (never.length ? `; never played: ${never.join(" ")}` : ""));
  process.exit(right.length === count ? 0 : 1);
} else {
  parentPort.postMessage(check(workerData));
}
