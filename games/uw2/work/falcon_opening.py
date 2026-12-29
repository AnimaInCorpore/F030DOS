#!/usr/bin/env python3
"""Build UW2's opening for the Falcon, play it, or record it for the check.

    python work/falcon_opening.py play              the program, in Hatari
    python work/falcon_opening.py check [scene...]  test builds that record what
                                                    they do, compared with the
                                                    JavaScript reference by
                                                    work/opening_check.mjs
    python work/falcon_opening.py pace [scene...]   how long every part of a
                                                    scene takes here and in the
                                                    recording of DOS
    python work/falcon_opening.py build             OPENING.TOS only

Scenes: title cs000 cs001 cs012 menu input, as in work/dos_tap.py's recordings.
`input` gets the keys and the mouse of the recording at the same ticks.
The program runs in a copy of the game's folder, build/falcon/opening/<name>/C.
Needs the patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink,
and node.  Target artefact: no DOS counterpart.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from dos_tap import OPENING, READ, records

ROOT = Path(__file__).resolve().parent.parent
TOOLS = Path(os.environ.get("F030ARCADE", ROOT.parents[2] / "F030Arcade")) / "third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
OUT = ROOT / "build/falcon/opening"
SOURCE = ROOT / "src/target/falcon/opening"
# first cutscene, intro before the menu, the call that ends the recording
SCENES = {"title": (9, 1, 10, 2), "cs000": (0, 1, 10, 2), "cs001": (1, 1, 10, 2), "cs012": (10, 1, 10, 2),
          "menu": (3, 0, 9, 2), "input": (3, 0, 21, 3)}


def assemble(name, options=()):
    d = OUT / name
    d.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE), "-I", str(d),
                    "-L", str(d / "opening.lst"), "-o", str(d / "opening.o"), str(SOURCE / "main.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(d / "opening.o"), "-b", "ataritos", "-tos-flags", "1",
                    "-e", "_main", "-o", str(d / "OPENING.TOS")], check=True)
    return d


def folder(d):
    c = d / "C"
    if not (c / "UW2.EXE").exists():
        for disk in sorted((ROOT / "work/extracted").iterdir()):
            shutil.copytree(disk, c, dirs_exist_ok=True)
    shutil.copy(d / "OPENING.TOS", c)
    for f in ("TAP.LOG", "TAP.END"):
        (c / f).unlink(missing_ok=True)
    return c


def hatari(c, monitor, memory, *more):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu",
            "false", "--videl-contention", "true", "--dsp", "none", "--ttram", "0", "--memsize", str(memory),
            "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit",
            "off", *more, "--harddrive", str(c), "--auto", "C:\\OPENING.TOS"]


def parts(path, order):
    """Ticks from the first cutscene_play to every call that begins a part, and the pictures before it."""
    data, o, out, start, drawn = path.read_bytes(), 0, [], None, 0
    while o + 48 <= len(data):
        label = OPENING.get(data[o + 2], (0, ""))[1]
        tick, size = struct.unpack_from(order + "I", data, o + 4)[0], struct.unpack_from(order + "I", data, o + 40)[0]
        start = tick if start is None and label == "cutscene_play" else start
        drawn += label in ("delta_draw", "blit", "pan")
        if start is not None and label in ("cutscene_play", "chunk_play", "page_play", "fade_in", "fade_out", "main_menu"):
            out.append((label, tick - start, drawn))
        o += 48 + size
    return out


def pace(name, d, detail):
    dos, here = parts(ROOT / "build/dos" / name / "C/TAP.LOG", "<"), parts(d / "C/TAP.LOG", ">")
    lines, before = [], (0, 0, 0)
    for (label, a, drawn), (other, b, _) in zip(dos, here):
        if label != other:
            return f"{name}: DOS has {label}, the Falcon {other}", False
        if detail or abs((b - before[1]) - (a - before[0])) > 25:
            lines.append(f"    until {label:13s} {drawn - before[2]:4d} pictures and pans: "
                         f"DOS {(a - before[0]) / 256:6.2f} s, Falcon {(b - before[1]) / 256:6.2f} s")
        before = a, b, drawn
    return "\n".join([f"{name}: DOS {before[0] / 256:.1f} s, Falcon {before[1] / 256:.1f} s"] + lines), len(dos) == len(here)


def script(name, d):
    """What the game read of the keyboard and the mouse in DOS, for tap.s; true if there was something."""
    lines = []
    for r in records(ROOT / "build/dos" / name / "C/TAP.LOG"):
        if r["id"] in READ:
            x, y, buttons = r["args"][:3]
            lines.append(f"        dc.l    {r['tick']}\n        dc.w    {int(READ[r['id']] == 'mouse')},{x},{y},{buttons}\n")
    (d / "input.i").write_text("".join(lines) + "        dc.l    -1\n")
    return bool(lines)


def record(name, a):
    title, scenes, last, count = SCENES[name]
    options = ["-DTAP_ON", f"-DTITLE={title}", f"-DSCENES={scenes}", f"-DTAP_LAST={last}", f"-DTAP_COUNT={count}"]
    if a.what == "pace":
        options.append("-DTAP_PACE")
    d = OUT / (name + "-pace" * (a.what == "pace"))
    d.mkdir(parents=True, exist_ok=True)
    if script(name, d):
        options.append("-DTAP_INPUT")
    assemble(d.name, options)
    c = folder(d)
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    start = time.time()
    with (d / "hatari.log").open("w") as log:
        p = subprocess.Popen(hatari(c, a.monitor, a.memory, "--sound", "off", "--fast-forward", "on"),
                             cwd=c, env=env, stdout=log, stderr=subprocess.STDOUT)
        while time.time() - start < a.seconds and p.poll() is None and not (c / "TAP.END").exists():
            time.sleep(0.5)
        how = "" if (c / "TAP.END").exists() else "stopped before its end; "
        if p.poll() is None:
            p.terminate()
            p.wait()
    if a.what == "pace":
        text, good = pace(name, d, a.detail)
        return how + text, good and not how
    r = subprocess.run(["node", str(ROOT / "work/opening_check.mjs"), "--falcon", name], capture_output=True, text=True)
    return f"{how}{(r.stdout + r.stderr).strip()} [{time.time() - start:.0f} s]", not how and r.returncode == 0


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("what", choices=("build", "play", "check", "pace"))
    a.add_argument("scene", nargs="*")
    a.add_argument("--monitor", default="rgb", choices=("rgb", "vga"))
    a.add_argument("--memory", type=int, default=4)
    a.add_argument("--seconds", type=int, default=100, help="of this computer's time for one recording")
    a.add_argument("--detail", action="store_true", help="pace: every part, not only those that differ")
    a.add_argument("--jobs", type=int, default=6)
    a = a.parse_args()
    if a.what in ("check", "pace"):
        with ThreadPoolExecutor(a.jobs) as pool:
            good = True
            for text, ok in pool.map(lambda n: record(n, a), a.scene or SCENES):
                print(text, flush=True)
                good &= ok
        sys.exit(not good)
    d = assemble("play")
    print(d / "OPENING.TOS", (d / "OPENING.TOS").stat().st_size, "bytes")
    if a.what == "play":
        c = folder(d)
        subprocess.run(hatari(c, a.monitor, a.memory), cwd=c)


if __name__ == "__main__":
    main()
