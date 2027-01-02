#!/usr/bin/env python3
"""The flight's DSP program (src/target/falcon/film/flight.asm): built, and tried in
the DSP of the neighbouring Hatari without the rest of the machine.

    python work/flight_dsp.py build             build/dsp/FLIGHT.LOD and flight.bin
    python work/flight_dsp.py check [--parts N] [RECORDING ...]
                                                every frame of the recorded flights,
                                                every pixel that is a mesh's, a
                                                line's or a mark's, beside the
                                                JavaScript reference; --parts: each
                                                picture in so many parts, as when the
                                                memory is not enough for it
    python work/flight_dsp.py profile [...]     the same, and where the time goes

With SOUND=1 in the environment it is the one that leaves room for the synthesizer of the translated game
(flights.bin, flight6s.bin).
With BIG=1 in the environment it is the other program made of the same source, for 640 x 480 (flight6.bin),
and the recordings are those of translate/record.py.

The recordings are those of work/dos_flight.py, which work/flight_check.mjs has
compared with DOS; work/flight_dsp.mjs makes from them what the 68030 sends.
Target artefact: no DOS counterpart.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import ship_dsp as dsp

SOURCE = dsp.ROOT / "src/target/falcon/film/flight.asm"
SPEC = dsp.ROOT / "work/flight_dsp.mjs"
BIG, SOUND = (int(os.environ.get(k, "0")) for k in ("BIG", "SOUND"))
NAME = "flight6" if BIG else "flight"
MADE = NAME + "s" * SOUND
FLIGHTS = dsp.ROOT / "build/dos" / ("flight640" if BIG else "flight")
WORKERS = max(1, (os.cpu_count() or 2) // 2)

# (recording, frame, parts): (pixels, why).  Known, in flight.md#scene
KNOWN = {
    ("b11m1mw-ships-missiles-mem10", 100, None): (318, "a flat picture without lines shows where its edges are read from"),
    ("b4m4im-ships-mem10", 210, 2): (2, "edges at the same place on a part's first line come in another order"),
}


def cases(parts, names):
    """What the 68030 sends for each recording, made again if a source is newer."""
    out = dsp.OUT / (MADE if parts == 1 else f"{MADE}-{parts}")
    sources = [SPEC, dsp.ROOT / "browser/tie-flight.js"]
    old = [n for n in names if not (out / f"{n}.bin").exists() or
           (out / f"{n}.bin").stat().st_mtime < max(f.stat().st_mtime for f in (*sources, FLIGHTS / f"{n}.mem"))]
    if old:
        subprocess.run(["node", str(SPEC), str(out), *old], check=True, env=dict(os.environ, PARTS=str(parts)))
    return out


def fly(exe, cases, name, profile):
    env = dict(os.environ, PATH="C:/msys64/ucrt64/bin" + os.pathsep + os.environ["PATH"], FLIGHT56_ALL="1")
    r = subprocess.run([str(exe), os.environ.get("FLIGHT56_PROGRAM", str(dsp.OUT / f"{MADE}.bin")), str(cases / f"{name}.bin"), "34", "26", str(profile / name)],
                       env=env, capture_output=True, text=True)
    return name, r.returncode, (r.stdout + r.stderr).splitlines()


def source(big, sound=0):
    """The program for 640 x 480 is the same with BIG set, the one beside the synthesizer with SOUND."""
    if not big and not sound:
        return SOURCE
    text = SOURCE.read_text(encoding="ascii")
    for what, on in (("BIG", big), ("SOUND", sound)):
        one = re.compile(rf"^{what} +equ +0", re.M)
        assert len(one.findall(text)) == 1
        text = one.sub(f"{what:<16}equ     {on}", text)
    to = dsp.OUT / f"{'flight6' if big else 'flight'}{'s' * sound}.asm"
    if not to.exists() or to.read_text(encoding="ascii") != text:
        dsp.OUT.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="asm", dir=dsp.OUT) as d:       # others may be reading it
            (Path(d) / to.name).write_text(text, encoding="ascii")
            dsp.put(Path(d) / to.name, to)
    return to


def build(big=BIG, sound=SOUND):
    """flight.bin or flight6.bin, or flights.bin or flight6s.bin; its words by memory."""
    memory = dsp.build(source(big, sound))
    assert not [k for k in memory["P"] if 0x1200 <= k < 0x5040 or 0x5108 <= k < (0x7CC0 if sound else 0x7E00) or sound and 0x7D00 <= k < 0x7D80 or k >= 0x7F00], "the program reaches into its data"
    return memory


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "profile"))
    p.add_argument("recordings", nargs="*")
    p.add_argument("--parts", type=int, default=1)
    a = p.parse_args()
    memory = build()
    inside, outside = (len([k for k in memory["P"] if lo <= k < hi]) for lo, hi in ((0, 0x200), (0x200, 0x8000)))
    print(f"{MADE}: {inside} words inside, {outside} outside, {(dsp.OUT / f'{MADE}.bin').stat().st_size} bytes")
    if a.what == "build":
        return 0
    names = a.recordings or sorted(f.stem for f in FLIGHTS.glob("*.mem"))
    if not names:
        raise SystemExit("no recorded flights: work/dos_flight.py makes them")
    if SOUND and "FLIGHT56_PROGRAM" not in os.environ:      # it is not without the synthesizer
        sys.path.insert(0, str(dsp.ROOT / "translate"))
        import synth

        os.environ["FLIGHT56_PROGRAM"] = str(synth.program(BIG))
    made, exe, bad, times, known = cases(a.parts, names), dsp.bench("flight56"), 0, [], 0
    with tempfile.TemporaryDirectory(prefix="prof", dir=dsp.OUT) as d:
        with ThreadPoolExecutor(WORKERS) as pool:
            for name, code, lines in pool.map(lambda n: fly(exe, made, n, Path(d)), names):
                wrong = [l for l in lines if not l.startswith("time ") and " periods of sound, 0 wrong" not in l]
                for l in lines:
                    if l.startswith("time "):
                        frame, all_, scan = l.split()[1:4]
                        times.append((float(all_), float(scan), name, int(frame)))
                for l in wrong[:-1]:
                    m = re.match(r"frame (\d+): (\d+) pixels of", l)
                    why = m and next((KNOWN[k] for k in KNOWN if k[:2] == (name, int(m[1])) and k[2] in (None, a.parts)), None)
                    if why and int(m[2]) == why[0]:
                        known += 1
                        print(f"{name}: {l}: {why[1]}")
                    else:
                        bad += 1
                        print(f"{name}: {l}")
                if code not in (0, 1) or not wrong or "pictures differ" not in wrong[-1]:
                    bad += 1
                    print(f"{name}: {wrong[-1] if wrong else 'it said nothing'}")
        if a.what == "profile":
            dsp.profile(sorted(Path(d).iterdir()), source(BIG, SOUND))
    n = len(times)
    print(f"{n} pictures of {len(names)} recordings, {bad} wrong, {known} as known")
    for what, k in (("from the first word", 0), ("the lines alone", 1)):
        t = sorted(x[k] for x in times)
        print(f"{what}: mean {sum(t) / n:.2f} ms, half up to {t[n // 2]:.2f}, 95 % up to {t[int(n * .95)]:.2f}, most {t[-1]:.2f}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
