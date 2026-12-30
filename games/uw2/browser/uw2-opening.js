/*
 * UW2's opening as UW2.EXE runs it: the two logos, the title sequence, the
 * intro cutscenes, the main menu and the credits.
 *
 * Every function here is one recovered DOS function; the record is
 * analysis/functions/opening.md.  The numbers in the comments are file
 * offsets in UW2.EXE.  Waiting is a `yield`: "retrace" waits for the next
 * vertical retrace of the VGA, "poll" is one turn of a DOS polling loop.
 * Whoever runs the generator owns the clock, the files, the keyboard and the
 * mouse (the `io` object):
 *
 *   io.read(path)   the file as a Uint8Array, or null
 *   io.tick(what)   the game's clock, 256 a second; a replay is told which
 *                   deadline is asked about
 *   io.key()        the next scan code of the keyboard ring, or -1
 *   io.motion()     {x, y}: INT 33h AX=0Bh, counted since the last call
 *   io.buttons()    INT 33h AX=3, bits 0 and 1
 *   io.event(...)   told of every recorded function: work/opening_check.mjs
 *   io.due(...)     optional: decides a deadline instead of the clock, so that
 *                   a replay can follow the recording where both were close
 */
(function (global) {
  "use strict";

  var WIDTH = 320, HEIGHT = 200;
  var PAGE2 = 0x3F00;                   // [2CD4]: one page of 16000 bytes, rounded up to 256
  var SPARE = PAGE2 + 16000;            // [2CD6]: lines outside the clip window go here

  function u16(b, o) { return b[o] | b[o + 1] << 8; }
  function s16(v) { return v << 16 >> 16; }
  function u32(b, o) { return (b[o] | b[o + 1] << 8 | b[o + 2] << 16 | b[o + 3] << 24) >>> 0; }

  /* N/A - platform replacement: the VGA in mode X, as far as the game uses it.
   * A pixel's place is 4 * address + plane. */
  function Vga() {
    this.vram = new Uint8Array(0x40000);
    this.dac = new Uint8Array(768);
    this.start = 0;
    this.offset = 80;
    this.compare = 0x3FF;
    this.shift = 0;
  }

  /* N/A - platform replacement: what the monitor shows. */
  Vga.prototype.scan = function (out) {
    var row = this.start, shift = this.shift, y, x, at;
    for (y = 0; y < HEIGHT; y += 1) {
      at = row * 4 + shift;
      for (x = 0; x < WIDTH; x += 1) {
        out[y * WIDTH + x] = this.vram[at + x & 0x3FFFF];
      }
      row = row + this.offset & 0xFFFF;
      if (y * 2 === this.compare || y * 2 + 1 === this.compare) {   // each line is scanned twice
        row = 0;
        shift = 0;                      // attribute mode bit 5: no panning below the split
      }
    }
    return out;
  };

  function Opening(io) {
    var vga = new Vga();
    var exe = io.read("UW2.EXE");
    var DGROUP = 0x68E80;

    /* ---- the drawing library's state (segment 372C) ---- */
    var row = new Uint16Array(HEIGHT);      // [36AC]: address of each line, 199 on top
    var other = new Uint16Array(HEIGHT);    // [3840]: the page before the last flip
    var below = 0;                          // [36AA]: the line under line 0
    var stride = 80;                        // [36A8]
    var virtualHeight = HEIGHT;             // [2CDC]
    var splitLine = -1;                     // [2CDA]
    var clip = { left: 0, top: 199, right: 319, bottom: 0 };    // [3DF4]..[3DFA]
    var clipBlits = false;                  // [0DC4]
    var transparent = false;                // [0DC5]
    var fill = 0;                           // [4110]
    var textColour = 0;                     // [2D3A]
    var font = null;                        // [4D08]..

    var pal = vga.dac.slice();              // [219C]: the palette in use, six bits a channel
    var scratch = new Uint8Array(768);      // [5E24]

    /* Every deadline of the opening is one of these comparisons. */
    function due(what, gone, ticks, record, cycle) {
      return io.due ? io.due(what, gone, ticks, record, cycle) : gone >= ticks;
    }

    function plot(line, x) { return (line * 4 + x) & 0x3FFFF; }

    /* DOS: gfx_build_row_table 0x617C; record: opening.md#video */
    function buildRows(at, top, last) {
      var y;
      for (y = top; y >= last; y -= 1) {
        row[y] = at;
        at = at + stride & 0xFFFF;
      }
    }

    /* DOS: vga_flip_row_table 0x7D36 (0x6111); record: opening.md#video */
    function flip() {
      io.event("page_flip", []);
      flipRows();
    }

    function flipRows() {
      other.set(row);
      buildRows(PAGE2 - row[199] & 0xFFFF, 199, 0);
    }

    /* DOS: page_show 0x7CFA (0x610E); record: opening.md#video */
    function pageShow() {
      io.event("page_show", []);
      vga.start = row[199];
      flipRows();
    }

    /* DOS: page_copy 0x81A7 (0x68CD); record: opening.md#video */
    function pageCopy() {
      var y, a, b;
      io.event("page_copy", []);
      for (y = 199; y >= 0; y -= 1) {
        a = row[y] * 4;
        b = other[y] * 4;
        vga.vram.copyWithin(a, b, b + WIDTH);
      }
    }

    /* DOS: split 0x808A (0x5FC7); record: opening.md#video */
    function* split(w, h, line) {
      var at;
      io.event("split", [w, h, line]);
      stride = w >> 2;
      virtualHeight = h;
      splitLine = line;
      vga.offset = stride;
      if (line < 0) {
        vga.compare = 0x3FF;
        line = 0;
        at = 0;
      } else {
        at = stride * line;
        vga.compare = (199 - line) * 2 - 1;
      }
      yield "retrace";
      vga.start = at;
      if (at) {
        buildRows(at + stride, 199, line);
        buildRows(0, line - 1, 0);
      } else {
        buildRows(0, 199, line);
      }
    }

    /* DOS: pan 0x80CF (0x605D); record: opening.md#video */
    function* pan(x, y) {
      var at;
      io.event("pan", [x, y]);
      at = virtualHeight - (y + 1);
      if (splitLine >= 0) {
        at += splitLine;
      }
      at = at * stride + (x >> 2) & 0xFFFF;
      if (splitLine >= 0) {
        at = at + stride & 0xFFFF;
        buildRows(at, 199, splitLine + 1);
        buildRows(0, splitLine, 0);
      } else {
        buildRows(at, 199, 0);
      }
      yield "retrace";
      vga.start = at;
      yield "retrace";
      vga.shift = x & 3;
    }

    /* DOS: vga_set_clip_window 0x8111 (0x6837, 0x6294, 0x6249); record: opening.md#video
     * The line under the window, and the one above it, lead to spare memory;
     * the window before gets its own back first. */
    function setClip(left, top, right, bottom) {
      io.event("clip", [left, top, right, bottom]);
      guard(row[clip.top] - stride, row[clip.bottom] + stride);
      place(left, top, right, bottom);
      guard(SPARE, SPARE);
    }

    function guard(over, under) {
      if (clip.top < 199) {
        row[clip.top + 1] = over;
      }
      if (clip.bottom > 0) {
        row[clip.bottom - 1] = under;
      } else {
        below = under;
      }
    }

    function place(left, top, right, bottom) {
      clip.left = left;
      clip.top = top;
      clip.right = right;
      clip.bottom = bottom;
    }

    /* DOS: the solid span filler 0x63D3 behind 0x6A7E; record: opening.md#video
     * Cutscenes that fill the subtitle band without a split reach line -1. */
    function span(x0, x1, y) {
      var a = (y < 0 ? below : row[y]) * 4;
      vga.vram.fill(fill, a + x0, a + x1 + 1);
    }

    /* DOS: 0x838C (0x6A7E); record: opening.md#video */
    function rectUnclipped(x0, y0, x1, y1) {
      var y;
      io.event("rect2", [x0, y0, x1, y1]);
      for (y = Math.max(y0, y1); y >= Math.min(y0, y1); y -= 1) {
        span(x0, x1, y);
      }
    }

    /* DOS: gfx_clipped_rect 0x8342 (0x6A0E, 0x6A7E); record: opening.md#video */
    function rect(x0, y0, x1, y1) {
      var y, top = Math.max(y0, y1), last = Math.min(y0, y1);
      io.event("rect", [x0, y0, x1, y1]);
      x0 = Math.max(x0, clip.left);
      x1 = Math.min(x1, clip.right);
      top = Math.min(top, clip.top);
      last = Math.max(last, clip.bottom);
      for (y = top; y >= last && x1 >= x0; y -= 1) {
        span(x0, x1, y);
      }
    }

    /* DOS: gfx_reset_clip_fullscreen 0x8ACC2; record: opening.md#video */
    function resetClip() {
      var y;
      cursorHide();
      setClip(0, 0xC7, 0x13F, 0);
      fill = 0;
      for (y = 199; y >= 0; y -= 1) {
        span(0, 319, y);
      }
      cursorShow();
    }

    /* DOS: vga_blit_bitmap 0x8612 (0x5824, 0x58E6); record: opening.md#video
     * With clipping on, the window's bottom line is never drawn. */
    function blit(x, y, src, h, w, skipX, skipY) {
      var full = w, i, j, a, s;
      io.event("blit", [x, y, null, null, h, w, skipX, skipY]);
      w -= skipX;
      h -= skipY;
      if (clipBlits) {
        if (x + w - 1 < clip.left) { return; }
        i = clip.left - x;
        if (i > 0) { x += i; w -= i; skipX += i; }
        i = clip.right - x;
        if (i < 0) { return; }
        if (w > i + 1) { w = i + 1; }
        if (y - h + 1 > clip.top) { return; }
        i = clip.top - y;
        if (i < 0) { skipY -= i; h += i; y += i; }
        i = y - clip.bottom;
        if (i <= 0) { return; }
        if (h > i) { h = i; }
      }
      for (j = 0; j < h; j += 1) {
        a = row[y - j] * 4 + x;
        s = (skipY + j) * full + skipX;
        for (i = 0; i < w; i += 1) {
          if (!transparent || src[s + i]) {
            vga.vram[a + i & 0x3FFFF] = src[s + i];
          }
        }
      }
    }

    /* DOS: dac_set 0x22B0E; record: opening.md#palette */
    function* dacSet(count, start) {
      io.event("dac_set", [count, start], pal);
      yield "retrace";
      vga.dac.set(pal.subarray(start * 3, (start + count) * 3), start * 3);
    }

    /* DOS: palette_set_all 0x8AD7F; record: opening.md#palette */
    function* palSetAll(p) {
      pal.set(p.subarray(0, 768));
      yield* dacSet(0x100, 0);
    }

    /* DOS: palette_set_range 0x8ADAA; record: opening.md#palette */
    function* palSetRange(p, start, count) {
      pal.set(p.subarray(start * 3, (start + count) * 3), start * 3);
      yield* dacSet(count, start);
    }

    /* DOS: palette_read_pals_dat 0x8ACF1; record: opening.md#palette */
    function palRead(n, into) {
      var d = io.read("DATA\\PALS.DAT");
      into.set(d.subarray(n * 0x300, n * 0x300 + 0x300));
    }

    /* DOS: palette_load_and_activate 0x8AD51; record: opening.md#palette */
    function* palLoad(n) {
      io.event("palette_load", [n]);
      palRead(n, pal);
      yield* dacSet(0x100, 0);
    }

    /* DOS: palette_fade_out 0x8ADF3, palette_fade_in 0x8AF10;
     * record: opening.md#palette */
    function* fade(name, p, rate, up) {
      var sum = new Uint16Array(768), steps = rate << 3, stamp, i, k;
      io.event(name, [null, null, rate]);
      stamp = io.tick();
      if (!rate) {
        if (up) {
          scratch.set(p.subarray(0, 768));
        } else {
          scratch.fill(0);
        }
        yield* palSetAll(scratch);
        return;
      }
      for (i = 0; i < 768; i += 1) {
        sum[i] = up ? 0 : p[i] * steps;
      }
      for (k = 0; k < steps; k += 1) {
        for (i = 0; i < 768; i += 1) {
          sum[i] += up ? p[i] : -p[i];
          scratch[i] = sum[i] / steps;
        }
        while (!due("fade", io.tick() - stamp, 8)) {
          yield "poll";
        }
        yield* palSetAll(scratch);
        stamp = io.tick();
      }
    }

    /* ---- text ---- */

    /* DOS: font_load_by_index 0x8AC7B, font_load_file 0x8AC14, 0x724D;
     * record: opening.md#text */
    function fontLoad(n) {
      var at = DGROUP + 0x14C8 + n * 5, name = "", d, max;
      io.event("font_load", [n]);
      while (exe[at]) {
        name += String.fromCharCode(exe[at]);
        at += 1;
      }
      d = io.read("DATA\\FONT" + name.toUpperCase() + ".SYS");
      max = u16(d, 0) + u16(d, 2) << 7;
      if (!font) {
        font = { glyphs: new Uint8Array(0x3000) };
      }
      font.height = u16(d, 6);
      font.bytes = u16(d, 8);
      font.size = (font.height << font.bytes - 1) + u16(d, 0);
      font.glyphs.set(d.subarray(12, 12 + max));
    }

    /* DOS: 0x7B9B (0x7A15); record: opening.md#text */
    function textWidth(s) {
      var i, w = 0;
      for (i = 0; i < s.length && i < 0x36; i += 1) {
        w += font.glyphs[s.charCodeAt(i) * font.size + (font.height << font.bytes - 1)];
      }
      return w;
    }

    /* DOS: 0x7ABD (0x7186, 0x7875, 0x72B1); record: opening.md#text */
    function text(s, x, y) {
      var bottom = y - font.height + 1, across, mask, i, c, g, w, at, r, k, bits, a;
      io.event("text", [null, null, x, y]);
      if (y < clip.bottom || y > clip.top || bottom < clip.bottom || bottom > clip.top ||
          x < clip.left || x > clip.right) {
        return;
      }
      across = (textWidth(s) + (x & 3) >> 3) + 1;
      mask = new Uint8Array(across * font.height + 2);
      at = x & 3;
      for (i = 0; i < s.length; i += 1) {
        c = s.charCodeAt(i);
        if (c < 0x20 || c > 0x7A) {
          c = 0x3F;
        }
        g = c * font.size;
        w = font.glyphs[g + (font.height << font.bytes - 1)];
        for (k = 0; k < (w > 8 ? 2 : 1); k += 1) {
          for (r = 0; r < font.height; r += 1) {
            bits = font.glyphs[g + r * font.bytes + k] << 8 >> (at & 7);
            a = r * across + (at >> 3) + k;
            mask[a] |= bits >> 8;
            mask[a + 1] |= bits;
          }
        }
        at += w;
      }
      a = row[y] * 4 + (x & ~3);
      for (r = 0; r < font.height; r += 1) {
        for (i = 0; i < across * 8; i += 1) {
          if (mask[r * across + (i >> 3)] & 0x80 >> (i & 7)) {
            vga.vram[a + i & 0x3FFFF] = textColour;
          }
        }
        a += stride * 4;
      }
    }

    /* DOS: string_get 0x356D7 over STRINGS.PAK; record: opening.md#text */
    var pak = null, stringBlock = 0;                                // [3498]
    function stringGet(id) {
      var block = id >> 9 || stringBlock, n, i, p, at, bit, node, out = "", d;
      d = pak = pak || io.read("DATA\\STRINGS.PAK");
      n = u16(d, 0);
      p = 2 + 4 * n;
      for (i = 0; u16(d, p + 2 + i * 6) !== block;) {
        i += 1;
      }
      at = u32(d, p + 4 + i * 6);
      at += 2 + 2 * u16(d, at) + u16(d, at + 2 + 2 * (id & 0x1FF));
      for (bit = 0; ; ) {
        node = n - 1;
        do {
          node = d[2 + 4 * node + (d[at + (bit >> 3)] >> 7 - (bit & 7) & 1 ? 3 : 2)];
          bit += 1;
        } while (d[2 + 4 * node + 2] !== 0xFF);
        if (d[2 + 4 * node] === 0x7C) {
          return out;
        }
        out += String.fromCharCode(d[2 + 4 * node]);
      }
    }

    /* ---- the mouse cursor (module 1E704..1F60B) ---- */

    var cursor = {
      x: 100, y: 100,                   // [268], [26A]
      shown: 0,                         // [26C]
      drawn: false,                     // [26E]
      w: 0, h: 0, ox: 0, oy: 0,         // [238E] [2384] [2300] [2302]
      image: null,
      under: null
    };

    /* DOS: cursor_set_bitmap 0x1EE3C for cursor 106C, record 0 of CURSORS.GR;
     * record: opening.md#cursor */
    function cursorSet() {
      var gr = io.read("DATA\\CURSORS.GR"), aux = io.read("DATA\\ALLPALS.DAT");
      var at = u32(gr, 3), i, n;
      cursorErase();
      cursor.w = gr[at + 1];
      cursor.h = gr[at + 2];
      cursor.ox = (cursor.w >> 1) - 1;
      cursor.oy = cursor.h >> 1;
      cursor.image = new Uint8Array(cursor.w * cursor.h);
      for (i = 0; i < cursor.image.length; i += 1) {
        n = gr[at + 6 + (i >> 1)] >> (i & 1 ? 0 : 4) & 15;
        cursor.image[i] = aux[gr[at + 3] * 16 + n];
      }
    }

    function cursorBox() {
      return [cursor.x - cursor.ox, cursor.y + cursor.oy + 1,
        cursor.x - cursor.ox + cursor.w - 1, cursor.y + cursor.oy - cursor.h + 1];
    }

    function cursorCopy(save) {
      var b = cursorBox(), x, y, i = 0;
      io.event("rect", b);
      cursor.under = cursor.under || new Uint8Array(0x400);
      for (y = b[1]; y >= b[3]; y -= 1) {
        for (x = b[0]; x <= b[2]; x += 1, i += 1) {
          if (x < clip.left || x > clip.right || y > clip.top || y < clip.bottom) {
            continue;
          }
          if (save) {
            cursor.under[i] = vga.vram[plot(row[y], x)];
          } else {
            vga.vram[plot(row[y], x)] = cursor.under[i];
          }
        }
      }
    }

    /* DOS: cursor_redraw 0x1E76B; record: opening.md#cursor */
    function cursorErase() {
      if (cursor.drawn) {
        cursorCopy(false);
      }
      return cursor.drawn;
    }

    /* DOS: 0x1F367; record: opening.md#cursor */
    function cursorDraw() {
      cursorCopy(true);
      cursor.drawn = true;
      transparent = true;
      clipBlits = true;
      blit(cursor.x - cursor.ox, cursor.y + cursor.oy, cursor.image, cursor.h, cursor.w, 0, 0);
      transparent = false;
      clipBlits = false;
      fill = 0;
    }

    /* DOS: 0x1E7B7; record: opening.md#cursor */
    function cursorShow() {
      cursor.shown += 1;
      if (cursor.shown === 1) {
        cursorDraw();
      }
    }

    /* DOS: 0x1E7CD; record: opening.md#cursor */
    function cursorHide() {
      cursor.shown -= 1;
      if (cursor.shown === 0 && cursorErase()) {
        cursor.drawn = false;
        fill = 1;
      }
    }

    /* DOS: 0x1ED74 with cursor 106C; record: opening.md#cursor */
    function cursorPush() {
      cursorHide();
      cursorSet();
      cursorShow();
    }

    /* DOS: 0x1EF76, the mouse's part; record: opening.md#cursor
     * The part that walks the cursor by keyboard belongs to other screens. */
    function cursorMove() {
      var m = io.motion(), dx = m.x / 2 | 0, dy = m.y / 2 | 0;      // 0x24828: * 100 / 200
      if (!dx && !dy) {
        return;
      }
      if (cursorErase()) {
        cursor.drawn = false;
      }
      cursor.x = Math.min(Math.max(cursor.x + dx, 0), 0x13F);
      cursor.y = Math.min(Math.max(cursor.y - dy, 0), 0xC7);
      if (cursor.shown > 0) {
        cursorDraw();
      }
    }

    /* ---- events ---- */

    var down = new Uint8Array(128);                                 // 60D8:01EB
    var alternate = 1;                                              // [291]

    /* DOS: 0x245D8, the reader of the keyboard ring; record: opening.md#input
     * The scan code table is 60D8:0010.  Extended (E0) codes are not taken
     * apart here: the Falcon's keyboard has none. */
    function keyRead() {
      var k;
      for (;;) {
        k = io.key();
        if (k < 0) {
          return 0;
        }
        if (k & 0x80) {
          down[k & 0x7F] = 0;
        } else if (!down[k]) {
          down[k] = 1;
          return exe[0x63B90 + k];
        }
      }
    }

    /* DOS: event_poll_mods 0x1EBA5; record: opening.md#input */
    function keyEvent() {
      var c = keyRead(), shift = down[0x2A] | down[0x36];
      if (!c) {
        return -1;
      }
      if (c & 0x80) {
        c |= shift ? 0x400 : 0;
      } else if (down[0x3A] && exe[DGROUP + 0x1BED + c] & 0x0C) {
        c += shift ? 0x20 : -0x20;
      }
      return c | (down[0x38] ? 0x200 : 0) | (down[0x1D] ? 0x100 : 0);
    }

    /* DOS: event_source_queued 0x1EADD; record: opening.md#input */
    function mouseEvent() {
      cursorMove();
      return io.buttons() & 3 || -1;
    }

    /* DOS: event_pump 0x1EC8B (0x1EC3E); record: opening.md#input */
    function eventPump() {
      var e;
      io.event("event_pump", []);
      if (alternate) {
        alternate = 0;
        e = mouseEvent();
        return e >= 0 ? e : keyEvent();
      }
      alternate = 1;
      e = keyEvent();
      return e >= 0 ? e : mouseEvent();
    }

    /* ---- the picture archive ---- */

    /* DOS: ark_read_slot 0x72843; record: opening.md#pictures */
    function arkRead(path, slot) {
      var d = io.read(path), n = u16(d, 0), at = u32(d, 6 + slot * 4);
      var packed = u32(d, 6 + (n + slot) * 4) & 2;
      var size = u32(d, 6 + (2 * n + slot) * 4);
      return packed ? lzss(d.subarray(at + 4, at + size), u32(d, at)) : d.slice(at, at + size);
    }

    function lzss(src, size) {
      var out = new Uint8Array(size), ring = new Uint8Array(4096), r = 4078, s = 0, o = 0;
      var flags = 0, c, m, n;
      while (o < size) {
        flags >>= 1;
        if (!(flags & 0x100)) {
          flags = src[s] | 0xFF00;
          s += 1;
        }
        if (flags & 1) {
          c = src[s];
          s += 1;
          out[o] = ring[r] = c;
          o += 1;
          r = r + 1 & 4095;
        } else {
          m = src[s] | (src[s + 1] & 0xF0) << 4;
          n = (src[s + 1] & 15) + 3;
          s += 2;
          for (; n && o < size; n -= 1) {
            out[o] = ring[r] = ring[m];
            o += 1;
            m = m + 1 & 4095;
            r = r + 1 & 4095;
          }
        }
      }
      return out;
    }

    /* DOS: 0x9A5EA; record: opening.md#pictures */
    function pictureDraw(slot) {
      var was, p = arkRead("DATA\\BYT.ARK", slot);
      setClip(0, 0xC7, 0x13F, 0);
      was = transparent;
      transparent = false;
      blit(0, 0xC7, p, 0xC8, 0x140, 0, 0);
      transparent = was;
    }

    /* DOS: picture_show 0x9A5A0; record: opening.md#pictures */
    function* pictureShow(palette, slot) {
      io.event("picture_show", [palette, slot]);
      if (palette >= 0) {
        resetClip();
        flip();
      }
      pictureDraw(slot);
      if (palette >= 0) {
        yield* palLoad(palette);
        pageShow();
        flip();
      }
    }

    /* ---- cutscenes ---- */

    var panX = 0, panY = 0xC7, bandTop = -1;                        // [106E], [1070], [1072]
    var frame = 0, pageTick = 0, serviceTick = 0;                   // 01A0:18, :2C, :30
    var playing = 0;                                                // [5CE4]
    var splitWidth = 0;                                             // [5CE8]
    var script, scriptAt;                                           // 01A0:1C
    var morphs = [], morphLast = 0, morphRest = 0;                  // [58BC].., [10F2], [10F0]
    var DX = [0, 1, 0, -1], DY = [1, 0, -1, 0];                     // [105E], [1066]

    function cutsName(id, chunk) {      // DOS: cuts_build_filename 0x811FC
      function o(v, n) { return ("00" + v.toString(8)).slice(-n); }
      return "CUTS\\CS" + o(id, 3) + ".N" + o(chunk, 2);
    }

    /* DOS: the timers' callback for palettes 0x82FB1 (0x8303C); record: opening.md#morph */
    function* morphStep(t, at) {
      var i;
      for (i = t.start * 3; i < t.end * 3; i += 1) {
        t.pal[i] = t.from[i] + ((t.to[i] - t.from[i]) * at / t.steps | 0);
      }
      yield* palSetRange(t.pal, t.start, t.end - t.start);
    }

    /* DOS: 0x82D60; record: opening.md#morph */
    function* morphRun(reset) {
      var gone, units, i, t, was;
      if (reset) {
        morphLast = 0;
        return;
      }
      gone = morphLast ? io.tick() - morphLast : 0;
      morphLast = io.tick();
      units = gone >> 3;
      morphRest += gone & 7;
      if (morphRest > 7) {
        morphRest -= 8;
        units += 1;
      }
      for (i = 0; i < 16; i += 1) {
        t = morphs[i];
        if (!t) {
          continue;
        }
        was = t.at;
        t.at += units / t.rate | 0;
        t.rest += units % t.rate;
        if (t.rest >= t.rate) {
          t.rest -= t.rate;
          t.at += 1;
        }
        if (t.at >= t.steps) {
          yield* morphStep(t, t.steps);
          morphs[i] = null;
          return;
        }
        if (t.at > was) {
          yield* morphStep(t, t.at);
        }
      }
    }

    function morphAdd(rate, steps) {    // DOS: 0x82F01
      var i;
      for (i = 0; i < 15 && morphs[i];) {
        i += 1;
      }
      morphs[i] = { at: 0, rest: 0, rate: rate, steps: steps, from: new Uint8Array(768), to: new Uint8Array(768) };
      return morphs[i];
    }

    /* DOS: 0x82EB8; record: opening.md#morph */
    function* morphFinish() {
      var i;
      for (i = 0; i < 16; i += 1) {
        if (morphs[i]) {
          yield* morphStep(morphs[i], morphs[i].steps);
          morphs[i] = null;
        }
      }
    }

    /* DOS: 0x806A4 (0x25EA9 turns the range); record: opening.md#cycle */
    function* cycleRun(s) {
      var i, c, k, first;
      for (i = 0; i < 16; i += 1) {
        c = s.cycles[i];
        if (!c.rate || !due("cycle", io.tick() - c.last & 0xFFFF, 0x38E / c.rate | 0, s.record, c)) {
          continue;
        }
        first = pal.slice(c.lo * 3, c.lo * 3 + 3);
        for (k = c.lo; k < c.hi; k += 1) {
          pal.copyWithin(k * 3, k * 3 + 3, k * 3 + 6);
        }
        pal.set(first, c.hi * 3);
        yield* dacSet(c.hi - c.lo + 1, c.lo);
        c.last = io.tick() & 0xFFFF;
      }
    }

    /* DOS: 0x8139B; record: opening.md#player */
    function* service(s) {
      yield* cycleRun(s);
      if (due("service", io.tick("service") - serviceTick, 8)) {
        serviceTick = io.tick();
        yield* morphRun(false);
      }
    }

    /* DOS: 0x8124F; record: opening.md#player */
    function poll(s) {
      var got = -1, e;
      while ((e = eventPump()) > 3) {
        got = e;
      }
      if (e > -1 && e < 4) {
        got = e;
      }
      if (s && got !== -1) {
        if (got === 0x1B && s.escape && playing !== 2) {
          s.running = false;
          s.more = false;
        }
        s.key = true;
      }
      if (s && !s.skip && s.resume && s.key) {
        s.skip = true;
        s.repeat = 0;
      }
      return got;
    }

    /* DOS: 0x812EB; record: opening.md#text */
    function subtitle(s) {
      var y, i;
      io.event("subtitle_draw", []);
      fill = 0xF0;
      rect(0, bandTop, 0x13F, 0);
      textColour = s.colour;
      y = s.y - s.h + font.height * s.lines.length + 2;
      for (i = 0; i < s.lines.length; i += 1) {
        text(s.lines[i], (s.x + s.w - textWidth(s.lines[i])) / 2 | 0, y);
        y -= font.height;
      }
    }

    /* DOS: 0x81403; record: opening.md#player */
    function* pause(s) {
      var got = -1;
      while (got === -1 && !s.key && !due("pause", io.tick("pause") - pageTick, s.pauseFor * 256)) {
        got = poll(s.pauseHeld ? null : s);
        yield* service(s);
        yield "poll";
      }
    }

    /* DOS: 0x807C5; record: opening.md#player */
    function* bandFadeIn(s) {
      fill = 0xF0;
      rectUnclipped(0, bandTop, 0x13F, 0);
      if (s.fadeIn > -1) {
        yield* fade("fade_in", s.pal, s.fadeIn, true);
        poll(s);
        s.key = false;
        s.skip = false;
        s.fadeIn = -2;
        s.fadeOut = -1;
      }
    }

    /* DOS: 0x80836; record: opening.md#player */
    function* bandFadeOut(s) {
      if (s.fadeOut > -1) {
        yield* fade("fade_out", s.pal, s.fadeOut, false);
        poll(s);
        s.key = false;
        s.skip = false;
        s.fadeOut = -2;
        s.fadeIn = -1;
      }
    }

    /* DOS: 0x809A8, the wrapping of a subtitle; record: opening.md#text */
    function wrap(s, string) {
      var pieces = string.split("\n"), lines = [], di, piece, p, q, from, w, sum;
      for (di = 0; di < 6 && di < pieces.length && lines.length < 6; di += 1) {
        piece = pieces[di];
        p = 0;
        sum = 0;
        while (p >= 0) {
          from = p;
          q = piece.indexOf(" ", p);
          if (q >= 0) {
            p = q + 1;
            w = textWidth(piece.slice(from, p));
          } else {
            p = -1;
            w = textWidth(piece.slice(from));
            if (sum + w <= 0x140) {
              lines.push(piece);
            }
          }
          if (sum + w > 0x140) {
            lines.push(piece.slice(0, Math.max(from - 1, 0)));
            piece = piece.slice(from);
            p = 0;
            sum = 0;
          } else {
            sum += w;
          }
        }
      }
      s.lines = lines.slice(0, 6);
    }

    /* DOS: cutscene_load_lback 0x83150; record: opening.md#player */
    function* lbackLoad(x, y, n) {
      var line = bandTop === -1 ? 0 : bandTop, right, bottom, d, from;
      io.event("lback_load", [x, y, n]);
      d = io.read("CUTS\\LBACK" + ("00" + n.toString(8)).slice(-3) + ".BYT");
      function* window() {
        yield* pan(x, from);
        bottom = Math.max(0xC7 - from - 1, 0);
        right = splitWidth - x < 0x140 ? splitWidth - x : 0x13F;
        clipBlits = true;
        setClip(0, 0xC7, right, bottom);
      }
      from = y;
      yield* window();
      if (!line) {
        blit(0, 0xC7, d, 0xC8, 0x140, 0, 0);
      } else {
        blit(0, 0xC7, d, 0xC8 - (line + 1), 0x140, 0, 0);
        clipBlits = false;
        from = y - (0xC7 - line);
        yield* window();
        if (bottom !== 0xC7) {
          blit(0, 0xC7, d, 0xC8, 0x140, 0, 0xC8 - (line + 1));
        }
      }
      clipBlits = false;
      yield* pan(panX, panY);
      setClip(0, 0xC7, 0x13F, 0);
    }

    /* The 28 script commands, table at DGROUP 1074.  `a` reads argument n,
     * `time` is the entry's own time; the result is the number of argument
     * words.  DOS: 0x8076E..0x81103; record: opening.md#commands */
    var COMMANDS = [
      function* (s, a) {                                            // 0 0x809A8 subtitle
        if (!s.skip) {
          if (a(1) === 0xFFFF) {
            s.lines = [];
          } else {
            s.colour = a(0) & 0xFF;
            wrap(s, stringGet(a(1)));
          }
        }
        return 2;
      },
      function* (s) { s.lines = []; return 0; },                    // 1 0x80BBD
      function* () { return 2; },                                   // 2 0x80BCC
      function* (s, a, time) {                                      // 3 0x80BD4 pause here
        if (!s.skip) {
          s.key = false;
          s.pauseAt = time;
          s.pauseFor = a(0);
        }
        return 1;
      },
      function* (s, a) {                                            // 4 0x80C48 pause before
        if (!s.skip) {
          s.key = false;
          s.resume = a(0);
          s.pauseFor = a(1);
          s.pauseAt = a(0) - 1;
        }
        return 2;
      },
      function* (s) { s.running = false; return 0; },               // 5 0x80C89 end of the chunk
      function* (s) { s.running = false; s.more = false; return 0; },   // 6 0x80C97 end of the scene
      function* (s, a, time) {                                      // 7 0x80CAB repeat
        s.repeat = a(0);
        s.repeatAt = time;
        s.resume = time + 1;
        s.pauseAt = 0;
        s.key = false;
        return 1;
      },
      function* (s, a) { s.next = a(1); return 2; },                // 8 0x80CD9 next chunk
      function* (s, a) {                                            // 9 0x80DBC fade out
        if (s.fadeOut > -2) {
          s.fadeOut = a(0);
        }
        if (!s.skip) {                                              // 0x808DD
          yield* bandFadeOut(s);
        }
        return 1;
      },
      function* (s, a) {                                            // 10 0x80DF0 fade in
        if (s.fadeIn > -2) {
          s.fadeIn = a(0);
        }
        fill = 0x1B;                                                // 0x8088A
        rectUnclipped(0, bandTop, 0x13F, 0);
        if (!s.skip) {
          if (s.fadeIn > -1) {
            yield* bandFadeIn(s);
          } else if (!frame) {
            yield* palSetAll(s.pal);
          }
        }
        return 1;
      },
      function* (s, a, time) {                                      // 11 0x80E24 skip to
        if (time !== a(0) - 1) {
          s.resume = a(0) - 1;
          s.pauseAt = 0;
          s.pauseFor = 0;
          s.key = true;
        }
        return 1;
      },
      function* (s, a) { s.escape = !!(a(0) & 1); return 1; },      // 12 0x80E5D
      function* (s, a) {                                            // 13 0x80D4A voice and subtitle
        io.event("cmd0", [a(0), a(1)]);                             // no digital sound: the subtitle
        yield* COMMANDS[0](s, a);
        return 3;
      },
      function* (s, a, time) {                                      // 14 0x80C01 pause, no digital sound
        if (!s.skip) {
          s.key = false;
          s.pauseAt = time;
          s.pauseFor = a(0);
        }
        return 2;
      },
      function* () { return 0; },                                   // 15 0x80E7B
      function* (s, a) {                                            // 16 0x80E82 palette bytes
        var i;
        for (i = 0; i < a(1) * 3; i += 1) {
          s.pal[a(0) * 3 + i] = a(2 + i);
        }
        return 2 + a(1) * 3;
      },
      function* (s, a) {                                            // 17 0x80ED5 morph a range
        var t = morphAdd(a(0), a(1)), i;
        t.start = a(2);
        t.end = a(2) + a(3);
        t.pal = s.pal;
        for (i = 0; i < a(3) * 3; i += 1) {
          t.from[t.start * 3 + i] = s.pal[t.start * 3 + i];
          t.to[t.start * 3 + i] = a(4 + i);
        }
        return 4 + a(3) * 3;
      },
      function* () { return 4; },                                   // 18 0x80F91
      function* (s, a) {                                            // 19 0x80F99 morph to a PALS palette
        var t = morphAdd(a(1), a(2));
        t.start = transparent ? 1 : 0;
        t.end = 0x100;
        t.pal = s.pal;
        palRead(a(0), t.to);
        t.from.set(s.pal);
        return 3;
      },
      function* (s, a) {                                            // 20 0x81043 split screen
        splitWidth = a(0);
        bandTop = a(2) === 0x3E7 ? -1 : a(2) - 1;                   // 0x83118
        yield* split(a(0), a(1), bandTop);
        s.split = !(a(0) === 0x140 && a(1) === 0xC8 && a(2) === 0x3E7);
        return 3;
      },
      function* (s, a) {                                            // 21 0x810A7 pan
        yield* pan(a(0), a(1) === 0x3E7 ? -1 : a(1));
        panX = a(0);
        panY = a(1);
        return 2;
      },
      function* (s, a) { yield* lbackLoad(a(0), a(1), a(2)); return 3; },   // 22 0x810E5
      function* (s, a) {                                            // 23 0x81103 pan with the frames
        s.panX = panX;
        s.panY = panY;
        s.panWay = a(0);
        s.panStep = a(1);
        s.panCount = a(2);
        return 3;
      },
      function* (s, a) { bandTop = a(0) === 0x3E7 ? -1 : a(0) - 1; return 1; },     // 24 0x80961
      function* (s, a) {                                            // 25 0x80982 music: dormant
        if (a(0)) {
          io.event("music_track", []);
        }
        return 1;
      },
      function* () { return 1; },                                   // 26 0x80959
      function* () { return 1; }                                    // 27 0x8076E wait for the voice: none
    ];

    /* DOS: 0x814CF; record: opening.md#player */
    function* scriptRun(time, s) {
      var n, at;
      function arg(i) { return u16(script, at + i * 2); }
      while (u16(script, scriptAt) === time && !s.repeat) {
        n = u16(script, scriptAt + 2);
        at = scriptAt + 4;
        if (n >= 0x1D) {
          return;
        }
        io.event("cmd" + n, [0, 1, 2, 3].map(function (i) { return at + i * 2 < script.length ? arg(i) : null; }));
        scriptAt = at + 2 * (yield* COMMANDS[n](s, arg, time));
      }
    }

    /* DOS: 0x808FE; record: opening.md#player */
    function* panStep(s) {
      panX = s.panX + (frame + 1) * s.panStep * DX[s.panWay];
      panY = s.panY + (frame + 1) * s.panStep * DY[s.panWay];
      yield* pan(panX, panY);
      s.panCount -= 1;
    }

    /* DOS: 0x8160F for a full window; record: opening.md#player */
    function deltaDraw(d, at, x, y, h) {
      var end = h * WIDTH, pos = 0, n, op, v, r, c, a, k;
      io.event("delta_draw", [null, null, x, y, WIDTH, h, 0, 0]);
      while (pos < end) {
        n = d[at];
        at += 1;
        if (n === 0) {
          op = 0;
          n = d[at];
          at += 1;
        } else if (n < 0x80) {
          op = 2;
        } else if (n > 0x80) {
          op = 1;
          n &= 0x7F;
        } else {
          n = u16(d, at);
          at += 2;
          if (n >= 0xC000) {
            op = 0;
            n &= 0x3FFF;
          } else if (n >= 0x8000) {
            op = 2;
            n &= 0x7FFF;
          } else if (n) {
            op = 1;
          } else {
            return;
          }
        }
        if (op === 0) {
          v = d[at];
          at += 1;
        }
        if (op !== 1) {
          for (k = 0; k < n && pos + k < end; k += c) {
            r = (pos + k) / WIDTH | 0;
            c = Math.min(WIDTH - (pos + k) % WIDTH, n - k);
            a = row[y - r] * 4 + x + (pos + k) % WIDTH;
            if (op === 0) {
              vga.vram.fill(v, a, a + c);
            } else {
              vga.vram.set(d.subarray(at + k, at + k + c), a);
            }
          }
          if (op === 2) {
            at += n;
          }
        }
        pos += n;
      }
    }

    /* DOS: 0x820C9; record: opening.md#player */
    function* pagePlay(s, d, page, last) {
      var sizes = page.at + 8, at = sizes + page.count * 2, count = page.count;
      var i, size, first, body, wait, stamp;
      io.event("page_play", []);
      if (last && d[0x1A]) {
        count -= 1;                     // the last record leads back to the first picture
      }
      pageTick = io.tick();
      stamp = pageTick;
      s.pauseFor = 0;
      s.pauseAt = 0;
      s.key = false;
      wait = 0x100 / u16(d, 0x44) | 0;
      for (i = 0; i < count && s.running && s.more; i += 1) {
        s.record = i;
        size = u16(d, sizes + i * 2);
        first = !s.split && !frame && s.fadeOut > -2 && !s.windowed;
        if (first) {
          flip();
          resetClip();
        }
        if (!s.skip && s.panCount) {
          yield* panStep(s);
        }
        if (size && size !== 4 && !s.skip) {
          body = at + (d[at + 1] ? 4 + (u16(d, at + 2) + 1 & 0xFFFE) : 2);
          if (bandTop === -1 && !s.split && !first) {
            flip();
          }
          if (d[body] === 0) {
            blit(s.x + (panX & 3), s.y, d.subarray(body + 2), 0xC8 - (bandTop + 1), 0x140, 0x140 - s.w, 0xC8 - s.h);
          } else if (d[body] === 1) {
            if (bandTop === -1 && !s.split && !first) {
              pageCopy();
            }
            deltaDraw(d, body + 2, s.x + (panX & 3), s.y, 0xC8 - (bandTop + 1));
          }
          if (bandTop === -1 && !s.split && !first) {
            pageShow();
            flip();
          }
        }
        if (!s.split && !frame && s.fadeOut > -2 && !s.windowed) {
          pageShow();
          yield* palSetAll(s.pal);
          flip();
        }
        at += size;
        frame += 1;
        yield* service(s);
        poll(s);
        if (!s.repeat) {
          yield* scriptRun(frame, s);
        }
        while (!s.skip) {
          stamp = io.tick("frame");
          if (due("frame", stamp - pageTick, wait, i)) {
            break;
          }
          yield "poll";
          yield* service(s);
          poll(s);
        }
        if (!s.skip && s.lines.length) {
          subtitle(s);
          s.lines = [];
        }
        if (!s.skip && s.pauseFor && s.pauseAt === frame) {
          yield* pause(s);
        }
        if (s.resume === frame) {
          s.resume = 0;
          s.skip = false;
        }
        if (s.repeat && s.repeatAt === frame) {
          s.repeat -= 1;
          s.next = s.chunk;
          return 1;
        }
        pageTick = stamp;
      }
      return 0;
    }

    /* DOS: 0x825EB; record: opening.md#player */
    function chunkReset(s) {
      s.key = false;
      s.skip = false;
      s.running = true;
      s.escape = true;
      s.pauseFor = 0;
      s.panCount = 0;
      s.pauseAt = 0;
      s.resume = 0;
      s.lines = [];
      s.pauseHeld = false;
    }

    /* DOS: 0x82637; record: opening.md#player */
    function* chunkPlay(s, path) {
      var d, i, at, pages = [], result = 0;
      io.event("chunk_play", []);
      yield* morphRun(true);
      yield* scriptRun(0x3E5, s);
      d = io.read(path);
      if (!d) {
        s.more = false;
        return;
      }
      s.cycles = [];
      for (i = 0; i < 16; i += 1) {
        at = 0x80 + i * 8;
        s.cycles.push({ last: u16(d, at), rate: u16(d, at + 2) >> 8 & 0x3F, lo: d[at + 6], hi: d[at + 7] });
      }
      if (!s.windowed) {                                            // 0x80638
        for (i = 0; i < 256; i += 1) {
          s.pal[i * 3] = d[0x102 + i * 4] >> 2;
          s.pal[i * 3 + 1] = d[0x101 + i * 4] >> 2;
          s.pal[i * 3 + 2] = d[0x100 + i * 4] >> 2;
        }
      }
      for (i = 0; i < u16(d, 6); i += 1) {                          // 0x8041D
        pages.push({ at: 0xB00 + i * 0x10000, base: u16(d, 0x500 + i * 6), count: u16(d, 0x502 + i * 6) });
      }
      pages.sort(function (a, b) { return a.base - b.base; });
      frame = 0;
      s.key = false;
      s.running = true;
      if (!s.repeat) {
        yield* scriptRun(0, s);
      }
      for (i = 0; i < pages.length && s.running && s.more && !result; i += 1) {
        result = yield* pagePlay(s, d, pages[i], i === pages.length - 1);
      }
      if (!s.repeat) {
        chunkReset(s);
        yield* scriptRun(0x3E7, s);
        if (s.fadeOut === -2) {
          resetClip();
        }
      }
    }

    /* DOS: cutscene_run 0x828E3; record: opening.md#player */
    function* cutsceneRun(id, x, y, w, h) {
      var s;
      io.event("cutscene_run", [id, x, y, w, h]);
      poll(null);
      panX = 0;
      panY = 0xC7;
      s = { x: x, y: y, w: w, h: h, windowed: !(x === 0 && y === 0xC7 && w === 0x140 && h === 0xC8) };
      script = io.read(cutsName(id, 0));
      if (!script) {
        return;
      }
      if (!s.windowed) {
        resetClip();
      }
      scriptAt = 0;
      s.fadeIn = -1;                                                // 0x8117D
      s.fadeOut = s.windowed ? -1 : -2;
      s.lines = [];
      s.colour = 0;
      s.resume = s.pauseAt = s.pauseFor = s.repeat = s.panCount = 0;
      s.split = s.skip = s.key = s.pauseHeld = false;
      s.running = s.more = s.escape = true;
      s.pal = pal.slice();
      if (!s.windowed) {
        yield* fade("fade_out", s.pal, 2, false);
      }
      s.next = 1;
      while (s.more) {
        s.chunk = s.next;
        s.next += 1;
        yield* chunkPlay(s, cutsName(id, s.chunk));
        yield* morphFinish();
      }
      if (!s.windowed) {
        if (s.fadeOut !== -2) {
          yield* fade("fade_out", s.pal, 2, false);
        }
        resetClip();
        splitWidth = 0x140;
        bandTop = -1;
        yield* split(0x140, 0xC8, -1);
        yield* pan(0, 0xC7);
      }
      setClip(0, 0xC7, 0x13F, 0);
      if (!s.windowed) {
        resetClip();
      }
    }

    /* DOS: cutscene_play 0x82B35 for a full screen; record: opening.md#player
     * Ids from 100h on play in the game's window and belong to the game. */
    function* cutscenePlay(id) {
      io.event("cutscene_play", [id]);
      playing = id;
      fontLoad(3);
      stringBlock = 0xC00 + id;
      cursorHide();
      yield* cutsceneRun(id, 0, 0xC7, 0x140, 0xC8);
      fontLoad(1);
      cursorShow();
    }

    /* ---- the main menu ---- */

    /* DOS: buttons_draw 0x98E8C, the picture kind; record: opening.md#menu */
    function buttonsDraw(count, table, chosen) {
      var i, b;
      io.event("buttons_draw", [count, null, null, 0, chosen]);
      cursorHide();
      for (i = 0; i < count; i += 1) {
        b = table[i];
        blit(b.x, b.y, b.image[i === chosen ? 1 : 0], b.h, b.w, 0, 0);
      }
      cursorShow();
    }

    /* DOS: 0x992FF, the picture kind: follow the mouse while a button is held;
     * record: opening.md#menu */
    function* menuDrag(count, table) {
      var over = -1, outside = 1, i, b;
      while (eventPump() > 0) {
        for (i = 0; i < count; i += 1) {
          b = table[i];
          if (b.x <= cursor.x && b.x + b.w - 1 >= cursor.x &&
              b.y - b.h + 1 <= cursor.y && b.y >= cursor.y) {
            outside = 1;
            if (i !== over) {
              buttonsDraw(count, table, i);
              over = i;
            }
            break;
          }
        }
        if (i === count) {
          outside = over === -1 ? 1 : 0;
        }
        yield "poll";
      }
      return over + (outside ? 0 : count);
    }

    /* DOS: menu_choose 0x994EC; record: opening.md#menu */
    function* menuChoose(count, table, at) {
      var chosen = -2, e, n;
      io.event("menu_choose", [count, null, null, 0, at]);
      while (chosen < -1) {
        fontLoad(3);
        buttonsDraw(count, table, at);
        fontLoad(1);
        while ((e = eventPump()) < 0) {
          yield "poll";
        }
        switch (e) {
        case 1: case 2: case 3:
          n = yield* menuDrag(count, table);
          if (n >= 0 && n < count && n !== chosen) {
            at = chosen = n;
          } else if (n >= count) {
            at = n - count;
          }
          break;
        case 0x0D: chosen = at; break;
        case 0x8D: case 0x8F: case 0xA6: case 0xA8: case 0x162: case 0x170: at -= 1; break;
        case 0x91: case 0x93: case 0xAA: case 0xAC: case 0x166: case 0x16E: at += 1; break;
        case 0x8C: case 0x8E: case 0xA5: case 0xA7: case 0x23C: at = 0; break;
        case 0x92: case 0x94: case 0xAB: case 0x23E: at = count - 1; break;
        case 0x278: chosen = -1; break;
        }
        at = Math.min(Math.max(at, 0), count - 1);
      }
      return chosen;
    }

    /* DOS: 0x98DE2 for every record of OPBTN.GR; record: opening.md#menu */
    function buttonsLoad() {
      var gr = io.read("DATA\\OPBTN.GR"), i, at, table = [], b;
      for (i = 0; i < u16(gr, 1); i += 1) {
        at = u32(gr, 3 + i * 4);
        b = table[i >> 1] = table[i >> 1] || {
          x: u16(exe, DGROUP + 0x19EA + (i >> 1) * 16 + 8),
          y: u16(exe, DGROUP + 0x19EA + (i >> 1) * 16 + 10),
          image: []
        };
        b.image[i & 1] = gr.subarray(at + 5, at + 5 + gr[at + 1] * gr[at + 2]);
        if (!(i & 1)) {
          b.w = gr[at + 1];
          b.h = gr[at + 2];
        }
      }
      return table;
    }

    /* DOS: main_menu 0x98FD8 while no game is saved; record: opening.md#menu
     * Creating a character is not ported: it returns the 0 that the DOS
     * function returns when the player leaves it, and the menu goes on.
     * Returns when the original would end the program. */
    function* mainMenu(first) {
      var choice = 0, table, menuPal = new Uint8Array(768);
      io.event("main_menu", [first]);
      if (first) {                                                  // 0x98E54
        yield* cutscenePlay(0);
        yield* cutscenePlay(1);
      }
      cursorPush();
      cursorShow();
      for (;;) {
        io.event("music_track", [1]);
        if (choice < 4 && choice > -1) {
          cursorHide();
          pictureDraw(5);
          cursorShow();
          table = buttonsLoad();
          if (choice !== 3) {
            buttonsDraw(3, table, 1);
            palRead(2, menuPal);
            yield* fade("fade_in", menuPal, 2, true);
          }
        }
        choice = yield* menuChoose(3, table, 1);
        switch (choice) {
        case -1:
          return;
        case 0:
          yield* cutscenePlay(0);
          yield* cutscenePlay(1);
          break;
        case 1:
          yield* fade("fade_out", menuPal, 2, false);
          break;
        case 2:                                                     // 0x92C20
          yield* cutscenePlay(10);
          break;
        }
      }
    }

    /* DOS: main 0x88940 up to the menu: the parts of main_init 0x88976 that
     * can be seen, 0x88B3F, main_menu; record: opening.md#route
     * `title` is 9 and `first` 1; the recordings of the other scenes put their
     * own values there. */
    this.main = function* (title, first) {
      buildRows(0, 199, 0);                                         // 0x5F20
      setClip(0, 0xC7, 0x13F, 0);
      flip();
      fontLoad(1);
      yield* pictureShow(5, 6);
      yield* pictureShow(6, 7);
      cursorSet();
      resetClip();
      yield* palLoad(0);
      while (eventPump() > 3) {                                     // 0x88B3F
        continue;
      }
      yield* cutscenePlay(title);
      yield* mainMenu(first);
    };

    this.vga = vga;
    this.exported = { fontLoad: fontLoad, block: function (n) { stringBlock = n; }, deltaDraw: deltaDraw, stringGet: stringGet, wrap: wrap, lzss: lzss };
  }

  global.UW2Opening = { Opening: Opening, Vga: Vga, WIDTH: WIDTH, HEIGHT: HEIGHT };
}(typeof window === "undefined" ? globalThis : window));
