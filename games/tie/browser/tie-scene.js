/*
 * TIE Fighter's animations as Z_TIE__.EXE runs them (function 0x77CE0): the
 * opening after the title, the ways through the hangar's doors, medals, the
 * scenes between the battles.  Each is a film (tie-film.js) with the lines that
 * are said in it, and some have a CUST block, a stream of whole pictures from the
 * CD's ASTREAM folder.
 *
 * Every function here is one or more recovered DOS functions; the record is
 * analysis/functions/films.md.  Addresses are link addresses in Z_TIE__.EXE.
 * Which films there are, and when and where a line stands, comes from the
 * player's Z_TIE__.EXE, the words from TIETEXT0 to 2.LFD.
 */
(function (global) {
  "use strict";

  var Film = global.TIEFilm.Film, resources = global.TIEFilm.resources, WIDTH = global.TIEFilm.WIDTH, HEIGHT = global.TIEFilm.HEIGHT;
  var Font = global.TIEMenu.Font, textLine = global.TIEMenu.textLine;
  var DATA = 0xE8800 - 0xC0000;                     // the data object in the file

  function u16(b, o) { return b[o] | b[o + 1] << 8; }
  function s16(b, o) { return (b[o] | b[o + 1] << 8) << 16 >> 16; }
  function u32(b, o) { return (b[o] | b[o + 1] << 8 | b[o + 2] << 16 | b[o + 3] << 24) >>> 0; }
  function text(b, o, n) {
    var s = "", i;
    for (i = 0; i < n && b[o + i]; i += 1) { s += String.fromCharCode(b[o + i]); }
    return s;
  }

  /* DOS: 0x89600; record: films.md#streams
   * One picture of an ASTREAM file: 40 x 25 blocks of 8 x 8 pixels, each said in
   * terms of the picture before (`had`) or new. */
  function streamPicture(d, had, now) {
    var o = 0, y, x, at, code, from, i, k, m, c, n;
    for (y = 0; y < HEIGHT; y += 8) {
      for (x = 0; x < WIDTH; x += 8) {
        at = y * WIDTH + x;
        code = u16(d, o);
        o += 2;
        if (code === 0x7FFE) { continue; }
        if (code === 0x7FFD) {
          from = at + s16(d, o);
          o += 2;
          for (i = 0; i < 8; i += 1) { now.set(had.subarray(from + i * WIDTH, from + i * WIDTH + 8), at + i * WIDTH); }
        } else if (code === 0x7FFF) {
          from = at + s16(d, o);
          o += 2;
          for (i = 0; i < 8; i += 1) {
            m = d[o++];
            for (k = 0; k < 8; k += 1) {        // the original looks for 0x0B where 0xB0 was meant
              if (!(m >> k & 1) && !(k > 3 && m >> 4 === 0xB)) { now[at + i * WIDTH + k] = had[from + i * WIDTH + k]; }
            }
          }
        } else {
          from = at + (code << 16 >> 16);
          for (i = 0; i < 64;) {
            c = d[o++];
            if (c === 1) {
              for (n = d[o++], c = d[o++]; n; n -= 1, i += 1) { now[at + (i >> 3) * WIDTH + (i & 7)] = c; }
            } else if (!(c & 1)) {
              for (n = c >> 1; n; n -= 1, i += 1) { now[at + (i >> 3) * WIDTH + (i & 7)] = d[o++]; }
            } else if (c & 2) {
              for (n = c >> 2; n; n -= 1, i += 1) { now[at + (i >> 3) * WIDTH + (i & 7)] = had[from + (i >> 3) * WIDTH + (i & 7)]; }
            } else {
              i += c >> 2;
            }
          }
        }
      }
    }
    had.set(now);
  }

  /* DOS: 0x78B70, 0x78D2C; record: films.md#streams
   * The actor of a CUST block marked 0x7B: the whole screen from an ASTREAM
   * file, one picture a film frame, none while a transition is asked for. */
  function makeStream(file) {
    var had = new Uint8Array(WIDTH * HEIGHT), now = new Uint8Array(WIDTH * HEIGHT);
    var at = 16, left = file ? u16(file, 2) : 0;
    return {
      name: "", x: 0, y: 0, layer: 0, stream: true, shown: false, flag: 0, second: 0,
      clip: { l: 0, t: 0, r: WIDTH, b: HEIGHT },
      frames: null, step: null, paint: null,
      run: function (asked) {
        if (!this.shown || asked) { return; }
        if (!left) { this.shown = false; return; }
        streamPicture(file.subarray(at + 4, at + 4 + u32(file, at)), had, now);
        at += 4 + u32(file, at);
        left -= 1;
      },
      draw: function (canvas) { canvas.set(now); }
    };
  }

  /* DOS: the tables 0xD0C02, 0xD037A, 0xD082E, 0xD0CB0, 0xD0D5C and 0xCFB6A, which
   * 0x77CE0 picks a film from, and its cases for more open files and the time
   * of a frame; record: films.md#the-table
   * All films of the game by the number of their scene, out of the player's
   * Z_TIE__.EXE.  open(name) gives a file or nothing, `order` is the pilot's rank in the Emperor's
   * order (0xFB3F6): the hall (390) has a film for ranks 1, 2 to 4 and above.
   * The medals (420) are on another arm when the later battles are there:
   * 8 to 10 came with the first extension, 11 to 13 with the CD. */
  function films(exe, open, order) {
    var out = {}, i, state, files, film, later, turns = { 20: 1, 25: 1 };
    var slow = [30, 31, 32, 50, 70, 500, 510, 520, 530, 531, 550, 560, 570, 571, 572, 573, 580, 581, 590, 591, 700, 710, 720, 730];
    function name(at, i, n) { return text(exe, DATA + at + n * i, n); }
    function next(at) { return u16(exe, DATA + at + 2 * i); }
    for (i = 0; (state = u16(exe, DATA + 0xD0C02 + 2 * i)); i += 1) {
      files = [name(0xD037A, i, 14)];
      if (state === 520 || state === 581) { files.push(name(0xD03CE, 0, 14)); }
      if (state === 590 || state === 591 || state === 730 || state === 740) { files.push(name(0xD03B2, 0, 14)); }
      if (state === 623) { files.push(name(0xD06FA, 0, 14)); }
      if (state === 580) { files.push(name(0xD037A, i - 11, 14)); }
      if (state >= 258 && state <= 263) { files.push(name(0xD04F4, 0, 14)); }
      film = name(0xD082E, i, 10);
      if (state === 390 && order) { film = name(0xD0B8A, order - 1, 10); }
      later = [[11, 0xCFB5C], [8, 0xCFB4E]].filter(function (l) {     // 0x800E8, 0x800C0
        return state === 420 && [0, 1, 2].every(function (k) { return open("RESOURCE/BATTLE" + (l[0] + k) + ".LFD"); });
      })[0];
      if (later) {
        files.unshift(name(later[1], 0, 14));
        film = text(exe, DATA + 0xC08C4, 9);
      }
      out[state] = { state: state, files: files, film: film, stream: name(0xCFB6A, i, 24),
        next: next(0xD0CB0), left: next(0xD0D5C), turns: !!turns[state],
        ticks: slow.indexOf(state) < 0 ? global.TIEFilm.FRAME_TICKS : 24 };
    }
    return out;
  }

  /* DOS: 0x6FDBC, 0x6F588, 0x6F6B4, 0x6FAA0; record: films.md#lines
   * What is said in a scene, as text: up to three lines at a time.  The ones of
   * a storyteller (styles 0 and 1) come and go in greys, the ones of a person
   * are of one colour.  `spoken` is the original's reason to leave the latter
   * out: they are heard, and the pilot did not ask for the text. */
  function makeLines(open, exe, state, spoken) {
    var AT = DATA + 0xCE9F6, SIZE = 14, FIRST = [0, 108, 156], font, all = [], now = [], files = [], i;
    for (i = 0; s16(exe, AT + SIZE * i) !== -1; i += 1) {
      (function (o, n) {
        var group = u16(exe, o + 2), style = exe[o + 12];
        if (u16(exe, o) !== state || (spoken && style > 1)) { return; }
        files[group] = files[group] || resources([open("RESOURCE/TIETEXT" + group + ".LFD")])("TEXT", "tietext" + group);
        all.push({ from: s16(exe, o + 4), to: s16(exe, o + 6), x: s16(exe, o + 8), y: s16(exe, o + 10), style: style,
          text: textLine(files[group], n - FIRST[group], 1) });
      }(AT + SIZE * i, i));
    }
    if (!all.length) { return null; }
    font = new Font(resources([open("RESOURCE/EMPIRE.LFD")])("FONT", "font8"));
    return {
      name: "", x: 0, y: 0, layer: -10000, shown: false, frames: null, paint: null,
      step: function (o, frame) {
        now = all.filter(function (l) { return l.from <= frame && frame < l.to; }).slice(0, 3).map(function (l) {
          var fast = l.style === 1 ? 2 : 1, grey = Math.min(15, (frame - l.from) * fast, (l.to - frame) * fast);
          return { text: l.text, y: l.y, x: l.style > 3 ? l.x : 160 - (font.width(l.text) >> 1) + l.x,
            colour: l.style < 2 ? 16 + grey : l.style & 1 ? 3 : 13 };
        });
        o.shown = now.length > 0;
      },
      draw: function (canvas, quiet) {
        var k;
        now.forEach(function (l) {
          font.draw(canvas, l.text, l.x, l.y, l.colour, 0x10);
          if (quiet) {                          // 0x9E134: the rectangle to show ends with the last letter
            for (k = 0; k < font.height; k += 1) { canvas[(l.y + k) * WIDTH + l.x + font.width(l.text)] = 0; }
          }
        });
      }
    };
  }

  /* DOS: 0xA6228 in 0xA5F70; record: films.md#never-played
   * Whether a film is played at all: one block without its resource and the
   * original leaves the film out.  Three of the CD (409 to 411) want a voice
   * that no file has, with or without sound. */
  function playable(open, f) {
    var have = {}, data, o, i, type;
    f.files.concat("EMPIRE.LFD", "TIEMUSIC.LFD", "TIESFX.LFD", "TIESFX2.LFD", "TIESPCH.LFD", "TIESPCH2.LFD", "TIEMUS2.LFD").forEach(function (n) {
      var b = open("RESOURCE/" + n.toUpperCase()), at;
      for (at = 16; at < 16 + u32(b, 12); at += 16) {
        have[text(b, at, 4) + " " + text(b, at + 4, 8).toLowerCase()] = true;
      }
    });
    if (!have["FILM " + f.film.toLowerCase()]) { return false; }
    data = resources(f.files.map(function (n) { return open("RESOURCE/" + n.toUpperCase()); }))("FILM", f.film);
    for (o = 6, i = u16(data, 4); i; i -= 1, o += u32(data, o + 12)) {
      type = text(data, o, 4);
      if (type !== "VIEW" && type !== "CUST" && !have[type + " " + text(data, o + 4, 8).toLowerCase()]) { return false; }
    }
    return true;
  }

  /* DOS: 0x77CE0; record: films.md#a-scene
   * The animation of scene `state`.  open(name) gives a file of the player's
   * TIECD folder, `before` is what the display has.  `more` is { spoken, order }:
   * whether the persons' lines are heard, and the pilot's rank in the Emperor's
   * order (0xFB3F6), 1 to 10, of which the film of the medal has pictures. */
  function Scene(open, state, before, more) {
    var order = more && more.order || 0, exe = open("Z_TIE__.EXE"), f = films(exe, open, order)[state], find, lines;
    if (!playable(open, f)) { throw new Error("scene " + state + " is not played"); }
    find = resources(f.files.concat("EMPIRE.LFD").map(function (n) { return open("RESOURCE/" + n.toUpperCase()); }));
    Film.call(this, find, f.film, find("PLTT", "standard"), before,
      { turns: f.turns, made: made, custom: f.stream && makeStream(open(f.stream.replace(/\\/g, "/").replace(/^\//, "").toUpperCase())) });
    /* DOS: 0x78580, 0x787C4; record: films.md#a-scene */
    function made(o) {
      if (o.stream) { o.layer = 0x319C; }
      if (state === 130 && o.flag === 15) { o.lift = 0x70; }
      if (state === 420 && o.flag === 1) {
        o.step = function (o, frame) { if (!frame) { o.state = Math.min(order, 3) - 1; } };
      } else if (state === 420 && o.flag) {
        return order - 2 < o.flag;
      }
      return false;
    }

    lines = makeLines(open, exe, state, more && more.spoken);
    if (lines) { this.add(lines); }
    this.scene = f;
  }

  global.TIEScene = { Scene: Scene, films: films, playable: playable, streamPicture: streamPicture };
}(typeof globalThis !== "undefined" ? globalThis : this));
