#!/usr/bin/env python3
"""The flight's 3D view on the Falcon, beside DOS.

    python work/falcon_flight.py check [--parts] [RECORDING ...]
    python work/falcon_flight.py pace [RECORDING ...]

`check` runs the program (src/target/falcon/film/main.s with FLIGHT_ON) in the patched
Hatari with every frame of the recorded flights: what DOS had in its memory at the
frame's beginning, by work/flight_falcon.mjs.  Every pixel of its pictures is compared
with the picture of the JavaScript reference, which is DOS's (work/flight_check.mjs).
BIG=1 in the environment: the view in 640 x 480 with the flights of translate/record.py; the
display itself stays in 320 x 200, so that the time it takes from the bus is too little.
`pace` says how long each part of a frame took; `check` has the sums.

Several emulators run at a time.  The times are emulated ones: cycle-exact CPU, DSP
and display, no real machine.  Target artefact: no DOS counterpart.
"""
import argparse
import json
import os
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

import falcon_film as falcon
import flight_dsp
import ship_dsp

ROOT = falcon.ROOT
BIG = flight_dsp.BIG
OUT = ROOT / ("build/falcon/flight6" if BIG else "build/falcon/flight")
W, PIXELS = (640, 307200) if BIG else (320, 64000)
RECORD = struct.Struct(">2H4I16I")
UNIT = 153 * falcon.TIMER / 1000                # Timer A's steps in a millisecond
# from one note of the program to the next: FL_TIME in flight.s and fview.s
PARTS = (("begin", 0, 1), ("sky", 1, 2), ("objects", 2, 3), ("shots", 3, 4), ("sprites", 4, 5), ("clear", 5, 7),
         ("wait", 7, 8), ("lines", 8, 9), ("merge", 9, 10), ("stars", 10, 6))


def build():
    ship_dsp.build()
    ship_dsp.build(falcon.SOURCE / "stream.asm")
    flight_dsp.build()
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(falcon.TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", "-DFLIGHT_ON", *(["-DBIG_VIEW"] if BIG else []), "-I", str(falcon.SOURCE),
                    "-I", str(ship_dsp.OUT), "-L", str(OUT / "film.lst"), "-o", str(OUT / "film.o"), str(falcon.SOURCE / "main.s")], check=True)
    subprocess.run([str(falcon.TOOLS / "vlink/vlink"), str(OUT / "film.o"), "-b", "ataritos", "-tos-flags", "1",
                    "-e", "_main", "-o", str(OUT / "TIE.TOS")], check=True)
    return (OUT / "TIE.TOS").read_bytes()


def cases(names):
    """What DOS had, made again if a source is newer."""
    sources = [ROOT / "work/flight_falcon.mjs", ROOT / "browser/tie-flight.js"]
    old = [n for n in names if not (OUT / n / "frames.json").exists() or (OUT / n / "frames.json").stat().st_mtime
           < max(f.stat().st_mtime for f in (*sources, flight_dsp.FLIGHTS / f"{n}.mem"))]
    if old:
        subprocess.run(["node", str(sources[0]), str(OUT), *old], check=True)


def fly(name, program, a):
    d = OUT / name
    (d / "C/TIE.TOS").write_bytes(program)
    for f in ("TAP.LOG", "TAP.END", "FLIGHT.LOG"):
        (d / "C" / f).unlink(missing_ok=True)
    frames, log = json.loads((d / "frames.json").read_text()), d / "C/TAP.LOG"
    env = dict(falcon.ENV, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    command = falcon.hatari(d, a.monitor, "--sound", "off", "--fast-forward", "on")
    command[command.index("--memsize") + 1] = "14"      # the original's memory as it was, pointers and all
    with (d / "hatari.log").open("w") as text:
        p, done, at = subprocess.Popen(command, cwd=d / "C", env=env, stdout=text, stderr=subprocess.STDOUT), 0, time.time()
        while p.poll() is None and time.time() < at + a.seconds and not (d / "C/TAP.END").exists():
            time.sleep(0.2)
            size = log.stat().st_size if log.exists() else 0
            at, done = (time.time(), size) if size != done else (at, done)
        ended = (d / "C/TAP.END").exists()
        if p.poll() is None:
            p.terminate()
            p.wait()
    out, bad, rows = [], 0, []
    got, want = log.read_bytes() if log.exists() else b"", (d / "want.bin").read_bytes()
    times = list(RECORD.iter_unpack((d / "C/FLIGHT.LOG").read_bytes())) if (d / "C/FLIGHT.LOG").exists() else []
    for k, frame in enumerate(frames):
        if len(got) < (k + 1) * PIXELS or len(times) <= k:
            out.append(f"  frame {frame}: no picture" + ("; it did not come to its end" if not ended else ""))
            bad += 1
            break
        picture, w = falcon.chunky(got[k * PIXELS:(k + 1) * PIXELS]), want[k * PIXELS:(k + 1) * PIXELS]
        refused, *_ = r = times[k]
        rows.append((name, frame, r))
        if picture != w or refused:
            bad += 1
            p = [i for i in range(PIXELS) if picture[i] != w[i]] if picture != w else []
            out.append(f"  frame {frame}: {len(p)} pixels" + (f" from {p[0] % W},{p[0] // W}: {picture[p[0]]} for {w[p[0]]}" if p else "")
                       + (f"; refused {refused}" if refused else ""))
    if not a.keep:
        log.unlink(missing_ok=True)
    return name, len(frames), bad, out, rows


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "pace"))
    p.add_argument("recordings", nargs="*")
    p.add_argument("--monitor", default="vga", choices=("vga", "rgb"))
    p.add_argument("--seconds", type=int, default=40, help="without a new picture: it hangs")
    p.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2))
    p.add_argument("--keep", action="store_true", help="the pictures, build/falcon/flight/RECORDING/C/TAP.LOG")
    a = p.parse_args()
    program = build()
    if a.what == "build":
        return True
    names = a.recordings or sorted(f.stem for f in flight_dsp.FLIGHTS.glob("*.mem"))
    cases(names)
    with ThreadPoolExecutor(min(a.jobs, len(names))) as pool:
        results = list(pool.map(lambda n: fly(n, program, a), names))
    rows = [r for x in results for r in x[4]]
    for name, n, bad, out, _ in results:
        if bad:
            print(f"{name}: {bad} of {n} pictures differ", *out[:6], sep="\n")
    good = [r for r in results if not r[2]]
    print(f"{len(good)} of {len(results)} recordings: all {sum(r[1] for r in good)} pictures are those of DOS; "
          f"{sum(r[2] for r in results)} of {sum(r[1] for r in results)} differ")
    if rows:
        part = lambda r, b, e: (r[2][6 + e] - r[2][6 + b]) / UNIT
        whole = sorted(part(r, 0, 6) for r in rows)
        at = lambda l, q: l[min(len(l) - 1, int(len(l) * q))]
        print(f"a frame: mean {sum(whole) / len(whole):.1f} ms, median {at(whole, .5):.1f}, 95 % {at(whole, .95):.1f}, most {whole[-1]:.1f}")
        for n, b, e in PARTS:
            l = sorted(part(r, b, e) for r in rows)
            print(f"  {n:8} mean {sum(l) / len(l):6.1f}  median {at(l, .5):6.1f}  95 % {at(l, .95):6.1f}  most {l[-1]:6.1f}")
        if a.what == "pace":
            for name, frame, r in rows:
                print(f"{name} {frame}: {part((0, 0, r), 0, 6):.1f} ms:", *(f"{n} {part((0, 0, r), b, e):.1f}" for n, b, e in PARTS),
                      f"parts {r[1]} need {r[2]} stay {r[3]} used {r[4]} loaded {r[5]}")
    return not sum(r[2] for r in results)


if __name__ == "__main__":
    sys.exit(0 if main() else 1)
