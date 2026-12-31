#!/usr/bin/env python3
"""Scenes of the flight on the Falcon: the DSP finds and the 68030 draws them
(src/target/falcon/flight), in the patched, cycle-exact Hatari of F030Arcade.

    python work/falcon_flight.py check [RECORDING ...]    every frame with its own memory of the recordings
                                                          of work/dos_flight.py: each pixel beside the
                                                          JavaScript reference, and how long it takes
    python work/falcon_flight.py show [RECORDING ...]     them one after the other in a window, with the
                                                          game's colours; a key ends it

What a frame takes is from its first word to the DSP to the last pixel.  Not in it: the meshes that the DSP has
from the frame before, the game itself, turning sprites, planets and stars into the back buffer, the cockpit.  In a test
the colours are numbers of their own, so that no two shades look alike.  SCENE_OPTIONS=-DSCENE_FAST: see scene.s.  Target artefact: no DOS counterpart.
"""
import argparse
import os
import struct
import subprocess
import sys
import time
from array import array
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import flight_dsp
from dsp_program import OUT, ROOT, THIRD

W, H = 320, 189
SOURCE, RUNS = ROOT / "src/target/falcon/flight", ROOT / "build/falcon"


def hatari():
    for p in (os.environ.get("HATARI"), THIRD / "hatari/build/src/hatari", THIRD / "hatari/build-ucrt64/src/hatari.exe"):
        if p and Path(p).exists():
            return str(p)
    raise SystemExit("no Hatari: set HATARI")


def scenes(name, colours):
    """What work/flight_dsp.mjs makes of a recording for the Falcon"""
    path = OUT / f"scenes-{colours}-{name}.dat"
    made_of = [ROOT / "work/flight_dsp.mjs", ROOT / "browser/tie-flight.js", flight_dsp.PROGRAM.source, ROOT / f"build/dos/flight/{name}.json"]
    if not path.exists() or path.stat().st_mtime < max(p.stat().st_mtime for p in made_of):
        if subprocess.run(["node", str(made_of[0]), name, str(path)], env=dict(os.environ, FLIGHT_FALCON=colours)).returncode:
            raise SystemExit(f"{made_of[0].name} did not get through {name}")
    return path


def build(what, *options):
    d = RUNS / f"flight-{what}"
    (d / "C").mkdir(parents=True, exist_ok=True)
    subprocess.run([str(THIRD / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE), "-I", str(OUT),
                    "-L", str(d / "trial.lst"), "-o", str(d / "trial.o"), str(SOURCE / "trial.s")], check=True)
    subprocess.run([str(THIRD / "vlink/vlink"), str(d / "trial.o"), "-b", "ataritos", "-tos-flags", "1", "-e", "start",
                    "-o", str(d / "C/FLIGHT.TOS")], check=True)
    for f in ("RESULT.BIN", "END.BIN"):
        (d / "C" / f).unlink(missing_ok=True)
    return d


def command(d, *more):
    return [hatari(), "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
            "--videl-contention", "true", "--dsp", "emu", "--ttram", "0", "--memsize", "4", "--monitor", "rgb",
            "--tos", os.environ.get("TOS", str(THIRD / "tos/tos402.img")), "--fast-boot", "true", "--patch-tos", "true",
            "--confirm-quit", "off", *more, "--harddrive", str(d / "C"), "--auto", "C:\\FLIGHT.TOS"]


def run(name, colours="test"):
    """did it come to its end, [(send, all, asked, picture)] of a recording's frames"""
    d = build(name, *(os.environ.get("SCENE_OPTIONS", "").split()))
    (d / "C/SCENES.DAT").write_bytes(scenes(name, colours).read_bytes())
    result, size = d / "C/RESULT.BIN", (0, time.time())
    with (d / "hatari.log").open("w") as log:
        p = subprocess.Popen(command(d, "--sound", "off", "--fast-forward", "on", "--alert-level", "fatal"), cwd=d / "C", stdout=log,
                             stderr=subprocess.STDOUT, env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"))
        while p.poll() is None and not (d / "C/END.BIN").exists() and time.time() < size[1] + 40:   # or nothing more comes
            time.sleep(.2)
            now = result.stat().st_size if result.exists() else 0
            size = (now, time.time()) if now != size[0] else size
        done = (d / "C/END.BIN").exists()
        p.terminate()
        p.wait()
    got, record, frames = result.read_bytes() if result.exists() else b"", 12 + 2 * W * H, []
    for at in range(0, len(got) - record + 1, record):
        picture = array("H", got[at + 12:at + record])
        if sys.byteorder == "little":
            picture.byteswap()
        frames.append((*struct.unpack(">3I", got[at:at + 12]), picture))
    result.unlink(missing_ok=True)
    return done, frames


def wanted(name):
    """[(frame, pixels, may space be missing)]: what work/flight_dsp.py checks the DSP with"""
    c, i, out = array("I", flight_dsp.cases(name).read_bytes()), 2, []
    while i < len(c):
        if c[i] == 1:
            i += 2 + c[i + 1]
            continue
        if c[i] == 4:
            i += 2
            continue
        at = i + 5 + 7 * c[i + 4] + 2 * H
        out.append((c[i + 1], c[at:at + W * H], c[i + 2]))
        i = at + W * H
    return out


BACK = array("H", (0x8000 | i * 7 & 0x7FFF for i in range(W * H)))


def wrong(seen, want, left):
    """How many pixels are not what they have to be: 0 none, else a kind << 24: see work/pc/flight56.c"""
    known, bad = {}, 0
    for s, v, b in zip(seen, want, BACK):
        right = known.get(v << 16 | s)
        if right is None:
            kind, shade = v >> 24, s - (0x1000 + 32 * (v >> 16 & 255) + (v & 255))
            right = known[v << 16 | s] = (s == 0 if not kind else s == v & 0xFFFF if kind == 1 else 2 if kind == 2 else
                                          abs(shade) <= 1 if kind == 3 else shade == 0) or bool(left and v == 0x10000FB and not s)
        if right is not True and (not right or s != b):
            bad += 1
    return bad


def one(name):
    """(what is wrong, [(ms from the first word to the last pixel, ms until the scan, pixels, name, frame)]) of a recording"""
    said, frames, want = [], [], wanted(name)
    done, got = run(name)
    if not done or len(got) != len(want):
        said.append(f"{name}: only {len(got)} of {len(want)} frames")
    for (n, pixels, left), (send, all_, asked, seen) in zip(want, got):
        w = wrong(seen, pixels, left)
        if w or asked >> 16:
            said.append(f"{name} {n}: {w} pixels wrong" + ("" if not asked >> 16 else ", no room for the edges" if asked >> 17 else
                                                           ", a question without an answer"))
        frames.append((all_ / 38.4, send / 38.4, W * H - seen.count(0), name, n))
    return said, frames


def check(names):
    with ProcessPoolExecutor(4) as pool:                    # the longest first
        found = dict(zip(order := sorted(names, key=lambda n: -(ROOT / f"build/dos/flight/{n}.mem").stat().st_size), pool.map(one, order)))
    said, everything = [s for n in names for s in found[n][0]], [f for n in names for f in found[n][1]]
    print("\n".join(said[:40]), end="\n" if said else "")
    bad = len(said)
    everything.sort()
    mean = lambda k, part: sum(e[k] for e in part) / max(1, len(part))
    print(f"{len(everything)} frames, {bad} not right.  ms from the first word to the last pixel, and until the scan:")
    for what, part in (("median", .5), ("90 %", .9), ("95 %", .95), ("longest", 1)):
        a, s, p, name, n = everything[min(len(everything) - 1, int(part * len(everything)))]
        print(f"    {what:8} {a:6.1f}  {s:6.1f}   {p:6d} pixels   {name} {n}")
    print(f"    mean     {mean(0, everything):6.1f}  {mean(1, everything):6.1f}   {mean(2, everything):6.0f} pixels")
    for name in names:
        if part := [e for e in everything if e[3] == name]:
            print(f"    {name:28} {len(part):3d} frames, mean {mean(0, part):5.1f}, longest {part[-1][0]:5.1f}")
    (OUT / "falcon.txt").write_text("".join(f"{a:.2f} {s:.2f} {p} {name} {n}\n" for a, s, p, name, n in everything))
    return 1 if bad else 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("check", "show"))
    p.add_argument("recordings", nargs="*")
    p.add_argument("--ticks", type=int, default=80, help="show: how long a frame stays, in 1/200 s")
    a = p.parse_args()
    names = a.recordings or sorted(f.stem for f in (ROOT / "build/dos/flight").glob("*.mem"))
    if not names:
        raise SystemExit("no recordings: python work/dos_flight.py record b8m6dm --memory 25")
    flight_dsp.build()
    if a.what == "check":
        return check(names)
    d = build("show", f"-DSHOW={a.ticks}")
    (d / "C/SCENES.DAT").write_bytes(b"".join(scenes(n, "real").read_bytes() for n in names))
    return subprocess.run(command(d), cwd=d / "C").returncode


if __name__ == "__main__":
    sys.exit(main())
