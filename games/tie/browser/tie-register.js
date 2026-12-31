/*
 * TIE Fighter's registration as Z_TIE__.EXE runs it (function 0x7A4C0): the desk
 * where a pilot signs in, before the main menu (state 100) and behind its door 5
 * (state 101).  A list of the pilots, a field for a name, what the Empire knows of
 * the pilot, a dialog to delete one, and the door that a guard keeps shut for
 * those without a name and for the dead.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/register.md.  Addresses are link addresses in Z_TIE__.EXE.
 * What stands still is the film `register` or `reg2`, played by tie-film.js.
 *
 * Texts come from the player's TIETEXT0.LFD.  `disk` is where the pilots are:
 * names() in the order of the directory, without .TFR, read(name), write(name,
 * bytes) and remove(name).
 */
(function (global) {
  "use strict";

  var Film = global.TIEFilm.Film, WIDTH = global.TIEFilm.WIDTH;
  var Font = global.TIEMenu.Font, textLine = global.TIEMenu.textLine;

  var RECORD = 0x788;                                       // a pilot; its file has it twice
  var FATE = 1, RANK = 2, LEVEL = 3, SCORE = 4;             // [FABC9], [FABCA], [FABCB], [FABCC]
  var LINES = 10, LONGEST = 8, SHADOW = 0x10;

  /* DOS: 0x7A4C0 ff., the areas that it makes: left, top, right, bottom, the last
   * two exclusive; record: register.md#places */
  var DOOR = { l: 240, t: 80, r: 320, b: 150, state: 110 };
  var LIST = { l: 75, t: 102, r: 127, b: 174 };
  var NAME = { l: 75, t: 176, r: 127, b: 186 };
  var BACK = { l: 75, t: 189, r: 85, b: 197 };
  var ON = { l: 117, t: 189, r: 127, b: 197 };
  var DISPLAY = { l: 149, t: 102, r: 201, b: 188 };
  var ERASE = { l: 148, t: 189, r: 200, b: 198 };
  var PAGES = { l: 92, t: 192, r: 111, b: 196 };            // 0x7AC80
  /* DOS: 0x7C50C; record: register.md#dialog */
  var DIALOG = { l: 70, t: 77, r: 250, b: 123 };
  var YES = { l: 74, t: 103, r: 124, b: 119, text: 0x13, answer: 1 };
  var NO = { l: 196, t: 103, r: 246, b: 119, text: 0x14, answer: 2 };

  function inside(p, x, y) { return x >= p.l && x < p.r && y >= p.t && y < p.b; }

  /* DOS: 0xA4A8C; record: register.md#drawing */
  function fill(canvas, l, t, r, b, colour) {
    for (; t < b; t += 1) { if (r > l) { canvas.fill(colour, t * WIDTH + l, t * WIDTH + r); } }
  }
  /* DOS: 0xA49C4; record: register.md#drawing */
  function line(canvas, x, y, length, colour) { fill(canvas, x, y, x + length, y + 1, colour); }

  /* DOS: 0xA4C28, 0xA4E18: a box with a rim of one pixel, its top or its bottom
   * lit; record: register.md#drawing */
  function box(canvas, p, d, sides, lit, colour, pressed) {
    var l = p.l + d, t = p.t + d, r = p.r - d, b = p.b - d;
    fill(canvas, l, t, r, b, sides);
    line(canvas, l, pressed ? b - 1 : t, r - l, lit);
    fill(canvas, l + 1, t + 1, r - 1, b - 1, colour);
  }

  /* DOS: 0xABC00, 0xAB5A8, 0xABE68, 0xABE88, 0xABEA4; record: register.md#input
   * What the mouse says to the areas.  `press(x, y)` returns the area that takes a
   * button that goes down, or null; `hover` is for an area that wants the pointer. */
  function Mouse() {
    var state = 0, held = null, before = 0;                 // [D3010], [D300C], [D2C00]
    this.clear = function () { state = 0; held = null; };
    this.take = function (at, host) {
      var b = at.button | 0, gone = before & ~b, left = 0, right = 0, area;
      before = b;
      if (!b && !gone && !state) {
        if (at.key) { host.key(at.key); }
      } else {
        if (state !== 2 && state !== 4) {
          if (b & 1) { left = state ? 2 : 1; }
          else if (gone & 1) {
            if (state === 1) { left = 3; } else if (state === 3) { state = b & 2 ? 4 : 0; }
          }
        }
        if (state !== 1 && state !== 3) {
          if (b & 2) { right = state ? 2 : 1; }
          else if (gone & 2) {
            if (state === 2) { right = 3; } else if (state === 4) { state = b & 1 ? 3 : 0; }
          }
        }
      }
      if (held) {
        area = held;
        if (left === 3 || right === 3) { held = null; state = 0; area.up(at.x, at.y); }
        else if (area.over) { area.over(at.x, at.y); }
        return;
      }
      if (left === 1 || right === 1) {
        area = host.areas().filter(function (p) { return inside(p.at, at.x, at.y) && p.up; })[0];
        if (area) {
          held = area;
          state = left === 1 ? 1 : 2;
          if (area.down) { area.down(at.x, at.y); }
        } else {
          state = left === 1 ? 3 : 4;
        }
        return;
      }
      area = host.areas().filter(function (p) { return inside(p.at, at.x, at.y); })[0];
      if (area && area.hover) { area.hover(); }
    };
  }

  /* DOS: 0x7BE54: a file that has no whole record is no pilot; record: register.md#pilots */
  function pilot(disk, name) {
    var d = disk.read(name);
    return d && d.length >= RECORD ? d.slice(0, RECORD) : null;
  }

  /* `kept` is what the game remembers: { last, level, pilot }.  `input()` returns
   * what a frame takes: { x, y, button, key }: the buttons' bits (the Enter key is
   * the right one here) and a character or 0; blink() which half of its half second
   * the cursor is in when it is drawn (0x8F930). */
  function Room(find, before, input, blink, disk, kept, first) {
    var film = new Film(find, first ? "register" : "reg2", find("PLTT", "standard"), before);
    var texts = find("TEXT", "tietext0"), fonts = [new Font(find("FONT", "font8")), new Font(find("FONT", "font6"))];
    var door = film.actor("reg-dora"), guard = film.actor("reg-trpa"), buttons = film.actors("reg-btns");
    var name = "", list = [], count = 0, chosen = -1, top = 0, page = 0, pages = 1;
    var step = 0, shown = 0, touched = false;               // the display's +1D and +1F, the name's +17 bit 0
    var decided = 0, next = 0, frames = 0, at = { x: 0, y: 0 }, moved = null, mouse = new Mouse();
    kept.last = kept.last || "";                            // [D14D6]
    kept.level = kept.level === undefined ? 1 : kept.level; // [F5042]
    kept.pilot = kept.pilot || new Uint8Array(RECORD);      // [FABC8]

    /* DOS: 0x92DE0 from 0x7B0A0; record: register.md#pages
     * The film numbers its three buttons (+5C) in its first frame. */
    function face(n, picture) { buttons.forEach(function (o) { if (o.second === n) { o.state = picture; } }); }

    /* DOS: 0x8F688; record: register.md#input
     * The game moves the pointer; `input.moved` is told, if there is such a thing. */
    function warp(x, y) { moved = { x: x, y: y }; if (input.moved) { input.moved(x, y); } }
    function pointer(screen) {
      var p = moved || { x: at.x, y: at.y };
      if (frames) { global.TIEMenu.drawPointer(screen, p.x, p.y); }
    }
    /* DOS: 0x9D8D8 (at x, y), 0x9D874 (in the middle of a box), between 0x9CF70 and
     * 0x9CFF0 with a shadow, which makes the text a pixel wider and higher; record:
     * menu.md#text */
    function write(canvas, s, x, y, font, colour, shadow, end) { fonts[font].draw(canvas, s, x, y, colour, shadow, end); }
    function middle(canvas, s, l, t, r, b, font, colour, shadow) {
      var more = shadow === undefined ? 0 : 1;
      write(canvas, s, l + (r - l - fonts[font].width(s) - more >> 1), t + (b - t - fonts[font].height - more >> 1), font, colour, shadow);
    }

    /* DOS: 0x7BC00: the place in the list of the pilot with the number n, those
     * that are none left out; record: register.md#pilots */
    function place(n) {
      var i;
      for (i = 0; i < list.length; i += 1) {
        if (list[i].name) { if (!n) { return i; } n -= 1; }
      }
      return -1;
    }
    /* DOS: 0x7BC84; record: register.md#pilots */
    function entry(n) { return n < 0 ? null : list[place(n)] || null; }

    /* DOS: 0x801B4; record: register.md#record */
    function blank() {
      kept.pilot.fill(0);
      kept.pilot[LEVEL] = kept.level;
      kept.pilot.fill(2, 0x5A, 0x66);
    }
    /* DOS: 0x80244; record: register.md#record */
    function load(s) {
      var d = disk.read(s);
      kept.level = 1;
      if (!d) { return false; }
      kept.pilot.set(d.subarray(0, RECORD));
      kept.last = s;
      kept.level = kept.pilot[LEVEL];
      return true;
    }
    /* DOS: 0x8030C, 0x80374; record: register.md#record */
    function create(s) {
      var out = new Uint8Array(2 * RECORD), old = disk.read(s);
      blank();
      if (old) { out.set(old.subarray(0, 2 * RECORD)); out[RECORD + LEVEL] = kept.level; }
      else { out.set(kept.pilot, RECORD); }
      out.set(kept.pilot);
      disk.write(s, out);
    }

    /* DOS: 0x7B2CC: whose name is in the field; record: register.md#name */
    function look() {
      var n;
      for (n = 0; n < count && entry(n).name !== name; n += 1) { }
      if (n === count) { chosen = -1; return; }
      if (n === chosen) { return; }
      chosen = n;
      if ((n / LINES | 0) !== page) { page = n / LINES | 0; top = page * LINES; }
    }

    /* DOS: 0x7BD28, 0x7C078; record: register.md#pilots
     * The name of the last pilot is compared with every file, a file that is no
     * pilot has an empty one, and the number found counts those: the original
     * shows another pilot then. */
    function open() {
      var i;
      list = disk.names().map(function (s) {
        var d = pilot(disk, s);
        return d ? { name: s, fate: d[FATE] } : { name: "", fate: 0 };
      });
      count = list.filter(function (p) { return p.name; }).length;
      pages = Math.max(1, (count + 9) / LINES | 0);
      page = 0;
      for (i = 0; i < list.length && list[i].name !== kept.last; i += 1) { }
      if (i < list.length) {
        chosen = i;
        kept.stale = entry(i) ? entry(i).name : kept.stale || "";
        name = kept.stale;
        step = 1;
      }
      kept.last = kept.stale || "";                         // [F6DF8] stays from the last visit
    }

    /* DOS: 0x7B0A0; record: register.md#pages */
    function turn(way) {
      page = way < 0 ? (page > 0 ? page - 1 : pages - 1) : page < pages - 1 ? page + 1 : 0;
      top = page * LINES;
    }

    /* DOS: 0x7BF14; record: register.md#dialog */
    function forget() {
      var i = place(chosen);
      if (chosen >= 0 && i >= 0) {
        list[i].name = "";
        count -= 1;
        pages = Math.max(1, (count + 9) / LINES | 0);
        page = Math.min(page, pages - 1);
        top = page * LINES;
      }
      chosen = -1;
      blank();
    }

    /* DOS: 0x7AD2C, 0x7AE3C; record: register.md#door */
    function hover(click) {
      var p = entry(chosen);
      decided = 0;
      if (!name || p && p.fate) {
        if (!door.shown) { guard.flag = 1; }
        return;
      }
      if (click) { decided = 1; }
      if (!guard.state) { door.flag = 1; }
    }
    /* DOS: 0xACF30, 0xAD308: a button is down while the pointer is in it; record: register.md#pages */
    function button(p) {
      return { at: p, down: function () { p.pressed = 1; }, up: function () { if (p.pressed) { p.hit = true; } p.pressed = 0; },
        over: function (x, y) { p.pressed = inside(p, x, y) ? 1 : 0; } };
    }
    [BACK, ON, ERASE, YES, NO].forEach(function (p) { p.pressed = 0; p.hit = false; });
    ERASE.shown = false;

    /* The areas, the last one made first, as DOS walks through them (0xA9910). */
    var AREAS = [
      button(ERASE),
      { at: DISPLAY },
      button(ON),
      button(BACK),
      { at: NAME, down: function () { touched = true; }, up: function () { touched = true; } },
      /* DOS: 0x7AEA4; record: register.md#list
       * The line where the button is let go, also from outside. */
      { at: LIST, up: function (x, y) {
        var n = top + Math.min(Math.max(((y - LIST.t + 6) / 7 | 0) - 1, 0), LINES - 1), p = entry(n);
        if (p) { kept.last = ""; name = p.name; chosen = n; step = 1; }
      } },
      { at: DOOR, hover: function () { hover(false); }, down: function () { hover(false); }, over: function () { hover(false); },
        up: function () { hover(true); } }
    ];

    /* DOS: 0x7C288, 0x7C408; record: register.md#name */
    function key(c) {
      var s = String.fromCharCode(c).toUpperCase();
      warp(280, 115);                                       // onto the door: Enter is a click there
      if (c === 8 || c === 0x5300) { name = name.slice(0, -1); }
      else if (c < 0x20 || c >= 0x7F || !/[A-Z0-9_-]/.test(s) || name.length >= LONGEST) { return; }
      else { name += s; }
      kept.level = 1;
      kept.pilot[LEVEL] = 1;
      touched = true;
    }

    /* DOS: 0x7C4A8, 0x7C50C, 0x7C688, 0xA0B2C; record: register.md#dialog
     * Its own loop: the film and everything behind it stand still, once the areas
     * have been drawn again over the last picture. */
    function* dialog(frame) {
      var saved = film.canvas.slice(), first = true, answer = 0, m = new Mouse(), both = [button(NO), button(YES)];
      YES.pressed = NO.pressed = 0;
      YES.hit = NO.hit = false;
      warp(160, 100);
      while (!answer) {
        at = input();
        moved = null;
        m.take(at, { areas: function () { return both; }, key: function () { } });
        [NO, YES].forEach(function (p) { if (p.hit) { answer = p.answer; p.hit = false; } });
        if (first) { paint(film.canvas); first = false; }
        paintDialog(film.canvas);
        yield film.present(frame, pointer);
      }
      film.canvas.set(saved);
      yield film.present(frame, pointer);
      warp(160, 180);
      return answer;
    }
    /* DOS: 0x7C688 with 0xA4AE8, 0x9E9D0; record: register.md#dialog */
    function paintDialog(canvas) {
      fill(canvas, DIALOG.l, DIALOG.t, DIALOG.r, DIALOG.b, 0x10);
      box(canvas, DIALOG, 1, 8, 7, 0x17, false);
      middle(canvas, textLine(texts, 0x12) + " " + name + "?", DIALOG.l + 1, DIALOG.t + 1, DIALOG.r - 1, DIALOG.t + 15, 0, 15, SHADOW);
      /* DOS: 0xACF30 with 0x9E89C, 0x9EA88; record: register.md#drawing */
      [YES, NO].forEach(function (p) {
        var d = p.pressed ? 2 : 0;
        fill(canvas, p.l, p.t, p.r, p.b, 0);
        box(canvas, p, 1, 0x12, 0x1C, 0, p.pressed);
        box(canvas, p, 2, 8, 7, p.pressed ? 8 : 0x17, p.pressed);
        middle(canvas, textLine(texts, p.text), p.l, p.t, p.r - d, p.b - d, 0, p.pressed ? 7 : 0x12);
      });
    }

    /* DOS: 0x7AC80; record: register.md#pages */
    film.actor("reg-bak2").paint = function (o, canvas) {
      if (pages > 1) { middle(canvas, (page + 1) + ":" + pages, PAGES.l, PAGES.t, PAGES.r, PAGES.b, 1, 15, SHADOW); }
    };
    /* DOS: 0x7AB60; record: register.md#door */
    door.step = function (o) {
      if (o.flag) {
        if (o.shown) { o.state = Math.min(o.state + 1, o.frames.length - 1); } else { o.shown = true; o.state = 0; }
      } else if (o.shown) {
        if (o.state > 0) { o.state -= 1; } else { o.shown = false; }
      }
      o.flag = 0;
    };
    /* DOS: 0x7AC10; record: register.md#door */
    guard.step = function (o) {
      o.state = o.flag ? Math.min(o.state + 1, o.frames.length - 1) : Math.max(o.state - 1, 0);
      o.flag = 0;
    };

    /* DOS: 0x7AF6C; record: register.md#list */
    function paintList(canvas) {
      var i, p;
      fill(canvas, LIST.l, LIST.t, LIST.r, LIST.b, 0xF0);
      for (i = 0; i < LINES; i += 1) {
        p = entry(top + i);
        if (p) { write(canvas, p.name, LIST.l + 2, LIST.t + 2 + 7 * i, 1, top + i === chosen ? 14 : p.fate ? 4 : 15, SHADOW); }
      }
    }
    /* DOS: 0x7B3B0; record: register.md#name */
    function paintName(canvas) {
      fill(canvas, NAME.l, NAME.t, NAME.r, NAME.b, 0);
      write(canvas, name, NAME.l + 2, NAME.t + 1, 0, 7);
      if (name.length < LONGEST && blink()) { line(canvas, NAME.l + fonts[0].width(name) + 4, NAME.t + 7, 5, 7); }
    }
    /* DOS: 0x7B4DC with 0x7B578, 0x7B710, 0x7B858, 0x7B9B8; record: register.md#display
     * `shown` counts the frames since a pilot was chosen; everything comes from it. */
    function paintDisplay(canvas) {                         // nothing outside the area: 0x94098
      var l = DISPLAY.l, t = DISPLAY.t, r = DISPLAY.r, b = DISPLAY.b, w = r - l, n = shown;
      var fate = kept.pilot[FATE], more = 0, k, i, v, m;
      fill(canvas, l, t, r, b, 0x10);
      if (!step) { return; }
      if (n >= 0x10 && fate) { more = Math.min(n - 15, 6); }                 // a line for what became of him
      if (n > 7) { fill(canvas, l, t, r, Math.min(b, t + 2 * (n - 7)), 0xF0); }
      write(canvas, textLine(texts, 0x0D).slice(0, Math.min(n, 8)), l + 11, t + 1, 1, Math.min(0xF0 + n, 0xF7));
      if (n >= 4) { write(canvas, textLine(texts, 0x0E).slice(0, Math.min(n - 4, 8)), l + 10, t + 7, 1, Math.min(0xEC + n, 0xF7)); }
      if (n < 0x10) { write(canvas, textLine(texts, 0x10), l + 10, t + 0x24, 1, 0x13 + 4 * (n >> 1 & 3)); }
      m = Math.min(n, 15);
      line(canvas, l + 15 - m, t + 0x0E, w - 30 + 2 * m, 0xF0 + (m >> 1));
      line(canvas, l + 15 - m, t + 0x16 + more, w - 30 + 2 * m, 0xF0 + (m >> 1));
      for (i = 0; i < 8 && n > more + 15; i += 1) {
        v = 2 * (n - more - 15) - 7 + i;
        k = t + more + Math.min(v, 0x3E) + 0x17;
        if (v >= 0 && (v < 0x3E || i === 7) && k < b) { line(canvas, l, k, w, 0xF0 + i); }
      }
      if (n === 2) {
        blank();
        if (chosen >= 0 && place(chosen) >= 0 && !load(entry(chosen).name)) { name = ""; chosen = -1; }
        fate = kept.pilot[FATE];
      }
      if (n >= 8) {
        middle(canvas, name, l, t + 0x11, r, t + 0x16, 1, 0xF8 + Math.min(n - 8, 7));
        if (more >= 6) { middle(canvas, textLine(texts, 0x0A + fate), l, t + 0x17, r, t + 0x1C, 1, 0xFC + ((n & 7) >> 1)); }
      }
      k = Math.min(n - more - 0x12, 7);
      if (k >= 0) {
        [[8, 0], [1 + kept.pilot[RANK], 1], [9, 0], [0, 1], [0x1C, 0], [0x1D + kept.pilot[LEVEL], 1]].forEach(function (x, j) {
          var s = x[0] ? textLine(texts, x[0]) : String(new DataView(kept.pilot.buffer, kept.pilot.byteOffset).getUint32(SCORE, true));
          write(canvas, s, l + 2, t + more + 0x18 + 10 * j, x[1], (x[1] ? 0xF8 : 0xF0) + k, SHADOW, b);
        });
      }
      v = 2 * (n - more - 15);
      if (v > 0 && v < 0x3E) { fill(canvas, l, t + more + v + 0x18, r, b, 0x10); }
    }
    /* DOS: 0x7B200; record: register.md#dialog */
    function paintErase(canvas) {
      if (ERASE.shown) {
        middle(canvas, textLine(texts, 0x12), ERASE.l, ERASE.t + 1, ERASE.r, ERASE.b, 1, ERASE.pressed ? 0x12 : 0x14);
      }
    }
    function paint(canvas) { paintErase(canvas); paintDisplay(canvas); paintName(canvas); paintList(canvas); }

    /* DOS: 0xABB4C with 0x7B0A0, 0x7B490, 0x7B270, 0x7AE3C, in the areas' order;
     * record: register.md#frame */
    function* update(frame) {
      var answer;
      if (ERASE.shown) {
        face(2, 4 + ERASE.pressed);
        if (ERASE.hit) {
          ERASE.hit = false;
          answer = yield* dialog(frame);
          if (answer === 1) { disk.remove(name); forget(); }
        }
      }
      if (step === 1) { shown = 0; step = 2; } else if (step && shown < 0x100) { shown += 1; }
      face(1, 1 + 2 * ON.pressed);
      if (ON.hit) { ON.hit = false; turn(1); }
      face(0, 2 * BACK.pressed);
      if (BACK.hit) { BACK.hit = false; turn(-1); }
      if (touched) {
        touched = false;
        kept.last = "";
        look();
        if (name) { step = 1; } else { step = shown = 0; }
      }
      if (decided) {
        next = DOOR.state;
        kept.last = name;
        if (chosen < 0) { create(name); }
        load(name);
      }
    }

    this.next = function () { return next; };
    this.state = function () {
      return { chosen: chosen & 0xFFFF, first: top, pilots: count, shown: shown, name: name,
        drawn: moved ? [moved.x, moved.y] : [at.x, at.y] };
    };
    this.film = film;
    this.play = function () {
      return film.play({
        input: function (frame) {
          at = input();
          moved = null;
          frames = frame;
          mouse.take(at, { areas: function () { return AREAS.filter(function (a) { return a.at !== ERASE || ERASE.shown; }); }, key: key });
        },
        update: update,
        paint: paint,
        /* DOS: 0x7A93C; record: register.md#frame */
        after: function (frame) {
          if (!frame) {
            if (first) { warp(160, 130); }
            open();
          }
          look();
          ERASE.shown = name !== "" && chosen >= 0;
        },
        over: function () { return next !== 0; },
        pointer: pointer
      });
    };
  }

  global.TIERegister = { Room: Room, RECORD: RECORD };
}(typeof globalThis !== "undefined" ? globalThis : this));
