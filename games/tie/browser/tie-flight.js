/*
 * TIE Fighter's flight view as Z_TIE__.EXE draws it: the reference for the
 * Falcon version's 3D.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/flight.md.  Addresses are link addresses in Z_TIE__.EXE.
 *
 * It works on the game's own memory: `memory` is the machine's (every byte at
 * its linear address) and `data` what is added to a link address of the data
 * segment.  Models, tables, objects and the cockpit's outline are taken from
 * there, none is in here; what the original leaves in its tables for the next
 * frame is left there too.  What only this frame needs is kept in variables.
 *
 *   var flight = new TIEFlight.Flight(memory, data, log);
 *   flight.draw();      // paints the view into the VGA's 64000 bytes at 0xA0000, or in
 *                       640 x 480 into 307200 there: work/README.md, translate/record.py
 *   flight.room(ship, a, b);     // the Tech Room's one ship: tie-tech.js
 *
 * log(name, a, b, ...) is called where work/dos_flight.py has its hooks, with
 * the same values, so that a frame can be compared step by step.
 *
 * What the record calls unproven is refused, or named there as not reached by
 * any recorded flight.
 */
(function (global) {
  "use strict";

  var imul = Math.imul, floor = Math.floor, trunc = Math.trunc;
  function s16(v) { return v << 16 >> 16; }
  function s8(v) { return v << 24 >> 24; }
  function refuse(what) { throw new Error("not proven: " + what); }

  /* DOS: inline everywhere; record: flight.md#arithmetic
   * A vector product in 32 bits, held away from the sign, then 1.15. */
  function dot(a, b, c, x, y, z) {
    var v = imul(a, x) + imul(b, y) + imul(c, z) | 0;
    if (v >= 0x40000000) { v = 0x3FFF0000; }
    if (v <= -0x40000000) { v = -0x3FFF0000; }
    return v >> 15;
  }
  /* DOS: imul, shrd 15; record: flight.md#arithmetic   b is 16 bits wide */
  function far15(a, b) { return floor(a * b / 32768) | 0; }
  /* DOS: 0x31F68; record: flight.md#arithmetic */
  function part16(a, f) {
    return f === 0xFFFF ? a : ((imul(a & 0xFFFF, f) + 0x8000 >>> 16) + imul(a >>> 16, f)) | 0;
  }
  /* DOS: 0x31EE0; record: flight.md#arithmetic */
  function muldiv(a, b, c) {
    var minus = (a < 0) !== (b < 0), p, q;
    if (c < 0) { minus = !minus; }
    a = Math.abs(a); b = Math.abs(b); c = Math.abs(c);
    p = a * b;
    if (floor(p / 4294967296) >= c) { q = 0x7FFFFFFF; }
    else if (p < 9007199254740992) { q = floor(p / c); }
    else { q = Number(BigInt(a) * BigInt(b) / BigInt(c)); }
    return minus ? -q | 0 : q | 0;
  }
  /* DOS: 0x15AF0; record: flight.md#arithmetic */
  function distance(x, y, z) {
    x = Math.abs(x) | 0; y = Math.abs(y) | 0; z = Math.abs(z) | 0;
    if (x > y && x > z) { return x + (y >> 2) + (z >> 2) | 0; }
    if (y > x && y > z) { return y + (x >> 2) + (z >> 2) | 0; }
    return z + (x >> 2) + (y >> 2) | 0;
  }

  function Flight(memory, data, log) {
    var view = new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
    /* at a linear address */
    function u8(a) { return memory[a]; }
    function i8(a) { return memory[a] << 24 >> 24; }
    function u16(a) { return view.getUint16(a, true); }
    function i16(a) { return view.getInt16(a, true); }
    function i32(a) { return view.getInt32(a, true); }
    function put8(a, v) { memory[a] = v; }
    function put16(a, v) { view.setUint16(a, v & 0xFFFF, true); }
    function put32(a, v) { view.setInt32(a, v | 0, true); }
    /* at a link address of the data segment */
    function g8(a) { return memory[a + data]; }
    function g16(a) { return view.getUint16(a + data, true); }
    function gi16(a) { return view.getInt16(a + data, true); }
    function g32(a) { return view.getInt32(a + data, true); }

    var OBJECTS = 0xE38BC + data, OBJECT = 88, SHOTS = 0xEA6D6 + data, SHOT = 18, TYPE = 22;

    /* the view */
    var W = g16(0xD4C1E), H = g16(0xD4C20);
    var SCALE = Math.pow(2, g8(0xEB771)), HALF = g32(0xEB140), LIMIT = 0x7FFFFFFF >> g8(0xEB771);
    var MOST = 0x7FFFFFFF - g32(0xEB13C), ASPECT = g16(0xEB72C), LINES = g16(0xEB144);
    var CX = W >> 1, CY = H >> 1, RISE = g32(0xEC170);
    var FINER = gi16(0xEB730), FEWER = g16(0xEB734), SMOOTH = g8(0xEB75F);

    var cam = { x: 0, y: 0, z: 0 };                           // [E2D8C] [E2D90] [E2D94]
    var X = [0, 0, 0], F = [0, 0, 0], U = [0, 0, 0];          // an object's right, front and up in the world
    var R0 = [0, 0, 0], R1 = [0, 0, 0], R2 = [0, 0, 0];       // X, -F, U: the rows of its matrix
    var VX = [0, 0, 0], VY = [0, 0, 0], VZ = [0, 0, 0];       // the view's
    var MX = [0, 0, 0], MY = [0, 0, 0], MZ = [0, 0, 0];       // a model's axes seen in the view
    var L = [0, 0, 0], away = [g32(0xD401C), g32(0xD4018), g32(0xD4014)];   // the light, for the model and in the world
    var wx = 0, wy = 0, wz = 0;                               // from the camera to it, in the world [EAC48] [EAC44] [EAC40]
    var px = 0, py = 0, pz = 0;                               // and in the view [EAC58] [EAC54] [EAC5C]
    var radius = 0;                                           // [EB6AE]
    var inWorld = g8(0xEB74A);
    var lights = [];                                          // [D3F4C], [C1918]
    var ext = 0, head = 0, comps = 0;                         // [EB28C] [EB27C] [EB280]
    var target = g16(0xEB71E), marked = 0;                    // [EB71E] [D35E0]
    var onStack = null;                                      // what 0x1B690 finds at [ESP+0xC]
    var marksOn = g16(0xEB732);
    var sprites = [];                                         // [DEB54], [EB6A8]

    /* DOS: 0x5BBE0; record: flight.md#angles   half a turn of the sine, 0 to 0xFFFF */
    function arch(a) {
      var t = 0xCD200 + 2 * (a >> 6 & 0x1FF), d = s16(g16(t + 2) - g16(t));
      var p = imul(Math.abs(d), (a & 0x3F) << 10) >>> 16;
      return g16(t) + (d < 0 ? -p : p) & 0xFFFF;
    }
    /* DOS: 0x5BBE8, 0x5BC58, 0x5BEA4; record: flight.md#angles */
    function wave(a) { var r = arch(a); return r >> 1 & (r | 0xFFFE); }
    function sin(a) { a &= 0xFFFF; return a & 0x8000 ? -wave(a) : wave(a); }
    function cos(a) { return sin(a + 0x4000); }

    /* DOS: 0x5C258, 0x5C2C0; record: flight.md#angles
     * The angle and the length of a right-angled corner's two sides.  When
     * both are equal the original interpolates with what is left in a register;
     * the table's step there is what that can change. */
    function corner(x, y) {
      var a = x, b = y, flip = a < b, t, frac, q, r, s, T = 0xCD904;
      if (flip) { a = y; b = x; }
      s = a;
      if (a === b) { t = 0x100; frac = 0; }
      else {
        if (a < 0x1000000) { a = a << 8; b = b << 8; if (a < 0x1000000) { a = a << 8; b = b << 8; } }
        q = floor(b / (a >>> 16)); frac = (q & 0xFF) << 8; t = (q & 0xFFFF) >> 8;
      }
      r = g16(T + 2 * t) + (imul(g16(T + 2 * t + 2) - g16(T + 2 * t) & 0xFFFF, frac) >>> 16);
      t = g16(0xCDB08 + 2 * t);
      return { angle: flip ? 0x4000 - r : r, far: (imul(s & 0xFFFF, t) + 0x8000 >>> 16) + imul(s >>> 16, t) + s | 0 };
    }
    /* DOS: 0x5C3B4; record: flight.md#angles */
    function atan(y, x) {
      var r = corner(Math.abs(x), Math.abs(y)).angle;
      if (y < 0) { r = -r; }
      if (x < 0) { r = 0x8000 - r; }
      return r & 0xFFFF;
    }
    /* DOS: 0x5C0BC; record: flight.md#angles
     * Which way a point lies, and how far off. */
    function angles(x, y, z) {
      var p = corner(Math.abs(x), Math.abs(y)), q = corner(p.far, Math.abs(z)), a = p.angle;
      if (y < 0) { a = -a; }
      if (x < 0) { a = 0x8000 - a; }
      return { b: 0x4000 - a & 0xFFFF, a: 0x4000 - (z < 0 ? -q.angle : q.angle) & 0xFFFF, far: q.far };
    }

    /* DOS: 0x287F4 and in 0x2759C; record: flight.md#rotation
     * The matrix that turns about an axis. */
    function turning(x, y, z, angle) {
      var c = s16(cos(angle)), s = s16(sin(angle)), k = c >= 0 ? 0x7FFF - c : -c;
      function hold(v) {
        if (v >= 0x40000000) { v = 0x3FFF0000; }
        if (v <= -0x40000000) { v = -0x3FFF0000; }
        return v >> 15;
      }
      function m(a, b, more) {
        var p = imul(a, b), v = imul(p >> 15, k) + (c < 0 ? p : 0) | 0;
        return hold(v + (more << 15) | 0);
      }
      var sx = imul(s, x) >> 15, sy = imul(s, y) >> 15, sz = imul(s, z) >> 15;
      return [m(x, x, c), m(x, y, sz), m(x, z, -sy),
              m(x, y, -sz), m(y, y, c), m(y, z, sx),
              m(x, z, sy), m(y, z, -sx), m(z, z, c)];
    }
    function turn(x, y, z, angle) {
      if (!(angle & 0xFFFF)) { return; }
      var m = turning(x, y, z, angle);
      [X, U, F].forEach(function (r) {
        var a = r[0], b = r[1], c = r[2];
        r[0] = dot(m[0], m[3], m[6], a, b, c);
        r[1] = dot(m[1], m[4], m[7], a, b, c);
        r[2] = dot(m[2], m[5], m[8], a, b, c);
      });
    }

    /* DOS: 0x263AC; record: flight.md#rotation */
    function heading(a, b, keep) {
      var c1 = s16(cos(-b)), s1 = s16(sin(-b)), c2 = s16(cos(0xC000 - a)), s2 = s16(sin(0xC000 - a));
      X[0] = c1; X[1] = s1; X[2] = 0;
      F[0] = imul(-s1, c2) >> 15; F[1] = imul(c1, c2) >> 15; F[2] = s2;
      U[0] = -(imul(s1, s2) >> 15); U[1] = -(imul(-c1, s2) >> 15); U[2] = -c2;
      if (keep) {
        put8(keep + 0x38, 0);
        put16(keep + 0x3A, -F[0]); put16(keep + 0x3C, -F[1]); put16(keep + 0x3E, -F[2]);
      }
    }
    /* DOS: 0x264DC; record: flight.md#rotation */
    function rolled(roll, about, keep) {
      var k;
      turn(U[0], U[1], U[2], about);
      turn(F[0], F[1], F[2], roll);
      for (k = 0; k < 3; k += 1) { R0[k] = X[k]; R1[k] = -F[k]; R2[k] = U[k]; }
      if (keep) {
        put8(keep + 0x40, 0);
        for (k = 0; k < 3; k += 1) {
          put16(keep + 0x42 + 2 * k, R1[k]);
          put16(keep + 0x48 + 2 * k, R0[k]);
          put16(keep + 0x4E + 2 * k, R2[k]);
        }
      }
    }
    /* DOS: 0x26258; record: flight.md#rotation
     * An object's matrix, or the one it keeps while it does not turn. */
    function orient(roll, a, b, keep) {
      var k;
      if (keep && !u8(keep + 0x40)) {
        for (k = 0; k < 3; k += 1) {
          R1[k] = i16(keep + 0x42 + 2 * k); R0[k] = i16(keep + 0x48 + 2 * k); R2[k] = i16(keep + 0x4E + 2 * k);
          F[k] = -R1[k]; X[k] = R0[k]; U[k] = R2[k];
        }
      } else {
        heading(a, b, keep);
        rolled(roll, 0, keep);
      }
      seen();
    }
    /* DOS: 0x265F8; record: flight.md#rotation */
    function seen() {
      [X, F, U].forEach(function (r, k) {
        MX[k] = dot(r[0], r[1], r[2], VX[0], VX[1], VX[2]);
        MY[k] = dot(r[0], r[1], r[2], VY[0], VY[1], VY[2]);
        MZ[k] = dot(r[0], r[1], r[2], VZ[0], VZ[1], VZ[2]);
        L[k] = inWorld ? dot(r[0], r[1], r[2], away[0], away[1], away[2]) : away[k];
      });
    }
    /* DOS: 0x26140; record: flight.md#camera */
    function look(roll, a, b, about, tilt, pan, keep) {
      var k, u;
      heading(a, b, keep);
      rolled(roll, about, keep);
      for (k = 0; k < 3; k += 1) { F[k] = -F[k]; U[k] = -U[k]; }
      u = U.slice();
      turn(X[0], X[1], X[2], tilt);
      turn(u[0], u[1], u[2], pan);
      for (k = 0; k < 3; k += 1) { VX[k] = X[k]; VY[k] = U[k]; VZ[k] = F[k]; }
    }
    /* DOS: 0x59D20, 0x59D68, 0x59DB0; record: flight.md#camera */
    function across(r, x, y, z) { return far15(x, r[0]) + far15(y, r[1]) + far15(z, r[2]) | 0; }

    /* DOS: 0x196C0; record: flight.md#objects */
    function place(obj) {
      var o = OBJECTS + OBJECT * obj;
      if (obj >= 0x8000) { refuse("a mission point as a place"); }
      if (obj >= 0x3800) {
        o = SHOTS + SHOT * (obj - 0x3800);
        return { x: i16(o + 2) << 8, y: i16(o + 4) << 8, z: i16(o + 6) << 8 };
      }
      return { x: i32(o + 6), y: i32(o + 0xA), z: i32(o + 0xE) };
    }

    /* DOS: 0x8BA84; record: flight.md#models */
    function resource(handle) {
      var t = g32(0xD2F84);
      if (!handle) { return 0; }
      return i32(t + (handle >> 12) * 16) + i32(i32(t + 0x102) + 8 * ((handle & 0xFFF) - 1));
    }
    /* DOS: 0x1AF50; record: flight.md#models */
    function model(type) {
      var r = resource(g16(0xCBBCC + TYPE * type));
      head = r + 2;
      comps = r + 0x22 + 6 * u8(r + 0x1F);
    }
    /* DOS: 0x1B0A8; record: flight.md#models */
    function meshFor(list, z) {
      var finer = FINER, at = list, m;
      if (finer === -1) { z >>= 1; finer = 0; }
      while (z > i32(at)) { at += 6; }
      m = at + u16(at + 4);
      if (finer > 0 && i32(at) !== 0x7FFFFFFF && ((u8(m) & 0xFE) === 0x40 || u8(m + 4) > FEWER)) {
        at += 6;
        m = at + u16(at + 4);
      }
      return m;
    }
    /* DOS: 0x1AFF0; record: flight.md#models */
    function componentMesh(c, z) {
      var few = FEWER, p = u16(c + 0x34) ? c + 0x36 : c + 0x10, m;
      if (u16(c + 0x34)) { FEWER = 4; }
      m = meshFor(c + u16(c + 0x2C), z + (dot(MZ[0], MZ[1], MZ[2], i16(p), i16(p + 2), i16(p + 4)) >> 1) | 0);
      FEWER = few;
      return m;
    }
    /* DOS: 0x1D480; record: flight.md#colours */
    function colourSet(n) {
      var k, from = [0xC1C20, 0xC1C30, 0xC1C40][n];
      if (n > 2) { return; }
      put8(0xC1C5E + data, [0, 0xFF, 1][n]);
      for (k = 0; k < 16; k += 1) { put8(0xC19EC + data + k, g8(from + k)); }
    }

    /* DOS: 0x1B414; record: flight.md#models
     * The components of a model from the nearest to the farthest. */
    function tree(node, eye, shift, found, inner) {
      var a, c, z, x, y, s;
      for (;;) {
        a = i16(node + 0xC);
        if (!a) {
          log("part");
          c = comps + 64 * i16(node + 0xE);
          z = pz;
          if (u16(c + 0x34)) {
            z = z + (dot(MZ[0], MZ[1], MZ[2], i16(c + 0x36), i16(c + 0x38), i16(c + 0x3A)) >> 1) | 0;
            if (FINER === 1 && i32(c + u16(c + 0x2C)) === 0x7FFFFFFF) { return; }
          }
          if (FINER === -1) { z >>= 1; }
          if (z <= i32(c + 0xC)) { found.push(u16(node + 0xE)); }
          return;
        }
        x = i16(node + 6); y = i16(node + 8); z = i16(node + 0xA);
        if (shift < 0) { s = -shift; x = (eye[0] >> s) - x; y = (eye[1] >> s) - y; z = (eye[2] >> s) - z; }
        else { x = eye[0] - (x >> shift); y = eye[1] - (y >> shift); z = eye[2] - (z >> shift); }
        s = s16(dot(i16(node), i16(node + 2), i16(node + 4), s16(x), s16(y), s16(z)));
        if (!inner) { onStack = imul(i16(node + 2), s16(y)) & 0xFFFF; }
        tree(node + i16(node + (s >= 0 ? 0xC : 0xE)), eye, shift, found, true);
        node += i16(node + (s >= 0 ? 0xE : 0xC));
      }
    }

    /* DOS: 0x1B12C; record: flight.md#models */
    function ship(obj) {
      var o, type, at, n, p, d, a, count = -1, x, y, z, eye, found = [];
      if (obj < 0x3800) {
        o = OBJECTS + OBJECT * obj;
        type = u8(o + 4);
        colourSet(u8(o + 0x34));
      } else { type = u8(SHOTS + SHOT * (obj - 0x3800) + 1); }
      model(type);
      if (pz < i32(head + 0xC)) {
        log("near", surfaceOf, pz);
        at = y = head + 0x20;
        for (n = u8(head + 0x1D), o = 0; o < n; o += 1, at += 6) {
          y = at + u16(at);
          if (i32(at + 2) < pz) { break; }
        }
        p = place(obj);
        d = [cam.x - p.x << 1, cam.y - p.y << 1, cam.z - p.z << 1];
        a = d.map(function (v) { v >>= 16; return (v & 0x8000 ? -v : v) * 2 & 0xFFFF; });
        do {
          a = a.map(function (v) { return v >> 1; });
          d = d.map(function (v) { return v >> 1; });
          count += 1;
        } while (a[0] || a[1] || a[2]);
        x = s16(d[0]); z = s16(d[2]); d = s16(d[1]);
        eye = [s16(dot(R0[0], R0[1], R0[2], x, d, z)), s16(-dot(R1[0], R1[1], R1[2], x, d, z)),
               s16(dot(R2[0], R2[1], R2[2], x, d, z))];
        onStack = null;
        tree(y + 2, eye, count - i8(head + 0x1E), found, false);
        components(obj, type, found, z);
      }
      colourSet(0);
    }

    /* DOS: 0x1B690; record: flight.md#models
     * The roll of an engine's glow is worked out once - if a word on the stack that nobody sets is 0.  It holds
     * what the walk through the tree has left there; if that is not 0, the roll starts from the caller's EDI. */
    function components(obj, type, found, edi) {
      var before = target, roll = edi;
      marked = 0;
      surfaceOf = obj;
      if (obj === g16(0xEB724)) { target = obj; marked = 1; }
      model(type);
      if (i8(head + 0x1E) === 2) {
        surfaceOf = obj + 0x7000 & 0xFFFF;
        if (g8(0xEB29C)) { target = (target + 0x7000) & 0xFFFF; }
      }
      found.forEach(function (n) {
        var c = comps + 64 * n, kind = u16(c), aim = g16(0xEB718), like = u16(c + 0x34), q, turned = 0;
        var marksWere = marksOn, targetWas = target, glow, h, v, saved;
        component = n;
        if (marked === 2) { marked = 0; }
        if (!marked) {
          if (n === aim) { marked = 2; }
          else if (aim < u8(head + 0x1C) && (like > 1 || like === 1 && kind === 1)) {
            q = comps + 64 * aim;
            if (like === u16(q + 0x34) && kind === u16(q)) { marked = 2; }
          }
        }
        if (obj < 0x20) {
          if (u8(ext + n + 0x1A2)) { return; }
          if (u16(c + 0x32) || g8(0xEB29C)) { turned = u8(ext + n + 0x1CA); }
          if (turned) { saved = movePart(turned << 8, c); }
        }
        if (type === 0x11 && kind === 2 && obj < 0x3800) { marksOn = u8(OBJECTS + OBJECT * obj + 0x33) ? 0 : 1; }
        if (target !== 0xFFFF && marked === 2 && target & 0x200) { target = surfaceOf; }
        mesh(componentMesh(c, pz), px, py, pz);
        marksOn = marksWere;
        target = targetWas;
        if (saved) { restorePart(saved); }
        if (kind === 3 && obj < 0x20) {
          glow = g16(0xC1618 + 2 * u8(ext + u8(head + 0x1C) + 0x1A2));
          if (glow < 0x8000 || glow >= 0xFF00) { return; }
          if (onStack === null) { refuse("a glow on a model of one component"); }
          if (!onStack) {
            if (Math.abs(MZ[0]) < Math.abs(MZ[1])) { roll = MX[0] < 0 ? atan(MY[0], -MX[0]) : -atan(MY[0], MX[0]); }
            else { roll = MX[1] < 0 ? atan(MY[1], -MX[1]) : -atan(MY[1], MX[1]); }
            onStack = 1;
          }
          h = projectX(px, pz);
          roll += u16(OBJECTS + OBJECT * obj + 0x22);
          if (h >> 16 > 0 || h >> 16 < -1) { return; }
          v = projectY(py, pz);
          if (v >> 16 > 0 || v >> 16 < -1) { return; }
          sprite(surfaceOf, glow, 0x100, s16(h), s16((H >> 1) - (v - (H >> 1))), pz, roll & 0xFFFF);
        }
      });
      target = before;
    }

    /* DOS: 0x2759C; record: flight.md#moving-parts
     * Turns the model's axes about a component's own axis. */
    function movePart(angle, c) {
      var p, a, m, t, u, i, k, q, power, saved = [MX.slice(), MY.slice(), MZ.slice(), L.slice(), px, py, pz];
      if (g8(0xEB29C)) { p = [0, -(i16(c + 0x12) >> 1), 0]; a = [0, 0x7FFF, 0]; }
      else {
        q = c + u16(c + 0x32);
        p = [i16(q), i16(q + 2), i16(q + 4)];
        a = [i16(q + 6), i16(q + 8), i16(q + 0xA)];
        power = i8(head + 0x1E);
        for (i = 0; i < 3; i += 1) { p[i] = power === 0 ? p[i] >> 1 : p[i] << (power - 1); }
      }
      m = turning(a[0], a[1], a[2], angle);
      t = [-p[0], -p[1], -p[2]];
      u = [];
      for (i = 0; i < 3; i += 1) {
        u[i] = (far15(t[0], m[i]) + far15(t[1], m[3 + i]) + far15(t[2], m[6 + i]) | 0) + p[i] | 0;
      }
      px = px + (far15(u[0], MX[0]) + far15(u[1], MX[1]) + far15(u[2], MX[2])) | 0;
      py = py + (far15(u[0], MY[0]) + far15(u[1], MY[1]) + far15(u[2], MY[2])) | 0;
      pz = pz + (far15(u[0], MZ[0]) + far15(u[1], MZ[1]) + far15(u[2], MZ[2])) | 0;
      for (k = 0; k < 3; k += 1) {
        MX[k] = dot(m[3 * k], m[3 * k + 1], m[3 * k + 2], saved[0][0], saved[0][1], saved[0][2]);
        MY[k] = dot(m[3 * k], m[3 * k + 1], m[3 * k + 2], saved[1][0], saved[1][1], saved[1][2]);
        MZ[k] = dot(m[3 * k], m[3 * k + 1], m[3 * k + 2], saved[2][0], saved[2][1], saved[2][2]);
        L[k] = dot(m[3 * k], m[3 * k + 1], m[3 * k + 2], saved[3][0], saved[3][1], saved[3][2]);
      }
      return saved;
    }
    /* DOS: 0x28100; record: flight.md#moving-parts */
    function restorePart(s) { MX = s[0]; MY = s[1]; MZ = s[2]; L = s[3]; px = s[4]; py = s[5]; pz = s[6]; }

    /* ------------------------------------------------------------- surfaces */

    var POOL = g32(0xEAC64);                                  // records of the meshes in the picture
    var surfaceOf = 0, component = 0;                         // [D4048] [D404A]
    var surface = 1, used = 0, single = 1;                    // [D4030] [D4038] [D404C]
    var kindOf = g16(0xD402A);                                // [D402A]
    var recordAt = new Uint16Array(256);                      // [D3A4C]
    var own = 0, order = 0, colours = 0, normals = 0, faces = 0;   // [D4044] [D4028] [D3FD8] [D3FF0] [D3FE8]
    var points = 0, edges = 0, sides = 0;                     // [D4026] [D402C] [D4024]
    var list = 0;                                             // [D3FE0]: where in a face's data
    var crosses = 0, near = 0;                                // [EBF26] [D4051]: reaches behind the eye, comes near
    var at = [];                                              // [F4490]: the vertices in the view
    var shown = new Array(256), shade = new Int16Array(256);  // [D3C4C] [D3E4C]: projected, and their light
    var ends = new Array(256), starts = new Array(256);       // [EC210] [EC610]: an edge's two points
    var known = new Uint8Array(256), traced = new Int32Array(256);  // [F4390] [F0290]
    var down = new Int8Array(256), right = new Int8Array(256);      // [F0090] [F0190]
    var high = new Int32Array(256), wide = new Int32Array(256);     // [EF110] [EF910]
    var facing = new Uint8Array(256);                         // [D3B4C]
    var smooth = g8(0xD4055), level = g8(0xD404E);            // light by vertices, or this
    var shadeA = gi16(0xEBF18), shadeB = gi16(0xEBF1A), step = gi16(0xEBF22);
    var toX = 0, toY = 0;                                     // [EBF2B] [EBF2D]: the way an edge goes
    var id = 0, edgeOf = g8(0xEBF2C), gap = g16(0xEBF1E);     // [EBF2A] [EBF2C]; an edge that shows nothing
    var records = [], rows = [];                              // edges for the scan, [EB778]
    var markOf = new Uint8Array(256), markAt = new Int32Array(256), marks = 0;   // [D3804] [D3604] [D4020]
    var markRecord = new Uint16Array(256);                    // [D394C]
    var singleColour = new Uint8Array(256), singleOf = new Uint16Array(256);     // [F4B90] [F4A90]
    var singleX = new Int16Array(256), singleY = new Int16Array(256), singleZ = new Int16Array(256);
    var singleAt = new Uint8Array(256);                       // [F4D90] [F4E90] [F4C10] [F4D10]
    var soloColour = g8(0xD4054);                             // the colour of the next single polygon
    var lineA = gi16(0xD35F4), lineB = gi16(0xD35F6);

    /* DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection */
    function divide(v, z) {
      var n = Math.abs(v) * SCALE + HALF, q;
      if (floor(n / 4294967296) >= z) { q = 0x7FFFFF00; } else { q = floor(n / z); }
      return v < 0 ? -q | 0 : q | 0;
    }
    function projectX(v, z) { log("project"); return divide(v, z) + CX | 0; }
    function squash(v) { return !ASPECT ? v : v < 0 ? -part16(-v, ASPECT) | 0 : part16(v, ASPECT); }
    function projectY(v, z) { log("project2"); return squash(divide(v, z)) + CY + RISE | 0; }
    function project(v) {
      var x = projectX(v.x, v.z);
      return { x: x, y: projectY(v.y, v.z), s: 0 };
    }

    /* DOS: 0x59DF8, 0x5A050; record: flight.md#vertices */
    function transform(from, n, far) {
      var k, p, x, y, z, shift = far ? 14 : 16, front = 0;
      if (far) { log("far", n); }
      at = [];
      for (k = 0, p = from; k < n; k += 1, p += 6) {
        x = i16(p); y = i16(p + 2); z = i16(p + 4);
        at[k] = {
          x: ((imul(MX[0], x) + imul(MX[1], y) + imul(MX[2], z) | 0) >> shift) + ox | 0,
          y: ((imul(MY[0], x) + imul(MY[1], y) + imul(MY[2], z) | 0) >> shift) + oy | 0,
          z: ((imul(MZ[0], x) + imul(MZ[1], y) + imul(MZ[2], z) | 0) >> shift) + oz | 0
        };
        if (at[k].z >= 0) { front += 1; }
      }
      return front;
    }
    var ox = 0, oy = 0, oz = 0;                               // [D4000] [D3FFC] [D3FF8]

    /* DOS: 0x5A2A8, 0x5A458, 0x5A608, 0x5A7F4; record: flight.md#box
     * The least and the most of a box after a turn. */
    function reach(r, box, flip) {
      var lo = 0, hi = 0, k, a, b;
      for (k = 0; k < 3; k += 1) {
        a = imul(r[k], flip && k === 1 ? -box[k] : box[k]);
        b = imul(r[k], flip && k === 1 ? -box[k + 3] : box[k + 3]);
        if (a <= b) { lo = lo + a | 0; hi = hi + b | 0; } else { lo = lo + b | 0; hi = hi + a | 0; }
      }
      return [lo, hi];
    }

    /* DOS: 0x1D4F0, 0x1D61B; record: flight.md#mesh */
    function mesh(m, x, y, z) {
      var kind = u8(m), k, rec, box, bx, by, bz, far, size, tree, p, w, q, shows, fd, flags, n, mark;
      ox = x; oy = y; oz = z;
      if (kind === 0xFF) { refuse("a mesh of free polygons"); }
      if (kind & 1) { own = 1; }
      else {
        for (k = 0; k < 3; k += 1) { MX[k] = VX[k]; MY[k] = VY[k]; MZ[k] = VZ[k]; }
        own = 0;
      }
      if (kind === 0x40 || kind === 0x41) { strokes(m); return; }
      if (kind < 0x80 || kind > 0x83) { return; }
      tree = kind >= 0x82;
      if (surface >= 0x7F) { return; }
      id = surface & 0xFF;
      points = u8(m + 2); edges = u8(m + 3); sides = u8(m + 4);
      size = 0x218 + 2 * sides + 4 * edges;
      if (size + used > 0xC000) { return; }
      rec = POOL + used;
      for (k = 0x12; k < 0x17; k += 1) { put8(rec + k, 0); }
      put16(rec + 0xC, surfaceOf); put16(rec + 0xE, component); put16(rec + 0x10, sides);
      for (k = 0; k <= sides; k += 1) { put32(rec + 0x18 + 4 * k, -1); }
      for (k = 0; k < points; k += 1) { shown[k] = null; shade[k] = -1; }
      for (k = 0; k < edges; k += 1) { known[k] = 0; }
      if (u8(m + 1)) {                                        // coordinates that are another vertex's
        put8(m + 1, 0);
        q = m + 0x11 + sides;
        for (k = 0; k < 3 * points; k += 1) {
          w = u16(q + 2 * k);
          if ((w & 0xFF00) === 0x7F00) { put16(q + 2 * k, u16(q + 2 * (k - 3 * ((w & 0xFF) >> 1)))); }
        }
      }
      colours = m + 5;
      p = colours + sides;
      far = surfaceOf >= 0x5000;
      box = [i16(p), i16(p + 2), i16(p + 4), i16(p + 6), i16(p + 8), i16(p + 10)];
      k = far ? 14 : 16;
      bx = reach(MX, box).map(function (v) { return (v >> k) + ox | 0; });
      by = reach(MY, box).map(function (v) { return (v >> k) + oy | 0; });
      bz = reach(MZ, box).map(function (v) { return (v >> k) + oz | 0; });
      near = 0; crosses = 0;
      if (bz[0] >> 2 < 0) { crosses = 1; near = 1; }
      else if (bz[0] >> 2 < radius) { near = 1; }
      if (bz[1] < 0) { return; }
      if (bx[1] < 0 ? -bx[1] >= bz[1] : bz[1] <= bx[0]) { return; }
      if (by[1] < 0 ? -by[1] >= bz[1] : bz[1] <= by[0]) { return; }
      [wx, wy, wz].forEach(function (v, k) {
        var r;
        if (own) {
          r = reach([R0[k], R1[k], R2[k]], box, true);
          if (far) { r = [r[0] + 0x40000 >> 19, r[1] - 0x40000 >> 19]; }
          else { r = [r[0] + 0x100000 >> 21, r[1] - 0x100000 >> 21]; }
        } else { r = far ? [box[k] >> 4, box[k + 3] >> 4] : [box[k] >> 6, box[k + 3] >> 6]; }
        put16(rec + 2 * k, (v >> 5) + r[0]);
        put16(rec + 6 + 2 * k, (v >> 5) + r[1]);
      });
      p += 12;
      vertices = p;
      transform(p, points, far);
      log("mesh", surfaceOf, component, points, sides, edges, pz);
      normals = p + 6 * points;
      faces = normals + 6 * points;
      list = faces + 8 * sides;
      shows = 0;
      for (k = 0; k < sides; k += 1) {
        flags = u8(list);
        list += 1;
        facing[k] = front(k) ? 1 : 0x10;
        if (facing[k] === 1 || flags & 0x80) {
          n = flags & 0x3F;
          if (n === 2) {
            q = segment(list);
            if (q) { ends[u8(list + 4)] = q; starts[u8(list + 4)] = other; }
          } else {
            if (facing[k] === 0x10) { L = L.map(function (v) { return -v; }); }
            q = inSight(n);
            if (facing[k] === 0x10) { L = L.map(function (v) { return -v; }); }
          }
          if (q) { shows += 1; facing[k] |= 4; }
        }
        list += 2 * (flags & 0x3F) + 3;
      }
      if (!shows) { return; }
      log("visible", surfaceOf, shows, sides);
      recordAt[surface] = used;
      used += size;
      fd = list;
      mark = tree ? fd + 3 * sides : fd;
      if (marksOn && i16(mark) && (i16(mark) >>> 0) + marks < 0x80) {
        for (k = 0; k < i16(mark); k += 1) {
          p = mark + 2 + 3 * k;
          marks += 1;
          markOf[u8(p)] = marks;
          markAt[marks] = p + i16(p + 1);
        }
      }
      order = 1;
      if (tree) { byTree(fd); }
      else { for (k = 0; k < sides; k += 1) { if (facing[k] & 4) { face(k); } } }
      if (marksOn && i16(mark)) { for (k = 0; k < i16(mark); k += 1) { markOf[u8(mark + 2 + 3 * k)] = 0; } }
      surface += 1;
      if (edges >= 0x80) { recordAt[surface] = recordAt[surface - 1]; surface += 1; }
    }
    var vertices = 0;                                         // [D3FD0]

    /* DOS: 0x1E0F9; record: flight.md#faces
     * One face: its colour, then its edges, then what is painted on it. */
    function face(k) {
      var f = faces + 8 * k, c, rec = POOL + recordAt[surface], n, back;
      list = f + i16(f + 6);
      back = !(facing[k] & 1) && (!!(facing[k] & 0x10) || !front(k));
      if (back) {
        if (!(u8(list) & 0x80)) { return; }
        L = L.map(function (v) { return -v; });
      }
      c = light(u8(colours + k), k);
      if (back) { L = L.map(function (v) { return -v; }); }
      put8(rec + 0x216 + 2 * order, c);
      put8(rec + 0x217 + 2 * order, k);
      n = u8(list) & 0x3F;
      list += 1;
      if (n === 2) { stroke(); } else { polygon(n); }
      if (markOf[k]) { markings(k); }
      order += 1;
    }

    /* DOS: 0x1E388; record: flight.md#faces
     * The faces in the order of the model's tree, nearest first. */
    function byTree(node) {
      var k, link, seenFromFront;
      for (;;) {
        k = u8(node); link = i16(node + 1);
        seenFromFront = facing[k] & 1 ? true : facing[k] & 0x10 ? false : front(k);
        if (seenFromFront) {
          if (link > 3 || link < 0) { byTree(node + 3); }
          if (facing[k] & 4) { face(k); }
          if (link <= 0) { return; }
          node += link;
        } else {
          if (link > 0) { byTree(node + link); }
          if (facing[k] & 0x10 && facing[k] & 4) { face(k); }
          if (link <= 3 && link >= 0) { return; }
          node += 3;
        }
      }
    }

    /* DOS: 0x1E674; record: flight.md#faces */
    function front(k) {
      var f = faces + 8 * k, a = i16(f), b = i16(f + 2), c = i16(f + 4), v = at[u8(f + i16(f + 6) + 3)];
      return (far15(v.x, dot(a, b, c, MX[0], MX[1], MX[2])) + far15(v.y, dot(a, b, c, MY[0], MY[1], MY[2])) +
              far15(v.z, dot(a, b, c, MZ[0], MZ[1], MZ[2])) | 0) >= 0;
    }

    /* DOS: 0x1E7E4; record: flight.md#light */
    function light(c, k) {
      var f = faces + 8 * k, d = f + i16(f + 6), flags = u8(d), n, i, v;
      c = c + g8(0xC1C50 + (c & 0x3F)) & 0xFF;
      if (!own) { return c; }
      if ((surfaceOf & 0xFF00) === 0x4000) { c = c + g8(0xC1C1C + g16(0xEB714)) & 0xFF; }
      if (surfaceOf === target) { c = c & 0x80 | g8(0xC1C13 + g8(0xC1BEB + (c & 0x3F)) + 3 * marked); }
      smooth = 0;
      if (flags & 0x40 & SMOOTH) {
        smooth = 0x40;
        n = flags & 0x3F;
        if (n === 2) { d += 3; put8(d + 3, u8(d)); }
        for (i = 0; i < n; i += 1) {
          v = u8(d + 1 + 2 * i);
          if (flags & 0x80 || shade[v] === -1) { lightVertex(v, flags); }
        }
        if (!(c & 0x80)) { return c; }
      }
      v = dot(i16(f), i16(f + 2), i16(f + 4), L[0], L[1], L[2]);
      level = v < 0 ? 0 : v >> 11;
      return g8(0xC191B + ((c & 0x7F) << 4) - level);
    }
    /* DOS: 0x1E961; record: flight.md#light */
    function lightVertex(v, flags) {
      var p = normals + 6 * v, a = i16(p), b = i16(p + 2), c = i16(p + 4), k, s, x, y, z, d, w;
      shade[v] = dot(a, b, c, L[0], L[1], L[2]);
      if (shade[v] < 0 && flags !== 0xC2) { shade[v] = 0; }
      p = vertices + 6 * v;
      for (k = 0; k < lights.length; k += 1) {
        s = lights[k];
        x = i16(p) - s.x | 0; y = i16(p + 2) - s.y | 0; z = i16(p + 4) - s.z | 0;
        d = distance(x, y, z);
        if (d > s.power << 7) { continue; }
        if (!d) { shade[v] = 0x7FFF; return; }
        w = dot(a, b, c, trunc((x << 15) / d), trunc((y << 15) / d), trunc((z << 15) / d)) + 0x8000 | 0;
        if (w <= 0) { continue; }
        w = trunc(imul(w, s.power) / ((imul(d, d) >> 12) + 1));
        if (shade[v] + w > 0x7FFF) { shade[v] = 0x7FFF; return; }
        shade[v] += w;
      }
    }

    /* DOS: 0x5B090; record: flight.md#near-clip
     * Where an edge meets the eye's plane.  When this is the first to ask for
     * a vertex's light, the normal's words are taken without their signs. */
    function clip(b, f) {
      var p = at[b], q = at[f], t = cut(p, q), flags = u8(list - 1), s = 0;
      if (flags & 0x40) {
        [b, f].forEach(function (v) {
          var n = normals + 6 * v;
          if (shade[v] !== -1) { return; }
          shade[v] = dot(u16(n), u16(n + 2), u16(n + 4), L[0], L[1], L[2]);
          if (shade[v] < 0 && flags !== 0xC2) { shade[v] = 0; }
        });
        s = s16(shade[b] + (imul(s16(shade[f] - shade[b]), s16(t) >> 1) >> 15));
      }
      return atPlane(p, q, t, s);
    }
    function cut(p, q) {
      var a = -p.z | 0, b = q.z - p.z | 0;
      while (a & 0xFFFF0000) { a >>= 1; b >>= 1; }
      return trunc((a << 16) / b) & 0xFFFF;
    }
    function between(a, b, t) { return b < a ? a - part16(a - b, t) | 0 : a + part16(b - a, t) | 0; }
    function spread(v) { return v > LIMIT ? MOST : v < -LIMIT ? -MOST : imul(v, SCALE); }
    function atPlane(p, q, t, s) {
      return { x: spread(between(p.x, q.x, t)) + CX | 0,
               y: spread(squash(between(p.y, q.y, t))) + CY + RISE | 0, s: s };
    }

    /* DOS: 0x5B41C; record: flight.md#edges
     * The two points of a line; null when both ends are behind the eye. */
    function segment(d) {
      var a = u8(d + 2), b = u8(d + 3), p = shown[a], q;
      if (!p) {
        if (at[a].z < 0) {
          if (at[b].z < 0) { return null; }
          p = clip(a, b);
        } else { p = shown[a] = project(at[a]); }
      }
      other = p;
      q = shown[b];
      if (!q) {
        if (at[b].z < 0) { q = clip(b, a); }
        else { q = shown[b] = project(at[b]); }
      }
      return q;
    }
    var other = null;                                         // [D35EC]

    /* DOS: 0x5B578; record: flight.md#edges
     * Whether a polygon can show in the picture; its new edges are looked at. */
    function inSight(n) {
      var i;
      if (edgesOf(n)) { return true; }
      if (crosses) { for (i = 0; i < n; i += 1) { if (!shown[u8(list + 2 * i)]) { return true; } } }
      return false;
    }
    /* DOS: 0x5B658; record: flight.md#edges */
    function edgesOf(n) {
      var i, e, v, w, k, p, q, h, over = -n, left = -n, more = 0, open = 0;
      for (i = 0; i < n; i += 1) {
        v = u8(list + 2 * i); e = u8(list + 2 * i + 1); w = u8(list + 2 * i + 2);
        k = known[e];
        if (k === 0x80) { open += 1; continue; }
        if (k & 15) {
          right[e] = -right[e]; down[e] = -down[e];
          p = starts[e]; starts[e] = ends[e]; ends[e] = p;
          if (k & 1) { open += 1; over += 1; if (!over) { return false; } }
          else if (k & 2) { left += 1; if (!left) { return false; } }
          else if (k & 4) { over += 1; if (!over) { return false; } }
          else { more += 1; }
          continue;
        }
        p = shown[v];
        if (!p) {
          if (at[v].z < 0) {
            if (at[w].z < 0) { known[e] = 0x80; open += 1; continue; }
            p = clip(v, w);
          } else { p = shown[v] = project(at[v]); }
        }
        starts[e] = p;
        q = shown[w];
        if (!q) {
          if (at[w].z < 0) {
            if (at[v].z < 0) { known[e] = 0x80; open += 1; continue; }
            q = clip(w, v);
          } else { q = shown[w] = project(at[w]); }
        }
        known[e] = 0;
        ends[e] = q;
        h = q.y - p.y | 0;
        down[e] = h < 0 ? -1 : 1;
        high[e] = h < 0 ? -h : h;
        h = q.x - p.x | 0;
        right[e] = h < 0 ? -1 : 1;
        wide[e] = h < 0 ? -h : h;
        if (down[e] < 0 ? p.y < 0 || H <= q.y : q.y < 0 || H <= p.y || !high[e]) {
          known[e] |= 4;
          over += 1;
          continue;
        }
        if (right[e] < 0) { h = p; p = q; q = h; }            // p the left one
        if (q.x <= 0) { known[e] |= 2; left += 1; if (!left) { return false; } }
        else if (W > p.x) { known[e] |= 8; more += 1; }
        else { known[e] |= 1; over += 1; if (!over) { return false; } open += 1; }
      }
      return !!(more || open);
    }

    /* ---------------------------------------------------------------- edges */

    /* DOS: 0x58267 and in every tracer; record: flight.md#edge-records
     * An edge for the scan: count points from line y on, x in 24.8 and light. */
    function record(y, count) {
      var r = { p: track, count: count, id: id, order: order, second: 0, edge: edgeOf, partner: null, next: rows[y] };
      track += 8 * count;
      records.push(r);
      rows[y] = r;
      return r;
    }
    var track = 0;                                            // [EBF0C]: the points, eight bytes each
    function point(r, k, x, s) { put32(r.p + 8 * k, x); put32(r.p + 8 * k + 4, s); }
    /* DOS: 0x5818C; record: flight.md#edge-records */
    function upright(y, n, x, s) {
      var r, k;
      y = s16(y); n = s16(n);
      if (!n) { return; }
      if (y >= H) { return; }                                 // there are records for more lines, that no one reads
      if (n < 0 || y < 0) { refuse("an upright edge above the picture"); }
      r = record(y, n);
      for (k = 0; k < n; k += 1) { point(r, k, s16(x) << 8, s16(s)); }
    }

    /* DOS: 0x58238, 0x58374, 0x584B0, 0x58614; record: flight.md#tracing
     * An edge that goes more down than across; up: it is given from below. */
    function steep(y, n, x, slope, way, up) {
      var r, k, i, d, a = slope >> 1, s = shadeA, g = up ? -step : step;
      if (up) { y -= n; if (y < 0) { n += y; y = 0; } } else if (y + n > H) { n = H - y; }
      if (!n) { return; }
      r = record(y, n);
      i = up ? n - 1 : 0; d = up ? -1 : 1;
      x <<= 8;
      while (n) {
        k = Math.min(a >> 8, n); a &= 0xFF;
        n -= k;
        for (; k > 0; k -= 1, i += d) { point(r, i, x, s); s += g; }
        x = x + way * 256 | 0;
        a += slope;
      }
    }
    /* DOS: 0x58778, 0x5885C, 0x58940, 0x58A24; record: flight.md#tracing */
    function level45(y, n, x, slope, way, up) {
      var r, i, s;
      if (up) { y -= n; if (y < 0) { n += y; y = 0; } } else if (y + n > H) { n = H - y; }
      if (!n) { return; }
      r = record(y, n);
      x = (x << 8) + way * (slope >> 1) | 0;
      if (up) {
        s = shadeA - (step >> 1);
        for (i = n - 1; i >= 0; i -= 1) { point(r, i, x, s); x = x + way * slope | 0; s -= step; }
      } else {
        s = shadeA + (step >> 1);
        for (i = 0; i < n; i += 1) { point(r, i, x, s); x = x + way * slope | 0; s += step; }
      }
    }

    /* DOS: 0x59AC0, 0x59BB0, 0x58B08, 0x58D4C; record: flight.md#tracing
     * From p to q; whole and part are lines a column or columns a line. */
    function trace(isSteep, whole, part, p, q) {
      var x1 = p.x, y1 = p.y, x2 = q.x, y2 = q.y, x, from, to, far, slope;
      function swap() { var s = shadeA; shadeA = shadeB; shadeB = s; toX = -toX; }
      if (y1 >= 0 && y1 < H) {
        if (y2 >= 0 && y2 < H && y2 < y1) { swap(); x = x2; from = y2; to = y1; }
        else { x = x1; from = y1; to = y2 < 0 ? 0 : Math.min(y2, H); }
      } else if (y2 >= 0 && y2 < H) {
        swap();
        x = x2; from = y2; to = y1 < 0 ? 0 : Math.min(y1, H);
      } else {
        far = y1 < 0 ? -y1 | 0 : y1 - H | 0;
        shadeA = s16(shadeA + (y1 < 0 ? 1 : -1) * imul(step, far));
        if (!isSteep) { far = imul(whole, far) + part16(far, part) | 0; }
        else if (whole > 0xFFFF) { far = trunc(far / whole); }
        else { far = muldiv(far, 0x10000, (whole << 16) + part | 0); }
        x = x1 + (toX < 0 ? -far : far) | 0;
        from = y1 < 0 ? 0 : H;
        to = y2 < 0 ? 0 : Math.min(y2, H);
      }
      slope = (Math.min(whole, 0x7FFFFF) << 8) + (part >> 8) | 0;
      x = Math.max(-0x7F0000, Math.min(0x7F0000, x));
      (isSteep ? steep : level45)(from < to ? from : from, Math.abs(to - from), x, slope, toX < 0 ? -1 : 1, from >= to);
    }
    /* DOS: 0x5951A, 0x591C8, 0x5996E; record: flight.md#tracing */
    function traceEdge(tall, broad, p, q) {
      var half = tall >>> 1;
      if (half > broad) { over(tall, broad, true, p, q); }
      else if (half < broad) { over(broad, tall, false, p, q); }
      else { trace(true, 2, 0, p, q); }
    }
    function over(a, b, isSteep, p, q) {
      a >>>= 0; b >>>= 0;
      if (!b) { trace(isSteep, 0x7FFFFFFF, 0, p, q); }
      else { trace(isSteep, floor(a / b), floor(a % b * 65536 / b), p, q); }
    }
    /* DOS: 0x59442, 0x5990F; record: flight.md#tracing
     * Half the light's step from line to line; even when it is more than 0xFF. */
    function lightStep(lines, way) {
      var d = s16(shadeB - shadeA), minus = d < 0, v = 0;
      d = s16(minus ? -d : d) >> 1;
      if (d > lines) {
        if (lines) { v = trunc(d / lines); }
        if (v > 0xFF) { v &= 0xFFFE; }
        if (minus !== way < 0) { v = -v; }
      }
      return s16(2 * v);
    }

    /* DOS: 0x59278; record: flight.md#edges */
    function polygon(n) {
      var i, v, e, w, k, r, s, missing = 0;
      log("face", n);
      for (i = 0; i < n; i += 1) {
        v = u8(list + 2 * i); e = u8(list + 2 * i + 1); w = u8(list + 2 * i + 2);
        shadeB = shade[w]; shadeA = shade[v];
        if (shown[v] === ends[e]) { s = shadeA; shadeA = shadeB; shadeB = s; }
        if (!shown[v]) { missing += 1; }
        id = surface & 0xFF; edgeOf = e;
        k = known[e];
        if (k === 0x80 || k === 0xA0 || k & 4) {
          if (!(k & 0x20)) { gap = e; }
          continue;
        }
        if (k & 0x20) {
          r = records[traced[e]];
          if (r && r.edge === e) { r.second = order; }
          continue;
        }
        known[e] |= 0x20;
        log("edge");
        traced[e] = records.length;
        if (k & 0x50) { refuse("an edge that was measured before"); }
        if (smooth) { step = lightStep(high[e], down[e]); }
        toX = right[e]; toY = down[e];
        known[e] |= high[e] >>> 1 >= wide[e] ? 0xC0 : 0x40;
        traceEdge(high[e], wide[e], starts[e], ends[e]);
      }
      if (missing && missing !== n) { close(n); }
    }
    /* DOS: 0x59698; record: flight.md#near-clip
     * The edge along the eye's plane that closes a polygon cut there. */
    function close() {
      var k = 0, p, q, h, w;
      function cornerAt(i) { return shown[u8(list + 2 * i)]; }
      function farEnd(i, v) { var e = u8(list + 2 * i + 1); return starts[e] === v ? ends[e] : starts[e]; }
      if (cornerAt(0)) {
        do { k += 1; } while (cornerAt(k));
        p = farEnd(k - 1, cornerAt(k - 1));
        do { k += 1; } while (!cornerAt(k));
        q = farEnd(k - 1, cornerAt(k));
      } else {
        do { k += 1; } while (!cornerAt(k));
        p = farEnd(k - 1, cornerAt(k));
        do { k += 1; } while (cornerAt(k));
        q = farEnd(k - 1, cornerAt(k - 1));
      }
      shadeA = p.s; shadeB = q.s;
      h = q.y - p.y | 0;
      toY = h < 0 ? -1 : 1;
      if (h < 0) { h = -h | 0; if (p.y < 0 || H <= q.y) { return; } }
      else if (!h || q.y < 0 || H <= p.y) { return; }
      w = q.x - p.x | 0;
      toX = w < 0 ? -1 : 1;
      if (w < 0) { w = -w | 0; }
      if (!gap) { gap = freeEdge(); }
      edgeOf = gap & 0xFF;
      if (smooth) { step = lightStep(h, toY); }
      known[edgeOf] |= 0x20;
      traced[edgeOf] = records.length;
      traceEdge(h, w, p, q);
      gap = 0;
    }
    /* DOS: 0x59A78; record: flight.md#near-clip */
    function freeEdge() {
      var k;
      for (k = 0; k < edges; k += 1) { if (!(known[k] & 0x2A)) { return k; } }
      return edges - 1;
    }

    /* ---------------------------------------------------------- thin things */

    /* DOS: 0x1F328; record: flight.md#lines
     * A face of two points: a line whose width shrinks with the distance. */
    function stroke() {
      var e = u8(list + 4), a = u8(list + 2), b = u8(list + 3), z, w, was = single;
      log("line");
      lineA = shade[a]; lineB = shade[b];
      z = trunc(at[a].z / 2) + trunc(at[b].z / 2) | 0;
      w = imul(u16(list), LINES) & 0xFFFF;
      if (z > 0) { z >>= 8; if (z > 0) { w = floor(w / (z & 0xFFFF)); } }
      id = surface & 0xFF; edgeOf = e;
      thin(copy(starts[e]), copy(ends[e]), w + 1 & 0xFFFF);
      single = was;
    }
    function copy(p) { return { x: p.x, y: p.y, s: p.s }; }

    /* DOS: 0x1D81C; record: flight.md#lines */
    function strokes(m) {
      var k, p, q, z, w, n;
      points = u8(m + 2); edges = u8(m + 3);
      for (k = 0; k < points; k += 1) { shown[k] = null; shade[k] = -1; }
      for (k = 0; k < 4; k += 1) { known[k] = 0; }
      normals = m + 4 + 6 * points;
      if (!transform(m + 4, points, false)) { return; }
      p = m + 4 + 6 * points;
      n = edges || 0x10000;
      for (k = 0; k < n; k += 1, p += 5) {
        list = p + 1;
        q = segment(p);
        if (!q) { continue; }
        freeSurface(u8(p + 4), wx >> 5, wy >> 5, wz >> 5);
        id = single + 0x80 & 0xFF; edgeOf = kindOf & 0xFF;
        z = (at[u8(p + 2)].z >> 1) + (at[u8(p + 3)].z >> 1) >> 8;
        w = imul(u16(p), LINES) & 0xFFFF;
        if (z > 0) { w = trunc(w / z); }
        thin(copy(q), copy(other), w + 1 & 0xFFFF);
      }
    }
    /* DOS: 0x1D8F7, 0x58FBC; record: flight.md#lines */
    function freeSurface(c, x, y, z) {
      singleColour[single] = c; singleOf[single] = surfaceOf; singleAt[single] = surface & 0xFF;
      singleX[single] = x; singleY[single] = y; singleZ[single] = z;
    }

    /* DOS: 0x1C6D0; record: flight.md#lines
     * A line w wide from p to q: four edges. */
    function thin(p, q, w) {
      var h = p.y - q.y | 0, d = p.x - q.x | 0, sy = h < 0 ? -1 : 1, sx = d < 0 ? -1 : 1, side = 0, half, done, t, sideShade;
      function along(v) { return muldiv(v, h, d); }
      function carry(v) { v = imul(step, v); shadeA = s16(shadeA + v); lineA = s16(lineA + v); sideShade = s16(sideShade + v); }
      function flat() { over(d, h, false, q, p); }
      if (h < 0) { h = -h | 0; }
      if (d < 0) { d = -d | 0; }
      if (sy < 0 ? -w > q.y || w + H <= p.y : -w > p.y || w + H <= q.y) { return; }
      if (sx < 0 ? -w >= q.x || w + W <= p.x : -w >= p.x || w + W <= q.x) { return; }
      if (single === 0x6F) { return; }
      single += 1;
      shadeA = sideShade = Math.max(lineA, 0);
      shadeB = Math.max(lineB, 0);
      if (lineA === (lineB & 0xFFFF)) { lineA = lineB = 0; }
      toX = sx; toY = sy;
      if (d < h) {                                            // more down than across
        step = 0;
        if (lineA !== lineB) { step = thinStep(shadeB - shadeA, h, sy, false); }
        if (p.y < 0 && q.y < 0 || H <= q.y && H <= p.y) { return; }
        half = s16(w + 1 & 0xFFFF) >> 1 & 0x7FFF;
        q.x = q.x - half | 0; p.x = p.x - half | 0;
        if (q.x < 0 ? p.x < 0 && p.x <= -w && -w >= q.x : W <= q.x && p.x >= W) { return; }
        traceEdge(h, d, q, p);
        toX = sx; toY = sy;
        shadeA = half; shadeB = Math.max(lineB, 0);
        q.x = q.x + w | 0; p.x = p.x + w | 0;
        traceEdge(h, d, q, p);
        return;
      }
      if (p.x < 0 && q.x < 0 || W <= q.x && W <= p.x) { return; }
      if (lineA !== (lineB & 0xFFFF)) { step = thinStep(shadeB - shadeA, h, sy, false); }
      else { side = thinStep(lineA - shadeA, w, 1, true); step = 0; }
      if (q.x < 0) { t = along(-q.x); t = sy < 0 ? -t : t; q.y = q.y + t | 0; carry(t); q.x = 0; }
      else if (q.x > W) { t = along(q.x - W); t = sy < 0 ? -t : t; q.y = q.y + t | 0; carry(t); q.x = W; }
      if (p.x < 0) { t = along(-p.x); t = sy < 0 ? t : -t; p.y = p.y + t | 0; carry(t); p.x = 0; }
      else if (p.x > W) { t = along(p.x - W); t = sy < 0 ? t : -t; p.y = p.y + t | 0; carry(t); p.x = W; }
      half = s16((w + 1 & 0xFFFF) >> 1);
      q.y = q.y - half | 0; p.y = p.y - half | 0;
      done = 0;
      if (q.y < 0 ? p.y >= 0 : q.y < H || p.y < H) {
        done = 2;
        if (h) { done = -1; flat(); }
      }
      toX = sx; toY = sy;
      [q, p].forEach(function (c) {
        var y = c.y, n;
        if (y < 0) {
          y = y + w | 0;
          if (y >= 0) { sideShade = s16(sideShade + imul(side, w - y)); upright(0, Math.min(y, H), c.x, sideShade); }
        } else if (y < H) { upright(y, Math.min(s16(H - y), w), c.x, sideShade); }
      });
      q.y = q.y + w | 0; p.y = p.y + w | 0;
      if (q.y < 0 ? p.y < 0 : q.y >= H && p.y >= H) { return; }
      shadeA = Math.max(lineA, 0); shadeB = Math.max(lineB, 0);
      if (h && done !== 2) { flat(); }
    }
    /* DOS: 0x1C912, 0x1C988, 0x1D172; record: flight.md#lines */
    function thinStep(d, by, way, unsigned) {
      var minus, v;
      d = s16(d);
      minus = d < 0;
      v = s16((minus ? -d : d) >> 1);
      if (v > by) {
        if (by) { v = unsigned ? floor((v & 0xFFFF) / by) : trunc(v / s16(by)); }
        if (v & 0xFF00) { v &= ~1; }
        if (minus !== way < 0) { v = -v; }
      }
      return s16(2 * v);
    }

    /* DOS: 0x1EC68; record: flight.md#marks
     * What is painted on a face: lines and polygons at places between its
     * corners, each only while the ship is near enough. */
    function markings(k) {
      var wasSingle = single, wasKind = kindOf, n, left, p, c, w, count, i, r, v;
      kindOf = markOf[k];
      p = markAt[kindOf];
      n = u8(p); left = n;
      p += n + 1;
      if (n * 32 + used <= 0xC000) {
        single = 0x7F;
        for (;;) {
          if (u8(p) === 0xFF) {
            if (at[u8(list)].z > i32(p + 1)) { break; }
            p += 5;
          }
          c = u8(p); p += 1; w = 0; count = c;
          if (c > 0x10) { w = imul(c - 0x10, LINES) & 0xFFFF; count = 2; }
          if (near || count === 2) { p = markInSpace(p, count, w); }
          else { p = markInPicture(p, count); }
          left -= 1;
          if (!left) { break; }
          single = 0x7F - n + left;
        }
        markRecord[kindOf] = used;
        r = POOL + used;
        put8(r, surface); put8(r + 1, order);
        p = markAt[kindOf] + 1;
        for (i = 0; i < n; i += 1) {
          c = u8(p + i);
          if (surfaceOf === target) {
            v = (g8(0xC1C13 + g8(0xC1BEB + (c & 0x3F)) + 3 * marked) << 4) - level & 0xFFFF;
            c = g8(0xC191B + v) - (c >> 6 & 3);
          } else if (smooth) { c = c + g8(0xC1C50 + (c & 0x3F)); }
          else { c = g8(0xC191B + (((c & 0x3F) << 4) - level & 0xFFFF)) - (c >> 6 & 3); }
          put8(r + 2 + i, c);
        }
        for (i = 0; i < 16; i += 1) { put8(r + 0x12 + i, 0); }
        used += 0x22;
      }
      single = wasSingle; kindOf = wasKind;
    }
    function markInSpace(p, count, w) {
      var i, c = [], a, v, b, z;
      for (i = 0; i < count; i += 1, p += 3) {
        a = list + u8(p);
        v = at[u8(a)];
        c[i] = { x: v.x, y: v.y, z: v.z };
        [[-2, 1], [2, 2]].forEach(function (s) {
          var by = u8(p + s[1]);
          if (!by) { return; }
          b = at[u8(a + s[0])];
          c[i].x = c[i].x + (imul(by, b.x - v.x) >> 5) | 0;
          c[i].y = c[i].y + (imul(by, b.y - v.y) >> 5) | 0;
          c[i].z = c[i].z + (imul(by, b.z - v.z) >> 5) | 0;
        });
      }
      inFront(c, count === 2);
      if (count !== 2 || !loose.length) { freePolygon(); return p; }
      id = single + 0x80 & 0xFF; edgeOf = kindOf & 0xFF;
      z = trunc((c[0].z + c[1].z | 0) / 2);
      if (z > 0) { z >>= 8; if (z > 0) { w = floor(w / (z & 0xFFFF)); } }
      thin(loose[1], loose[0], w + 1 & 0xFFFF);
      return p;
    }
    function markInPicture(p, count) {
      var i;
      begin();
      for (i = 0; i < count; i += 1, p += 3) {
        (function () {
          var a = list + u8(p), v = shown[u8(a)], x = v.x, y = v.y;
          [[-2, 1], [2, 2]].forEach(function (s) {
            var by = u8(p + s[1]), b = shown[u8(a + s[0])];
            if (!by) { return; }
            x = x + (imul(by, b.x - v.x) >> 5) | 0;
            y = y + (imul(by, b.y - v.y) >> 5) | 0;
          });
          add({ x: x, y: y, s: 0 });
        }());
      }
      looseCount = count;
      freePolygon();
      return p;
    }

    /* DOS: 0x5ABF8, 0x5AD28, 0x5ADF8, 0x5AE30; record: flight.md#marks
     * A polygon of its own in the picture, with its outermost points. */
    var loose = [], looseCount = 0, sameX = 0, sameY = 0, first = null, last = null, top = null, bottom = null;
    function begin() { loose = []; sameX = sameY = 0; first = last = top = bottom = null; }
    function add(p) {
      loose.push(p);
      if (!first) { first = last = top = bottom = p; sameX = sameY = 1; return; }
      if (p.x > first.x) { if (p.x > last.x) { last = p; } } else if (p.x < first.x) { first = p; } else { sameX += 1; }
      if (p.y > top.y) { if (p.y > bottom.y) { bottom = p; } } else if (p.y < top.y) { top = p; } else { sameY += 1; }
    }
    function inFront(c, open) {
      begin();
      looseCount = c.length;
      c.forEach(function (p, i) {
        var a, b;
        if (p.z >= 0) { add(project(p)); return; }
        looseCount -= 1;
        a = i ? c[i - 1] : open ? null : c[c.length - 1];
        b = i + 1 < c.length ? c[i + 1] : open ? null : c[0];
        if (a && a.z >= 0) { looseCount += 1; add(atPlane(p, a, cut(p, a), 0)); }
        if (b && b.z >= 0) { looseCount += 1; add(atPlane(p, b, cut(p, b), 0)); }
      });
    }

    /* DOS: 0x58F4C; record: flight.md#marks */
    function freePolygon() {
      var p, q, y, n, h, w, i;
      if (!loose.length) { return; }                          // behind the eye; the original leaves an edge without lines
      if (bottom.y < 0 || last.x < 0 || H <= top.y || W <= first.x || single === 0x6F) { return; }
      singleColour[single] = soloColour; singleAt[single] = surface & 0xFF; singleOf[single] = surfaceOf;
      singleZ[single] = 0x8001;
      id = single + 0x80 & 0xFF; edgeOf = kindOf & 0xFF;
      single += 1;
      if (looseCount === sameX) {
        y = top.y < 0 ? 0 : s16(top.y);
        n = s16((bottom.y >= 0 && H > bottom.y ? bottom.y : H) - y);
        upright(y, n, bottom.y & 0xFF, bottom.y);
        upright(y, n, bottom.y + 1 & 0xFF, bottom.y + 1);
        return;
      }
      if (looseCount === sameY) {
        upright(top.y, 1, first.x, 0);
        upright(top.y, 1, last.x, 0);
        return;
      }
      i = loose.indexOf(top);
      q = top;
      do {
        p = q;
        i = (i + 1) % loose.length;
        q = loose[i];
        h = q.y - p.y | 0;
        toY = h < 0 ? -1 : 1;
        if (h < 0) { h = -h | 0; if (p.y < 0 || H <= q.y) { continue; } }
        else if (!h || q.y < 0 || H <= p.y) { continue; }
        w = q.x - p.x | 0;
        toX = w < 0 ? -1 : 1;
        if (w < 0) { w = -w | 0; }
        traceEdge(h, w, p, q);
      } while (q !== top);
    }

    /* ----------------------------------------------------------------- scan */

    var EMPTY = g8(0xC5504);                                  // the colour of space; 0 leaves the picture alone
    var SCREEN = g32(0xCDDEC), BACK = g32(0xD4C0C);           // the picture, and where sprites are drawn first
    var active = null;                                        // [F4FEC]: the edges on this line, from the left
    var y = 0, row = 0;                                       // [F4F9C] [F4F90]
    var mask = 0, seg = 0, end = 0;                           // the cockpit's outline: [F5002], negative: covered; its end
    var from = 0, to = 0;                                     // [F4F94] [F4FA8]
    var current = 0, depth = 0, level2 = 0;                   // [F4FF2] [F4FF8] [F5003]
    var UNKNOWN = 0xFFFF;
    var where = new Uint8Array(256), stack = new Uint16Array(256);   // [EE110] [EFF10]: the surfaces under the first
    var openFaces = new Uint8Array(256), openFace = new Uint8Array(256), openEdge = new Array(256);   // [F0690] [F0010] [F0710]
    var event = null, eventId = 0, eventX = 0, eventS = 0, eventOrder = 0, eventSecond = 0;
    var marksOpen = 0;                                        // [D4050]

    function stretch() {                                      // DOS: 0x62A72 and eight more; record: flight.md#outline
      var a = u8(mask);
      mask += 1;
      if (!a) {
        a = u8(mask); mask += 1;
        if (!a) { a = u8(mask) + 0x100; mask += 1; }
        a += 0xFF;
      }
      return a;
    }
    function nextStretch() {
      var a = stretch();
      seg = s8(-seg);
      end += a;
      return a;
    }

    /* DOS: 0x626C0; record: flight.md#scan */
    function scan() {
      var LEFT = g32(0xCDDF0), RIGHT = g32(0xCDDF4), r, x, done, k;
      var lineStep = g32(0xEB150);
      active = null;
      row = 0;
      where.fill(0); openFaces.fill(0);
      marksOpen = 0;
      mask = POOL + g16(0xCDDE6);
      for (y = 0; y < H; y += 1, row += lineStep) {
        advance();
        depth = 0; current = 0; level2 = 0;
        seg = i8(mask); mask += 1;
        end = stretch();
        if (seg < 0 && W <= end) { continue; }
        r = active;
        if (r) {                                              // space that was covered on the left
          x = i32(r.p) >> 8;
          k = i32(LEFT + 4 * y);
          if (x > k && W > k) {
            from = k;
            while (from >= end) { nextStretch(); }
            if (seg < 0) { from = end; if (W <= end) { continue; } }
            while (x >= end) {
              if (end >= W) { x = W; break; }
              if (seg < 0) { from = end; } else { to = end; paint(); }
              nextStretch();
            }
            if (seg < 0) { from = end; } else { to = x; paint(); }
            if (W <= from) { continue; }
          } else { x = Math.max(0, Math.min(x, W)); }
          put32(LEFT + 4 * y, x);
        }
        from = i32(LEFT + 4 * y);
        while (from >= end) { nextStretch(); }
        if (seg < 0) { from = end; if (W <= end) { continue; } }
        done = false;
        for (r = active; r && !done; r = r.next) {
          event = r; eventId = r.id; eventOrder = r.order; eventSecond = r.second;
          x = eventX = i32(r.p) >> 8;
          eventS = i32(r.p + 4) >> 1;
          while (x >= end) {
            if (seg > 0) {
              to = end;
              seg = s8(-seg);
              paint();
              if (end >= W) { done = true; break; }
              k = stretch();
              from += k; end += k;
              if (end >= W) { done = true; break; }
            } else {
              seg = s8(-seg);
              if (current === UNKNOWN) { current = under(); }
              where[current] = 0xFF;
              end += stretch();
            }
          }
          if (done) { break; }
          to = x;
          meet();
        }
        if (!done) { event = null; eventId = 0; }
        if (done) { put32(RIGHT + 4 * y, W); }
        else { rest(RIGHT + 4 * y); }
        if (marksOpen) { closeMarks(); }
        if (current !== UNKNOWN) { where[current] = 0; if (current < 0x80) { openFaces[current] = 0; } }
        for (; depth; depth -= 1) {
          k = stack[depth];
          where[k] = 0;
          if (k < 0x80) { openFaces[k] = 0; }
        }
      }
    }
    /* DOS: 0x62EC3; record: flight.md#scan
     * From the last edge to the right border. */
    function rest(right) {
      var x;
      while (end < W) {
        if (seg < 0) { from = end; }
        else {
          if (current === UNKNOWN) { current = under(); }
          if (!current) { break; }
          to = end; paint();
        }
        nextStretch();
      }
      if (seg < 0) { put32(right, W); return; }
      if (current === UNKNOWN) { current = under(); }
      if (current) { to = W; paint(); put32(right, W); return; }
      x = i32(right);                                         // only what was not space in the last picture
      put32(right, from);
      while (end < W) {
        if (seg < 0) { from = end; }
        else if (end < x) { to = end; paint(); }
        else if (from < x) { to = x; paint(); }
        nextStretch();
      }
      if (seg > 0) {
        if (end < x) { to = end; paint(); }
        else if (x > from) { to = x; paint(); }
      }
    }

    /* DOS: 0x627F1; record: flight.md#scan
     * The next line's edges in order; new ones after those at the same place. */
    function advance() {
      var r, prev, swapped, next, fresh, a;
      prev = null;
      for (r = active; r; r = r.next) {
        r.count -= 1;
        if (!r.count) { if (prev) { prev.next = r.next; } else { active = r.next; } }
        else { r.p += 8; prev = r; }
      }
      do {                                                    // a bubble sort, as they are nearly sorted
        swapped = false; prev = null; r = active;
        while (r && r.next) {
          next = r.next;
          if (i32(next.p) < i32(r.p)) {
            swapped = true;
            if (prev) { prev.next = next; } else { active = next; }
            r.next = next.next; next.next = r;
            prev = next;
          } else { prev = r; r = next; }
        }
      } while (swapped);
      fresh = rows[y];
      while (fresh) {
        next = fresh.next;
        prev = null;
        for (a = active; a && i32(a.p) < i32(fresh.p); a = a.next) { prev = a; }
        fresh.next = a;
        if (prev) { prev.next = fresh; } else { active = fresh; }
        fresh = next;
      }
    }

    /* DOS: 0x64088; record: flight.md#runs
     * A run of the first surface, from `from` up to `to`. */
    function paint() {
      var c, rec, r, p, x, lit, a, b, width, start, by, ramp, error, k, n, out, v;
      if (to <= from) { return; }
      log("run", y, from, to, current, SCREEN, row);
      out = SCREEN + row;
      if (!current) { c = EMPTY; }
      else if (current >= 0x80) { c = singleColour[current - 0x80]; }
      else {
        rec = POOL + recordAt[current];
        c = u8(rec + 0x216 + 2 * openFace[current]);
      }
      if (!current || current >= 0x80 || c >= 0x40) {
        log("flat", c);
        if (c) { memory.fill(c, out + from, out + to); }
        else if (EMPTY) { for (k = from; k < to; k += 1) { memory[out + k] = memory[BACK + y * W + k]; } }
        from = to;
        return;
      }
      r = openEdge[current];
      if (current === eventId && (openFace[current] === eventOrder || openFace[current] === eventSecond)) {
        x = eventX; lit = eventS;
      } else {
        p = r.partner;
        if (p && !p.count) { p = null; }
        if (!p) {
          for (p = event; p; p = p.next) {
            if (p.id === current && (openFace[current] === p.order || openFace[current] === p.second)) { break; }
          }
          r.partner = p;
        }
        if (p) { x = i32(p.p) >> 8; lit = i32(p.p + 4) >> 1; }
        else { x = g32(0xEB148); lit = i32(r.p + 4) >> 1; }
      }
      k = i32(r.p) >> 8;
      width = x - k | 0;
      a = 0x3F - (i32(r.p + 4) >> 9 & 0x3F) << 9;
      b = 0x3F - (lit >> 8 & 0x3F) << 9;
      start = a; by = b - a;
      ramp = 0xC191C + data + 16 * (c - 1);
      if (by) {
        if (width) { by = trunc(by / width); }
        if (k < from) { start = start + imul(from - k, by) | 0; }
        error = (y & 1) << 10;
        log("shaded", start, by, ramp, y & 1);
        for (n = from; n < to; n += 1) {
          v = error + start | 0;
          start = start + by | 0;
          error = v & 0x7FF;
          v >>= 11;
          memory[out + n] = memory[ramp + (v === 16 ? 15 : v)];
        }
      } else {
        log("even", start, ramp, y & 1, a);
        if (a >> 11 === 15 || !(a & 0x7FF)) { memory.fill(memory[ramp + (a >> 11)], out + from, out + to); }
        else {
          v = (y & 1) << 10;
          for (n = from; n < to; n += 1) {
            v += start;
            memory[out + n] = memory[ramp + (v >> 11)];
            v &= 0x7FF;
          }
        }
      }
      from = to;
    }

    /* DOS: 0x633DC; record: flight.md#scan
     * An edge: its surface begins, ends, or shows another face. */
    function meet() {
      var n = eventId, slots, o = eventOrder, s = eventSecond, k;
      function slot(i) { return i32(slots + 4 * i); }
      function setSlot(i, v) { put32(slots + 4 * i, v); }
      function closeRun() { if (current === n && seg >= 0) { paint(); } }
      function show(i, r) { openFace[n] = i; openEdge[n] = r; }
      function another(i, limit) {                            // another face of it that is still open here
        var r;
        for (; i < limit; i += 1) {
          if (slot(i) === y) {
            for (r = active; r; r = r.next) {
              if (r.id === n && (r.order === i || r.second === i)) { show(i, r); return i; }
            }
          }
        }
        return i;
      }
      if (n >= 0xF0) { mark(); return; }
      if (n >= 0x80) { if (where[n]) { leave(); } else { enter(); } return; }
      slots = POOL + recordAt[n] + 0x18;
      if (!openFaces[n]) {
        setSlot(o, y); show(o, event); openFaces[n] += 1;
        if (s) { setSlot(s, y); openFaces[n] += 1; if (s < o) { openFace[n] = s; } }
        enter();
        return;
      }
      if (openFaces[n] === 1) {
        if (slot(o) === y) {
          setSlot(o, y - 1);
          if (!s) { openFaces[n] = 0; leave(); return; }
          closeRun(); setSlot(s, y); show(s, event);
          return;
        }
        setSlot(o, y);
        if (!s) {
          openFaces[n] += 1;
          if (openFace[n] > o) { closeRun(); show(o, event); }
        } else if (slot(s) === y) {
          closeRun(); setSlot(s, y - 1); show(o, event);
        } else {
          setSlot(s, y); openFaces[n] += 2;
          k = s <= o ? s : o;
          if (openFace[n] > k) { closeRun(); show(k, event); }
        }
        return;
      }
      if (slot(o) !== y) {
        setSlot(o, y);
        if (openFace[n] > o) { closeRun(); show(o, event); }
        openFaces[n] += 1;
      } else {
        setSlot(o, y - 1);
        openFaces[n] -= 1;
        if (openFace[n] === o) {
          closeRun();
          if (s && s < o) { openFaces[n] += 1; setSlot(s, y); show(s, event); return; }
          k = o;
          if (s) {
            k = another(o, s);
            if (k < s) {
              if (slot(s) === y) { setSlot(s, y - 1); openFaces[n] -= 1; } else { setSlot(s, y); openFaces[n] += 1; }
              return;
            }
            if (slot(s) !== y) { setSlot(s, y); show(s, event); openFaces[n] += 1; return; }
            setSlot(s, y - 1);
            openFaces[n] -= 1;
            if (!openFaces[n]) { leave(); return; }
            k += 1;
          }
          if (another(k, 0x80) < 0x80) { return; }
        }
      }
      if (!s) { return; }
      if (slot(s) !== y) {
        setSlot(s, y);
        if (openFace[n] > s) { closeRun(); show(s, event); }
        openFaces[n] += 1;
        return;
      }
      setSlot(s, y - 1);
      openFaces[n] -= 1;
      if (openFace[n] !== s) { return; }
      closeRun();
      another(s, 0x80);
    }

    /* DOS: 0x63CD0; record: flight.md#scan */
    function leave() {
      var n = eventId, p = where[n];
      where[n] = 0;
      if (n === current) {
        if (level2) {
          if (seg >= 0) { paint(); }
          current = stack[depth];
          where[current] = 0xFF;
          level2 -= 1; depth -= 1;
        } else if (seg < 0) { current = depth ? UNKNOWN : 0; }
        else { paint(); current = under(); where[current] = 0xFF; }
      } else if (n === 0x80 && current && current !== UNKNOWN) {
        where[n] = p;
        stack[p] = n;
        if (seg < 0) { current = depth ? UNKNOWN : 0; }
        else { paint(); current = under(); where[current] = 0xFF; }
      } else { take(p); }
    }
    function take(p) {                                        // out of the stack
      if (p !== depth) { stack[p] = stack[depth]; level2 = 0; where[stack[p]] = p; }
      else if (level2) { level2 -= 1; }
      depth -= 1;
    }
    function put(n) { depth += 1; stack[depth] = n; where[n] = depth; }

    /* DOS: 0x63E78; record: flight.md#scan */
    function enter() {
      var n = eventId, t;
      if (!current) {
        where[0] = 0;
        if (seg >= 0) { paint(); }
        current = n;
        where[n] = 0xFF;
        return;
      }
      if (current !== UNKNOWN && nearer(n, current) === n) {
        put(current);
        level2 += 1;
        if (seg >= 0) { paint(); }
        current = n;
        where[n] = 0xFF;
        return;
      }
      put(n);
      level2 = 0;
      if (n !== 0x80 || depth === 1 || current === UNKNOWN) { return; }
      t = eventId = under();
      if (nearer(t, current) === t) {
        put(current);
        if (seg >= 0) { paint(); }
        current = t;
        where[t] = 0xFF;
      } else { put(t); }
    }

    /* DOS: 0x64668; record: flight.md#order
     * The first of the surfaces under the current one, out of the stack. */
    function under() {
      var k, n;
      if (!depth) { return 0; }
      n = stack[depth];
      for (k = depth - 1; k > 0; k -= 1) { n = nearer(n, stack[k]); }
      take(where[n]);
      return n;
    }

    /* DOS: 0x64720; record: flight.md#order */
    function nearer(a, b) {
      var p, q, k, lo, hi, s, o, c, v;
      if (a === 0x80) { return b; }
      if (b === 0x80) { return a; }
      if (a < 0x80 && b < 0x80) {
        p = POOL + recordAt[a]; q = POOL + recordAt[b];
        if (u16(p + 0xC) === u16(q + 0xC)) { return a >= b ? b : a; }
        for (k = 0x12; k < 0x17; k += 1) { if (u8(q + k) === a) { return b; } }
        for (k = 0x12; k < 0x17; k += 1) { if (u8(p + k) === b) { return a; } }
        for (k = 0; k < 6; k += 2) {                          // apart along an axis, and the eye beside one
          hi = i16(q + 6 + k); lo = i16(p + k);
          if (hi <= lo) { if (lo < 0) { return a; } if (hi >= 0) { return b; } }
          lo = i16(q + k); hi = i16(p + 6 + k);
          if (lo >= hi) { if (hi >= 0) { return a; } if (lo < 0) { return b; } }
        }
        return byPlane(p, a, q, b) === a ? a : b;
      }
      if (a > 0x80 && b > 0x80) {
        if (where[0x80]) {
          if (singleOf[b - 0x80] === 0x1000) { return a; }
          if (singleOf[a - 0x80] === 0x1000) { return b; }
        }
        return a < b ? b : a;
      }
      c = a > 0x80 ? a : b; o = a > 0x80 ? b : a; s = c - 0x80;
      if (singleZ[s] === -0x8000) { return o; }
      p = POOL + recordAt[o];
      if (where[0x80] && u8(p + 0xD) === 0x10) { return c; }
      if (singleZ[s] === -0x7FFF) { return o; }
      if (singleOf[s] === u16(p + 0xC)) { return o >= singleAt[s] ? c : o; }
      for (k = 0; k < 3; k += 1) {
        v = [singleX, singleY, singleZ][k][s];
        lo = i16(p + 2 * k); hi = i16(p + 6 + 2 * k);
        if (v <= lo) { return lo >= 0 ? c : o; }
        if (v >= hi) { return hi >= 0 ? o : c; }
      }
      return c;
    }

    /* DOS: 0x1BBF4, 0x52EA0; record: flight.md#order
     * Two meshes whose boxes meet: on which side of the first one's open face
     * the eye is, and the other object. */
    function byPlane(ra, a, rb, b) {
      var A = side(ra, a), B = side(rb, b), tag, C, O, d, e, w, count = 0, k, m, o, c, turned, f, n, v, p1, p2, one, two;
      if (g32(0xD0E08)) { return a; }
      function side(r, n) {
        var obj = u16(r + 0xC), objectAt = OBJECTS + OBJECT * (obj & 0xFF);
        return { n: n, obj: obj, high: obj >> 8, low: obj & 0xFF, part: u16(r + 0xE), face: u8(r + 0x217 + 2 * openFace[n]),
                 at: objectAt, ext: i32(objectAt + 0x54), p: [i32(objectAt + 6), i32(objectAt + 0xA), i32(objectAt + 0xE)],
                 type: u8(objectAt + 4) === 0x59 ? u8(objectAt + 0x32) : u8(objectAt + 4) };
      }
      function apart(s) { return [0x10, 0x20, 0x30, 0x38, 0x78].indexOf(s.high) >= 0; }
      function joined(s, t) {
        return s.low < 0x20 && (u16(s.ext + 0x3E) === t.low || u16(s.ext + 0x3E) === t.obj ||
          u8(s.ext + 0x61) === 0x12 && u8(s.ext + 0x62) === 2 && u16(s.ext + 0x2C) === t.low);
      }
      if (apart(A)) { return b; }
      if (apart(B)) { return a; }
      if (A.high !== 0 && A.high !== 0x70 || B.high !== 0 && B.high !== 0x70) { refuse("the order of parts of two targets"); }
      A.r = g16(0xCBBC8 + TYPE * A.type); B.r = g16(0xCBBC8 + TYPE * B.type);
      if (!A.high && A.low >= 0x20) { if (!B.high && B.low >= 0x20) { return b; } A.r = 0; }
      else if (!B.high && B.low >= 0x20) { B.r = 0; }
      tag = joined(B, A) ? 2 : joined(A, B) ? 1 : 0;
      if (tag === 2 || tag === 0 && A.high !== 0x70 && (A.r <= B.r || B.high === 0x70)) { C = B; O = A; }
      else { C = A; O = B; }
      ext = C.ext;
      d = [O.p[0] - C.p[0] | 0, O.p[1] - C.p[1] | 0, O.p[2] - C.p[2] | 0];
      e = [cam.x - C.p[0] | 0, cam.y - C.p[1] | 0, cam.z - C.p[2] | 0];
      w = d.map(function (v) { v >>= 14; return (v & 0x8000 ? -v : v) & 0xFFFF; });
      do {
        d = d.map(half); e = e.map(half); w = w.map(half);
        count += 1;
      } while (w[0] || w[1] || w[2]);
      function half(v) { return v >> 1; }
      function inModel(v) {
        var x = s16(v[0]), y1 = s16(v[1]), z = s16(v[2]), t = C.at;
        return [dot(i16(t + 0x48), i16(t + 0x4A), i16(t + 0x4C), x, y1, z),
                -dot(i16(t + 0x42), i16(t + 0x44), i16(t + 0x46), x, y1, z),
                dot(i16(t + 0x4E), i16(t + 0x50), i16(t + 0x52), x, y1, z)];
      }
      d = inModel(d); e = inModel(e);
      count += C.high === 0x70 ? -1 : 1;
      if (tag) {
        model(O.type);
        k = i16(head + 0x1A) >> 1;
        o = g8(0xCBBD7 + TYPE * O.type);
        c = g8(0xCBBD7 + TYPE * C.type);
        if (gi16(0xC7B84 + 236 * o) === k) {
          model(C.type);
          k = i16(head + 0x14);
          if (gi16(0xC7B88 + 236 * c) === k >> 1) { return s16(e[2]) >= k >> (count & 31) ? C.n : O.n; }
        }
      }
      model(C.type);
      c = comps + 64 * C.part;
      orient(u16(C.at + 0x22), u16(C.at + 0x20), u16(C.at + 0x1E), C.at);
      turned = u8(ext + C.part + 0x1CA);
      if (turned && (u16(c + 0x32) || g8(0xEB29C))) { movePart(turned << 8, c); }
      m = componentMesh(c, i32(ext + 0x16));
      f = u8(m + 4);
      f = f <= C.face ? f - 1 : C.face;
      v = m + 0x11 + u8(m + 4);
      n = v + 12 * u8(m + 2) + 8 * f;
      k = v + 6 * u8(n + i16(n + 6) + 1);
      one = []; two = [];
      for (o = 0; o < 3; o += 1) {
        p1 = k + 2 * o;
        while ((u16(p1) & 0xFF00) === 0x7F00) { p1 -= 6 * ((u16(p1) & 0xFF) >> 1); }
        p2 = i16(p1) >> (count & 31);
        one[o] = s16(d[o] - p2); two[o] = s16(e[o] - p2);
      }
      p1 = dot(i16(n), i16(n + 2), i16(n + 4), one[0], one[1], one[2]);
      p2 = dot(i16(n), i16(n + 2), i16(n + 4), two[0], two[1], two[2]);
      return s16(p1 ^ p2) >= 0 ? O.n : C.n;
    }

    /* DOS: 0x633E6; record: flight.md#marks
     * The border of something painted on a face: the face's colour becomes the
     * mark's, or that of the mark under it. */
    function mark() {
      var k = event.edge, r = POOL + markRecord[k], n = 0x100 - eventId & 0xFF, b = u8(r + 0x12), p = r + 0x12, t, next;
      function swap(i, j) { var v = u8(r + 1 + i); put8(r + 1 + i, u8(r + 1 + j)); put8(r + 1 + j, v); }
      if (n < b) {                                            // under the first: in or out of the list
        t = n;
        for (;;) {
          do { p += 1; b = u8(p); } while (t < b);
          if (t === b) {
            do { b = u8(p + 1); put8(p, b); p += 1; } while (b);
            return;
          }
          put8(p, t);
          t = b;
          if (!t) { return; }
        }
      }
      if (n === b) {
        t = u8(r + 0x13);
        if (!t) { put8(r + 0x12, 0); markOf[k] = 0; marksOpen -= 1; }
        else {
          do { b = u8(p + 1); put8(p, b); p += 1; } while (b);
          swap(n, t);
        }
      } else {
        t = b; next = n;
        do { b = u8(p); put8(p, next); next = b; p += 1; } while (b);
        if (!t) { marksOpen += 1; markOf[k] = 1; } else { swap(t, n); n = t; }
      }
      if (current === u8(r) && openFace[current] === u8(r + 1)) { paint(); }
      p = POOL + recordAt[u8(r)] + 0x216 + 2 * u8(r + 1);
      t = u8(p);
      put8(p, u8(r + n + 1));
      put8(r + n + 1, t);
    }
    /* DOS: 0x631D5; record: flight.md#marks */
    function closeMarks() {
      var k, r, n, p, t;
      marksOpen = 0;
      for (k = marks; k > 0; k -= 1) {
        if (!markOf[k]) { continue; }
        markOf[k] = 0;
        r = POOL + markRecord[k];
        n = u8(r + 0x12);
        memory.fill(0, r + 0x12, r + 0x22);
        p = POOL + recordAt[u8(r)] + 0x216 + 2 * u8(r + 1);
        t = u8(r + n + 1);
        put8(r + n + 1, u8(p));
        put8(p, t);
      }
    }

    /* -------------------------------------------------------------- objects */

    /* DOS: 0x57158; record: flight.md#lights
     * The explosions near a ship, as lights in its model's units. */
    function lamps(i) {
      var o = OBJECTS + OBJECT * i, n, limit, k, s, d, x, y1, z, power, type, state, found = [];
      model(u8(o + 4));
      n = i8(head + 0x1E);
      limit = n ? 0x8000 << n - 1 : 0x4000;
      for (k = 0; k < 0x78 && found.length < 8; k += 1) {
        s = OBJECTS + OBJECT * k;
        type = u8(s + 4);
        if (!type || u8(s + 3) !== 0xD) { continue; }
        d = [i32(s + 6) - i32(o + 6) | 0, i32(s + 0xA) - i32(o + 0xA) | 0, i32(s + 0xE) - i32(o + 0xE) | 0];
        if (distance(d[0], d[1], d[2]) >>> 0 >= limit >>> 0) { continue; }
        x = dot(d[0], d[1], d[2], i16(o + 0x48), i16(o + 0x4A), i16(o + 0x4C));
        y1 = -dot(d[0], d[1], d[2], i16(o + 0x42), i16(o + 0x44), i16(o + 0x46));
        z = dot(d[0], d[1], d[2], i16(o + 0x4E), i16(o + 0x50), i16(o + 0x52));
        if (!n) { x *= 2; y1 *= 2; z *= 2; } else { x >>= n - 1; y1 >>= n - 1; z >>= n - 1; }
        power = 0x10;
        state = u8(s + 0x36) - 2 & 0xFF;
        if (type === 0x83 || type === 0x84) {
          if (state <= 3) { power = [0x18, 0x30, 0x20, 0x10][state]; }
        } else if (type >= 0x7F && type <= 0x82) {
          if (state <= 9) { power = [0xC0, 0x140, 0x1E0, 0x140, 0x140, 0x140, 0x140, 0xC0, 0x60, 0x30][state]; }
          if (u8(s + 5) >= 4) { power = imul(power, trunc((u8(s + 5) + 4) / 4)); }
        }
        found.push({ x: x, y: y1, z: z, power: power });
      }
      return found;
    }

    /* DOS: 0x57518, 0x575E4, 0x576E4; record: flight.md#objects */
    function toView(x, y1, z) {
      wx = x - cam.x | 0; wy = y1 - cam.y | 0; wz = z - cam.z | 0;
      px = across(VX, wx, wy, wz); py = across(VY, wx, wy, wz); pz = across(VZ, wx, wy, wz);
    }
    function inView(x, y1, z) {
      toView(x, y1, z);
      return pz + radius >= 0 && pz + radius >> 8 <= radius &&
        Math.abs(px) - radius <= pz + radius && Math.abs(py) - radius <= pz + radius;
    }
    function orientOf(o) { orient(u16(o + 0x22), u16(o + 0x20), u16(o + 0x1E), o); }

    /* DOS: 0x56C06; record: flight.md#objects */
    function craft(i, o, kind) {
      log("object", i);
      ext = i32(o + 0x54);
      toView(i32(o + 6), i32(o + 0xA), i32(o + 0xE));
      put32(ext + 0xE, px); put32(ext + 0x12, py); put32(ext + 0x16, pz);
      if (pz >> 8 >= radius || pz + radius <= 0) { return; }
      if (Math.abs(px) - radius >= pz + radius || Math.abs(py) - radius >= pz + radius) { return; }
      if (kind === 0xE) { refuse("an object of kind 14"); }
      orientOf(o);
      lights = lamps(i);
      ship(i);
      lights = [];
      inWorld = 1;
    }
    /* DOS: 0x56D1E, 0x1BAB4; record: flight.md#objects
     * A thing of one mesh. */
    function thing(i, o) {
      var meshAt;
      if (!inView(i32(o + 6), i32(o + 0xA), i32(o + 0xE))) { return; }
      orientOf(o);
      surfaceOf = i;
      meshAt = g32(0xCCEE8 + 4 * u8(o + 4));
      if (!meshAt) { model(u8(o + 4)); meshAt = comps + u16(comps + 0x2C); }
      mesh(meshFor(meshAt, pz), px, py, pz);
    }

    /* DOS: 0x106BC; record: flight.md#sprites */
    function sprite(obj, which, size, x, y1, z, angle) {
      if (sprites.length < 0x20) { sprites.push({ obj: obj, id: which, size: size, x: x, y: y1, z: z, angle: angle }); }
    }
    /* DOS: in 0x10390 and 0x54710; record: flight.md#sprites
     * How a flat picture is turned: by the axis that lies more across the view. */
    function turned() {
      var a = MZ[0], b = MZ[1], x, y1, r;
      if (Math.abs(a) < Math.abs(b)) { x = MX[0]; y1 = MY[0]; } else { x = MX[1]; y1 = MY[1]; }
      r = x < 0 ? atan(y1, -x) : -atan(y1, x);
      return r & 0xFFFF;
    }
    /* DOS: 0x10390; record: flight.md#sprites */
    function pictureOf(i, o) {
      var type = u8(o + 4), states = g32(0xCBBCE + TYPE * type), which, size, h, v, was, angle, part;
      surfaceOf = i;
      if (type === 0x59) {                                    // a part that broke off: of which ship, and which
        type = u8(o + 0x32);
        which = u8(o + 0x36) >> 1;
        if (type === 0x59) { refuse("a part of a part"); }
      } else {
        if (!states) { return; }
        which = u16(states + 2 * u8(o + 0x36));
      }
      if (which >= 0xFF00) { return; }
      if (which < 0x8000) {
        model(type);
        was = marksOn;
        if (type === 0x11 && u16(comps + 64 * which) === 2) { marksOn = u8(o + 0x33) ? 0 : 1; }
        component = which;
        part = pz;
        mesh(componentMesh(comps + 64 * which, part), px, py, pz);
        marksOn = was;
        return;
      }
      if (pz < 0) { return; }
      angle = turned();
      h = projectX(px, pz);
      if (h >> 16 > 0 || h >> 16 < -1) { return; }
      v = projectY(py, pz);
      if (v >> 16 > 0 || v >> 16 < -1) { return; }
      size = u8(o + 5) << 6;
      size = !size ? 0x100 : size < 0x100 ? size : size + 0x100;
      sprite(surfaceOf, which, size, s16(h), s16(H - v), pz, angle);
    }
    /* DOS: 0x54710; record: flight.md#sprites */
    function shot(i) {
      var o = SHOTS + SHOT * i, type = u8(o + 1), states = g32(0xCBBCE + TYPE * type), state = u8(o + 0xE), which, h, v, angle;
      surfaceOf = i + 0x3800;
      if (!states) { if (!state) { ship(i + 0x3800); } return; }
      which = u16(states + 2 * state);
      if (which >= 0xFF00) { return; }
      if (which < 0x8000) { refuse("a shot that is a mesh by its state"); }
      if (pz < 0) { return; }
      angle = turned();
      h = projectX(px, pz);
      if (h >> 16 > 0 || h >> 16 < -1) { return; }
      v = projectY(py, pz);
      if (v >> 16 > 0 || v >> 16 < -1) { return; }
      sprite(surfaceOf, which, 0x100, s16(h), s16((H >> 1) - (v - (H >> 1))), pz, angle);
    }

    /* DOS: 0x603EC; record: flight.md#target
     * A frame round the target when it is too far away to be seen well. */
    function pointer(obj) {
      var o, t, p, s, x, y1, z, big, d, w, h;
      if (obj === 0xFFFF || !g8(0xEB168)) { return; }
      d = g8(0xE2DA6);
      if (d && d !== 0x13) { return; }
      o = OBJECTS + OBJECT * g16(0xEB160);
      t = place(obj);
      p = [t.x - i32(o + 6) | 0, t.y - i32(o + 0xA) | 0, t.z - i32(o + 0xE) | 0];
      s = angles(p[0], p[1], p[2]).far >= 0x80000 ? 8 : 4;
      if (g32(0xEB158) !== o) { refuse("a player who is somewhere else"); }
      p = p.map(function (v) { return v >> s; });
      if (u8(o + 0x40)) { heading(u16(o + 0x20), u16(o + 0x1E), o); rolled(u16(o + 0x22), 0, o); }
      x = s16(p[0]); y1 = s16(p[1]); z = s16(p[2]);
      function along(axis) { return (imul(x, i16(o + axis)) >> 15) + (imul(y1, i16(o + axis + 2)) >> 15) + (imul(z, i16(o + axis + 4)) >> 15) | 0; }
      z = [along(0x48), along(0x4E), along(0x42)];
      if (z[2] <= 0) { return; }
      x = projectX(z[0], z[2]);
      if (x < 0 || x > W) { return; }
      y1 = projectY(-z[1] | 0, z[2]);
      if (y1 < 0 || y1 > H) { return; }
      if (obj < 0x20) {
        t = 0xC7B98 + 236 * u8(i32(OBJECTS + OBJECT * obj + 0x54));
        big = s16(trunc(s16(g16(t + 2) + g16(t + 4) + g16(t + 6)) / 3)) << (g16(t) & 31);
      } else {
        t = obj < 0x3800 ? u8(OBJECTS + OBJECT * obj + 4) : u8(SHOTS + SHOT * (obj - 0x3800) + 1);
        big = g16(0xCBBC8 + TYPE * t);
      }
      big = floor((imul(big >> s, g32(0xEB13C)) >>> 0) / z[2]);
      if (s16(big) > (g16(0xCD180) === 0x13 ? 5 : 10)) { return; }
      w = floor(g32(0xEB148) / 0x30); h = floor(g32(0xEB14C) / 0x30);
      frame(x - (w >> 1) | 0, y1 - (h >> 1) | 0, w, h, 0xCE);
    }
    /* DOS: 0x447F8, 0x58140; record: flight.md#target */
    function frame(x, y1, w, h, c) {
      var topLine, n;
      singleColour[single] = c; singleOf[single] = 0x200; singleAt[single] = 0;
      singleX[single] = singleY[single] = singleZ[single] = 0;
      if (h + y1 < 0 || w + x < 0 || x >= W || y1 >= H) { return; }
      id = single + 0x80 & 0xFF; edgeOf = kindOf & 0xFF;
      function post(axis, line, lines) { if (lines > 0) { upright(line, lines, axis, 0); } }
      topLine = Math.max(y1, 0); n = y1 < 0 ? h + y1 : h;
      post(Math.max(x, 0), topLine, n);
      topLine = Math.max(y1 + 1, 0); h = y1 + 1 < 0 ? h - 2 + y1 + 1 : h - 2;
      post(Math.max(x + 1, 0), topLine, h);
      if (x + w <= W) {
        post(x + w, topLine, h);
        if (x + w + 1 <= W) { post(x + w + 1, Math.max(y1, 0), n); }
      }
      single += 1;
    }

    /* DOS: 0x56574; record: flight.md#frame */
    function draw() {
      var i, o, kind, r;
      log("view");
      if (g16(0xEB6C4) || g16(0xEB6B2)) { refuse("another kind of view"); }
      if (g16(0xE2D98) !== 0xFFFF && (g16(0xE2DB4) || g16(0xE2DB8))) { refuse("a camera behind the ship"); }
      if (g8(0xEB75D) || g8(0xEB29C)) { refuse("another kind of flight"); }
      cameraOn = g16(0xE2D98);
      o = OBJECTS + OBJECT * cameraOn;
      if (cameraOn === 0xFFFF) {                              // from a place in space, towards the player
        cam.x = g32(0xE2D8C); cam.y = g32(0xE2D90); cam.z = g32(0xE2D94);
        o = g32(0xEB158);
        r = angles(i32(o + 6) - cam.x | 0, i32(o + 0xA) - cam.y | 0, i32(o + 0xE) - cam.z | 0);
        look(0, r.a, r.b, 0, g16(0xE2DA2), g16(0xE2DA4), 0);
      } else {
        look(u16(o + 0x22), u16(o + 0x20), u16(o + 0x1E), g16(0xE2DA0), g16(0xE2DA2), g16(0xE2DA4), o);
        cam.x = i32(o + 6); cam.y = i32(o + 0xA); cam.z = i32(o + 0xE);
      }
      if (cameraOn === g16(0xEB160)) {
        cam.x = cam.x + g32(0xEB25A) | 0; cam.y = cam.y + g32(0xEB25E) | 0; cam.z = cam.z + g32(0xEB262) | 0;
      }
      surface = single = 1; used = 0; marks = 0; track = resource(g16(0xD4188)); records = []; rows = new Array(H).fill(null); sprites = [];
      surfaceOf = 0x3000;
      sky();
      for (i = 0; i < 0x78; i += 1) {
        if (i === 0x70 && !g8(0xEB776)) { break; }
        o = OBJECTS + OBJECT * i;
        if (i === cameraOn || !u8(o + 4)) { continue; }
        radius = g16(0xCBBC8 + TYPE * u8(o + 4));
        kind = u8(o + 3);
        if (kind <= 5 || kind === 0xE) { craft(i, o, kind); }
        else if (kind === 6 || kind === 7) { thing(i, o); }
        else if (kind === 0xB || kind === 0xD) {
          if (inView(i32(o + 6), i32(o + 0xA), i32(o + 0xE))) { orientOf(o); pictureOf(i, o); }
        }
      }
      for (i = 0; i < 0x40; i += 1) {
        o = SHOTS + SHOT * i;
        kind = u8(o + 1);
        if (!kind) { continue; }
        radius = g16(0xCBBC8 + TYPE * kind);
        if (u8(o) < 8 || u8(o) > 0xB || !inView(i16(o + 2) << 8, i16(o + 4) << 8, i16(o + 6) << 8)) { continue; }
        if (kind >= 0x64 && kind <= 0x69) {
          r = g16(0xEB712);
          put8(o + 0xA, u8(o + 0xA) + trunc((i >> 4) * r / 16));
          put8(o + 9, u8(o + 9) + trunc((i >> 3) * r / 32));
          put8(o + 8, u8(o + 8) + trunc((4 - (i >> 4)) * r / 16));
        }
        orient(u8(o + 0xA) << 8, u8(o + 9) << 8, u8(o + 8) << 8, 0);
        shot(i);
      }
      pictures();
      scan();
      put8(0xC5504 + data, 0xFB);
      stars();
    }
    var cameraOn = 0;                                         // [E2D98]

    /* ------------------------------------------------------------- pictures */

    var way = null;                                           // [D7984]: a turned line, as the original keeps it

    /* DOS: 0x48D88, 0x491C4, 0x48EF0; record: flight.md#turned
     * How the lines of a picture go when it is turned by an angle: one point for
     * every column of the view (or for every line, when it is steep), how far
     * across (u) and down (v). */
    function wayOf(angle) {
      var w, a, b, t, t2, k, acc, was, slope, n, square = !ASPECT;
      function table(a, kind) { return g16([0xC7564, 0xC7788, 0xC7676][square ? 2 : kind] + 2 * (a >> 6)); }
      if (way && way.angle === angle) { return way; }
      w = way = { angle: angle, up: angle & 0x8000 ? 1 : 0, back: 0, sinMinus: !!(angle & 0x8000), cosMinus: !!(angle + 0x4000 & 0x8000) };
      a = angle & 0x7FFF;
      w.back = angle < 0x8000 ? (a >= 0x4000 ? 1 : 0) : (a >= 0x4000 ? 0 : 1);
      b = a >= 0x4000 ? 0x8000 - a : a;
      w.sin = arch(b); w.cos = arch(b + 0x4000);
      t = square ? 0x2000 : 0x2200;
      w.steep = b >= t;
      if (w.steep) { b = 0x4000 - b; }
      slope = table(b, w.steep ? 1 : 0);
      w.scale = arch(b + 0x4000);
      n = w.steep ? H : W;
      w.u = new Int16Array(n); w.v = new Int16Array(n);
      for (k = 1, acc = 0x8000, was = 0; k < n; k += 1) {
        acc += slope;
        if (acc > 0xFFFF) { acc -= 0x10000; was += 1; }
        w.u[k] = w.steep ? was : k; w.v[k] = w.steep ? k : was;
      }
      a = (a + 0x4000) & 0x7FFF;                              // and from one line to the next
      b = a >= 0x4000 ? 0x8000 - a : a;
      w.steepDown = b >= t;
      if (w.steepDown) { b = 0x4000 - b; }
      t2 = table(b, w.steepDown ? 1 : 0);
      w.part = t2; w.more = 0;
      if (w.steep !== w.steepDown || square) { w.stretch = imul(slope, t2) + 0x800000 >>> 24; }
      else if (angle >= 0xA000 && angle < 0xE000 || angle >= 0x2000 && angle < 0x6000) {
        k = (trunc(0x1000000 / t2) & 0xFFFF) << 8;
        w.part = k & 0xFFFF; w.more = k >>> 16;
        w.stretch = slope >> 8;
      } else {
        w.part = 0x100; w.more = 0x100;
        w.stretch = 27 * slope << 11 >>> 24;
      }
      w.turn = w.up + w.back;
      return w;
    }

    /* DOS: 0x4905C; record: flight.md#turned
     * Where a point of the picture lies from its hot spot. */
    function spot(w, x, y1, size) {
      var a = imul(Math.abs(x), size) + 0x80 >> 8 & 0xFFFF, b = ASPECT ? 0x11A : 0x100, c, h, v;
      b = imul(imul(Math.abs(y1), b) + 0x80 >> 8, size) + 0x80 >> 8 & 0xFFFF;
      h = imul(a, w.cos); if (x < 0 !== w.cosMinus) { h = -h; }
      c = imul(b, w.sin); if (y1 < 0 !== w.sinMinus) { c = -c; }
      h = s16(h + c + 0x8000 >> 16);
      v = imul(a, w.sin); if (x < 0 !== w.sinMinus) { v = -v; }
      c = imul(b, w.cos); if (y1 < 0 === w.cosMinus) { c = -c; }
      v = s16(v + c + 0x8000 >> 16);
      c = imul(Math.abs(v), ASPECT ? 0xE9 : 0x100) + 0x80 >> 8;
      return { x: h, y: s16(v < 0 ? -c : c) };
    }

    /* DOS: 0x48530; record: flight.md#turned
     * A picture with its hot spot at x, y (counted from below), turned and scaled. */
    function image(x, y1, size, picture, angle) {
      var hot = picture + i32(picture + 8), w = wayOf(angle), hx = i16(hot), hy = s16(-i16(hot + 4));
      var iw = u16(picture + 0x10), ih = u16(picture + 0x14), k, n, map, corners;
      map = picture + i32(picture + 0xC); n = i32(picture + 0x28);      // DOS: 0x48E68
      for (k = 0; k < n; k += 1) { put8(0xD5E78 + data + k, u8(map + k)); }
      corners = [[hx, hy], [s16(hx + iw), hy], [s16(hx + iw), s16(hy - ih)], [hx, s16(hy - ih)]].map(function (c) {
        var p = spot(w, c[0], c[1], size);
        return { x: s16(x) + p.x, y: s16(y1) + p.y };
      });
      copyTurned(w, s16(corners[0].x), s16(corners[0].y), size, hot + 0x10, i32(picture + 0x20));
      outline(corners);
    }

    /* DOS: 0x4977C, 0x48F34, 0x49D98, 0x49ECC, 0x49F44 and the eight directions
     * from 0x49F9C to 0x4B8A3; record: flight.md#turned
     * The picture's runs along the turned lines into the back buffer.  The
     * original keeps account of which points of the line are in the view; here
     * that is looked up, with the same result: the last of them is left out. */
    function copyTurned(w, x, y1, size, p, format) {
      var s = imul(size & 0xFFFF, w.scale) >>> 16, perPixel, perLine, n = w.steep ? H : W, lastU = w.u[n - 1], lastV = w.v[n - 1];
      var su = w.back ? -1 : 1, sv = w.up ? -1 : 1, i, k, lap = 0, move, fraction = 0, hold = 1, acc = 0, before, count;
      var shift = g8(0xC788D + format), bits = g8(0xC7884 + format), runs, endAt, part, colourBase, b, c, m, x0, y0;
      perPixel = (w.steep ? s * (ASPECT ? 0xE9 : 0x100) >>> 8 : s) & 0xFFFF;
      perLine = s + (imul(w.stretch, s) >>> 8);
      perLine = (w.steepDown ? perLine : imul(perLine, ASPECT ? 0x11A : 0x100) >>> 8) & 0xFFFF;
      function pass(sign) { x += sign * su * (lastU + 1); y1 += sign * sv * (lastV + 1); lap -= sign * n; }
      if (w.steep) {                                          // onto the part of the line that is in the view
        while (y1 < 0) { pass(sv); }
        while (y1 >= H) { pass(-sv); }
        i = w.up ? H - 1 - y1 : y1;
      } else {
        while (x < 0) { pass(su); }
        while (x >= W) { pass(-su); }
        i = w.back ? W - 1 - x : x;
      }
      x0 = s16(x - su * w.u[i]); y0 = s16(y1 - sv * w.v[i]);  // where point 0 is
      i += lap;
      move = w.steep ? (w.up ? 1 : -1) : (w.back ? -1 : 1);
      function gone() {                                       // the whole line, and all that follow
        if (w.steep) { return move > 0 ? Math.min(x0, x0 + su * lastU) >= W : Math.max(x0, x0 + su * lastU) < 0; }
        return move > 0 ? Math.min(y0, y0 + sv * lastV) >= H : Math.max(y0, y0 + sv * lastV) < 0;
      }
      if (gone()) { return; }
      log("blit", (w.steep ? x0 : x) & 0xFFFF | (w.steep ? y1 : w.turn ? y0 : Math.abs(y0)) << 16, y0 & 0xFFFF | x0 << 16);
      while (u8(p) !== 0xFF) {
        before = acc >> 8; acc += perLine; count = (acc >> 8) - before;
        runs = []; endAt = 0; part = 0; colourBase = 0;
        while ((b = u8(p)) !== 0xFE) {
          if (b === 0xFB) { colourBase = u16(p + 1); p += 3; continue; }
          if (b === 0xFC) { step2(u8(p + 1)); p += 2; continue; }
          if (b === 0xFD) { m = u8(p + 1); c = u8(p + 2); p += 3; }
          else { c = (b >> shift) + colourBase & 0xFF; m = b & bits; p += 1; }
          k = endAt;
          step2(m);
          runs.push([k, endAt - k + 1, c]);
        }
        p += 1;
        for (k = count; ; ) {
          drawLine();
          if (!count) { break; }
          if (w.steep) { x0 += move; } else { y0 += move; }
          if (gone()) { return; }
          nextLine();
          k -= 1;
          if (!k) { break; }
        }
      }
      function step2(m) { var v = (m + 1) * perPixel * 256; part += v % 65536; endAt += floor(v / 65536); if (part > 0xFFFF) { part -= 0x10000; endAt += 1; } }
      function inside(k) { var h = x0 + su * w.u[k], v = y0 + sv * w.v[k]; return h >= 0 && h < W && v >= 0 && v < H; }
      function drawLine() {
        var a = 0, z = n - 1;
        while (a < n && !inside(a)) { a += 1; }
        while (z > a && !inside(z)) { z -= 1; }
        runs.forEach(function (r) {
          var k = Math.max(a, i + r[0]), e = Math.min(z, i + r[0] + r[1]);
          for (; k < e; k += 1) { memory[BACK + (H - 1 - y0 - sv * w.v[k]) * W + x0 + su * w.u[k]] = r[2]; }
        });
      }
      function nextLine() {                                   // where the next line begins on its way
        var by = 1, j, t = w.steep ? w.u : w.v, onward;
        if (hold) { hold = 0; return; }
        fraction += w.part;
        if (fraction > 0xFFFF) { fraction -= 0x10000; if (w.more) { by = 2; } } else if (!w.more) { return; }
        j = ((i % n) + n) % n;
        onward = (w.turn === 1) !== w.steep;
        i += onward ? by : -by;
        if (t[j] !== t[j + (onward ? 1 : -1)]) { hold = 1; }
      }
    }

    /* DOS: 0x486F8; record: flight.md#turned
     * The edges of a picture in the back buffer: a surface of its own, colour 0. */
    function outline(c) {
      var left, rightmost, topmost, low, k, x, r1, r2, rowAt, n;
      log("sprite", c[0].x, c[0].y, c[1].x, c[1].y, c[2].x, c[2].y, c[3].x);
      left = Math.min(c[0].x, c[1].x, c[2].x, c[3].x) - 2;
      rightmost = Math.max(c[0].x, c[1].x, c[2].x, c[3].x) + 2;
      topmost = H - 1 - Math.max(c[0].y, c[1].y, c[2].y, c[3].y) - 2;
      low = H - 1 - Math.min(c[0].y, c[1].y, c[2].y, c[3].y) + 2;
      if (low < 0 || topmost >= H || rightmost < 0 || W <= left) { return; }
      low = Math.min(low, H - 1); topmost = Math.max(topmost, 0); rightmost = Math.min(rightmost, W - 1); left = Math.max(left, 0);
      singleColour[single] = 0; singleAt[single] = surface & 0xFF; singleOf[single] = surfaceOf;
      singleX[single] = wx >> 5; singleY[single] = wy >> 5; singleZ[single] = wz >> 5;
      id = single + 0x80 & 0xFF; edgeOf = kindOf & 0xFF;
      n = low - topmost;
      r1 = record(topmost, n); r2 = record(topmost, n);
      function skip() { while (x < rightmost && memory[rowAt + x] >= 0x40) { x += 1; } }
      function use() { while (x < rightmost && memory[rowAt + x] < 0x40) { memory[rowAt + x] = g8(0xD5E78 + memory[rowAt + x]); x += 1; } }
      for (k = 0; k < n; k += 1) {
        rowAt = BACK + (topmost + k) * W; x = left;
        skip(); put32(r1.p + 8 * k, x << 8);
        use(); put32(r2.p + 8 * k, x << 8);
        while (x < rightmost) {
          skip();
          if (x === rightmost) { break; }
          put32(record(topmost + k, 1).p, x << 8);
          use();
          put32(record(topmost + k, 1).p, x << 8);
        }
      }
      if (single < 0x6F) { single += 1; }
    }

    /* DOS: 0x107D4, 0x4B8A4, 0x10720; record: flight.md#sprites
     * The flat pictures from the farthest to the nearest. */
    function pictures() {
      var farthest, k, s, swapped;
      do {
        swapped = false;
        for (k = 0; k + 1 < sprites.length; k += 1) {
          if (sprites[k].z > sprites[k + 1].z) { s = sprites[k]; sprites[k] = sprites[k + 1]; sprites[k + 1] = s; swapped = true; }
        }
      } while (swapped);
      while (sprites.length) {
        farthest = sprites.pop();
        picture(farthest);
      }
      pointer(g16(0xEB16A));
    }
    function picture(s) {
      var type = (s.id & 0x7FFF) >> 7, o, far, r, c;
      surfaceOf = s.obj;
      if ((s.obj & 0xFF00) === 0x3800) {
        o = SHOTS + SHOT * (s.obj & 0xFF);
        wx = (u16(o + 2) << 8) - cam.x | 0; wy = (u16(o + 4) << 8) - cam.y | 0; wz = (u16(o + 6) << 8) - cam.z | 0;
      } else {
        o = OBJECTS + OBJECT * s.obj;
        wx = i32(o + 6) - cam.x | 0; wy = i32(o + 0xA) - cam.y | 0; wz = i32(o + 0xE) - cam.z | 0;
      }
      far = Math.abs(s.z) >> 8;
      c = far ? trunc(g16(0xCBBC8 + TYPE * type) / far) : 0;
      c = Math.min(imul(c, s.size) >> 8, 0x400);
      r = resource(g16(0xCBBCC + TYPE * type));
      image(s.x, s.y, c, r + i32(r + i32(r + 0x10) + 4 * (s.id & 0x7F)), s.angle);
    }

    /* ----------------------------------------------------------------- space */

    var FAR1 = [], FAR2 = [], FAR3 = [], cells = [];          // [DC724 ...] [DE6A4 ...] [DDFE4 ...] [DE2A4 ...]

    /* DOS: 0x11C90; record: flight.md#space
     * Places on a cube round the eye, 16 steps along each axis; then the planets. */
    function sky() {
      var i, j, k, nth = 0, A = [VX[0], VY[0], VZ[0]], B = [VX[1], VY[1], VZ[1]], C = [VX[2], VY[2], VZ[2]];
      function steps(r) { var t = []; for (i = 0; i < 16; i += 1) { t[i] = r.map(function (v) { return i * v >> 5; }); } return t; }
      FAR1 = steps(A); FAR2 = steps(B); FAR3 = steps(C); cells = [];
      for (i = -2; i < 3; i += 1) {
        for (j = -2; j < 3; j += 1) {
          for (k = -2; k < 3; k += 1) { cells.push([0, 1, 2].map(function (n) { return i * A[n] + j * B[n] + k * C[n] >> 7; })); }
        }
      }
      if (!g8(0xEB775)) { return; }
      function side(counts, one, two, third, angle) {
        var n = g16(counts), m = g16(counts + 2), back = third[2] < 0, k, b, v;
        for (k = back ? n : 0; k < (back ? n + m : n); k += 1) {
          b = g8(0xC1734 + nth + k);
          v = [0, 1, 2].map(function (c) {
            return (b & 8 ? -one[b & 7][c] : one[b & 7][c]) + (b & 0x80 ? -two[b >> 4 & 7][c] : two[b >> 4 & 7][c]) +
              (back ? -(third[c] >> 2) : third[c] >> 2) | 0;
          });
          if (v[2] >= 0) { planet(v, g8(0xC16F4 + nth + k), angle); }
        }
        nth += n + m;
      }
      i = -atan(VY[0], VX[0]) & 0xFFFF;
      side(0xC1774, FAR1, FAR3, B, i);
      side(0xC177C, FAR2, FAR3, A, -atan(VY[1], VX[1]) & 0xFFFF);
      side(0xC1778, FAR2, FAR1, C, i);
    }
    /* DOS: 0x125D4, 0x1BB70; record: flight.md#space */
    function planet(v, type, angle) {
      var x, y1, r;
      if (Math.abs(v[0]) > v[2] || Math.abs(v[1]) > v[2]) { return; }
      x = divide(v[0], v[2]) + CX | 0;
      y1 = divide(v[1], v[2]) + CY + RISE | 0;
      wz = 0x100000;
      r = resource(g16(0xCBBCC + TYPE * type));
      image(s16(x), s16(H - y1), 0x100, r + i32(r + i32(r + 0x10)), angle);
    }

    /* DOS: 0x4D9F8; record: flight.md#space */
    function stars() {
      var stride = g16(0xC7A00), drawn = [], newList = g32(0xC7A0C), oldList = g32(0xC7A08), kept = {}, space = g8(0xC5504), screenAt = g32(0xC7A04);
      var origin = [VX, VY, VZ].map(function (r) { return -r[0] - r[1] - r[2] >> 2; });
      put32(0xC7A0C + data, oldList); put32(0xC7A08 + data, newList);
      [[FAR2, FAR1], [FAR3, FAR1], [FAR3, FAR2]].forEach(function (g) {
        var slice = origin, star = 0xDE7C4, a, b, v, j, x, y1;
        for (a = 0; a < 16; a += stride) {
          for (b = 0; b < 16; b += stride, star += 2) {
            j = cells[g8(star)];
            v = [0, 1, 2].map(function (c) { return slice[c] + g[1][b][c] + j[c] | 0; });
            if (v[2] < 0) { v = v.map(function (c) { return -c; }); }
            if (Math.abs(v[0]) > v[2] || Math.abs(v[1]) > v[2]) { continue; }
            x = divide(v[0], v[2]) + CX | 0;
            y1 = divide(v[1], v[2]) + CY + RISE | 0;
            if (x < 0 || x >= W || y1 < 0 || y1 >= H) { continue; }
            y1 += g32(0xD4C00);
            drawn.push([x + g32(0xD4C04) + g32(0xDBC94 + 4 * y1), 0xFC + Math.min(3, g8(star + 1) + g8(0xEB74B) & 0xFF)]);
          }
          slice = origin.map(function (v, c) { return v + g[0][a][c] | 0; });   // one step behind
        }
      });
      log("stars", drawn.length);
      drawn.forEach(function (s) {
        if (memory[screenAt + s[0]] < space) { return; }
        memory[screenAt + s[0]] = s[1];
        kept[s[0]] = true;
        put32(newList, s[0]); newList += 4;
      });
      put32(newList, -1);
      kept[0] = true;                                         // DOS finds an empty entry of its table, a 0, for it
      for (; i32(oldList) !== -1; oldList += 4) {
        if (memory[screenAt + i32(oldList)] > space && !kept[i32(oldList)]) { memory[screenAt + i32(oldList)] = space; }
      }
    }

    /* ------------------------------------------------------------- one ship */

    /* DOS: 0x7975C, 0x7A438, 0x79DEC; record: tech.md#view
     * The Tech Room's picture: one model, turned by a and b, before a camera
     * that stands still; every component as it is from near by.  The room has
     * its own colours for the ramps and puts them in the flight's place while
     * it draws.  What is not the ship stays as it is. */
    function room(ship, a, b) {
      var RAMPS = 0xC191C + data, ramps = memory.slice(RAMPS, RAMPS + 0x2D0), d, far, count = -1, eye, q;
      memory.copyWithin(RAMPS, 0xD0E1E + data, 0xD0E1E + data + 0x2D0);
      log("view");
      radius = g16(0xEB6AE);
      surfaceOf = surface = single = 1; used = 0; marks = 0; track = g32(0xEBF0C); records = []; rows = new Array(H).fill(null);
      look(0, 0x4000, 0, 0, 0, 0, 0);
      cam.x = 0; cam.y = -0x800; cam.z = 0;
      orient(0, a, b, 0);
      head = ship + 2;
      comps = head + 0x20 + 6 * u8(head + 0x1D);
      wx = 0; wy = floor((u16(head + 0xA) << 8) / 200); wz = 0;
      px = across(VX, wx, wy, wz); py = across(VY, wx, wy, wz); pz = across(VZ, wx, wy, wz);
      d = [cam.x - wx << 1, cam.y - wy << 1, cam.z - wz << 1];   // w is seen from the camera already; the original takes it off again
      far = d.map(function (v) { v >>= 16; return (v & 0x8000 ? -v : v) * 2 & 0xFFFF; });
      do {
        far = far.map(function (v) { return v >> 1; });
        d = d.map(function (v) { return v >> 1; });
        count += 1;
      } while (far[0] || far[1] || far[2]);
      d = d.map(s16);
      eye = [s16(dot(R0[0], R0[1], R0[2], d[0], d[1], d[2])), s16(-dot(R1[0], R1[1], R1[2], d[0], d[1], d[2])),
             s16(dot(R2[0], R2[1], R2[2], d[0], d[1], d[2]))];
      q = comps - 6;                                          // the last and finest of its levels
      parts(q + i16(q) + 2, eye, count - u8(head + 0x1E) & 31);
      scan();
      memory.set(ramps, RAMPS);
    }
    /* DOS: 0x79FD4; record: tech.md#view
     * The components from the nearest to the farthest, as in `tree`, but each
     * is drawn when it is reached, and the planes' normals are scaled too. */
    function parts(node, eye, shift) {
      var a, c, w, k;
      for (;;) {
        if (!i16(node + 0xC)) {
          log("part");
          c = comps + 64 * i16(node + 0xE);
          mesh(meshFor(c + u16(c + 0x2C), pz), px, py, pz);
          return;
        }
        w = [];
        for (k = 0; k < 6; k += 1) { w[k] = i16(node + 2 * k) >> shift; }
        a = s16(dot(w[0], w[1], w[2], s16(eye[0] - w[3]), s16(eye[1] - w[4]), s16(eye[2] - w[5]))) >= 0;
        parts(node + i16(node + (a ? 0xC : 0xE)), eye, shift);
        node += i16(node + (a ? 0xE : 0xC));
      }
    }

    this.draw = draw;
    this.room = room;
  }

  global.TIEFlight = { Flight: Flight };
}(typeof globalThis !== "undefined" ? globalThis : this));
