"""PANZER.EXE itself on a PC of its time, in 86Box: how long does the original take where we take long?

    python translate/box86.py falcon [N]        the clicks of clicks() on the Falcon, in Hatari, N times; MONITOR=rgb: on a television,
                                                SWITCH=8: without music and effects
    python translate/box86.py pc CPU [CPU ...]  the same on a PC; CPU is one of CPUS; DISK=1994_4500rpm for a hard disk that
                                                takes time, as Hatari's does not.  Without sound the game does not get to
                                                its menu in this set-up; why has not been looked into
    python translate/box86.py table             all of CPUS and the Falcon

The machine: an OPTi 495SX board with 128K of cache, 8 MB, ET4000AX with 1 MB and the game's own UNIVBE, a Sound Blaster Pro.
ROMs, FreeDOS and the disk's first sector are those of ../uw2/translate/box86.py, which says what has to be in its build/box86.
pc/pgtest.s plays the steps.  While the game computes or draws it does not ask for keys: a time goes from the press of the
button to the end of the last pause in its asking that is longer than 0.15 s, and then 1.5 s have to pass without one.
86Box counts the processor's cycles instruction by instruction from tables: good for a comparison, not to the cycle.
Target artefact: no DOS counterpart.
"""
import functools
import os
import shutil
import statistics
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
BOX = ROOT / "build/box86"
UW2 = ROOT.parent / "uw2"
PARTS = Path(os.environ.get("BOX86_PARTS", UW2 / "build/box86"))
BIN = Path(os.environ.get("UCRT64", "C:/msys64/ucrt64/bin"))
SECTORS = 130 * 16 * 63
CPUS = {"386DX/16": ("i386dx", 16000000, 1), "386DX/33": ("i386dx", 33333333, 1), "386DX/40": ("am386dx", 40000000, 1),
        "486DX/33": ("i486dx", 33333333, 1), "486DX2/66": ("i486dx2", 66666666, 2)}
AT_ONCE = 5
RATE = 128                      # pgtest.s's clock
UNITS = ((230, 300), (95, 322), (140, 395), (95, 370), (230, 350))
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

[Sound Blaster Pro v2]
base = 0220
irq = 5
dma = 1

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
hdd_01_speed = {disk}

[Floppy and CD-ROM drives]
fdd_01_type = none
fdd_02_type = none

[Other peripherals]
unittester_enabled = 1
"""


def clicks(s):
    """Gives [(what, its first step, its last)]: the time between the two is what the click took."""
    marks = []

    def until(name, a):
        s.step(7, 150, 2500)
        marks.append((name, a, len(s.steps) - 1))

    def click(name, x, y):
        s.step(4, x, y)
        s.step(1, 30)
        s.step(4, x, y, 1)
        a = len(s.steps) - 1
        s.step(1, 10)
        s.step(4, x, y)
        until(name, a)

    def nothing():
        s.step(1, 1)
        a = len(s.steps) - 1
        s.step(1, 10)
        s.step(1, 1)
        until("no click at all", a)

    s.wait(6000)
    for _ in range(3):
        s.press(" ", 0x39, 3000)
    s.wait(12000)
    s.shot("menu")
    click("the list of scenarios", 609, 143)
    s.shot("list")
    click("choosing Poland", 147, 245)
    s.tap(147, 453, 9000)                       # not measured up to the map: a song fades meanwhile, and the game asks
    s.press(" ", 0x39, 11000)
    s.press(" ", 0x39, 9000)
    s.step(4, 300, 200)                         # the pointer is not to be in the picture of the button
    s.wait(2000)
    s.step(6)
    s.shot("map")
    for _ in range(3):
        nothing()
    for x, y in UNITS:
        click("choosing a unit", x, y)
        s.shot("unit")
        click("leaving it", 609, 430)
    click("choosing a unit", 230, 300)
    click("moving it", 275, 275)
    s.shot("moved")
    click("leaving it", 609, 430)
    s.step(4, 609, 430)                         # the end of the turn: until END is back on its button
    s.step(1, 30)
    s.step(4, 609, 430, 1)
    s.step(1, 20)
    s.step(4, 609, 430)
    s.wait(1500)
    s.step(4, 609, 118, 1)
    a = len(s.steps) - 1
    s.step(1, 20)
    s.step(4, 609, 118)
    s.step(1, 50)
    s.step(6, 25, 360)
    marks.append(("the other side's turn", a, len(s.steps) - 1))
    s.wait(1000)
    s.shot("turn2")
    click("choosing a unit", 275, 228)          # the map has moved a row; that it can move again shows that a turn has passed
    s.shot("unit")
    return marks


def program(source, name, at):
    o = BOX / name
    o.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(BIN / "as.exe"), "--32", "-o", f"{o}.o", str(source)], check=True)
    subprocess.run([str(BIN / "ld.exe"), "-m", "i386pe", "--image-base", "0", "-Ttext", hex(at), "-e", "_start", "-o", f"{o}.tmp", f"{o}.o"],
                   check=True, stderr=subprocess.DEVNULL)
    subprocess.run([str(BIN / "objcopy.exe"), "-O", "binary", "-j", ".text", f"{o}.tmp", f"{o}.bin"], check=True)
    return Path(f"{o}.bin").read_bytes()


def mtools(d, *a, **k):
    return subprocess.run([str(BIN / "mtools.exe"), "-c", *a], cwd=d, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"), **k)


def disk(d, steps, test, boot):
    """A hard disk that starts DOS and then the game, as PG.BAT does."""
    img, part = d / "c.img", f"c.img@@{63 * 512}"
    img.write_bytes(bytes(SECTORS * 512))
    mtools(d, "mformat", "-i", part, "-T", str(SECTORS - 63), "-h", "16", "-s", "63", "-H", "63", "::", check=True)
    t = d / "files"
    shutil.rmtree(t, ignore_errors=True)
    t.mkdir()
    kernel = (PARTS / "x/kernel/bin/kernel.sys").read_bytes()
    (t / "KERNEL.SYS").write_bytes(kernel)
    shutil.copy(PARTS / "x/freecom/xmsswap/command.com", t / "COMMAND.COM")
    (t / "FDCONFIG.SYS").write_bytes(b"FILES=50\r\nBUFFERS=30\r\nLASTDRIVE=E\r\nSHELL=C:\\COMMAND.COM C:\\ /E:512 /P=C:\\AUTOEXEC.BAT\r\n")
    (t / "AUTOEXEC.BAT").write_bytes(b"@ECHO OFF\r\nPATH C:\\\r\nCD \\PG\\EXE\r\nUNIVBE\r\nPGTEST\r\n")
    for f in ("KERNEL.SYS", "COMMAND.COM", "FDCONFIG.SYS", "AUTOEXEC.BAT"):
        mtools(d, "mcopy", "-i", part, f"files/{f}", "::", check=True)
    shutil.copytree(ROOT / "game", t / "PG")
    (t / "PG/EXE/PGTEST.COM").write_bytes(test)
    (t / "PG/EXE/PG.KEY").write_bytes(steps)
    mtools(d, "mcopy", "-s", "-i", part, "files/PG", "::", check=True)
    shutil.rmtree(t)
    b, n = bytearray(img.read_bytes()), (len(kernel) + 511) // 512
    at = b.index(kernel[:512], 63 * 512)
    assert at % 512 == 0 and b[at:at + len(kernel)] == kernel, "the kernel is not in one piece"
    boot = bytearray(boot)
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


def same(d, pics):
    """Do the pictures show what they should: a unit's menu each time, and the map's own before and after?  The name of
    the menu stands above the buttons."""
    import numpy as np
    from PIL import Image
    kind = {}
    for name, f in pics:
        kind.setdefault(name, []).append(np.array(Image.open(d / f).convert("L")).astype(int)[50:82, 590:630])
    unit, menu = kind["unit"][0], kind["map"][0]
    near = lambda a, b: abs(a - b).mean() < 6
    wrong = [f"{n} {k + 1}" for n, v in kind.items() for k, a in enumerate(v)
             if n in ("unit", "moved") and not near(a, unit) or n in ("map", "turn2") and not near(a, menu)]
    if wrong or near(unit, menu):
        print("THE CLICKS WENT ASTRAY:", ", ".join(wrong) or "no unit")
    return not wrong


def pictures(d):
    from PIL import Image
    for f in d.glob("SHOT*.BIN"):
        b = f.read_bytes()
        if len(b) == 307968:
            im = Image.frombytes("P", (640, 480), b[:307200])
            im.putpalette(bytes(v * 255 // 63 for v in b[307200:]))
            im.convert("RGB").save(f.with_suffix(".png"))
        f.unlink()


@functools.cache
def programs():
    return program(HERE / "pc/pgtest.s", "pgtest", 0x100), program(UW2 / "translate/pc/boot.s", "boot", 0)


def pc(cpu, speed="ramdisk", limit=600):
    import hatari
    s = hatari.Session("box86")
    marks = clicks(s)
    assert len(s.steps) < 512
    test, boot = programs()
    d = BOX / f"{cpu.replace('/', '-')}_{speed}"
    shutil.rmtree(d, ignore_errors=True)
    d.mkdir(parents=True)
    disk(d, b"".join(struct.pack("<4H", *q) for q in s.steps) + bytes(8), test, boot)
    family, hz, multi = CPUS[cpu]
    fpu = family.startswith("i486")
    (d / "86box.cfg").write_text(CFG.format(family=family, speed=hz, multi=multi, fpu="internal" if fpu else "none", disk=speed))
    nvram(d / "nvr/ami495.nvr", fpu)
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7                              # small, and not in front
    p = subprocess.Popen([str(BIN / "86Box.exe"), "-P", str(d), "-R", str(PARTS / "roms"), "-N"], cwd=d, startupinfo=si,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        p.wait(limit)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        print(cpu, "did not come to its end")
    for g in ("TIMES.BIN", "SHOT*.BIN"):
        mtools(d, "mcopy", "-n", "-i", f"c.img@@{63 * 512}", f"::{g}", ".", stderr=subprocess.DEVNULL)
    pictures(d)
    same(d, [(n, f"SHOT{chr(64 + k)}.png") for k, n in sorted(s.names.items())])
    if not (d / "TIMES.BIN").exists():
        return {}
    t = struct.unpack("<512L", (d / "TIMES.BIN").read_bytes())
    return taken(marks, [x / RATE for x in t], len(s.steps))


def falcon():
    import hatari
    s = hatari.Session("box86" + "".join(f"-{k}{os.environ[k]}".lower() for k in ("SWITCH", "MONITOR") if k in os.environ), True)
    marks = clicks(s)
    d = s.run(200 * 60, monitor=os.environ.get("MONITOR", "vga"))
    same(d, [(n, f"{k:03d}-game.png") for k, n in sorted(s.names.items())])
    return taken(marks, [x / 100 for x in s.times], len(s.steps))


def taken(marks, t, n):
    """Seconds, by name; those that came more than once in a list."""
    r = {}
    if not all(t[:n]):
        print("only", next(k for k, x in enumerate(t[:n]) if not x), "of", n, "steps")
    for name, a, b in marks:
        if t[b]:
            r.setdefault(name, []).append(max(0, t[b] - t[a]))
    return r


def show(who, r):
    print(who + ":", "; ".join(f"{k} " + " ".join(f"{x:.2f}" for x in v) for k, v in r.items()), flush=True)
    return r


def table():
    programs()
    with ThreadPoolExecutor(AT_ONCE) as pool:
        own = pool.submit(falcon)
        rs = dict(zip(CPUS, pool.map(pc, CPUS)))
        rs = {"Falcon": own.result(), **rs}
    for k, r in rs.items():
        show(k, r)
    print("|", " | ".join(["", *rs]), "|")
    for name in rs["Falcon"]:
        print("|", " | ".join([name, *(f"{statistics.median(r[name]):.1f}" if name in r else "-" for r in rs.values())]), "|")


if __name__ == "__main__":
    what = sys.argv[1:2]
    if what == ["falcon"]:
        for k in range(int(sys.argv[2]) if sys.argv[2:] else 1):
            show("Falcon", falcon())
    elif what == ["pc"] and sys.argv[2:]:
        programs()
        with ThreadPoolExecutor(AT_ONCE) as pool:
            list(pool.map(lambda c: show(c, pc(c, os.environ.get("DISK", "ramdisk"))), sys.argv[2:]))
    elif what == ["table"]:
        table()
    else:
        sys.exit(__doc__)
