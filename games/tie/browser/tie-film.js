/*
 * TIE Fighter's film player as Z_TIE__.EXE runs it: the LucasArts logo
 * (LOGO.LFD, FILM logo_f) and what stands under the main menu (MAINMENU.LFD,
 * FILM mainmenu; the menu itself is tie-menu.js) and in the Tech Room
 * (BLUEPRNT.LFD, FILM blueprnt; the room is tie-tech.js).
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/film.md.  Addresses are link addresses in Z_TIE__.EXE.
 * There is no display and no clock in here: `play` is a generator that yields
 * every picture the original presents,
 *
 *   { screen, colours, frame, step, retrace }
 *
 * screen and colours are the VGA's 64000 bytes and the DAC's 768 (six bits a
 * channel).  Before step 0 the original waits until FRAME_TICKS have gone by
 * since it did so for the last frame; retrace tells that the colours changed,
 * for which it waits for the VGA's next vertical retrace.
 *
 * An operation that the recorded films do not prove is refused.
 */
(function (global) {
  "use strict";

  var WIDTH = 320, HEIGHT = 200;
  var FRAME_TICKS = 20, TICKS_A_SECOND = 250;       // [D2B82]; the PIT at 0x12A5

  function u16(b, o) { return b[o] | b[o + 1] << 8; }
  function s16(b, o) { return (b[o] | b[o + 1] << 8) << 16 >> 16; }
  function u32(b, o) { return (b[o] | b[o + 1] << 8 | b[o + 2] << 16 | b[o + 3] << 24) >>> 0; }
  function text(b, o, n) {
    var s = "", i;
    for (i = 0; i < n && b[o + i]; i += 1) { s += String.fromCharCode(b[o + i]); }
    return s;
  }
  function refuse(what) { throw new Error("not proven: " + what); }

  /* DOS: XRES.C, 16-byte headers in a chain; record: film.md#resources */
  function resources(files) {
    var found = {};
    files.forEach(function (b) {
      var o, key;
      for (o = 0; o + 16 <= b.length; o += 16 + u32(b, o + 12)) {
        key = text(b, o, 4) + " " + text(b, o + 4, 8).toLowerCase();
        if (!found[key]) { found[key] = b.subarray(o + 16, o + 16 + u32(b, o + 12)); }
      }
    });
    return function (type, name) {
      var r = found[type + " " + name.toLowerCase()];
      if (!r) { throw new Error("no " + type + " " + name); }
      return r;
    };
  }

  /* DOS: 0xA2B08, 0xB3584, 0xB3605; record: film.md#delt
   * Draw a DELT with its origin at x, y inside clip {l, t, r, b}, r and b
   * exclusive. */
  function drawDelt(canvas, d, x, y, clip) {
    var o = 8, v, n, at, line, op, k, colour;
    function put(c) {
      if (at >= clip.l && at < clip.r && line >= clip.t && line < clip.b) { canvas[line * WIDTH + at] = c; }
      at += 1;
    }
    for (;;) {
      v = u16(d, o);
      if (!v) { return; }
      at = s16(d, o + 2) + x;
      line = s16(d, o + 4) + y;
      o += 6;
      n = v >> 1;
      if (v & 1) {
        while (n > 0) {
          op = d[o++];
          k = op >> 1;
          n -= k;
          if (op & 1) {
            colour = d[o++];
            while (k--) { put(colour); }
          } else {
            while (k--) { put(d[o++]); }
          }
        }
      } else {
        while (n--) { put(d[o++]); }
      }
    }
  }

  /* DOS: XACTANIM.C, the table of a loaded ANIM; record: film.md#anim */
  function animFrames(d) {
    var out = [], o = 2, i, n = u16(d, 0);
    for (i = 0; i < n; i += 1) {
      out.push(d.subarray(o + 4, o + 4 + u32(d, o)));
      o += 4 + u32(d, o);
    }
    return out;
  }

  /* DOS: XPAL.C 0x98DC4 ff., a PLTT record; record: film.md#palettes */
  function pltt(d) {
    return { first: d[0], last: d[1],
      rgb: d.slice(2, 2 + 3 * (d[1] - d[0] + 1)).map(function (v) { return v >> 2; }) };
  }

  /* An actor and one 8.8 step.  DOS: 0x920F0, 0x92294; record: film.md#motion
   * The whole part moves by the speed and by the part's carry, rounded to
   * zero; the part keeps its sign. */
  function move(o, whole, part, speed, partSpeed) {
    var f = o[part] + o[partSpeed], carry = f / 256 | 0;
    o[whole] = (o[whole] + o[speed] + carry) << 16 >> 16;
    o[part] = f - carry * 256;
  }

  /* An actor of one DELT or of the pictures of an ANIM, as it is made.
   * DOS: 0xA2770, 0x9C0C0; record: film.md#load */
  function makeActor(find, type, title) {
    return {
      name: title, x: 0, y: 0, xf: 0, yf: 0, vx: 0, vy: 0, vxf: 0, vyf: 0,
      state: 0, statef: 0, speed: 0, speedf: 0, layer: 0, shown: false, flag: 0, second: 0,
      clip: { l: 0, t: 0, r: WIDTH, b: HEIGHT },
      frames: type === "ANIM" ? animFrames(find(type, title)) : [find(type, title)],
      anim: type === "ANIM",
      step: null, paint: null                   // callbacks of the scene: 0x939F4, 0x93874
    };
  }

  /* `before` is what the display has when the film begins: { screen, colours },
   * nothing and the standard palette without it. */
  function Film(find, name, standard, before) {
    var data = find("FILM", name);
    var frames = u16(data, 2), count = u16(data, 4);
    var blocks = [], actors = [];
    var canvas = new Uint8Array(WIDTH * HEIGHT), screen = new Uint8Array(WIDTH * HEIGHT);
    var old = new Uint8Array(768);              // [D2C50]
    var target = new Uint8Array(768);           // [D2C54]
    var current = new Uint8Array(768);          // [D2C4C]
    var dac = new Uint8Array(768);              // [D2C58]
    var sort = false;                           // [D2C20]
    var asked = null;                           // [D3000], [D3002]
    var image = null, colour = null;            // the transition struct [D2F54]

    function load(p, into) { into.set(p.rgb, p.first * 3); }

    /* DOS: 0xA5A00 ff. and the scene's loader; record: film.md#load */
    (function () {
      var o = 6, i, type, title, size, b;
      if (standard) { load(pltt(standard), current); }
      if (before) { screen.set(before.screen); current.set(before.colours); }
      dac.set(current);
      for (i = 0; i < count; i += 1) {
        type = text(data, o, 4);
        title = text(data, o + 4, 8);
        size = u32(data, o + 12);
        b = { type: type, name: title, at: o + 22, object: null };
        if (type === "PLTT") {
          b.object = pltt(find(type, title));
        } else if (type === "DELT" || type === "ANIM") {
          b.object = makeActor(find, type, title);
          actors.unshift(b.object);             // 0x910A8: before those of its layer
        } else if (type !== "VIEW" && type !== "VOIC") {
          refuse("a block of type " + type);
        }
        blocks.push(b);
        o += size;
      }
    }());

    /* DOS: 0xA8490 (VIEW), 0xA865C (PLTT), 0xA8760 (actors), 0xA89B4 (VOIC);
     * record: film.md#operations */
    function operation(b, op, a) {
      var o = b.object;
      if (b.type === "VOIC") { return; }        // sound: later
      if (b.type === "VIEW") {
        if (op !== 18) { refuse("VIEW operation " + op); }
        asked = { image: a(0) & 255, colour: a(1) & 255 };
        return;
      }
      if (b.type === "PLTT") {
        if (op !== 15) { refuse("PLTT operation " + op); }
        load(o, target);
        return;
      }
      switch (op) {
      case 4: o.x = a(0); o.y = a(1); o.xf = a(2); o.yf = a(3); break;
      case 5: o.vx = a(0); o.vy = a(1); o.vxf = a(2); o.vyf = a(3); break;
      case 6: o.layer = a(0); sort = true; break;
      case 7: o.state = a(0); o.statef = a(1); break;
      case 8: o.speed = a(0); o.speedf = a(1); break;
      case 9: o.flag = a(0); break;             // +5A, for callbacks only
      case 10: o.second = a(0); break;          // +5C, the same
      case 11: o.clip = { l: a(0), t: a(1), r: a(2), b: a(3) }; break;
      case 13: o.shown = a(0) !== 0; break;
      default: refuse(b.type + " operation " + op);
      }
    }

    /* DOS: 0xA8268; record: film.md#step
     * One film frame: every actor moves and then gets its operations, so a new
     * speed acts from the next frame on; then what becomes of the colours. */
    function filmStep(frame) {
      var i, b, o, changed;
      if (!image && !colour) {
        target.set(current);
        old.set(current);
      }
      for (i = 0; i < blocks.length; i += 1) {
        b = blocks[i];
        o = b.at;
        if (b.object && b.object.frames) { actorStep(b.object); }
        while (u16(data, o + 2) === 3 && s16(data, o + 4) <= frame) {
          o += 6;
          while (u16(data, o + 2) !== 3 && u16(data, o + 2) !== 2) {
            operation(b, u16(data, o + 2), function (n) { return s16(data, o + 4 + 2 * n); });
            o += u16(data, o);
          }
          b.at = o;
        }
      }
      if (image) { return; }
      changed = target.some(function (v, k) { return v !== old[k]; });
      if (asked) {
        transition(asked.image, asked.colour);
        asked = null;
      } else if (changed && !colour) {
        colour = { type: 1, n: 0, steps: 1 };
      }
    }

    /* DOS: 0xA7D00, 0x9F9F8, 0x9FA94, 0x9FB60; record: film.md#transitions
     * A crossfade of the colours under a plain picture goes on over the
     * following film frames; anything else runs inside this one. */
    function transition(type, colours) {
      var steps = type === 1 ? 1 : type === 2 ? 16 : 32;
      if (type !== 2 || (colours !== 2 && colours !== 5)) { refuse("transition " + type + ", " + colours); }
      image = { type: type, n: 0, steps: steps, inside: !(colours === 5 && type <= 3) };
      colour = { type: colours, n: 0, steps: steps };
    }

    /* DOS: 0x9A7A0 (from both), 0x9A904 (from `old`), 0x9AA3C (to `target`);
     * record: film.md#transitions */
    function mix(from, to, level) {
      var i, a, b;
      for (i = 0; i < 768; i += 1) {
        a = from ? from[i] : 0;                 // the fade's colour [+36]: black
        b = to ? to[i] : 0;
        current[i] = a + ((b - a) * level / 256 | 0);
      }
    }

    /* DOS: 0x9FB94; record: film.md#transitions */
    function colourStep() {
      var c = colour, half, changed;
      if (!c) { return false; }
      half = c.steps >> 1;
      if (c.type === 1) {
        if (c.n === half) { current.set(target); }
      } else if (c.type === 2) {
        if (c.n < half) {
          mix(old, null, Math.max(1, (c.n * 256 / half | 0)));
        } else {
          mix(null, target, Math.max(1, ((c.n - half) * 256 / (c.steps - half) | 0)));
        }
      } else {
        mix(old, target, Math.max(1, (c.n * 256 / c.steps | 0)));
      }
      changed = current.some(function (v, k) { return v !== dac[k]; });
      dac.set(current);
      c.n += 1;
      if (c.n > c.steps) { colour = null; }
      return changed;
    }

    /* DOS: 0xA2AA0 (DELT), 0x9C634 (ANIM); record: film.md#motion */
    function actorStep(o) {
      move(o, "x", "xf", "vx", "vxf");
      move(o, "y", "yf", "vy", "vyf");
      if (o.anim) {
        move(o, "state", "statef", "speed", "speedf");
        o.state = (o.state % o.frames.length + o.frames.length) % o.frames.length;
      }
    }

    /* DOS: 0x914C0 and 0x9F280; record: film.md#draw */
    function draw() {
      canvas.fill(0);
      actors.forEach(function (o) {
        if (o.shown && !(o.hidden && o.hidden(o))) {
          drawDelt(canvas, o.frames[o.state], o.x, o.y, {
            l: Math.max(0, o.clip.l), t: Math.max(0, o.clip.t),
            r: Math.min(WIDTH, o.clip.r), b: Math.min(HEIGHT, o.clip.b)
          });
          if (o.paint) { o.paint(o, canvas); }
        }
      });
    }

    /* DOS: 0x9F3C0 and 0x9FDC0; record: film.md#frame
     * A scene with a `host` goes on after the film's last frame until the host
     * says so: input(frame) and update() are its input areas, pointer(screen)
     * draws the pointer into what is presented. */
    this.play = function* (host) {
      var frame, step, last, changed;
      for (frame = 0; host ? !host.over() : frame < frames; frame += 1) {
        if (host) { host.input(frame); }
        if (frame < frames) { filmStep(frame); }
        if (host) { host.update(); }
        actors.forEach(function (o) { if (o.step) { o.step(o, frame); } });
        if (sort) {                             // the highest layer is at the back
          actors.sort(function (a, b) { return b.layer - a.layer; });
          sort = false;
        }
        draw();
        last = image && image.inside ? image.steps : 0;
        for (step = 0; step <= last; step += 1) {
          changed = colourStep();
          if (!last || step === last || image.n === image.steps >> 1) {
            screen.set(canvas);
            if (host) { host.pointer(screen); }
          }
          if (image) {
            image.n += 1;
            if (image.n > image.steps) { image = null; }
          }
          yield { screen: screen, colours: dac, frame: frame, step: step, retrace: changed };
        }
      }
    };
    this.frames = frames;
    this.canvas = canvas;                       // the picture without the pointer
    this.actors = function (title) {
      return actors.filter(function (o) { return o.name.toLowerCase() === title; });
    };
    this.actor = function (title) { return this.actors(title)[0]; };
    /* DOS: 0x910A8; record: film.md#load
     * Before the first one that does not lie further back. */
    this.add = function (o) {
      var i = 0;
      while (i < actors.length && o.layer < actors[i].layer) { i += 1; }
      actors.splice(i, 0, o);
    };
  }

  global.TIEFilm = { Film: Film, resources: resources, makeActor: makeActor, WIDTH: WIDTH, HEIGHT: HEIGHT,
    FRAME_TICKS: FRAME_TICKS, TICKS_A_SECOND: TICKS_A_SECOND };
}(typeof globalThis !== "undefined" ? globalThis : this));
