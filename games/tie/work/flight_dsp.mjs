/*
 * What the flight's DSP program (src/target/falcon/film/flight.asm) gets from the
 * 68030 for a picture, made here from a recording's memory, and what it has to answer.
 *
 *     node work/flight_dsp.mjs OUT [RECORDING ...]       for work/flight_dsp.py: OUT/RECORDING.bin
 *
 * browser/tie-flight.js draws each frame in the memory that DOS had at its start; it
 * is the one that work/flight_check.mjs compares with DOS step by step.  What it asks
 * for on the way - meshes with their axes and light, flat pictures, the frame round
 * the target - is what flight.s has to send; the pixels are those that it painted for
 * a mesh, a line or a mark, all others are none.  `tables`, `compile` and `Scene`
 * say what flight.s has to make.
 *
 * A file of longs: 1, how many, words to send; 4: ask whether all before it is done
 * (`ping`; 6: between two lines of a flat picture), so that never more than the DSP's queue holds is under way; 3, how many, questions of three longs:
 * two words and the answer; 5, frame, width, line, line: from the first up to the second
 * the DSP gives the picture; 2, frame, width, height, its pixels as runs: colour (256:
 * none) + 65536 * how many.  Target artefact: no DOS counterpart; the places in
 * memory are those of flight.asm.
 */
import { readFileSync, readdirSync, writeFileSync, mkdirSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";
import vm from "node:vm";

const file = fileURLToPath(import.meta.url), root = join(dirname(file), "..");
const BIG = +process.env.BIG ? 1 : 0;      // the flights in 640 x 480, with the other one of the two programs
const SOUND = +process.env.SOUND ? 1 : 0;  // the program that leaves room for the synthesizer
const recordings = join(root, BIG ? "build/dos/flight640" : "build/dos/flight");

const RAW = 0x100, RAMPS = 0x600, MORE = 0xB88, CHOSEN = 0x1000, OUT_ROWS = 0x3E00, CODES = 0x1200, NO_EDGE = 0x1404, NO_POINT = 0x1408;
const VERTICES = 0x1410, EDGES = 0x15F0, ARENA = BIG ? 0x17C0 + 672 : 0x17C0, TOP = SOUND ? 0x2A40 : 0x3E00, FLAT = 0x800000, C_W = 5, V_CX = 0x43, GAP = 0x46;
const COMMAND = { scan: 0, x: 1, y: 2, p: 3, l: 4, ping: 5, picture: 6, object: 7, lamps: 8, mesh: 9, strokes: 10, flat: 11, posts: 12 };
const PING = 2 ** 40;                   // among the words: none of them
const PING_LINE = 2 ** 41;              // the same between two lines of a flat picture
const SLOT = 900;                       // memory for a mesh that does not stay
const SECOND = SOUND ? 0xE00 - 64 - (BIG ? 485 : 205) : 0;    // behind the first region: what the sound has between pictures, less an edge that did not fit before
const SPARE = BIG ? 600 : 300;                      // what an edge takes that turns out not to be seen, twice
const PARTS = +(process.env.PARTS ?? 1); // at least so many parts for a picture: what a full memory does, for a test
const s16 = v => v << 16 >> 16;

/** [[command, address, words]]: what is loaded once; g8: a byte of the data segment */
export function tables(g8) {
  const code = [];
  for (let c = 0; c < 256; c += 1) {
    const bits = (a, b, d) => (c >> a & 1) | (c >> b & 1) << 8 | (d === undefined ? 1 : c >> d & 1) << 16;
    code.push(bits(5, 6, 7), bits(2, 3, 4), 1 | (c & 1) << 8 | (c >> 1 & 1) << 16, c < 2 ? c * 0x7FFFFF : Math.ceil(2 ** 23 / c));
  }
  const s = 0xFB, bits = (a, b, d) => (s >> a & 1) | (s >> b & 1) << 8 | (d === undefined ? 0 : s >> d & 1) << 16;
  code.push(bits(5, 6, 7), bits(2, 3, 4), (s & 1) << 8 | (s >> 1 & 1) << 16, 0);
  return [[COMMAND.l, CODES, code], [COMMAND.l, NO_EDGE, [0, NO_POINT, 0x7FFFFF, 0, 0, 0, 0, 0, 0x800000, 0]],
    [COMMAND.x, RAMPS, ramps(g8)]];
}
/* the 64 ramps for the scan: as places in CODES, the last one twice, and where the ramp is in RAW */
function ramps(g8) {
  const out = [];
  for (let r = 0; r < 64; r += 1) {
    for (let i = 0; i <= 16; i += 1) { out.push(CODES + 2 * g8(0xC191C - 16 + 16 * r + Math.min(i, 15))); }
    out.push(RAW + 128 - 16 + 16 * r);
  }
  return out;
}

/** a mesh as the DSP has it, for a place; u8: a byte at an address; a line's width is [EB144] times as large
 * DOS: 0x1D61B for what does not depend on where it is; record: flight.md#mesh */
export function compile(u8, m, to) {
  const u16 = o => u8(o) | u8(o + 1) << 8, i16 = o => s16(u16(o)), i32 = o => u16(o) | i16(o + 2) << 16;
  const X = [], Y = [], kind = u8(m), nv = u8(m + 2), ne = u8(m + 3);
  const take = n => { const a = X.length; for (; n; n -= 1) { X.push(0); Y.push(0); } return a + to; };
  const put = (a, x, y) => { X[a - to] = x; Y[a - to] = y; };
  const vertex = v => VERTICES + 4 * v, edge = e => EDGES + 4 * e;
  if (nv > 84 || ne > 113) { throw Error("a mesh of " + nv + " points and " + ne + " edges"); }
  if (kind === 0x41) {
    const M = take(2), S = take(2 * ne), V = take(3 * nv);
    let o = m + 4;
    if (!ne) { throw Error("no lines"); }
    put(M, nv, V); put(M + 1, ne, 0);
    for (let i = 0; i < 3 * nv; i += 1, o += 2) { put(V + i, i16(o), 0); }
    for (let k = 0; k < ne; k += 1, o += 5) {
      put(S + 2 * k, vertex(u8(o + 2)), vertex(u8(o + 3)));
      put(S + 2 * k + 1, u16(o) << BIG, FLAT | CODES + 2 * u8(o + 4));
    }
    return [X, Y];
  }
  const nf = u8(m + 4), M = take(7), V = take(3 * nv), box = m + 5 + nf;
  let o = box + 12, n = o + 6 * nv;
  for (let i = 0; i < 3 * nv; i += 1, o += 2, n += 2) {
    let v = u16(o);
    v = (v & 0xFF00) === 0x7F00 && u8(m + 1) ? X[V - to + i - 3 * ((v & 0xFE) >> 1)] : s16(v);
    put(V + i, v, i16(n) * 256);
  }
  for (let i = 0; i < 3; i += 1) { put(M + 4 + i, i16(box + 2 * i), i16(box + 6 + 2 * i)); }
  const F = take(6 * nf), list = [];
  let end = n + 8 * nf;
  for (let i = 0; i < nf; i += 1, n += 8) {
    let p = n + i16(n + 6), L;
    const flags = u8(p), count = flags & 63;
    p += 1;
    if (count === 2) {
      L = take(2);
      put(L, vertex(u8(p + 2)), edge(u8(p + 4)));
      put(L + 1, vertex(u8(p + 3)), u16(p) << BIG);
      p += 7;
    } else {
      L = take(count + 2);
      for (let j = 0; j < count; j += 1) { put(L + j, vertex(u8(p + 2 * j)), edge(u8(p + 2 * j + 1))); }
      put(L + count, vertex(u8(p + 2 * count)), 0);
      put(L + count + 1, vertex(u8(p + 2 * count + 2)), 0);
      p += 2 * count + 3;
    }
    end = Math.max(end, p);
    list.push(L);
    put(F + 6 * i, i16(n) * 256, 0);
    put(F + 6 * i + 1, i16(n + 2) * 256, u8(m + 5 + i));
    put(F + 6 * i + 2, i16(n + 4) * 256, flags >> 7 | (flags >> 6 & 1) << 1 | (flags === 0xC2) << 3 | i << 16);
    put(F + 6 * i + 3, vertex(u8(n + i16(n + 6) + 3)), L);
    put(F + 6 * i + 4, 0, count);
  }
  const tree = kind >= 0x82, face = a => F + 6 * u8(a);
  if (tree) {
    (function node(t, deep) {
      if (deep > 60) { throw Error("tree"); }
      const link = i16(t + 1), a = face(t);
      put(a + 5, link > 3 || link < 0 ? face(t + 3) : 0, link > 0 ? face(t + link) : 0);
      if (link > 3 || link < 0) { node(t + 3, deep + 1); }
      if (link > 0) { node(t + link, deep + 1); }
    }(end, 0));
  }
  o = tree ? end + 3 * nf : end;
  const marks = Math.max(i16(o), 0);
  put(M, nv, V); put(M + 1, ne, 0x218 + 2 * nf + 4 * ne); put(M + 2, nf, F); put(M + 3, tree ? face(end) : 0, marks);
  o += 2;
  for (let k = 0; k < marks; k += 1, o += 3) {
    const i = u8(o), z = o + i16(o + 1), shapes = u8(z), K = take(1 + shapes);
    let p = z + 1 + shapes;
    Y[F + 6 * i - to] = K;
    put(K, 0, shapes);
    for (let j = 0; j < shapes; j += 1) { put(K + 1 + j, u8(z + 1 + j), 0); }
    for (let j = 0; j < shapes; j += 1) {
      let seen = 0x7FFFFF, w;
      if (u8(p) === 0xFF) { seen = Math.min(seen, i32(p + 1)); p += 5; }
      w = u8(p);
      p += 1;
      const count = w > 16 ? 2 : w, S = take(2 + 2 * count);
      put(S, seen, count);
      put(S + 1, w > 16 ? w - 16 << BIG : 0, 0);
      for (let c = 0; c < count; c += 1, p += 3) {
        if (u8(p + 1) > 31 || u8(p + 2) > 31) { throw Error("mark"); }
        put(S + 2 + 2 * c, list[i] + (u8(p) >> 1), u8(p + 1) << 18);
        put(S + 3 + 2 * c, u8(p + 2) << 18, 0);
      }
    }
  }
  return [X, Y];
}
/** the words for a recording's pictures, and what has to come back */
export class Scene {
  constructor(g8) {
    this.g8 = g8; this.words = []; this.asked = []; this.raw = null; this.kept = new Map(); this.stay = 0; this.since = 0;
  }
  /* a command; at times whether the DSP has come so far */
  send(...words) { this.on(PING, words); }
  on(ping, words) {
    if (this.since + words.length > 900) { this.words.push(ping); this.since = 0; }
    this.words.push(...words);
    this.since += words.length;
  }
  load(command, at, words) {
    for (let i = 0; i < words.length;) {
      const n = Math.min(words.length - i, 512), pairs = command === COMMAND.l;
      this.send(command, pairs ? n / 2 : n, at, ...words.slice(i, i + n));
      i += n;
      at += pairs ? n / 2 : n;
    }
  }
  /* the ramps' bytes and what is added to a colour, which change with the object's squadron */
  colours(marked) {
    return [Array.from({ length: 1280 }, (_, i) => this.g8(0xC191C - 128 + i)), Array.from({ length: 64 }, (_, i) => this.g8(0xC1C50 + i)),
      Array.from({ length: 64 }, (_, c) => this.g8(0xC1C13 + this.g8(0xC1BEB + c) + 3 * marked))];
  }
  colour([now, more, chosen]) {
    for (const [at, a, b] of [[RAW, now, this.raw], [MORE, more, this.more], [CHOSEN, chosen, this.chosen]]) {
      let lo = 0, hi = a.length;
      if (b) { while (lo < hi && a[lo] === b[lo]) { lo += 1; } while (hi > lo && a[hi - 1] === b[hi - 1]) { hi -= 1; } }
      if (lo < hi) { this.load(COMMAND.x, at + lo, a.slice(lo, hi)); }
    }
    this.raw = now; this.more = more; this.chosen = chosen;
  }
  begin(W, H, cy, aspect, outline) {
    const g8 = this.g8, gap = g8(0xEBF1E);
    this.W = W; this.H = H;
    if (!this.top) { for (const [c, at, w] of tables(this.g8)) { this.load(c, at, w); } }
    const key = outline.flat().join() + "," + [W, H, cy, aspect];
    if (this.outline !== key) {                               // another cockpit
      const pairs = [], at = [];                              // covered up to, then open up to
      let was = "", from = 0;
      for (const [first, ...ends] of outline) {
        const l = first === 1 ? [0, ...ends] : ends;
        if (l.length & 1) { l.push(0); }
        if (l.join() !== was) { was = l.join(); from = pairs.length / 2; pairs.push(...l); }
        at.push(from);
      }
      if (SOUND) {                                            // a pair is a word; a line's are all in X or all in Y
        const words = pairs.length / 2, ends = [...new Set(at), words], half = ends.find(a => 2 * a >= words);
        const long = new Map(ends.slice(1).map((a, i) => [ends[i], a - ends[i]])), size = Math.max(half, words - half), packed = [];
        const word = i => pairs[2 * i] << 12 | pairs[2 * i + 1];
        if (Math.max(...long.values()) > 84) { throw Error("a line has too many stretches"); }
        for (let i = 0; i < size; i += 1) { packed.push(i < half ? word(i) : 0, half + i < words ? word(half + i) : 0); }
        this.top = TOP - size;
        this.load(COMMAND.l, this.top, packed);
        this.load(COMMAND.y, OUT_ROWS, at.map(a => long.get(a) << 16 | (a < half ? a : 0x800000 | a - half) + this.top));
      } else {
        this.top = TOP - pairs.length / 2;
        this.load(COMMAND.l, this.top, pairs);
        this.load(COMMAND.y, OUT_ROWS, at.map(a => a + this.top));
      }
      this.load(COMMAND.x, C_W, [W, H]);
      this.load(COMMAND.x, V_CX, [W >> 1, cy, aspect ? -aspect * 128 : -0x800000]);
      this.outline = key; this.kept.clear(); this.stay = 0;
    }
    /* what the picture before leaves: a recording skips some */
    this.load(COMMAND.x, GAP, [gap && EDGES + 4 * gap, g8(0xD4055) ? 1 : 0, g8(0xD404E)]);
    this.object = null; this.lamps = ""; this.later = [];
  }
  /* all of it; edges: the first line and how many, of each; rest: the surfaces' memory: flight.s knows from the picture
   * before how much that is.  If there is not enough for all lines they are made in parts. */
  scan(edges, rest) {
    const room = this.top - ARENA - SLOT + SECOND, now = this.colours(0);   // the ramps are read while the picture is made: as they are then
    const most = parts => Math.max(...Array.from({ length: parts }, (_, k) => {
      const a = Math.floor(this.H * k / parts), b = Math.floor(this.H * (k + 1) / parts);
      return edges.reduce((n, [top, lines]) => n + Math.max(0, Math.min(top + lines, b) - Math.max(top, a) + 5), rest);
    }));
    let parts = PARTS;
    while (most(parts) + 64 > room && parts < 40) { parts += 1; }
    const need = most(parts);
    this.most = Math.min(Math.max(0, room - need - SPARE), this.top - ARENA - SLOT - 500);   // at least the stars' place
    if (this.stay > this.most) { this.kept.clear(); this.stay = 0; }
    this.slot = this.top - this.most - SLOT;
    for (let k = 0; k < parts; k += 1) {
      this.first = Math.floor(this.H * k / parts); this.end = Math.floor(this.H * (k + 1) / parts);
      this.send(COMMAND.picture, this.slot, this.first, this.end);
      for (const f of this.later) { f(); }
      if (this.raw) { this.colour([now[0], this.more, this.chosen]); }
      this.send(COMMAND.scan);
      this.since = 0;
      this.words.push([5, this.frame, this.W, this.first, this.end]);
    }
  }
  /* one mesh; s: what it is drawn with, changed afterwards */
  mesh(u8, m, name, s) {
    const colours = this.colours(s.marked), now = structuredClone(s);
    this.later.push(() => this.draw(u8, m, name, now, colours));
  }
  draw(u8, m, name, s, colours) {
    this.colour(colours);
    const o = [...s.axes.flat().map(v => v * 256), ...s.light.map(v => v * 256), ...s.place,
      ...[0, 1, 2].flatMap(k => [s.rows[0][k], -s.rows[1][k], s.rows[2][k]].map(v => v * (s.far ? 16 : 4))),
      ...s.world.map(v => (v >> 5) * 256), s.object, s.radius, (s.far ? 1 : 0) | 2], key = o.join();
    if (this.object !== key) { this.send(COMMAND.object, ...o); this.object = key; }
    const l = s.lamps.flatMap(v => [v.x, v.y, v.z, v.power]);
    if (this.lamps !== l.join()) { this.send(COMMAND.lamps, l.length / 4, ...l); this.lamps = l.join(); }
    let at = this.kept.get(m);
    if (at === undefined) {
      const size = compile(u8, m, 0)[0].length;
      if (this.stay + size <= this.most) { this.stay += size; at = this.top - this.stay; this.kept.set(m, at); }
      else { at = this.slot; if (size > SLOT) { throw Error("a mesh of " + size); } }
      const [X, Y] = compile(u8, m, at);
      this.load(COMMAND.l, at, X.flatMap((x, i) => [x, Y[i]]));
    }
    if (u8(m) === 0x41) { this.send(COMMAND.strokes, at); }
    else { this.send(COMMAND.mesh, at, name, ((s.marks ? 1 : 0) | (s.target ? 2 : 0)) << 16); }
  }
  flat(object, x, y, z, top, rows) {
    this.later.push(() => {
      const a = Math.max(top, this.first), part = rows.slice(a - top, Math.max(this.end, a) - top);
      this.send(COMMAND.flat, object, x * 256, y * 256, z * 256, 0, a, part.length);
      for (const r of part) { this.on(PING_LINE, [r.length / 2, ...r.map(v => v * 256)]); }
    });
  }
  posts(object, colour, list) { this.later.push(() => this.send(COMMAND.posts, object, 0, 0, 0, 0, FLAT | CODES + 2 * colour, list.length, ...list.flat())); }
  /* all that there is for the DSP since the last time, as it stands in the file */
  take() {
    const out = [];
    for (let i = 0; i < this.words.length;) {
      if (this.words[i] >= PING) { out.push(this.words[i] === PING ? 4 : 6); i += 1; continue; }
      if (Array.isArray(this.words[i])) { out.push(...this.words[i]); i += 1; continue; }
      let n = i;
      while (n < this.words.length && !(this.words[n] >= PING) && !Array.isArray(this.words[n])) { n += 1; }
      out.push(1, n - i);
      for (; i < n; i += 1) { out.push(this.words[i] & 0xFFFFFF); }
    }
    this.words = [];
    return out;
  }
}

/* the reference, with what it does told to S */
function instrumented() {
  let src = readFileSync(join(root, "browser/tie-flight.js"), "utf8").replace(/\r\n/g, "\n");
  const rep = (a, b) => { const c = src.split(a).length - 1; if (c !== 1) { throw new Error(c + " times: " + a); } src = src.replace(a, () => b); };
  rep("      log(\"visible\", surfaceOf, shows, sides);\n", "      S.faces += shows;\n");
  rep("      records.push(r);\n", "      records.push(r); r.top = y;\n");
  rep("      n = u8(p); left = n;\n", "      n = u8(p); left = n; S.shapes += n + 3;\n");
  rep("      ox = x; oy = y; oz = z;\n", `      ox = x; oy = y; oz = z;
      S.mesh(memory, data, m, surface, { axes: [MX, MY, MZ], light: L, place: [x, y, z], rows: [R0, R1, R2], far: surfaceOf >= 0x5000,
        world: [wx, wy, wz], object: surfaceOf, radius: radius, lamps: lights, marked: marked, marks: marksOn, target: surfaceOf === target });\n`);
  rep("      sky();\n      for (i = 0; i < 0x78", "      S.begin(memory, data, W, H, CY + RISE, ASPECT);\n      sky();\n      for (i = 0; i < 0x78");
  rep("      n = low - topmost;\n", "      n = low - topmost; var spans = [];\n");
  rep("        rowAt = BACK + (topmost + k) * W; x = left;\n        skip(); put32(r1.p + 8 * k, x << 8);\n        use(); put32(r2.p + 8 * k, x << 8);\n",
    "        rowAt = BACK + (topmost + k) * W; x = left;\n        skip(); put32(r1.p + 8 * k, x << 8); spans[k] = [x];\n        use(); put32(r2.p + 8 * k, x << 8); spans[k].push(x);\n");
  rep(`          put32(record(topmost + k, 1).p, x << 8);
          use();
          put32(record(topmost + k, 1).p, x << 8);\n`, `          put32(record(topmost + k, 1).p, x << 8); spans[k].push(x);
          use();
          put32(record(topmost + k, 1).p, x << 8); spans[k].push(x);\n`);
  rep("      if (single < 0x6F) { single += 1; }\n", "      S.flat(surfaceOf, wx >> 5, wy >> 5, wz >> 5, topmost, spans);\n      if (single < 0x6F) { single += 1; }\n");
  rep("      function post(axis, line, lines) { if (lines > 0) { upright(line, lines, axis, 0); } }\n",
    "      var posts = [];\n      function post(axis, line, lines) { if (lines > 0) { posts.push([axis, line, lines]); upright(line, lines, axis, 0); } }\n");
  rep("        if (x + w + 1 <= W) { post(x + w + 1, Math.max(y1, 0), n); }\n      }\n", "        if (x + w + 1 <= W) { post(x + w + 1, Math.max(y1, 0), n); }\n      }\n      S.posts(0x200, c, posts);\n");
  rep("        return byPlane(p, a, q, b) === a ? a : b;\n", `        k = byPlane(p, a, q, b) === a ? a : b;
        S.question(a, u8(p + 0x217 + 2 * openFace[a]), b, u8(q + 0x217 + 2 * openFace[b]), k === a ? 0 : 1);
        return k;\n`);
  rep("      out = SCREEN + row;\n", "      out = SCREEN + row; S.run(y, from, to, current >= 0x80 ? singleColour[current - 0x80] : current, out);\n");
  rep("      from = to;\n    }\n\n    /* DOS: 0x633DC", "      S.painted(y, out, k); from = to;\n    }\n\n    /* DOS: 0x633DC");
  rep("        from = to;\n        return;\n", "        S.painted(y, out); from = to;\n        return;\n");
  rep("      scan();\n      put8(0xC5504 + data, 0xFB);", "      S.scan(records.map(r => [r.top, r.count]), 9 * surface + 9 * single + S.faces + S.shapes);\n      scan();\n      put8(0xC5504 + data, 0xFB);");
  vm.runInThisContext(src, "tie-flight.js");
}

if (!isMainThread) {
  const memory = new Uint8Array(0x1C00000), S = globalThis.S = {};
  instrumented();
  let scene, seen, run, W, H;
  Object.assign(S, {
    begin(m, data, w, h, cy, aspect) {
      const g16 = a => m[a + data] | m[a + data + 1] << 8, outline = [];
      let q = g16(0xEAC64) + (g16(0xEAC66) << 16) + g16(0xCDDE6);
      W = w; H = h;
      for (let y = 0; y < h; y += 1) {
        const l = [m[q++] & 0x80 ? 0xFFFFFF : 1];
        for (let e = 0; e < w;) {
          let a = m[q++];
          if (!a) { a = m[q++]; if (!a) { a = m[q++] + 0x100; } a += 0xFF; }
          e += a;
          l.push(Math.min(e, w));                              // some end one further, on the next line, which paints over it: DOS not always, flight.md#outline
        }
        outline.push(l);
      }
      seen = new Uint16Array(w * h).fill(256);
      scene.asked = [];
      S.faces = S.shapes = 0;
      scene.begin(w, h, cy, aspect, outline);
    },
    mesh(m, data, at, name, s) { if ([0x41, 0x81, 0x83].includes(m[at])) { scene.mesh(a => m[a], at, name, s); } },
    flat(...a) { scene.flat(...a); },
    posts(...a) { scene.posts(...a); },
    question(a, fa, b, fb, answer) { scene.asked.push(0x800000 | a << 8 | fa, b << 8 | fb, answer); },
    scan(edges, rest) { scene.scan(edges, rest); },
    run(y, from, to, c) { run = [from, to, c]; seen.fill(256, y * W + from, y * W + to); },
    painted(y, out) { if (run[2]) { for (let x = run[0]; x < Math.min(run[1], W); x += 1) { seen[y * W + x] = memory[out + x]; } } },
  });
  parentPort.on("message", ({ out, name }) => {
    const read = end => readFileSync(join(recordings, name + end)), head = JSON.parse(read(".json")), mem = read(".mem"), parts = [];
    let pictures = 0, skipped = 0;
    scene = new Scene(a => memory[a + head.data]);
    for (const shot of head.memory) {
      if (shot.frame >= head.frames.length) { skipped += 1; continue; }
      shot.pages.forEach(([at, n], i) => memory.set(inflateSync(mem.subarray(at, at + n)), i * 0x10000));
      scene.frame = shot.frame;
      new globalThis.TIEFlight.Flight(memory, head.data, () => {}).draw();
      const runs = [];
      for (let i = 0; i < seen.length;) { let n = 1; while (n < 65535 && seen[i + n] === seen[i]) { n += 1; } runs.push(seen[i] | n << 16); i += n; }
      parts.push(new Int32Array([3, scene.asked.length / 3, ...scene.asked, ...scene.take(), 2, shot.frame, W, H, ...runs]));
      pictures += 1;
    }
    writeFileSync(join(out, name + ".bin"), Buffer.concat(parts.map(p => Buffer.from(p.buffer))));
    parentPort.postMessage({ name, pictures, skipped });
  });
} else if (process.argv[1] === file) {
  const [out, ...only] = process.argv.slice(2), names = only.length ? only : readdirSync(recordings).filter(f => f.endsWith(".mem")).map(f => f.slice(0, -4));
  let pictures = 0;
  mkdirSync(out, { recursive: true });
  await Promise.all(Array.from({ length: Math.min(names.length, Math.max(1, availableParallelism() >> 1)) }, () => new Promise((done, fail) => {
    const w = new Worker(file), next = () => { const name = names.shift(); if (name) { w.postMessage({ out, name }); } else { w.terminate(); done(); } };
    w.on("message", r => { pictures += r.pictures; next(); });
    w.on("error", fail);
    next();
  })));
  console.log(pictures + " pictures");
}
