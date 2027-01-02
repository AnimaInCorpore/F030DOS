"""Run Z_TIE__.EXE and its translation side by side and stop where they differ.

    python translate/lock.py [events] [every] [arguments] [lines]    the opening, with a picture every so many events

Target artefact: no DOS counterpart.
"""
import bisect
import ctypes as C
import re
import struct
import subprocess
import sys
import time

import build
import drivers
import pcrun
from build import HEAD, ORG, TOP
from pcrun import CODED, HERE, OUT, PC, ROOT, SHIFT

MUS = ROOT.parent / "uw2/build/pc/musashi"      # Karl Stenerud's 68000 core, see work/README.md
MAIN = 0x10010
NAMES = ("eax", "ebx", "ecx", "edx", "esi", "edi", "ebp")


def core():
    """The 68000 core's object files."""
    import os
    import shutil
    from pathlib import Path
    gcc = shutil.which("gcc") or "C:/msys64/ucrt64/bin/gcc.exe"
    env = dict(os.environ, PATH=str(Path(gcc).parent) + os.pathsep + os.environ["PATH"])
    objs = []
    for s in (MUS / x for x in ("m68kcpu.c", "m68kops.c", "softfloat/softfloat.c")):
        o = OUT / (s.stem + ".o")
        if not o.exists() or o.stat().st_mtime < max(s.stat().st_mtime, (MUS / "m68kconf.h").stat().st_mtime):
            subprocess.run([gcc, "-O2", "-fno-strict-aliasing", "-w", "-I", str(MUS), "-c", "-o", str(o), str(s)], check=True, env=env)
        objs.append(o)
    return objs


def library():
    return pcrun.compiled(OUT / "lock.dll", [HERE / f"pc/{x}.c" for x in ("cpu", "hw", "lock")] + core(), ["-I", str(MUS)])


def built():
    """The lockstep's assembly, made anew if a source has changed."""
    f = build.OUT / "tie.bin"
    if not f.exists() or f.stat().st_mtime < max(s.stat().st_mtime for s in (*HERE.glob("rt/*.s"), *(HERE / f"{x}.py" for x in build.SOURCES))):
        build.build()
    return f


class Ended(Exception):
    """The program has come to its end."""


class Lock(PC):
    def __init__(self, name="lock", args="/trebla /320", made=None, base=ORG - HEAD, **k):
        """made: another assembly than the lockstep's, and the address of its first byte (falcon.py)."""
        made = made or built()
        b = self.bin = made.read_bytes()
        evtab, ptrtab, last, self.a4 = struct.unpack_from(">4I", b, 0)

        def table(p):
            p -= base
            while True:
                x = struct.unpack_from(">2I", b, p)
                p += 8
                if not x[0]:
                    return
                yield x
        ptrs = list(table(ptrtab))

        def patch(mem):                         # pointers to functions are the 68030's on both sides
            for s, h in ptrs:
                if s < drivers.FM:
                    struct.pack_into("<I", mem, s, h)
        super().__init__(name, args, lib=library(), patch=patch, **k)
        L = self.lib
        L.lock_run.argtypes = [C.c_uint64]
        L.lock_until.argtypes = [C.c_uint32, C.c_uint64]
        self.host = (C.c_uint8 * 0x1400000).in_dll(L, "host")
        C.memset(self.host, 0, len(self.host))
        C.memmove(C.addressof(self.host) + base, b, len(b))
        for n, v in (("plo", base + HEAD), ("phi", last), ("out_calls", 1)):
            C.c_uint32.in_dll(L, n).value = v
        xk = (C.c_uint8 * CODED).in_dll(L, "xkind")
        tk = (C.c_uint8 * 0xA00000).in_dll(L, "tkind")
        ta = (C.c_uint32 * 0xA00000).in_dll(L, "taddr")
        for q in (xk, tk, ta):
            C.memset(q, 0, C.sizeof(q))
        self.label = {}
        for h, x in table(evtab):
            a, k = (x & 0xFFFFFF) + SHIFT, x >> 24
            xk[a], tk[h >> 1], ta[h >> 1] = k, k, a
            self.brk[a] = 1
            self.label[a - SHIFT] = h
        L.lock_pointers()
        # the sound drivers' pointers can be patched once the game has loaded them: lock.c, loaded()
        D = (C.c_uint32 * 2 * 1024).in_dll(L, "drvptr")
        late = [(s, h) for s, h in ptrs if s >= drivers.FM]
        for k, (s, h) in enumerate(late):
            D[k][0], D[k][1] = s + SHIFT, h
        C.c_uint32.in_dll(L, "ndrvptr").value = len(late)
        ranges = (C.c_uint32 * 2 * 2).in_dll(L, "drv")
        M = (C.c_uint32 * 3 * 2).in_dll(L, "module")
        for k, (at, size, _b, _f) in enumerate(drivers.load().values()):
            ranges[k][0], ranges[k][1] = (x + SHIFT for x in drivers.CODE[k])
            M[k][0], M[k][1], M[k][2] = at + SHIFT, at + SHIFT + size, self.label.get(at, 0)
        C.c_uint32.in_dll(L, "etick").value = self.label.get(drivers.TICK, 0)
        self.events = C.c_uint64.in_dll(L, "events")
        self.brkmask = C.c_int.in_dll(L, "brkmask")
        self.trail_ = (C.c_uint32 * 256).in_dll(L, "trail")
        self.ntrail = C.c_uint32.in_dll(L, "ntrail")
        self.map = None

    def start(self):
        """The reference alone up to main()."""
        self.brkmask.value = 128
        if self.until(MAIN) != MAIN:
            raise SystemExit("the reference does not reach main()")
        self.lib.lock_start(self.label[MAIN], self.a4, 0x1300000)
        # The Falcon has other things where the PC's code lies: nothing may read it there.
        C.memset(C.addressof(self.host) + TOP - 0x1C0000, 0xCB, 0xB0000)

    def lerr(self):
        return C.string_at(C.addressof((C.c_char * 1024).in_dll(self.lib, "lerr"))).decode()

    def error(self):
        return super().error() or self.lerr()

    def check(self, r):
        if r < 0:
            if "to 10ffffc " in self.lerr() and "comes to 18b4b3" in self.lerr():
                raise Ended                     # main() has returned on both sides
            print("event", self.events.value, self.lerr())
            self.where_all()
            print(*self.way(int(sys.argv[4]) if len(sys.argv) > 4 else 40), sep="\n")
            raise SystemExit(1)
        return r

    def go(self, n):
        return self.check(self.lib.lock_run(n))

    def to(self, at, limit=10**7):
        return self.check(self.lib.lock_until(at + SHIFT, limit))

    def press(self, scan, hold=2000, after=0):
        for s in (scan, scan | 0x80):
            assert self.lib.lock_key(s) == 1, self.lerr()
            self.go(hold)
        self.go(after)

    def trail(self, n=16):
        e = self.ntrail.value
        return [self.trail_[(e - k) & 255] - SHIFT for k in range(min(n, e), 0, -1)]

    def listing(self):
        """(address, line) of the assembler's listing; the program's own instructions are comments in it."""
        if self.map is None:
            self.map, at, note = [], 0, []
            for l in open(build.OUT / "tie.lst", encoding="latin-1"):
                m = re.match(r"^\d\d:([0-9A-F]{8}) [0-9A-F]+\s+\d+: ?(.*)$", l)
                if m:
                    at = int(m.group(1), 16)
                    self.map += [(at, n) for n in note] + [(at, "      " + m.group(2).strip())]
                    note = []
                else:
                    m = re.match(r"^\s+\d+: \s*(;.*|\S+:)$", l)
                    if m:
                        note.append(m.group(1))
            self.keys = [a for a, _ in self.map]
        return self.map

    def way(self, n=60):
        """The program's instructions the translation went through last."""
        self.listing()
        q, k = (C.c_uint32 * 65536).in_dll(self.lib, "pcs"), C.c_uint16.in_dll(self.lib, "npcs").value
        o = []
        for j in range(max(1, 65536 - n), 65536):
            pc = q[(k + j) & 65535]
            i = bisect.bisect_left(self.keys, pc)
            while i < len(self.keys) and self.keys[i] == pc:
                o.append(f"{pc:x} {self.map[i][1]}")
                i += 1
        return o

    def where_all(self):
        R = self.R
        print(" reference at", hex(R.ip - SHIFT), " ".join(f"{n}={R.r[k]:x}" for n, k in zip(NAMES, (0, 3, 1, 2, 6, 7, 5))), f"esp={R.r[4]:x}")
        print(" translation ", hex(self.lib.t_reg(16)), " ".join(f"{n}={self.lib.t_reg(k) & 0xFFFFFFFF:x}" for k, n in enumerate(NAMES)), f"esp={TOP - 4 - (self.lib.t_reg(14) & 0xFFFFFFFF):x}")
        print(" way:", " ".join(f"{a:x}" for a in self.trail()))


if __name__ == "__main__":
    n, every = (int(sys.argv[k]) if len(sys.argv) > k else d for k, d in ((1, 100000), (2, 0)))
    L = Lock(args=sys.argv[3] if len(sys.argv) > 3 else "/trebla /320")
    L.start()
    t = time.time()
    k = 0
    while k < n:
        L.go(every or n)
        k += every or n
        L.png(OUT / f"lock{k // (every or n):03d}.png")
        print(k, "events,", round(time.time() - t, 1), "s, at", f"{L.R.ip - SHIFT:x}", flush=True)
