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

import drivers
import emit
import flow
import image
import live

ROOT = Path(__file__).resolve().parents[1]
HERE = Path(__file__).resolve().parent
OUT = ROOT / "build/translate"
VASM = Path(os.environ.get("VASM", ROOT.parents[2] / "F030Arcade/third_party/vasm/vasmm68k_mot.exe"))
ORG = 0x10000
MEMTOP = 0x800000                   # the PC's memory; what the Falcon can give, too
TOP = 0x1000000                     # B in the test
SOURCES = "flow", "live", "emit", "image", "drivers", "build"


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
    code = {b for i in L.f.insns.values() for b in range(i.v, i.v + i.size)}
    d = {"code": code, "text": text, "events": ev, "errors": {k: list(v) for k, v in e.where.items()}, "bad": {v: k for k, w in e.where.items() for v in w},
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


# What is written by hand, in rt/shapes.s, rt/plan.s, rt/ground.s and rt/panes.s: functions, and parts from a label to another with what stands there instead.
# At the end of a loop its last line stays when it puts a6 where the other label expects it.  LEFT: places at the ends
# where ecx and edx are left as they happen to be; nobody looks at them, but some function may save them (lock.c).
HAND = {"f58eb8": None, "f59476": None, "f58ab4": ("L58c34", " bra clip_58ab4"), "f58f9e": ("L5911e", " bra clip_58f9e"),
        "L58c34": ("L58e9a", " moveq #0,d7", " bsr shape_rows"), "L5911e": ("L59458", " moveq #1,d7", " bsr shape_rows"),
        "L5c756": ("L5c772", " bsr letter_rows"),
        "f4874f": ("f",), "f48dfe": ("f",), "f4d211": ("f",), "f6bc17": ("f",), "f5aa27": ("f",)}
# What is added to a function: behind its label, and behind a line of it.  None of it touches a register.
MORE = {"f14aef": (" bsr shapes_begin", (" bsr f47d28", " sf shapes_map")), "f58f7f": (" clr.w shape_now", None),
        "f67e50": (" bsr ground_file", None), "f6b929": (" bsr ground_file", None),
        "f5a948": (" bsr mark_fill", None), "f595a9": (" bsr mark_scaled", None), "f5c5eb": (" bsr mark_letter", None)}
AGAIN = {"f485be": "R485be", "f11448": "R11448"}        # the one written by hand goes on in the translation's for what it does not do itself
# The heads of loops through the 200 units, where rt/plan.s goes on to the next one that counts, and the labels up to there.
LOOPS = {0x2A271: (0x2A27C, 0x2A284, 0x2A2A3), 0x2A339: (0x2A344, 0x2A34C, 0x2A36B), 0x46097: (0x460A2, 0x460AA, 0x460C9),
         0x461E9: (0x461F4, 0x461FC, 0x4621B), 0x14F7C: (0x14F87, 0x14F8F), 0x23D37: (0x23D42, 0x23D4A), 0x26EDB: (0x26EE8, 0x26EF0),
         0x27EE3: (0x27EF0, 0x27EF8), 0x29489: (0x29496, 0x2949E), 0x42652: (0x4265C, 0x42664), 0x4B7D4: (0x4B7DF, 0x4B7E7),
         0x4B9F8: (0x4BA03, 0x4BA0B), 0x4BEE4: (0x4BEEF, 0x4BEF7, 0x4BF1E, 0x4BF2D)}
# Functions that the original calls where what is written by hand does not: no run stops in them (their entries, as well).
PASSED = 0x484D8, 0x48350, 0x4D211, 0x67D6E
KEPT = 0x30000                      # bytes for the shapes that are kept, in the tests: so few that they are forgotten now and then
LEFT = 0x58E9A, 0x59458, 0x58B33, 0x58B3E, 0x58EA2, 0x58EAD, 0x5901D, 0x59028, 0x59460, 0x5946B


def by_hand(d):
    """The translation without what is written by hand, and without the events' and blocks' labels that go with it."""
    text, out, gone, until, last = d["text"], [], set(), None, None
    for l in [*text, "f_end:"]:
        label = l[:-1] if l.endswith(":") and l[0] != " " else None
        if until and label and (label == until or until == "f" and label[0] == "f"):
            if loop:
                if last.startswith(" lea ") and last.endswith("(a6),a6"):
                    out.append(last)
                else:
                    assert last.startswith(" bne "), last
            until = None
        if label in HAND:
            h = HAND[label]
            until, loop = h[0] if h else "f", h and label[0] == "L"
            if h:
                out += [l, *h[1:]] if h[1:] else []
            else:
                gone.add(label)
            continue
        if until:
            last = l
            if label:
                gone.add(label)
            continue
        out.append(l)
    assert until is None and out.pop() == "f_end:"
    need = dict(d["places"])
    for v in LOOPS:
        assert not need[v] & 3, f"{v:x}: somebody looks at ax"
        gone |= {f"L{x:05x}" for x in (v, *LOOPS[v])}
    for f, name in AGAIN.items():
        out[out.index(f + ":")] = name + ":"
    of = None                           # the function that a label is in
    for l in text:
        if l.endswith(":") and l[0] in "fL":
            of = int(l[1:-1], 16) if l[0] == "f" else of
            if of in PASSED or of == 0x485BE and l[0] == "L":
                gone.add(l[:-1])
    for f, (first, more) in {**MORE, **{f"L{v:05x}": (f" bsr units_{v:05x}", None) for v in LOOPS}}.items():
        k = out.index(f + ":")
        out.insert(k + 1, first)
        if more:
            k = out.index(more[0], k)
            assert " rts" in out[k:k + 6], f
            out.insert(k + 1, more[1])
    return {**d, "text": out, "events": [e for e in d["events"] if e[0] not in gone] + [(f"L{v:05x}", v, 4, 0, 0) for v in LEFT], "places": [p for p in d["places"] if f"L{p[0]:05x}" not in gone]}


def places(info, part=0):
    """(distance from B, function or number): where each function called by its address lies on the PC, stands a jump to
    its translation (a vaddr), or its number in `pointed` (less than 10000h) when another function begins or data lie
    within the six bytes (rt_icall).  part: 0 the program, 1 and 2 the sound drivers, whose jumps rt_driver sets when they are loaded."""
    code = info["code"]
    lo, hi = ((image.PARTS[0][0], flow.PROGRAM), *((v, v + n) for v, _, n in image.PARTS[1:]))[part]
    last, out, pointed = 0, [], info["pointed"]
    for v, k in sorted((v, k) for k, v in enumerate(pointed) if lo <= v < hi):
        a = TOP - (TOP - image.linear(v) - 6 & ~1)
        if a == last:                   # a byte apart
            assert out[-1][0] == a and pointed[k - 1] == v - 1, f"{v:x}"
            out[-1] = a, 0x8000 | k - 1
            continue
        end = v + a - image.linear(v)
        whole = a - 6 >= last and all(b in code for b in range(v, end))
        assert whole or a - 2 >= last, f"{v:x}"
        if not whole and not {end - 1, end - 2} <= code:        # not even that
            out.append((a, None))
            continue
        out.append((a, v if whole else k))
        last = a
    return out


def jumps(b, info, part=0):
    """(host address, bytes)."""
    at = struct.unpack_from(f">{len(info['pointed'])}I", b, struct.unpack_from(">I", b, 0)[0] - (ORG - 8) + 4 * len(info["events"]))
    at = dict(zip(info["pointed"], at))
    return [(TOP - a, struct.pack(">HI", 0x4EF9, at[x]) if x >= 0x10000 else struct.pack(">H", x)) for a, x in places(info, part) if x is not None]


def driver_tables(info):
    """For rt_driver: the drivers' places, sizes, sums and jumps."""
    name = lambda x: f"f{x:05x}" if x >= 0x10000 else x
    out = [" cnop 0,4", "drivers_tab:", *(f" dc.l ${drivers.AT[k]:x},${image.DRIVERS[k][0]:x},${drivers.checksum(k):x},.d{k}" for k in range(2)), " dc.l 0"]
    for k in range(2):
        out += [f".d{k}:", *(f" dc.l B-${a:x},{name(x)}" for a, x in places(info, k + 1) if x is not None), " dc.l 0"]
    # the functions without a place for either
    odd = [(a, v) for k in range(3) for a, x in places(info, k) if x is None for v in info["pointed"] if TOP - (TOP - image.linear(v) - 6 & ~1) == a]
    out += ["rt_odd:", *(l for a, v in odd for l in (f" cmpa.l #B-${a:x},a0", f" beq f{v:05x}")), " bra rt_number"]
    return out


def stamped(info):
    """The linear addresses where the drivers have jumps in the translation: no difference there counts."""
    return sorted(TOP - 1 - (TOP - a) - j for k in (1, 2) for a, x in places(info, k) if x is not None for j in range(6 if x >= 0x10000 else 2))


def build(name="pg"):
    d = translated()
    t = time.time()
    text = d["text"]
    ext = sorted({l[6:-3] for l in text if l.startswith(" jsr (")})
    lines = ["        mc68030", "POOL equ 1", f"B equ ${TOP:x}", f"        org ${ORG - 8:x}", " dc.l evtab,last", *text, (HERE / "rt/rt.s").read_text(), (HERE / "rt/shapes.s").read_text(), (HERE / "rt/plan.s").read_text(), (HERE / "rt/ground.s").read_text(), (HERE / "rt/panes.s").read_text(),
             *(f"{x}:" for x in ext), " illegal", " cnop 0,4", "evtab:", *(f" dc.l {l}" for l, *_ in d["events"]), "pointed:", *(f" dc.l f{v:05x}" for v in d["pointed"]),
             *(f" dc.l L{v:05x}" for v, _ in d["places"]), *driver_tables(d), " cnop 0,4", "last:", "rt_es: dc.w 0", "rt_df: dc.b 0", "rt_if: dc.b -1", " GROUND_VARS 0", " PANE_VARS", " SHAPE_VARS kept,kept_end,-1", "kept:", f" ds.b {KEPT}", "kept_end:", " ds.b GR_BYTES+GR_SPARE"]
    b = assemble(name, lines)
    pickle.dump({k: d[k] for k in ("events", "pointed", "code", "own", "bad", "places", "owner")}, open(OUT / f"{name}.pick", "wb"))
    print(f"{len(d['events'])} events, {len(b)} bytes, {round(time.time() - t, 1)} s")
    return b


if __name__ == "__main__":
    build()
