"""Translate, assemble and load for the lockstep test, or for the Falcon.

    python translate/build.py          build/translate/uw2.s and uw2.bin
Target artefact: no DOS counterpart; the output is derived from the player's file.
"""
import collections
import pickle
import re
import struct
import subprocess
import sys
import time
from pathlib import Path

import asmunits
import known
import peep
from emit import DG, LOAD, NATIVE, Emit, program
from natives import written

ROOT = Path(__file__).resolve().parents[1]
HERE = Path(__file__).resolve().parent
OUT = ROOT / "build/translate"
VASM = ROOT.parents[2] / "F030Arcade/third_party/vasm/vasmm68k_mot.exe"
ORG = 0x10000
HEAD = 52                   # bytes of addresses for lock.py before it
K = (DG * 16 + 1) & 0xFFFF
GTOP = 0x800000 + K
EMSTOP = 0x1200001
VRAM, VMAP = 0x1300000, 0x1340000
BOTH = (0x3E49, 0x8160F, 0x8D33, 0x8BC8, 0x8AB7)            # written by hand, and the original uses ports or calls other functions: each side runs its own
PORTS = ("rt_int", "rt_in", "rt_out", "rt_rep_outs")


def fartable(p):
    """Every address the program can call through a pointer."""
    t = {}
    for e in set(p.f.funcs) | set(NATIVE):
        u = p.f.unit.get(e) or p.f.find_unit(e)
        if u is None or u.overlay or not (e in p.at or e in NATIVE):
            continue
        t[(u.seg + LOAD) << 16 | (e - u.base)] = e
    for u in p.im.units:
        for so, e in u.stubs.items():
            if e in p.at or e in NATIVE:
                t[(u.seg + LOAD) << 16 | so] = e
    return sorted(t.items())


def spread(offs, name):
    """Code that finds the place of a near offset, d6: a table without collisions."""
    b = 8
    while True:
        for m in range(1, 65536, 2):
            if len({(o * m & 0xFFFF) >> 16 - b for o in offs}) == len(offs):
                t = {(o * m & 0xFFFF) >> 16 - b: l for o, l in offs.items()}
                n = {(o * m & 0xFFFF) >> 16 - b: o for o in offs}
                return [f"{name}: move.w d6,d7", f" mulu.w #{m},d7"] + ([f" lsr.w #8,d7", f" lsr.w #{8 - b},d7"] if b < 8 else [f" lsr.w #{16 - b},d7"]) \
                    + [f" lea .t{name},a0", " lea (a0,d7.w*8),a0", " cmp.w 2(a0),d6", " bne.s .bad", " move.l 4(a0),a0", " jmp (a0)", ".bad: illegal", " cnop 0,4", f".t{name}:"] \
                    + [f" dc.l ${n.get(k, 0xFFFFFFFF):x},{t.get(k, 0)}" for k in range(1 << b)]
        b += 1


def tokens(im):
    """The places of the engine's commands, by number.  Those it rewrites look at its own table first."""
    at, u = asmunits.TOKENS, im.units[4]
    t = ["        cnop 0,4", "tokens:"] + [f" dc.l tw{k:02x}" if k in asmunits.TWOFOLD else f" dc.l L{u.base + im.u16(at + 2 * k):05x}" for k in range(asmunits.NTOKENS)]
    for k, (level, other) in asmunits.TWOFOLD.items():
        t += [f"tw{k:02x}: cmp.w #${level - u.base:x},{0x7FFE - (at - asmunits.WORLD) - 2 * k}(a2)", f" beq L{level:05x}", f" jmp L{other:05x}"]
    return t


def translate(units=None):
    """Everything that depends on the game alone: the code and its tables, as lines."""
    p = program()
    e = Emit(p)
    units = units if units is not None else [u.index for u in p.f.code_units if u.index not in p.f.ASM_UNITS]
    body = e.run(units)
    events = []
    for x in body:              # name the places that need the reference's help
        if x[0] == "ins":
            for k, l in enumerate(x[2]):
                if l.startswith(tuple("jsr " + q for q in PORTS)):
                    x[2].insert(k, f"I{x[1]:05x}:")
                    events.append((f"I{x[1]:05x}", x[1], 3))
                    break
        elif x[0] == "func" and x[1] not in (asmunits.DISPATCH, asmunits.VARIANT, *asmunits.UNSEEN):
            events.append((f"f{x[1]:05x}", x[1], 1))
    for x in p.f.targets[asmunits.DISPATCH]:        # the engine's commands: events like functions
        if x in p.at and x not in p.f.funcs:
            events.append((f"L{x:05x}", x, 1))
    if e.errors:
        for k, v in e.errors.most_common(20):
            print(f"{v:5d} {k}", " ".join(f"{x:05x}" for x in e.where[k][:8]))
        raise SystemExit("not everything can be translated")
    text, _ = peep.tidy(e.source(body))
    far = fartable(p)
    size = 1
    while size < len(far):
        size *= 2
    used = {t for t in e.used_natives} | {t for _, t in far if t in NATIVE}
    tail = ["fartab:"] + [f" dc.l ${k:x},{'f%05x' % v if v not in NATIVE else NATIVE[v][0]}" for k, v in far] \
        + [" dc.l $ffffffff,0"] * (size - len(far))
    for u, ts in sorted(e.nears.items()):
        lo = p.im.units[u].base
        tail += spread({t - lo: NATIVE[t][0] if t in NATIVE else f"L{t:05x}" for t in ts}, f"rt_near{u}")
    if any("[tokens," in l for l in text):
        tail += tokens(p.im)
    tail += [f"h_sp{k:x}: ds.l 3" for k in sorted(e.spcells)]
    # what is not a branch of the text and still goes to a place in it
    outside = {w for l in tail for w in re.findall(r"[A-Za-z_]\w*", l)} | {l for l, _, k in events if k == 1}
    outside |= {w for f in (HERE / "rt").rglob("*.s") for w in re.findall(r"\b[LfR][0-9a-f]{5}\b", f.read_text(encoding="utf-8"))}
    text, n = known.tidy(text, outside)
    print("known values:", dict(n))
    ints = {l.split()[1] for x in body if x[0] == "ins" for l in x[2] if l.startswith("jsr rt_int")}
    pick = {"own": sorted(a for a in p.at if p.f.unit[a].index in units), "natives": sorted(used),
            "funcs": {f"f{x:05x}": x for x in e.funcs},
            "returns": {i.a + i.cs.size for i in p.ins.values() if i.m in ("call", "lcall")},
            "ignore": sorted(c * 16 + o for c, o in e.stackcells), "stack": {x: p.stackof(x) for x in e.funcs if p.stackof(x) and x not in asmunits.OTHER_SS},
            "data": {x: p.stackof(x) for x in e.funcs if p.stackof(x) and p.f.unit[x].index == 3 and x not in asmunits.OTHER_DS}}
    return {"text": text, "tail": tail, "size": size, "events": events, "used": sorted(used), "ints": sorted(ints), "pick": pick, "names": {a: NATIVE[a][0] for a in used},
            "kind": {a: {"far": 4, "near": 2, None: 4}[p.kind.get(a) or asmunits.HANDS.get(a)] for a in used}}


SOURCES = "asmunits", "emit", "flow", "image", "known", "natives", "patches", "peep", "state", "build"


def translated():
    """The same from the last time, if neither the translator nor the game has changed."""
    f = OUT / "uw2.lines"
    src = [HERE / f"{x}.py" for x in SOURCES]
    if f.exists() and f.stat().st_mtime > max(x.stat().st_mtime for x in src):
        return pickle.load(open(f, "rb"))
    t = time.time()
    d = translate()
    OUT.mkdir(parents=True, exist_ok=True)
    pickle.dump(d, open(f, "wb"))
    print("translated:", len(d["text"]), "lines,", round(time.time() - t, 1), "s")
    return d


MACROS = ["BAD macro", "        illegal", "        dc.l \\1", "        endm",
          "GREL macro", "        endm",
          "SEGA macro", "        lsl.l #4,d6", "        cmp.l #$e0000,d6", "        bcs.s .n\\@", "        jsr rt_ems",
          ".n\\@:  move.l #G-$7fff,\\1", "        sub.l d6,\\1", "        endm"]
CELLS = [" cnop 0,4", "g_ebp: dc.w 0", "g_bp: dc.w 0", "g_gsb: dc.l 0", "g_es: dc.w 0", "g_ds: dc.w 0", "g_gs: dc.w 0", "g_quiet: dc.w 0", " even", "rt_emsd: ds.l 4"]
# the sound card for lock.py: a list of its register writes, and one is there
RING = [f"n_{asmunits.DRV + 0x19EB:05x}: lea opl_ring,a0", " move.l (a0),d6", " addq.l #1,(a0)+", " and.l #$fff,d6", " lea (a0,d6.l*2),a0", " move.b d1,(a0)+", " move.b d2,(a0)", " rts",
        f"n_{asmunits.DRV + 0x1A10:05x}:", f"n_{asmunits.DRV + 0x1A73:05x}: moveq #1,d0", " rts", " cnop 0,4", "opl_ring: ds.b 8196", " cnop 0,4"]
COMMON = ("calls", "natives", "video", "draw", "fast", "spans", "pictures", "view16", "faces", "late", "things16", "engine", "scene", "moves")


def assemble(name, lines):
    s = OUT / f"{name}.s"
    s.write_text("\n".join(lines) + "\n", newline="\n")
    r = subprocess.run([str(VASM), "-m68030", "-Fbin", "-quiet", "-nowarn=62", "-L", str(OUT / f"{name}.lst"), "-o", str(OUT / f"{name}.bin"), str(s)], capture_output=True, text=True)
    if r.returncode:
        print(r.stderr[:3000], r.stdout[:2000])
        raise SystemExit(1)
    return (OUT / f"{name}.bin").read_bytes()


def build(name="uw2"):
    """For lock.py: every DOS call, port and unwritten routine is an event."""
    d = translated()
    t = time.time()
    real = written()
    names = d["names"]
    events = d["events"] + [(names[a], a, (4 if names[a] in real else 2) | d["kind"][a] << 4) for a in d["used"] if (names[a] not in real or a in BOTH) and a < asmunits.DRV]
    lines = ["        mc68030", f"G equ ${GTOP:x}", "        org $%x-%d" % (ORG, HEAD), f"VRAM equ ${VRAM:x}", f"VMAP equ ${VMAP:x}", f"P16INDEX equ ${VMAP + 0x4000:x}",
             " dc.l evtab,g_es,g_ds,rt_emsd,last,rt_zdiv,v_state,v_plane,v_latch,g_ebp,g_gs,g_gsb,opl_ring", *MACROS, f"FARSIZE equ {d['size']}",
             *d["text"], *((HERE / f"rt/{q}.s").read_text() for q in COMMON), *d["tail"],
             *(f"{names[a]}: illegal" for a in d["used"] if names[a] not in real and a < asmunits.DRV),
             "rt_inb:", "rt_inw:", "rt_outb:", "rt_outw:", "rt_rep_outsb:", *(f"{x}:" for x in d["ints"]), " illegal",
             "vga_mask: and.w #15,d7", " move.w d7,v_state", " rts", *CELLS, *RING, "evtab:", *(f" dc.l {l},${k << 24 | a:x}" for l, a, k in events), " dc.l 0,0", "last:"]
    b = assemble(name, lines)
    print(len(events), "events,", len(b), "bytes,", round(time.time() - t, 1), "s")
    pickle.dump(d["pick"], open(OUT / f"{name}.pick", "wb"))
    return b


if __name__ == "__main__":
    build()
