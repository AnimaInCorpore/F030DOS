#!/usr/bin/env python3
"""The Tech Room's DSP program (src/target/falcon/film/ship.asm): built, and tried
in the DSP of the neighbouring Hatari without the rest of the machine.

    python work/ship_dsp.py build               build/dsp/SHIP.LOD and ship.bin
    python work/ship_dsp.py check [--count N] [--seed S]
                                                every ship from N sides, every
                                                group of every line, beside the
                                                JavaScript reference
    python work/ship_dsp.py profile [--count N] where the time goes

`ship.bin` is what TIE.TOS has in it: 512 words for the internal memory and then
blocks as the program itself takes them, three bytes a word.  Target artefact: no
DOS counterpart.
"""
import argparse
import os
import subprocess
import sys

from dsp_program import OUT, ROOT, Program, bench

PROGRAM = Program(ROOT / "src/target/falcon/film/ship.asm", "ship", 0xC00)      # from there on: CODES
build = PROGRAM.build


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "profile"))
    p.add_argument("--count", type=int, default=4)
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--ship", type=int, help="this one only")
    p.add_argument("--host", type=int, default=34, help="the DSP's clocks that the host takes for a word")
    a = p.parse_args()
    memory = build()
    print(PROGRAM.size(memory))
    if a.what == "build":
        return 0
    cases = OUT / f"cases-{a.count}-{a.seed}{'-' + str(a.ship) if a.ship is not None else ''}.bin"
    spec = ROOT / "work/ship_dsp.mjs"
    if not cases.exists() or cases.stat().st_mtime < spec.stat().st_mtime:
        subprocess.run(["node", str(spec), str(cases), str(a.count), str(a.seed), *([str(a.ship)] if a.ship is not None else [])],
                       check=True)
    found = subprocess.run([str(bench(ROOT / "work/pc/ship56.c", OUT / "ship56.exe")), str(OUT / "ship.bin"), str(cases), str(a.host), str(OUT / "profile.txt")],
                           env=dict(os.environ, PATH="C:/msys64/ucrt64/bin" + os.pathsep + os.environ["PATH"]))
    if a.what == "profile":
        PROGRAM.profile(OUT / "profile.txt")
    return found.returncode


if __name__ == "__main__":
    sys.exit(main())
