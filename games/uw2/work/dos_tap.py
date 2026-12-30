#!/usr/bin/env python3
"""Run UW2.EXE in DOSBox with chosen functions recorded: the DOS oracle for
routes that need every step, not a screenshot.

The original is never changed.  A copy goes to build/dos/<name>/C with the
three-byte prologue of each hooked function (`push bp / mov bp,sp`) replaced
by `int 80h+id / nop`; work/dostap/uwtap.s (resident, loaded first) answers
those interrupts, writes one record per hit to C:\\TAP.LOG and carries out the
prologue.  The game's clock is held while it writes, so ticks between records
are the game's own.

    python work/dos_tap.py cs000 --set cutscene_play=0 --end cutscene_play:2
    python work/dos_tap.py cs000 --list            # read a finished log

--set gives a function another first argument on its first call: the title
sequence, cutscene 9, becomes any other one.  --end closes the log at the
n-th call of a function; the run stops there.  --mouse is a script for the
mouse, "tick:x,y,buttons" for every move; the recorder then answers INT 33h.
--keys types keys: AUTOTYPE's arguments, wait, pace and names.  What the game
read of both is recorded, id 31 and 60.

Needs DOSBox Staging (DOSBOX=), binutils `as`/`objcopy` for i386, and the
extracted game under work/extracted.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "work/extracted"
OUT = ROOT / "build/dos"
SHA = "b07d9fde7bfb8a44e0c75388ad1bbbcd99207841f056f711a78ea51af90ea120"
PAL, DIRTY, SCREEN, ARGS, LAST, QUIET = 1, 2, 4, 8, 16, 32
HEAD = struct.Struct("<2sBBI2H4H8HIII")

# id: (file offset in UW2.EXE, name, flags)
OPENING = {
    0: (0x9A5A0, "picture_show", 0),
    1: (0x8AD51, "palette_load", 0),
    2: (0x8ADF3, "fade_out", 0),
    3: (0x8AF10, "fade_in", 0),
    4: (0x22B0E, "dac_set", PAL),
    5: (0x7CFA, "page_show", DIRTY),
    6: (0x7D36, "page_flip", 0),
    7: (0x80CF, "pan", DIRTY),
    8: (0x808A, "split", DIRTY),
    9: (0x1EC8B, "event_pump", SCREEN | QUIET),
    10: (0x82B35, "cutscene_play", 0),
    11: (0x828E3, "cutscene_run", 0),
    12: (0x82637, "chunk_play", 0),
    13: (0x820C9, "page_play", 0),
    14: (0x812EB, "subtitle_draw", DIRTY),
    15: (0x83150, "lback_load", DIRTY),
    16: (0x8160F, "delta_draw", DIRTY),
    17: (0x8612, "blit", DIRTY),
    18: (0x8A1F1, "fatal_error", 0),
    19: (0x98FD8, "main_menu", 0),
    20: (0x98E8C, "buttons_draw", DIRTY),
    21: (0x994EC, "menu_choose", 0),
    22: (0x2239A, "music_track", 0),
    23: (0x8AC7B, "font_load", 0),
    24: (0x8342, "rect", DIRTY),
    25: (0x838C, "rect2", DIRTY),
    26: (0x81A7, "page_copy", DIRTY),
    27: (0x8111, "clip", 0),
    28: (0x7ABD, "text", DIRTY),
    29: (0x1E2F5, "event_pending", 0),
}
HANDLERS = [0x809A8, 0x80BBD, 0x80BCC, 0x80BD4, 0x80C48, 0x80C89, 0x80C97, 0x80CAB, 0x80CD9,
            0x80DBC, 0x80DF0, 0x80E24, 0x80E5D, 0x80D4A, 0x80C01, 0x80E7B, 0x80E82, 0x80ED5,
            0x80F91, 0x80F99, 0x81043, 0x810A7, 0x810E5, 0x81103, 0x80961, 0x80982, 0x80959,
            0x8076E]
for n, at in enumerate(HANDLERS):
    OPENING[32 + n] = (at, f"cmd{n}", ARGS)

READ = {31: "mouse", 60: "key"}
KEY = 0x2463B, bytes((0x8A, 0xA7, 0x10, 0x00))          # mov ah,[bx+10h] of the key reader

CONF = """[sdl]
output = texture
fullscreen = false
[dosbox]
machine = svga_s3
memsize = 16
[cpu]
core = normal
cpu_cycles = {cycles}
[dos]
ems = true
xms = true
[mixer]
nosound = true
[sblaster]
sbtype = none
oplmode = none
[speaker]
pcspeaker = off
[midi]
mididevice = none
[autoexec]
@echo off
mount c "{c}"
c:
UWTAP.COM
{keys}
UW2.EXE
exit
"""


def tool(name):
    return os.environ.get(name.upper(), name)


def build(name, hooks, last, planes, sets=(), mice=()):
    """The copy of the game with its hooks, and the recorder with its table."""
    import hashlib
    work = OUT / name
    shutil.rmtree(work, ignore_errors=True)
    c = work / "C"
    c.mkdir(parents=True)
    for disk in sorted(GAME.iterdir()):
        shutil.copytree(disk, c, dirs_exist_ok=True)
    exe = bytearray((c / "UW2.EXE").read_bytes())
    if hashlib.sha256(exe).hexdigest() != SHA:
        sys.exit("UW2.EXE is not the version this project works from")
    for k, (at, label, _) in hooks.items():
        if exe[at:at + 3] != b"\x55\x8b\xec":
            sys.exit(f"{label} at {at:#x} does not begin push bp / mov bp,sp")
        exe[at:at + 3] = bytes((0xCD, 0x80 + k, 0x90))
    at, code = KEY
    if exe[at:at + 4] != code:
        sys.exit(f"the key reader is not at {at:#x}")
    exe[at:at + 4] = 0xCD, 0x80 + 60, 0x90, 0x90
    (c / "UW2.EXE").write_bytes(exe)
    subprocess.run([tool("as"), "--32", "-o", str(work / "tap.o"), str(ROOT / "work/dostap/uwtap.s")], check=True)
    subprocess.run([tool("objcopy"), "-O", "binary", "-j", ".text", str(work / "tap.o"), str(work / "tap.com")],
                   check=True)
    com = bytearray((work / "tap.com").read_bytes())
    t = com.index(b"UWTAPCFG") + 8
    for k, (_, _, flags) in hooks.items():
        com[t + k] = flags
    ids = [k for k, _ in sets] + [0xFF] * (2 - len(sets))
    vals = [v for _, v in sets] + [0] * (2 - len(sets))
    struct.pack_into("<7H", com, t + 64, last, 0, planes, *ids, *vals)
    for i, (tick, x, y, buttons) in enumerate(mice):
        struct.pack_into("<IhhH", com, t + 78 + i * 10, tick, x, y, buttons)
    (c / "UWTAP.COM").write_bytes(com)
    return work


def run(work, seconds, cycles, keys):
    conf = work / "dosbox.conf"
    conf.write_text(CONF.format(c=(work / "C").as_posix(), cycles=cycles,
                                keys=f"autotype -w {keys[0]} -p {keys[1]} {' '.join(keys[2:])}" if keys else ""))
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    p = subprocess.Popen([tool("dosbox"), "--noprimaryconf", "--nolocalconf", "--conf", str(conf)],
                         env=env, cwd=work, stdout=(work / "dosbox.log").open("w"), stderr=subprocess.STDOUT)
    end = time.time() + seconds
    done = work / "C/TAP.END"
    while time.time() < end and p.poll() is None and not done.exists():
        time.sleep(0.5)
    how = ("the route's end was reached" if done.exists() else
           "DOSBox ended by itself" if p.poll() is not None else "stopped after the time limit")
    if p.poll() is None:
        p.terminate()
        p.wait()
    print(how, "-", (work / "C/TAP.LOG").stat().st_size, "bytes recorded")


def records(path):
    """Every record: (id, tick, args, registers, payload)."""
    d = path.read_bytes()
    o = 0
    while o + HEAD.size <= len(d):
        f = HEAD.unpack_from(d, o)
        if f[0] != b"TP":
            raise SystemExit(f"{path}: no record at {o:#x}")
        o += HEAD.size
        n = f[19]
        if o + n > len(d):
            break
        yield {"id": f[1], "kind": f[2], "tick": f[3], "ret": f[4:6], "regs": f[6:10], "args": f[10:18],
               "bios": f[18], "seq": f[20], "data": d[o:o + n]}
        o += n


def main():
    a = argparse.ArgumentParser()
    a.add_argument("name")
    a.add_argument("--seconds", type=int, default=60)
    a.add_argument("--cycles", default="25000")
    a.add_argument("--planes", type=lambda v: int(v, 0), default=0x8000)
    a.add_argument("--set", action="append", default=[], metavar="FUNCTION=VALUE")
    a.add_argument("--end", metavar="FUNCTION:N")
    a.add_argument("--mouse", help="tick:x,y,buttons ...")
    a.add_argument("--keys", help="WAIT PACE KEY ...")
    a.add_argument("--list", action="store_true")
    a.add_argument("--limit", type=int, default=0)
    a = a.parse_args()
    work = OUT / a.name
    if not a.list:
        named = {v[1]: k for k, v in OPENING.items()}
        hooks, last = dict(OPENING), 0xFFFF
        if a.end:
            f, last = a.end.split(":")
            at, label, flags = hooks[named[f]]
            hooks[named[f]] = (at, label, flags | LAST)
        sets = [(named[v.split("=")[0]], int(v.split("=")[1], 0)) for v in a.set]
        mice = [tuple(int(n) for n in v.replace(":", ",").split(",")) for v in (a.mouse or "").split()]
        if len(mice) > 16:
            sys.exit("the mouse's script has room for 16 moves")
        work = build(a.name, hooks, int(last), a.planes, sets, mice)
        run(work, a.seconds, a.cycles, (a.keys or "").split())
    n = 0
    for r in records(work / "C/TAP.LOG"):
        label = READ.get(r["id"]) or OPENING[r["id"]][1]
        extra = f"  +{len(r['data'])}" if r["data"] else ""
        print(f"{r['seq']:6d} {r['tick']:7d} {label:14s} " + " ".join(f"{v:04x}" for v in r["args"]) + extra)
        n += 1
        if a.limit and n >= a.limit:
            break


if __name__ == "__main__":
    main()
