/*
 * What the Tech Room's DSP program (src/target/falcon/film/ship.asm) gets from the
 * 68030, made here from the player's files, and what it has to answer.
 *
 *     node work/ship_dsp.mjs FILE COUNT SEED [SHIP]    for work/ship_dsp.py: every ship
 *                                                      from COUNT sides, the first as the
 *                                                      room begins, the others at random
 *
 * `tables`, `compile` and `picture` say what dsp.s has to make; the pixels are those
 * of browser/tie-tech.js, which work/tech_check.mjs compares with DOS.  Target
 * artefact: no DOS counterpart; the places in memory are those of ship.asm.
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
export function open(name) {
  const path = join(root, "game/SWTieCD/TIECD", name);
  return files[name] ??= existsSync(path) ? new Uint8Array(readFileSync(path)) : null;
}
const { ships, View, VIEW } = globalThis.TIETech;

const RAW = 0x100, RAW0 = RAW + 128, RAMPS = 0x600, PLACE = 0x14, TRACKS_AT = 0x1F, CODES = 0xC00, NO_EDGE = 0xFE8, NO_POINT = 0xFEC;
const VERTICES = 0x1000, EDGES = 0x1200, MODEL = 0x1B88, MODEL_END = 0x3EA0 - 172 - 3000, FLAT = 0x800000;
const exe = open("Z_TIE__.EXE"), at = a => 0xE8800 + a - 0xC0000;
const s16 = v => v << 16 >> 16, add = exe.subarray(at(0xC1C50), at(0xC1C50) + 64);

/* a byte of the ramps as the colour of a face */
function colour(b) { return b < 0x40 ? RAMPS + 18 * b : FLAT | CODES + 2 * b; }

/* [space, address, words]: what is loaded once */
export function tables() {
  const raw = exe.slice(at(0xC191C) - 128, at(0xC191C) - 128 + 1280), code = [[], []], ramps = [];
  raw.set(exe.subarray(at(0xD0E1E), at(0xD0E1E) + 0x2D0), 128);
  for (let c = 0; c < 256; c += 1) {
    const bits = (a, b, d) => (c >> a & 1) | (c >> b & 1) << 8 | (d === undefined ? 1 : c >> d & 1) << 16;
    const first = 1 | (c & 1) << 8 | (c >> 1 & 1) << 16;
    code[0].push(bits(5, 6, 7), first);
    code[1].push(bits(2, 3, 4), c < 2 ? c * 0x7FFFFF : Math.ceil(2 ** 23 / c));
  }
  code[0].push(0, 0);
  code[1].push(0, 0);
  for (let r = 0; r < 64; r += 1) {
    const from = 128 - 16 + 16 * r;
    for (let i = 0; i <= 16; i += 1) { ramps.push(CODES + 2 * raw[from + Math.min(i, 15)]); }
    ramps.push(RAW + from);
  }
  return [[0, RAW, [...raw]], [0, RAMPS, ramps], [0, CODES, code[0]], [1, CODES, code[1]],
    [0, NO_EDGE, [0, 0x7FFFFF, 0, 0, 0x800000]], [1, NO_EDGE, [NO_POINT, 0, 0, 0, 0]]];
}

/* DOS: 0x5BBE0 ff., 0x263AC; record: flight.md#angles, #rotation */
function sine(a) {
  const e = i => exe[at(0xCD200) + 2 * i] | exe[at(0xCD200) + 2 * i + 1] << 8, i = a >> 6 & 0x1FF, f = (a & 63) << 10;
  let v = e(i), d = e(i + 1) - v;
  v = (d >= 0 ? v + (d * f >>> 16) : v - (-d * f >>> 16)) & 0xFFFF;
  v = v >> 1 & (v | 0xFFFE);
  return s16(a & 0x8000 ? -v : v);
}
function heading(a, b) {
  const cos = v => sine(v + 0x4000 & 0xFFFF), mul = (x, y) => x * y * 2 >> 16;
  const c1 = cos(-b & 0xFFFF), s1 = sine(-b & 0xFFFF), c2 = cos(0xC000 - a & 0xFFFF), s2 = sine(0xC000 - a & 0xFFFF);
  return [c1, s1, 0, mul(-s1, c2), mul(c1, c2), s2, -mul(s1, s2), -mul(-c1, s2), s16(-c2)];
}
function dot(a, b) {
  const s = 2 * (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]);
  return s >= 2 ** 31 ? 0x7FFE : s < -(2 ** 31) ? -0x7FFE : s >> 16;
}
const camera = (() => {
  const h = heading(0x4000, 0);
  return [h.slice(0, 3), h.slice(6, 9).map(v => s16(-v)), h.slice(3, 6).map(v => s16(-v))];
})();

/* DOS: 0x79560, 0x79DEC, 0x79FD4, 0x1D61B for what does not depend on the angle;
 * record: tech.md#view.  A SHIP record, after its length, as the DSP has it, and
 * what `picture` needs.  An error is a model that the DSP has no room for or that has
 * what none of the game's has; dsp.s then leaves it to the 68030. */
export function compile(b) {
  const u8 = o => b[o], u16 = o => b[o] | b[o + 1] << 8, i16 = o => s16(u16(o)), i32 = o => u16(o) | i16(o + 2) << 16;
  const X = [], Y = [], size = Math.floor(u16(0xA) * 256 / 200);
  const place = camera.map(a => Math.floor(a[1] * size / 32768)), far = place[2];       // [EAC5C]
  const has = { meshes: 0, faces: 0, marked: 0, marks: 0 };
  function limit(what, n, most) { if ((has[what] += n) > most) { throw Error(what); } }
  function take(n) { const a = X.length; for (; n; n -= 1) { X.push(0); Y.push(0); } return a + MODEL; }
  function put(a, x, y) { X[a - MODEL] = x; Y[a - MODEL] = y; }
  let e = 2 * (-0x800 - size), k = Math.abs(e >> 16) * 2 & 0xFFFF, shift = -1;
  do { e >>= 1; shift += 1; k >>= 1; } while (k);
  shift = shift - u8(0x1E) & 31;
  const last = 0x20 + 6 * u8(0x1D) - 6, parts = last + 6;

  function mesh(m) {
    const nv = u8(m + 2), ne = u8(m + 3), nf = u8(m + 4), M = take(4), V = take(3 * nv), box = m + 5 + nf;
    if (u8(m) !== 0x83 || nv > 110 || ne > 127 || nf > 160 || !ne || !nv || !nf) { throw Error("mesh"); }
    limit("meshes", 1, 50);
    limit("faces", nf, 224);
    if (0 | [0, 2, 4].reduce((s, o) => s + Math.max(Math.abs(i16(box + o)), Math.abs(i16(box + o + 6))), 0) >> 1 >= far) { throw Error("near"); }
    let o = box + 12, n = o + 6 * nv;
    for (let i = 0; i < 3 * nv; i += 1, o += 2, n += 2) {
      let v = u16(o);
      v = (v & 0xFF00) === 0x7F00 && u8(m + 1) ? X[V - MODEL + i - 3 * ((v & 0xFE) >> 1)] : s16(v);
      put(V + i, v, i16(n) * 256);
    }
    const F = take(6 * nf), list = [], smooth = [];
    let end = n + 8 * nf;
    for (let i = 0; i < nf; i += 1, n += 8) {
      let p = n + i16(n + 6), c = u8(m + 5 + i), vertex, L;
      const flags = u8(p), count = flags & 63, ramp = c + add[c & 63] & 0xFF, flat = !(flags & 0x40) || ramp >= 0x80;
      if (count < 2) { throw Error("face"); }
      p += 1;
      if (count === 2) {
        L = take(2);
        put(L, VERTICES + 4 * u8(p + 2), EDGES + 4 * u8(p + 4));
        put(L + 1, VERTICES + 4 * u8(p + 3), u16(p));
        p += 7;
      } else {
        L = take(count + 2);
        for (let j = 0; j < count; j += 1) { put(L + j, VERTICES + 4 * u8(p + 2 * j), EDGES + 4 * u8(p + 2 * j + 1)); }
        put(L + count, VERTICES + 4 * u8(p + 2 * count), 0);
        put(L + count + 1, VERTICES + 4 * u8(p + 2 * count + 2), 0);
        p += 2 * count + 3;
      }
      end = p;
      list.push(L);
      smooth.push(flags & 0x40);
      put(F + 6 * i, i16(n) * 256, 0);
      put(F + 6 * i + 1, i16(n + 2) * 256, flat ? RAW0 - 1 + ((ramp & 0x7F) << 4) : colour(ramp));
      put(F + 6 * i + 2, i16(n + 4) * 256, flags >> 7 | (flags >> 6 & 1) << 1 | flat << 2 | (flags === 0xC2) << 3);
      put(F + 6 * i + 3, VERTICES + 4 * u8(n + i16(n + 6) + 3), L);
      put(F + 6 * i + 4, 0, count);
      if (flat && (ramp & 0x7F) >= 64) { throw Error("colour"); }
    }
    const seen = new Set();
    for (let i = 0, t = end; i < nf; i += 1, t += 3) {
      const link = i16(t + 1), face = d => F + 6 * u8(t + d);
      if (u8(t) >= nf || link > 3 * (nf - 1 - i) || link > 0 && link % 3 || u16(t + 1) > 3 && i === nf - 1) { throw Error("tree"); }
      seen.add(u8(t));
      put(face(0) + 5, u16(t + 1) > 3 ? face(3) : 0, link > 0 ? face(link) : 0);
    }
    if (seen.size !== nf) { throw Error("tree"); }
    put(M, nv, V); put(M + 1, ne, 0); put(M + 2, nf, F); put(M + 3, F + 6 * u8(end), 0);
    o = end + 3 * nf;
    let marks = u16(o);
    o += 2;
    marks = marks < 0x80 ? marks : 0;
    limit("marked", marks, 0x7F);
    for (; marks; marks -= 1, o += 3) {
      const i = u8(o), z = o + i16(o + 1), shapes = u8(z), K = take(1 + 2 * shapes);
      if (i >= nf || !shapes) { throw Error("mark"); }
      limit("marks", 3 + shapes, 248);
      let p = z + 1 + shapes;
      Y[F + 6 * i - MODEL] = K;
      put(K, 0, shapes);
      for (let j = 0; j < shapes; j += 1) {
        const c = u8(z + 1 + j);
        put(K + 1 + 2 * j, colour(c + add[c & 63] & 0xFF), RAW0 - 1 + ((c & 63) << 4));
        put(K + 2 + 2 * j, c >> 6, 0);
      }
      for (let j = 0; j < shapes; j += 1) {
        let seen = 0x7FFFFF, w;
        if (u8(p) === 0xFF) { seen = Math.min(seen, i32(p + 1)); p += 5; }
        w = u8(p);
        p += 1;
        const count = w > 16 ? 2 : w, S = take(2 + 2 * count);
        put(S, seen, count);
        put(S + 1, w > 16 ? w - 16 : 0, 0);
        for (let c = 0; c < count; c += 1, p += 3) {
          if (u8(p + 1) > 31 || u8(p + 2) > 31) { throw Error("mark"); }
          put(S + 2 + 2 * c, list[i] + (u8(p) >> 1), u8(p + 1) << 18);
          put(S + 3 + 2 * c, u8(p + 2) << 18, 0);
        }
      }
    }
    return M | 0x800000;
  }
  function node(o, deep) {
    if (deep > 40) { throw Error("deep"); }
    if (i16(o + 12)) {
      const N = take(4);
      for (let i = 0; i < 3; i += 1) { put(N + i, (i16(o + 2 * i) >> shift) * 128, (i16(o + 6 + 2 * i) >> shift) * 256); }
      put(N + 3, node(o + i16(o + 12), deep + 1), node(o + i16(o + 14), deep + 1));
      return N;
    }
    const c = parts + 64 * i16(o + 14);
    let l = c + u16(c + 0x2C);
    while (i32(l) < far) { l += 6; }
    return mesh(l + u16(l + 4));
  }
  const first = node(last + i16(last) + 2, 1);
  if (MODEL + X.length > MODEL_END) { throw Error("size"); }
  return { eye: s16(e), load: [[0, MODEL, X], [1, MODEL, Y],
    [0, PLACE, [...place, first]], [0, TRACKS_AT, [MODEL + X.length]]] };
}

/* DOS: 0x7975C, 0x265F8, 0x79DEC; record: tech.md#view: the words of a picture */
export function picture(ship, angle, round) {
  const t = heading(angle, round), rows = [t.slice(0, 3), t.slice(3, 6), t.slice(6, 9)], mul = v => v * ship.eye * 2 >> 16;
  return [0, ...camera.flatMap(a => rows.map(r => dot(r, a) * 256)), ...rows.map(r => dot(r, [0x49E6, 0x49E6, 0x49E6]) * 256),
    ...[mul(t[1]), s16(-mul(s16(-t[4]))), mul(t[7])].map(v => v * 256)];
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [file, count, seed, only] = process.argv.slice(2), out = [], view = new View(exe), list = ships(open);
  const w = VIEW.r - VIEW.l, h = VIEW.b - VIEW.t, canvas = new Uint8Array(64000);
  const send = words => out.push(1, words.length, ...words.map(v => v & 0xFFFFFF));
  const load = blocks => blocks.forEach(([space, a, words]) => send([words.length, space, a, ...words]));
  let s = +seed;
  const random = () => (s = Math.imul(s, 1103515245) + 12345 >>> 0) >>> 16;
  load(tables());
  list.forEach((ship, n) => {
    if (!ship) { return; }
    const angles = Array.from({ length: +count }, (_, i) => i ? [random(), random()] : [0x4C00, 0]);
    if (only !== undefined && +only !== n) { return; }
    const model = compile(view.load(open, ship).slice(2));
    load(model.load);
    for (const [a, b] of angles) {
      send(picture(model, a, b));
      const seen = [0, 255].map(v => { view.draw(canvas.fill(v), a, b); return canvas.slice(); });
      out.push(2, n, a, b);
      for (let y = 0; y < h; y += 1) {
        for (let x = 0; x < w; x += 1) {
          const o = (VIEW.t + y) * 320 + VIEW.l + x;
          out.push(seen[0][o] === seen[1][o] ? seen[0][o] : 256);
        }
      }
    }
  });
  const data = Buffer.alloc(4 * out.length);
  out.forEach((v, i) => data.writeUInt32LE(v, 4 * i));
  writeFileSync(file, data);
}
