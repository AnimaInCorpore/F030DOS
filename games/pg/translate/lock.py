"""Run PANZER.EXE and its translation side by side and stop where they differ.

    python translate/lock.py [route]            a route of translate/route.py; all of them without one

Musashi (the 68030) is expected in build/pc/musashi, as games/uw2 has it.  Target artefact: no DOS counterpart.
"""
import bisect
import ctypes as C
import pickle
import re
import struct
import subprocess
import sys

import build
import emit
import image
import pcrun
from build import MEMTOP, ORG, OUT, TOP
from pcrun import HERE, PC, SP

MUS = pcrun.OUT / "musashi"
MAIN = 0x12A82
GROUND = 0x11448
GROUND_BYTES = 640 * 480 + 8       # ground.s: GR_BYTES + GR_SPARE
DLL = pcrun.OUT / "lock.dll"


def newer(a, *b):
    return not a.exists() or a.stat().st_mtime < max(x.stat().st_mtime for x in b)


def library():
    made = OUT / "pg.bin"
    if newer(made, HERE / "rt/rt.s", HERE / "rt/shapes.s", HERE / "rt/plan.s", HERE / "rt/ground.s", HERE / "rt/panes.s", *(HERE / f"{x}.py" for x in build.SOURCES)):
        build.build()
    src = [HERE / "pc/cpu.c", HERE / "pc/hw.c", HERE / "pc/lock.c"]
    objs = []
    for s in (MUS / x for x in ("m68kcpu.c", "m68kops.c", "softfloat/softfloat.c")):
        o = pcrun.OUT / (s.stem + ".o")
        if newer(o, s, MUS / "m68kconf.h"):
            pcrun.compile_(o, [s], ["-w", "-I", str(MUS), "-c", "-Dexit=lock_exit"])
        objs.append(o)
    if newer(DLL, *src, *objs, HERE / "pc/pc.h"):
        pcrun.compile_(DLL, src + objs, ["-shared", "-static-libgcc", "-I", str(MUS)])
    return C.CDLL(str(DLL))


class Differ(Exception):
    pass


class Over(Exception):
    """The program came to its end."""


class Lock(PC):
    def __init__(self, name="lock", fine=frozenset(), **k):
        """fine: functions in which every block is an event; True for all.  sound=True: with the shipped SOUND.CFG, and the
        map's ground is kept (rt/ground.s); without, its translation is compared event by event."""
        self.fine = fine
        self.ground = bool(k.get("sound"))
        L = library()
        C.c_uint32.in_dll(L, "memtop").value = MEMTOP
        super().__init__(name, lib=L, **k)
        self.bin = (OUT / "pg.bin").read_bytes()
        self.info = pickle.load(open(OUT / "pg.pick", "rb"))
        self.host = (C.c_uint8 * 0x1000000).in_dll(L, "host")
        L.lock_run.argtypes = [C.c_uint64]
        for n, v in (("plo", ORG), ("phi", struct.unpack_from(">I", self.bin, 4)[0]), ("vhi", ORG - 8 + len(self.bin)), ("TOP", TOP), ("memtop_l", MEMTOP), ("stack_hi", image.STACK + 16)):
            C.c_uint32.in_dll(L, n).value = v
        for n in ("events", "tcount", "compared", "nests", "nest_events", "ticked"):
            setattr(self, n, C.c_uint64.in_dll(L, n))
        self.trail_ = (C.c_uint32 * 256).in_dll(L, "trail")
        self.ntrail = C.c_uint32.in_dll(L, "ntrail")
        self.ticks = C.c_uint32.in_dll(L, "tick_count")
        self.tick_every = C.c_uint32.in_dll(L, "tick_every")
        self.divisor = C.c_uint32.in_dll(L, "divisor")

    def mark(self):
        """The events' places on both sides."""
        L = self.lib
        xk, xl, xn = (C.c_uint8 * 0x80000).in_dll(L, "xkind"), (C.c_uint8 * 0x80000).in_dll(L, "xlen"), (C.c_uint32 * 0x80000).in_dll(L, "xneed")
        tk, ta = (C.c_uint8 * 0x800000).in_dll(L, "tkind"), (C.c_uint32 * 0x800000).in_dll(L, "taddr")
        own, host = (C.c_uint8 * 0x80000).in_dll(L, "own"), (C.c_uint32 * 0x80000).in_dll(L, "host_of")
        no = (C.c_uint8 * pcrun.MEMSIZE).in_dll(L, "nocmp")
        for x in (xk, xl, xn, tk, ta, own, host, no):
            C.memset(x, 0, C.sizeof(x))
        n, m = len(self.info["events"]), len(self.info["pointed"])
        evtab = struct.unpack_from(">I", self.bin, 0)[0] - (ORG - 8)
        self.label = {}
        for h, (l, v, k, size, need) in zip(struct.unpack_from(f">{n}I", self.bin, evtab), self.info["events"]):
            tk[h >> 1], ta[h >> 1] = k, v
            xk[v], xl[v], xn[v] = k, size, need
            self.brk[v] = 1
            self.label[v] = host[v] = h
        for v in self.info["own"]:
            own[v] = 1
        for a in build.stamped(self.info):
            no[a] = 1
        for h, (v, need) in zip(struct.unpack_from(f">{len(self.info['places'])}I", self.bin, evtab + 4 * (n + m)), self.info["places"]):
            if self.fine is True or self.fine & set(self.info["owner"][v]):
                tk[h >> 1], ta[h >> 1], xk[v], xn[v] = 3, v, 3, need
                self.brk[v] = 1
        self.points = dict(zip(self.info["pointed"], struct.unpack_from(f">{m}I", self.bin, evtab + 4 * n)))

    def start(self):
        """The reference alone to main(); from there on both."""
        assert self.until(MAIN) == MAIN
        self.mark()
        self.lib.lock_start(self.label[MAIN], TOP - emit.A3L)
        C.memmove(C.addressof(self.host) + ORG - 8, self.bin, len(self.bin))
        for a, x in build.jumps(self.bin, self.info):
            C.memmove(C.addressof(self.host) + a, x, len(x))
        if self.ground:
            self.keep_ground()

    def keep_ground(self):
        """Memory for the picture, at the end of what the translation has, and no event in the function that uses it."""
        vhi = ORG - 8 + len(self.bin)
        C.memmove(C.addressof(self.host) + struct.unpack_from(">I", self.bin, 4)[0] + 4, struct.pack(">I", vhi - GROUND_BYTES & ~3), 4)
        (C.c_uint8 * 0x80000).in_dll(self.lib, "whole")[GROUND] = 1

    def lerr(self):
        return C.string_at(C.addressof((C.c_char * 1024).in_dll(self.lib, "lerr"))).decode("latin-1")

    def go(self, n):
        if self.lib.lock_run(n) < 0:
            raise (Over if self.lerr().startswith("the program ended") else Differ)(self.lerr())

    # time is the timer's interrupts, a hundred a second; with music 120
    def wait(self, ms):
        while ms > 0:
            t = self.ticks.value
            self.go(200)
            ms -= (self.ticks.value - t) * self.divisor.value / 1193.182

    # ---- where it went wrong
    def trail(self, n=12):
        k = self.ntrail.value
        return [self.trail_[(k - j) & 255] for j in range(min(n, k), 0, -1)]

    def host4(self, a):
        return int.from_bytes(bytes(self.host[a:a + 4]), "big")

    def source(self):
        """Address -> line of the translation's source."""
        if not hasattr(self, "_src"):
            self._src = []
            for l in open(OUT / "pg.lst", errors="replace"):
                m = re.match(r"[0-9A-F]+:([0-9A-F]{8}) \S+\s+(\d+): (.*)", l)
                if m:
                    self._src.append((int(m[1], 16), int(m[2]), m[3]))
        return self._src

    def report(self, n=24):
        """The last instructions of the translation, and the function."""
        s = self.source()
        at = [x[0] for x in s]
        P, k = (C.c_uint32 * 65536).in_dll(self.lib, "pcs"), C.c_uint16.in_dll(self.lib, "npcs").value
        out = []
        for j in range(n, 0, -1):
            pc = P[(k - j) & 0xFFFF]
            i = bisect.bisect_right(at, pc) - 1
            out.append(f"  {pc:x}  {s[i][2] if i >= 0 else '?'}")
        if "rt_bad" in out[-3]:
            sp = self.lib.t_reg(15)
            v = self.host4(self.host4(sp))
            out.append(f"  NOT TRANSLATED: {v:x} {self.info['bad'].get(v)}")
        regs = " ".join(f"{x}{j}={self.lib.t_reg(8 * q + j) & 0xFFFFFFFF:x}" for q, x in enumerate("da") for j in range(8))
        return "\n".join([f"event {self.events.value}, trail {' '.join(f'{x:x}' for x in self.trail())}", *out, regs,
                          "reference " + " ".join(f"{n}={v:x}" for n, v in zip("eax ecx edx ebx esp ebp esi edi".split(), self.R.r)) + f" at {self.lib.pc_at():x}"])


if __name__ == "__main__":
    import time

    import route
    args = sys.argv[1:]                 # -s: with sound; -f name,name: every block of these functions; -f all
    fine = frozenset()
    sound = args[:1] == ["-s"]
    args = args[sound:]
    if args[:1] == ["-f"]:
        fine = True if args[1] == "all" else frozenset(int(x, 16) for x in args[1].split(","))
        args = args[2:]
    names = args or list(route.ROUTES)
    ok = True
    for n in names:
        p = Lock(f"lock-{n}{'-s' * sound}", fine, sound=sound)
        p.tick_every.value = 100
        p.start()
        t = time.time()
        try:
            route.ROUTES[n](p, lambda k: p.png(pcrun.OUT / f"lock-{n}-{k}.png"))
            r = "no difference"
        except Over as e:
            r = f"no difference, {e}"
        except Differ as e:
            r = f"DIFFER: {e}\n{p.report()}"
            p.png(pcrun.OUT / f"lock-{n}-end.png")
            ok = False
        (OUT / "cov").mkdir(exist_ok=True)
        c = n + "-s" * sound
        (OUT / f"cov/{c}").write_bytes(bytes(p.cov))
        (OUT / f"cov/{c}.events").write_bytes(bytes((C.c_uint32 * 0x80000).in_dll(p.lib, "ecount")))
        print(f"{n}: {r}\n  {p.events.value} events, {p.R.count / 1e6:.0f} million instructions, {p.tcount.value / 1e6:.0f} of the 68030, {p.compared.value / 1e6:.1f} million bytes compared, stack to {C.c_uint32.in_dll(p.lib, 'stack_lo').value:x}, {p.ticks.value} ticks, {p.nests.value} calls from interrupts with {p.nest_events.value} events, {time.time() - t:.0f} s")
    sys.exit(not ok)
