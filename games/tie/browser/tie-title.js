/*
 * TIE Fighter's title as Z_TIE__.EXE runs it (state 8, 0x668A0): the line of
 * the long time ago, the name that flies off among the stars, and the text that
 * climbs up the screen and away.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/title.md.  Addresses are link addresses in Z_TIE__.EXE.
 * It is no film but a program of its own on the film player's actors, colours
 * and transitions (tie-film.js).  Pictures, font, palette and words come from
 * the player's TITLE.LFD and EMPIRE.LFD, the table that thins out the lines from
 * the player's Z_TIE__.EXE.
 */
(function (global) {
  "use strict";

  var Film = global.TIEFilm.Film, resources = global.TIEFilm.resources, makeActor = global.TIEFilm.makeActor;
  var pltt = global.TIEFilm.pltt, WIDTH = global.TIEFilm.WIDTH, HEIGHT = global.TIEFilm.HEIGHT;
  var Font = global.TIEMenu.Font, textLine = global.TIEMenu.textLine;
  var DATA = 0xE8800 - 0xC0000;                 // the data object in the file

  var LINES = 18, ROWS = 20, SLOTS = 10;        // lines of the text, screen rows of one, room for as many
  var HORIZON = 0x28;                           // where a line has no width left
  var END = 0x2B2;

  /* DOS: 0x67148 (the start of the lines), 0x671FC (their pictures), 0x66EE0
   * (a step), 0x66FD4 (the picture of all); record: title.md#the-text */
  function makeText(film, exe, words, font) {
    var page = new Uint8Array(WIDTH * HEIGHT), lines = [], order = [], self, i;
    for (i = 0; i < ROWS; i += 1) { order.push(exe[DATA + 0xCE3E4 + 2 * i] | exe[DATA + 0xCE3E5 + 2 * i] << 8); }
    for (i = 0; i < LINES; i += 1) { lines.push({ y: 100 + HEIGHT + 28 * i, part: 0, speed: 1, more: 0, there: true, written: false }); }

    function actor(layer) {
      return { name: "", x: 0, y: 0, layer: layer, shown: true, frames: null, paint: null, step: null };
    }

    function write(l, i) {
      var s = textLine(words, i), top = i % SLOTS * ROWS;
      if (l.written || l.y > HEIGHT) { return; }
      page.fill(0, top * WIDTH, (top + ROWS) * WIDTH);
      font.draw(page, s, WIDTH - font.width(s) >> 1, top + (ROWS - font.height >> 1), 15);
      l.written = true;
    }

    /* The nearer the horizon the slower: from the lower edge on the speed loses
     * 0x10 of 0x1000 every frame. */
    function step(l) {
      if (!l.there) { return; }
      l.part += l.more;
      if (l.part >= 0x1000) { l.part -= 0x1000; l.y -= 1; }
      l.y -= l.speed;
      if (l.y >= HEIGHT) { return; }
      l.more -= 0x10;
      if (l.more < 0) {
        l.more += 0x1000;
        if (l.speed > 0) { l.speed -= 1; } else { l.there = false; }
      }
    }

    /* DOS: 0x877E0: one row of the page, `w` pixels wide */
    function row(canvas, from, y, w, colour) {
      var skip = (WIDTH / w | 0) - 1, more = ((WIDTH % w) << 16) / w | 0, part = skip, to = y * WIDTH + (WIDTH >> 1) - (w >> 1), n;
      for (n = 0; n < w; n += 1) {
        if (page[from]) { canvas[to + n] = colour; }
        from += 1 + skip;
        part += more;
        if (part > 0xFFFF) { part &= 0xFFFF; from += 1; }
      }
    }

    function draw(canvas) {
      lines.forEach(function (l, i) {
        var y = l.y, far = 2 * (y - HORIZON) - (l.part >= 0x800 ? 1 : 0), k, w;
        if (!l.there) { return; }
        for (k = 0; k < ROWS; k += 1) {
          if (order[k] > far) { continue; }
          w = WIDTH - 2 * (HEIGHT - y);
          if (y < HEIGHT && w) {
            row(canvas, (i % SLOTS * ROWS + k) * WIDTH, y, w, Math.max(0x60, (y - HORIZON >> 1) + 0x60 - self.dim));
          }
          y += 1;
        }
      });
    }

    self = { dim: 0, end: function () { lines.forEach(function (l) { l.there = false; }); } };
    self.pages = actor(10);
    self.pages.draw = function () { lines.forEach(write); };
    self.climb = actor(0);
    self.climb.step = function () { lines.forEach(step); };
    self.climb.draw = draw;
    film.add(self.pages);
    film.add(self.climb);
    return self;
  }

  /* DOS: 0x668A0; record: title.md
   * open(name) gives a file of the player's TIECD folder, `before` is what the
   * display has.  Enter or the right button goes on to the registration, the
   * space bar or the left one to the first film; that is the caller's. */
  function Title(open, before) {
    var find = resources([open("RESOURCE/TITLE.LFD"), open("RESOURCE/EMPIRE.LFD")]);
    var film = new Film(find, null, null, before);
    var ago = put(0, 0, 20, "along"), name = put(30, 32, 20, "starwars"), stars = put(0, 0, 100, "stars");
    var text = makeText(film, open("Z_TIE__.EXE"), find("TEXT", "title"), new Font(find("FONT", "helv-20")));
    var over = false, zoom = 12, count = 0;

    function put(x, y, layer, title) {
      var o = makeActor(find, "DELT", title);
      o.x = x;
      o.y = y;
      o.layer = layer;
      o.shown = true;
      film.add(o);
      return o;
    }

    /* DOS: the times of 0x92CFC; record: title.md#frames */
    ago.step = function (o, frame) { o.shown = frame < 0x26; };

    /* DOS: 0x66E80; record: title.md#frames */
    stars.step = function (o, frame) {
      if (!frame) { o.shown = false; }
      if (frame === 0x26) { film.transition(2, 2); }
      if (frame === 0x27) { o.shown = true; }
    };

    /* DOS: 0x66CB8; record: title.md#the-name
     * The version for a fast machine; a slow one (0x66DFC) leaves out the flight. */
    name.step = function (o, frame) {
      var c = film.colours, i;
      if (!frame) { o.shown = false; return; }
      if (frame === 0x54) {
        c.target.set(c.current);
        for (i = 3 * 0x51; i < 3 * 0x61; i += 1) { c.target[i] = 0; }
        film.transition(2, 5);
      }
      if (frame === 0x27) {
        o.shown = true;
        o.scale = { x: 0x1CC, y: 0x1CC };
      }
      if (o.scale) {
        o.scale.x = Math.max(1, o.scale.x - zoom);
        o.scale.y = Math.max(1, o.scale.y - zoom);
      }
      if (frame > 0x27 && frame < 0x64) {
        count += 0x30;
        if (count >= 0x100) { count -= 0x100; zoom -= 1; }
      }
      if (frame === 0x64) { o.shown = false; }
    };

    this.play = function () {
      return film.play({
        input: function () {},
        update: function (frame) {
          if (!frame) {
            film.palette(pltt(find("PLTT", "title")));
            film.palette(pltt(find("PLTT", "standard")));
            film.transition(2, 2);
          }
        },
        pointer: function () {},
        /* DOS: 0x66B9C; record: title.md#frames */
        after: function (frame) {
          if (frame >= 0x26C && frame & 1) { text.dim += 1; }
          if (frame === END - 1) { text.end(); }
          over = frame === END;
        },
        over: function () { return over; }
      });
    };
    this.left = film.left;
  }

  global.TIETitle = { Title: Title };
}(typeof globalThis !== "undefined" ? globalThis : this));
