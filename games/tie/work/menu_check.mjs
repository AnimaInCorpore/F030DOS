/*
 * Compare browser/tie-menu.js with the pictures that Z_TIE__.EXE presents.
 *
 *     python work/dos_capture.py menu      records them (build/dos/capture)
 *     node work/menu_check.mjs
 *     node work/menu_check.mjs --play TAKEN.json OUT   the logo, the registration,
 *                                          then a menu or the room behind the door that
 *                                          was taken for each list of input, with the
 *                                          way there where it is a film; for
 *                                          falcon_film.py live
 *
 * The recording also has the input that the game took for each frame; the
 * reference gets the same.  Every picture has to have the same 64000 bytes and
 * the same 256 colours in the same frame, and the menu has to end in the same
 * one.  The menu fades from what was on the display before it, which is the
 * first record.
 */
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
for (const f of ["tie-film.js", "tie-menu.js", "tie-flight.js", "tie-tech.js", "tie-register.js", "tie-scene.js"]) {
  vm.runInThisContext(readFileSync(join(root, "browser", f), "utf8"), f);
}
const disc = join(root, "game/SWTieCD/TIECD/RESOURCE");
const find = globalThis.TIEFilm.resources(["LOGO.LFD", "MAINMENU.LFD", "EMPIRE.LFD", "TIETEXT0.LFD", "REGISTER.LFD"]
  .map(f => new Uint8Array(readFileSync(join(disc, f)))));

/* What the registration takes from packets [take, buttons (2 left, 1 right), x, y] and
 * keys [take, -1, letter]: 0x8F2A4, 0x8F5A8, 0x8EFE8, as taken() of falcon_film.py does it
 * for the other rooms.  The cursor's time is counted in takes. */
function player(packets) {
  let x = 124, y = 106, down = 0, was = 0, up = true, take = -1;
  const keys = [];
  const input = () => {
    let seen = 0, at = [x, y], now, key = 0;
    take += 1;
    for (const [when, b, dx, dy] of packets) {
      if (when !== take) { continue; }
      if (b < 0) { keys.push(dx); continue; }
      x = Math.min(319, Math.max(0, x + dx));
      y = Math.min(199, Math.max(0, y + dy));
      down = b;
      seen |= b;
      up ||= !b;
      if (b) { at = [x, y]; }
    }
    if (down) { seen |= down; at = [x, y]; }
    now = up && seen === was ? 0 : seen;
    if (!now) { at = [x, y]; }
    if (!now && !was && keys.length) {
      key = keys.shift();
      while (keys[0] === key) { keys.shift(); }           // a key that is held
    }
    up = !down;
    if (key === 13) { now = 1; key = 0; }
    if (key === 27) { input.escaped = true; key = 0; }
    was = now;
    return { x: at[0], y: at[1], button: (now & 2 ? 1 : 0) | (now & 1 ? 2 : 0), key: key === 127 ? 8 : key };
  };
  input.moved = (a, b) => { x = a; y = b; };
  input.blink = () => take >> 1 & 1;
  return input;
}

if (process.argv[2] === "--play") {
  const film = new globalThis.TIEFilm.Film(find, "logo_f", find("PLTT", "standard"));
  const out = [], list = [], kept = {}, files = {}, signed = {};
  const pilots = new Map(JSON.parse(readFileSync(join(root, "build/dos/capture/erase.pilots.json"))).before
    .map(([n, d]) => [n, new Uint8Array(Buffer.from(d, "base64"))]));
  const disk = { names: () => [...pilots.keys()].sort(), read: n => pilots.get(n) ?? null,
    write: (n, d) => { pilots.set(n, d); }, remove: n => { pilots.delete(n); } };
  const open = name => {
    const path = join(disc, "..", name);
    return files[name] ??= existsSync(path) ? new Uint8Array(readFileSync(path)) : null;
  };
  const ways = globalThis.TIEScene.films(open("Z_TIE__.EXE"), open, 0);
  let before, next = 100;
  const add = (scene, p) => {
    out.push(Buffer.from(p.screen), Buffer.from(p.colours));
    list.push({ scene, frame: p.frame, step: p.step });
    before = { screen: null, colours: Uint8Array.from(p.colours) };
  };
  for (const p of film.play()) { add("logo", p); }
  before.screen = Uint8Array.from(film.canvas);
  for (const frames of JSON.parse(readFileSync(process.argv[3]))) {
    if (frames.packets) {
      if (next !== 100 && next !== 101) { throw new Error(`the script has a registration, the reference state ${next}`); }
      const input = player(frames.packets);
      const desk = new globalThis.TIERegister.Room(find, before, input, input.blink, disk, signed, next === 100);
      for (const p of desk.play()) {
        add("registration", p);
        if (input.escaped) { break; }
      }
      before.screen = Uint8Array.from(desk.film.canvas);
      next = desk.next();
      continue;
    }
    const input = f => frames[Math.min(f, frames.length - 1)], room = next === 150;
    const menu = room ? new globalThis.TIETech.Room(open, before, input, kept)
      : new globalThis.TIEMenu.Menu(find, before, input);
    for (const p of menu.play()) {
      add(room ? "room" : "menu", p);
      if (p.frame === frames.length - 1) { break; }     // Escape
    }
    before.screen = Uint8Array.from(menu.film.canvas);
    next = menu.next();
    while (ways[next]) {                                // through the door: 0x672DF
      const scene = new globalThis.TIEScene.Scene(open, next, before, { order: 0 });
      for (const p of scene.play()) { if (!p.turned) { add(`film ${next}`, p); } }
      before.screen = Uint8Array.from(scene.canvas);
      next = scene.scene.next;
    }
  }
  writeFileSync(process.argv[4] + ".ref", Buffer.concat(out));
  writeFileSync(process.argv[4] + ".ref.json", JSON.stringify(list));
  writeFileSync(process.argv[4] + ".pilots.json", JSON.stringify({ after: [...pilots].map(([n, d]) => [n, Buffer.from(d).toString("base64")]) }));
  process.exit(0);
}

const index = JSON.parse(readFileSync(join(root, "build/dos/capture/menu.json")));
const data = inflateSync(readFileSync(join(root, "build/dos/capture/menu.bin")));
const SIZE = 64768;
const before = { screen: data.subarray(0, 64000), colours: data.subarray(64000, SIZE) };
const input = new Map(index.map(r => [r.frame, { x: r.taken[0], y: r.taken[1], button: r.buttons !== 0 }]));
const menu = new globalThis.TIEMenu.Menu(find, before, f => input.get(f) ?? input.get(0));

function differences(a, b) {
  let d = 0, first = -1;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) { d += 1; if (first < 0) { first = i; } }
  }
  return [d, first];
}

let n = 0, bad = 0;
for (const p of menu.play()) {
  const r = index[n];
  if (!r) { console.log(`picture ${n}: the recording has no more`); bad += 1; break; }
  const [s, sAt] = differences(p.screen, data.subarray(n * SIZE, n * SIZE + 64000));
  const [c, cAt] = differences(p.colours, data.subarray(n * SIZE + 64000, (n + 1) * SIZE));
  if (s || c || r.frame !== p.frame) {
    bad += 1;
    if (bad <= 12) {
      console.log(`picture ${n}, frame ${p.frame}.${p.step} (DOS ${r.frame}): ${s} pixels` +
        (s ? ` from ${sAt % 320},${sAt / 320 | 0}: ${p.screen[sAt]} for ${data[n * SIZE + sAt]}` : "") +
        `, ${c} colour bytes` + (c ? ` from ${cAt / 3 | 0}: ${p.colours[cAt % 768]} for ${data[n * SIZE + 64000 + cAt]}` : ""));
    }
  }
  n += 1;
}
if (n !== index.length) { console.log(`${n} pictures, the recording has ${index.length}`); bad += 1; }
console.log(bad ? `${bad} of ${n} pictures differ`
  : `the main menu: all ${n} pictures and palettes are those of DOS; then state ${menu.next()}`);
process.exit(bad ? 1 : 0);
