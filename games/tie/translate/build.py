"""Translate, assemble and lay out the program for the lockstep test.

    python translate/build.py          build/translate/tie.s and tie.bin

Target artefact: no DOS counterpart; the output is derived from the player's file and stays
in build/.
"""
import collections
import pickle
import struct
import subprocess
import time
from pathlib import Path

import flow
import natives
from emit import Emit
from pcrun import SHIFT

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / "build/translate"
VASM = ROOT.parents[2] / "F030Arcade/third_party/vasm/vasmm68k_mot.exe"
TOP = 0x1000000                                 # host address TOP - 1 - L is the PC's byte L
ORG = 0x1100000
HEAD = 16                                       # bytes of addresses for lock.py before it
SOURCES = "emit", "times", "flow", "drivers", "natives", "build"


def anchor(f):
    """The middle of the 64 KB of data that the code names most often."""
    c = collections.Counter()
    for s, t in flow.FIX.items():
        if s < flow.DATA <= t:
            c[t >> 10] += 1
    best = max(range(flow.DATA >> 10, (flow.DATA_END >> 10) + 1), key=lambda k: sum(c[k + j] for j in range(64)))
    n = sum(c[best + j] for j in range(64))
    print(f"anchor: {n} of {sum(c.values())} addresses in {best << 10:x} + 64 KB")
    return (best << 10) + 0x8000 + SHIFT


def native(f, falcon=False):
    """The functions that are not translated."""
    return natives.OWN | (set(natives.HAND) if falcon else set(natives.find(f, f.funcs)) | set(natives.MORE))


def translate(falcon=False):
    f = flow.Flow(flow.program()[0])
    nat = native(f, falcon)
    e = Emit(f, nat, natives.SKIP, anchor(f), wrap=natives.WRAP if falcon else (), mark=natives.MARK if falcon else ())
    text = e.program()
    if e.refused:
        for a, w in sorted(e.refused.items())[:40]:
            print(f"  {a:x} {w}")
        raise SystemExit(f"{len(e.refused)} instructions without a translation")
    for n in e.notes:
        print("  note:", n)
    funcs = sorted(e.entries & e.code | natives.OWN)
    missing = sorted((e.entries | {t for t in e.traps if t}) - e.code - natives.SKIP - natives.OWN)
    pointers = {s: t for s, t in f.pointers.items() if t in e.entries}
    return {"text": text, "funcs": funcs, "native": missing, "pointers": pointers, "anchor": e.anchor, "code": len(e.code), "wrap": sorted(natives.WRAP) if falcon else [], "pops": {a: e.pops.get(a, 0) for a in missing}}


def translated(falcon=False):
    """The same from the last time, if neither the translator nor the game has changed."""
    p = OUT / ("falcon.lines" if falcon else "tie.lines")
    if p.exists() and p.stat().st_mtime > max((HERE / f"{x}.py").stat().st_mtime for x in SOURCES):
        return pickle.load(open(p, "rb"))
    t = time.time()
    d = translate(falcon)
    OUT.mkdir(parents=True, exist_ok=True)
    pickle.dump(d, open(p, "wb"))
    print(f"translated: {d['code']} instructions, {len(d['funcs'])} functions, {len(d['native'])} natives, {time.time() - t:.0f} s")
    return d


def assemble(name, lines):
    s = OUT / f"{name}.s"
    s.write_text("\n".join(lines) + "\n", newline="\n")
    r = subprocess.run([str(VASM), "-m68030", "-Fbin", "-quiet", "-nowarn=62", "-nowarn=2028", "-L", str(OUT / f"{name}.lst"), "-Lnf", "-o", str(OUT / f"{name}.bin"), str(s)],
                       capture_output=True, text=True)
    if r.returncode:
        print(r.stderr[:3000], r.stdout[:2000])
        raise SystemExit(1)
    return (OUT / f"{name}.bin").read_bytes()


def build(name="tie"):
    d = translated()
    t = time.time()
    # events: 1 a function, 2 a native; then where the program keeps pointers to its functions
    lines = [f"TOP equ ${TOP:x}", f"        org ${ORG - HEAD:x}", f" dc.l evtab,ptrtab,last,TOP-${d['anchor']:x}", *d["text"], *((HERE / f"rt/{x}.s").read_text() for x in ("strings", "engine")),
             *(f"F_{a:05x}: illegal" for a in d["native"]), " cnop 0,4",
             "evtab:", *(f" dc.l F_{a:05x},${1 << 24 | a:x}" for a in d["funcs"]), *(f" dc.l F_{a:05x},${2 << 24 | a:x}" for a in d["native"]), " dc.l 0,0",
             "ptrtab:", *(f" dc.l ${s:x},F_{a:05x}" for s, a in d["pointers"].items()), " dc.l 0,0", "last:"]
    b = assemble(name, lines)
    print(f"assembled: {len(b)} bytes, {time.time() - t:.0f} s")
    return b


if __name__ == "__main__":
    build()
