"""Run UW2.EXE and its translation side by side and stop where they differ.

    python translate/lock.py [events] [script]

Target artefact: no DOS counterpart.
"""
import bisect
import ctypes as C
import pickle
import re
import struct
import subprocess
import sys
from pathlib import Path

import build
import pcrun
from build import DG, EMSTOP, GTOP, HEAD, ORG, OUT, VMAP, VRAM
from emit import UNSET
from image import LOAD, Image
from pcrun import AX, BP, CS, HERE, PC, SP, SS

MUS = pcrun.OUT / "musashi"
MAIN = 0x88940
DLL = pcrun.OUT / "lock.dll"


def library():
    """The harness as a DLL; and what it tests, if a source is newer than it."""
    made = OUT / "uw2.bin"
    if not made.exists() or made.stat().st_mtime < max(f.stat().st_mtime for f in (*HERE.glob("rt/*.s"), *(HERE / f"{x}.py" for x in build.SOURCES))):
        build.build()
    src = [HERE / "pc/cpu.c", HERE / "pc/hw.c", HERE / "pc/lock.c"]
    core = [MUS / x for x in ("m68kcpu.c", "m68kops.c", "softfloat/softfloat.c")]
    objs = []
    for s in core:
        o = pcrun.OUT / (s.stem + ".o")
        if not o.exists() or o.stat().st_mtime < max(s.stat().st_mtime, (MUS / "m68kconf.h").stat().st_mtime):
            subprocess.run(["gcc", "-O2", "-fno-strict-aliasing", "-w", "-I", str(MUS), "-c", "-o", str(o), str(s)], check=True)
        objs.append(o)
    if not DLL.exists() or any(s.stat().st_mtime > DLL.stat().st_mtime for s in src + objs + [HERE / "pc/pc.h"]):
        subprocess.run(["gcc", "-O2", "-fno-strict-aliasing", "-Wall", "-Wno-unused", "-shared", "-static-libgcc", "-I", str(MUS), "-o", str(DLL)]
                       + [str(s) for s in src + objs] + ["-lm"], check=True)
    return C.CDLL(str(DLL))


# linear addresses that may differ: unit 1's note how a function was entered (see patches.py),
# where 0x3E49 keeps SS and SP
# and what 0xDCE5 and 0xE570 note for themselves while they draw a line or a column: they set it
# before they use it, and nothing else reads it (rt/spans.s leaves most of it out)
IGNORE = [0x105EA, 0x105EB, *range(0x110F4, 0x110F8),
          *(0x5FDE0 + o for o in (*range(0xCCA0, 0xCCC4), *range(0xCF00, 0xCF10), *range(0xCF14, 0xCF18), *range(0xCF1C, 0xCF2E)))]


class Over(Exception):
    """Both came to the end of main()."""


class Stopped(Exception):
    """The original itself cannot go on: a division by nothing, or its stack has grown into its data."""


class Lock(PC):
    def __init__(self, name="lock", image="uw2", **k):
        real = pcrun.library
        pcrun.library = library
        super().__init__(name, **k)
        pcrun.library = real
        L = self.lib
        self.bin = (OUT / f"{image}.bin").read_bytes()
        self.info = pickle.load(open(OUT / f"{image}.pick", "rb"))
        self.lst = OUT / f"{image}.lst"
        self.host = (C.c_uint8 * 0x1400000).in_dll(L, "host")
        L.lock_run.argtypes = [C.c_uint64]
        evtab, ges, gds, emsd, last, zdiv, vstate, vplane, vlatch, gebp, ggs, ggsb, ring = struct.unpack_from(">13I", self.bin, 0)
        base = ORG - HEAD
        C.memset(self.host, 0, len(self.host))
        C.memmove(C.addressof(self.host) + 0x14, struct.pack(">I", zdiv), 4)      # exception 5: division by zero
        C.memmove(C.addressof(self.host) + base, self.bin, len(self.bin))
        for n, v in (("plo", ORG), ("phi", ORG + len(self.bin)), ("GTOP", GTOP), ("EMSTOP", EMSTOP), ("EMSD", emsd), ("VARES", ges), ("VARDS", gds),
                     ("VSTATE", vstate), ("VPLANE", vplane), ("VLATCH", vlatch), ("VEBP", gebp), ("VGS", ggs), ("VGSB", ggsb), ("VRAM", VRAM), ("HOSTVMAP", VMAP), ("OPLRING", ring)):
            C.c_uint32.in_dll(L, n).value = v
        xk = (C.c_uint8 * 0x100000).in_dll(L, "xkind")
        tk = (C.c_uint8 * 0xA00000).in_dll(L, "tkind")
        ta = (C.c_uint32 * 0xA00000).in_dll(L, "taddr")
        C.memset(xk, 0, len(xk)); C.memset(tk, 0, len(tk)); C.memset(ta, 0, 4 * len(ta))
        self.label = {}
        p = evtab - base
        while True:
            h, x = struct.unpack_from(">2I", self.bin, p)
            p += 8
            if not h:
                break
            a, k = x & 0xFFFFFF, x >> 24
            xk[a] = k & 15
            tk[h >> 1] = k
            ta[h >> 1] = a
            self.brk[a] = 1
            self.label[a] = h
        own = (C.c_uint8 * 0x100000).in_dll(L, "own")
        C.memset(own, 0, 0x100000)
        for a in self.info["own"]:
            own[a] = 1
        self.events = C.c_uint64.in_dll(L, "events")
        self.brkmask = C.c_int.in_dll(L, "brkmask")
        self.trail_ = (C.c_uint32 * 256).in_dll(L, "trail")
        self.ntrail = C.c_uint32.in_dll(L, "ntrail")
        self.map = self.image = None
        fix = (C.c_int32 * 192).in_dll(L, "unsetfix")
        self.fixed = [(a, k, v) for a, x in UNSET.items() for k, v in x]
        fix[:3 * len(self.fixed)] = [q for x in self.fixed for q in x]
        C.c_uint32.in_dll(L, "nunsetfix").value = len(self.fixed)
        ign = (C.c_uint8 * 0x110000).in_dll(L, "ignore")
        for a in IGNORE:
            ign[a] = 1
        for a in self.info["ignore"]:       # where the program keeps SS and SP while it uses another stack
            ign[a] = ign[a + 1] = 1
        ess, eds = ((C.c_uint16 * 0x100000).in_dll(L, n) for n in ("expss", "expds"))
        for a, v in self.info["stack"].items():
            ess[a] = v
        for a, v in self.info["data"].items():
            eds[a] = v

    def start(self):
        self.brkmask.value = 2
        self.brk[MAIN] |= 2
        s = self.run()
        assert s == 1, s
        self.brk[MAIN] &= ~2
        sp, ss = self.R.r[SP] & 0xFFFF, self.R.s[SS]
        assert ss == DG, hex(ss)
        k = GTOP - DG * 16
        C.c_uint32.in_dll(self.lib, "stack_hi").value = DG * 16 + sp + 0x40
        self.lib.lock_start(self.label[MAIN], k - 0x7FFF, k + 1 - (sp + 4), 0xF000)      # the callee steps over the return address

    def error(self):
        return super().error() or C.string_at(C.addressof((C.c_char * 1024).in_dll(self.lib, "lerr"))).decode()

    def lerr(self):
        return C.string_at(C.addressof((C.c_char * 1024).in_dll(self.lib, "lerr"))).decode()

    def go(self, n):
        r = self.lib.lock_run(n)
        self.check(r)

    def check(self, r):
        if r == 2:
            raise Over
        if r < 0:
            if "DOS" in self.lerr():
                raise Stopped(self.lerr())
            self.report()
            raise SystemExit(1)

    def until(self, at, limit=1000000):
        r = self.lib.lock_until(at, C.c_uint64(limit))
        self.check(r)
        return r

    def poke(self, off, v, n=2, seg=DG):
        """Change memory on both sides."""
        for k in range(n):
            a = seg * 16 + off + k
            self.mem[a] = self.host[GTOP - a] = v >> 8 * k & 255

    def begin(self, at, *words):
        """Both call the far function at a file offset, and go on afterwards from where they are."""
        cs, ip = self.far(at)
        if self.lib.lock_call(cs, ip, self.label[at], (C.c_uint16 * max(1, len(words)))(*(w & 0xFFFF for w in words)), len(words)) < 0:
            self.report()
            raise SystemExit(1)

    @property
    def calling(self):
        return C.c_int.in_dll(self.lib, "calling").value

    def call(self, at, *words, limit=3000):
        """The same, to its end.  Returns AX."""
        self.begin(at, *words)
        while self.calling:
            limit -= 1
            assert limit, f"{at:x} does not come back"
            self.go(1000)
        return C.c_int.in_dll(self.lib, "call_ax").value

    @property
    def dx(self):
        """What the last call left in DX."""
        return C.c_int.in_dll(self.lib, "call_dx")

    def far(self, at):
        """CS:IP of a far function; an overlay's is its stub, which loads it."""
        if self.image is None:
            self.image = Image()
        u = self.image.unit_of(at)
        return u.seg + LOAD, next(o for o, t in u.stubs.items() if t == at) if u.overlay else at - u.base

    def press(self, scan, hold=3000, after=20000):
        self.down(scan)
        self.go(hold)
        self.up(scan)
        self.go(after)

    def down(self, scan):
        assert self.lib.lock_key(scan) == 1, self.lerr()

    def up(self, scan):
        self.down(scan | 0x80)

    def unread(self):
        """Instructions that read a local variable nobody had set."""
        u = (C.c_uint32 * 0x100000).in_dll(self.lib, "unread")
        print(" unset locals read at", " ".join(f"{a:x}:{u[a]}" for a in self.info["own"] if u[a]))
        u = (C.c_uint32 * 0x100000).in_dll(self.lib, "ems_odd")
        print(" pages out of order at", " ".join(f"{a:x}:{u[a]}" for a in self.info["own"] if u[a]))

    def trail(self, n=12):
        e = self.ntrail.value
        return [self.trail_[(e - k) & 255] for k in range(min(n, e), 0, -1)]

    def where(self, pc):
        """Source lines around a 68030 address, from the assembler's listing."""
        if self.map is None:
            self.map = []
            for l in open(self.lst, encoding="latin-1"):
                j = l.find(": ; ")
                if j > 0:
                    self.map.append((self.map[-1][0] if self.map else 0, "    " + l[j + 2:].rstrip()))
                    continue
                m = re.match(r"^(?:F?\d+:)?([0-9A-F]{8}) ([0-9A-F ]+?)\s+\s*(\d+): ?(.*)$", l) or re.match(r"^\s*(?:F\d+:\d+)?\s*\d*\s*S\d+:([0-9A-F]{8}):?\s+([0-9A-F ]*)\s*(.*)$", l)
                if m:
                    self.map.append((int(m.group(1), 16), l.rstrip()[:140]))
            self.keys = [a for a, _ in self.map]
        k = bisect.bisect_right(self.keys, pc)
        return [l for _, l in self.map[max(0, k - 24):k + 5]]

    def way(self, n=60):
        """The program's instructions the translation went through last."""
        self.where(0)
        q, k = (C.c_uint32 * 65536).in_dll(self.lib, "pcs"), C.c_uint16.in_dll(self.lib, "npcs").value
        o = []
        for j in range(65536):
            pc = q[(k + j) & 65535]
            i = bisect.bisect_left(self.keys, pc) - 1
            while i > 0 and not self.map[i][1].startswith("    ;"):
                i -= 1
            if ORG <= pc < ORG + len(self.bin) and (not o or o[-1] != self.map[i][1]):
                o.append(self.map[i][1])
        return o[-n:]

    def tb(self, i):
        """The translation's byte at a linear address."""
        return self.host[GTOP - i]

    def dump(self, i, n=48):
        i &= ~15
        for a in range(i - 16, i + n, 16):
            r, t = [self.mem[a + k] for k in range(16)], [self.tb(a + k) for k in range(16)]
            print(f"  {a:05x} ref", " ".join(f"{x:02x}" for x in r), " tra", " ".join("--" if x == y else f"{y:02x}" for x, y in zip(r, t)))

    def report(self):
        print(f"after {self.events.value} events, {self.ms():.0f} ms:", self.lerr())
        self.unread()
        print(" trail", " ".join(f"{a:x}" for a in self.trail()))
        ss, bp, o = self.R.s[SS], self.R.r[BP] & 0xFFFF, []
        for sp in range(self.R.r[SP] & 0xFFFF, self.R.r[SP] + 160 & 0xFFFF, 2):     # words that can be return addresses
            ip, cs = self.w(ss, sp), self.w(ss, sp + 2)
            for q in (cs * 16 + ip, self.R.s[CS] * 16 + ip):
                if q < 0x110000 and self.org[q] and self.org[q] - 1 in self.info["returns"]:
                    o.append(f"{self.org[q] - 1:x}")
                    break
        print(" the reference was called before", *o)
        q, k = (C.c_uint32 * 65536).in_dll(self.lib, "way"), C.c_uint16.in_dll(self.lib, "nway").value
        print(" its way", " ".join(f"{q[k - j & 65535]:x}" for j in range(80, 0, -1)))
        print(" way", " |".join(x.strip(" ;") for x in self.way()))
        m = re.search(r"^memory ([0-9a-f]+)", self.lerr())
        if m:
            self.dump(int(m.group(1), 16))
        print(" 68030", " ".join(f"{self.lib.t_reg(k) & 0xFFFFFFFF:x}" for k in range(16)), "ref", " ".join(f"{x & 0xFFFF:x}" for x in self.R.r), " ".join(f"{x:x}" for x in self.R.s))
        if "ran away" in self.lerr() or "address out" in self.lerr():
            q, n = (C.c_uint32 * 65536).in_dll(self.lib, "pcs"), C.c_uint16.in_dll(self.lib, "npcs").value
            last = [q[(n + k) & 65535] for k in range(65536)]
            k = max((k for k in range(65536) if ORG <= last[k] < ORG + len(self.bin)), default=0)      # the last inside the program
            print(" last", " ".join(f"{x:x}" for x in last[max(0, k - 40):k + 3]))
            print("\n".join(self.where(last[k])))
        m = re.search(r"pc ([0-9a-f]+)", self.lerr()) or re.search(r"at ([0-9a-f]+)$", self.lerr())
        if m:
            print("\n".join(self.where(int(m.group(1), 16))))


ESC, ENTER, SPACE, CURSOR_DOWN = 1, 0x1C, 0x39, 0x50


def newgame(pc, shot=lambda: None, skill=0):
    """From the start through the opening and the making of a character into the game."""
    pc.start()
    while not pc.cnt[0x994EC]:
        pc.press(ESC, 1000, 4000)
    pc.go(60000)
    shot()
    create(pc, shot, skill)


def create(pc, shot=lambda: None, skill=0):
    """From the main menu through the making of a character into the game."""
    for k in range(9):          # Create New Character, then the first answer to every question, but for the last skill
        for down in range(skill if k == 6 else 0):
            pc.press(CURSOR_DOWN)
        pc.press(ENTER)
        shot()
    for k in (0x1E, 0x2F, 0x1E, 0x14):
        pc.press(k, 1000, 3000)
    pc.press(ENTER)
    shot()
    pc.press(ENTER, 3000, 100000)
    shot()


if __name__ == "__main__":
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 100000
    pc = Lock()
    k = [0]

    def shot():
        pc.png(pcrun.OUT / f"lock{k[0]:02d}.png")
        k[0] += 1

    for f in pcrun.OUT.glob("lock[0-9]*.png"):
        f.unlink()
    newgame(pc, shot)
    print("in the game after", pc.events.value, "events,", round(pc.ms()), "ms", flush=True)
    pc.go(n)
    shot()
    print("agree for", pc.events.value, "events,", round(pc.ms()), "ms")
