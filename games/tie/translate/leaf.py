"""The Falcon's hand-written functions (rt/falcon) against the original, with random input.

    python translate/leaf.py [rounds] [seed]

Each runs alone on the 68000 core of the lockstep, the function it stands for on the reference PC, from the same
memory and registers.  The result, all memory and the registers that the caller keeps have to be the same.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import random
import re
import sys

import build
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


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    b = Both()
    for f in (colours, moves, mirrors):
        f(b, random.Random(seed), n if f != moves else n // 4)
        print(f"{f.__doc__.split(chr(10))[0]}: {n if f != moves else n // 4} at random, no difference", flush=True)


if __name__ == "__main__":
    main()
