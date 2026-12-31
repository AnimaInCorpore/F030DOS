#!/usr/bin/env python3
"""The flight's DSP program (src/target/falcon/flight/flight.asm): built, and tried in
the DSP of the neighbouring Hatari without the rest of the machine.

    python work/flight16_dsp.py build               build/dsp/FLIGHT16.LOD and flight16.bin
    python work/flight16_dsp.py check [RECORDING [FROM [TO]]]
                                                  every frame with its own memory of the
                                                  recordings of work/dos_flight.py, or of one,
                                                  beside the JavaScript reference
    python work/flight16_dsp.py profile [RECORDING [FROM [TO]]]
                                                  where the time goes

Each recording runs on its own; what they say comes in the order of their names.  FLIGHT56_ALL=1
says something about every frame, FLIGHT56_DIFF=20 which pixels are wrong.  Target artefact: no
DOS counterpart.
"""
import argparse
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from dsp_program import OUT, ROOT, Program, bench

PROGRAM = Program(ROOT / "src/target/falcon/flight/flight.asm", "flight16", 0x1080)       # from there on: RAMPS
build = PROGRAM.build


def cases(name, *part):
    """What work/flight16_dsp.mjs makes of a recording: made again only if something of it is newer."""
    path = OUT / ("flight16-" + "-".join([name, *map(str, part)]) + ".bin")
    made_of = [ROOT / "work/flight16_dsp.mjs", ROOT / "browser/tie-flight.js", PROGRAM.source, ROOT / f"build/dos/flight/{name}.json"]
    if not path.exists() or path.stat().st_mtime < max(p.stat().st_mtime for p in made_of):
        if subprocess.run(["node", str(made_of[0]), name, str(path), *map(str, part)]).returncode:
            raise SystemExit(f"{made_of[0].name} did not get through {name}")
    return path


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "profile"))
    p.add_argument("recording", nargs="?")
    p.add_argument("part", nargs="*", type=int, help="the first and the last frame")
    p.add_argument("--host", type=int, default=34, help="the DSP's clocks that the host takes for a word")
    a = p.parse_args()
    memory = build()
    print(PROGRAM.size(memory))
    if a.what == "build":
        return 0
    names = [a.recording] if a.recording else sorted(f.stem for f in (ROOT / "build/dos/flight").glob("*.mem"))
    if not names:
        raise SystemExit("no recordings: python work/dos_flight.py record b8m6dm --memory 25")
    exe = bench(ROOT / "work/pc/flight16.c", OUT / "flight16.exe")

    def one(name):
        return subprocess.run([str(exe), str(PROGRAM.bin), str(cases(name, *a.part)), str(a.host), str(OUT / f"flight16-{name}.txt")],
                              stdout=subprocess.PIPE, text=True)
    with ThreadPoolExecutor(4) as pool:
        found = list(pool.map(one, names))
    for name, f in zip(names, found):
        print(f"{name}: " + f.stdout.strip().replace("\n", "\n    "))
    if a.what == "profile":
        sums = {}
        for name in names:
            for line in (OUT / f"flight16-{name}.txt").read_text().splitlines():
                at, clocks, times = line.split()
                c, t = sums.get(at, (0, 0))
                sums[at] = c + int(clocks), t + int(times)
        (OUT / "flight16.txt").write_text("".join(f"{k} {c} {t}\n" for k, (c, t) in sums.items()))
        PROGRAM.profile(OUT / "flight16.txt", most=70)
    return max(f.returncode for f in found)


if __name__ == "__main__":
    sys.exit(main())
