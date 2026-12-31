"""Translate and assemble, for the lockstep test.

    python translate/build.py          build/translate/pg.s, pg.bin and pg.pick
Target artefact: no DOS counterpart; the output is derived from the player's file and never published.
"""
import os
import pickle
import re
import struct
import subprocess
import sys
import time
from pathlib import Path

import emit
import image
import live

ROOT = Path(__file__).resolve().parents[1]
HERE = Path(__file__).resolve().parent
OUT = ROOT / "build/translate"
VASM = Path(os.environ.get("VASM", ROOT.parents[2] / "F030Arcade/third_party/vasm/vasmm68k_mot.exe"))
ORG = 0x10000
MEMTOP = 0x800000                   # the PC's memory; what the Falcon can give, too
TOP = 0x1000000                     # B in the test
SOURCES = "flow", "live", "emit", "image", "build"


def translated():
    f = OUT / "pg.lines"
    if f.exists() and f.stat().st_mtime > max((HERE / f"{x}.py").stat().st_mtime for x in SOURCES):
        return by_hand(pickle.loads(f.read_bytes()))
    t = time.time()
    e = emit.Emit()
    text = e.run()
    L = e.L
    ev = []
    for l, v, k in e.events:
        i = L.f.insns[v]
        need = L.inn.get(v, 0)
        if k == 2 and i.mn == "call":       # the driver looks at the stack alone
            need = 0 if i.to is None else need
        ev.append((l, v, k, i.size, need & live.ALLREGS))
    d = {"text": text, "events": ev, "errors": {k: list(v) for k, v in e.where.items()}, "bad": {v: k for k, w in e.where.items() for v in w},
         "pointed": sorted(v for v in L.f.pointed if v in e.b and v not in e.native), "own": sorted(L.f.insns),
         "places": [(v, L.inn.get(v, 0) & live.ALLREGS) for v in e.places], "owner": {v: sorted(L.owner[v]) for v in e.places}}
    OUT.mkdir(parents=True, exist_ok=True)
    f.write_bytes(pickle.dumps(d))
    print(f"translated: {len(text)} lines, {round(time.time() - t, 1)} s")
    return by_hand(d)


def assemble(name, lines):
    s = OUT / f"{name}.s"
    s.write_text("\n".join(lines) + "\n", newline="\n")
    r = subprocess.run([str(VASM), "-m68030", "-Fbin", "-quiet", "-nowarn=62", "-L", str(OUT / f"{name}.lst"), "-Lnf", "-o", str(OUT / f"{name}.bin"), str(s)], capture_output=True, text=True)
    if r.returncode:
        print(r.stderr[:3000], r.stdout[:2000])
        raise SystemExit(1)
    return (OUT / f"{name}.bin").read_bytes()


# What is written by hand, in rt/shapes.s: whole functions, and loops from a label to another with what stands there
# instead.  The last line of a loop, which puts a6 where the other label expects it, stays.  LEFT: places at the ends
# where ecx and edx are left as they happen to be; nobody looks at them, but some function may save them (lock.c).
HAND = {"f58eb8": None, "f59476": None, "L58c34": ("L58e9a", " moveq #0,d7"), "L5911e": ("L59458", " moveq #1,d7")}
LEFT = 0x58F77, 0x595A1, 0x58E9A, 0x59458


def by_hand(d):
    """The translation without what is written by hand, and without the events' and blocks' labels that go with it."""
    text, out, gone, until, last = d["text"], [], set(), None, None
    for l in [*text, "f_end:"]:
        label = l[:-1] if l.endswith(":") and l[0] != " " else None
        if until and label and (label == until or until == "f" and label[0] == "f"):
            if until != "f":
                assert last.startswith(" lea ") and last.endswith("(a6),a6"), last
                out.append(last)
            until = None
        if label in HAND:
            h = HAND[label]
            until = h[0] if h else "f"
            if h:
                out += [l, h[1], " bsr shape_rows"]
            continue
        if until:
            last = l
            if label:
                gone.add(label)
            continue
        out.append(l)
    assert until is None and out.pop() == "f_end:"
    return {**d, "text": out, "events": [e for e in d["events"] if e[0] not in gone] + [(f"L{v:05x}", v, 4, 0, 0) for v in LEFT], "places": [p for p in d["places"] if f"L{p[0]:05x}" not in gone]}


def jumps(b, info):
    """(host address, bytes): where each function called by its address lies on the PC, a jump to its translation, or its number
    when another function begins within the six bytes (rt_icall)."""
    at = struct.unpack_from(f">{len(info['pointed'])}I", b, struct.unpack_from(">I", b, 0)[0] - (ORG - 8) + 4 * len(info["events"]))
    last, out = 1 << 32, []
    for v, k, h in sorted((v, k, h) for k, (v, h) in enumerate(zip(info["pointed"], at))):
        a = (TOP - image.linear(v) - 6) & ~1
        if a == last:                   # a byte apart
            assert out[-1][0] == a and info["pointed"][k - 1] == v - 1, f"{v:x}"
            out[-1] = a, struct.pack(">H", 0x8000 | k - 1)
            continue
        x = struct.pack(">HI", 0x4EF9, h) if a + 6 <= last else struct.pack(">H", k)
        assert a + len(x) <= last, f"{v:x}"
        out.append((a, x))
        last = a
    return out


def build(name="pg"):
    d = translated()
    t = time.time()
    text = d["text"]
    ext = sorted({l[6:-3] for l in text if l.startswith(" jsr (")})
    lines = ["        mc68030", f"B equ ${TOP:x}", f"        org ${ORG - 8:x}", " dc.l evtab,last", *text, (HERE / "rt/rt.s").read_text(), (HERE / "rt/shapes.s").read_text(),
             *(f"{x}:" for x in ext), " illegal", " cnop 0,4", "evtab:", *(f" dc.l {l}" for l, *_ in d["events"]), "pointed:", *(f" dc.l f{v:05x}" for v in d["pointed"]),
             *(f" dc.l L{v:05x}" for v, _ in d["places"]), "last:", "rt_es: dc.w 0", "rt_df: ds.b 1", " cnop 0,4"]
    b = assemble(name, lines)
    pickle.dump({k: d[k] for k in ("events", "pointed", "own", "bad", "places", "owner")}, open(OUT / f"{name}.pick", "wb"))
    print(f"{len(d['events'])} events, {len(b)} bytes, {round(time.time() - t, 1)} s")
    return b


if __name__ == "__main__":
    build()
