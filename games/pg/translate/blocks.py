"""Every block of the program and of its translation, from the same random state: do they do the same?

    python translate/blocks.py [runs] [enough] [seed]       all, several processes at once
    python translate/blocks.py at ADDRESS [runs] [seed]     the blocks of one function
    python translate/blocks.py left [how many]              what no run has got through, from the last time
    python translate/blocks.py errors [how many] [seed]     does it see one?  One bit of the translation is turned at a time

JOBS: how many processes (6).

The lockstep (lock.py) sees what a player meets.  This sees the rest: a run begins at a label, with any registers, flags
and stack, in the memory of the Poland map, with the sound drivers loaded, of which some bytes that the block reads are
others each time, and goes from label to label; a call comes back at once.  Registers, stack pointer, the flags that are
still read and every byte written have to agree at each.  What the code compares with is among the random numbers, and
pointers to functions get the addresses of real ones.  pc/blocks.h.  Shape after games/tie/translate/blocks.py.
Target artefact: no DOS counterpart.
"""
import bisect
import ctypes as C
import os
import pickle
import random
import re
import struct
import subprocess
import sys
import time

import build
import drivers
import emit
import flow as F
import image
import live
import lock
import pcrun
import route
from build import HERE, ORG, OUT, TOP
from emit import EBP, ESP
from live import ALLREGS, reg
from pcrun import PC

DLL = pcrun.OUT / "blocks.dll"
JOBS = int(os.environ.get("JOBS", "6"))
VMAX = 0x80000
ORDER = (emit.EAX, emit.EBX, emit.ECX, emit.EDX, emit.ESI, emit.EDI, EBP)       # as movem has them


def library():
    lock.library()                      # the translation, and Musashi's objects
    src = [HERE / "pc/cpu.c", HERE / "pc/hw.c", HERE / "pc/lock.c"]
    objs = [pcrun.OUT / f"{x}.o" for x in ("m68kcpu", "m68kops", "softfloat")]
    if lock.newer(DLL, *src, *objs, HERE / "pc/pc.h", HERE / "pc/blocks.h"):
        pcrun.compile_(DLL, src + objs, ["-shared", "-static-libgcc", "-DBLOCKS", "-Wno-format-truncation", "-I", str(lock.MUS)])
    return C.CDLL(str(DLL))


def heights(L, f):
    """How far esp and ebp are under a function's return address at each of its instructions, where that is one number."""
    pops = {v: max((f.insns[r].ops[0][1] for r in g.rets if f.insns[r].ops), default=0) for v, g in L.functions.items()}
    at = {}
    for v, g in L.functions.items():
        st, work = {v: (0, None)}, [v]
        while work:
            w = work.pop()
            i, (d, b) = f.insns[w], st[w]
            o = i.ops
            e = o[0] if o else None
            if d is not None:
                if i.mn == "push":
                    d += 2 if e[0] == "i" and e[2] == 2 or e[0] == "r" and e[2] == 2 or e[0] == "m" and e[5] == 2 else 4
                elif i.mn == "pop":
                    d -= 2 if e[0] == "r" and e[2] == 2 or e[0] == "m" and e[5] == 2 else 4
                    b = None if e == ("r", EBP, 4) else b
                elif i.mn in ("pushfd", "popfd"):
                    d += 4 if i.mn == "pushfd" else -4
                elif i.mn in ("pushal", "popal"):
                    d += 32 if i.mn == "pushal" else -32
                elif i.mn == "call":
                    d -= pops.get(i.to, 0)
                elif i.mn == "leave":
                    d, b = None if b is None else b - 4, None
                elif e == ("r", ESP, 4) and i.mn not in ("cmp", "test"):
                    if i.mn in ("add", "sub") and o[1][0] == "i":
                        d += emit.s32(o[1][1]) * (1 if i.mn == "sub" else -1)
                    elif i.mn == "mov" and o[1] == ("r", EBP, 4):
                        d = b
                    elif i.mn == "lea" and o[1][1] == ESP and o[1][2] < 0:
                        d -= emit.s32(o[1][4])
                    elif i.mn == "lea" and o[1][1] == EBP and o[1][2] < 0:
                        d = None if b is None else b - emit.s32(o[1][4])
                    else:
                        d = None
                elif e == ("r", EBP, 4) and i.mn not in ("cmp", "test"):
                    b = d if i.mn == "mov" and o[1] == ("r", ESP, 4) else None
            for n in f.next(i):
                if n not in g.body:
                    continue
                q = st.get(n)
                r = (d, b) if q is None else tuple(x if x == y else None for x, y in zip(q, (d, b)))
                if r != q:
                    st[n] = r
                    work.append(n)
        for w, s in st.items():
            at.setdefault(w, (*s, v))
    return at, pops


def table():
    """What the translator knows of each block, kept as long as nothing of it changes."""
    file = OUT / "blocks.table"
    if file.exists() and file.stat().st_mtime > max((HERE / f"{x}.py").stat().st_mtime for x in (*build.SOURCES, "blocks")):
        return pickle.loads(file.read_bytes())
    e = emit.Emit()
    e.run()
    L, f = e.L, e.L.f
    at, pops = heights(L, f)
    d = {"labels": {}, "calls": {}, "rets": {}, "quiet": sorted(L.keep | {r for g in L.functions.values() for r in g.rets}), "pairs": []}
    odd = {v for v, g in L.functions.items() if any(f.insns[w].mn == "retf" or f.insns[w].mn == "iret" and w < F.PROGRAM for w in g.body)}
    number = lambda rs: [(emit.EAX, emit.ECX, emit.EDX, emit.EBX, ESP, EBP, emit.ESI, emit.EDI).index(r) for r in rs]
    for v in [*e.places, *(v for v in f.entries if v in e.b and v not in e.native)]:
        b, (h, fr, g) = e.b[v], at.get(v, (None, None, None))
        g = L.functions[g] if g is not None else None
        entry = v in f.entries
        saves, kept = (list(g.saves), [r for r in ORDER if r in e.kept[g.v]]) if g and g.neat else ([], [])
        stay = set(saves) - (set() if entry else set(kept)) | ({EBP} if g and g.neat and g.frame and not entry else set())
        fl = L.inn.get(v, 0) if not entry or v in live.TAKES_FLAGS else 0
        ok = h is not None and h >= 0 and g.v not in odd and (entry or not (b.cache and len(b.preds) == 1))
        d["labels"][v] = (ok, h if h is not None else -1, fr if fr is not None else -1, b.delta, bool(fl & live.C) | bool(fl & live.O) << 1 | bool(fl & live.Z) << 2 | bool(fl & live.S) << 3,
                          v in e.down, number(saves), number(kept), sum(1 << k for k in number(stay)))
    d["kids"] = {}                                          # a label that takes addresses over from the only block before it: who leads there
    for v in d["labels"]:
        if not d["labels"][v][0] and v in e.b:
            u, n = v, 0
            while not d["labels"].get(u, (0,))[0] and len(e.b[u].preds) == 1 and n < 40:
                u, n = next(iter(e.b[u].preds)), n + 1
                while u not in d["labels"] and u in e.b and len(e.b[u].preds) == 1 and n < 40:
                    u, n = next(iter(e.b[u].preds)), n + 1
            if d["labels"].get(u, (0,))[0]:
                d["kids"].setdefault(u, []).append(v)
    order = sorted(f.insns)
    d["ways"], d["jumps"] = {}, {v: i.to for v, i in f.insns.items() if i.to is not None and i.mn not in ("call", "jmp") and i.to != v + i.size}
    for v in d["labels"]:                                   # the conditional jumps up to the next label, and those behind it that belong to it
        for u in (v, *d["kids"].get(v, ())):
            k = bisect.bisect_left(order, u)
            while k < len(order) and (order[k] == u or order[k] not in d["labels"]):
                if order[k] in d["jumps"]:
                    d["ways"].setdefault(v, []).append(order[k])
                if f.insns[order[k]].mn in ("jmp", "ret"):
                    break
                k += 1
    many = 0
    for t in f.pointed:
        many |= e.clob.get(t, 0)
    for v, i in f.insns.items():
        out = L.out.get(v, 0) & ALLREGS
        if i.mn == "call":
            must = L.must.get(i.to, 0) & ALLREGS if i.to is not None else 0
            clob = (e.clob.get(i.to, 0) if i.to not in e.native else ALLREGS) if i.to is not None else many | reg(emit.EAX) | reg(emit.ECX) | reg(emit.EDX)
            d["calls"][v] = (must & ~reg(EBP), clob & ~live.SP4 & ~reg(EBP), out & ~must, pops.get(i.to, 0) if i.to not in e.native else 0)
        elif i.mn in ("int", "in", "out", "byhand"):
            must = live.effect(i)[1] & ALLREGS
            d["calls"][v] = (must, (ALLREGS & ~live.SP4 & ~reg(EBP)) if i.mn == "int" else must, out & ~must, 0)
        elif i.mn in ("ret", "iret"):
            d["rets"][v] = out
        elif i.mn == "jmp" and i.table is not None:
            d["pairs"] += [(v, u) for u in set(f.tables[i.table])]
    d["pushed"] = {v: live.pushed(fl) for v, fl in L.stacked.items()}
    d["insns"] = len(f.insns)
    d["numbers"] = {}                                       # the numbers in the code from each label on
    here = lambda w: [o[1] & 0xFFFFFFFF for o in f.insns[w].ops if type(o) is tuple and o and o[0] == "i"] if f.insns[w].mn not in ("shl", "shr", "sar", "rol", "ror") else []
    d["here"] = {v: n for k, v in enumerate(order) if (n := sorted({x for w in order[k:k + 5] for x in here(w)}))}
    for v in d["labels"]:
        k = bisect.bisect_left(order, v)
        n = {o[1] & 0xFFFFFFFF for w in order[k:k + 60] for o in f.insns[w].ops if type(o) is tuple and o and o[0] == "i" and f.insns[w].mn not in ("shl", "shr", "sar", "rol", "ror")}
        if any(f.insns[w].mn == "call" and f.insns[w].to is None for w in order[k:k + 60]):         # and somebody to call through a pointer
            n |= {image.linear(w) for w in sorted(f.pointed)[v % 7::max(1, len(f.pointed) // 12)]}
        d["numbers"][v] = sorted(n)[:200]
    file.write_bytes(pickle.dumps(d))
    return d


def begin(name):
    """The original at the Poland map, the translation beside it, and what blocks.h needs."""
    lib = library()
    lock.library = lambda: lib
    p = lock.Lock(name, sound=True)
    for n in ("wait", "run"):           # as the reference alone plays
        setattr(p, n, getattr(PC, n).__get__(p))
    snap = pcrun.OUT / "blocks.state"
    if lock.newer(snap, pcrun.OUT / "lock.dll", HERE / "route.py"):
        route.poland(p)
        q = snap.with_suffix(f".{os.getpid()}")
        p.save(q, True)                 # the song may be open
        os.replace(q, snap)
    else:
        p.load(snap)
    d, L = table(), lib
    p.mark()
    C.memset(C.addressof(p.host), 0, 0x1000000)
    m = bytes(p.mem[:build.MEMTOP])
    C.memmove(C.addressof(p.host) + TOP - build.MEMTOP, m[::-1], build.MEMTOP)
    C.memmove(C.addressof(p.host) + ORG - 8, p.bin, len(p.bin))
    for k in range(3):
        for a, x in build.jumps(p.bin, p.info, k):
            C.memmove(C.addressof(p.host) + a, x, len(x))
    arr = lambda t, n, k=VMAX: (t * k).in_dll(L, n)
    u8, u32, s32 = C.c_uint8, C.c_uint32, C.c_int32
    xk, xn, tk, ta, host = arr(u8, "xkind"), arr(u32, "xneed"), arr(u8, "tkind", 0x800000), arr(u32, "taddr", 0x800000), arr(u32, "host_of")
    n, m = len(p.info["events"]), len(p.info["pointed"])
    evtab = struct.unpack_from(">I", p.bin, 0)[0] - (ORG - 8)
    for v, h in p.label.items():
        host[v] = h
    a = C.addressof(p.host) + p.label[drivers.REGISTER]         # rt_driver stops on what is no driver, and has done its work here
    n68 = {0x6100: 4, 0x61FF: 6}[int.from_bytes(C.string_at(a, 2), "big")]
    C.memmove(a, b"\x4e\x71" * (n68 // 2), n68)
    p.starts = []
    start, depth, frame, delta, needf, down, through = arr(u8, "startable"), arr(s32, "depth_of"), arr(s32, "frame_of"), arr(s32, "delta_of"), arr(u8, "needf"), arr(u8, "down"), arr(u8, "through")
    ns, sr, nk, kr = arr(u8, "nsave"), arr(u8, "savereg", 8 * VMAX), arr(u8, "nkept"), arr(u8, "keptreg", 8 * VMAX)
    places = dict((v, (h, need)) for h, (v, need) in zip(struct.unpack_from(f">{len(p.info['places'])}I", p.bin, evtab + 4 * (n + m)), p.info["places"]))
    for v, (ok, h, fr, dl, fl, dn, saves, kept, stay) in d["labels"].items():
        if v in places:
            if xk[v] == 2:              # it begins with an INT, which is an event of its own
                continue
            host[v], need = places[v]
            if not xk[v]:
                xk[v], xn[v] = 3, need
                tk[host[v] >> 1], ta[host[v] >> 1] = 3, v
        elif not xk[v] or not host[v]:
            continue                    # written by hand
        depth[v], frame[v], delta[v], needf[v], down[v], through[v] = h, fr, dl, fl, dn, stay
        ns[v], nk[v] = len(saves), len(kept)
        sr[8 * v:8 * v + len(saves)], kr[8 * v:8 * v + len(kept)] = saves, kept
        if ok and xk[v] != 4:
            start[v] = 1
            p.starts.append(v)
    must, clob, need, pops, quiet = arr(u32, "cmust"), arr(u32, "cclob"), arr(u32, "cneed"), arr(u32, "cpops"), arr(u8, "quiet")
    C.memset(pops, 0xFF, C.sizeof(pops))
    for v, x in d["calls"].items():
        must[v], clob[v], need[v], pops[v] = x
    for v, x in d["rets"].items():
        if not xk[v]:
            xn[v] = x
    for v in d["quiet"]:
        quiet[v] = 1
    num, k = arr(u32, "num", 1 << 21), 0
    for what, at, many in (d["numbers"], arr(u32, "num_at"), arr(u8, "num_n")), (d["here"], arr(u32, "here_at"), arr(u8, "here_n")):
        for v, n in what.items():
            num[k:k + len(n)] = n
            at[v], many[v] = k, len(n)
            k += len(n)
    assert k < 1 << 21
    jto = arr(u32, "jto")
    for v, u in d["jumps"].items():
        jto[v] = u
    ways, way_at, way_n, k = arr(u32, "ways"), arr(u32, "way_at"), arr(u8, "way_n"), 0
    for v, n in d["ways"].items():
        n = n[:255]
        ways[k:k + len(n)] = n
        way_at[v], way_n[v] = k, len(n)
        k += len(n)
    kids, kid_at, kid_n, k = arr(u32, "kids"), arr(u32, "kid_at"), arr(u8, "kid_n"), 0
    for v, n in d["kids"].items():
        n = [x for x in n if x in places][:255]             # where the translation stops
        kids[k:k + len(n)] = n
        kid_at[v], kid_n[v] = k, len(n)
        k += len(n)
    pointed = arr(u8, "pointed")
    for v in p.info["pointed"]:
        pointed[v] = 1
    code = arr(u8, "iscode")
    for v in p.info["code"]:
        code[v] = 1
    pushed = arr(u32, "pushed")
    for v, x in d["pushed"].items():
        pushed[v] = x
    pair, tabled = (C.c_uint64 * (1 << 14)).in_dll(L, "pair"), arr(u8, "tabled")
    for a, t in d["pairs"]:
        tabled[a] = 1
        key = a << 32 | t
        h = (key * 0x9E3779B97F4A7C15 & (1 << 64) - 1) >> 50
        while pair[h] and pair[h] != key:
            h = h + 1 & (1 << 14) - 1
        pair[h] = key
    C.c_uint32.in_dll(L, "sp0").value = 0x780000
    sym = {m[2]: int(m[1], 16) for x in open(OUT / "pg.lst", errors="replace") if (m := re.match(r"([0-9A-F]{8}) (\w+)\s*$", x))}
    C.c_uint32.in_dll(L, "reads_at").value = sym["file_reads"]
    C.c_uint32.in_dll(L, "early_from").value = sym["mark_begin"]            # rt/panes.s, from its first function to what comes behind its last
    C.c_uint32.in_dll(L, "early_to").value = min(x for x in sym.values() if x > sym["pane_box"])
    L.blocks_begin.argtypes = [C.c_uint32]
    L.blocks_begin(TOP - emit.A3L)
    L.blocks.argtypes = [C.POINTER(C.c_uint32), C.c_uint32, C.c_uint32, C.c_uint32, C.c_uint64]
    L.blocks.restype = C.c_uint32
    p.starts.sort()
    return p, d, L


def run(L, at, most, enough, seed):
    n = L.blocks((C.c_uint32 * len(at))(*at), len(at), most, enough, seed)
    k = C.c_uint32.in_dll(L, "nbdiff").value
    raw = bytes((C.c_char * (64 * 512)).in_dll(L, "bdiff"))
    return n, [raw[512 * j:512 * j + 512].split(b"\0")[0].decode() for j in range(k)]


def errors(first, count, seed):
    """Turns single bits of the translated code and prints those that no run notices, not even ten times as many as usual."""
    p, d, L = begin(f"blockserr{seed}")
    rows, name = [], None
    for l in open(OUT / "pg.lst", errors="replace"):
        m = re.match(r"\d\d:([0-9A-F]{8}) ([0-9A-F]+)\s+\d+: (.*)", l)
        n = re.search(r": (\w+):", l)
        if n and n[1] == "rt_bad":      # behind the last function comes the runtime
            break
        if m and not m[3].strip().startswith("dc.") and len(m[2]) <= 20:
            rows.append((int(m[1], 16), bytes.fromhex(m[2]), m[3].strip()))
    host = (C.c_uint32 * VMAX).in_dll(L, "host_of")
    starts = sorted((host[v], v) for v in p.starts)
    ran, ph, mine = (C.c_uint8 * 0x800000).in_dll(L, "ran"), (C.c_uint8 * 0x1000000).in_dll(L, "ph"), p.host
    good, differ = (C.c_uint32 * VMAX).in_dll(L, "good"), C.c_uint32.in_dll(L, "nbdiff")

    def seen(near, most, enough):
        n = run(L, near, most, enough, 5)[0]
        differ.value = 0
        return n
    for k in range(first, count):
        R = random.Random(f"{seed} {k}")
        while True:                     # an instruction that some run gets to
            at, code, t = R.choice(rows)
            j = bisect.bisect_right(starts, (at, VMAX)) - 1
            near = [v for _, v in starts[max(0, j - 3):j + 2]]
            ran[at >> 1] = 0
            if near and not seen(near, 400, 60) and ran[at >> 1]:
                break
        w, bit = at + R.randrange(len(code)), 1 << R.randrange(8)
        print("try", flush=True)
        old = mine[w]
        mine[w] = ph[w] = old ^ bit
        if not seen(near, 3000, 400) and not seen(near, 30000, 4000):
            print(f"not seen: {near[-2 if len(near) > 1 else -1]:x} {t}: byte {w - at} of {code.hex()} ^ {bit:x}", flush=True)
        mine[w] = ph[w] = old


def child(*a):
    return subprocess.Popen([sys.executable, __file__, *map(str, a)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def part(k, of, most, enough, seed):
    t = time.time()
    p, d, L = begin(f"blocks{k}")
    at = p.starts[k::of]
    n, lines = run(L, at, most, enough, seed)
    proved, good, tried = ((ty * VMAX).in_dll(L, x) for ty, x in ((C.c_uint8, "proved"), (C.c_uint32, "good"), (C.c_uint32, "tried")))
    passed, went = (C.c_uint32 * VMAX).in_dll(L, "passed"), (C.c_uint32 * VMAX * 2).in_dll(L, "went")
    pickle.dump({"passed": {v: passed[v] for v in d["labels"] if passed[v]}, "went": {(v, t): went[t][v] for v in d["jumps"] for t in (0, 1) if went[t][v]}, "proved": [v for v in p.info["own"] if proved[v]], "never": [v for v in at if not good[v]], "differ": n, "lines": lines, "segments": C.c_uint64.in_dll(L, "segments").value, "early": C.c_uint32.in_dll(L, "early").value,
                 "runs": sum(tried[v] for v in at), "starts": len(at), "labels": len(d["labels"])}, open(OUT / f"blocks{k}.part", "wb"))
    print(f"part {k}: {len(at)} blocks, {n} differ, {time.time() - t:.0f} s")


def summary(of):
    p = [pickle.load(open(OUT / f"blocks{k}.part", "rb")) for k in range(of)]
    own = set(pickle.load(open(OUT / "pg.pick", "rb"))["own"])
    proved = {a for x in p for a in x["proved"]}
    for l in [l for x in p for l in x["lines"]][:60]:
        print(l)
    routes = bytearray(VMAX)
    for f in (OUT / "cov").iterdir():
        if "." not in f.name:
            for v, x in enumerate(f.read_bytes()):
                routes[v] |= x
    left = sorted(own - proved)
    passed = {v: sum(x["passed"].get(v, 0) for x in p) for v in pickle.load(open(OUT / "blocks.table", "rb"))["labels"]}
    print(f"{sum(n >= 100 for n in passed.values())} of {len(passed)} blocks run a hundred times or more, {sum(0 < n < 100 for n in passed.values())} less often, {sum(not n for n in passed.values())} never")
    went = [sum(x["went"].get((v, t), 0) for x in p) for v in pickle.load(open(OUT / "blocks.table", "rb"))["jumps"] for t in (0, 1)]
    print(f"{sum(n >= 50 for n in went)} of {len(went)} ways out of a conditional jump gone fifty times or more, {sum(0 < n < 50 for n in went)} less often, {sum(not n for n in went)} never")
    print(f"{of} of {of} parts; {sum(x['runs'] for x in p)} runs, {sum(x['segments'] for x in p)} pieces compared; {sum(x['differ'] for x in p)} blocks differ; {sum(x['starts'] for x in p)} of {p[0]['labels']} labels begun at, "
          f"{sum(len(x['never']) for x in p)} of them without a result; {sum(x['early'] for x in p)} runs thrown away as panes.s read beyond the memory; {len(proved)} of {len(own)} instructions ({100 * len(proved) / len(own):.1f} %), with the routes {len([v for v in own if v in proved or routes[v]])}")
    return left, [v for v in left if not routes[v]]


if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "part":
        part(*map(int, a[1:]))
    elif a and a[0] == "at":
        p, d, L = begin("blocksat")
        f = int(a[1], 16)
        end = min([x for x in p.label if x > f and x in d["labels"]] + [VMAX])
        at = [x for x in p.starts if f <= x < end]
        n, lines = run(L, at, int(a[2]) if len(a) > 2 else 200, 20, int(a[3]) if len(a) > 3 else 1)
        print(*lines, sep="\n")
        good, tried = ((C.c_uint32 * VMAX).in_dll(L, x) for x in ("good", "tried"))
        print(n, "differ;", C.c_uint32.in_dll(L, "early").value, "thrown away in panes.s;", {hex(x): (good[x], tried[x]) for x in at})
    elif a and a[0] == "error":
        errors(*map(int, a[1:]))
    elif a and a[0] == "errors":
        from concurrent.futures import ThreadPoolExecutor
        count, seed = map(int, (a[1:] + ["600", "1"][len(a) - 1:])[:2])
        library(), table()
        each = count // JOBS

        def lane(j):
            k, missed = 0, []
            while k < each:             # an error may also end the process: seen
                out = child("error", k, each, seed * 100 + j).communicate()[0].splitlines()
                missed += [l for l in out if l.startswith("not seen")]
                if not (n := out.count("try")):
                    raise SystemExit("\n".join(out[-20:]))
                k += n
            return missed
        with ThreadPoolExecutor(JOBS) as pool:
            missed = [l for m in pool.map(lane, range(JOBS)) for l in m]
        print(*missed, sep="\n")
        print(f"{each * JOBS} errors, {each * JOBS - len(missed)} seen")
    elif a and a[0] == "left":
        left, both = summary(JOBS)
        print(*(f"{x:x}" for x in both[:int((a + ["100"])[1])]))
    else:
        most, enough, seed = (a + ["200", "12", "1"][len(a):])[:3]
        library(), table()
        begin("blocks") if lock.newer(pcrun.OUT / "blocks.state", pcrun.OUT / "lock.dll", HERE / "route.py") else None
        for q in [child("part", k, JOBS, most, enough, seed) for k in range(JOBS)]:
            o = q.communicate()[0]
            print(o[-600:], end="")
            if q.returncode:
                raise SystemExit("a part did not end")
        summary(JOBS)
