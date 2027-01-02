"""Every block of the program and of its translation, from the same random state: do they do the same?

    python translate/blocks.py [runs] [enough] [seed]       all, several processes at once
    python translate/blocks.py at ADDRESS [runs] [seed]     the blocks of one function
    python translate/blocks.py left [how many]              what no run has got through, from the last time
    python translate/blocks.py errors [how many] [seed]     does it see one?  One bit of the translation is turned at a time

JOBS: how many processes (8).

The lockstep (storm.py, states.py) sees what a player meets.  This sees the rest: a run begins at a label, with any
registers, flags and stack, in the memory of a flight of which some bytes that the block reads are others each time, and goes
from label to label; a call comes back at once.  Registers, stack pointer, the flags that are still read and every byte
written have to agree at each.  pc/blocks.h.  Target artefact: no DOS counterpart.
"""
import bisect
import concurrent.futures
import ctypes as C
import os
import pickle
import random
import re
import subprocess
import sys
import time
from pathlib import Path

import build
import lock
import natives
import pcrun
from emit import FLAGS, Emit
from flow import Flow, program
from pcrun import CODED, HERE, OUT, SHIFT
from storm import Storm

NONE = -0x7FFFFFFF
JOBS = int(os.environ.get("JOBS", "8"))


def library():
    return pcrun.compiled(OUT / "blocks.dll", [HERE / f"pc/{x}" for x in ("cpu.c", "hw.c", "lock.c", "blocks.h")] + lock.core(), ["-DBLOCKS", "-Wno-format-truncation", "-I", str(lock.MUS)])


def table():
    """What the translator knows of each block, kept as long as nothing of it changes."""
    f = OUT / "blocks.table"
    if f.exists() and f.stat().st_mtime > max((build.HERE / f"{x}.py").stat().st_mtime for x in build.SOURCES):
        return pickle.load(open(f, "rb"))
    fl = Flow(program()[0])
    e = Emit(fl, build.native(fl), natives.SKIP, build.anchor(fl))
    text = e.program()
    at = {int(m[1], 16) for l in text if (m := re.match(r"L_([0-9a-f]{5,6}):", l))}
    pairs = [(a, t) for a in e.code if fl.insns[a].mnemonic.endswith("jmp") and fl.insns[a].operands[0].type != 2 for t in e.succ(a)]
    order = ("eax", "ebx", "ecx", "edx", "esi", "edi", "ebp")
    dead = {a: sum(1 << k for k, x in enumerate(order) if not e.still_read(x, a)) for a in at}
    # a walk's own first block trusts the one before it: the counter and the entry's address are of the same entry
    heads = sorted({max(x for x in at | (e.entries & e.code) if x <= a) for a in e.walks})
    d = {"dead": dead, "heads": heads, "insns": {a: (fl.insns[a].size, fl.insns[a].mnemonic) for a in e.code}, "labels": sorted(at), "entries": sorted(e.entries & e.code), "at": e.at,
         "live": {a: "".join(sorted(e.live_in.get(a, ""))) for a in at | e.entries}, "pops": dict(e.pops), "pairs": pairs, "skipped": sorted(e.skipping & e.code)}
    pickle.dump(d, open(f, "wb"))
    return d


def begin(name, mission="b1m3bm"):
    """The lockstep in a flight, and what blocks.h needs."""
    lib = library()
    lock.library = lambda: lib
    G = Storm(name, ticks=400, big=False, sound=1, args=rf"/trebla /320 mission\{mission}")
    G.quiet = True
    G.fly()
    G.flight(random.Random(1))
    d, L = table(), lib
    arr = lambda t, n: (t * CODED).in_dll(L, n)
    host, depth, frame, needs, after, insn, pops = arr(C.c_uint32, "host_of"), arr(C.c_int32, "depth_of"), arr(C.c_int32, "frame_of"), arr(C.c_uint8, "needs"), arr(C.c_uint8, "after_call"), arr(C.c_uint8, "insn"), arr(C.c_uint32, "pops_of")
    kind, addr = (C.c_uint8 * 0xA00000).in_dll(L, "tkind"), (C.c_uint32 * 0xA00000).in_dll(L, "taddr")
    for k in range(CODED):
        depth[k] = NONE
    for a in G.label:
        host[a + SHIFT] = G.label[a]
    mine = set(d["labels"]) - set(d["entries"])
    for m in re.finditer(r"^([0-9A-F]{8}) L_([0-9a-f]{5,6})\s*$", (build.OUT / "tie.lst").read_text(encoding="latin-1"), re.M):
        h, a = int(m[1], 16), int(m[2], 16)
        if a in mine:
            host[a + SHIFT] = h
            if not kind[h >> 1]:
                kind[h >> 1], addr[h >> 1] = 3, a + SHIFT
    for a in (*d["labels"], *d["entries"]):
        x, y = d["at"].get(a, (None, None))
        depth[a + SHIFT], frame[a + SHIFT] = NONE if x is None else x, NONE if y is None else y
        needs[a + SHIFT] = sum({"C": 1, "O": 2, "Z": 4, "S": 8}.get(c, 0) for c in d["live"].get(a, ""))
    for a, (size, m) in d["insns"].items():
        insn[a + SHIFT] = 1
        if m == "call":
            after[a + size + SHIFT] = 1
    deads = arr(C.c_uint8, "dead_of")
    for a, n in d["dead"].items():
        deads[a + SHIFT] = n
    for a, n in d["pops"].items():
        pops[a + SHIFT] = n
    pair = (C.c_uint64 * (1 << 17)).in_dll(L, "pair")
    for a, t in d["pairs"]:
        key = a + SHIFT << 32 | t + SHIFT
        h = (key * 0x9E3779B97F4A7C15 & (1 << 64) - 1) >> 47
        while pair[h] and pair[h] != key:
            h = h + 1 & (1 << 17) - 1
        pair[h] = key
    esp = G.R.r[pcrun.ESP] - 0x1000 & ~15
    C.c_uint32.in_dll(L, "sp0").value = esp
    G.brk[SHIFT + 0x10000] = 0
    L.blocks_begin()
    L.blocks.argtypes = [C.POINTER(C.c_uint32), C.c_uint32, C.c_uint32, C.c_uint32, C.c_uint64]
    L.blocks.restype = C.c_uint32
    return G, d, L


def run(G, d, L, at, most, enough, seed):
    n = L.blocks((C.c_uint32 * len(at))(*(a + SHIFT for a in at)), len(at), most, enough, seed)
    k = C.c_uint32.in_dll(L, "nbdiff").value
    lines = [bytes((C.c_char * 512).from_buffer((C.c_char * (64 * 512)).in_dll(L, "bdiff"), 512 * j)).split(b"\0")[0].decode() for j in range(k)]
    return n, lines


def part(k, of, most, enough, seed):
    t = time.time()
    G, d, L = begin(f"blocks{k}")
    at = sorted({*d["labels"], *d["entries"]} - set(d["heads"]))[k::of]
    n, lines = run(G, d, L, at, most, enough, seed)
    proved, good, tried = ((ty * CODED).in_dll(L, x) for ty, x in ((C.c_uint8, "proved"), (C.c_uint32, "good"), (C.c_uint32, "tried")))
    pickle.dump({"proved": [a for a in d["insns"] if proved[a + SHIFT]], "never": [a for a in at if not good[a + SHIFT]], "differ": n, "lines": lines, "segments": C.c_uint64.in_dll(L, "segments").value,
                 "runs": sum(tried[a + SHIFT] for a in at), "walks": [tuple((C.c_uint32 * 3).from_buffer((C.c_uint32 * 3072).in_dll(L, "walks"), 12 * j)) for j in range(C.c_uint32.in_dll(L, "nwalks").value)]}, open(OUT / f"blocks{k}.part", "wb"))
    print(f"part {k}: {len(at)} blocks, {n} differ, {time.time() - t:.0f} s")


def summary(of):
    d = table()
    p = [pickle.load(open(OUT / f"blocks{k}.part", "rb")) for k in range(of)]
    proved = {a for x in p for a in x["proved"]}
    never = sorted(a for x in p for a in x["never"])
    lines = [l for x in p for l in x["lines"]]
    for l in lines[:40]:
        print(l)
    walks = {w for x in p for w in x["walks"]}
    print(len({w[0] for w in walks}), "places where a walk through a table leaves a register that is not read any more:", *(f"{f - SHIFT:x}>{t - SHIFT:x}" for f, t, _ in sorted(walks)))
    left = sorted(set(d["insns"]) - proved - set(d["skipped"]))
    print(f"{sum(x['runs'] for x in p)} runs, {sum(x['segments'] for x in p)} pieces compared; {len(proved)} of {len(d['insns'])} instructions; {sum(x['differ'] for x in p)} blocks differ; {len(never)} of {len(d['labels']) + len(d['entries'])} never begun")
    return left, never


def errors(first, count, seed):
    """Turns single bits of the translated code and prints those which no run notices, not even ten times as many as usual."""
    G, d, L = begin(f"blockserr{seed}")
    rows, cur = [], None
    for l in (build.OUT / "tie.lst").read_text(encoding="latin-1").split("\n"):
        if m := re.match(r"\s*(?:\d\d:([0-9A-F]{8}) ([0-9A-F]+))?\s+\d+: (.*)$", l):
            t = m[3].strip()
            if c := re.match(r";([0-9a-f]{5,6}) ", t):
                cur = int(c[1], 16)
            elif m[1] and cur and cur < max(d["entries"]) and not t.startswith("dc."):     # after the last function comes the runtime
                rows.append((int(m[1], 16), bytes.fromhex(m[2]), cur, t))
    starts = sorted({*d["labels"], *d["entries"]} - set(d["heads"]))
    proved, good, ph = (C.c_uint8 * CODED).in_dll(L, "proved"), (C.c_uint32 * CODED).in_dll(L, "good"), (C.c_uint8 * 0x1400000).in_dll(L, "ph")
    differ = C.c_uint32.in_dll(L, "nbdiff")

    def seen(near, most, enough):
        for x in near:
            good[x + SHIFT] = 0
        n = run(G, d, L, near, most, enough, 5)[0]
        differ.value = 0
        return n
    for k in range(first, count):
        R = random.Random(f"{seed} {k}")
        while True:                                     # an instruction that some run gets through
            at, code, x, t = R.choice(rows)
            i = bisect.bisect_right(starts, x) - 1
            near = starts[max(0, i - 3):i + 2]
            proved[x + SHIFT] = 0
            if not seen(near, 400, 60) and proved[x + SHIFT]:
                break
        w, bit = at + R.randrange(len(code)), 1 << R.randrange(8)
        print("try", flush=True)
        was = G.host[w]
        G.host[w] = ph[w] = was ^ bit
        if not seen(near, 3000, 400) and not seen(near, 30000, 4000):
            print(f"not seen: {x:x} {t}: byte {w - at} of {code.hex()} ^ {bit:x}", flush=True)
        G.host[w] = ph[w] = was


def child(*a):
    return subprocess.Popen([sys.executable, __file__, *map(str, a)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "part":
        part(*map(int, a[1:]))
    elif a and a[0] == "at":
        G, d, L = begin("blocksat")
        f = int(a[1], 16)
        end = min([x for x in d["entries"] if x > f] + [0xBB000])
        n, lines = run(G, d, L, sorted({x for x in (*d["labels"], *d["entries"]) if f <= x < end}), int((a + ["200"])[2]) if len(a) > 2 else 200, 20, int(a[3]) if len(a) > 3 else 1)
        print(*lines, sep="\n")
        good, tried = ((C.c_uint32 * CODED).in_dll(L, x) for x in ("good", "tried"))
        print(n, "differ;", {hex(x): (good[x + SHIFT], tried[x + SHIFT]) for x in sorted({*d["labels"], *d["entries"]}) if f <= x < end})
    elif a and a[0] == "left":
        left, never = summary(JOBS)
        print(*(f"{x:x}" for x in left[:int((a + ["100"])[1])]))
    elif a and a[0] == "error":
        errors(*map(int, a[1:]))
    elif a and a[0] == "errors":
        count, seed = map(int, (a + ["600", "1"][len(a) - 1:])[1:3])
        library(), table(), lock.built()
        each = count // JOBS

        def lane(j):
            k, missed = 0, []
            while k < each:                             # an error may also end the process: seen
                out = child("error", k, each, seed * 100 + j).communicate()[0].splitlines()
                missed += [l for l in out if l.startswith("not seen")]
                if not (n := out.count("try")):
                    sys.exit("\n".join(out[-20:]))
                k += n
            return missed
        with concurrent.futures.ThreadPoolExecutor(JOBS) as pool:
            missed = [l for m in pool.map(lane, range(JOBS)) for l in m]
        print(*missed, sep="\n")
        print(f"{each * JOBS} errors, {each * JOBS - len(missed)} seen")
    else:
        most, enough, seed = (a + ["200", "12", "1"][len(a):])[:3]
        library(), table(), lock.built()
        for k in range(JOBS):
            (OUT / f"blocks{k}.part").unlink(missing_ok=True)       # not the last run's, if a part ends early
        ps = [child("part", k, JOBS, most, enough, seed) for k in range(JOBS)]
        for p in ps:
            print(p.communicate()[0][-600:], end="")
        if any(p.returncode for p in ps):
            sys.exit("a part has ended early")
        summary(JOBS)
        sys.exit(any(pickle.load(open(OUT / f"blocks{k}.part", "rb"))["differ"] for k in range(JOBS)))
