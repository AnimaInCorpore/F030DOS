"""Compare the 3D view as rt/view16.s draws it, in 16-bit colours, with the original's.

    python translate/views.py SEED [level ...]              view by view, all drawn by the 68030
    python translate/views.py SEED faces [level ...]        with the DSP's program for textured faces

Both sides run as in lock.py; the translation draws every view twice, into its picture of
bytes and into a page of 16-bit pixels whose colours are the bytes themselves.
Faces are nearer to an exact calculation than DOS's, so single texels differ: what counts is the
mean colour of 5 x 5 pixels, that the 68030 never lost its place in the DSP's stream, and that the texture the DSP
has for a face is the one the game has there at that moment.  texels.py looks at each pixel of a face.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import re
import struct
import sys

import numpy as np

import lock
import pcrun
import play
import tour
from build import GTOP

PAGE, W, H, LINE = 0x1360000, 208, 128, 640         # the page: its line 0 on top, the engine's below
POOL = 0x1380000                                        # where pictures of objects are kept: rt/engine.s
PICTURE, GFX = 0x4D240, 0x473C0


def symbols(lst):
    return {m.group(2): int(m.group(1), 16) for l in open(lst, encoding="latin-1") if (m := re.match(r"^([0-9A-F]{8}) (\w+)\s*$", l))}


class Views:
    def __init__(self, pc):
        self.pc, self.sym = pc, symbols(pc.lst)
        self.host = np.ctypeslib.as_array(pc.host)
        self.mem = np.ctypeslib.as_array(pc.mem)
        self.put("v16_page", PAGE + (H - 1) * LINE, 4)
        for name, at in ("spr_pool", POOL), ("spr_next", POOL), ("spr_end", POOL + 0x30000):
            self.put(name, at, 4)
        for k in range(256):
            self.put("p16_colour", k * 0x101, 2, 2 * k)
        self.on(-1)

    def put(self, name, v, n, at=0):
        a = self.sym[name] + at
        for k in range(n):
            self.host[a + k] = v >> 8 * (n - 1 - k) & 255

    def dsp(self):
        """The faces from the DSP's program, in the neighbouring Hatari's DSP."""
        import dsp

        self.core = k = dsp.Core()
        for n, f in (("port_read", "d5_read"), ("port_write", "d5_write"), ("port_run", "d5_run")):
            C.c_void_p.in_dll(self.pc.lib, n).value = C.cast(getattr(k.lib, f), C.c_void_p).value
        self.put("faces_on", 255, 1)
        self.textures = Textures(self)

    def on(self, v):
        self.put("v16_on", v, 1)
        self.put("v16_new", 255, 1)

    def bytes(self):
        """The reference's picture."""
        r = self.mem[GFX + 0x95C:GFX + 0x95C + 2 * H]
        o = r[::2].astype(int) + r[1::2].astype(int) * 256
        return self.mem[PICTURE + o[:, None] + np.arange(W)].copy()

    def page(self):
        return self.host[PAGE + np.arange(H)[::-1, None] * LINE + np.arange(W) * 2 + 1].copy()

    def show(self, p):
        """Make the page what the picture is."""
        for y in range(H):
            a = PAGE + (H - 1 - y) * LINE
            self.host[a:a + 2 * W] = np.repeat(p[y], 2)

    def diff(self):
        return self.bytes(), self.page()

    def far(self):
        """Both pictures, the colours, and where the mean of 5 x 5 pixels is clearly another."""
        def mean(x):
            x = np.pad(x, ((2, 2), (2, 2), (0, 0)), mode="edge")
            return sum(x[a:a + H, b:b + W] for a in range(5) for b in range(5)) / 25
        a, b = self.diff()
        colours = np.array([(int(c) << 2 | int(c) >> 4) & 255 for c in self.pc.dac]).reshape(256, 3).astype(float)
        return a, b, colours, np.abs(mean(colours[a]) - mean(colours[b])).max(2) > 14


class Textures:
    """Listens to what the 68030 sends to the DSP: rt/falcon/faces.asm has the messages, rt/faces.s the slots."""
    TEXELS, FACE, YPAGE, UTAB = 0x40000, 0x10000, 0x400000, 0x840 + 32
    AT = [(0, 0x3000), (1, 0x3000), (2, 0x3000), (YPAGE, 0x3000), (YPAGE + 1, 0x3000), (YPAGE + 2, 0x3000), (0, 0x2000), (YPAGE + 2, 0x1000)]
    READ = [(UTAB, 0xFFFF80), (UTAB, 0xFF8000), (UTAB, 0x800000), (0x800000 + UTAB, 0xFFFF80), (0x800000 + UTAB, 0xFF8000),
            (0x800000 + UTAB, 0x800000), (UTAB + 3 * 64, 0xFFFF80), (0x800000 + UTAB + 6 * 64, 0x800000)]

    def __init__(self, v):
        self.host, self.sym, self.send = v.host, v.sym, v.core.lib.d5_write
        self.rows, self.words, self.word, self.left = {}, [], 0, 0
        self.faces, self.stale = 0, []
        self.back = C.CFUNCTYPE(None, C.c_int, C.c_uint)(self.write)
        C.c_void_p.in_dll(v.pc.lib, "port_write").value = C.cast(self.back, C.c_void_p).value

    def write(self, a, x):
        self.send(a, x)
        if a < 5:
            return
        self.word = self.word << 8 & 0xFFFFFF | x
        if a == 7:
            w = self.word
            if not self.words:
                k = w & 0xBF0000
                self.left = 24 if k == self.TEXELS else (w & 0xFFFF) + 1 + (k == 0x80000)
            self.words.append(w)
            self.left -= 1
            if not self.left:
                self.message(self.words)
                self.words = []

    def long(self, a, n=4):
        return int.from_bytes(bytes(self.host[a:a + n]), "big")

    def message(self, m):
        if m[0] & 0xBF0000 == self.TEXELS:
            for s, (d, a) in enumerate(self.AT):
                if d | self.TEXELS == m[0] and 0 <= m[1] - a - 62 * 64 < 64:
                    self.rows[s, m[1] - a - 62 * 64] = b"".join(x.to_bytes(3, "big") for x in m[2:])[2:]
        elif m[0] & 0xFF0000 == self.FACE and not m[1] & 0x600:
            s, half = next((s, m[2] - u >> 6) for s, (u, k) in enumerate(self.READ) if k == m[3] and m[2] - u in (0, 64, 128))
            o = self.long(self.sym["faces_owner"] + 4 * (2 * s + max(0, half - 1)))
            a, w, h = self.long(o), 1 << self.long(o + 4, 2), 1 << self.long(o + 6, 2)
            at, n = (0, 64) if not half else (32 * half - 32, 32)
            self.faces += 1
            if any(self.rows.get((s, y), b"")[at:at + n] != bytes(self.host[a + ((y ^ 32) & h - 1) * w:][:w]) * (n // w) for y in range(64)):
                self.stale.append(a)


def faces(seed, level, steps=14):
    """Random play on a level, every view of it.  The worst one: build/pc/faces_LEVEL_SEED.png"""
    from PIL import Image

    pc = lock.Lock(f"faces{seed}_{level}")
    lock.newgame(pc)
    t = tour.Tour(pc, seed)
    v = Views(pc)
    v.dsp()
    t.idle()
    t.teleport(level, *t.r.choice(tour.open_tiles(level)))
    t.idle()
    p, until, rows = play.Player(pc, seed), pc.until, []

    def look():
        a, b, colours, far = v.far()
        rows.append((int(far.sum()), int((a != b).sum())))
        if rows[-1] == max(rows):
            im = np.concatenate([a, b, np.where(far, 255, 0).astype(np.uint8)], 1)[::-1]
            im = Image.fromarray(colours[im].astype(np.uint8))
            im.resize((W * 6, H * 2), 0).save(pcrun.OUT / f"faces_{level}_{seed}.png")

    def watch(at, limit=1000000):
        """Stop at every view on the way there."""
        while limit > 0:
            if until(0x3E49, min(limit, 150)) and v.host[v.sym["v16"]]:
                look()
            limit -= 150
            if until(at, 1):
                return 1
        return 0
    pc.until = watch
    try:
        for k in range(steps):
            p.step()
    except lock.Over:
        pass

    def word(s):
        return int.from_bytes(bytes(v.host[v.sym[s]:v.sym[s] + 2]), "big")
    print("level", level, "views", len(rows), "faces", word("faces_sent"), "with an old texture", len(v.textures.stale), "lost its place", word("faces_slips"), "times;",
          "the worst view:", max(rows, default=(0, 0))[0], "of", W * H, "pixels in another colour", v.core.error(), flush=True)


def main():
    seed = int(sys.argv[1])
    if sys.argv[2:3] == ["faces"]:
        for x in sys.argv[3:] or ["1"]:
            faces(seed, int(x))
        return
    levels = [int(x) for x in sys.argv[2:]] or [1]
    pc = lock.Lock(f"views{seed}")
    lock.newgame(pc)
    t = tour.Tour(pc, seed)
    v = Views(pc)
    for level in levels:
        t.idle()
        t.teleport(level, *t.r.choice(tour.open_tiles(level)))
        t.idle()
        for q in range(60):
            t.play(300)
            pc.until(0x3E49, 100000)
            if v.host[v.sym["v16"]]:            # not what the game draws in the old way
                a, b, _, far = v.far()
                print(level, q, "single texels:", int((a != b).sum()), " another colour:", int(far.sum()), "of", a.size, flush=True)


if __name__ == "__main__":
    main()
