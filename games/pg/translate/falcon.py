"""Build the translated game for the Falcon and start it in Hatari.

    python translate/falcon.py build       PGF030.PRG and PGF030.DAT in build/falcon/game/C/PG/EXE,
                                           beside a copy of the player's game
    python translate/falcon.py play        the same, and start it
    python translate/falcon.py run ...     as fast as it goes; more Hatari options

The .DAT is derived from the player's PANZER.EXE: it is made here and never published.
Needs the patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink.
Target artefact: no DOS counterpart.
"""
import array
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

import build
import emit
import image
from build import HERE, OUT, assemble, translated
from pcrun import BP, GAME, PC, SP

ROOT = HERE.parent
TOOLS = ROOT.parents[2] / "F030Arcade/third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
VLINK = os.environ.get("VLINK", str(TOOLS / "vlink/vlink"))
PLACE = ROOT / "build/falcon/game"
if os.path.isdir("C:/msys64/ucrt64/bin"):       # Hatari's libraries
    os.environ["PATH"] = "C:\\msys64\\ucrt64\\bin" + os.pathsep + os.environ["PATH"]
MAIN = 0x12A82
ORG = 0x100000
TOPOFF = 0x170000           # from the start of the program to the PC's address 0: it lies where the PC has nothing
LINEAR = 0x500000           # the PC's memory: the game takes 2.7 MB behind its data
LOWEST = 0x10000            # the PC's conventional memory that is kept
FILES = ("host", "dos", "video")


def snapshot():
    """The PC's memory at the entry of main(), esp and ebp there."""
    f = OUT / "main.mem"
    if not f.exists() or f.stat().st_mtime < max(x.stat().st_mtime for x in (GAME / "EXE/PANZER.EXE", HERE / "pcrun.py", HERE / "pc/hw.c")):
        pc = PC("snapshot")
        assert pc.until(MAIN) == MAIN, pc.error()
        f.write_bytes(struct.pack("<II", pc.R.r[SP], pc.R.r[BP]) + bytes(pc.mem[:LINEAR]))
    b = f.read_bytes()
    return *struct.unpack_from("<II", b), b[8:]


def moves(a, b):
    """Words that are one more in b, as distances: the places to change when the program moves."""
    assert len(a) == len(b)
    o, at, n = bytearray(), 0, 0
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


def jumps(d):
    """rt_icall's jumps as a table for host_start: build.jumps(), but by name."""
    pointed = d["pointed"]
    info = {"pointed": pointed, "events": []}
    fake = struct.pack(">I", build.ORG) + bytes(4) + struct.pack(f">{len(pointed)}I", *(1 << 20 | k for k in range(len(pointed))))
    out = ["jumps_tab:"]
    for a, x in build.jumps(fake, info):
        n = f"f{pointed[struct.unpack('>I', x[2:])[0] & 0xFFFFF]:05x}" if len(x) == 6 else f"{struct.unpack('>H', x)[0]}"
        out.append(f" dc.l B-${build.TOP - a:x},{n}")
    return [*out, " dc.l 0"]


def make(place=PLACE, defines=()):
    d = translated()
    t = time.time()
    sp, bp, mem = snapshot()
    out = []
    place.mkdir(parents=True, exist_ok=True)
    files = FILES + (("test",) if "TEST" in defines else ())
    for org in (ORG, ORG + 0x10000):
        lines = ["        mc68030", f"B equ ${org + TOPOFF:x}", f"A3L equ ${emit.A3L:x}", f"MAINSP equ ${sp:x}", f"MAINEBP equ ${bp:x}", *(f"{x} equ 1" for x in defines),
                 f"        org ${org:x}", "        jmp host_start", *d["text"], (HERE / "rt/rt.s").read_text(), (HERE / "rt/shapes.s").read_text(),
                 *((HERE / f"rt/falcon/{q}.s").read_text() for q in files), "        cnop 0,4", "pointed:", *(f" dc.l f{v:05x}" for v in d["pointed"]), *jumps(d),
                 "rt_es: dc.w 0", "rt_df: ds.b 1", " cnop 0,4", "last:"]
        out.append(assemble("falcon", lines))
        if org == ORG:
            shutil.copy(OUT / "falcon.lst", place / "falcon.lst")
    code = out[0]
    m, n = moves(*out)
    assert len(code) <= TOPOFF - LOWEST, hex(len(code))
    size = (len(code.rstrip(b"\0")) + 3) & ~3
    low = len(mem[:LOWEST].rstrip(b"\0"))
    a = image.CODE
    end = (len(mem.rstrip(b"\0")) + 15) & ~15
    c = place / "C"
    if not (c / "PG/EXE/PANZER.EXE").exists():
        shutil.copytree(GAME, c / "PG", dirs_exist_ok=True)
    (c / "PG/EXE/PGF030.DAT").write_bytes(struct.pack(">4s8L", b"PGF1", ORG, size, len(m), TOPOFF, LINEAR, low, end, end - a) + code[:size] + m + mem[:low][::-1] + mem[a:end][::-1])
    o = place / "loader.o"
    subprocess.run([str(build.VASM), "-quiet", "-Felf", "-m68030", "-o", str(o), str(HERE / "rt/falcon/loader.s")], check=True)
    subprocess.run([VLINK, str(o), "-b", "ataritos", "-tos-flags", "7", "-e", "_main", "-o", str(c / "PG/EXE/PGF030.PRG")], check=True)
    print(f"program {len(code)} bytes of {TOPOFF - LOWEST}, {size} kept, {n} places to move in {len(m)}, snapshot {end - a} + {low}, {time.time() - t:.0f} s")
    return c


def hatari(c, *more, memory=14, monitor="vga"):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true",
            "--dsp", os.environ.get("DSP", "none"), "--ttram", "0", "--memsize", str(memory), "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true",
            "--confirm-quit", "off", *more, "--harddrive", str(c), "--auto", "C:\\PG\\EXE\\PGF030.PRG"]


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "build"
    c = make()
    if what == "play":
        subprocess.Popen(hatari(c))
    elif what == "run":
        subprocess.run(hatari(c, "--sound", "off", "--fast-forward", "true", *sys.argv[2:]))
