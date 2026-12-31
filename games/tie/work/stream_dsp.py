#!/usr/bin/env python3
"""The DSP program for the CD's whole pictures (src/target/falcon/film/stream.asm):
built, and tried in the DSP of the neighbouring Hatari without the rest of the machine.

    python work/stream_dsp.py build             build/dsp/STREAM.LOD and stream.bin
    python work/stream_dsp.py check [NAME...]   every tile of every picture beside
                                                browser/tie-scene.js
    python work/stream_dsp.py profile [NAME...] where the time goes

Target artefact: no DOS counterpart.
"""
import argparse
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import ship_dsp as dsp

SOURCE = dsp.ROOT / "src/target/falcon/film/stream.asm"
OUT = dsp.OUT


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "profile"))
    p.add_argument("names", nargs="*", help="files of the ASTREAM folder, without .WRK")
    p.add_argument("--host", type=int, default=34, help="the DSP's clocks that the host takes for a word")
    p.add_argument("--row", default="0,0,0,0", help="and for sixteen pixels, eight pixels in planes, a tile, sixteen in planes")
    p.add_argument("--jobs", type=int, default=6)
    a = p.parse_args()
    memory = dsp.build(SOURCE)
    inside, outside = (len([k for k in memory["P"] if lo <= k < hi]) for lo, hi in ((0, 0x200), (0x200, 0x4000)))
    assert not any(0x200 <= k < 0x300 for k in memory["P"]), "the program reaches into PLANES"
    print(f"{SOURCE.name}: {inside} words inside, {outside} outside, {(OUT / 'stream.bin').stat().st_size} bytes")
    if a.what == "build":
        return 0
    spec, cases = dsp.ROOT / "work/stream_dsp.mjs", OUT / "streams"
    if min((f.stat().st_mtime for f in cases.glob("*.bin")), default=0) < spec.stat().st_mtime:
        subprocess.run(["node", str(spec), str(cases)], check=True)
    names = [n.upper() for n in a.names] or sorted(f.stem for f in cases.glob("*.bin"))
    exe = dsp.bench("stream56")
    env = dict(os.environ, PATH="C:/msys64/ucrt64/bin" + os.pathsep + os.environ["PATH"])

    def one(name):
        r = subprocess.run([str(exe), str(OUT / "stream.bin"), str(cases / f"{name}.bin"), str(a.host), str(a.row),
                            str(OUT / f"profile-{name}.txt")], env=env, capture_output=True, text=True)
        return name, r.returncode, (r.stdout + r.stderr).strip()

    bad = 0
    with ThreadPoolExecutor(a.jobs) as pool:
        for name, code, said in pool.map(one, names):
            print(f"{name:9s} {said}")
            bad += code != 0
    print(f"{len(names) - bad} of {len(names)} files")
    if a.what == "profile":
        dsp.profile([OUT / f"profile-{n}.txt" for n in names], SOURCE)
    return bad != 0


if __name__ == "__main__":
    sys.exit(main())
