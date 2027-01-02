"""The map's ground as rt/ground.s keeps and draws it, against the original's 0x11448, from one map to the next; and
what rt/panes.s does in any pane, against the original.

    python translate/ground.py [how many] [seed]            maps that change at random, from Poland's
    python translate/ground.py panes [how many] [seed]      copies, fills, shapes and letters in small random bitmaps
    python translate/ground.py errors [how many] [seed]     do they see one?  One bit of both files is turned at a time

blocks.py cannot do this: the function takes the original two million instructions.  Here it is called as a whole with
the same memory on both sides, and every byte and register it leaves has to agree.  What was drawn before stays, so that
only what has changed is drawn by the one and everything by the other.  The map's place, its hexes, what is darkened,
the flags, the lines, the colours, the size of the picture, and the shapes themselves change; so does what lies over the
ground, as the units do.  The marks for the screen are played, too: what they say has changed is taken from the map now
and then, and then there must be the whole map.  In the other bitmaps whatever was drawn must be marked, and nothing
outside the pane's squares.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import os
import random
import re
import struct
import sys
import time

import build
import emit
import image
import lock
import pcrun
import route

import numpy as np
from build import HERE, ORG, OUT, TOP
from pcrun import PC

FIRST, SEEN, ZOOM, PANE, PANES = 0x1E218A, 0x1ECC86, 0x1ECCB1, 0x1ECCB9, 0x1EC61C
COPY, FILL, PLAIN, COLOURED, LETTER, SCALED = 0x5AA27, 0x5A948, 0x58AB4, 0x58F9E, 0x5C5EB, 0x595A9
GROUNDS, GROUND, TILES, SHAPES = 0x1E21B8, 0x1E21A8, 0x1EBE44, 0x1EBE84
DARK, LINED, BARE, CHOSEN, COLOURS = 0x1E2189, 0x1E2188, 0x1E2B38, 0x1F1B3C, 0x1E6E48
LAYERS, SIZES, VIA, DIRECT, LAST = 0x1E21BE, 0x1ECCA1, 0x1E21C0, 0x1ECBA0, 0x1ECC8E


class Ground(lock.Lock):
    """The original at the Poland map, and the translation with the same memory."""
    def __init__(self, name="ground"):
        super().__init__(name, sound=True)
        for n in ("wait", "run"):       # as the reference alone plays
            setattr(self, n, getattr(PC, n).__get__(self))
        snap = pcrun.OUT / "blocks.state"                   # blocks.py makes the same
        if lock.newer(snap, lock.DLL, HERE / "route.py"):
            route.poland(self)
            q = snap.with_suffix(f".{os.getpid()}")
            self.save(q, True)          # the song may be open
            os.replace(q, snap)
        else:
            self.load(snap)
        self.mark()
        self.fresh()
        self.sym = {m[2]: int(m[1], 16) for l in open(OUT / "pg.lst", encoding="latin-1") if (m := re.match(r"^([0-9A-F]{8}) (file_reads|shape_now|ground_\w+|mark\w*|pane_\w+|f11448|f5aa27)\s*$", l))}
        q = self.d(PANES + 20 * self.mem[PANE])
        self.bitmap, self.pixels, self.wide, self.high = q, self.d(q), self.d(q + 4) + 1, self.d(q + 8) + 1
        self.across, self.down = self.w(LAST + 2), self.w(LAST)
        self.tiles, self.flags, self.lines = self.d(TILES + 4), self.d(DIRECT + 16), self.d(DIRECT + 20)
        self.file = self.d(SHAPES + 4)
        self.count = self.w(self.file + 4)
        self.pc = np.ctypeslib.as_array(self.mem)
        self.screen = None

    def fresh(self):
        """The translation with the original's memory, and nothing kept."""
        C.memset(C.addressof(self.host), 0, 0x1000000)
        C.memmove(C.addressof(self.host) + TOP - build.MEMTOP, bytes(self.mem[:build.MEMTOP])[::-1], build.MEMTOP)
        self.lib.lock_start(self.label[lock.GROUND], TOP - emit.A3L)
        C.memmove(C.addressof(self.host) + ORG - 8, self.bin, len(self.bin))
        for a, x in build.jumps(self.bin, self.info):
            C.memmove(C.addressof(self.host) + a, x, len(x))
        self.keep_ground()

    def put(self, a, b):
        """Bytes, on both sides."""
        C.memmove(C.addressof(self.mem) + a, bytes(b), len(b))
        C.memmove(C.addressof(self.host) + TOP - a - len(b), bytes(b)[::-1], len(b))

    def word(self, a, v): self.put(a, struct.pack("<H", v & 0xFFFF))
    def long(self, a, v): self.put(a, struct.pack("<I", v & 0xFFFFFFFF))

    def call(self):
        self.lib.lock_call(lock.GROUND, 0o77777070)        # eax and edx: nobody reads them behind it
        return self.lerr()

    def host_long(self, name, v, k=0):
        a = self.sym[name] + 4 * k
        C.memmove(C.addressof(self.host) + a, struct.pack(">I", v & 0xFFFFFFFF), 4)

    def marks(self, k):
        """The marks as a picture of the squares: k = 0 for the ground, 1 for the screen."""
        b = bytes(self.host[self.sym["marks"]:self.sym["marks"] + 480])
        return np.unpackbits(np.frombuffer(b, np.uint8).reshape(60, 2, 4)[:, k], axis=1)

    def drawn(self, a, n):
        """Somebody has drawn these bytes in the map's bitmap."""
        v, w, h = (self.d(self.bitmap + x) for x in (0, 4, 8))
        off = self.host4(self.sym["mark_off"])
        for x in range(a - v, a - v + n):
            if 0 <= x < (w + 1) * (h + 1):
                q = self.sym["marks"] + x // (w + 1) // 8 * 8
                for j in 0, 4:
                    self.host_long("marks", self.host4(q + j) | 0x80000000 >> (x % (w + 1) + off >> 5), (q + j - self.sym["marks"]) // 4)

    def show(self):
        """The map to a screen that takes only what is marked -> an error, if that is not the map then."""
        v, w, h = self.d(self.bitmap), self.d(self.bitmap + 4) + 1, self.d(self.bitmap + 8) + 1
        now = self.pc[v:v + w * h].reshape(h, w)
        if self.screen is None or self.screen.shape != now.shape:
            self.screen = np.zeros((h, w), np.uint8)
        if self.host4(self.sym["mark_map"]) != v:             # no marks: all of it
            self.screen = now.copy()
            return ""
        y, x = np.mgrid[:h, :w]
        m = self.marks(1)[y >> 3, x + self.host4(self.sym["mark_off"]) >> 5]
        self.screen = np.where(m, now, self.screen)
        for k in range(60):
            self.host_long("marks", 0, 2 * k + 1)
        d = np.argwhere(self.screen != now)
        return f"the screen does not have {len(d)} pixels of the map, the first at {d[0][1]}, {d[0][0]}" if len(d) else ""


def change(p, r):
    """Something else about the map, as often as the game would or more."""
    hexes = (p.across + 1) * (p.down + 1)
    what = []
    def one(name, chance):
        if r.random() < chance:
            what.append(name)
            return True
    def places(most):
        """Hexes of the map, most of them near each other."""
        c, w = r.randrange(p.across + 1), r.randrange(p.down + 1)
        for _ in range(r.randrange(1, most)):
            x, y = (c + r.randrange(-3, 4), w + r.randrange(-3, 4)) if r.random() < .8 else (r.randrange(p.across + 1), r.randrange(p.down + 1))
            if 0 <= x <= p.across and 0 <= y <= p.down:
                yield x + y * (p.across + 1)
    def tile(): return r.randrange(p.count) | r.choice((0, 0x8000)) | r.choice((0, 0, 0x2000, 0x4000))
    if one("place", .12):
        p.word(FIRST, r.randrange(0, p.across))
        p.word(FIRST + 2, r.randrange(0, p.down))
    if one("hexes", .35):
        for k in places(r.choice((2, 6, 30))):
            p.word(p.tiles + 2 * k, tile())
    if one("light", .45):
        for k in places(r.choice((2, 10, 60))):
            p.word(p.tiles + 2 * k, p.w(p.tiles + 2 * k) ^ 0x8000)
    if one("flags", .3):
        for k in places(r.choice((2, 8))):
            p.put(p.flags + k, [r.choice((0, 0, 0x32, 1, 24, 25, r.choice((0x12, 0x22, 0x30)), r.randrange(1, 25), r.randrange(1, 49)))])
    if one("lines", .2):
        for k in places(r.choice((2, 20))):
            p.put(p.lines + k, [r.choice((0, 1, 2, 3, 3, 4))])
    if one("chosen", .25):
        n = r.randrange(0, 6)
        have = [k for k in range(hexes) if p.mem[p.flags + k]] or [0]
        at = [r.choice(have) if r.random() < .8 else r.randrange(hexes) for _ in range(n)]
        p.put(CHOSEN, b"".join(struct.pack("<2H", k % (p.across + 1), k // (p.across + 1)) for k in at) + b"\xff\xff" + bytes(2))
    for a, n, c in (DARK, "dark", .04), (LINED, "lined", .04), (BARE, "bare", .04):
        if one(n, c):
            p.put(a, [0 if p.mem[a] else r.choice((1, 255))])
    if one("colours", .05):
        t = bytearray(p.mem[COLOURS:COLOURS + 256])
        for _ in range(r.choice((1, 1, 200))):
            t[r.randrange(256)] = r.randrange(256)
        p.put(COLOURS, t)
        C.memmove(C.addressof(p.host) + p.sym["shape_now"], bytes(2), 2)    # as in 0x58F7F, which alone writes there (build.py, MORE)
    if one("zoom", .04):
        p.put(ZOOM, [r.choice((0, 1, 2, 3, 4, 4, 4))])
    if one("size", .05):
        w, h = (p.wide, p.high) if r.random() < .5 else (r.randrange(1, p.wide + 1), r.randrange(1, p.high + 1))
        if r.random() < .1:
            w, h = 640, 340
        q = PANES + 20 * p.mem[PANE]
        p.long(p.bitmap + 4, w - 1), p.long(p.bitmap + 8, h - 1)
        for k, v in enumerate((0, 0, w - 1, h - 1)):
            p.long(q + 4 + 4 * k, v)
    if one("moved", .05):
        p.long(p.bitmap, p.pixels + r.randrange(8))
    if one("shape", .05):                                   # another file, as far as anybody can tell
        k = r.randrange(p.count)
        a = p.file + p.d(p.file + 8 + 8 * k)
        a, rows = a + 24, p.d(a + 20) - p.d(a + 12) + 1
        for _ in range(r.randrange(1, 40)):                 # the colour of some runs
            n = p.mem[a]
            rows -= not n
            if not rows:
                break
            if n & 1 or not n:
                a += 2 if n == 1 else 1 + (n >> 1)
                continue
            p.put(a + 1, [r.randrange(256)])
            a += 2
        s = p.sym["file_reads"]
        C.memmove(C.addressof(p.host) + s, struct.pack(">I", p.host4(s) + 1), 4)
    if one("odd", .06):                                     # what the game never does goes through the translation
        k = r.randrange(7)
        q = PANES + 20 * p.mem[PANE]
        if k == 0:                                          # a second layer: here the same again
            p.put(GROUNDS, [2]), p.long(TILES + 8, p.tiles), p.long(SHAPES + 8, p.file)
        if k == 1: p.put(GROUND + 1, [0])
        if k == 2: p.long(q + 4 + 4 * r.randrange(2), r.randrange(1, 30))
        if k == 3: p.long(q + 12 + 4 * r.randrange(2), r.randrange(100, 300))
        if k == 4: p.word(p.tiles + 2 * r.randrange(hexes), 0xFFFF)
        if k == 5: p.put(GROUNDS, [0])
        if k == 6: p.put(LAYERS, [5])
        p.strange = k, [(a, bytes(p.mem[a:a + n])) for a, n in ((GROUNDS, 1), (GROUND + 1, 1), (LAYERS, 1))]
    at = r.randrange(p.wide * p.high - 4000)                # the units, which were drawn over it
    for _ in range(r.randrange(4)):
        a, b = p.pixels + at + r.randrange(3000), bytes(r.randrange(256) for _ in range(r.randrange(1, 60)))
        p.put(a, b)
        p.drawn(a, len(b))
    return what


def right(p):
    """What is odd, as it was."""
    p.put(GROUNDS, [1]), p.put(GROUND + 1, [1]), p.put(LAYERS, [9])
    q, w, h = PANES + 20 * p.mem[PANE], p.d(p.bitmap + 4), p.d(p.bitmap + 8)
    for k, v in enumerate((0, 0, w, h)):
        p.long(q + 4 + 4 * k, v)
    for k in range((p.across + 1) * (p.down + 1)):
        if p.w(p.tiles + 2 * k) == 0xFFFF:
            p.word(p.tiles + 2 * k, 7)


def run(p, n, seed, loud=True):
    """-> how many agreed, and what differs."""
    r, t, seen, last = random.Random(seed), time.time(), {}, []
    instr = p.tcount.value
    for k in range(n):
        what = change(p, r)
        last = (last + [what])[-4:]
        for x in what:
            seen[x] = seen.get(x, 0) + 1
        if r.random() < .08 or not k:                       # the map's place on the screen, as rt/falcon/video.s sets it
            p.host_long("mark_off", r.randrange(32))
            for j in range(120):
                p.host_long("marks", -1 if j // 2 < 54 else 0, j)
            p.host_long("mark_map", 0)
        e = p.call()
        if not e and r.random() < .5:
            e = p.show()
        if e:
            return k, f"map {k} of seed {seed}: {e}\n  before that: {last}\n" + (p.report(8) if loud else "")
        if "odd" in what:
            right(p)
    if loud:
        print(f"seed {seed}: {n} maps, no difference, {(p.tcount.value - instr) / n / 1e3:.0f} thousand instructions of the 68030 for each, {time.time() - t:.0f} s; "
              + ", ".join(f"{a} {b}" for a, b in sorted(seen.items())))
    return n, ""


def pane(p, r, at, pixels, w, h):
    """A bitmap's record and a pane's at `at`, the pane mostly inside -> the pane, its edges."""
    p.put(at, struct.pack("<3I", pixels, w - 1, h - 1))
    k = r.random()
    x = sorted(r.randrange(w) for _ in range(2)) if k < .6 else [0, w - 1] if k < .7 else sorted(r.randrange(-20, w + 20) for _ in range(2))
    y = sorted(r.randrange(h) for _ in range(2)) if k < .6 else [0, h - 1] if k < .7 else sorted(r.randrange(-20, h + 20) for _ in range(2))
    if r.random() < .02:
        x.reverse()
    if r.random() < .02:
        y.reverse()
    p.put(at + 12, struct.pack("<I4i", at, x[0], y[0], x[1], y[1]))
    return at + 12, (x[0], y[0], x[1], y[1])


def panes(p, n, seed, loud=True):
    """-> how many agreed, and what differs."""
    r, t, seen = random.Random(seed), time.time(), {}
    size = p.wide * p.high
    free, buffer = (next(a for a in range(at, at + 0x40000, 16) if not p.pc[a:a + n].any()) for at, n in ((0x290000, 0x2000), (0x2A8000, 0xC000)))
    sp = p.R.r[4]
    for k in range(n):
        if not k % 200:                                     # the arena is the map's bitmap
            p.put(p.pixels, r.randbytes(size))
        def bitmap():
            w, h = (r.randrange(1, 90), r.randrange(1, 50)) if r.random() < .9 else (r.randrange(1, 560), r.randrange(1, 200))
            return p.pixels + r.randrange(size - w * h), w, h
        to = bitmap()
        q = r.random()
        frm = to if q < .25 else (to[0] + r.randrange(-300, 300), *to[1:]) if q < .35 else bitmap()
        frm = (min(max(frm[0], p.pixels), p.pixels + size - frm[1] * frm[2]), *frm[1:])
        a, edges = pane(p, r, free, *to)
        b, _ = pane(p, r, free + 64, *frm)
        if r.random() < .02:                                # an empty bitmap
            p.long(r.choice((free, free + 64)) + r.choice((4, 8)), r.choice((-1, -5)))
        v = r.choice((COPY, COPY, COPY, FILL, PLAIN, COLOURED, LETTER, SCALED))
        small = lambda m: r.randrange(-12, m + 4)
        number = r.randrange(p.count)
        if v == COPY:
            args = b, *((0,) * 2 if r.random() < .3 else (small(30), small(20))), a, small(30), small(20), r.choice((-1, -1, -1, r.randrange(256), r.choice((256, 0x1234)))) & 0xFFFFFFFF
        if v == FILL:
            args = a, r.randrange(256)
        if v in (PLAIN, COLOURED):
            args = a, p.file, number, small(to[1]), small(to[2])
        if v == SCALED:
            one = r.random() < .3
            args = a, p.file, number, small(to[1]), small(to[2]), buffer, 0 if one or r.random() < .5 else r.randrange(360), *((0x10000,) * 2 if one else (r.randrange(0x4000, 0x18000),) * 2), r.choice((0, 1))
        if v == LETTER:
            w, h = r.randrange(0, 20), r.randrange(1, 16)
            f = free + 0x200
            j = r.randrange(4)
            p.long(f + 8, h), p.long(f + 0x10 + 4 * j, 0x40)
            p.put(f + 0x40, struct.pack("<I", w) + bytes(r.randrange(256) for _ in range(w * h)))
            p.put(f + 0x400, bytes(r.choice((255, r.randrange(256))) for _ in range(256)))
            args = a, small(to[1]), small(to[2]), f, j, r.choice((0, f + 0x400))
        marked = r.random() < .8
        off = r.randrange(32)
        p.host_long("mark_map", to[0] if marked else 0)
        p.host_long("mark_wide", to[1] - 1), p.host_long("mark_high", to[2] - 1), p.host_long("mark_off", off)
        p.host_long("mark_end", p.sym["marks"] + (to[2] + 7 & ~7))
        for j in range(120):
            p.host_long("marks", 0, j)
        p.R.r[4] = sp - 4 * len(args)
        p.put(p.R.r[4], struct.pack(f"<{len(args)}I", *(x & 0xFFFFFFFF for x in args)))
        before = p.pc[to[0]:to[0] + to[1] * to[2]].copy()
        p.lib.lock_call(v, {COPY: 0o77777777, PLAIN: 0o77777007, COLOURED: 0o77777007}.get(v, 0o77777000))     # the translator leaves out what nobody reads
        e = p.lerr()
        p.R.r[4] = sp
        new = p.pc[to[0]:to[0] + to[1] * to[2]] != before
        seen[v] = seen.get(v, 0) + bool(new.any())
        if not e:
            at = np.flatnonzero(new)
            x, y = at % to[1] + off >> 5, at // to[1] >> 3
            for j in 0, 1:
                m = p.marks(j)
                if marked and not m[y, x].all():
                    e = f"{(m[y, x] == 0).sum()} pixels that were drawn are not marked"
                ys, xs = np.nonzero(m)
                if len(xs) and (not marked or xs.min() < max(edges[0], 0) + off >> 5 or xs.max() > min(edges[2], to[1] - 1) + off >> 5
                                or ys.min() < max(edges[1], 0) >> 3 or ys.max() > min(edges[3], to[2] - 1) >> 3) and v != LETTER:
                    e = "marks outside the pane"
        if e:
            return k, f"call {k} of seed {seed}: {v:x}({', '.join(f'{x:x}' for x in args)}), bitmap {to}, pane {edges}, from {frm}: {e}\n" + (p.report(8) if loud else "")
    if loud:
        print(f"seed {seed}: {n} calls, no difference, {time.time() - t:.0f} s; drew something: " + ", ".join(f"{a:x} {b}" for a, b in sorted(seen.items())))
    return n, ""


def errors(p, n, seed):
    """Turns single bits of the code from ground.s and panes.s and prints those that neither test notices.  What only the
    screen's driver calls is screen.py's."""
    rows, syms = [], sorted({int(l[:8], 16) for l in open(OUT / "pg.lst", errors="replace") if re.match(r"[0-9A-F]{8} \w+\s*$", l)})
    start, pane_code = p.sym["f11448"], p.sym["mark_begin"]
    end = next(a for a in syms if a > p.sym["pane_box"])
    for l in open(OUT / "pg.lst", errors="replace"):
        m = re.match(r"\d\d:([0-9A-F]{8}) ([0-9A-F]+)\s+\d+[:M](.*)", l)
        if m and start <= int(m[1], 16) < end and not any(p.sym[a] <= int(m[1], 16) < p.sym[b] for a, b in (("mark_over", "mark_clip"), ("mark_screen", "f5aa27"))) and not m[3].strip().startswith(("dc.", "cnop")) and len(m[2]) <= 20:
            rows.append((int(m[1], 16), bytes.fromhex(m[2]), m[3].strip()))
    print(f"{len(rows)} instructions", flush=True)
    state = bytes(p.mem[:build.MEMTOP]), list(p.R.r)
    r, missed = random.Random(seed), 0
    for k in range(n):
        at, code, t = r.choice(rows)
        w, bit = at + r.randrange(len(code)), 1 << r.randrange(8)
        C.memmove(C.addressof(p.mem), state[0], len(state[0]))
        for j, v in enumerate(state[1]):
            p.R.r[j] = v
        p.screen = None
        p.fresh()
        p.host[w] ^= bit
        print("try", hex(at), t, flush=True)
        tests = [(run, 25), (panes, 1500), (run, 60)] if at < pane_code else [(panes, 1500), (run, 25), (panes, 6000)]
        for test, many in tests:
            try:
                if test(p, many, seed + k, False)[1]:
                    break
            except Exception:                               # a number out of all range in what it has left
                break
        else:
            missed += 1
            print(f"not seen: {at:x} {t}: byte {w - at} of {code.hex()} ^ {bit:x}", flush=True)
    print(f"{n} errors, {n - missed} seen")
    return n, ""


if __name__ == "__main__":
    a = sys.argv[1:]
    what = a.pop(0) if a and not a[0].isdigit() else "maps"
    n, seed = int(a[0]) if a else 1000, int(a[1]) if len(a) > 1 else 1
    p = Ground(f"ground-{what}{seed}")
    k, e = {"panes": panes, "errors": errors}.get(what, run)(p, n, seed)
    if e:
        print(e)
    sys.exit(bool(e))
