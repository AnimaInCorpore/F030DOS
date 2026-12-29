#!/usr/bin/env python3
"""Build TIE Fighter's logo film for the Falcon, play it, or test it.

    python work/falcon_film.py play     the program, in Hatari
    python work/falcon_film.py check    every picture and its colours, read back
                                        from the display, compared with the
                                        recording of DOS (work/dos_capture.py)
    python work/falcon_film.py pace     how long the work for a film frame takes
                                        and when the pictures come, beside DOS
    python work/falcon_film.py build    FILM.TOS only

The program runs in build/falcon/<what>/C with the two files of the game that
it reads.  Needs the patched, cycle-exact Hatari of F030Arcade, its TOS, vasm
and vlink.  Target artefact: no DOS counterpart.
"""
import argparse
import json
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = Path(os.environ.get("F030ARCADE", ROOT.parents[2] / "F030Arcade")) / "third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
DLLS = os.environ.get("UCRT64_BIN", r"C:\msys64\ucrt64\bin")      # Hatari ends without a word if they are missing
ENV = dict(os.environ, PATH=DLLS + os.pathsep + os.environ.get("PATH", ""))
SOURCE = ROOT / "src/target/falcon/film"
GAME = ROOT / "game/SWTieCD/TIECD/RESOURCE"
RECORD = 768 + 64000
TIMER = 2457600 / 64 / 153


def build(what, monitor=""):
    d = ROOT / "build/falcon" / (what + monitor)
    (d / "C/RESOURCE").mkdir(parents=True, exist_ok=True)
    options = {"check": ["-DTAP_ON"], "pace": ["-DPACE_ON"]}.get(what, [])
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE),
                    "-L", str(d / "film.lst"), "-o", str(d / "film.o"), str(SOURCE / "main.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(d / "film.o"), "-b", "ataritos", "-tos-flags", "1",
                    "-e", "_main", "-o", str(d / "C/FILM.TOS")], check=True)
    for f in ("LOGO.LFD", "EMPIRE.LFD"):
        shutil.copy(GAME / f, d / "C/RESOURCE")
    for f in ("TAP.LOG", "TAP.END", "PACE.LOG"):
        (d / "C" / f).unlink(missing_ok=True)
    return d


def hatari(d, monitor, *more):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu",
            "false", "--videl-contention", "true", "--dsp", "none", "--ttram", "0", "--memsize", "4",
            "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit",
            "off", *more, "--harddrive", str(d / "C"), "--auto", "C:\\FILM.TOS"]


def run(d, a):
    env = dict(ENV, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    end = time.time() + a.seconds
    with (d / "hatari.log").open("w") as log:
        p = subprocess.Popen(hatari(d, a.monitor, "--sound", "off", "--fast-forward", "on"),
                             cwd=d / "C", env=env, stdout=log, stderr=subprocess.STDOUT)
        while time.time() < end and p.poll() is None and not (d / "C/TAP.END").exists():
            time.sleep(0.2)
        done = (d / "C/TAP.END").exists()
        if p.poll() is None:
            p.terminate()
            p.wait()
    if not done:
        print("the program did not come to its end; what there is:")
    return done


def chunky(planes):
    """The Falcon's eight planes, sixteen pixels in eight words, a byte a pixel."""
    out = bytearray(64000)
    words = struct.unpack(">32000H", planes)
    for g in range(4000):
        w = words[g * 8:g * 8 + 8]
        if any(w):
            for x in range(16):
                out[g * 16 + x] = sum((w[p] >> 15 - x & 1) << p for p in range(8))
    return bytes(out)


def check(d):
    log = (d / "C/TAP.LOG").read_bytes()
    index = json.loads((ROOT / "build/dos/capture/logo.json").read_text())
    dos = zlib.decompress((ROOT / "build/dos/capture/logo.bin").read_bytes())
    n, bad = len(log) // RECORD, 0
    for i in range(min(n, len(index))):
        colours, pixels = log[i * RECORD:i * RECORD + 768], chunky(log[i * RECORD + 768:(i + 1) * RECORD])
        want = dos[i * RECORD:(i + 1) * RECORD]
        p = [k for k in range(64000) if pixels[k] != want[k]] if pixels != want[:64000] else []
        c = [k for k in range(768) if colours[k] != want[64000 + k]] if colours != want[64000:] else []
        if p or c:
            bad += 1
            if bad <= 10:
                r = index[i]
                print(f"picture {i}, frame {r['frame'] - 1}.{r['step']}: {len(p)} pixels"
                      + (f" from {p[0] % 320},{p[0] // 320}: {pixels[p[0]]} for {want[p[0]]}" if p else "")
                      + f", {len(c)} colour bytes" + (f" from {c[0]}: {colours[c[0]]} for {want[64000 + c[0]]}" if c else ""))
    if n != len(index):
        print(f"{n} pictures, DOS has {len(index)}")
        bad += 1
    print(f"{bad} of {n} pictures differ" if bad else f"logo_f: all {n} pictures and palettes are those of DOS")
    return not bad


def pace(d):
    log = (d / "C/PACE.LOG").read_bytes()
    begin, ready, shown = {}, {}, {}
    for o in range(0, len(log), 16):
        kind, frame, ticks, raw, left = struct.unpack_from(">HHIII", log, o)
        at = (raw + (153 - left) / 153) / TIMER * 1000
        if kind == 2:
            shown.setdefault(frame, []).append(ticks)
        else:
            (begin, ready)[kind][frame] = at
    work = {f: ready[f] - begin[f] for f in ready}
    first = work.pop(0)
    worst = max(work, key=work.get)
    print(f"work for a film frame: {first:.1f} ms for the first, before anything is shown; then mean "
          f"{sum(work.values()) / len(work):.1f} ms, most {work[worst]:.1f} ms in frame {worst}, of the 80.0 ms it has")
    here = {f: shown[f][-1] - shown[f - 1][-1] for f in shown if f}
    dos = dict(json.loads((ROOT / "build/dos/capture/logo.times.json").read_text()))
    print("ticks of 1/250 s from frame to frame, where the Falcon and DOS are not the same:",
          " ".join(f"{f}:{here[f]}/{dos[f]}" for f in here if here[f] != dos[f]))
    total, want = sum(here.values()), sum(dos.values())
    print(f"frames 1 to {max(here)}: {total} ticks, DOS {want}")
    late = [f for f in here if 1 < f and work[f] > 80]
    if late or abs(total - want) > 20:
        print("too slow in frames", late)
        return False
    return True


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("what", choices=("build", "play", "check", "pace"))
    a.add_argument("--monitor", choices=("rgb", "vga", "tv"), default="vga")
    a.add_argument("--seconds", type=float, default=30)
    a = a.parse_args()
    d = build(a.what, "-" + a.monitor)
    if a.what == "build":
        print(d / "C/FILM.TOS")
    elif a.what == "play":
        subprocess.run(hatari(d, a.monitor), cwd=d / "C", env=ENV)
    else:
        done = run(d, a)
        good = {"check": check, "pace": pace}[a.what](d)
        sys.exit(not (done and good))


if __name__ == "__main__":
    main()
