"""Build the translated game for the Falcon and start it in Hatari.

    python translate/falcon.py build       UW2F030.PRG and UW2F030.DAT in build/falcon/game/C,
                                           a copy of the player's game, and OPLDATA.BIN
    python translate/falcon.py play        the same, and start it
    python translate/falcon.py run ...     without sound and as fast as it goes; more Hatari options

The .DAT is derived from the player's UW2.EXE: it is made here and never published.
Needs the patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink, and a checkout of
F030OPL2 beside this repository (GPL-3.0: a program built with it is under that license).
Target artefact: no DOS counterpart.
"""
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

import build
import opl
from build import CELLS, COMMON, DG, HERE, K, MACROS, OUT, assemble, translated, written
from image import DRIVER, DRVSEG
from pcrun import GAME, PC, SP, SS

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT.parents[2] / "F030Arcade/third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
PLACE = ROOT / "build/falcon/game"
MAIN = 0x88940
ORG = 0x10000
TOP = 0x1A0000              # from the start of the program to the PC's address 0, but for K
FILES = ("host", "vga", "vga16", "dos", "ail")


def snapshot():
    """The PC's memory at the entry of main(), and SP there."""
    f = OUT / "main.mem"
    exe = GAME / "D3/UW2.EXE"
    if not f.exists() or f.stat().st_mtime < max(exe.stat().st_mtime, (HERE / "patches.py").stat().st_mtime):
        pc = PC("snapshot")
        s = pc.until(MAIN)
        assert pc.R.s[SS] == DG and pc.R.at == MAIN, (s, hex(pc.R.at), pc.error())
        f.write_bytes(struct.pack("<H", pc.R.r[SP] & 0xFFFF) + bytes(pc.mem[:0xA0000]))
    b = f.read_bytes()
    return struct.unpack_from("<H", b)[0], b[2:]


def moves(a, b):
    """Words that are one more in b, as distances: the places to change when the program moves."""
    assert len(a) == len(b)
    o, at = bytearray(), 0
    n = 0
    import array
    x, y = array.array("H", a), array.array("H", b)
    x.byteswap()
    y.byteswap()
    for k in range(len(x)):
        if x[k] != y[k]:
            assert y[k] == x[k] + 1, hex(k * 2)
            d = k - at
            while d > 255:
                o.append(0)
                d -= 255
            if d == 0 and n:
                raise ValueError(hex(k * 2))
            o.append(d)
            at = k
            n += 1
    return bytes(o), n


def driver():
    """Constants of the music driver that was translated: rt/falcon/ail.s knows it by them."""
    b, s = DRIVER.read_bytes(), 0
    for x in b:
        s = ((s << 1 | s >> 31) + x) & 0xFFFFFFFF
    return [f"DRVSEG equ ${DRVSEG:x}", f"DRVSIZE equ {len(b)}", f"DRVSUM equ ${s:x}"]


def make(place=PLACE, defines=()):
    d = translated()
    t = time.time()
    sp, mem = snapshot()
    here = written() | written("rt/falcon")
    synth, space = opl.source()
    missing = sorted(set(d["names"].values()) - here)
    out = []
    place.mkdir(parents=True, exist_ok=True)
    for org in (ORG, ORG + 0x10000):
        top = org + TOP + K
        lines = ["        mc68030", f"G equ ${top:x}", f"        org ${org:x}", "VRAM equ 0", "VMAP equ 0", "P16INDEX equ 0", "FALCON equ 1", f"MAINSP equ ${sp:x}", *(x.replace("=", " equ ") if "=" in x else f"{x} equ 1" for x in defines), *driver(),
                 "        jmp host_start", *MACROS, f"FARSIZE equ {d['size']}", *d["text"],
                 # the music driver's memory is among the program's: DRVSEG is chosen so that it lies behind the translation
                 "        cnop 0,4", "drv_hole: ds.b G-DRVSEG*16+1-*",
                 *((HERE / f"rt/{q}.s").read_text() for q in COMMON), *((HERE / f"rt/falcon/{q}.s").read_text() for q in FILES + (("test",) if "TEST" in defines else ())), *synth, "        cnop 0,4", *d["tail"],
                 *(f"{x}: illegal" for x in missing), "rt_inw: illegal", "rt_int0c: illegal", *CELLS, "        cnop 0,4", *space, "        cnop 0,4", "last:"]
        out.append(assemble("falcon", lines))
        if org == ORG:
            shutil.copy(OUT / "falcon.lst", place / "falcon.lst")
        if missing:
            print("not written:", *missing)
    code, n = out[0], 0
    m, n = moves(*out)
    size = (len(code.rstrip(b"\0")) + 3) & ~3
    low = TOP + K - 0xA0000
    assert len(code) < low, (hex(len(code)), hex(low))
    hole = int(re.search(r"^([0-9A-F]{8}) drv_hole\s*$", (OUT / "falcon.lst").read_text(encoding="latin-1"), re.M).group(1), 16)
    left = ORG + 0x10000 + TOP + K - DRVSEG * 16 + 1 - hole - DRIVER.stat().st_size
    assert left >= 0, left
    snap = mem.rstrip(b"\0")[::-1]
    c = place / "C"
    if not (c / "UW2.EXE").exists():
        for disk in sorted(GAME.iterdir()):
            shutil.copytree(disk, c, dirs_exist_ok=True)
    (c / "UW2F030.DAT").write_bytes(struct.pack(">4s5L", b"UW2F", ORG, size, len(m), TOP + K, len(snap)) + code[:size] + m + snap)
    opl.image(c / "OPLDATA.BIN")
    o = place / "loader.o"
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", "-o", str(o), str(HERE / "rt/falcon/loader.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(o), "-b", "ataritos", "-tos-flags", "7", "-e", "_main", "-o", str(c / "UW2F030.PRG")], check=True)
    print(f"program {len(code)} bytes of {low}, {left} free before the driver, {size} kept, {n} places to move in {len(m)}, snapshot {len(snap)}, {time.time() - t:.0f} s")
    return c


def hatari(c, *more, memory=14, monitor="rgb"):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true",
            "--dsp", os.environ.get("DSP", "emu"), "--ttram", "0", "--memsize", str(memory), "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true",
            "--confirm-quit", "off", *more, "--harddrive", str(c), "--auto", "C:\\UW2F030.PRG"]


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "build"
    c = make()
    if what == "play":
        subprocess.Popen(hatari(c))
    elif what == "run":
        subprocess.run(hatari(c, "--sound", "off", "--fast-forward", "true", *sys.argv[2:]))
