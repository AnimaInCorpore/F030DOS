"""Drive the reference PC (translate/pc) from Python.

    pc = PC("run1")                 a copy of the game in build/pc/run1/C
    pc.run(n) / pc.until(offset)    addresses are file offsets in UW2.EXE

`python translate/pcrun.py` runs the program from the start and shows what it
does.  Needs gcc and Pillow only for pictures.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HERE = Path(__file__).resolve().parent
OUT = ROOT / "build/pc"
GAME = ROOT / "work/extracted"
AX, CX, DX, BX, SP, BP, SI, DI = range(8)
ES, CS, SS, DS, FS, GS = range(6)


class Regs(C.Structure):
    _fields_ = [("r", C.c_uint32 * 8), ("s", C.c_uint16 * 6), ("ip", C.c_uint16),
                ("cf", C.c_uint8), ("pf", C.c_uint8), ("af", C.c_uint8), ("zf", C.c_uint8), ("sf", C.c_uint8),
                ("of", C.c_uint8), ("df", C.c_uint8), ("intf", C.c_uint8),
                ("count", C.c_uint64), ("at", C.c_uint32), ("stop", C.c_uint32), ("info", C.c_uint32)]


def library():
    dll = OUT / "pc.dll"
    src = [HERE / "pc/cpu.c", HERE / "pc/hw.c"]
    if not dll.exists() or any(s.stat().st_mtime > dll.stat().st_mtime for s in src + [HERE / "pc/pc.h"]):
        OUT.mkdir(parents=True, exist_ok=True)
        subprocess.run(["gcc", "-O2", "-fno-strict-aliasing", "-Wall", "-Wno-unused", "-shared", "-static-libgcc", "-o", str(dll)]
                       + [str(s) for s in src], check=True)
    return C.CDLL(str(dll))


def folder(name, fresh=True):
    """The player's game, copied so that saving cannot touch the originals."""
    c = OUT / name / "C"
    if fresh or not c.exists():
        shutil.rmtree(c, ignore_errors=True)
        c.mkdir(parents=True)
        for disk in sorted(GAME.iterdir()):
            shutil.copytree(disk, c, dirs_exist_ok=True)
    return c


class PC:
    def __init__(self, name="run", args="", fresh=True, ips=None):
        self.lib = L = library()
        L.pc_event.argtypes = [C.c_uint64, C.c_int, C.c_int, C.c_int, C.c_int]
        L.pc_run.argtypes = [C.c_uint64]
        L.pc_run.restype = C.c_uint32
        self.R = Regs.in_dll(L, "R")
        self.mem = (C.c_uint8 * 0x110000).in_dll(L, "mem")
        self.org = (C.c_uint32 * 0x110000).in_dll(L, "org")
        self.brk = (C.c_uint8 * 0x100000).in_dll(L, "brk")
        self.cov = (C.c_uint8 * 0x100000).in_dll(L, "cov")
        self.cnt = (C.c_uint32 * 0x100000).in_dll(L, "cnt")
        self.vga = (C.c_uint8 * 0x40000).in_dll(L, "vga")
        self.dac = (C.c_uint8 * 768).in_dll(L, "dac")
        self.crtc = (C.c_uint8 * 32).in_dll(L, "crtc")
        self.seq = (C.c_uint8 * 8).in_dll(L, "seq")
        self.logging = C.c_int.in_dll(L, "logging")
        self.ips = C.c_double.in_dll(L, "ips")
        if ips:
            self.ips.value = ips
        C.memset(self.brk, 0, 0x100000)
        self.dir = folder(name, fresh)
        if L.pc_load(str(self.dir).replace("\\", "/").encode(), args.encode()):
            raise SystemExit("UW2.EXE did not load")

    def error(self):
        return C.string_at(C.addressof((C.c_char * 256).in_dll(self.lib, "err"))).decode()

    def run(self, n=1 << 40):
        s = self.lib.pc_run(n)
        if s == 3:
            raise RuntimeError(f"{self.error()} after {self.R.count} instructions, cs:ip {self.R.s[CS]:04x}:{self.R.ip:04x}")
        return s

    def until(self, *offsets, limit=1 << 40):
        for o in offsets:
            self.brk[o] = 1
        s = self.run(limit)
        for o in offsets:
            self.brk[o] = 0
        return self.R.at if s == 1 else None

    # memory
    def b(self, seg, off): return self.mem[(seg << 4) + (off & 0xFFFF)]
    def w(self, seg, off): return self.b(seg, off) | self.b(seg, off + 1) << 8
    def arg(self, k): return self.w(self.R.s[SS], self.R.r[SP] + 4 + 2 * k)     # at a far function's entry
    def set(self, seg, off, v):
        self.mem[(seg << 4) + off] = v & 255
        self.mem[(seg << 4) + off + 1] = v >> 8 & 255

    def ms(self): return self.R.count / self.ips.value * 1000

    # input: times in milliseconds from now
    def key(self, scan, at=0, hold=60):
        n = self.R.count + int(at * self.ips.value / 1000)
        self.lib.pc_event(n, 0, scan, 0, 0)
        self.lib.pc_event(n + int(hold * self.ips.value / 1000), 0, scan | 0x80, 0, 0)

    def mouse(self, x, y, buttons, at=0):
        self.lib.pc_event(self.R.count + int(at * self.ips.value / 1000), 1, x, y, buttons)

    def screen(self, start=None):
        """320x200 palette indices as the VGA shows them."""
        if start is None:
            start = self.crtc[12] << 8 | self.crtc[13]
        v = bytes(self.vga)
        out = bytearray(64000)
        off = self.crtc[19] * 2
        split = self.crtc[24] | (self.crtc[7] & 0x10) << 4 | (self.crtc[9] & 0x40) << 3
        split = split + 1 >> 1          # lines of the monitor, two for one: under it address 0 and on
        for y in range(200):
            row = start + y * off if y < split else (y - split) * off
            for x in range(320):
                out[y * 320 + x] = v[(x & 3) * 0x10000 + ((row + (x >> 2)) & 0xFFFF)]
        return bytes(out)

    def png(self, path, start=None):
        px = self.screen(start)
        pal = bytes((c << 2 | c >> 4) & 255 for c in self.dac)
        def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
        raw = b"".join(b"\0" + px[y * 320:y * 320 + 320] for y in range(200))
        Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 320, 200, 8, 3, 0, 0, 0))
                               + chunk(b"PLTE", pal) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    pc = PC("run")
    pc.logging.value = 1
    try:
        for k in range(20):
            s = pc.run(25_000_000)
            print(f"{pc.ms():.0f} ms at {pc.R.at:#x} stop {s} mode/start {pc.crtc[12]:02x}{pc.crtc[13]:02x}", flush=True)
            if s:
                break
    except RuntimeError as e:
        print(e)
    pc.png(OUT / "run.png")
