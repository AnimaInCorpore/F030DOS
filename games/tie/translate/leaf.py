"""The Falcon's hand-written functions (rt/falcon) against the original, with random input.

    python translate/leaf.py [rounds] [seed]

Each runs alone on the 68000 core of the lockstep, the function it stands for on the reference PC, from the same
memory and registers.  The result, all memory and the registers that the caller keeps have to be the same.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import random
import re
import struct
import sys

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
        self.l = lock.Lock("leaf", falcon.ARGS, made=falcon.OUT / f"{self.name}.bin", base=base)
        self.L = self.l.lib
        self.L.lock_call.argtypes = [C.c_uint32, C.c_uint64]
        self.L.t_set.argtypes = [C.c_int, C.c_uint32]
        self.L.t_reg.restype = C.c_uint32
        self.at = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (\w+)\s*$", (falcon.OUT / f"{self.name}.lst").read_text(encoding="latin-1"), re.M)}
        self.L.lock_start(self.at["F_4c168"], self.l.a4, 0x1300000)
        self.host = self.l.host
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
    b.l.R.sb[0], b.l.R.s[0] = b.l.R.sb[3], b.l.R.s[3]           # es, as the program has it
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


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    b = Both()
    for f, k in ((colours, n), (moves, n // 4), (mirrors, n), (effects, n // 10)):
        f(b, random.Random(seed), k)
        print(f"{f.__doc__.split(chr(10))[0]}: {k} at random, no difference", flush=True)


if __name__ == "__main__":
    main()
