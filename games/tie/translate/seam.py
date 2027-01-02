"""What the rest of the program sees of a function that the Falcon draws in its own way.

    python translate/seam.py 0x56574 MISSION [seconds] [seed]
    python translate/seam.py 0x56574 all [seconds]          several missions at once, their sum

The reference PC flies the mission with keys and mouse at random.  From one call of the function to
the next: which instructions outside of it read bytes that it has written (and are they other ones
than before), and which write over its pixels in the VGA's memory or beside them.  With BIG=1 in the environment
the flight is in 640 x 480.  Target artefact: no DOS counterpart.
"""
import bisect
import ctypes as C
import os
import pickle
import random
import subprocess
import sys

import pcrun
from pcrun import OUT, SHIFT

import build

MISSIONS = "b1m1fm b1m3bm b3m2bm b4m5gm b5m4aw b7m4dw b8m6dm b9m1dw b11m1mw b12m4mm hd3m b13m5aw".split()
BIG = int(os.environ.get("BIG", "0"))
QUIT = {0x01, 0x10, 0x2D, 0x2E, 0x19, 0x1D, 0x2A, 0x36, 0x38, 0x3A, 0x45, 0x46}


def fly(at, mission, seconds, seed):
    lib = pcrun.compiled(OUT / "seam.dll", [pcrun.HERE / "pc/cpu.c", pcrun.HERE / "pc/hw.c"], ("-DSEAM",))

    def patch(mem):                             # straight into the flight
        mem[0x1020D] = 1
    pc = pcrun.PC(f"seam_{mission}_{seed}", rf"/trebla /320 mission\{mission}", lib=lib, patch=patch, vesa=2 * BIG)
    pc.until(0x55A60)
    pc.poke(0xCE3D0, BIG, 4)
    pc.poke(0xCD180, 0x101 if BIG else 0x13)
    pc.until(at)
    C.c_uint32.in_dll(lib, "seam_at").value = at + SHIFT
    r = random.Random(seed)
    end = pc.ms() + seconds * 1000
    while pc.ms() < end:
        if seed:
            k = r.random()
            if k < 0.6:
                lib.pc_event(pc.R.count, 2, r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
            else:
                pc.key(r.choice([s for s in range(1, 0x59) if s not in QUIT]))
        if pc.run(int(pc.ips.value / 5)) == 2:
            break
    log = (C.c_uint32 * 5 * 16384).in_dll(lib, "seam_log")
    pc.png(OUT / f"seam_{mission}_{seed}.png")
    c = (C.c_uint32 * 256).in_dll(lib, "seam_colours")
    pickle.dump([c[k] for k in range(256)], open(OUT / f"seam_{mission}_{seed}.col", "wb"))
    return C.c_uint64.in_dll(lib, "seam_calls").value, [tuple(e) for e in log if e[0]]


def show(calls, rows):
    d = build.translated()
    entries = sorted((*d["funcs"], *d["native"]))
    fn = lambda a: entries[bisect.bisect(entries, a - SHIFT) - 1]
    print(calls, "calls")
    for kind, title in ((1, "reads what it changed"), (0, "reads what it wrote, but had been so before"), (2, "writes over its pixels"), (3, "writes to the VGA's memory elsewhere")):
        print(title)
        s = {}
        for at, who, k, n, a in rows:
            if k == kind:
                key = (fn(at), at - SHIFT, a - SHIFT if k < 2 else 0)
                x = s.setdefault(key, [0, set()])
                x[0] += n
                x[1].add(who - SHIFT)
        for (f, at, a), (n, w) in sorted(s.items()):
            print(f"  {f:6x} {at:6x}  {a:6x}  {n:8d}  written at", *(f"{x:x}" for x in sorted(w)[:6]))


if __name__ == "__main__":
    at = int(sys.argv[1], 0)
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 else 20
    if sys.argv[2] == "all":
        pcrun.compiled(OUT / "seam.dll", [pcrun.HERE / "pc/cpu.c", pcrun.HERE / "pc/hw.c"], ("-DSEAM",))
        ps = [subprocess.Popen([sys.executable, __file__, sys.argv[1], m, str(seconds), str(k)], stdout=subprocess.DEVNULL) for k, m in enumerate(MISSIONS)]
        calls, rows = 0, {}
        for k, (m, p) in enumerate(zip(MISSIONS, ps)):
            if p.wait():
                sys.exit(f"{m} has ended early")
            c, l = pickle.load(open(OUT / f"seam_{m}_{k}.pkl", "rb"))
            calls += c
            for a, who, kind, n, addr in l:
                x = rows.setdefault((a, who, kind), [0, addr])
                x[0] += n
        show(calls, [(a, w, k, n, x) for (a, w, k), (n, x) in rows.items()])
        c = [sum(x) for x in zip(*(pickle.load(open(OUT / f"seam_{m}_{k}.col", "rb")) for k, m in enumerate(MISSIONS)))]
        print("colours never written outside of it:", *(f"{k:x}" for k in range(256) if not c[k]))
    else:
        seed = int(sys.argv[4]) if len(sys.argv) > 4 else 0
        r = fly(at, sys.argv[2], seconds, seed)
        pickle.dump(r, open(OUT / f"seam_{sys.argv[2]}_{seed}.pkl", "wb"))
        show(*r)
