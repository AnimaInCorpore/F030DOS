/*
 * What the flight's DSP program (src/target/falcon/flight/flight.asm) gets from the
 * 68030, made here from the recordings of work/dos_flight.py, and what its picture
 * has to be.
 *
 *     node work/flight16_dsp.mjs RECORDING FILE [FROM [TO]]     for work/flight16_dsp.py
 *     FLIGHT_FALCON=test (or real) node ...                   for work/falcon_flight16.py
 *
 * browser/tie-flight.js draws each frame that has its own memory, and is
 * listened to on the way: every mesh, line, picture and post in its order, the
 * outline and the borders before the scan, each run after it.  `compile` says what a
 * mesh is for the DSP, `Host` what is sent and when.  A picture that has no lines in
 * the window gets two edges without lines from the original, whose places are those of
 * the edges after it: they show space where there is space and move the borders.
 * Here it is left out, and such a frame is marked.  Target artefact: no DOS
 * counterpart; the places in memory are those of flight.asm.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { inflateSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), ".."), dir = join(root, "build/dos/flight");

/* the program's own numbers: NAME equ value, as far as they are numbers or sums of them */
export const AT = {};
const text = readFileSync(join(root, "src/target/falcon/flight/flight.asm"), "ascii");
for (const [, name, value] of text.matchAll(/^([A-Z]\w*)\s+equ\s+([^\s;]+)/gm)) {
  const v = value.replace(/\$([0-9a-f]+)/gi, (_, h) => String(parseInt(h, 16))).replace(/[A-Z]\w*/g, n => AT[n]);
  AT[name] = Function(`return ${v}`)();
}
const COMMANDS = "frame new_object new_part mesh lines picture posts explosions scan stars".split(" ");
const s16 = v => v << 16 >> 16;

/* DOS: 0x1D4F0, 0x1D61B; record: flight.md#mesh.  A mesh at m as the DSP has it from
 * address `base` on: [X, Y].  far: its places are four times as fine. */
export function compile(memory, m, far, base) {
  const u8 = o => memory[o], u16 = o => memory[o] | memory[o + 1] << 8, i16 = o => s16(u16(o)), i32 = o => u16(o) | i16(o + 2) << 16;
  const X = [], Y = [], much = far ? 4 : 1, kind = u8(m), nv = u8(m + 2), ne = u8(m + 3);
  const { VERTICES, V_SIZE, EDGES, E_SIZE, TABLE, F_SIZE, RAW } = AT;
  const vertex = v => { if (v >= nv) { throw Error("vertex"); } return VERTICES + V_SIZE * v; };
  const edge = e => { if (e >= ne) { throw Error("edge"); } return EDGES + E_SIZE * e; };
  function take(n) { const a = X.length; for (; n; n -= 1) { X.push(0); Y.push(0); } return a + base; }
  function put(a, x, y) { X[a - base] = x; Y[a - base] = y; }
  function vertices(o, n) {
    const V = take(3 * nv);
    for (let i = 0; i < 3 * nv; i += 1) {
      let k = i, v = u16(o + 2 * k);
      while (u8(m + 1) && kind >= 0x80 && (v & 0xFF00) === 0x7F00) { k -= 3 * ((v & 0xFE) >> 1); v = u16(o + 2 * k); }
      put(V + i, s16(v) * much, n ? i16(n + 2 * i) * 256 : 0);
    }
    return V;
  }
  if (kind === 0x40 || kind === 0x41) {
    const M = take(2), V = vertices(m + 4, 0), n = ne || 0x10000, L = take(2 * n);
    if (nv > 110) { throw Error("size"); }
    put(M, nv, V); put(M + 1, n, L);
    for (let i = 0, p = m + 4 + 6 * nv; i < n; i += 1, p += 5) {
      put(L + 2 * i, vertex(u8(p + 2)), vertex(u8(p + 3)));
      put(L + 2 * i + 1, u16(p), u8(p + 4));
    }
    return [X, Y];
  }
  if (kind !== 0x81 && kind !== 0x83) { throw Error("kind " + kind.toString(16)); }
  const nf = u8(m + 4), M = take(7), box = m + 5 + nf, V = vertices(box + 12, box + 12 + 6 * nv), F = take(F_SIZE * nf);
  if (nv > 110 || ne > 127 || !ne || !nv || !nf || nf > 255) { throw Error("size"); }
  const from = box + 12 + 12 * nv, list = [];
  let end = from + 8 * nf;
  for (let i = 0; i < nf; i += 1) {
    const n = from + 8 * i, c = u8(m + 5 + i);
    let p = n + i16(n + 6), L;
    const flags = u8(p), count = flags & 63, f = F + F_SIZE * i, first = vertex(u8(p + 3));
    if (count < 2) { throw Error("face"); }
    p += 1;
    if (count === 2) {
      L = take(2);
      put(L, vertex(u8(p + 2)), edge(u8(p + 4)));
      put(L + 1, vertex(u8(p + 3)), u16(p));
      p += 7;
    } else {
      L = take(count + 2);
      for (let j = 0; j < count; j += 1) { put(L + j, vertex(u8(p + 2 * j)), edge(u8(p + 2 * j + 1))); }
      put(L + count, vertex(u8(p + 2 * count)), 0);
      put(L + count + 1, u8(p + 2 * count + 2) < nv ? vertex(u8(p + 2 * count + 2)) : 0, 0);
      p += 2 * count + 3;
    }
    end = p;
    list.push(L);
    put(f, i16(n) * 256, 0);
    put(f + 1, i16(n + 2) * 256, TABLE + (c & 63));
    put(f + 2, i16(n + 4) * 256, (flags >> 7) << AT.B_BACK | (flags >> 6 & 1) << AT.B_SMOOTH | (c >> 7) << AT.B_FLAT |
      (flags === 0xC2) << AT.B_SIGNED | i << 8);
    put(f + 3, first, L);
    put(f + 4, 0, count);
  }
  if (kind === 0x83) {
    const seen = new Set();
    for (let i = 0, t = end; i < nf; i += 1, t += 3) {
      const link = i16(t + 1), face = d => F + F_SIZE * u8(t + d);
      if (u8(t) >= nf || link > 3 * (nf - 1 - i) || link > 0 && link % 3 || u16(t + 1) > 3 && i === nf - 1) { throw Error("tree"); }
      seen.add(u8(t));
      put(face(0) + 5, u16(t + 1) > 3 ? face(3) : 0, link > 0 ? face(link) : 0);
    }
    if (seen.size !== nf) { throw Error("tree"); }
  }
  put(M, nv, V); put(M + 1, ne, 0); put(M + 2, nf, F); put(M + 3, kind === 0x83 ? F + F_SIZE * u8(end) : 0, 0);
  for (let k = 0; k < 3; k += 1) { put(M + 4 + k, i16(box + 2 * k) * much, i16(box + 6 + 2 * k) * much); }
  const mark = kind === 0x83 ? end + 3 * nf : end;
  for (let k = 0, o = mark + 2; k < i16(mark); k += 1, o += 3) {
    const i = u8(o), z = o + i16(o + 1), shapes = u8(z), K = take(1 + 2 * shapes);
    let p = z + 1 + shapes;
    if (i >= nf || !shapes) { throw Error("mark"); }
    Y[F + F_SIZE * i - base] = K;
    put(K, 0, shapes);
    for (let j = 0; j < shapes; j += 1) {
      const c = u8(z + 1 + j);
      put(K + 1 + 2 * j, TABLE + (c & 63), RAW + 15 + 16 * (c & 63));
      put(K + 2 + 2 * j, c >> 6, c & 0xC0);
    }
    for (let j = 0; j < shapes; j += 1) {
      let seen = 0x7FFFFF, w;
      if (u8(p) === 0xFF) { seen = Math.min(seen, i32(p + 1)); p += 5; }
      w = u8(p);
      p += 1;
      const count = w > 16 ? 2 : w, S = take(2 + 2 * count);
      put(S, seen, count);
      put(S + 1, w > 16 ? w - 16 : 0, 0);
      if (count > 17) { throw Error("mark"); }
      for (let c = 0; c < count; c += 1, p += 3) {
        if (u8(p + 1) > 31 || u8(p + 2) > 31) { throw Error("mark"); }
        put(S + 2 + 2 * c, list[i] + (u8(p) >> 1), u8(p + 1) << 18);
        put(S + 3 + 2 * c, u8(p + 2) << 18, 0);
      }
    }
  }
  return [X, Y];
}

/* DOS: 0x62A72; record: flight.md#outline.  The cockpit's outline at `mask` as the DSP has it: where each stretch of a line ends */
export function stretches(memory, mask, W, H) {
  const ends = [];
  for (let y = 0; y < H; y += 1) {
    let covered = memory[mask++] >= 0x80 ? 0x400000 : 0, x = 0;
    while (x < W) {
      let a = memory[mask++];
      if (!a) { a = memory[mask++]; if (!a) { a = memory[mask++] + 0x100; } a += 0xFF; }
      x += a;
      ends.push(covered + Math.min(x, W));
      covered = 0;
    }
  }
  return ends;
}

/* The 68030's side: what the DSP has already, and what it has to get.  `flat` is
 * the 16-bit colour of a byte, `ramp` that of half a shade. */
export class Host {
  constructor(memory, data, send, flat, ramp) {
    Object.assign(this, { memory, data, send, flat, meshes: new Map(), places: [], frame: 0, now: "", part: "" });
    this.table = new Array(64); this.marked = new Array(64); this.raw = new Array(1024);
    this.words = { mesh: 0, moved: 0, object: 0, table: 0, picture: 0 };
    const g8 = a => memory[a + data], ramps = [], colours = [];
    for (let r = 0; r < 64; r += 1) { for (let i = 0; i < 32; i += 1) { ramps.push(ramp(r, i)); } }
    for (let c = 0; c < 256; c += 1) { colours.push(c < 64 ? 0x800000 + AT.RAMPS + 32 * c : flat(c)); }
    this.load(1, AT.RAMPS, ramps);
    this.load(0, AT.COLOURS, colours);
    this.load(0, AT.SPACE, [0, 0, 0, 0, 0, 0, 0]);
    this.load(1, AT.SPACE, [0, flat(g8(0xC5504)), 0, 0, 0, 0, 0]);
  }
  load(space, at, words) { this.send([words.length, space, at, ...words]); }
  command(name, ...words) { this.send([0x800000 + COMMANDS.indexOf(name), ...words]); }
  /* only what is not there yet */
  differ(space, at, had, words) {
    for (let i = 0; i < words.length; i += 1) {
      if (had[i] === words[i]) { continue; }
      let n = i + 1, same = 0;
      for (let k = n; k < words.length && same < 4; k += 1) { if (had[k] === words[k]) { same += 1; } else { same = 0; n = k + 1; } }
      this.load(space, at + i, words.slice(i, n));
      this.words.table += n - i + 3;
      for (; i < n; i += 1) { had[i] = words[i]; }
    }
  }
  /* DOS: 0x1D480, 0x1E7E4; record: flight.md#colours, #light */
  colours(target, marked) {
    const g8 = a => this.memory[a + this.data], T2 = i => g8(0xC1C13 + g8(0xC1BEB + i) + 3 * marked), table = [];
    for (let i = 0; i < 64; i += 1) { const c = i + g8(0xC1C50 + i) & 63; table.push(target ? T2(c) : c); }
    this.differ(0, AT.TABLE, this.table, table);
    if (target) { this.differ(0, AT.MARKED, this.marked, table.map((_, i) => T2(i))); }
    this.differ(0, AT.RAW, this.raw, [...this.memory.subarray(0xC190C + this.data, 0xC190C + this.data + 1024)]);
  }
  /* A frame begins; `records` edges get their room, meshes have what is above it. */
  begin(height, records) {
    this.now = this.part = "";
    this.frame += 1;
    this.limit = AT.RECORDS + AT.R_SIZE * Math.min(640, records);
    this.pass = this.limit;
    this.places = this.places.filter(o => o.at >= this.limit);
    this.command("frame", height, this.limit);
  }
  /* A mesh stays where it is as long as it is wanted in each frame.  A new one goes to the first place from above where
   * nothing is wanted; but room for the largest one is left over the edges, and what has no place there goes
   * through this room, one after the other. */
  mesh(m, far) {
    const key = m * 2 + far;
    let has = this.meshes.get(key);
    if (!has) {
      has = { n: compile(this.memory, m, far, 0)[0].length, at: 0, words: null, frame: 0 };
      this.meshes.set(key, has);
      this.largest = Math.max(this.largest ?? 0, has.n);
    }
    if (!this.places.includes(has)) {
      const kept = this.places.filter(o => o.frame >= this.frame - 1).sort((a, b) => b.at - a.at), over = this.limit + this.largest;
      let at = AT.MODEL_END - has.n;
      for (const o of kept) { if (o.at >= at + has.n) { continue; } if (o.at + o.n <= at) { break; } at = o.at - has.n; }
      if (at < over) {
        const end = Math.min(AT.MODEL_END, ...kept.filter(o => o.at >= over).map(o => o.at));
        if (this.pass + has.n > end) { this.pass = this.limit; }
        at = this.pass;
        this.pass += has.n;
        if (this.pass > AT.MODEL_END) { throw Error("a mesh that is too large"); }
      }
      this.places = this.places.filter(o => o.at >= at + has.n || o.at + o.n <= at);
      this.places.push(has);
      if (has.at !== at) { has.at = at; has.words = compile(this.memory, m, far, at); this.words.moved += has.n; }
      this.load(0, at, has.words[0]);
      this.load(1, at, has.words[1]);
      this.words.mesh += 2 * has.n + 6;
    }
    has.frame = this.frame;
    return has.at;
  }
  /* DOS: 0x265F8, 0x57518; record: flight.md#rotation, #objects */
  object(s) {
    const big = v => v.map(x => x * 256), axes = [...big([...s.MX, ...s.MY, ...s.MZ, ...s.L]), s.px, s.py, s.pz];
    const world = [0, 1, 2].flatMap(k => [s.R0[k] * 4, -s.R1[k] * 4, s.R2[k] * 4]);
    const more = [...world, ...[s.wx, s.wy, s.wz].map(v => s16(v >> 5) * 256), s.surfaceOf, s.radius];
    const lit = s.lights.flatMap(l => [l.x, l.y, l.z, l.power]), now = [...more, ...lit].join();
    if (this.now !== now) {
      this.command("new_object", ...axes, ...more);
      this.now = now;
      this.words.object += 1 + axes.length + more.length;
      if (lit.length) {
        this.command("explosions", lit.length / 4, ...lit);
        this.words.object += 2 + lit.length;
      }
    } else if (this.part !== axes.join()) {
      this.command("new_part", ...axes);
      this.words.object += 1 + axes.length;
    }
    this.part = axes.join();
  }
}

/* the reference with its ears open: [what is there, what it becomes] */
const EARS = [
  ["      tree = kind >= 0x82;\n", "      T.mesh(m, state()); tree = kind >= 0x82;\n"],
  ["    function strokes(m) {\n", "    function strokes(m) {\n      T.lines(m, state());\n"],
  ["    function mesh(m, x, y, z) {\n", `    function state() { return { MX: MX, MY: MY, MZ: MZ, L: L, px: ox, py: oy, pz: oz, R0: R0, R1: R1, R2: R2, wx: wx, wy: wy, wz: wz,
      surfaceOf: surfaceOf, component: component, radius: radius, lights: lights, target: surfaceOf === target, marked: marked, marksOn: marksOn }; }
    function mesh(m, x, y, z) {\n`],
  ["      if (single < 0x6F) { single += 1; }\n    }\n\n    /* DOS: 0x107D4", `      T.picture(topmost, n, surfaceOf, wx, wy, wz, records.slice(T.first).map(function (r) {
        var v = [], k; for (k = 0; k < r.count; k += 1) { v.push(i32(r.p + 8 * k)); } return [topmost, r, v]; }), rows);
      if (single < 0x6F) { single += 1; }\n    }\n\n    /* DOS: 0x107D4`],
  ["      r1 = record(topmost, n); r2 = record(topmost, n);", "      T.first = records.length; r1 = record(topmost, n); r2 = record(topmost, n);"],
  ["          put32(record(topmost + k, 1).p, x << 8);\n          use();\n          put32(record(topmost + k, 1).p, x << 8);\n",
    "          T.more(topmost + k, x); put32(record(topmost + k, 1).p, x << 8);\n          use();\n          T.more(topmost + k, x); put32(record(topmost + k, 1).p, x << 8);\n"],
  ["      function post(axis, line, lines) { if (lines > 0) {", "      T.frame(c);\n      function post(axis, line, lines) { if (lines > 0) { T.post(axis, line, lines);"],
  ["      var LEFT = g32(0xCDDF0), RIGHT = g32(0xCDDF4), r, x, done, k;\n", "      var LEFT = g32(0xCDDF0), RIGHT = g32(0xCDDF4), r, x, done, k;\n      T.scan(LEFT, RIGHT, POOL + g16(0xCDDE6), RISE, W, H, rows, i32);\n"],
  ["      pictures();\n      scan();\n", "      pictures();\n      scan();\n      T.scanned(g32(0xCDDF0), g32(0xCDDF4));\n"],
  ["        return byPlane(p, a, q, b) === a ? a : b;\n",
    "        c = byPlane(p, a, q, b) === a ? a : b;\n        T.plane([p, a, q, b].map(function (v, k) { return k & 1 ? 0 : [u16(v + 0xC), u16(v + 0xE), u8(v + 0x217 + 2 * openFace[k ? b : a])]; }), c === b);\n        return c;\n"],
  ["        log(\"flat\", c);\n", "        log(\"flat\", c); T.flat(y, from, to, c, EMPTY);\n"],
  ["        log(\"shaded\", start, by, ramp, y & 1);\n", "        log(\"shaded\", start, by, ramp, y & 1); T.shaded(y, from, to, c, start, by);\n"],
  ["        log(\"even\", start, ramp, y & 1, a);\n", "        log(\"even\", start, ramp, y & 1, a); T.shaded(y, from, to, c, a, 0);\n"],
];

/* the frames of a recording that have their own memory, drawn times(frame) times each: ears(frame,
 * memory, data, which time) gives the ears */
export function* frames(name, ears, lo = 0, hi = 1e9, log = () => {}, times = () => 1) {
  let source = readFileSync(join(root, "browser/tie-flight.js"), "utf8").replaceAll("\r\n", "\n");
  for (const [a, b] of EARS) {
    if (source.split(a).length !== 2) { throw Error("the reference has changed: " + a); }
    source = source.replace(a, () => b);
  }
  vm.runInThisContext(source, "tie-flight.js");
  const read = end => readFileSync(join(dir, name + end)), head = JSON.parse(read(".json")), mem = read(".mem"), memory = Buffer.alloc(0x1C00000);
  for (const shot of head.memory) {
    if (shot.frame > hi) { break; }
    for (let k = 0; k < times(shot.frame); k += 1) {
      shot.pages.forEach(([at, n], i) => inflateSync(mem.subarray(at, at + n)).copy(memory, i * 0x10000));
      if (shot.frame < lo) { break; }
      globalThis.T = ears(shot.frame, memory, head.data, k);
      new globalThis.TIEFlight.Flight(memory, head.data, log).draw();
    }
    if (shot.frame < lo) { continue; }
    yield shot.frame;
  }
}

/* the palette's colours as the Falcon has them, and half a shade between two of a ramp */
export function real(memory, data) {
  const pal = i => [0, 1, 2].map(k => memory[0xDC424 + data + 3 * i + k] & 63);
  const word = ([r, g, b]) => r >> 1 << 11 | g << 5 | b >> 1;
  return {
    flat: c => word(pal(c)),
    ramp(r, i) {
      const at = k => pal(memory[0xC190C + data + 16 * r + Math.min(15, k)]), a = at(i >> 1), b = at((i >> 1) + (i & 1));
      return word(a.map((v, k) => v + b[k] >> 1));
    },
  };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [name, file, lo, hi] = process.argv.slice(2), falcon = process.env.FLIGHT_FALCON, out = [];
  if (!falcon) { out.push(AT.BORDERS, AT.RECORDS); }
  let host = null, picture, answers, more, posts, edges, left, records, before = [], now = [], drawing = false;
  /* A frame is drawn more than once.  The first time only its edges are counted, from which `begin` gets a quarter more
   * than there are, as if they were those of the frame before.  For the bench everything goes in its order then; every
   * now and then the edges have too little room at first, and the DSP has to say so.  For the Falcon the last time
   * is the frame, and what the DSP then has from the times before - meshes, tables - and from the picture before
   * it - the outline and the borders - is no part of it.  With the game's colours all of the window is painted. */
  const LAST = 3, short = n => !falcon && n % 50 === 0;
  const send = words => {
    const w = words.map(v => v & 0xFFFFFF), at = w[0] < 0x800000 && w[1] === 0 ? w[2] : -1;
    const kept = at === AT.MASK || at === AT.BORDERS || at === AT.BORDERS + AT.BORDER_RIGHT;
    if (!falcon) { out.push(1, w.length); for (const v of w) { out.push(v); } return; }
    if (w[0] < 0x800000) { w[0] += 0x80000000; } else { w.unshift(w.length); }       // as `scene_send` wants it
    if (drawing ? kept : w[0] >= 0x80000000 && !kept && at !== AT.PERSIST) { for (const v of w) { before.push(v); } }
    if (drawing && !kept) { for (const v of w) { now.push(v); } }
  };
  const ears = (n, memory, data, which) => {
    const i32 = a => memory.readInt32LE(a), BACK = memory.readUInt32LE(0xD4C0C + data);
    drawing = which === LAST;
    if (!which || short(n) && which === 1 && records < 2) {
      return new Proxy({}, { get: (_, k) => k === "first" ? 0 : k !== "scan" ? () => {} : (l, r, m, rise, W, H, rows) => {
        records = 0;
        rows.forEach(e => { for (; e; e = e.next) { records += 1; } });
      } });
    }
    if (!host) {                                              // a byte is its own colour in a test, and half a shade 0x1000 on
      const { flat, ramp } = falcon === "real" ? real(memory, data) : { flat: c => c, ramp: (r, i) => 0x1000 + 32 * r + i };
      host = new Host(memory, data, send, flat, ramp);
    }
    answers = []; more = [];
    posts = null; left = 0;
    host.begin((memory.readUInt16LE(0xD4C20 + data) >> 1) + memory.readInt32LE(0xEC170 + data),
      short(n) && which === 1 ? records >> 1 : Math.ceil(records * 1.25) + 20);
    host.load(0, AT.PERSIST, [memory.readUInt16LE(0xEBF1E + data) * 4, memory[0xD404E + data]]);
    const flush = () => { if (posts) { host.command("posts", posts.c, 0x200, 0, 0, 0, posts.list.length / 3, ...posts.list); posts = null; } };
    return {
      mesh(m, s) {
        const far = s.surfaceOf >= 0x5000;
        host.colours(s.target, s.marked);
        const at = host.mesh(m, far ? 1 : 0);
        host.object(s);
        host.command("mesh", at, s.component, (far ? 1 << AT.S_FAR : 0) | (s.target ? 1 << AT.S_TARGET : 0) | (s.marksOn ? 0 : 1 << AT.S_PLAIN));
      },
      lines(m, s) {
        const at = host.mesh(m, 0);
        host.object({ ...s, lights: [] });
        host.command("lines", at, 0);
      },
      more(y, x) { more.push(y, x << 8); },
      picture(top, n, object, wx, wy, wz, records) {
        const at = [wx, wy, wz].map(v => s16(v >> 5));
        if (n < 1) { more = []; left += 1; return; }
        host.command("picture", at[2] === -0x8000 ? 1 : 0, object, ...at.map(v => v * 256), top, n, ...records[0][2], ...records[1][2], more.length / 2, ...more);
        host.words.picture += 9 + 2 * n + more.length;
        more = [];
      },
      frame(c) { posts = { c, list: [] }; },
      post(x, y, n) { posts.list.push(x, y, n); },
      scan(left, right, mask, rise, W, H) {
        flush();
        if (W !== AT.VIEW_W || H !== AT.VIEW_H) { throw Error("another window"); }
        const ends = stretches(memory, mask, W, H);
        host.load(0, AT.MASK, ends);
        edges = [left, right];
        for (const [k, a] of edges.entries()) { host.load(0, AT.BORDERS + AT.BORDER_RIGHT * k, Array.from({ length: H }, (_, y) => falcon === "real" ? W * k : i32(a + 4 * y))); }
        host.command("scan", 0);
        picture = new Uint32Array(W * H);
      },
      plane(p, second) { answers.push(...p[0], ...p[2], second ? 1 : 0); },
      flat(y, from, to, c, empty) { if (c || empty) { picture.fill(c ? 0x1000000 + c : 0x2000000, y * AT.VIEW_W + from, y * AT.VIEW_W + to); } },
      shaded(y, from, to, c, start, by) {
        for (let x = from; x < to; x += 1, start += by) { picture[y * AT.VIEW_W + x] = (by ? 0x3000000 : 0x4000000) + (c << 16) + (Math.max(0, Math.min(0x7E00, start)) + 0x1FF >> 10); }
      },
      scanned() {
        if (short(n) && which === 1) { out.push(4, n); return; }
        if (falcon) {
          if (!drawing) { return; }
          out.push(n, before.length, now.length, answers.length / 7);
          for (const list of [before, now, answers]) { for (const v of list) { out.push(v); } }
          const { flat } = real(memory, data);
          for (let k = 0; k < picture.length; k += 2) {        // the back buffer; in a test every pixel is another
            const [a, b] = [k, k + 1].map(i => falcon === "real" ? flat(memory[BACK + i]) : 0x8000 | i * 7 & 0x7FFF);
            out.push((a << 16 | b) >>> 0);
          }
          before = []; now = [];
          return;
        }
        out.push(3, n, left, records, answers.length / 7, ...answers);
        for (const a of edges) { for (let y = 0; y < AT.VIEW_H; y += 1) { out.push(i32(a + 4 * y)); } }
        for (const v of picture) { out.push(v); }
      },
    };
  };
  for (const n of frames(name, ears, +(lo ?? 0), +(hi ?? lo ?? 1e9), () => {}, n => falcon ? LAST + 1 : n % 50 ? 2 : 3)) {
    if (process.env.FLIGHT_WORDS) { console.log(name, n, JSON.stringify(host.words)); for (const k in host.words) { host.words[k] = 0; } }
  }
  const bytes = Buffer.from(Uint32Array.from(out).buffer);
  writeFileSync(file, falcon ? bytes.swap32() : bytes);
}
