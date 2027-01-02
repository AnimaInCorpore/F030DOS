"""Drive the reference PC (translate/pc) from Python.

    pc = PC("run1")                 a copy of the game in build/pc/run1/C
    pc.run(n) / pc.until(0x672DF)   addresses are the link addresses of work/lin.py

`python translate/pcrun.py` runs the program from the start and shows what it does.
Needs gcc; the CD's files unpacked in build/pc/cd (README).  Target artefact: no DOS
counterpart.
"""
import ctypes as C
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path[:0] = [str(HERE), str(ROOT / "work")]
OUT = ROOT / "build/pc"
GAME = ROOT / "game/SWTieCD"
EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI = range(8)
SHIFT = 0x100000
CODED = 0x240000                                # pc.h: what has a number by address


class Regs(C.Structure):
    _fields_ = [("r", C.c_uint32 * 8), ("ip", C.c_uint32), ("sb", C.c_uint32 * 6), ("s", C.c_uint16 * 6),
                ("cf", C.c_uint8), ("pf", C.c_uint8), ("af", C.c_uint8), ("zf", C.c_uint8), ("sf", C.c_uint8),
                ("of", C.c_uint8), ("df", C.c_uint8), ("intf", C.c_uint8),
                ("count", C.c_uint64), ("at", C.c_uint32), ("stop", C.c_uint32)]


def compiled(dll, sources, flags=()):
    sources = [Path(s) for s in sources]
    if not dll.exists() or any(s.stat().st_mtime > dll.stat().st_mtime for s in (*sources, HERE / "pc/pc.h")):
        dll.parent.mkdir(parents=True, exist_ok=True)
        gcc = shutil.which("gcc") or "C:/msys64/ucrt64/bin/gcc.exe"
        env = dict(os.environ, PATH=str(Path(gcc).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([gcc, "-O2", "-fno-strict-aliasing", "-Wall", "-Wno-unused", "-Wno-parentheses", "-Wno-misleading-indentation", "-shared", "-static-libgcc", *flags,
                        "-o", str(dll), *map(str, (s for s in sources if s.suffix != ".h")), "-lm"], check=True, env=env)
    return C.CDLL(str(dll))


def library():
    return compiled(OUT / "pc.dll", [HERE / "pc/cpu.c", HERE / "pc/hw.c"])


CARDS = "SBCLONE.WDR", "SB2CLONE.WDR", "SBPRO.WDR"     # the drivers for a Sound Blaster 1, 2 and Pro


def card(ini, music="FM2.MDR", wave="SBCLONE.WDR"):
    """IMUSE.INI for an Ad Lib and a Sound Blaster at 220h, IRQ 7, DMA channel 1, as SETMUSE would write it: the two
    drivers' names, 14 bytes each, four bytes, and a record of 46 for each driver: its name, port, IRQ, channel and five more."""
    b = bytearray(ini.read_bytes())
    b[0:28] = music.encode().ljust(14, b"\0") + wave.encode().ljust(14, b"\0")
    for o in range(32, len(b) - 45, 46):
        if b[o:o + 14].rstrip(b"\0") == wave.encode():
            struct.pack_into("<3I", b, o + 14, 0x220, 7, 1)
    ini.write_bytes(b)


def folder(name, fresh=True, sound=0):
    """The player's game, copied so that saving cannot touch the original; without a sound card, or with one of CARDS."""
    import dos_oracle
    c = OUT / name / "C"
    if fresh or not c.exists():
        shutil.rmtree(c, ignore_errors=True)
        c.mkdir(parents=True)
        shutil.copytree(GAME / "TIECD", c / "TIECD")
        shutil.copyfile(GAME / "TIE.CD", c / "TIE.CD")
        if sound:
            card(c / "TIECD/IMUSE.INI", wave=CARDS[sound - 1])
        else:
            dos_oracle.silence(c / "TIECD/IMUSE.INI")
    return c


def image(patch=None, banked=False):
    """The program from linear 0 with its fixups, SHIFT above the link addresses; and entry, esp.
    banked: 640 x 480 through the card's window of 64 KB, as it came, and not in plain memory (flow.LINEAR)."""
    import flow
    import lin
    mem = bytearray(lin.MEM)
    for s, t in lin.FIX.items():
        struct.pack_into("<I", mem, s, t + SHIFT)
    entry, esp = flow.program()
    if banked:
        flow.linear(mem, back=True)
    if patch:
        patch(mem)
    return bytes(mem) + bytes(0x107000 - len(mem)), entry + SHIFT, esp + SHIFT


class PC:
    def __init__(self, name="run", args="", fresh=True, ips=None, lib=None, patch=None, vesa=0, big=None, sound=0):
        """vesa: 0 a card without it, the game stays in 320 x 200; 1 with it; 2 with it, and the picture in plain memory;
        big: whether the player has 640 x 480 on, else as the card can; sound: 1 to 3: an Ad Lib and a Sound Blaster 1, 2 or Pro"""
        self.lib = L = lib or library()
        L.pc_event.argtypes = [C.c_uint64, C.c_int, C.c_int, C.c_int, C.c_int]
        L.pc_run.argtypes = [C.c_uint64]
        L.pc_run.restype = C.c_uint32
        L.heap_top.restype = C.c_uint32
        self.R = Regs.in_dll(L, "R")
        self.mem = (C.c_uint8 * 0x1000000).in_dll(L, "mem")
        self.brk = (C.c_uint8 * CODED).in_dll(L, "brk")
        self.cnt = (C.c_uint32 * CODED).in_dll(L, "cnt")
        self.dac = (C.c_uint8 * 768).in_dll(L, "dac")
        self.logging = C.c_int.in_dll(L, "logging")
        self.ips = C.c_double.in_dll(L, "ips")
        if ips:
            self.ips.value = ips
        C.memset(self.brk, 0, len(self.brk))
        self.dir = folder(name, fresh, sound)
        C.c_int.in_dll(L, "sound_on").value = sound > 0
        C.c_int.in_dll(L, "sb_ver").value = sound
        if fresh:                               # the player's option for the flight, as 0x82E50 writes it
            f = self.dir / "TIECD/FOPTION.CFG"
            b = bytearray(f.read_bytes())
            b[22] = vesa > 0 if big is None else big
            f.write_bytes(b)
        C.c_int.in_dll(L, "vesa_on").value = vesa
        img, entry, esp = image(patch, vesa == 1)
        L.pc_load(str(self.dir).replace("\\", "/").encode(), str(OUT / "cd").replace("\\", "/").encode(), args.encode(), img, entry, esp)

    def error(self):
        return C.string_at(C.addressof((C.c_char * 1024).in_dll(self.lib, "err"))).decode()

    def run(self, n=10**12):
        r = self.lib.pc_run(n)
        if r == 3:
            self.report()
            raise SystemExit(1)
        return r

    def until(self, *at, limit=10**10):
        """Run to one of these link addresses; returns it."""
        for a in at:
            self.brk[a + SHIFT] |= 128
        r = self.run(limit)
        for a in at:
            self.brk[a + SHIFT] &= 127
        return self.R.ip - SHIFT if r == 1 else None

    def ms(self):
        return self.R.count / self.ips.value * 1000

    def u8(self, a):
        return self.mem[a + SHIFT]

    def u16(self, a):
        return self.mem[a + SHIFT] | self.mem[a + SHIFT + 1] << 8

    def u32(self, a):
        return self.u16(a) | self.u16(a + 2) << 16

    def poke(self, a, v, n=2):
        for k in range(n):
            self.mem[a + SHIFT + k] = v >> 8 * k & 255

    def key(self, scan, wait=0, hold=60):
        """Press a key in `wait` ms and let it go `hold` ms later."""
        t = self.R.count + int(wait * self.ips.value / 1000)
        self.lib.pc_event(t, 0, scan, 0, 0)
        self.lib.pc_event(t + int(hold * self.ips.value / 1000), 0, scan | 0x80, 0, 0)

    def mouse(self, x, y, buttons=0, wait=0):
        self.lib.pc_event(self.R.count + int(wait * self.ips.value / 1000), 1, x, y, buttons)

    def big(self):
        """(640x480 bytes, palette of 256 RGB) in VESA mode 101h, else None"""
        if not C.c_int.in_dll(self.lib, "vesa").value:
            return None
        self.lib.vesa_page.restype = C.POINTER(C.c_uint8)
        v, w = self.lib.vesa_page(), C.c_int.in_dll(self.lib, "pitch").value
        return b"".join(C.string_at(C.addressof(v.contents) + y * w, 640) for y in range(480)), bytes(v << 2 | v >> 4 for v in self.dac)

    def picture(self):
        """(width, height, bytes, palette) of whatever mode is on"""
        b = self.big()
        return (640, 480, *b) if b else (320, 200, *self.screen())

    def screen(self):
        """(320x200 bytes, palette of 256 RGB)"""
        return bytes(self.mem[0xA0000:0xA0000 + 64000]), bytes(v << 2 | v >> 4 for v in self.dac)

    def png(self, path):
        write_png(path, *self.picture())

    def report(self):
        R = self.R
        print(f"after {R.count} instructions, {self.ms():.0f} ms: {self.error()}")
        print(" ip", hex(R.ip - SHIFT), "regs", " ".join(f"{n}={v:x}" for n, v in zip("eax ecx edx ebx esp ebp esi edi".split(), R.r)))
        q, n = (C.c_uint32 * 65536).in_dll(self.lib, "way"), C.c_uint16.in_dll(self.lib, "nway").value
        print(" way", " ".join(f"{q[n - k & 65535] - SHIFT & 0xFFFFFFFF:x}" for k in range(24, 0, -1)))
        esp, o = R.r[ESP], []
        for a in range(esp, min(esp + 800, 0xFFFFF0), 4):
            v = struct.unpack("<I", bytes(self.mem[a:a + 4]))[0]
            if 0x110000 <= v < 0x1BB000 and (self.mem[v - 5] == 0xE8 or self.mem[v - 2] == 0xFF or self.mem[v - 6] == 0xFF or self.mem[v - 3] == 0xFF):
                o.append(f"{v - SHIFT:x}")
        print(" stack", " ".join(o[:24]))


def write_png(path, w, h, px, pal):
    raw = b"".join(b"\0" + px[y * w:y * w + w] for y in range(h))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
                           + chunk(b"PLTE", pal) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    pc = PC("run", " ".join(sys.argv[2:]))
    pc.logging.value = 1
    for k in range(int(sys.argv[1]) if len(sys.argv) > 1 else 10):
        r = pc.run(int(pc.ips.value))
        print(f"{pc.ms():.0f} ms, ip {pc.R.ip - SHIFT:x}, stop {r}", flush=True)
        pc.png(OUT / f"run{k:02d}.png")
        if r == 2:
            break
