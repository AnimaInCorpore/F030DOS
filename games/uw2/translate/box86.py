"""UW2 itself on a PC of its time, in 86Box: how many views a second does the original draw where we do?

    python translate/box86.py speed CPU SOUND LEVEL X Y [...]   the same walk as compare.py speed; CPU is one of CPUS
    python translate/box86.py table                             all places on all of them

The machine: an OPTi 495SX board with 128K of cache, 8 MB, ET4000AX, a Sound Blaster Pro.  It needs, in build/box86,
  roms/machines/ami495/opt495sx.ami, roms/video/et4000/ET4000.BIN       from github.com/86Box/roms, v5.3
  x/kernel/bin/kernel.sys, x/freecom/xmsswap/command.com, x/jemm/JEMMEX.EXE   FreeDOS's kernel (2046, 386, FAT16) and
                                                                        FreeCOM 0.86, and JemmB 5.87, unpacked
and 86Box, as, ld, objcopy and mtools of MSYS2 (UCRT64).  pc/uwtest.s presses the keys and counts the views.
86Box counts the processor's cycles instruction by instruction from tables: good for a comparison, not to the cycle.
Target artefact: no DOS counterpart.
"""
import os
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

from play import LETTERS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
BOX = ROOT / "build/box86"
BIN = Path(os.environ.get("UCRT64", "C:/msys64/ucrt64/bin"))
SECTORS = 130 * 16 * 63
CPUS = {"386DX/16": ("i386dx", 16000000, 1), "386DX/33": ("i386dx", 33333333, 1), "386DX/40": ("am386dx", 40000000, 1),
        "486/33": ("i486dx", 33333333, 1), "486DX2/66": ("i486dx2", 66666666, 2)}
PLACES = ((0, 0, 0), (1, 46, 32), (17, 44, 33), (57, 31, 15), (5, 29, 26))
AT_ONCE = 5
CFG = """[General]
confirm_exit = 0
confirm_reset = 0
confirm_save = 0
vid_renderer = qt_software
sound_muted = 1

[Machine]
machine = ami495
cpu_family = {family}
cpu_speed = {speed}
cpu_multi = {multi}
cpu_use_dynarec = 0
fpu_type = {fpu}
mem_size = 8192
time_sync = local

[Video]
gfxcard = et4000ax

[Input devices]
keyboard_type = keyboard_at
mouse_type = none

[Sound]
sndcard = sbprov2

[Ports (COM & LPT)]
serial1_enabled = 0
serial2_enabled = 0
lpt1_enabled = 0

[Storage controllers]
hdc_1 = ide_isa
fdc = none
cdrom_interface = none

[Hard disks]
hdd_01_parameters = 63, 16, 130, 0, ide
hdd_01_fn = c.img
hdd_01_ide_channel = 0:0
hdd_01_speed = ramdisk

[Floppy and CD-ROM drives]
fdd_01_type = none
fdd_02_type = none

[Other peripherals]
unittester_enabled = 1
"""


def keys(level, x, y):
    from hatari import Session
    import compare

    s = Session("box86")
    s.newgame()
    s.shot()
    compare.walk(s, level, x, y)
    return b"".join(struct.pack("<4H", *q) for q in s.steps) + bytes(8)


def program(name, at):
    o = BOX / "vm" / name
    o.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(BIN / "as.exe"), "--32", "-o", f"{o}.o", str(HERE / f"pc/{name}.s")], check=True)
    subprocess.run([str(BIN / "ld.exe"), "-m", "i386pe", "--image-base", "0", "-Ttext", hex(at), "-e", "_start", "-o", f"{o}.tmp", f"{o}.o"],
                   check=True, stderr=subprocess.DEVNULL)
    subprocess.run([str(BIN / "objcopy.exe"), "-O", "binary", "-j", ".text", f"{o}.tmp", f"{o}.bin"], check=True)
    return Path(f"{o}.bin").read_bytes()


def mtools(d, *a, **k):
    return subprocess.run([str(BIN / "mtools.exe"), "-c", *a], cwd=d, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"), **k)


def disk(d, steps, sound):
    """A hard disk that starts DOS and then the game."""
    img, part = d / "c.img", f"c.img@@{63 * 512}"
    img.write_bytes(bytes(SECTORS * 512))
    mtools(d, "mformat", "-i", part, "-T", str(SECTORS - 63), "-h", "16", "-s", "63", "-H", "63", "::", check=True)
    t = d / "files"
    shutil.rmtree(t, ignore_errors=True)
    t.mkdir()
    kernel = (BOX / "x/kernel/bin/kernel.sys").read_bytes()
    (t / "KERNEL.SYS").write_bytes(kernel)
    shutil.copy(BOX / "x/freecom/xmsswap/command.com", t / "COMMAND.COM")
    shutil.copy(BOX / "x/jemm/JEMMEX.EXE", t / "JEMMEX.EXE")
    (t / "FDCONFIG.SYS").write_bytes(b"DEVICE=C:\\JEMMEX.EXE\r\nDOS=HIGH,UMB\r\nFILES=30\r\nBUFFERS=20\r\nLASTDRIVE=E\r\n"
                                     b"SHELLHIGH=C:\\COMMAND.COM C:\\ /E:512 /P=C:\\AUTOEXEC.BAT\r\n")
    (t / "AUTOEXEC.BAT").write_bytes(b"@ECHO OFF\r\nPATH C:\\\r\nCD \\UW2\r\nUWTEST\r\n")
    for f in ("KERNEL.SYS", "COMMAND.COM", "JEMMEX.EXE", "FDCONFIG.SYS", "AUTOEXEC.BAT"):
        mtools(d, "mcopy", "-i", part, f"files/{f}", "::", check=True)
    for x in sorted((ROOT / "work/extracted").iterdir()):
        shutil.copytree(x, t / "UW2", dirs_exist_ok=True)
    (t / "UW2/DATA/UW.CFG").write_bytes(b"2 -1 388 -1\r\n1 7 220 1\r\n" if sound else b"0 -1 -1 -1\r\n0 -1 -1 -1\r\n")
    (t / "UW2/UWTEST.COM").write_bytes(program("uwtest", 0x100))
    (t / "UW2/UW2.KEY").write_bytes(steps)
    mtools(d, "mcopy", "-s", "-i", part, "files/UW2", "::", check=True)
    shutil.rmtree(t)
    b, n = bytearray(img.read_bytes()), (len(kernel) + 511) // 512
    at = b.index(kernel[:512], 63 * 512)
    assert at % 512 == 0 and b[at:at + len(kernel)] == kernel, "the kernel is not in one piece"
    boot = bytearray(program("boot", 0))
    struct.pack_into("<HI", boot, 0x1B0, n, at // 512)
    boot[0x1BE:0x1CE] = struct.pack("<8B2I", 0x80, 1, 1, 0, 6, 15, 63, 129, 63, SECTORS - 63)
    b[:512] = boot
    b[63 * 512 + 0x24] = 0x80
    img.write_bytes(b)


def nvram(f, fpu):
    """The BIOS's settings: no floppy, VGA, drive C of type 47, and its own defaults, with both caches on."""
    c = bytearray(128)
    c[0x0A:0x0E] = bytes.fromhex("26020080")
    c[0x11:0x14] = b"\xB9\xF0\x30"                  # 0x11: the default without the wait for F1
    c[0x14] = 2 if fpu else 0
    c[0x15:0x1A] = struct.pack("<HHB", 640, 7168, 47)
    c[0x1B:0x24] = struct.pack("<HBHBHB", 130, 16, 0xFFFF, 8, 130, 63)
    c[0x2D] = 0x2F
    c[0x2E:0x30] = struct.pack(">H", sum(c[0x10:0x2E]))
    c[0x30:0x33] = struct.pack("<HB", 7168, 0x19)
    c[0x35], c[0x37] = 0x0F, 0x80
    c[0x60:0x6C] = bytes.fromhex("0240e400d5f1108080008000")
    c[0x3E:0x40] = struct.pack(">H", sum(c[0x34:0x3E]) + sum(c[0x40:0x6C]))
    f.parent.mkdir(exist_ok=True)
    f.write_bytes(c)


def start(cpu, sound, place):
    d = BOX / "vm" / f"{cpu.replace('/', '-')}_{int(sound)}_{place[0]}"
    d.mkdir(parents=True, exist_ok=True)
    disk(d, keys(*place), sound)
    family, speed, multi = CPUS[cpu]
    (d / "86box.cfg").write_text(CFG.format(family=family, speed=speed, multi=multi, fpu="internal" if family.startswith("i486") else "none"))
    nvram(d / "nvr/ami495.nvr", family.startswith("i486"))
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7                              # small, and not in front
    return d, subprocess.Popen([str(BIN / "86Box.exe"), "-P", str(d), "-R", str(BOX / "roms"), "-N"], cwd=d, startupinfo=si,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def results(d):
    """Views a second, walking and turning; and the pictures as SHOTn.png."""
    for f in (*d.glob("SHOT*"), d / "RESULT.TXT"):
        f.unlink(missing_ok=True)
    for g in ("RESULT.TXT", "SHOT*.BIN"):
        mtools(d, "mcopy", "-n", "-i", f"c.img@@{63 * 512}", f"::{g}", ".", stderr=subprocess.DEVNULL)
    from PIL import Image
    import numpy as np
    for f in d.glob("SHOT*.BIN"):
        b = f.read_bytes()
        im = Image.fromarray(np.frombuffer(b[:64000], np.uint8).reshape(4, 200, 80).transpose(1, 2, 0).reshape(200, 320), "P")
        im.putpalette(bytes(v * 255 // 63 for v in b[64000:]))
        im.convert("RGB").save(f.with_suffix(".png"))
        f.unlink()
    t = {}
    if (d / "RESULT.TXT").exists():
        for l in (d / "RESULT.TXT").read_text().splitlines():
            n, ticks, views, _ = (int(w, 16) for w in l.split())
            t[n] = ticks / 18.2065, views           # the BIOS's clock, which the game's keeps going
    return [f"{(t[b][1] - t[a][1]) / (t[b][0] - t[a][0]):.1f}" if a in t and b in t else "-" for a, b in ((101, 102), (103, 104))]


def speeds(jobs):
    jobs, at, done = list(jobs), {}, {}
    while jobs or at:
        while jobs and len(at) < AT_ONCE:
            j = jobs.pop(0)
            at[j] = *start(*j), time.time()
        for j, (d, p, t) in list(at.items()):
            if p.poll() is None and time.time() - t > 1500:
                p.kill()
                p.wait()
            if p.poll() is not None:
                done[j] = results(d)
                print(j[0], "sound" if j[1] else "silent", "level", j[2][0], "at", *j[2][1:], "walking", done[j][0], "turning", done[j][1], flush=True)
                del at[j]
        time.sleep(1)
    return done


def speed(cpu, sound, *place):
    speeds([(cpu, bool(int(sound)), tuple(map(int, place)))])


def table():
    r = speeds([(c, True, p) for p in PLACES for c in CPUS])
    for p in PLACES:
        print("| level", p[0], "|", " | ".join(" / ".join(r[c, True, p]) for c in CPUS), "|")


if __name__ == "__main__":
    if sys.argv[1:2] not in (["speed"], ["table"]):
        sys.exit(__doc__)
    globals()[sys.argv[1]](*sys.argv[2:])
