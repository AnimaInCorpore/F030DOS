"""Call the game's C functions one by one, the original beside the translation, to reach what play does not.

    python translate/fuzz.py SEED LEVEL [SECONDS] [at FUNCTION…]

After some play on LEVEL, in which the arguments of the calls are noted, everything is kept as it is.  Then
each function with instructions that no run has executed yet is called again and again, from that same
state: with arguments that were noted, with others of the same kind, with constants that it compares with,
and with some of the variables and object fields changed that it looks at.  What reaches something new is
varied further.  Every write is compared, as in lock.py.

Arguments that no caller would pass may lead the original astray: over its code, its stack, an endless loop.
What is then different says nothing about the translation.  Such calls show by the original reading, or
copying, a byte that already was another one in the translation without any comparison having found it: they
are counted as "led astray".  What differs without that has to be looked at.
Writes build/pc/play/fSEED.cov and build/pc/fuzz/SEED.txt.  Target artefact: no DOS counterpart.
"""
import bisect
import collections
import ctypes as C
import random
import re
import struct
import sys
import time
from pathlib import Path

import numpy as np

import lock
import pcrun
from emit import program
from lock import DG, Lock, newgame
from pcrun import SP, SS
from play import LOOP
from tour import Tour, open_tiles

lock.DLL = pcrun.OUT / "fuzz.dll"           # its own, as others may be running
OUT = pcrun.OUT / "fuzz"
EVENTS = 3000                               # so long may a call last
ROOM = 48                                   # words behind the arguments, for pointers to what would be a caller's variables
BREAK = 0x9E                                # the end of the C library's heap in DGROUP; the stack comes after it


class Kept:
    """All of the harness's memory, both machines included, but not what is counted."""
    def __init__(self, lib, keep):
        base = lib._handle
        rd = lambda a, n: C.string_at(base + a, n)
        pe = struct.unpack("<I", rd(0x3C, 4))[0]
        n, opt = struct.unpack("<H", rd(pe + 6, 2))[0], struct.unpack("<H", rd(pe + 20, 2))[0]
        spans = []
        for k in range(n):
            h = rd(pe + 24 + opt + 40 * k, 40)
            size, at, flags = struct.unpack_from("<2I", h, 8) + struct.unpack_from("<I", h, 36)
            if flags & 0x80000000 and h[:6] in (b".data\0", b".bss\0\0"):
                spans.append((base + at, base + at + size))
        for name, size in keep:
            a = C.addressof(C.c_uint8.in_dll(lib, name)); b = a + size
            spans = [q for lo, hi in spans for q in ((lo, min(hi, a)), (max(lo, b), hi)) if q[0] < q[1]]
        self.spans = [(a, b - a, C.create_string_buffer(C.string_at(a, b - a), b - a)) for a, b in spans]
        self.size = sum(n for _, n, _ in self.spans)

    def back(self):
        for a, n, x in self.spans:
            C.memmove(a, x, n)


class Shape:
    """What a function's code says about its arguments and about what it looks at."""
    def __init__(self, f, e, end):
        self.far, self.near, self.bytes, self.consts, self.globals, self.fields = set(), set(), set(), set(), set(), set()
        self.words = 0
        came = {}                           # register -> how it was loaded
        ins = [f.insns[a] for a in range(e, end) if a in f.insns]
        for k, i in enumerate(ins):
            ops = i.operands
            for o in ops:
                if o.type != 3:
                    continue
                m = o.mem
                b, x, d = (i.reg_name(m.base) if m.base else None), (i.reg_name(m.index) if m.index else None), m.disp & 0xFFFF
                if b == "bp" and not x and 6 <= d < 0x40:
                    self.words = max(self.words, (d - 6) // 2 + (2 if o.size == 4 else 1))
                    if i.mnemonic in ("les", "lds"):
                        self.far.add((d - 6) // 2)
                    elif o.size == 1:
                        self.bytes.add((d - 6) // 2)
                elif not b and not x:
                    if i.mnemonic in ("cmp", "test") or i.mnemonic == "mov" and k + 1 < len(ins) and ins[k + 1].mnemonic in ("cmp", "test", "or"):
                        self.globals.add((d, o.size))
                elif b in came or x in came:
                    how, at = came.get(b) or came.get(x)
                    if how == "arg":
                        self.near.add(at)
                    if how in ("argfar", "arg"):
                        self.fields.add((how, at, d, o.size))
                    else:
                        self.fields.add((how, at, d, o.size))
            if i.mnemonic in ("cmp", "sub", "and", "test", "mov") and len(ops) == 2 and ops[1].type == 2:
                self.consts.add(ops[1].imm & 0xFFFF)
            if ops and ops[0].type == 1 and i.mnemonic in ("mov", "les", "lds", "lea", "pop", "add", "xor", "shl", "sub") and i.reg_name(ops[0].reg) in ("bx", "si", "di"):
                r = i.reg_name(ops[0].reg)
                if i.mnemonic in ("mov", "les") and ops[1].type == 3:
                    m = ops[1].mem
                    b, d = (i.reg_name(m.base) if m.base else None), m.disp & 0xFFFF
                    if b == "bp" and not m.index and 6 <= d < 0x40:
                        came[r] = ("argfar" if i.mnemonic == "les" else "arg", (d - 6) // 2)
                    elif not b and not m.index:
                        came[r] = ("farvar" if i.mnemonic == "les" else "var", d)
                    else:
                        came.pop(r, None)
                elif i.mnemonic != "add":
                    came.pop(r, None)
        self.consts = sorted(self.consts)


def main():
    seed, level = int(sys.argv[1]), int(sys.argv[2])
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3] != "at" else 600
    only = [int(x, 16) for x in sys.argv[sys.argv.index("at") + 1:]] if "at" in sys.argv else None
    r = random.Random(seed)
    OUT.mkdir(exist_ok=True)
    say = open(OUT / f"{seed}.txt", "w", encoding="utf-8")

    p = program(); f = p.f
    own = np.array([a for a in sorted(p.at) if a < 0xA5080 and f.unit[a].index not in f.ASM_UNITS])
    fn = sorted(e for e in f.funcs if e in p.at and e < 0xA5080 and f.unit[e].index not in f.ASM_UNITS)
    of = lambda a: bisect.bisect_right(fn, a) - 1
    done = np.zeros(0x100000, bool)
    for x in (pcrun.OUT / "play").glob("*.cov"):
        b = np.frombuffer(x.read_bytes(), np.uint8) & 1
        done[:len(b)] |= b.astype(bool)
    end = {e: fn[k + 1] if k + 1 < len(fn) else 0xA5080 for k, e in enumerate(fn)}
    todo = {e: [] for e in fn}
    for a in own:
        if not done[a]:
            todo[fn[of(a)]].append(a)

    pc = Lock(f"fuzz{seed}")
    lib = pc.lib
    fars = {}
    for e in fn:                            # those a far call reaches, with arguments on the stack
        try:
            last = [f.insns[a].mnemonic for a in range(e, end[e]) if a in f.insns]
            if p.compiled(e) and "retf" in last and e in pc.label:
                pc.far(e); fars[e] = Shape(f, e, end[e])
        except StopIteration:
            pass
    near = collections.defaultdict(set)     # what a function calls near
    for site, (how, t) in f.calls.items():
        if t in todo and site < 0xA5080:
            near[fn[of(site)]].add(t)
    def behind(e, deep=3):
        s = {e}
        for k in range(deep):
            s |= {t for q in s for t in near[q] if t not in fars or not done[t]}
        return s
    want = {e: sum(len(todo[q]) for q in behind(e)) for e in fars}
    targets = [e for e in fars if want[e]] if only is None else only
    print(len(fn), "functions,", len(fars), "to be called,", len(targets), "with something new, of", sum(map(len, todo.values())), "instructions", flush=True)

    number = (C.c_uint16 * 0x100000).in_dll(lib, "sampleof")
    for k, e in enumerate(fars):
        number[e] = k + 1
    newgame(pc)
    t = Tour(pc, seed)
    t.teleport(level, *r.choice(open_tiles(level)))
    for k in range(8):
        t.idle(); t.alive(); t.play(12000)
        q = t.people()
        for x in r.sample(q, min(2, len(q))):
            t.talk(x); t.idle()
        t.idle(); t.teleport(level, *r.choice(open_tiles(level)))
    t.idle(); t.alive()
    pc.until(LOOP)
    for k in range(len(number)):
        number[k] = 0
    n = (C.c_uint32 * 4096).in_dll(lib, "nsamples")
    s = np.frombuffer((C.c_uint16 * (4096 * 24 * 12)).in_dll(lib, "samples"), np.uint16).reshape(4096, 24, 12).copy()
    noted = {e: s[k + 1, :min(24, n[k + 1])].tolist() for k, e in enumerate(fars)}
    ints, farp, nearp = [], [], []
    for e, sh in fars.items():
        for x in noted[e]:
            for j in range(min(12, sh.words)):
                if j in sh.far and j < 11:
                    farp.append((x[j], x[j + 1]))
                elif j in sh.near:
                    nearp.append(x[j])
                elif j - 1 not in sh.far:
                    ints.append(x[j])
    pointers = {g for sh in fars.values() for how, g, *_ in sh.fields if how in ("var", "farvar")}
    pointers |= {g + 2 for sh in fars.values() for how, g, *_ in sh.fields if how == "farvar"}
    stack = t.w(BREAK)
    farp = [x for x in farp if not (x[1] == DG and x[0] >= stack) and x[1] < 0xA000 and x[1] >= DG]
    nearp = [x for x in nearp if 0x100 < x < stack]
    ints = [x for x in ints if x < stack or x > 0xFF00]
    me = t.me()
    farp = sorted(set(farp)); farp += [me] * max(1, len(farp) // 8)
    q = t.things()
    farp += [x[:2] for x in t.people()] + [x[2] for x in r.sample(q, min(60, len(q)))]
    farp += [(None, DG)] * (len(farp) // 5 + 1)
    nearp = sorted(set(nearp)) + [t.w(0x827A)] * 5
    nearp += [None] * (len(nearp) // 3 + 1)
    ints = sorted(set(ints))
    print("level", level, len(farp), "far,", len(nearp), "near pointers,", len(ints), "other words,", pc.events.value, "events", flush=True)

    fuzzing = C.c_int.in_dll(lib, "fuzzing"); fuzzing.value = 1
    lib.lock_even()
    cnt = np.frombuffer(pc.cnt, np.uint32)
    kept = Kept(lib, (("cnt", 0x400000), ("tkind", 0xA00000), ("taddr", 0x2800000), ("xkind", 0x100000),
                      ("sampleof", 0x200000), ("samples", 4096 * 24 * 12 * 2), ("pcs", 0x40000), ("fuzz_files", 256 * 8), ("nfuzz_files", 4),
                      ("expss", 0x200000), ("expds", 0x200000), ("own", 0x100000), ("ignore", 0x110000), ("unread", 0x400000), ("ems_odd", 0x400000), ("ems_use", 0x1000000),
                      # what they hold is no longer true after another count of these, which only goes up
                      *((x, 0x5500000 // 4) for x in ("dirty_seen", "dirty_at", "tseen", "tdirty_at")), ("dirty_gen", 4), ("tgen", 4),
                      *((x, 0x800000) for x in ("dirty", "tdirty", "pend", "inside", "keep"))))
    print(kept.size >> 20, "MB kept", flush=True)
    seen = cnt > 0
    seen[:len(done)] |= done
    before = int(seen[own].sum())

    def word(sh, j, e):
        q = r.random()
        if q < .35 and sh.consts:
            return r.choice(sh.consts) + r.choice((0, 0, 0, 1, -1))
        if q < .6:
            return r.randrange(0, r.choice((2, 4, 16, 64, 512)))
        if q < .85 and ints:
            return r.choice(ints)
        return r.choice((0, 1, 2, -1, 0xFF, r.randrange(1024), 1 << r.randrange(16)))

    def settle(x):
        """None becomes a place in the room behind the arguments."""
        top = (pc.R.r[SP] & 0xFFFF) - 2 * ROOM
        return [top + 2 * r.randrange(ROOM // 2) if w is None else w & 0xFFFF for w in x]

    def arguments(e):
        sh = fars[e]
        n = max(sh.words, 0)
        x = [word(sh, j, e) & 0xFFFF for j in range(n)]
        for j in range(n):
            if j in sh.far and j + 1 < n + 1:
                a, s = r.choice(farp)
                x[j] = a
                if j + 1 < n:
                    x[j + 1] = s
            elif j in sh.near:
                x[j] = r.choice(nearp)
        if noted[e] and r.random() < .7:
            y = r.choice(noted[e])[:n]
            for j in range(n):              # what its caller had on the stack is gone
                if stack <= y[j] <= 0xFF00 and (j in sh.far or j - 1 not in sh.far):
                    y[j] = None
                elif j in sh.far and j + 1 < n and not DG <= y[j + 1] < 0xA000:
                    y[j:j + 2] = me
            if r.random() < .3:
                x = y
            else:                           # one or two of them other than they were
                for j in r.sample(range(n), min(n, r.choice((1, 1, 2)))):
                    if j in sh.far and j + 1 < n:
                        y[j:j + 2] = x[j:j + 2]
                    elif j - 1 not in sh.far:
                        y[j] = x[j]
                x = y
        return x

    def changes(e, x):
        """Variables and fields that it looks at, given other values: [(offset, segment, size, value)]."""
        sh, o = fars[e], []
        for q in behind(e, 1):
            sq = fars.get(q) or shapes.setdefault(q, Shape(f, q, end[q]))
            for k in range(r.choice((0, 0, 1, 1, 2, 3))):
                pick = [("g", *g) for g in sq.globals if g[0] not in pointers and g[0] < stack] + [("f", *g) for g in sq.fields if q == e or g[0] in ("var", "farvar")]
                if not pick:
                    break
                c = r.choice(pick)
                if c[0] == "g":
                    at, s, size = c[1], DG, c[2]
                else:
                    _, how, w, d, size = c
                    if how == "var":
                        at, s = pc.w(DG, w) + d, DG
                    elif how == "farvar":
                        at, s = pc.w(DG, w) + d, pc.w(DG, w + 2)
                    elif w < len(x) and x[w] is not None and x[w] < stack and (how == "arg" or w + 1 < len(x)):
                        at, s = x[w] + d, DG if how == "arg" else x[w + 1]
                    else:
                        continue
                at &= 0xFFFF
                a = s * 16 + at
                if size > 2 or not (0x66080 <= a < 0x9FFF0):
                    continue
                v = pc.mem[a] | pc.mem[a + 1] << 8
                v = r.choice((r.choice(sq.consts) if sq.consts else 1, r.randrange(256), v ^ 1 << r.randrange(8 * size), v + 1, v - 1, 0, 1, v & 0xFE00 | r.randrange(512)))
                o.append((at, s, size, v & (0xFFFF if size == 2 else 0xFF)))
        return o

    # pointers to variables of callers that have returned: their next user would set them first
    stale = [g for g in sorted({g for sh in fars.values() for how, g, *_ in sh.fields if how == "var"}) if t.w(g) >= stack]
    stale += [g for g in sorted({g for sh in fars.values() for how, g, *_ in sh.fields if how == "farvar"}) if t.w(g + 2) == DG and t.w(g) >= stack]
    print(f"the heap ends at {stack:x}, the stack is at {pc.R.r[SP] & 0xFFFF:x}, pointers to nothing:", " ".join(f"{g:x}" for g in stale), flush=True)

    shapes, good = {}, collections.defaultdict(list)
    kinds, tries, new, began = collections.Counter(), 0, 0, time.time()
    odd = collections.defaultdict(list)
    returns = collections.defaultdict(set)
    calls = {k: C.c_int.in_dll(lib, k) for k in ("call_ax", "call_dx", "call_d0", "call_d3")}
    nothing, astray = collections.Counter(), collections.Counter()
    nodd = C.c_uint32.in_dll(lib, "nodd")
    passed = np.ctypeslib.as_array((C.c_uint8 * 0x100000).in_dll(lib, "passed"))
    while time.time() - began < seconds and targets:
        live = [e for e in targets if nothing[e] < 400]
        if not live:
            break
        for e in r.sample(live, len(live)):
            for k in range(12):
                if time.time() - began > seconds:
                    break
                if good[e] and r.random() < .5:
                    x, ch = r.choice(good[e])
                    x, ch = list(x), list(ch)
                    if r.random() < .5 and x:
                        y = arguments(e); j = r.randrange(len(x)); x[j] = y[j]
                    else:
                        ch = ch + changes(e, x)
                else:
                    x = arguments(e); ch = changes(e, x)
                x, plan = settle(x), x
                for at, s, size, v in ch:
                    pc.poke(at, v, size, s)
                for g in stale:
                    pc.poke(g, settle([None])[0])
                room = [r.choice((0, 0, 0, 1, 2, r.randrange(256), r.randrange(65536))) for _ in range(ROOM)]
                tries += 1
                start = time.time()
                nodd.value = 0; passed[:] = 0
                cs, ip = pc.far(e)
                q = lib.lock_call(cs, ip, pc.label[e], (C.c_uint16 * (len(x) + ROOM))(*x, *room), len(x) + ROOM)
                if q >= 0:
                    q = lib.lock_through(EVENTS)
                why = "" if q >= 0 else pc.lerr()
                if q >= 0 and not pc.calling:
                    a = DG * 16 + (pc.R.r[SP] & 0xFFFF) - 2 * ROOM
                    mine = [k for k in range(2 * ROOM) if pc.mem[a + k] != pc.tb(a + k)]
                    if mine:
                        q, why = -1, "in the caller's variables, " + " ".join(f"{k}: {pc.mem[a + k]:02x} not {pc.tb(a + k):02x}" for k in mine[:6])
                if q >= 0 and not pc.calling:
                    nothing[e] += 1
                    kinds["came back"] += 1
                    if calls["call_ax"].value != calls["call_d0"].value:
                        returns[e].add("ax")
                    if calls["call_dx"].value != calls["call_d3"].value:
                        returns[e].add("dx")
                elif q >= 0:
                    nothing[e] += 1
                    kinds["goes on"] += 1
                else:
                    nothing[e] += 2
                    mine = why.startswith(("DOS", "reference", "the reference", "the program ended"))
                    by = re.search(r"written at (\w+), translation", why)
                    if not mine and (nodd.value or by and passed[int(by[1], 16)]):     # it has read what no comparison looks at, by one of these arguments
                        astray[e] += 1
                        mine = True
                        kinds["led astray"] += 1
                    else:
                        kinds["the original fails" if mine else "DIFFERS"] += 1
                    if not mine and only and not odd[e]:
                        pc.report()
                        print("[2552]", hex(b := pc.w(DG, 0x2552)), " ".join(f"{pc.w(DG, b + 2 * k):x}" for k in range(12)), "bp-20:", " ".join(f"{pc.w(DG, (pc.R.r[5] & 0xFFFF) - 24 + 2 * k):x}" for k in range(18)))
                    if not mine:
                        key = pc.trail(1)[0] if pc.trail(1) else 0
                        if len(odd[e]) < 4:
                            odd[e].append(why)
                            say.write(f"{e:x} after {key:x}: {why}\n   with {' '.join(f'{w:x}' for w in x)} | {' '.join(f'{s:x}:{at:x}={v:x}/{size}' for at, s, size, v in ch)}\n   trail {' '.join(f'{w:x}' for w in pc.trail(8))}\n")
                            say.flush()
                now = cnt > 0
                fresh = int((now & ~seen)[own].sum())
                if fresh:
                    seen |= now; new += fresh; nothing[e] = 0
                    good[e].append((plan, ch))
                if time.time() - start > 1:     # it waits for something
                    nothing[e] += 60
                pc.lib.fuzz_back()
                kept.back(); lib.lock_fresh()
        so = f"{time.time() - began:.0f} s, {tries} calls, {new} new instructions, {', '.join(f'{v} {k}' for k, v in kinds.items())}, {len(odd)} functions differ, {len(live)} still tried"
        print("\n" + so, flush=True)
    c = np.zeros(0xA5080, np.uint8); c[seen[:0xA5080] & (cnt[:0xA5080] > 0)] = 1
    (pcrun.OUT / f"play/f{seed}.cov").write_bytes(c.tobytes())
    print("\ninstructions", before, "->", int(seen[own].sum()), "of", len(own))
    say.write(so + "\n")
    say.write("led astray: " + " ".join(f"{e:x}:{n}" for e, n in sorted(astray.items())) + "\n")
    say.write("other AX, DX: " + " ".join(f"{e:x}:{'+'.join(sorted(v))}" for e, v in sorted(returns.items())) + "\n")
    for e, w in sorted(odd.items()):
        print(f"{e:x}", w[0][:170])


if __name__ == "__main__":
    main()
