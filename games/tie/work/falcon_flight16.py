#!/usr/bin/env python3
"""Frames of the flight on the Falcon: the 68030 finds what is seen, the DSP draws it, the 68030 fills it in
(src/target/falcon/flight), in the patched, cycle-exact Hatari of F030Arcade.

    python work/falcon_flight16.py check [RECORDING ...]    every frame with its own memory of the recordings
                                                          of work/dos_flight.py, from the game's state alone: each
                                                          pixel beside the JavaScript reference, and how long it takes
    python work/falcon_flight16.py alone [RECORDING ...]    how long the 68030 takes for its part without the DSP
    python work/falcon_flight16.py show [RECORDING ...]     them one after the other in a window, with the
                                                          game's colours; a key ends it

What a frame takes is from the camera to the last star, the DSP having the meshes of the frame before.  Not in it: the game
itself, the target's small display, the cockpit's instruments.  In a test the colours are numbers of their own, so that no two shades look
alike.  SCENE_OPTIONS=-DSCENE_FAST: see scene.s.  Target artefact: no DOS counterpart.
"""
import argparse
import os
import re
import struct
import subprocess
import sys
import time
from array import array
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import flight16_dsp
from dsp_program import OUT, ROOT, THIRD

W, H = 320, 189
SOURCE, RUNS = ROOT / "src/target/falcon/flight", ROOT / "build/falcon"
SPACE, COCKPIT = 0xFB, 0x0841
PLACES = """PERSIST TABLE MARKED RAW COLOURS RAMPS SPACE VERTICES EDGES RECORDS MODEL_END R_SIZE F_SIZE
    B_BACK B_SMOOTH B_FLAT B_SIGNED S_FAR S_TARGET S_PLAIN STARS ST_CELLS""".split()


def hatari():
    for p in (os.environ.get("HATARI"), THIRD / "hatari/build/src/hatari", THIRD / "hatari/build-ucrt64/src/hatari.exe"):
        if p and Path(p).exists():
            return str(p)
    raise SystemExit("no Hatari: set HATARI")


def world(name, colours):
    """What work/flight_world.mjs makes of a recording for the Falcon; beside it, .want, what has to come out"""
    path = OUT / f"world-{colours}-{name}.dat"
    made_of = [ROOT / "work/flight_world.mjs", ROOT / "work/flight16_dsp.mjs", ROOT / "browser/tie-flight.js", flight16_dsp.PROGRAM.source,
               ROOT / f"build/dos/flight/{name}.json"]
    if not path.exists() or path.stat().st_mtime < max(p.stat().st_mtime for p in made_of):
        if subprocess.run(["node", str(made_of[0]), name, str(path), colours]).returncode:
            raise SystemExit(f"{made_of[0].name} did not get through {name}")
    return path


def places():
    """places.s: where flight.asm has what the 68030 loads"""
    at = {}
    for name, value in re.findall(r"^([A-Z]\w*)\s+equ\s+([^\s;]+)", flight16_dsp.PROGRAM.source.read_text(encoding="ascii"), re.M):
        at[name] = eval(re.sub(r"[A-Z]\w*", lambda m: str(at[m[0]]), value.replace("$", "0x")))
    (OUT / "places.s").write_text("; made by work/falcon_flight16.py from flight.asm\n" + "".join(f"D_{n:14} equ {at[n]}\n" for n in PLACES))


def build(what, *options):
    d = RUNS / f"flight16-{what}"
    (d / "C").mkdir(parents=True, exist_ok=True)
    subprocess.run([str(THIRD / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE), "-I", str(OUT),
                    "-L", str(d / "trial.lst"), "-o", str(d / "trial.o"), str(SOURCE / "trial.s")], check=True)
    subprocess.run([str(THIRD / "vlink/vlink"), str(d / "trial.o"), "-b", "ataritos", "-tos-flags", "1", "-e", "start",
                    "-o", str(d / "C/FLIGHT.TOS")], check=True)
    for f in (d / "C").glob("*.*"):
        if f.name != "FLIGHT.TOS":
            f.unlink()
    return d


def command(d, *more):
    return [hatari(), "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
            "--videl-contention", "true", "--dsp", "emu", "--ttram", "0", "--memsize", "4", "--monitor", "rgb",
            "--tos", os.environ.get("TOS", str(THIRD / "tos/tos402.img")), "--fast-boot", "true", "--patch-tos", "true",
            "--confirm-quit", "off", *more, "--harddrive", str(d / "C"), "--auto", "C:\\FLIGHT.TOS"]


def run(name, *options):
    """did it come to its end, the bytes that it wrote"""
    d = build(name + ("-alone" if "-DDUMP" in options else ""), *options, *os.environ.get("SCENE_OPTIONS", "").split())
    (d / "C/WORLD0.DAT").write_bytes(world(name, "test").read_bytes())
    result, size = d / "C/RESULT.BIN", (0, time.time())
    with (d / "hatari.log").open("w") as log:
        p = subprocess.Popen(command(d, "--sound", "off", "--fast-forward", "on", "--alert-level", "fatal"), cwd=d / "C", stdout=log,
                             stderr=subprocess.STDOUT, env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"))
        while (p.poll() is None and not (d / "C/END.BIN").exists() and time.time() < size[1] + 15       # or nothing more comes
               and " exit." not in (d / "hatari.log").read_text(errors="replace")):                     # or it has crashed
            time.sleep(.2)
            now = result.stat().st_size if result.exists() else 0
            size = (now, time.time()) if now != size[0] else size
        done = (d / "C/END.BIN").exists()
        p.terminate()
        p.wait()
    got = result.read_bytes() if result.exists() else b""
    for f in (result, d / "C/WORLD0.DAT"):
        f.unlink(missing_ok=True)
    return done, got


def wanted(name):
    """[(frame, pixels, may space be missing, {place: star})]: what the reference draws"""
    c, i, out = array("I", Path(str(world(name, "test")) + ".want").read_bytes()), 0, []
    while i < len(c):
        n, left, stars = c[i:i + 3]
        i += 3
        shine = dict(zip(c[i:i + 2 * stars:2], c[i + 1:i + 2 * stars:2]))
        i += 2 * stars
        i += 1 + 7 * c[i]
        out.append((n, c[i:i + W * H], left, shine))
        i += W * H
    return out


def wrong(seen, want, left, stars):
    """How many pixels are not what they have to be.  Of the reference's: 0 space that is still there, else a kind << 24:
    1 a plain colour, 2 a pixel of a flat picture, 3 a shade that changes, 4 one that does not"""
    known, bad = {}, []
    for k, (s, v) in enumerate(zip(seen, want)):
        right = known.get(v << 16 | s)
        if right is None:
            kind, shade = v >> 24, s - (0x1000 + 32 * (v >> 16 & 255) + (v & 255))
            right = known[v << 16 | s] = (s in (SPACE, COCKPIT) if not kind else s == v & 0xFFFF if kind == 1 else s == 0x4000 | v & 255 if kind == 2 else
                                          abs(shade) <= 1 if kind == 3 else shade == 0)
        star = stars.get(k)
        if star is not None and star > SPACE:
            right = s == star
        if not right:
            bad.append(k)
    return bad


def one(name):
    """(what is wrong, [(ms to the last star, to the last pixel, to the scan, name, frame)]) of a recording"""
    said, frames, want, record = [], [], wanted(name), 24 + 2 * W * H
    done, got = run(name)
    if not done or len(got) != len(want) * record:
        said.append(f"{name}: only {len(got) // record} of {len(want)} frames")
    for at, (n, pixels, left, stars) in zip(range(0, len(got) - record + 1, record), want):
        send, drawn, all_, asked, refused, more = struct.unpack(">6I", got[at:at + 24])
        seen = array("H", got[at + 24:at + record])
        if sys.byteorder == "little":
            seen.byteswap()
        bad = wrong(seen, pixels, left, stars)
        if bad or refused or more:
            k = bad[0] if bad else 0
            said.append(f"{name} {n}: {len(bad)} pixels wrong" + (f", the first at {k % W}, {k // W}: {seen[k]:04x} for {pixels[k]:08x}" if bad else "") +
                        (f", {refused} things not proven" if refused else "") + (f", sent {more} times more" if more else "") +
                        (", a picture without lines" if left else ""))
        frames.append((all_ / 38.4, drawn / 38.4, send / 38.4, name, n))
    return said, frames


def each(names, of):
    """of(name) for all recordings, the longest first"""
    order = sorted(names, key=lambda n: -(ROOT / f"build/dos/flight/{n}.mem").stat().st_size)
    with ProcessPoolExecutor(4) as pool:
        found = dict(zip(order, pool.map(of, order)))
    return [found[n] for n in names]


def table(frames, *what):
    """The times of frames, sorted by the first"""
    if not frames:
        return
    frames.sort()
    mean = [sum(f[k] for f in frames) / max(1, len(frames)) for k in range(len(what))]
    print(f"    {'':8} " + " ".join(f"{w:>14}" for w in what))
    for label, part in (("median", .5), ("90 %", .9), ("95 %", .95), ("longest", 1)):
        f = frames[min(len(frames) - 1, int(part * len(frames)))]
        print(f"    {label:8} " + " ".join(f"{f[k]:14.1f}" for k in range(len(what))) + f"    {f[-2]} {f[-1]}")
    print("    mean     " + " ".join(f"{m:14.1f}" for m in mean))


def check(names):
    found = each(names, one)
    said, frames = [s for f in found for s in f[0]], [x for f in found for x in f[1]]
    print("\n".join(said[:40]), end="\n" if said else "")
    print(f"{len(frames)} frames, {len(said)} not right.  ms from a frame's beginning:")
    table(frames, "all", "without stars", "until the scan")
    for name in names:
        if part := [f for f in frames if f[3] == name]:
            print(f"    {name:28} {len(part):3d} frames, mean {sum(f[0] for f in part) / len(part):5.1f}, longest {max(part)[0]:5.1f}")
    (OUT / "falcon.txt").write_text("".join(f"{a:.2f} {b:.2f} {c:.2f} {name} {n}\n" for a, b, c, name, n in frames))
    return 1 if said else 0


def one_alone(name):
    done, got = run(name, "-DDUMP")
    out, at = [], 0
    while at + 28 <= len(got):
        send, _, all_, _, _, _, size = struct.unpack(">7I", got[at:at + 28])
        out.append(((all_ / 38.4), send / 38.4, size // 4, name, len(out)))
        at += 28 + size
    return out if done else []


def alone(names):
    frames = [x for f in each(names, one_alone) for x in f]
    print(f"{len(frames)} frames.  ms of the 68030 before the scan and for the stars, and words for the DSP:")
    table(frames, "all", "until the scan", "words")
    return 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("check", "alone", "show"))
    p.add_argument("recordings", nargs="*")
    p.add_argument("--ticks", type=int, default=80, help="show: how long a frame stays, in 1/200 s")
    a = p.parse_args()
    names = a.recordings or sorted(f.stem for f in (ROOT / "build/dos/flight").glob("*.mem"))
    if not names:
        raise SystemExit("no recordings: python work/dos_flight.py record b8m6dm --memory 25")
    flight16_dsp.build()
    places()
    if a.what != "show":
        return {"check": check, "alone": alone}[a.what](names)
    d = build("show", f"-DSHOW={a.ticks}", "-DPASSES=1")
    for k, name in enumerate(names[:10]):
        (d / f"C/WORLD{k}.DAT").write_bytes(world(name, "real").read_bytes())
    return subprocess.run(command(d), cwd=d / "C").returncode


if __name__ == "__main__":
    sys.exit(main())
