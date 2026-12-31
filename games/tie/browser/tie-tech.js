/*
 * TIE Fighter's Tech Room as Z_TIE__.EXE runs it (state 150, 0x6E0E0): a ship
 * that turns in the middle, its name and data, the buttons for another ship and
 * for another view of it, and the door back to the hangar.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/tech.md.  Addresses are link addresses in Z_TIE__.EXE.
 * What stands still is the film `blueprnt`, played by tie-film.js; the ship is
 * drawn by the flight's renderer, tie-flight.js, with the room's own settings.
 *
 * Names, texts, models and the renderer's tables come from the player's files:
 * `open(name)` returns the bytes of a file of the game's directory, or null.
 */
(function (global) {
  "use strict";

  var Film = global.TIEFilm.Film, makeActor = global.TIEFilm.makeActor, resources = global.TIEFilm.resources;
  var Font = global.TIEMenu.Font, textLine = global.TIEMenu.textLine, WIDTH = global.TIEFilm.WIDTH;

  function u16(b, o) { return b[o] | b[o + 1] << 8; }

  /* DOS: 0x6E0E0 ff., the areas that it makes, in its order: left, top, right,
   * bottom (exclusive); record: tech.md#places */
  var BUTTONS = [
    { l: 62, t: 150, r: 92, b: 164 },                       // the ship before
    { l: 62, t: 165, r: 92, b: 178 },                       // turn it one way
    { l: 263, t: 150, r: 295, b: 164 },                     // the next ship
    { l: 263, t: 165, r: 295, b: 178 }                      // turn it the other way
  ];
  var DOOR = { l: 0, t: 30, r: 80, b: 116, state: 110 };
  var VIEW = { l: 131, t: 30, r: 278, b: 200 };

  /* DOS: 0xA2570: the strings of a TEXT record, block by block; record: menu.md#text */
  function blocks(d) {
    var out = [], o = 2, i, k, end, s;
    for (i = 0; i < u16(d, 0); i += 1) {
      end = o + 2 + u16(d, o);
      s = [""];
      for (k = o + 2; k < end; k += 1) {
        if (d[k]) { s[s.length - 1] += String.fromCharCode(d[k]); } else { s.push(""); }
      }
      out.push(s);
      o = end;
    }
    return out;
  }

  /* DOS: 0x807E0 for the sets, 0x80AD4 for a ship; record: tech.md#ships
   * The ships in the room's order: the seven that have a file of their own
   * among twelve places, then the two sets. */
  function ships(open) {
    var list = [], n, f, b;
    function lines(s, from) {                               // up to the first empty one
      var out = [];
      for (; s[from]; from += 1) { out.push(s[from]); }
      return out;
    }
    for (n = 1; n <= 12; n += 1) {
      f = open("RESOURCE/SHIP" + n + ".LFD");
      if (!f) { list.push(null); continue; }
      b = blocks(resources([f])("TEXT", "ship" + n));
      list.push({ name: b[0][0], file: b[3][0], model: b[3][1], data: lines(b[3], 2) });
    }
    [["SHIPSET1", "species.lfd"], ["SHIPSET2", "species2.lfd"]].forEach(function (set) {
      blocks(resources([open("RESOURCE/" + set[0] + ".LFD")])("TEXT", set[0])).forEach(function (s) {
        list.push({ name: s[0], file: set[1], model: s[1], data: lines(s, 2) });
      });
    });
    return list;
  }

  /* DOS: 0x56048 with the room's 0x79560 and 0x78E70; record: tech.md#view
   * The memory that the renderer works in: the game's data segment at its link
   * address, the view's variables, and space for what the original allocates. */
  var DATA = 0xC0000, POOL = 0x110000, POINTS = 0x120000, LEFT = 0x160000, RIGHT = 0x160400, CANVAS = 0x161000, MODEL = 0x171000;
  function machine(exe) {
    var m = new Uint8Array(0x180000), v = new DataView(m.buffer), w = VIEW.r - VIEW.l, h = VIEW.b - VIEW.t, y;
    m.set(exe.subarray(0xE8800, 0xE8800 + 0x13547), DATA);
    function word(a, x) { v.setUint16(a, x, true); }
    function long(a, x) { v.setInt32(a, x, true); }
    word(0xD4C1E, w); word(0xD4C20, h); long(0xEB148, 0x140); long(0xEB150, 0x140);
    long(0xEB13C, 0x100); long(0xEB140, 0x80); m[0xEB771] = 8; word(0xEB144, 1); word(0xEB72C, 0xE8BA); long(0xEC170, -30);
    word(0xEB730, 0); word(0xEB734, 0x10); word(0xEB732, 1); m[0xEB74A] = 1; m[0xEB75F] = 0x40; long(0xD0E08, 1);
    long(0xD4014, 0x49E6); long(0xD4018, 0x49E6); long(0xD401C, 0x49E6);
    word(0xEB6AE, 0x7FFF); word(0xEB71E, 0x400); word(0xEB724, 0xFFFF); m[0xC5504] = 0;
    long(0xEAC64, POOL); word(0xCDDE6, 0xC000); long(0xEBF0C, POINTS); long(0xCDDF0, LEFT); long(0xCDDF4, RIGHT);
    long(0xCDDEC, CANVAS + VIEW.t * WIDTH + VIEW.l);
    for (y = 0; y < h; y += 1) { m[POOL + 0xC000 + 2 * y] = 1; m[POOL + 0xC001 + 2 * y] = w; }   // nothing covers it
    return { memory: m, view: v, word: word };
  }

  /* DOS: 0x78E70, 0x79560; record: tech.md#view
   * The window with a ship in it: `load` takes one of `ships`, `draw` puts it onto
   * the canvas, over what is there. */
  function View(exe, log) {
    var box = machine(exe), m = box.memory;
    this.load = function (open, s) {
      var d = resources([open("RESOURCE/" + s.file.toUpperCase())])("SHIP", s.model).subarray(2);   // after its length
      m.fill(0, MODEL);
      m.set(d, MODEL);
      return d;
    };
    this.draw = function (canvas, angle, round) {
      var y;
      m.set(canvas, CANVAS);
      for (y = 0; y < VIEW.b - VIEW.t; y += 1) { box.view.setInt32(LEFT + 4 * y, 0, true); box.view.setInt32(RIGHT + 4 * y, VIEW.r - VIEW.l, true); }
      new global.TIEFlight.Flight(m, 0, log || function () {}).room(MODEL, angle, round);
      canvas.set(m.subarray(CANVAS, CANVAS + canvas.length));
    };
  }

  /* `input(frame)` as in tie-menu.js.  `kept` is what the game remembers from
   * visit to visit: { ship, round }. */
  function Room(open, standard, before, input, kept) {
    var find = resources(["BLUEPRNT", "EMPIRE", "TIETEXT0"].map(function (n) { return open("RESOURCE/" + n + ".LFD"); }));
    var film = new Film(find, "blueprnt", standard && find("PLTT", "standard"), before);
    var texts = find("TEXT", "tietext0"), fonts = [new Font(find("FONT", "font8")), new Font(find("FONT", "font6"))];
    var list = ships(open), view = new View(open("Z_TIE__.EXE"));
    var arrows = film.actor("arrows"), door = film.actor("bludoor"), exit = film.actor("bluexfrt");
    var held = null, was = false, next = 0, frames = 0, at = { x: 0, y: 0, button: false }, pressed = 0;
    var angle = 0x4C00, shown = -1, model = null, written = 0, size = 0;    // [F6534] ... [F599A]
    kept = kept || {};
    kept.ship = kept.ship || 0;                             // [FB3FE]
    kept.round = kept.round || 0;                           // [F6546]

    function ship() { return list[kept.ship]; }
    /* DOS: 0x9D874; record: menu.md#text */
    function write(canvas, s, l, t, r, b, font, colour) {
      font.draw(canvas, s, l + (r - l - font.width(s) >> 1), t + (b - t - font.height >> 1), colour);
    }
    function scene(layer, step, paint) {
      film.add({ name: "", layer: layer, shown: true, frames: [new Uint8Array(10)], state: 0, x: 0, y: 0,
        clip: { l: 0, t: 0, r: WIDTH, b: 200 }, step: step, paint: paint });
    }

    /* DOS: 0x6E62C; record: tech.md#projectors
     * Its light follows the ship's number round after round of eleven pictures. */
    film.actors("projctr").forEach(function (p) {
      p.step = function (o, frame) {
        var a = o.state % 11, b = kept.ship % 11;
        if (!frame) { o.state = o.second * 11; }
        else if (a !== b) { o.state += a < b ? 1 : -1; }
      };
    });
    /* DOS: 0x6E6A8; record: tech.md#door */
    door.step = function (o, frame) {
      if (!frame) { o.flag = 0; }
      if (o.flag) {
        if (o.state < o.frames.length - 1) { o.state += 1; }
        o.flag = 0;
        exit.second = 1;
      } else {
        if (o.state > 0) { o.state -= 1; }
        exit.second = 0;
      }
    };
    /* DOS: 0x6EA5C; record: tech.md#door */
    exit.hidden = function (o) { return !o.second; };
    exit.paint = function (o, canvas) {
      var d = o.frames[0];
      write(canvas, textLine(texts, 0xAA), u16(d, 0), u16(d, 2), u16(d, 4) + 1, u16(d, 6) + 1, fonts[0], 15);
    };

    /* DOS: 0x6E768; record: tech.md#text */
    scene(0, null, function (o, canvas) { write(canvas, ship().name, 98, 153, 257, 161, fonts[0], 15); });
    scene(0, null, function (o, canvas) { write(canvas, textLine(texts, 0x21), 98, 167, 257, 175, fonts[0], 15); });
    /* DOS: 0x6E7CC, 0x6EAB4, 0x6E820; record: tech.md#text
     * The data appear line by line and fade in and out, then in again. */
    scene(10, function (o, frame) {
      if (frame && shown === kept.ship) { written = (written + 1) % 320; return; }
      shown = kept.ship;
      written = 0;
      model = view.load(open, ship());
      size = (u16(model, 12) >> 1) << (model[0x20] << 24 >> 24);
      size = size * 0x645 >> 16;
      size = size < 100 ? ((size + 2) / 5 | 0) * 5 : ((size + 0x19) / 50 | 0) * 50;
    }, function (o, canvas) {
      var n = written, d = ship().data, v = n - 8, i, top;
      function line(s, y, k) {
        write(canvas, s, VIEW.l, y, VIEW.r, y + 8, fonts[1], 0x18 + (n < 0x8E ? Math.min(k, 7) : 0x94 - n));
      }
      if (n > 0x94) { return; }
      if (v >= 0) { line(ship().name, VIEW.t, v); }
      if (v >= 2) { line(textLine(texts, 0x22).replace("%ld", size), VIEW.t + 8, v - 2); }
      v = n - 0x10;
      top = 0x98 - 8 * (d.length + 1);
      for (i = 0; i < d.length && v >= 0; i += 1, v -= 4) { line(d[i], top + 8 * i, v); }
    });

    /* DOS: 0x79560, 0x7975C; record: tech.md#view */
    scene(20, function (o, frame) {
      kept.round = kept.round + 0x1F0 & 0xFFFF;
      angle = angle + (frame & 0x40 ? 0x40 : -0x40) & 0xFFFF;
    }, function (o, canvas) { view.draw(canvas, angle, kept.round); });

    /* DOS: 0x80918, 0x809B8; record: tech.md#ships */
    function another(way) {
      do { kept.ship = (kept.ship + way + list.length) % list.length; } while (!ship());
    }

    var self = this;
    this.next = function () { return next; };
    this.state = function () { return { ship: kept.ship, written: written, angles: [angle, kept.round] }; };
    this.film = film;
    this.play = function () {
      return film.play({
        /* DOS: 0xAB5A8, 0xABC00, 0x6E4B8, 0x6E5DC; record: tech.md#places
         * As in the menu, but a button keeps the pointer and does what it does
         * when it is let go, wherever the pointer is then. */
        input: function (frame) {
          var event, i, k;
          at = input(frame);
          event = at.button ? (was ? 2 : 1) : (was ? 3 : 0);
          was = at.button;
          frames = frame;
          function inside(p) { return at.x >= p.l && at.x < p.r && at.y >= p.t && at.y < p.b; }
          i = held || BUTTONS.concat(DOOR).filter(inside)[0];
          if (!i) { return; }
          if (event === 1) { held = i; }
          if (event === 3) { if (held) { held = null; } else { event = 0; } }
          if (i === DOOR) {
            door.flag = 1;
            if (event === 3) { next = DOOR.state; }
            return;
          }
          k = BUTTONS.indexOf(i);
          if (event === 1) { arrows.shown = true; arrows.state = k; arrows.x = k < 2 ? -32 : 0x13; }
          if (event === 3) { arrows.shown = false; pressed = k + 1; }
        },
        /* DOS: 0x6E588, 0x6E610; record: tech.md#places */
        update: function () {
          if (pressed === 1) { another(-1); }
          if (pressed === 2) { angle = angle + 0x1000 & 0xFFFF; }
          if (pressed === 3) { another(1); }
          if (pressed === 4) { angle = angle - 0x1000 & 0xFFFF; }
          pressed = 0;
        },
        over: function () { return next !== 0; },
        pointer: function (screen) { if (frames) { global.TIEMenu.drawPointer(screen, at.px ?? at.x, at.py ?? at.y); } }
      });
    };
  }

  global.TIETech = { Room: Room, View: View, VIEW: VIEW, ships: ships };
}(typeof globalThis !== "undefined" ? globalThis : this));
