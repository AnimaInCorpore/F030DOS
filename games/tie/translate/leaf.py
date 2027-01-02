"""The Falcon's hand-written functions (rt/falcon) against the original, with random input.

    python translate/leaf.py [rounds] [seed] [TEST ...]     all of them, or some: several processes can share them

Each runs alone on the 68000 core of the lockstep, the function it stands for on the reference PC, from the same
memory and registers.  The result, all memory and the registers that the caller keeps have to be the same.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import random
import re
import struct
import sys

import numpy as np

import build
import drivers
import falcon
import lock
import pcrun
from hatari import alone
from pcrun import EAX, EBP, EBX, ECX, EDI, EDX, ESI, ESP, SHIFT

AT = 0x300000                           # the PC's memory for the test
SIZE = 0x40000
TOP = falcon.BASE + falcon.MEMTOP       # of the assembly
D = (EAX, EBX, ECX, EDX, ESI, EDI, EBP)


class Both:
    def __init__(self):
        self.name = "leaf"
        with alone("build"):
            falcon.assembled(self.name, falcon.BASE, (), falcon.twins())
        base = TOP - falcon.PROGRAM - falcon.HEAD
        with alone("leaf"):                     # the files it plays with are made anew
            self.l = lock.Lock("leaf", falcon.ARGS, made=falcon.OUT / f"{self.name}.bin", base=base)
        self.L = self.l.lib
        self.L.lock_call.argtypes = [C.c_uint32, C.c_uint64]
        self.L.t_set.argtypes = [C.c_int, C.c_uint32]
        self.L.t_reg.restype = C.c_uint32
        self.at = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (\w+)\s*$", (falcon.OUT / f"{self.name}.lst").read_text(encoding="latin-1"), re.M)}
        self.L.lock_start(self.at["F_4c168"], self.l.a4, 0x1300000)
        self.host = self.l.host
        self.l.R.sb[0], self.l.R.s[0] = self.l.R.sb[3], self.l.R.s[3]           # es, as the program has it
        C.memmove(C.addressof(self.host) + base, self.l.bin, len(self.l.bin))       # lock_start has put the PC's memory there

    def there(self, name, regs, host=None):
        """The routine on the 68030 with d0-d6 = regs; the registers after it"""
        for k, v in enumerate(regs):
            self.L.t_set(k, v)
        self.L.t_set(8 + 4, TOP - self.l_anchor())
        self.L.t_set(8 + 5, TOP)
        self.L.t_set(8 + 6, TOP - 0x2F0000)
        self.L.t_set(8 + 7, 0x1300000)
        if self.L.lock_call(self.at[name], 10**8):
            raise SystemExit(f"{name} does not come back: " + C.string_at(C.addressof((C.c_char * 1024).in_dll(self.L, "lerr"))).decode())
        return [self.L.t_reg(k) for k in range(16)]

    def l_anchor(self):
        return TOP - self.l.a4

    def dos(self, at, regs):
        pc = self.l
        for k, v in zip(D, regs):
            pc.R.r[k] = v
        pc.R.r[ESP] = 0x2F0000 - 4
        pc.poke(0x2F0000 - 4 - SHIFT, 0x10000 + SHIFT, 4)
        pc.R.ip = at + SHIFT
        pc.brkmask.value = 128
        if pc.until(0x10000, limit=10**9) != 0x10000:
            raise SystemExit(f"{at:x} does not come back in DOS: " + pc.error())
        return [pc.R.r[k] for k in D]

    def put(self, data, at=AT):
        """The same bytes for both"""
        C.memmove(C.addressof(self.l.mem) + at, data, len(data))
        C.memmove(C.addressof(self.host) + TOP - at - len(data), data[::-1], len(data))

    def same(self, what, n=SIZE):
        a = C.string_at(C.addressof(self.l.mem) + AT, n)
        b = C.string_at(C.addressof(self.host) + TOP - AT - n, n)[::-1]
        if a != b:
            k = next(k for k in range(n) if a[k] != b[k])
            raise SystemExit(f"{what}: byte {k:x} is {b[k]:x}, not {a[k]:x}")


def colours(b, r, n):
    """0x4C168"""
    for k in range(n):
        few = r.choice((3, 8, 64, 256))
        pal = bytes(r.randrange(few) for _ in range(768))
        c = bytes(r.randrange(few) for _ in range(3)) if r.random() < .8 else pal[300:303]
        b.put(c + b"\0" + pal)
        first, end = r.choice(((64, 256), (0, 256), (255, 256), (9, 9), (12, 5), (r.randrange(256), r.randrange(257))))
        regs = [AT, first, end, AT + 4, r.getrandbits(32), r.getrandbits(32), r.getrandbits(32)]
        x, y = b.dos(0x4C168, regs), b.there("F_4c168", regs)
        if x[0] != y[0] or x[4:7] != y[4:7]:
            raise SystemExit(f"0x4C168({c.hex()}, {first}, {end}): {y[0]:x}, not {x[0]:x}")


def moves(b, r, n):
    """0x8FA8C, memmove"""
    for k in range(n):
        size = r.choice((0, 1, 2, 3, 5, 19, 20, 21, 33, r.randrange(300), r.randrange(70000)))
        a = 80000 + r.randrange(64)
        to = a + r.choice((0, 1, -1, 2, 4, -4, 16, -17, size, -size, r.randrange(-300, 300), r.randrange(-size - 1, size + 1)))
        b.put(r.randbytes(SIZE))
        regs = [AT + to, size, r.getrandbits(32), AT + a, r.getrandbits(32), r.getrandbits(32), r.getrandbits(32)]
        x, y = b.dos(0x8FA8C, regs), b.there("F_8fa8c", regs)
        b.same(f"memmove({to:x}, {a:x}, {size:x})")
        if x[0] != y[0] or x[4:7] != y[4:7]:
            raise SystemExit(f"memmove({to:x}, {a:x}, {size:x}): {y}, not {x}")


def mirrors(b, r, n):
    """A file's bytes into the PC's memory, which runs downwards, and out of it: what mirror_in and mirror_out are for"""
    buf = 0x1200000
    for k in range(n):
        size = r.choice((1, 2, 3, 4, 5, 7, 8, 9, r.randrange(1, 64), r.randrange(1, 16385)))
        to = 1000 + r.randrange(16)
        data, was = r.randbytes(size), r.randbytes(20000)
        for out in (False, True):
            b.put(was)
            C.memmove(C.addressof(b.host) + buf, data + b"\xAA" * 8, size + 8)
            for q, v in ((0, size), (8, buf), (12, TOP - AT - to), (15, 0x1300000)):
                b.L.t_set(q, v)
            if b.L.lock_call(b.at["mirror_out" if out else "mirror_in"], 10**7):
                raise SystemExit("mirror does not come back")
            mem = C.string_at(C.addressof(b.host) + TOP - AT - len(was), len(was))[::-1]
            if out:
                if mem != was or C.string_at(C.addressof(b.host) + buf, size + 8) != was[to:to + size] + b"\xAA" * 8:
                    raise SystemExit(f"mirror_out: {size} bytes from {to}")
            elif mem != was[:to] + data + was[to + size:]:
                raise SystemExit(f"mirror_in: {size} bytes to {to}")


def effects(b, r, n):
    """0x130D1B, 0x130D61, 0x12B1E3 and 0x130DB1: the mixing of the sound effects

    What is to be mixed is only noted, and goes straight into the ring at the end: that is compared."""
    low, high = 512, 576                    # a block: samples for each ear, of the card's and of the ring's
    ring, size = 0x1000000, 32256
    at, _, code, places = drivers.load()["IMUSE.ENG"]
    code = bytearray(code)
    for a, v in places.items():
        struct.pack_into("<I", code, a - at, v + SHIFT)
    b.put(bytes(code), at + SHIFT)
    long = lambda name: int.from_bytes(C.string_at(C.addressof(b.host) + b.at[name], 4), "big")
    word = lambda a: int.from_bytes(C.string_at(C.addressof(b.host) + a, 2), "big", signed=True)

    def poke(name, v, n=4):
        C.memmove(C.addressof(b.host) + b.at[name], (v & (1 << 8 * n) - 1).to_bytes(n, "big"), n)
    poke("snd_ring", ring)
    b.there("fx_make", [0] * 7)
    curve = long("fx_curve")
    # 0x1306AC makes the card's table, eight bits wide and rounded; below 0 it is one step lower
    b.put(bytes(0x40), AT)
    b.put(struct.pack("<I", 4), AT + 0x34)
    b.put(struct.pack("<I", AT + 0x1000), 0x132AB9 + SHIFT)
    b.put(struct.pack("<II", 0, AT), 0x2F0000 - 4)
    b.dos(0x1306AC, [0] * 7)
    for k in range(-512, 512):
        was, have = b.l.mem[AT + 0x1000 + k] - 128, word(curve + 2 * (k + 512)) - 0x4000
        if abs(have / 128 - was) > 1.5:
            raise SystemExit(f"the curve at {k}: {have / 128}, not {was}")
    fine = coarse = many = 0
    for _ in range(n):
        end, out = b.at["fx_mix_end"], AT + 0x2000
        b.put(bytes(4 * low), out)
        C.memset(C.addressof(b.host) + end - 4 * low, 0x55, 4 * low)
        b.put(struct.pack("<3I", TOP - end & 0xFFFFFFFF, 0, 4 * low), 0x2F0000)
        b.there("F_12b1e3", [0] * 7)        # the engine clears it: that may be put off, too
        C.memset(C.addressof(b.host) + b.at["fx_keys"], 0, 16 * 8)      # in the engine the volumes' tables stay as they are
        quick = r.random() < .5             # all of 11 kHz
        whole = r.random() < .5             # most are longer than a block
        voices = r.randrange(0, 5)
        small = r.random() < .1 and r.randrange(15, 40)     # a very short one that is played again and again: more pieces than can be noted
        for i in range(small or voices):
            at = AT + 0x4000 + 0x400 * i    # a voice's samples, and both ears' tables
            twice = quick or r.random() < .5
            n1 = low >> twice if whole else r.choice((low, r.randrange(1, low + 1), r.randrange(1, 9))) >> twice or 1
            first = r.choice((0, low - (n1 << twice), r.randrange(low - (n1 << twice) + 1)))
            if small:
                n1, first = 4, 12 * i
            first &= ~twice
            b.put(r.randbytes(n1 + 512), at)
            args = [at + 512, at, at + 256, n1]
            f = 0x130D61 if twice else 0x130D1B
            b.put(struct.pack("<5I", out + 4 * first, *args), 0x2F0000)
            b.dos(f, [0] * 7)
            b.put(struct.pack("<5I", TOP - end + 4 * first & 0xFFFFFFFF, *args), 0x2F0000)
            regs = [r.getrandbits(32) for _ in range(7)]
            if b.there(f"F_{f:x}", regs)[1:7] != regs[1:]:
                raise SystemExit(f"{f:x} changes a register")
        slow = b.host[b.at["fx_fine"]]
        was = struct.unpack(f"<{2 * low}h", C.string_at(C.addressof(b.l.mem) + out, 4 * low))
        # to the ring: there is music, or nothing yet
        begin = 9 * r.randrange(64, 5 * size // 9)
        made = begin + r.choice((-1000, 0, r.randrange(high), high, 3000))
        was_there = [r.randrange(-16384, 16384) for _ in range(2 * high)]
        for k, v in enumerate(was_there):
            C.memmove(C.addressof(b.host) + ring + (2 * begin + k) % (2 * size) * 2, v.to_bytes(2, "big", signed=True), 2)
        for name, v in (("fx_end", begin), ("snd_made", made), ("snd_played", begin - 500)):
            poke(name, v)
        b.there("F_130db1", [0] * 7)
        for ear in (0, 1):
            x, want = [word(curve + 2 * (v + 512)) - 0x4000 for v in was[ear::2]], []
            for k in range(0, low, 8):      # what the card holds, on the average while one of ours lasts
                s = x[k:k + 8]
                want += [s[0], *((e * s[e - 1] + (8 - e) * s[e]) / 8 for e in range(1, 8)), s[7]]
            for k, v in enumerate(want):
                v += was_there[2 * k + ear] if begin + k < made else 0
                have = word(ring + (2 * (begin + k) + ear) % (2 * size) * 2)
                if abs(have - v) > 3 - ear:             # both ears' are added as one number
                    raise SystemExit(f"sample {k}, ear {ear}, {'22' if slow else '11'} kHz: {have}, not {v}")
        if long("fx_end") != begin + high or b.host[b.at["fx_fine"]] or b.host[b.at["fx_begun"]] or word(b.at["fx_pieces"]):
            raise SystemExit("the block's end")
        fine, coarse, many = fine + bool(slow), coarse + (not slow), many + (small > 16)
    if n > 50 and not (fine and coarse and many):
        raise SystemExit("not every way was tried")


def put32(b, at, *v):
    b.put(struct.pack(f"<{len(v)}I", *v), at + SHIFT)


def put16(b, at, *v):
    b.put(struct.pack(f"<{len(v)}H", *(x & 0xFFFF for x in v)), at + SHIFT)


def sprite(r, rows, least=0):
    """A picture of runs: (x, y, bytes) for each row, as the original's tools pack them"""
    o = bytearray()
    for x, y, n in rows:
        runs = r.random() < .6
        o += struct.pack("<HHH", 2 * n + runs, x & 0xFFFF, y & 0xFFFF)
        while runs and n:
            k = min(n, r.choice((r.randrange(least, 9), r.randrange(1, 40), r.randrange(1, 128))))
            same = r.random() < .5
            o += bytes([2 * k + same]) + r.randbytes(1 if same else k)
            n -= k
        o += r.randbytes(0 if runs else n)
    return bytes(o + b"\0\0")


def pictures(b, r, n):
    """0xB3584 and 0xB3605: pictures of runs onto a canvas, without and with a clip"""
    for k in range(n):
        stride, clip = r.choice((320, 320, 640, r.randrange(100, 400))), r.random() < .6
        high = 40
        b.put(r.randbytes(0x20000))
        put32(b, 0xFBBE4, AT + 0x10000 + r.randrange(8))
        put16(b, 0xFBBF6, stride)
        long = lambda: r.choice((r.randrange(1, 9), r.randrange(1, 60), r.randrange(1, 400)))
        if clip:
            left, top = r.choice((0, r.randrange(60))), r.choice((0, r.randrange(20)))
            right, bottom = left + r.choice((r.randrange(1, 30), 300)), top + r.choice((1, 30))
            put16(b, 0xFBBF2, left)
            put16(b, 0xFBBEA, top)
            put16(b, 0xFBBEC, right)
            put16(b, 0xFBBEE, bottom)
            put32(b, 0xFBB9C, AT + SIZE)
            x, y = r.randrange(-80, 80), r.randrange(-30, 30)
            rows = [(r.randrange(-20, 100), q // r.choice((1, 1, 2)), long()) for q in range(r.randrange(high))]
        else:
            x, y = r.randrange(-20, 80), r.randrange(-5, 30)
            rows = [(r.randrange(20, 100), q + 5, long()) for q in range(r.randrange(high))]
        b.put(sprite(r, rows))
        at = 0xB3605 if clip else 0xB3584
        regs = [r.getrandbits(32), r.getrandbits(32), x & 0xFFFFFFFF, y & 0xFFFFFFFF, AT, r.getrandbits(32), r.getrandbits(32)]
        x, y = b.dos(at, regs), b.there(f"F_{at:x}", regs)
        b.same(f"{at:x}, picture {k}")
        if x[4:7] != y[4:7]:
            raise SystemExit(f"{at:x}: {y}, not {x}")


def heaps(b, r, n):
    """0x8C3A4: a heap's first block that is large enough"""
    for k in range(n):
        m = r.choice((1, 2, r.randrange(1, 60), r.randrange(1, 600)))
        order = r.sample(range(700), m)
        used, size, a, table = r.choice((.2, .9, 1)), r.choice((40, 3000)), 0x10000, bytearray(r.randbytes(700 * 8))
        for i, j in zip(order, order[1:] + [0xFFFF]):
            struct.pack_into("<IHB", table, 8 * i, a, j, r.randrange(128) * 2 | (r.random() < used))
            a += r.randrange(size)
        b.put(bytes(table))
        put32(b, 0xD2F84, AT + 0x8000)
        b.put(struct.pack("<I", AT), AT + 0x8000 + 0x102)
        b.put(struct.pack("<IIIH", 0, 0x10000, a + r.randrange(size) - 0x10000, r.choice((order[0], order[0], order[0], 0xFFFF))), AT + 0x9000)
        regs = [AT + 0x9000, r.randrange(1 << 16), r.getrandbits(32), r.randrange(size * 5 // 4), *(r.getrandbits(32) for _ in range(3))]
        x, y = b.dos(0x8C3A4, regs), b.there("F_8c3a4", regs)
        b.same("heap")
        if x[:3] != y[:3] or x[4:7] != y[4:7]:
            raise SystemExit(f"heap of {m} blocks: {y}, not {x}")


def fills(b, r, n):
    """0x8FEB7, longs all alike"""
    for k in range(n):
        b.put(r.randbytes(0x8000))
        regs = [AT + 100 + r.randrange(64), r.getrandbits(32), r.choice((0, 1, r.randrange(40), r.randrange(0x1F00))), *(r.getrandbits(32) for _ in range(4))]
        x, y = b.dos(0x8FEB7, regs), b.there("F_8feb7", regs)
        b.same("fill", 0x8000)
        x[2] = 0                            # or 1, which nobody looks at
        if x != y[:7]:
            raise SystemExit(f"fill {regs}: {y}, not {x}")


def texts(b, r, n):
    """0x877E0 with 0x8BA84 and 0x8BB34: a line of the title's text, as narrow as it is there"""
    for k in range(n):
        few = r.choice((1, 4, 30, 200))
        text = bytearray(r.choices(range(3), k=0x8000))
        for q in range(r.choice((0, 40, 400))):
            a = r.randrange(len(text))
            text[a:a + 200] = bytes(200)[:len(text) - a]
        b.put(bytes(text))
        line = AT + 320 * r.randrange(1, 60)
        left = r.choice((0, 30, 100))
        if r.random() < .5:                 # margins, or nothing at all
            b.put(bytes(1000), line)
            b.put(r.randbytes(few), line + left)
        b.put(r.randbytes(0x8000), AT + 0x8000)
        handle, block = r.randrange(0, 16) << 12 | r.randrange(1, 300), r.randrange(0, 0x1000)
        if r.random() < .05:
            handle = 0x0001
        put32(b, 0xFBBCC, AT + 0x10000)
        here = lambda at, form, v: b.put(struct.pack("<" + form, v), at)
        here(AT + 0x10000, "H", handle)
        put16(b, 0xD2F4A, r.choice((0, 0, 1, 2)))
        put16(b, 0xD2F8C, r.getrandbits(16))
        put32(b, 0xD2F84, AT + 0x11000)
        here(AT + 0x11000 + 0x102, "I", AT + 0x12000)
        here(AT + 0x11000 + (handle >> 12) * 16, "I", block)
        here(AT + 0x12000 + 8 * ((handle & 0xFFF) - 1), "I", AT + 0x8000 - block)
        di = r.choice((0, 0, 0, 0, 1, 1, 2, 9, 0xFFFF))
        count = r.choice((r.randrange(-2, 20), r.randrange(330), r.randrange(330)))
        args = [r.choice((0, 0xFFFF, r.randrange(1 << 16), r.randrange(1 << 16))), r.randrange(-3, 300), r.randrange(0, 60), count, r.randrange(256)]
        esp = 0x2F0000
        b.put(struct.pack("<5I", *(v & 0xFFFF | r.getrandbits(16) << 16 for v in args)), esp)
        at, sx = divmod(line - AT, 320)
        regs = [AT, at, di | r.getrandbits(16) << 16, sx + r.randrange(3), *(r.getrandbits(32) for _ in range(3))]
        x, y = b.dos(0x877E0, regs), b.there("F_877e0", regs)
        b.same(f"text {k}: {count} pixels, a step of {di + 1} + {args[0]}")
        if x[4:7] != y[4:7]:
            raise SystemExit(f"text {k}: {y}, not {x}")


def boxes(b, r, n):
    """0xB4528 with 0xB453C: rectangles"""
    b.put(C.string_at(C.addressof(b.l.mem) + 0xD3378 + SHIFT, 20), 0xD3378 + SHIFT)     # its cases' addresses
    for k in range(n):
        b.put(r.randbytes(0x14000))
        stride = r.choice((320, 320, r.randrange(20, 400)))
        put32(b, 0xFBBE4, AT + 0x1000 + r.randrange(8))
        put16(b, 0xFBBF6, stride)
        o = bytearray()
        for _ in range(r.randrange(4)):
            w = r.choice((stride, r.randrange(0, 20), r.randrange(0, stride + 1)))
            o += struct.pack("<6H", 1, r.randrange(stride - w + 1), r.randrange(60), w, r.randrange(1, 100), r.getrandbits(16))
        b.put(bytes(o) + b"\0\0", AT)
        regs = [AT, *(r.getrandbits(32) for _ in range(6))]
        x, y = b.dos(0xB4528, regs), b.there("F_b4528", regs)
        b.same(f"rectangles {k}")
        if x[4:7] != y[4:7]:
            raise SystemExit(f"rectangles {k}: {y}, not {x}")


def sizes(b, r, n):
    """0xB3CB0: a picture of runs in another size"""
    for k in range(n):
        b.put(r.randbytes(0x20000))
        put32(b, 0xFBBE4, AT + 0x10000)
        put16(b, 0xFBBF6, 320, 200)
        w, h = r.randrange(1, 100), r.randrange(1, 40)
        scale = r.choice((r.randrange(1, 256), r.randrange(1, 256), 256, r.randrange(1, 700)))
        rows = []
        for y in range(h):
            x = r.randrange(w)
            rows.append((x, y, r.randrange(1, w - x + 1)))
        b.put(sprite(r, rows, 1))             # a run of none makes the original lose its way
        left, top = r.randrange(w + 1), r.randrange(h + 1)
        args = [top, w - left, h - top, scale, scale, 0, 0, 320, 200]
        x, y = r.randrange(-20, 200), r.randrange(-10, 120)
        b.put(struct.pack("<9I", *args), 0x2F0000)
        regs = [AT, y & 0xFFFFFFFF, left, x & 0xFFFFFFFF, *(r.getrandbits(32) for _ in range(3))]
        x, y = b.dos(0xB3CB0, regs), b.there("F_b3cb0", regs)
        b.same(f"picture {k}, {w} x {h}, {scale} / 256")
        if x[4:7] != y[4:7]:
            raise SystemExit(f"picture {k}: {y}, not {x}")


def mice(b, r, n):
    """0x8F2A4: the pointer by the mouse's steps and its keys"""
    poke = lambda name, v, k=2: C.memmove(C.addressof(b.host) + b.at[name], (v & 256 ** k - 1).to_bytes(k, "big"), k)
    pc = lambda name, v: setattr(C.c_int.in_dll(b.l.lib, name), "value", v)
    for k in range(n):
        b.put(r.randbytes(64), 0xD2BE0 + SHIFT)
        b.put(r.randbytes(64))
        top, left = r.randrange(-10, 100), r.randrange(-10, 100)
        put16(b, 0xFB91C, top, left, top + r.randrange(200), left + r.randrange(400))
        put16(b, 0xD2BE6, r.randrange(-20, 400), r.randrange(-20, 300))
        dx, dy = (r.choice((0, 0, r.randrange(-300, 300))) for _ in range(2))
        keys, seen, age, now = r.choice((0, 0, 0, 1, 2, 3)), r.choice((0, 0, 1, 2)), r.choice((0, 250, 251, r.randrange(1000))), r.getrandbits(16)
        for name, v in (("mouse_x", dx), ("mouse_y", dy), ("mouse_keys", keys), ("mouse_seen", seen), ("mouse_when", now - age)):
            poke(name, v)
        poke("ticks", now, 4)
        pc("mdx", dx), pc("mdy", dy), pc("mbut", keys | (seen if age <= 250 else 0))
        regs = [AT + 8, AT + 24, r.getrandbits(32), AT + 16, *(r.getrandbits(32) for _ in range(3))]
        x, y = b.dos(0x8F2A4, regs), b.there("F_8f2a4", regs)
        b.same("mouse", 64)
        a, c = C.string_at(C.addressof(b.l.mem) + 0xD2BE0 + SHIFT, 64), C.string_at(C.addressof(b.host) + TOP - 0xD2BE0 - SHIFT - 64, 64)[::-1]
        if a != c or x[2] != y[2] or x[4:7] != y[4:7] or (x[0] ^ y[0]) & 0xFFFF:
            raise SystemExit(f"mouse {k}: {y}, {c.hex()}, not {x}, {a.hex()}")


def planes(raw, n):
    """The Falcon's eight planes as bytes"""
    w = np.frombuffer(raw, np.uint8).reshape(n // 16, 8, 2)
    return np.packbits(np.unpackbits(w, axis=2).reshape(-1, 8, 16)[:, ::-1].transpose(0, 2, 1), axis=2).ravel()


def palettes(b, r, n):
    """0x986D3, 0x980E8 and 0x99726: a film's palettes compared, moved, and to the display

    They are loops within functions: both run from the loop's head, in a frame made here, until it is left."""
    esp = 0x2F0000
    def loop(at, end, name, size, frame, regs):
        ebp = esp + size
        b.put(bytes(64), esp)
        for k, (v, form) in frame.items():
            b.put(struct.pack("<" + form, v), ebp - k)
        regs = [v & 0xFFFFFFFF for v in regs]
        for k, v in zip(D, [*regs, ebp]):
            b.l.R.r[k] = v
        b.l.R.r[ESP], b.l.R.ip, b.l.brkmask.value = esp, at + SHIFT, 128
        if b.l.until(end, limit=10**7) != end:
            raise SystemExit(f"{at:x} does not end in DOS: " + b.l.error())
        y = b.there(name, [*regs, 0])
        frames = [C.string_at(C.addressof(b.l.mem) + esp, 64), C.string_at(C.addressof(b.host) + TOP - esp - 64, 64)[::-1]]
        return [b.l.R.r[k] for k in D], y, ebp, [f[:size] for f in frames]
    at = lambda f, size, k, form: struct.unpack_from("<" + form, f, size - k)[0]
    for k in range(n):
        few = r.choice((1, 2, 2, 64))
        b.put(bytes(r.randrange(few) for _ in range(0x1000)))
        pal, data = [AT + 0x800, AT + 0x900], [AT + r.randrange(4), AT + 0x400 + r.randrange(4)]
        edge = lambda: sorted((r.choice((0, 0, r.randrange(256))), r.choice((255, 255, r.randrange(256)))))
        for p in pal:
            b.put(struct.pack("<HH", *edge()), p + 0x34)
        if r.random() < .5:                 # the same colours, or all but one
            b.put(C.string_at(C.addressof(b.l.mem) + data[0], 768), data[1])
            b.put(r.randbytes(r.randrange(2)), data[1] + r.randrange(768))
        start, other = r.choice((0, 0, r.randrange(256))), r.choice((0, r.randrange(256)))
        count = r.choice((0, 1, 256 - start, r.randrange(257 - start)))
        if r.random() < .5:
            other = start
        high = lambda v: v | r.getrandbits(16) << 16
        x, y, ebp, f = loop(0x986D3, 0x986F3, "palette_same", 0x18, {4: (start, "H"), 8: (count, "H"), 12: (1, "I"), 16: (data[0], "I"), 20: (data[1], "I")},
                            [high(start), 0, 0, high(other), *pal])
        b.same("0x986D3", 0x1000)
        if at(f[0], 0x18, 12, "I") != at(f[1], 0x18, 12, "I") or x[4:6] != y[4:6]:
            raise SystemExit(f"0x986D3, {count} colours from {start} and {other}")
        # sometimes within one palette
        two = [data[0], data[0] if (one := r.random() < .3) else data[1]]
        pals = [pal[0], pal[0] if one else pal[1]]
        back = other > start
        regs = [start + count - 1, 0, -1, other + count - 1, other, start] if back else [start, 0, 1, other, other, start]
        x, y, ebp, f = loop(0x980E8, 0x9815B, "palette_move", 0x1C, {4: (count, "H"), 8: (start, "H"), 12: (pals[1], "I"), 16: (two[0], "I"), 24: (pals[0], "I"), 28: (two[1], "I")}, regs)
        b.same(f"0x980E8, {count} colours from {start} to {other}, {'back' if back else 'on'}", 0x1000)
        first, last = edge()
        x, y, ebp, f = loop(0x99726, 0x99745, "palette_new", 0x28, {4: (count, "H"), 12: (last, "I"), 16: (start, "H"), 20: (0, "H"), 24: (data[0], "I"), 28: (0, "I"), 40: (data[1], "I")},
                            [first, start, other, last, 0, count])
        b.same(f"0x99726, {count} colours from {start} to {other}", 0x1000)
        if x[4] != y[4] or x[4] and [at(q, 0x28, 20, "H") for q in f] != 2 * [at(f[0], 0x28, 20, "H")] or x[4] and at(f[0], 0x28, 28, "I") != at(f[1], 0x28, 28, "I"):
            raise SystemExit(f"0x99726, {count} colours from {start} to {other}: {y[4]}, not {x[4]}")


def screens(b, r, n):
    """0xB29C8, 0xB2928 and 0xB2982: what is new in a canvas, to the page and to the screen"""
    screen = 0x1100000
    poke = lambda name, v, k: C.memmove(C.addressof(b.host) + b.at[name], v.to_bytes(k, "big"), k)
    poke("screen", screen, 4)
    straight = 0
    for big, W, H in ((0, 320, 200), (1, 640, 480)):
        poke("big", 255 * big, 1)
        put16(b, 0xFBB7A, W)
        size = W * H
        page = np.zeros(size, np.uint8)
        b.put(bytes(size), 0xA0000)
        C.memset(C.addressof(b.host) + b.at["last"], 0, size)
        C.memset(C.addressof(b.host) + screen, 0, size)
        def shown(what):
            there = np.frombuffer(C.string_at(C.addressof(b.l.mem) + 0xA0000, size), np.uint8)
            for name, have in (("page", np.frombuffer(C.string_at(C.addressof(b.host) + TOP - 0xA0000 - size, size), np.uint8)[::-1]),
                               ("copy", np.frombuffer(C.string_at(C.addressof(b.host) + b.at["last"], size), np.uint8)[::-1]),
                               ("screen", planes(C.string_at(C.addressof(b.host) + screen, size), size))):
                if (have != there).any():
                    q = int(np.argmax(have != there))
                    raise SystemExit(f"{what}: the {name} at {q % W}, {q // W} is {have[q]:x}, not {there[q]:x}")

        for k in range(n):
            w = r.choice((W, W, r.randrange(1, W + 1), r.randrange(1, 50), 16 * r.randrange(1, W // 16)))
            h = r.choice((1, r.randrange(1, 60), 0x20000 // W - 1 if r.random() < .1 else 3))
            h = min(h, 0x1E000 // W - 1, H)
            x, y = r.choice((0, W - w, r.randrange(W - w + 1), r.randrange(W - w + 1) & ~15)), r.choice((0, H - h, r.randrange(H - h + 1)))
            stride = W if r.random() < .8 else min(W, w + r.randrange(30) & ~3 if r.random() < .8 else w + r.randrange(30))
            stride = max(stride, w)
            at = [AT + q * 0x1F000 + 64 + (x & 3 if r.random() < .9 else r.randrange(4)) for q in (0, 1)]
            few = r.choice((2, 2, 256))
            old = bytearray(r.choices(range(few), k=stride * h))
            new = bytearray(old)
            for _ in range(r.choice((0, 1, 5, 200, 4000))):
                q = r.randrange(len(new))
                new[q:q + 3] = r.randbytes(3)[:len(new) - q]
            if r.random() < .2:
                new = bytearray(r.choices(range(few), k=stride * h))
            what = f", {w} x {h} at {x}, {y}, a line of {stride}, {at[0] & 3} {at[1] & 3}, in {W} x {H}"
            if r.random() < .3:             # drawn past the film, and then vga_rect as for 0xB2928 and 0xB2982
                f = r.choice((0xB2928, 0xB2928, 0xB2982))
                b.put(bytes(old), at[1])
                if r.random() < .3:         # into the page where the picture comes, and nobody was told
                    b.put(r.randbytes(w), 0xA0000 + (y + r.randrange(h)) * W + x)
                past = r.random() < .3      # the same after something else than a film: there it may be this very picture
                poke("past_film", 255 * past, 1)
                if past:
                    for q in range(r.randrange(h + 1)):
                        b.put(bytes(old[q * stride:q * stride + w]), 0xA0000 + (y + q) * W + x)
                regs = [W, stride, w, h, at[1], 0xA0000 + y * W + x, r.getrandbits(32)]
                one, two = b.dos(f, regs), b.there(f"F_{f:x}", regs)
                shown(f"{f:x}{what}")
                poke("past_film", 0, 1)
                if one[4:7] != two[4:7]:
                    raise SystemExit(f"{f:x}{what}: {two}, not {one}")
            b.put(bytes(old), at[1])
            b.put(bytes(new), at[0])
            put32(b, 0xFBB40, 0xA0000 + y * W + x)
            regs = [r.getrandbits(32), stride, w, h, *at, r.getrandbits(32)]
            one, two = b.dos(0xB29C8, regs), b.there("F_b29c8", regs)
            what = "0xB29C8" + what
            b.same(what)
            if one[0] != two[0] or one[4:7] != two[4:7]:
                raise SystemExit(f"{what}: {two}, not {one}")
            shown(what)
            straight += not (at[0] ^ x | at[1] ^ x | stride) & 3
    poke("big", 0, 1)
    if n > 50 and not n < straight < 2 * n:
        raise SystemExit("not both ways were tried")


def copies(b, r, n):
    """0xB2928 from one canvas to another one, or within one"""
    for k in range(n):
        w, h = r.choice((320, 320, r.randrange(1, 330), 4 * r.randrange(1, 80))), r.choice((1, 2, r.randrange(1, 200)))
        lines = [r.choice((w, w, 320, w + r.randrange(100))) for _ in range(2)]
        a = AT + r.randrange(8)
        to = r.choice((a + 0x20000, a + r.randrange(0x20000), a + r.randrange(0x1000)))
        if r.random() < .5:
            a, to = to, a
        b.put(r.randbytes(SIZE))
        regs = [*lines, w, h, a, to, r.getrandbits(32)]
        x, y = b.dos(0xB2928, regs), b.there("F_b2928", regs)
        what = f"copy {k}: {w} x {h}, lines of {lines}, {a:x} to {to:x}"
        b.same(what)
        left = lambda m, at: C.string_at(C.addressof(m) + at, 8)
        if x[1] != y[1] or x[4:7] != y[4:7] or left(b.l.mem, 0xD32D4 + SHIFT) != left(b.host, TOP - 0xD32D4 - SHIFT - 8)[::-1]:
            raise SystemExit(f"{what}: {y}, not {x}")


def block(r):
    """A block of a stream's picture, at random: its kind and what follows"""
    kind, far = r.random(), struct.pack("<h", r.choice((0, 8, r.randrange(-6400, 6400))))
    if kind < .2:
        return b"\xfe\x7f"
    if kind < .3:
        return b"\xfd\x7f" + far
    if kind < .4:
        return b"\xff\x7f" + far + bytes(r.choice((0, 255, 0xB3, r.randrange(256))) for _ in range(8))
    o, left, long = bytearray(far), 64, r.choice((3, 9, 64))
    while left:
        n, how = r.randrange(0, min(long, left) + 1) & 63, r.randrange(4)
        left -= n
        if how == 0:
            o += bytes((2 * n,)) + r.randbytes(n)
        elif how == 1:
            o += bytes((1, n, r.randrange(256)))
        elif how == 2 or not n:             # 1 and no pixels would be the kind above
            o += bytes((4 * n + 3,))
        else:
            o += bytes((4 * n + 1,))
    return bytes(o)


def streams(b, r, n):
    """0x89600: a stream's picture, made of the one before"""
    for k in range(n):
        had, now, size = AT + 0x3000, AT + 0x3000 + 64000 + 0x3000, 2 * (64000 + 0x3000) + 0x3000
        b.put(r.randbytes(size))
        if r.random() < .5:                 # as it is in a film
            b.put(C.string_at(C.addressof(b.l.mem) + had, 64000), now)
        text = b"".join(block(r) for _ in range(1000))
        b.put(text, AT + size)
        regs = [had, now, r.getrandbits(32), AT + size, *(r.getrandbits(32) for _ in range(3))]
        x, y = b.dos(0x89600, regs), b.there("F_89600", regs)
        b.same(f"stream's picture {k}", size + len(text))
        if x != y[:7]:
            raise SystemExit(f"stream's picture {k}: {y}, not {x}")


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    b = Both()
    only = sys.argv[3:]
    for f, k in ((colours, n), (moves, n // 4), (mirrors, n), (effects, n // 10), (pictures, n), (heaps, n), (fills, n // 4), (texts, n), (boxes, n // 4), (sizes, n // 4), (mice, n), (palettes, n), (screens, n // 20), (copies, n // 4), (streams, n // 20)):
        if only and f.__name__ not in only:
            continue
        f(b, random.Random(seed), k)
        print(f"{f.__doc__.split(chr(10))[0]}: {k} at random, no difference", flush=True)


if __name__ == "__main__":
    main()
