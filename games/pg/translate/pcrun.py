"""Drive the reference PC (translate/pc) from Python.

    pc = PC("run1")                 a copy of the game in build/pc/run1/PG
    pc.run(n) / pc.until(v)         v is a vaddr, as in the port's sub_ names

`python translate/pcrun.py` runs the program from the start and shows what it
does.  Needs gcc.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

import image

ROOT = Path(__file__).resolve().parents[1]
HERE = Path(__file__).resolve().parent
OUT = ROOT / "build/pc"
GAME = ROOT / "game"
AX, CX, DX, BX, SP, BP, SI, DI = range(8)
MEMSIZE, VRAMSIZE = 0x1000000, 0x100000
GCC = os.environ.get("GCC") or shutil.which("gcc") or "C:/msys64/ucrt64/bin/gcc.exe"
W, H = 640, 480
# two device records without ports, device 0x71 (none, v 0x61e1b), "no music" (v 0x64ae7), no names;
# the hash is that of the file the DOS oracle's SOUND.EXE wrote (analysis/executable.md)
NOSOUND = ((b"\xff" * 8 + b"\x71\0") * 2 + b"\x08" + bytes(31) + b"\x04").ljust(59, b"\0")

SHIPPED = "7a16255e26f69d1b2356d83abe73cb7c1c48d5b2d9dc9adf464276da6d7382d6"


class Regs(C.Structure):
    _fields_ = [("r", C.c_uint32 * 8), ("base", C.c_uint32 * 6), ("s", C.c_uint16 * 6),
                ("cf", C.c_uint8), ("pf", C.c_uint8), ("af", C.c_uint8), ("zf", C.c_uint8), ("sf", C.c_uint8),
                ("of", C.c_uint8), ("df", C.c_uint8), ("intf", C.c_uint8), ("ip", C.c_uint32), ("at", C.c_uint32),
                ("count", C.c_uint64), ("stop", C.c_uint32), ("info", C.c_uint32)]


def compile_(out, sources, flags=()):
    """gcc finds its own libraries only with its folder in PATH."""
    env = dict(os.environ, PATH=str(Path(GCC).parent) + os.pathsep + os.environ["PATH"])
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([GCC, "-O2", "-fno-strict-aliasing", "-Wall", "-Wno-unused", "-Wno-parentheses", *flags, "-o", str(out)]
                   + [str(s) for s in sources], check=True, env=env)


def library():
    dll = OUT / "pc.dll"
    src = [HERE / "pc/cpu.c", HERE / "pc/hw.c"]
    if not dll.exists() or any(s.stat().st_mtime > dll.stat().st_mtime for s in src + [HERE / "pc/pc.h"]):
        compile_(dll, src, ["-shared", "-static-libgcc"])
    return C.CDLL(str(dll))


def folder(name, fresh=True, sound=False):
    """The player's game, copied so that saving cannot touch the originals.

    SOUND.CFG becomes what the game's SOUND.EXE writes for "No Sound" (NOSOUND), or with sound stays the shipped one:
    a Sound Blaster at 220h, IRQ 5, DMA 1, for music and effects."""
    c = OUT / name / "PG"
    if fresh or not c.exists():
        shutil.rmtree(c, ignore_errors=True)
        shutil.copytree(GAME, c)
        assert hashlib.sha256(NOSOUND).hexdigest() == "60fae4ac4bc69db0cc7d89bfd36fdffb2d74b318a189801126c8e6e6a1800f8c"
        assert hashlib.sha256((c / "EXE/SOUND.CFG").read_bytes()).hexdigest() == SHIPPED
        if not sound:
            (c / "EXE/SOUND.CFG").write_bytes(NOSOUND)
    return c.parent


class PC:
    def __init__(self, name="run", args="", fresh=True, ips=None, lib=None, sound=False):
        self.lib = L = lib or library()
        L.pc_event.argtypes = [C.c_uint64, C.c_int, C.c_int, C.c_int, C.c_int]
        L.pc_run.argtypes = [C.c_uint64]
        L.pc_run.restype = C.c_uint32
        self.R = Regs.in_dll(L, "R")
        self.mem = (C.c_uint8 * MEMSIZE).in_dll(L, "mem")
        self.brk = (C.c_uint8 * 0x80000).in_dll(L, "brk")
        self.cov = (C.c_uint8 * 0x80000).in_dll(L, "cov")
        self.cnt = (C.c_uint32 * 0x80000).in_dll(L, "cnt")
        self.vram = (C.c_uint8 * VRAMSIZE).in_dll(L, "vram")
        self.dac = (C.c_uint8 * 768).in_dll(L, "dac")
        self.logging = C.c_int.in_dll(L, "logging")
        self.ips = C.c_double.in_dll(L, "ips")
        if ips:
            self.ips.value = ips
        self.dir = folder(name, fresh, sound)
        code, data = bytes(image.OBJ[0]), bytes(image.OBJ[1])
        L.pc_load(str(self.dir).replace("\\", "/").encode(), code, len(code), data, len(data), image.VSIZE[1],
                  image.ENTRY, image.STACK, args.encode())

    def error(self):
        return C.string_at(C.addressof((C.c_char * 256).in_dll(self.lib, "err"))).decode("latin-1")

    def path(self, n=40):
        """The last places the program went to."""
        w, k = (C.c_uint32 * 65536).in_dll(self.lib, "way"), C.c_uint16.in_dll(self.lib, "nway").value
        return [w[(k - j) & 0xFFFF] for j in range(n, 0, -1)]

    def calls(self, n=30, depth=400):
        """Return addresses on the stack, as vaddrs, the innermost first: every long that follows a call."""
        out, sp = [], self.R.r[SP]
        for a in range(sp, min(sp + 4 * depth, image.STACK), 4):
            v = self.d(a) - image.V2L
            if 0x10005 <= v < 0x73000:
                c = image.OBJ[0]
                if c[v - 0x10005] == 0xE8 or c[v - 0x10002] == 0xFF or c[v - 0x10003] == 0xFF or c[v - 0x10006] == 0xFF:
                    out.append(v)
        return out[:n]

    def run(self, n=1 << 40):
        s = self.lib.pc_run(n)
        if s == 3:
            raise RuntimeError(f"{self.error()} after {self.R.count} instructions, eip {self.R.ip:x} (v {image.vaddr(self.R.ip):x}); "
                               + " ".join(f"{x:x}" for x in self.path(24)))
        return s

    def until(self, *vs, limit=1 << 40):
        for v in vs:
            self.brk[v] = 1
        s = self.run(limit)
        for v in vs:
            self.brk[v] = 0
        return self.R.at if s == 1 else None

    # the whole machine, to go on from later; the game's folder goes along if it is named
    def _parts(self):
        class Part(C.Structure):
            _fields_ = [("at", C.c_void_p), ("size", C.c_uint64)]
        for t in "cpu_state", "hw_state":
            for p in (Part * 100).in_dll(self.lib, t):
                if not p.at:
                    break
                yield p.at, p.size

    def save(self, path, files=False):
        """files: some may be open; whoever goes on from here cannot read them."""
        assert files or not self.lib.files_open()
        Path(path).write_bytes(zlib.compress(b"".join(C.string_at(a, n) for a, n in self._parts()), 1))

    def load(self, path):
        d, o = memoryview(zlib.decompress(Path(path).read_bytes())), 0
        for a, n in self._parts():
            C.memmove(a, bytes(d[o:o + n]), n)
            o += n
        assert o == len(d)

    # memory: linear addresses; g_ those of object 2
    def b(self, a): return self.mem[a]
    def w(self, a): return self.mem[a] | self.mem[a + 1] << 8
    def d(self, a): return self.w(a) | self.w(a + 2) << 16
    def g(self, o): return self.d(image.DATA + o)
    def arg(self, k): return self.d(self.R.r[SP] + 4 + 4 * k)      # at a function's entry

    def ms(self): return self.R.count / self.ips.value * 1000
    def opens(self): return C.string_at(C.addressof((C.c_char * 65536).in_dll(self.lib, "opens"))).decode("latin-1").split("\n")[:-1]

    # input: times in milliseconds from now
    def when(self, at): return self.R.count + int(at * self.ips.value / 1000)

    def key(self, ch, scan=0, at=0):
        self.lib.pc_event(self.when(at), 0, scan << 8 | (ord(ch) if ch else 0), 0, 0)

    def mouse(self, x, y, buttons=-1, at=0):
        """x, y in the game's pixels: it sets the driver to 8 units a pixel."""
        self.lib.pc_event(self.when(at), 1, x * 8, y * 8, buttons)

    def click(self, x, y, button=1, at=0, hold=150):
        self.mouse(x, y, 0, at)
        self.mouse(x, y, button, at + 150)
        self.mouse(x, y, 0, at + 150 + hold)

    # the same for route.py, one step after the other
    def wait(self, ms):
        self.run(int(ms * self.ips.value / 1000))

    def press(self, ch, scan=0, ms=1000):
        self.key(ch, scan)
        self.wait(ms)

    def tap(self, x, y, ms=1500, button=1):
        for b, t in (0, 150), (button, 150), (0, ms - 300):
            self.mouse(x, y, b)
            self.wait(t)

    def screen(self):
        return bytes(self.vram[:W * H])

    def png(self, path):
        write_png(path, self.screen(), bytes((c << 2 | c >> 4) & 255 for c in self.dac))


def poland(name="poland", ips=6e6, **k):
    """From the start to the tactical map of the Poland scenario, as analysis/scenario-route.md has it."""
    pc = PC(name, ips=ips, **k)
    snap, dll = OUT / f"poland-{ips:.0f}.state", OUT / "pc.dll"
    if snap.exists() and snap.stat().st_mtime > dll.stat().st_mtime:
        pc.load(snap)
        return pc
    def to(at): pc.run(max(0, int((at * 1000 - pc.ms()) * pc.ips.value / 1000)))
    for a in (6, 9, 12):
        to(a)
        pc.key(" ", 0x39)
    to(17); pc.click(609, 143)          # S: play a scenario
    to(21); pc.click(147, 245)          # Poland
    to(23); pc.click(147, 453)          # Start scenario
    to(27); pc.key(" ", 0x39)
    to(33); pc.key(" ", 0x39)
    to(40)
    pc.save(snap)
    return pc


def write_png(path, px, pal, w=W, h=H):
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    raw = b"".join(b"\0" + px[y * w:y * w + w] for y in range(h))
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
                           + chunk(b"PLTE", pal) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    pc = PC("run")
    pc.logging.value = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    try:
        for k in range(int(sys.argv[2]) if len(sys.argv) > 2 else 20):
            s = pc.run(20_000_000)
            print(f"{pc.ms():.0f} ms at {pc.R.at:#x} stop {s}", flush=True)
            if s:
                break
    except RuntimeError as e:
        print(e)
    pc.png(OUT / "run.png")
