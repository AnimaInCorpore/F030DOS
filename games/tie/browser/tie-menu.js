/*
 * TIE Fighter's main menu as Z_TIE__.EXE runs it (state 110, 0x70820): the
 * hangar with its doors, the sign that names the place under the pointer, the
 * pointer, and the state that a click leads to.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/menu.md.  Addresses are link addresses in Z_TIE__.EXE.
 * What stands still is the film `mainmenu`, played by tie-film.js.
 *
 * The caller says for each frame where the pointer is and whether the button
 * is down; the texts come from the game's own TIETEXT0.LFD.
 */
(function (global) {
  "use strict";

  var Film = global.TIEFilm.Film, makeActor = global.TIEFilm.makeActor;
  var WIDTH = global.TIEFilm.WIDTH, HEIGHT = global.TIEFilm.HEIGHT;

  function u16(b, o) { return b[o] | b[o + 1] << 8; }
  function refuse(what) { throw new Error("not proven: " + what); }

  /* DOS: 0x70820 ff., the areas that it makes, in its order: left, top, right,
   * bottom (exclusive), the state that a click leads to and the text's number;
   * record: menu.md#places */
  var PLACES = [
    { door: 2, l: 82, t: 64, r: 128, b: 90, state: 160, text: 0x2A },
    { door: 3, l: 220, t: 64, r: 260, b: 90, state: 150, text: 0x25 },
    { door: 4, l: 272, t: 68, r: 304, b: 94, state: 140, text: 0x26 },
    { door: 5, l: 0, t: 110, r: 34, b: 146, state: 101, text: 0x27 },
    { door: 6, l: 44, t: 96, r: 82, b: 126, state: 120, text: 0x28 },
    { door: 7, l: 130, t: 86, r: 168, b: 106, state: 130, text: 0x29 }
  ];
  var DOORS = ["m-hang-d", "m-door-1", "m-door-2", "m-door-3", "m-door-4", "m-door-5", "m-door-6", "m-door-7"];

  /* DOS: 0xA2570, 0xA22E4: string `line` of a block of a TEXT record, the first
   * one if none is named; record: menu.md#text */
  function textLine(d, line, block) {
    var o = 4, end, s = "";
    for (; block > 0; block -= 1) { o += 2 + u16(d, o - 2); }
    end = o + u16(d, o - 2);
    for (; line > 0; line -= 1) {
      while (o < end && d[o]) { o += 1; }
      o += 1;
    }
    for (; o < end && d[o]; o += 1) { s += String.fromCharCode(d[o]); }
    return s;
  }

  /* DOS: 0x9CB9C, a FONT record; record: menu.md#font */
  function Font(d) {
    var first = u16(d, 0), count = u16(d, 2), bytes = u16(d, 4) >> 3, height = u16(d, 6);
    var widths = 12, glyphs = widths + count, SPACE = 1;    // 0x9C9C3

    function glyph(c) {
      var i = c.charCodeAt(0) - first;
      if (c.charCodeAt(0) < 3) { refuse("a colour change in a text"); }
      return i >= 0 && i < count ? i : -1;
    }
    /* DOS: 0x9D4D0; record: menu.md#font */
    this.width = function (s) {
      var w = 0, i, g;
      for (i = 0; i < s.length; i += 1) {
        g = glyph(s[i]);
        if (g >= 0) { w += d[widths + g] + (i + 1 < s.length ? SPACE : 0); }
      }
      return w;
    };
    this.height = height;
    /* DOS: 0xB2A80, and 0x9D994 for the end of the window, the line that is not
     * drawn any more; record: menu.md#font */
    this.draw = function (canvas, s, x, y, colour, shadow, end) {
      var i, g, line, k, at, p;
      for (i = 0; i < s.length; i += 1) {
        g = glyph(s[i]);
        if (g < 0) { continue; }
        for (line = 0; line < height; line += 1) {
          at = glyphs + (g * height + line) * bytes;
          for (k = 0; k < d[widths + g]; k += 1) {
            if (d[at + (k >> 3)] & 0x80 >> (k & 7)) {
              p = (y + line) * WIDTH + x + k;
              canvas[p] = colour;
              if (shadow !== undefined) {
                canvas[p + 1] = shadow;
                if (y + line + 1 < (end || HEIGHT)) { canvas[p + WIDTH] = shadow; }
              }
            }
          }
        }
        x += d[widths + g] + SPACE;
      }
    };
  }

  /* DOS: 0x9B965 with the first of XCURSOR.C's two built-in pictures, an arrow
   * of thirteen lines with its tip at 0,0, colour 15 with a rim of colour 2;
   * record: menu.md#pointer */
  function drawPointer(screen, x, y) {
    var line, k, inside, rim;
    function put(at, c) {
      if (x + at < WIDTH && y + line < HEIGHT) { screen[(y + line) * WIDTH + x + at] = c; }
    }
    for (line = 0; line < 13; line += 1) {
      inside = line < 9 ? line : 24 - 2 * line;
      rim = line < 9 ? 1 : 2;
      put(0, 2);
      for (k = 1; k <= inside; k += 1) { put(k, 15); }
      for (k = 1; k <= rim; k += 1) { put(inside + k, 2); }
    }
  }

  /* `input(frame)` returns { x, y, button }, what the frame takes for the mouse;
   * and px, py if the pointer is elsewhere, after a click between two frames. */
  function Menu(find, before, input) {
    var film = new Film(find, "mainmenu", find("PLTT", "standard"), before);
    var texts = find("TEXT", "tietext0"), font = new Font(find("FONT", "font8"));
    var sign = makeActor(find, "DELT", "title");
    var held = null, was = false, next = 0, frames = 0, at = { x: 0, y: 0, button: false };
    var self = this;

    /* DOS: 0x70FF8; record: menu.md#doors */
    DOORS.forEach(function (name) {
      film.actor(name).step = function (o) {
        if (o.flag) {
          if (o.state < o.frames.length - 1) { o.state += 1; }
          o.flag = 0;
        } else if (o.state > 0) {
          o.state -= 1;
        }
      };
    });

    /* DOS: 0x70E14; record: menu.md#sign */
    sign.step = function (o) {
      o.shown = o.flag === 1;
      o.flag = 0;
    };

    /* DOS: 0x70E78, 0x9D874, 0x9ADFC; record: menu.md#sign
     * The text stands in the middle of the picture's box, twice. */
    sign.paint = function (o, canvas) {
      var d = o.frames[0], l = u16(d, 0), t = u16(d, 2), r = u16(d, 4) + 1, b = u16(d, 6) + 1;
      var s = textLine(texts, o.place.text);
      var x = l + (r - l - font.width(s) >> 1), y = t + (b - t - font.height >> 1);
      font.draw(canvas, s, x + 1, y + 1, 16);
      font.draw(canvas, s, x, y, 15);
    };
    film.add(sign);

    /* DOS: 0x70CC0; record: menu.md#places */
    function over(place, event) {
      film.actor(DOORS[place.door]).flag = 1;
      sign.flag = 1;
      sign.place = place;
      if (event === 3) { place.next = place.state; }
    }

    this.next = function () { return next; };
    this.play = function () {
      PLACES.forEach(function (p) { p.next = 0; });
      return film.play({
        /* DOS: 0xAB5A8, 0xABC00; record: menu.md#input
         * An area where the button went down keeps the pointer until it is up. */
        input: function (frame) {
          var event, place;
          at = input(frame);
          event = at.button ? (was ? 2 : 1) : (was ? 3 : 0);
          was = at.button;
          frames = frame;
          place = held || PLACES.filter(function (p) {
            return at.x >= p.l && at.x < p.r && at.y >= p.t && at.y < p.b;
          })[0];
          if (!place) { return; }
          if (event === 1) { held = place; }
          if (event === 2 && !held) { event = 0; }
          if (event === 3) {
            if (held) { held = null; } else { event = 0; }
          }
          over(place, event);
        },
        /* DOS: 0x70DD4, 0x9F15C; record: menu.md#places */
        update: function () {
          PLACES.forEach(function (p) { if (p.next) { next = p.next; } });
        },
        over: function () { return next !== 0; },
        /* DOS: 0x70C8C: the pointer is shown after the first frame */
        pointer: function (screen) { if (frames) { drawPointer(screen, at.px ?? at.x, at.py ?? at.y); } }
      });
    };
    self.film = film;
  }

  global.TIEMenu = { Menu: Menu, Font: Font, textLine: textLine, drawPointer: drawPointer, PLACES: PLACES };
}(typeof globalThis !== "undefined" ? globalThis : this));
