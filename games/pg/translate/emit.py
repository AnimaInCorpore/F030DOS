"""68030 source from PANZER.EXE's instructions.

Memory lies the other way round: the byte with the linear address L is at B-L-1, so an n-byte value at L begins at
B-L-n, longs need no byte swapping, and every pointer keeps the value it has on the PC.

    d0-d5   eax ebx ecx edx esi edi          a5  B
    a4      B - ebp                          a3  B - A3L, for the variables most used
    a6      B - esp, but for `delta`         a7  return addresses, and the 68030's own stack
    d6 d7 a0-a2  for the moment

On a call a6 stands for esp before the return address is pushed; the place it would take stays free.
Target artefact: no DOS counterpart; what this writes is derived from the player's file and is never published.
"""
import collections
import struct

import drivers
import flow as F
import image
import live
from flow import EAX, EBP, EBX, ECX, EDI, EDX, ESI, ESP, I
from live import ALLREGS, ARITH, C, CCUSE, O, S, Z, effect, reg

D = {EAX: "d0", EBX: "d1", ECX: "d2", EDX: "d3", ESI: "d4", EDI: "d5"}
A3L = image.DATA + 0x9000                   # a3 reaches object 2 from 1000h to 10FFFh
DRV = image.DATA + 0x55B8                   # the display driver's 13 entries
NDRV = 13
SZ = {1: "b", 2: "w", 4: "l"}
SEL = {0: 0x170, 1: 0x168, 2: 0x170, 3: 0x170, 4: 0, 5: 0}
CCS = {"o": "vs", "no": "vc", "b": "cs", "ae": "cc", "e": "eq", "ne": "ne", "be": "ls", "a": "hi", "s": "mi", "ns": "pl", "l": "lt", "ge": "ge", "le": "le", "g": "gt"}
SWAPPED = {"b": "hi", "ae": "ls", "be": "cc", "a": "cs", "l": "gt", "ge": "le", "le": "ge", "g": "lt", "e": "eq", "ne": "ne"}
NOT = {a: b for x in ("o no", "b ae", "e ne", "be a", "s ns", "p np", "l ge", "le g") for a, b in (x.split(), x.split()[::-1])}
# written by hand (rt/): the original's place -> the name
NATIVE = {0x6C78E: "rt_int386", 0x6DE92: "rt_textmode"}       # the second: the way out, back to the text screen
PURE = {"mov", "movzx", "movsx", "lea", "add", "sub", "and", "or", "xor", "shl", "shr", "sar", "imul", "cdq", "cwde", "cbw", "inc", "dec", "neg", "not", "cmp", "test"}


class Bad(Exception):
    pass


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def ismem(o):
    return o[0] == "m"


def isreg(o, size=4):
    return o[0] == "r" and o[2] == size


def plain(o):
    """A data register of the 68030, its low part if small."""
    return o[0] == "r" and (o[1] in D if o[2] > 1 else o[1] < 4)


def sized(o, n):
    """The low n bytes of an operand, or None."""
    if o[0] == "m":
        return o[:5] + (n,) + o[6:] if n <= o[5] else None
    if o[0] == "r":
        if n > o[2] or n == 1 and o[1] >= 4:
            return None
        return ("r", o[1], n)
    if o[0] == "i":
        return ("i", o[1] & (1 << 8 * n) - 1, n, o[3] and n == 4)
    return None


def disjoint(a, b):
    """Can a write to b not change a?"""
    x, y = a[1:4], b[1:4]
    if type(a[1]) is tuple or type(b[1]) is tuple:
        return False
    if x == y:
        p, q = s32(a[4]), s32(b[4])
        return p + a[5] <= q or q + b[5] <= p
    fixed = [m for m in (a, b) if m[1] < 0 and m[2] < 0 and m[4] >= image.CODE]
    stack = [m for m in (a, b) if m[1] in (ESP, EBP) and m[2] < 0]
    return len(fixed) == 1 and len(stack) == 1


def make(like, mn, *ops):
    i = I()
    i.v, i.size, i.mn, i.ops, i.rep, i.to, i.table = like.v, like.size, mn, list(ops), "", None, None
    return i


def eff(i):
    if i.mn == "pro":
        return live.SP4, live.SP4 | (reg(EBP) if i.ops[1] else 0)
    if i.mn == "epi":
        k = live.SP4
        for r in i.ops[0]:
            k |= reg(r)
        return live.SP4 | (reg(EBP) if i.ops[1] else 0), k
    if i.mn == "movsn":
        return reg(ESI) | reg(EDI), 0
    return effect(i)


def writes_mem(i):
    """The operand written, True for something unknown, or None."""
    m = i.mn
    if m in ("cmp", "test") or m[0] == "j" or m.startswith("loop") or m in ("cdq", "cwde", "cbw", "lea", "lods", "scas", "cmps", "ret", "epi", "leave", "wait", "cld", "cli", "sti", "std", "stc", "nop", "xlatb") or m[0] == "f":
        return None
    if m in ("push", "pro", "enter"):
        return ("m", ESP, -1, 1, -4 & 0xFFFFFFFF, 4, False, -1)
    if m in ("movs", "stos", "movsn", "call", "int", "byhand", "in", "out", "pushal", "pushfd"):
        return True
    if m == "xchg":
        return True if any(ismem(o) for o in i.ops) else None
    if m in ("mul", "div", "idiv") or m == "imul":
        return None
    return i.ops[0] if i.ops and ismem(i.ops[0]) else None


def reads(i):
    """The memory operands."""
    return [o for o in i.ops if type(o) is tuple and o and o[0] == "m"]


class Block:
    __slots__ = "v ir next preds lines delta cache end done".split()


class Emit:
    def __init__(self, L=None, native=NATIVE):
        self.L = L or live.load()
        self.f = self.L.f
        self.native = native
        self.errors = collections.Counter()
        self.where = collections.defaultdict(list)
        self.events = []                # (label, vaddr, 1: a function begins, 2: the original alone does this instruction)
        self.saves()
        self.blocks()

    # ---- which registers a function has to put away ------------------------------------
    def saves(self):
        L, f = self.L, self.f
        self.kept = {}
        writes, calls = {}, {}
        for v, g in L.functions.items():
            w, c = 0, set()
            for x in g.body:
                i = f.insns[x]
                if x not in L.keep and x not in g.pro:
                    w |= effect(i)[1]
                if i.mn in F.STRINGS:
                    w |= reg(ESI) | reg(EDI) | reg(ECX)
                if i.mn == "int":       # what one of them may give back
                    w |= ALLREGS & ~reg(EBP) & ~live.SP4
                if i.mn == "call":
                    c |= {i.to} if i.to is not None else f.pointed
                    if i.to is None:    # the display driver, too, keeps ebx, esi, edi and ebp
                        w |= reg(EAX) | reg(ECX) | reg(EDX)
            writes[v], calls[v] = w, c | g.tails
        need = {}
        for v, g in L.functions.items():
            n = 0
            for r in g.rets:
                n |= L.out[r]
            need[v] = n
        clob = {v: 0 for v in L.functions}
        change = True
        while change:
            change = False
            for v, g in L.functions.items():
                w = writes[v]
                for c in calls[v]:
                    w |= clob.get(c, 0) if c not in self.native else ALLREGS
                keep = []
                if g.neat:
                    for r in g.saves:
                        # ebp always: an epilogue here takes a6 from a4 where the original's only pops (blocks.py found one)
                        if r == EBP and (g.frame or w & reg(r)) or w & reg(r) and need[v] & reg(r):
                            keep.append(r)
                            w &= ~reg(r)
                w &= ALLREGS & ~live.SP4
                if w != clob[v] or keep != self.kept.get(v):
                    clob[v], self.kept[v] = w, keep
                    change = True
        self.clob = clob

    # ---- blocks ------------------------------------------------------------------------
    def blocks(self):
        L, f = self.L, self.f
        heads = {v for v in f.entries if v in f.insns}
        for i in f.insns.values():
            if i.mn[0] == "j" or i.mn.startswith("loop"):
                heads |= set(f.next(i))
        for t in f.tables.values():
            heads |= set(t)
        self.neat = {}                  # instruction that begins a prologue or an epilogue -> function
        for g in L.functions.values():
            if g.neat and g.v not in self.native:
                self.neat[g.v] = g
                for e in g.epi:
                    self.neat[e] = g
        self.b = {}
        for h in sorted(heads):
            b = Block()
            b.v, b.ir, b.preds, b.lines, b.delta, b.cache, b.done = h, [], set(), None, None, None, False
            v = h
            while True:
                i = f.insns.get(v)
                if i is None:
                    b.end, b.next = None, []
                    break
                g = self.neat.get(v)
                if g and v == g.v:
                    p = make(i, "pro", g.saves, g.frame, g.room if g.frame else 0, self.kept[g.v], g)
                    b.ir.append(p)
                    v = g.after
                elif g:
                    seq = g.epi[v]
                    p = make(i, "epi", g.saves, g.frame, f.insns[seq[-1]], self.kept[g.v])
                    p.size = 0
                    b.ir.append(p)
                    b.end, b.next = p, []
                    break
                else:
                    b.ir.append(i)
                    v += i.size
                    if not f.fall(i) or i.mn[0] == "j" or i.mn.startswith("loop"):
                        b.end, b.next = i, f.next(i)
                        break
                if v in heads:
                    b.end, b.next = None, [v]
                    break
            self.b[h] = b
        # a jump to a jump
        def far(t):
            seen = set()
            while t not in seen and t not in f.entries and t in self.b and len(self.b[t].ir) == 1 and self.b[t].ir[0].mn == "jmp" and self.b[t].ir[0].to is not None:
                seen.add(t)
                t = self.b[t].ir[0].to
            return t
        self.far = far
        for b in self.b.values():
            b.next = [far(t) for t in b.next]
            if b.end is not None and b.end.to is not None and b.end.mn != "call":
                e = b.end
                n = make(e, e.mn, *e.ops)
                n.to = far(e.to)
                b.end = b.ir[-1] = n
        for b in self.b.values():
            for t in b.next:
                if t in self.b:
                    self.b[t].preds.add(b.v)
        self.ending = {b.end.v: b.v for b in self.b.values() if b.end is not None}
        self.enddelta, self.cond = {}, {}
        # where strings may run downwards: from std to cld
        self.down, work = set(), [v for v, i in f.insns.items() if i.mn == "std"]
        while work:
            for n in f.next(f.insns[work.pop()]):
                if n not in self.down:
                    self.down.add(n)
                    if f.insns[n].mn != "cld":
                        work.append(n)

    # ---- what a block needs after its end ----------------------------------------------
    def liveout(self, b):
        if b.end is not None:
            last = b.ir[-1]
            if last.mn == "epi":
                return self.L.out[last.ops[2].v] | live.SP4
            if last.mn[0] == "j" and (last.mn != "jmp" or last.to is not None or last.table is not None) or last.mn.startswith("loop"):
                o = 0
                for t in b.next:
                    o |= self.L.inn.get(t, ALLREGS)
                return o
            return self.L.out[last.v]
        o = 0
        for t in b.next:
            o |= self.L.inn.get(t, ALLREGS)
        return o

    def after(self, ir, out):
        """What is needed after each instruction."""
        r = [0] * len(ir)
        for k in range(len(ir) - 1, -1, -1):
            i = ir[k]
            r[k] = out
            if i.mn == "call":
                out = self.callneeds(i, out)
            elif i.mn == "epi":
                u, kl = eff(i)
                out = u | self.L.out[i.ops[2].v] & ~kl
            else:
                u, kl = eff(i)
                out = u | out & ~kl | self.L.stacked.get(i.v, 0) * (i.mn == "pushfd")
        return r

    def callneeds(self, i, out):
        L = self.L
        u = eff(i)[0]
        if i.to is not None:
            return u | L.inn[i.to] & (~0 if i.to in live.TAKES_FLAGS else ~ARITH) | out & ~L.must.get(i.to, 0)
        n = u | out
        for t in self.f.pointed:
            n |= L.inn.get(t, 0) & ~ARITH
        return n

    # ---- fewer instructions ------------------------------------------------------------
    def improve(self, ir, out):
        ir = self.widen(ir, out)
        for _ in range(12):
            n = len(ir)
            a = self.reuse(ir)
            b, ir = self.combine(ir, out)
            ir = self.dead(ir, out)
            if not a and not b and len(ir) == n:
                break
        return self.runs(ir)

    def widen(self, ir, out):
        """xor eax, eax; mov al, x: one movzx."""
        la = self.after(ir, out)
        k = 0
        while k < len(ir):
            i = ir[k]
            if i.mn == "xor" and i.ops[0] == i.ops[1] and isreg(i.ops[0]) and plain(i.ops[0]):
                r = i.ops[0][1]
                for j in range(k + 1, len(ir)):
                    n = ir[j]
                    u, kl = eff(n)
                    if n.mn == "mov" and n.ops[0][0] == "r" and n.ops[0][1] == r and n.ops[0][2] < 4 and (n.ops[0][2] == 2 or r < 4) and not live.rd(n.ops[1]) & reg(r) and n.ops[1][0] in "rm":
                        if la[k] & ARITH:           # the flags of xor: nobody looks at them
                            break
                        ir[j] = make(n, "movzx", ("r", r, 4), n.ops[1])
                        del ir[k]
                        la = self.after(ir, out)
                        k -= 1
                        break
                    if (u | kl) & reg(r) or n.mn in ("call", "int") or n.mn[0] == "j":
                        break
            k += 1
        return ir

    def reuse(self, ir):
        """What a register holds already is not read from memory again."""
        have, done = {}, False
        for k, i in enumerate(ir):
            for n in range(len(i.ops)):
                o = i.ops[n]
                if type(o) is tuple and o[0] == "m" and (n > 0 and i.mn in ("mov", "add", "sub", "and", "or", "cmp", "movzx", "movsx", "test", "xor") or i.mn == "push" or n == 0 and i.mn in ("cmp", "test")):
                    h = have.get(o[:5])
                    if h is not None and sized(h, o[5]) is not None:
                        i = make(i, i.mn, *i.ops)
                        i.ops[n] = sized(h, o[5])
                        ir[k] = i
                        done = True
            u, kl = eff(i)
            w = writes_mem(i)
            if w is True:
                have = {}
            elif w is not None:
                have = {m: r for m, r in have.items() if disjoint(m + (r[2],), w)}
            if i.mn == "mov" and i.ops[0] == i.ops[1]:
                continue
            if i.mn in ("pop", "add", "sub", "leave", "push") and kl & live.SP4 or i.mn in ("call", "int", "pro", "epi"):
                have = {m: r for m, r in have.items() if m[1] != ESP}
            if i.mn in ("call", "int"):
                have = {}
            have = {m: r for m, r in have.items() if not (live.addr(m) | reg(r[1], r[2])) & kl}
            if i.mn == "mov":
                a, b = i.ops[0], i.ops[1]
                if ismem(a) and b[0] == "r" and plain(b) or ismem(b) and a[0] == "r" and plain(a) and not live.addr(b) & reg(a[1]):
                    m, r = (a, b) if ismem(a) else (b, a)
                    if type(m[1]) is not tuple and m[5] == r[2]:
                        have[m[:5]] = r
        return done

    def dead(self, ir, out):
        while True:
            la = self.after(ir, out)
            r = [i for k, i in enumerate(ir) if not (i.mn == "mov" and i.ops[0] == i.ops[1] or i.mn in PURE and writes_mem(i) is None and not eff(i)[1] & la[k] and not (i.ops and i.ops[0][0] == "s"))]
            if len(r) == len(ir):
                return ir
            ir = r

    def combine(self, ir, out):
        """A value that is used once goes where it is used."""
        done = False
        la = self.after(ir, out)
        k = 0
        while k < len(ir):
            d = ir[k]
            if self.take(ir, k, la):
                done = True
                la = self.after(ir, out)
                k = max(0, k - 2)
                continue
            k += 1
        return done, ir

    def take(self, ir, k, la):
        d = ir[k]
        if d.mn not in ("mov", "lea", "add", "movzx") or not d.ops or d.ops[0][0] != "r" or not plain(d.ops[0]):
            return False
        dst, src = d.ops[0], d.ops[1]
        r = dst[1]
        if src[0] not in "rim" or d.mn in ("lea", "add") and dst[2] != 4 or d.mn == "add" and la[k] & ARITH:
            return False
        if src[0] == "r" and not plain(src) or src[0] == "m" and type(src[1]) is tuple and d.mn != "lea":
            return False
        if d.mn == "movzx":
            return False
        whole, part = reg(r), reg(r, dst[2])
        srcregs = live.rd(src) if d.mn != "lea" else live.addr(src)
        if d.mn == "add" and srcregs & whole:
            return False
        hasmem = src[0] == "m" and d.mn != "lea"
        j = k + 1
        while j < len(ir):
            n = ir[j]
            u, kl = eff(n) if n.mn != "call" else (ALLREGS, ALLREGS)
            if u & whole:
                break
            if kl & (whole | srcregs):
                return False
            w = writes_mem(n)
            if hasmem and w is not None and (w is True or not disjoint(src, w)):
                return False
            if srcregs & live.SP4 and n.mn in ("push", "pop", "call"):
                return False
            j += 1
        else:
            return False
        n = ir[j]
        u, kl = eff(n) if n.mn != "call" else (ALLREGS, ALLREGS)
        if n.mn == "call" or u & whole & ~part or la[j] & part & ~kl or n.mn in ("pro", "epi", "movsn", "xchg"):
            return False
        # where in n?
        at = []
        for q, o in enumerate(n.ops):
            if type(o) is not tuple:
                continue
            if o[0] == "r" and o[1:2] == (r,) and (o[2] > 1 or r < 4) or o[0] == "r" and o[2] == 1 and o[1] - 4 == r:
                at.append((q, "r"))
            if o[0] == "m":
                if type(o[1]) is tuple:
                    if live.addr(o[1]) & whole:
                        return False
                elif o[1] == r:
                    at.append((q, "b"))
                if o[2] == r:
                    at.append((q, "x"))
        if len(at) != 1:
            return False
        q, how = at[0]
        o = n.ops[q]
        if how == "r":
            if d.mn != "mov":
                return False
            if o[2] == 1 and o[1] >= 4:
                return False
            new = sized(src, o[2])
            if new is None:
                return False
            if q == 0 and n.mn in ("cmp", "test"):
                if new[0] == "i" or ismem(n.ops[1]) and new[0] == "m":
                    return False
            elif q == 0 and n.mn == "push":
                pass
            elif not (q == len(n.ops) - 1 and n.mn in ("mov", "add", "sub", "and", "or", "xor", "cmp", "test", "movzx", "movsx") and q == 1 or q == 1 and n.mn == "imul" and new[0] != "i"):
                return False
            if n.mn in ("movzx", "movsx") and new[0] == "i":
                return False
            if n.mn == "imul" and len(n.ops) == 2 and n.ops[0][1] == r:
                return False
            if n.ops[0][0] == "s":
                return False
            if new[0] == "m" and n.mn == "mov" and n.ops[0][0] == "r" and not plain(n.ops[0]) and n.ops[0][2] == 1:
                pass
        elif how == "b":
            if dst[2] != 4:
                return False
            if d.mn == "mov":
                if src[0] == "i":
                    new = o[:1] + (-1,) + o[2:4] + ((o[4] + src[1]) & 0xFFFFFFFF, o[5], True, o[7])
                elif src[0] == "r":
                    new = o[:1] + (src[1],) + o[2:]
                else:
                    new = o[:1] + (src,) + o[2:]
            elif d.mn == "lea":
                if src[2] >= 0 and o[2] >= 0:
                    return False
                x, sc = (src[2], src[3]) if src[2] >= 0 else (o[2], o[3])
                new = ("m", src[1], x, sc, (o[4] + src[4]) & 0xFFFFFFFF, o[5], o[6] or src[6], o[7])
            else:
                if src[0] == "i":
                    new = o[:4] + ((o[4] + src[1]) & 0xFFFFFFFF, o[5], o[6] or src[3], o[7])
                elif src[0] == "r" and o[2] < 0:
                    new = ("m", r, src[1], 1) + o[4:]
                else:
                    return False
        else:
            if d.mn != "mov" or src[0] != "r" or dst[2] != 4 or src[1] == ESP:
                return False
            new = o[:2] + (src[1],) + o[3:]
        if n.mn == "lea" and new[0] == "m" and type(new[1]) is tuple:
            return False
        if new[0] == "m" and type(new[1]) is tuple and any(ismem(p) and type(p[1]) is tuple for e, p in enumerate(n.ops) if e != q):
            return False
        m = make(n, n.mn, *n.ops)
        m.rep, m.to, m.table = n.rep, n.to, n.table
        m.ops[q] = new
        if m.mn[0] == "j" or m.mn in ("loop",):
            return False
        ir[j] = m
        del ir[k]
        return True

    def runs(self, ir):
        """movsd; movsd; movsw ..."""
        r, k = [], 0
        while k < len(ir):
            i = ir[k]
            if i.mn == "movs" and not i.rep:
                j, ns = k, []
                while j < len(ir) and ir[j].mn == "movs" and not ir[j].rep:
                    ns.append(ir[j].ops[0][1])
                    j += 1
                n = make(i, "movsn")
                n.ops = ns
                r.append(n)
                k = j
                continue
            r.append(i)
            k += 1
        return r

    # ---- writing a block ---------------------------------------------------------------
    def run(self):
        """All blocks, from every function's beginning."""
        order = [v for v in sorted(self.f.entries) if v in self.b and v not in self.native]
        for v in order:
            self.b[v].delta = 4
        for v in order:
            work = [v]
            while work:
                h = work.pop()
                b = self.b[h]
                if b.done:
                    continue
                b.done = True
                self.block(b)
                work += [t for t in reversed(b.next) if not self.b[t].done]
        return self.layout()

    def layout(self):
        """The blocks in the original's order; a jump over a jump is turned round."""
        done = [b for v, b in sorted(self.b.items()) if b.done]
        reach = {t for b in done for t in b.next} | set(self.f.entries)
        done = [b for b in done if b.v in reach]
        out = []
        self.places = []                # blocks that both sides come to, for a closer look (lock.py)
        for k, b in enumerate(done):
            nxt = done[k + 1].v if k + 1 < len(done) else None
            if b.v in self.f.entries:
                out += ["", f"f{b.v:05x}:"]
                self.events.append((f"f{b.v:05x}", b.v, 1))
                if b.v == drivers.REGISTER:
                    out.append(" bsr rt_driver")
            elif b.preds:
                out.append(f"L{b.v:05x}:")
                if not (len(b.ir) == 1 and b.ir[0].mn == "jmp"):
                    self.places.append(b.v)
            out += b.lines
            out += self.leave(b, nxt)
        return out

    def leave(self, b, nxt):
        """The end of a block, now that what follows it is known."""
        def go(t, d):
            k = d - self.b[t].delta
            return [f" lea {k}(a6),a6"] if k else []
        e = b.end
        d = self.enddelta[b.v]
        if e is None or e.mn == "jmp" and e.to is not None:
            if not b.next:
                return [" bsr rt_bad", f" dc.l ${b.v:x}"]
            t = b.next[0]
            return go(t, d) + ([] if t == nxt else [f" bra {self.name(t)}"])
        if e.mn[0] == "j" and e.mn != "jmp" or e.mn.startswith("loop"):
            pre, cc = self.cond[b.v]
            t, u = e.to, b.next[0]
            gt, gu = go(t, d), go(u, d)
            out = list(pre)
            if cc in ("ecx", "cx", "loopne", "loope"):        # the flags go on as they are
                x = f".x{b.v:05x}"
                test = [f" tst.{'l' if cc == 'ecx' else 'w'} d2", f" bne.s {x}"] if cc in ("ecx", "cx") else [" subq.l #1,d2", f" beq.s {x}", f" btst #2,{'1(a7)'}", f" {'bne' if cc == 'loopne' else 'beq'}.s {x}"]
                return out + [" move.w ccr,-(a7)", *test, " move.w (a7)+,ccr", *gt, f" bra {self.name(t)}", f"{x}:", " move.w (a7)+,ccr", *gu] + ([] if u == nxt else [f" bra {self.name(u)}"])
            if not gt and not gu:
                if t == nxt and cc in REV:
                    return out + [f" b{REV[cc]} {self.name(u)}"]
                return out + [f" b{cc} {self.name(t)}"] + ([] if u == nxt else [f" bra {self.name(u)}"])
            if gt and gu and gt == gu:
                return out + gt + [f" b{cc} {self.name(t)}"] + ([] if u == nxt else [f" bra {self.name(u)}"])
            if not gt:
                return out + [f" b{cc} {self.name(t)}"] + gu + ([] if u == nxt else [f" bra {self.name(u)}"])
            return out + [f" b{REV[cc]} .o{b.v:05x}", *gt, f" bra {self.name(t)}", f".o{b.v:05x}:"] + gu + ([] if u == nxt else [f" bra {self.name(u)}"])
        return []

    def name(self, t):
        return f"f{t:05x}" if t in self.f.entries else f"L{t:05x}"

    def block(self, b):
        self.out = out = []
        self.delta = b.delta
        self.ar = dict(b.cache) if b.cache and len(b.preds) == 1 and b.v not in self.f.entries else {}
        self.lru = [0, 1, 2]
        self.cc, self.ccx = "n", False
        self.bits = {}
        lo = self.liveout(b)
        self.fn = next(iter(self.L.owner.get(b.v, [0])), 0)
        ir = self.improve(list(b.ir), lo)
        la = self.after(ir, lo)
        for k, i in enumerate(ir):
            self.need = la[k] & ARITH
            self.live = la[k]
            self.rest = ir[k + 1:]
            self.restlive = la[k + 1:]
            self.busy = set()
            mark = len(out)
            keep = self.delta, dict(self.ar), self.cc, self.ccx
            self.was = self.cc, self.ccx
            self.exact = False              # it has seen to the flags that go through it
            try:
                u, kl = eff(i) if i.mn != "call" else (0, 0)
                through = self.need & ~kl and i.mn not in ("call", "jmp", "adc", "sbb") and i.mn[0] != "j"
                if through and i.mn not in ("push", "pop", "popal", "pushal", "mov", "lea", "leave", "epi", "cli", "sti", "cld", "std", "rep", "stos", "cmps", "scas", "movs", "movsn", "xchg", "not", "wait", "nop", "ret", "movzx", "movsx", "shl", "shr", "rol", "ror", "sar", "lods", "loopne", "loope"):
                    raise Bad("flags across " + i.mn)
                self.one(i)
                if through and i.mn not in ("cmps", "scas", "loopne", "loope") and not self.exact:
                    self.across(mark)
            except Bad as e:
                self.errors[str(e)] += 1
                self.where[str(e)].append(i.v)
                del out[mark:]
                self.delta, self.ar, self.cc, self.ccx = keep
                out += [" bsr rt_bad", f" dc.l ${i.v:x}"]
                if i.mn[0] == "j" or i.mn.startswith("loop"):
                    self.cond[b.v] = ([], "ne")
                self.ar = {}
        self.enddelta[b.v] = self.delta
        if b.end is not None and b.end.mn[0] == "j" and b.end.mn != "jmp" and b.v not in self.cond:
            self.cond[b.v] = ([], "ne")
        for t in b.next:
            s = self.b[t]
            if s.delta is None:
                s.delta = self.delta
                s.cache = dict(self.ar)
        b.lines = out

    def across(self, mark):
        """Flags that are needed further on: around what would change them."""
        new = [l for l in self.out[mark:]]
        cc = self.was
        safe = all(l.split()[0] in ("movea.l", "suba.l", "adda.l", "lea", "movem.l", "exg", "rts", "dc.l", "ori.w", "andi.w", "st", "sf") or l.split()[0].startswith("scc") for l in new)
        if new and not safe:
            if any(l.split()[0] == "rts" or l.split()[0] == "bsr" and "rt_rep_" not in l for l in new):
                raise Bad("flags across a call")
            self.out[mark:] = [" move.w ccr,-(a7)", *new, " move.w (a7)+,ccr"]
        self.cc, self.ccx = cc

    # ---- operands ----------------------------------------------------------------------
    def p(self, s):
        self.out.append(" " + s)

    def areg(self):
        for a in self.lru:
            if a not in self.busy:
                self.lru.remove(a)
                self.lru.append(a)
                self.busy.add(a)
                self.ar.pop(a, None)
                return a
        raise Bad("address registers")

    def touch(self, a):
        self.lru.remove(a)
        self.lru.append(a)
        self.busy.add(a)

    def ea(self, o):
        """The 68030's address of a memory operand."""
        _, b, x, s, d, n = o[:6]
        d = s32(d)
        if type(b) is tuple:
            k = self.ea(b)
            a = self.areg()
            self.p(f"movea.l a5,a{a}")
            self.p(f"suba.l {k},a{a}")
            if x >= 0:
                self.minus(a, x, s)
            return self.off(a, -d - n)
        if x < 0:
            if b == ESP:
                return self.off(6, self.delta - d - n)
            if b == EBP:
                return self.off(4, -d - n)
            if b < 0:
                l = d & 0xFFFFFFFF
                k = A3L - l - n
                return f"{k}(a3)" if -32768 <= k <= 32767 else f"B-${l + n:x}"
        for a, (key, k) in self.ar.items():
            if key == (b, x, s) and -32768 <= k - d - n <= 32767:
                self.touch(a)
                return self.off(a, k - d - n)
        k = 0 if -32000 < d < 32000 else d
        base = next((a for a, (key, q) in self.ar.items() if x >= 0 and b >= 0 and key == (b, -1, 1) and -32768 <= q - d - n <= 32767), None)
        if base is not None:
            k = self.ar[base][1]
            self.busy.add(base)
        a = self.areg()
        if base is not None:
            self.p(f"movea.l a{base},a{a}")
        elif b in (EBP, ESP):
            r, e = (4, 0) if b == EBP else (6, self.delta)
            k = 0 if -32000 < e - d < 32000 else k
            if e - k:
                self.p(f"lea {e - k}(a{r}),a{a}" if -32768 <= e - k <= 32767 else f"lea ({e - k}.l,a{r}),a{a}")
            else:
                self.p(f"movea.l a{r},a{a}")
        else:
            self.p(f"movea.l a5,a{a}" if not k else f"movea.l #B-${k & 0xFFFFFFFF:x},a{a}")
            if b >= 0:
                self.p(f"suba.l {D[b]},a{a}")
        if x >= 0:
            self.minus(a, x, s)
        self.ar[a] = ((b, x, s), k)
        return self.off(a, k - d - n)

    def off(self, a, k):
        if -32768 <= k <= 32767:
            return f"{k}(a{a})" if k else f"(a{a})"
        return f"({k}.l,a{a})"

    def minus(self, a, x, s):
        if x == EBP:
            self.value(("r", EBP, 4), "d7")
            r = "d7"
        else:
            r = D[x]
        if s == 1:
            self.p(f"suba.l {r},a{a}")
            return
        if r != "d7":
            self.p(f"move.l {r},d7")
        self.p("add.l d7,d7" if s == 2 else f"lsl.l #{ {4: 2, 8: 3}[s] },d7")
        self.p(f"suba.l d7,a{a}")

    def value(self, o, to):
        """Any operand's value into a data register."""
        if o[0] == "i":
            v = s32(o[1])
            if o[2] == 4 and -128 <= v <= 127:
                self.p(f"moveq #{v},{to}")
            else:
                self.p(f"move.{SZ[o[2]]} #${o[1]:x},{to}")
        elif o[0] == "r" and o[1] in (EBP, ESP) and o[2] >= 2:
            self.p(f"move.l a5,{to}")
            self.p(f"sub.l a{4 if o[1] == EBP else 6},{to}")
            if o[1] == ESP and self.delta:
                self.addi(-self.delta, to)
        elif o[0] == "r" and o[2] == 1 and o[1] >= 4:
            self.p(f"move.w {D[o[1] - 4]},{to}")
            self.p(f"lsr.w #8,{to}")
        elif o[0] == "s":
            self.p(f"move.l #${SEL[o[1]]:x},{to}")
        else:
            self.p(f"move.{SZ[o[5] if o[0] == 'm' else o[2]]} {self.src(o)},{to}")

    def addi(self, k, to, size=4):
        if 1 <= k <= 8:
            self.p(f"addq.{SZ[size]} #{k},{to}")
        elif -8 <= k <= -1:
            self.p(f"subq.{SZ[size]} #{-k},{to}")
        elif k:
            self.p(f"add.{SZ[size]} #{k},{to}")

    def src(self, o, tmp="d6"):
        """An operand as a source: its address, or `tmp` with its value in it."""
        if o[0] == "i":
            return f"#${o[1] & (1 << 8 * o[2]) - 1:x}"
        if o[0] == "m":
            return self.ea(o)
        if plain(o):
            return D[o[1]]
        self.value(o, tmp)
        return tmp

    def wrote(self, r):
        """A register has another value: addresses made from it are over."""
        self.ar = {a: k for a, k in self.ar.items() if r not in k[0][:2]}
        self.bits.pop(r, None)

    def moved(self, r, by):
        for a, ((b, x, s), k) in list(self.ar.items()):
            if x == r:
                del self.ar[a]
            elif b == r:
                self.ar[a] = ((b, x, s), k - by)
        self.bits.pop(r, None)

    def put(self, o, frm):
        """A value in the register `frm` to where the operand says; no flags are left."""
        if o[0] == "m":
            self.p(f"move.{SZ[o[5]]} {frm},{self.ea(o)}")
        elif plain(o):
            if D[o[1]] != frm:
                self.p(f"move.{SZ[o[2]]} {frm},{D[o[1]]}")
            self.wrote(o[1])
        elif o[2] == 1:
            r = D[o[1] - 4]
            self.p(f"ror.w #8,{r}")
            self.p(f"move.b {frm},{r}")
            self.p(f"ror.w #8,{r}")
            self.wrote(o[1] - 4)
        elif o[1] == EBP and o[2] == 4:
            if "a4" in frm:              # through itself
                self.p(f"move.l {frm},d7")
                frm = "d7"
            self.p("movea.l a5,a4")
            self.p(f"suba.l {frm},a4")
            self.wrote(EBP)
        elif o[1] == ESP and o[2] == 4:
            if "a6" in frm:              # through itself
                self.p(f"move.l {frm},d7")
                frm = "d7"
            self.p("movea.l a5,a6")
            self.p(f"suba.l {frm},a6")
            self.delta = 0
            self.wrote(ESP)
        elif o[1] == EBP and o[2] == 2 and frm != "d7":
            self.p("move.l a5,d7")
            self.p("sub.l a4,d7")
            self.p(f"move.w {frm},d7")
            self.p("movea.l a5,a4")
            self.p("suba.l d7,a4")
            self.wrote(EBP)
        else:
            raise Bad("writes a part of esp or ebp")

    def swappable(self):
        """May the flags be those of the comparison the other way round?  Only if a jump or set here uses them."""
        for i, l in zip(self.rest, self.restlive):
            u, k = eff(i) if i.mn != "call" else (0, ARITH)
            if u & ARITH:
                cc = i.mn[1:] if i.mn[0] == "j" else i.mn[3:] if i.mn.startswith("set") else None
                if cc not in SWAPPED:
                    return False
                if not l & ARITH or k & ARITH:
                    return True
            elif k & ARITH:
                return True
        return False

    def flush(self):
        if self.delta:
            self.p(f"lea {self.delta}(a6),a6")
            self.ar = {a: k for a, k in self.ar.items() if ESP not in k[0][:2]}
            self.delta = 0

    def setcc(self, x=False, how="n"):
        self.cc, self.ccx = how, x

    # ---- instructions ------------------------------------------------------------------
    def one(self, i):
        m = i.mn
        h = getattr(self, "i_" + m, None)
        if h is None:
            if m[0] == "j":
                return self.jump(i)
            if m.startswith("set"):
                return self.i_set(i)
            if m[0] == "f" or m == "wait":              # no coprocessor
                return None
            raise Bad(m)
        return h(i)

    def i_nop(self, i):
        pass

    def i_std(self, i):
        self.p("st rt_df")

    def i_cld(self, i):
        if i.v in self.down:
            self.p("sf rt_df")

    def i_pro(self, i):
        saves, frame, room, kept, g = i.ops
        n = len(saves)
        if kept:
            self.p(f"movem.l {self.list(kept)},{self.delta}(a6)" if len(kept) > 1 else f"move.l {self.areg_of(kept[0])},{self.delta}(a6)")
        self.delta += 4 * n
        if frame:
            self.p(f"lea {self.delta}(a6),a4")
            self.wrote(EBP)
            self.delta += room
        if any(self.f.insns[w].mn in ("call", "push", "int") for w in g.body if w not in self.L.keep) and self.delta:
            if frame:
                self.p(f"lea {room}(a4),a6" if room else "movea.l a4,a6")
                self.delta = 0
            else:
                self.flush()

    def areg_of(self, r):
        return "a4" if r == EBP else D[r]

    def list(self, rs):
        return "/".join(sorted(D[r] for r in rs if r != EBP)) + ("/a4" if EBP in rs else "")

    def i_epi(self, i):
        saves, frame, ret, kept = i.ops
        n = len(saves)
        pop = ret.ops[0][1] if ret.ops else 0
        if frame:                       # the caller's a6 is 4 * n + 4 under a4
            k, base = -4 * n - 4, "a4"
        else:
            k, base = self.delta - 4 * n - 4, "a6"
        # kept[] lie one after the other from 4(old a6) on
        if kept:
            if len(kept) > 1:
                if base == "a4" and EBP in kept:
                    self.p(f"lea {k - pop}(a4),a6")
                    self.p(f"movem.l {4 + pop}(a6),{self.list(kept)}")
                    self.p("rts")
                    return
                self.p(f"movem.l {k + 4}({base}),{self.list(kept)}")
            else:
                r = kept[0]
                if r == EBP and base == "a4":
                    self.p(f"lea {k - pop}(a4),a6")
                    self.p(f"movea.l {4 + pop}(a6),a4")
                    self.p("rts")
                    return
                self.p(f"move{'a' if r == EBP else ''}.l {k + 4}({base}),{self.areg_of(r)}")
        if k - pop or base == "a4":
            self.p(f"lea {k - pop}({base}),a6")
        self.p("rts")

    def after_int(self, v):
        """Is es what an INT gave back (a vector's segment), with nothing loading it since?"""
        w = max((x for x in range(v - 24, v) if x in self.f.insns and self.f.insns[x].mn == "int"), default=None)
        while w is not None and w < v:
            i = self.f.insns[w]
            if i.mn in ("jmp", "ret", "call") or i.ops and i.ops[0][:2] == ("s", 0) and i.mn in ("mov", "pop"):
                return False
            w += i.size
        return w == v

    def i_mov(self, i):
        d, s = i.ops
        if d[0] == "s":                 # every segment is the flat one
            return
        if s[0] == "s":
            es = s[1] == 0 and self.after_int(i.v)
            if ismem(d):
                self.p(f"move.w {'rt_es' if es else f'#${SEL[s[1]]:x}'},{self.ea(d[:5] + (2,) + d[6:])}")
            else:
                if es:
                    self.p("moveq #0,d6")
                    self.p("move.w rt_es,d6")
                else:
                    self.value(s, "d6")
                self.put(d, "d6")
            return
        n = d[5] if ismem(d) else d[2]
        if ismem(d):
            if s[0] == "i":
                v = s[1] & (1 << 8 * n) - 1
                e = self.ea(d)
                if v == 0:
                    self.p(f"clr.{SZ[n]} {e}")
                elif n == 4 and -128 <= s32(v) <= 127:
                    self.p(f"moveq #{s32(v)},d7")
                    self.p(f"move.l d7,{e}")
                else:
                    self.p(f"move.{SZ[n]} #${v:x},{e}")
                return
            if s[0] == "r" and not plain(s):
                self.value(s, "d6")
                self.p(f"move.{SZ[n]} d6,{self.ea(d)}")
                return
            a = self.src(s)
            self.p(f"move.{SZ[n]} {a},{self.ea(d)}")
            return
        if plain(d):
            if s[0] == "r" and not plain(s):
                if s[2] == 1:
                    self.value(s, "d6")
                    self.p(f"move.b d6,{D[d[1]]}")
                    self.wrote(d[1])
                else:
                    if n != 4:
                        self.value(s, "d6")
                        self.p(f"move.w d6,{D[d[1]]}")
                    else:
                        self.value(s, D[d[1]])
                    self.wrote(d[1])
                return
            if s[0] == "i" and n == 4:
                self.value(s, D[d[1]])
                self.wrote(d[1])
                self.bits[d[1]] = ("u", s[1].bit_length()) if s32(s[1]) >= 0 else ("s", (~s32(s[1])).bit_length() + 1)
                return
            e = self.src(s)
            self.p(f"move.{SZ[n]} {e},{D[d[1]]}")
            b = self.bits.get(s[1]) if s[0] == "r" and n == 4 else None
            self.wrote(d[1])
            if b:
                self.bits[d[1]] = b
            return
        if d[1] in (ESP, EBP) and n == 4:
            if s == ("r", EBP, 4):
                self.p("movea.l a4,a6")
                self.delta = 0
                self.wrote(ESP)
                return
            if s == ("r", ESP, 4):
                self.p(f"lea {self.delta}(a6),a4" if self.delta else "movea.l a6,a4")
                self.wrote(EBP)
                return
            e = self.src(s)
            self.put(d, e)
            return
        e = self.src(s)                 # ah, bh, ch, dh
        if s[0] == "r" and s[2] == 1 and s[1] < 4 and s[1] == d[1] - 4:
            self.p(f"move.b {e},d6")
            e = "d6"
        self.put(d, e)

    def i_movzx(self, i):
        d, s = i.ops
        n = s[5] if ismem(s) else s[2]
        if d[2] == 2 or not plain(d):
            self.p("moveq #0,d7")
            e = self.src(s)
            self.p(f"move.{SZ[n]} {e},d7")
            self.put(d, "d7")
            return
        r = D[d[1]]
        if s[0] == "r" and s[1] == d[1] and plain(s):
            self.p(f"and.l #${(1 << 8 * n) - 1:x},{r}")
        elif s[0] == "r" and not plain(s) and n == 1:
            if s[1] - 4 == d[1]:
                self.p(f"and.l #$ffff,{r}")
                self.p(f"lsr.w #8,{r}")
            else:
                self.p(f"moveq #0,{r}")
                self.p(f"move.w {D[s[1] - 4]},{r}")
                self.p(f"lsr.w #8,{r}")
        else:
            e = self.src(s)
            self.p(f"moveq #0,{r}")
            self.p(f"move.{SZ[n]} {e},{r}")
        self.wrote(d[1])
        self.bits[d[1]] = ("u", 8 * n)

    def i_movsx(self, i):
        d, s = i.ops
        n = s[5] if ismem(s) else s[2]
        t = D[d[1]] if plain(d) else "d7"
        e = self.src(s)
        if e != t:
            self.p(f"move.{SZ[n]} {e},{t}")
        self.p(f"ext.w {t}" if d[2] == 2 else f"extb.l {t}" if n == 1 else f"ext.l {t}")
        if not plain(d):
            self.put(d, t)
        else:
            self.wrote(d[1])
            if d[2] == 4:
                self.bits[d[1]] = ("s", 8 * n)

    def alu(self, i, op):
        d, s = i.ops
        n = d[5] if ismem(d) else d[2]
        z = SZ[n]
        if d[0] == "r" and d[1] == ESP and n == 4:
            if self.need:
                raise Bad("flags of esp")
            if s[0] == "i" and op in ("add", "sub"):
                self.delta += s32(s[1]) * (1 if op == "sub" else -1)
                return
            if op in ("add", "sub"):
                self.flush()
                self.p(f"{'suba' if op == 'add' else 'adda'}.l {self.src(s)},a6")
                self.wrote(ESP)
                return
            if op == "and" and s[0] == "i":
                self.value(d, "d6")
                self.p(f"and.l #${s[1]:x},d6")
                self.put(d, "d6")
                return
            raise Bad("esp")
        if d[0] == "r" and d[1] == EBP and n == 4:
            if op == "xor" and s == d:
                self.p("movea.l a5,a4")
                self.wrote(EBP)
                if self.need:
                    self.p("moveq #0,d6")
                    self.setcc()
                return
            if op in ("add", "sub") and not self.need:
                self.p(f"{'suba' if op == 'add' else 'adda'}.l {self.src(s)},a4")
                self.wrote(EBP)
                return
            self.value(d, "d6")
            e = self.src(s, "d7")
            self.p(f"{'eor' if op == 'xor' else op}.l {e},d6")
            if self.need:
                self.p("movea.l a5,a4")
                self.p("suba.l d6,a4")
                self.wrote(EBP)
                self.setcc(op in ("add", "sub"))
            else:
                self.put(d, "d6")
            return
        if op == "xor" and s == d or op == "sub" and s == d:
            if plain(d):
                self.p(f"moveq #0,{D[d[1]]}" if n == 4 else f"clr.{z} {D[d[1]]}")
                self.wrote(d[1])
                if n == 4:
                    self.bits[d[1]] = ("u", 0)
            else:
                self.p(f"and.w #$ff,{D[d[1] - 4]}")
                self.wrote(d[1] - 4)
                if self.need:
                    self.p("moveq #0,d6")
            self.setcc()
            return
        op = "eor" if op == "xor" else op
        if d[0] == "r" and not plain(d):            # ah, bh, ch, dh
            r = D[d[1] - 4]
            if s[0] == "i" and op in ("and", "or", "eor") and not self.need:
                v = (s[1] & 255) << 8 | (0xFF if op == "and" else 0)
                self.p(f"{op}.w #${v:x},{r}")
                self.wrote(d[1] - 4)
                return
            e = self.src(s, "d7")
            if op == "eor" and e[0] not in "#d":
                self.p(f"move.b {e},d7")
                e = "d7"
            self.value(d, "d6")
            self.p(f"{op}.b {e},d6")
            if self.need:
                self.p("move.w ccr,-(a7)")
            self.p("lsl.w #8,d6")
            self.p(f"move.b {r},d6")
            self.p(f"move.w d6,{r}")
            self.wrote(d[1] - 4)
            if self.need:
                self.p("move.w (a7)+,ccr")
                self.setcc()
            return
        if s[0] == "i":
            v = s[1] & (1 << 8 * n) - 1
            sv = v - (1 << 8 * n) if v >> 8 * n - 1 else v
            t = D[d[1]] if d[0] == "r" else self.ea(d)
            if op in ("add", "sub") and (1 <= sv <= 8 or -8 <= sv <= -1 and not self.need & (C | O)):
                q = op if sv > 0 else {"add": "sub", "sub": "add"}[op]
                self.p(f"{q}q.{z} #{abs(sv)},{t}")
            elif n == 4 and -128 <= sv <= 127:
                if op == "and" and 0 <= sv and d[0] == "r" and False:
                    pass
                self.p(f"moveq #{sv},d7")
                self.p(f"{op}.l d7,{t}")
            else:
                self.p(f"{op}.{z} #${v:x},{t}")
            if d[0] == "r":
                b = self.bits.get(d[1])
                if n == 4 and op in ("add", "sub"):
                    self.moved(d[1], sv if op == "add" else -sv)
                    if b and op == "add" and sv >= 0 and b[0] == "u":
                        self.bits[d[1]] = ("u", max(b[1], sv.bit_length()) + 1)
                else:
                    self.wrote(d[1])
                    if n == 4 and op == "and" and sv >= 0:
                        self.bits[d[1]] = ("u", sv.bit_length())
            self.setcc(op in ("add", "sub"))
            return
        e = self.src(s)
        if ismem(d):
            if e[0] != "d":
                self.p(f"move.{z} {e},d6")
                e = "d6"
            self.p(f"{op}.{z} {e},{self.ea(d)}")
        else:
            if op == "eor" and e[0] != "d":
                self.p(f"move.{z} {e},d6")
                e = "d6"
            self.p(f"{op}.{z} {e},{D[d[1]]}")
            b, c = self.bits.get(d[1]), self.bits.get(s[1]) if s[0] == "r" and s[2] == 4 else None
            self.wrote(d[1])
            if op == "add" and n == 4 and b and c and b[0] == c[0] == "u":
                self.bits[d[1]] = ("u", max(b[1], c[1]) + 1)
        self.setcc(op in ("add", "sub"))

    def i_add(self, i): self.alu(i, "add")
    def i_sub(self, i): self.alu(i, "sub")
    def i_and(self, i): self.alu(i, "and")
    def i_or(self, i): self.alu(i, "or")
    def i_xor(self, i): self.alu(i, "xor")

    def i_cmp(self, i):
        d, s = i.ops
        n = d[5] if ismem(d) else d[2]
        z = SZ[n]
        if s[0] == "i":
            v = s[1] & (1 << 8 * n) - 1
            sv = v - (1 << 8 * n) if v >> 8 * n - 1 else v
            t = self.src(d)
            if v == 0:
                self.p(f"tst.{z} {t}")
            elif n == 4 and -128 <= sv <= 127 and t[0] == "d":
                self.p(f"moveq #{sv},d7")
                self.p(f"cmp.l d7,{t}")
            elif n == 4 and -128 <= sv <= 127 and self.swappable():
                self.p(f"moveq #{sv},d7")
                self.p(f"cmp.l {t},d7")
                return self.setcc(how="s")
            else:
                self.p(f"cmp.{z} #${v:x},{t}")
            return self.setcc()
        if ismem(d):
            if plain(s) and self.swappable():
                self.p(f"cmp.{z} {self.ea(d)},{D[s[1]]}")
                return self.setcc(how="s")
            e = self.src(s, "d7")
            self.p(f"move.{z} {self.ea(d)},d6")
            self.p(f"cmp.{z} {e},d6")
            return self.setcc()
        e = self.src(s, "d7")
        t = self.src(d)
        self.p(f"cmp.{z} {e},{t}")
        self.setcc()

    def i_test(self, i):
        d, s = i.ops
        if d[0] == "i":
            d, s = s, d
        if ismem(s):
            d, s = s, d
        n = d[5] if ismem(d) else d[2]
        z = SZ[n]
        self.setcc()
        if d == s:
            return self.p(f"tst.{z} {self.src(d)}")
        if s[0] == "i":
            v = s[1] & (1 << 8 * n) - 1
            if v == (1 << 8 * n) - 1:
                return self.p(f"tst.{z} {self.src(d)}")
            if self.need == Z and v and v & v - 1 == 0:
                k = v.bit_length() - 1
                if ismem(d):
                    return self.p(f"btst #{k & 7},{self.ea(d[:4] + (d[4] + (k >> 3) & 0xFFFFFFFF, 1) + d[6:])}")
                if plain(d):
                    return self.p(f"btst #{k},{D[d[1]]}")
                return self.p(f"btst #{k + 8},{D[d[1] - 4]}")
            e = self.src(d, "d6")
            if v < 128:
                self.p(f"moveq #{v},d7")
                return self.p(f"and.{z} {e},d7")
            if e != "d6":
                self.p(f"move.{z} {e},d6")
            return self.p(f"and.{z} #${v:x},d6")
        e = self.src(d, "d6")
        if e != "d6":
            self.p(f"move.{z} {e},d6")
        self.p(f"and.{z} {self.src(s, 'd7')},d6")

    def needx(self, t="d7"):
        """X as the carry."""
        if self.cc != "n":
            raise Bad("carry of a turned comparison")
        if not self.ccx:
            self.p(f"scs {t}")
            self.p(f"add.b {t},{t}")
            self.ccx = True

    def before(self, mark):
        """What has been written since `mark` keeps the flags, X among them."""
        new = self.out[mark:]
        if any(l.split()[0] not in ("movea.l", "suba.l", "adda.l", "lea") for l in new):
            self.out[mark:] = [" move.w ccr,-(a7)", *new, " move.w (a7)+,ccr"]

    def i_adc(self, i, op="addx"):
        d, s = i.ops
        n = d[5] if ismem(d) else d[2]
        z = SZ[n]
        if self.need & (Z | S | O) and self.need & ~C:
            raise Bad("flags of " + i.mn)
        if op == "subx" and d == s and plain(d):
            r = D[d[1]]
            self.wrote(d[1])
            if self.need:               # 0 - 0 - X: the carry stays
                self.needx()
                self.p(f"subx.{z} {r},{r}")
                return self.setcc(True)
            if self.cc != "n":
                raise Bad("carry of a turned comparison")
            self.p(f"scs {r}")
            if n > 1:
                self.p(f"{'extb.l' if n == 4 else 'ext.w'} {r}")
            return
        if d == s and not plain(d):
            self.needx()
            e = "d6"
            self.p(f"move.w {D[d[1] - 4]},d6")
            self.p("ror.w #8,d6")                       # not X
            self.p(f"{op}.b d6,d6")
        else:
            mark = len(self.out)        # first what it adds: that makes flags of its own
            e = self.src(s, "d7")
            t = self.ea(d) if ismem(d) else None
            self.before(mark)
            self.needx("d6")
            if e[0] != "d":             # X stays
                self.p(f"move.{z} {e},d7")
                e = "d7"
            if plain(d):
                self.p(f"{op}.{z} {e},{D[d[1]]}")
                self.wrote(d[1])
                return self.setcc(True)
            if ismem(d):
                self.p(f"move.{z} {t},d6")
                self.p(f"{op}.{z} {e},d6")
                if self.need:
                    raise Bad("flags of adc to memory")
                self.p(f"move.{z} d6,{t}")
                return self.setcc(True)
            if n == 4:
                raise Bad("adc")
            self.p(f"move.w {D[d[1] - 4]},d6")
            self.p("ror.w #8,d6")
            self.p(f"{op}.b {e},d6")
        r = D[d[1] - 4]
        if self.need:
            self.p("move.w ccr,-(a7)")
        self.p("lsl.w #8,d6")
        self.p(f"move.b {r},d6")
        self.p(f"move.w d6,{r}")
        self.wrote(d[1] - 4)
        if self.need:
            self.p("move.w (a7)+,ccr")
        self.setcc(True)

    def i_sbb(self, i): self.i_adc(i, "subx")

    def unary(self, i, op, x=True):
        d = i.ops[0]
        n = d[5] if ismem(d) else d[2]
        if d[0] == "r" and d[1] == EBP and n == 4 and not self.need and op in ("addq", "subq"):
            self.p(f"{'subq' if op == 'addq' else 'addq'}.l #1,a4")
            return self.moved(EBP, 1 if op == "addq" else -1)
        q = "#1," if op.endswith("q") else ""
        if d[0] == "r" and not plain(d):
            self.value(d, "d6")
            self.p(f"{op}.{SZ[n]} {q}d6")
            if self.need:
                self.p("move.w ccr,-(a7)")
            self.put(d, "d6")
            if self.need:
                self.p("move.w (a7)+,ccr")
        else:
            self.p(f"{op}.{SZ[n]} {q}{self.src(d)}")
            if d[0] == "r":
                if q and n == 4:
                    self.moved(d[1], 1 if op == "addq" else -1)
                else:
                    self.wrote(d[1])
        if op != "not":
            self.setcc(x)

    def i_inc(self, i): self.unary(i, "addq")
    def i_dec(self, i): self.unary(i, "subq")
    def i_neg(self, i): self.unary(i, "neg")
    def i_not(self, i): self.unary(i, "not")

    def shift(self, i, op):
        d, s = i.ops
        n = d[5] if ismem(d) else d[2]
        z = SZ[n]
        if self.need & O and not (s[0] == "i" and s[1] & 31 == 1 and (op in ("lsl", "asr") or op == "lsr" and plain(d))):
            raise Bad("overflow of a shift")
        if self.need and s[0] != "i" and (op not in ("rol", "ror") or not self.need & ~C):
            return self.shift_flags(i, op, d, z)
        t = D[d[1]] if plain(d) else "d6"
        if not plain(d):
            self.value(d, "d6")
        if s[0] == "i":
            c = s[1] & 31
            if op in ("rol", "ror"):
                c %= 8 * n
            if not c:
                return
            if op == "lsl" and c == 1:
                self.p(f"add.{z} {t},{t}")
            elif c <= 8:
                self.p(f"{op}.{z} #{c},{t}")
                if op == "lsr" and self.need & O:       # it is the highest bit as it was, now the one below
                    self.p("move.w ccr,d7")
                    self.p(f"btst #{8 * n - 2},{t}")
                    self.p(f"beq.s .v{i.v:05x}")
                    self.p("ori.w #2,d7")
                    self.out.append(f".v{i.v:05x}:")
                    self.p("move.w d7,ccr")
            elif c == 16 and n == 4 and op in ("lsl", "lsr") and not self.need & C:
                for q in ("swap", "clr.w") if op == "lsl" else ("clr.w", "swap"):
                    self.p(f"{q} {t}")
            elif c == 31 and n == 4 and op == "asr" and not self.need:
                self.p(f"add.l {t},{t}")
                self.p(f"subx.l {t},{t}")
            elif c >= 8 * n and op in ("lsl", "lsr") and self.need:
                raise Bad("carry of a long shift")
            else:
                self.p(f"moveq #{c},d7")
                self.p(f"{op}.{z} d7,{t}")
        else:
            self.p("moveq #31,d7")
            self.p("and.l d2,d7")
            self.p(f"{op}.{z} d7,{t}")
            if self.need:
                self.setcc(False)
        b = self.bits.get(d[1]) if d[0] == "r" and n == 4 else None
        if plain(d):
            self.wrote(d[1])
            if b and b[0] == "u" and s[0] == "i":
                self.bits[d[1]] = ("u", max(0, b[1] + (s[1] if op == "lsl" else -s[1])))
        else:
            if self.need:
                self.p("move.w ccr,-(a7)")
            self.put(d, "d6")
            if self.need:
                self.p("move.w (a7)+,ccr")
        self.setcc(op not in ("rol", "ror") and s[0] == "i")

    def shift_flags(self, i, op, d, z):
        """By cl, and somebody looks at the flags: those of the shift, or with cl 0 those from before."""
        self.p("move.w ccr,-(a7)")
        t = D[d[1]] if plain(d) else "d6"
        if t == "d6":
            self.value(d, t)
        self.p("moveq #31,d7")
        self.p("and.l d2,d7")
        self.p(f"beq.s .k{i.v:05x}")
        self.p(f"{op}.{z} d7,{t}")
        self.p("move.w ccr,(a7)")
        if t == "d6":
            self.put(d, t)
        else:
            self.wrote(d[1])
        self.out.append(f".k{i.v:05x}:")
        self.p("move.w (a7)+,ccr")
        self.setcc(False)
        self.exact = True

    def i_shl(self, i): self.shift(i, "lsl")
    def i_shr(self, i): self.shift(i, "lsr")
    def i_sar(self, i): self.shift(i, "asr")
    def i_rol(self, i): self.shift(i, "rol")
    def i_ror(self, i): self.shift(i, "ror")

    def i_rcl(self, i, op="roxl"):
        d, s = i.ops
        n = d[5] if ismem(d) else d[2]
        if s[0] != "i" or not 1 <= s[1] <= 8 or self.need & ~C:
            raise Bad(i.mn)
        self.needx()
        if plain(d):
            self.p(f"{op}.{SZ[n]} #{s[1]},{D[d[1]]}")
            self.wrote(d[1])
        elif ismem(d) and not self.need:
            t = self.ea(d)
            self.p(f"move.{SZ[n]} {t},d6")
            self.p(f"{op}.{SZ[n]} #{s[1]},d6")
            self.p(f"move.{SZ[n]} d6,{t}")
        else:
            raise Bad(i.mn)
        self.setcc(True)

    def i_rcr(self, i): self.i_rcl(i, "roxr")

    def i_shld(self, i, left=True):
        d, s, c = i.ops
        n = d[5] if ismem(d) else d[2]
        if c[0] != "i" or self.need or not plain(s):
            raise Bad(i.mn)
        k = c[1] & 31
        b = 8 * n
        if not k or k > b:
            raise Bad(i.mn)
        self.value(d, "d6")
        z = SZ[n]
        self.p(f"moveq #{k},d7")
        self.p(f"{'lsl' if left else 'lsr'}.{z} d7,d6")
        t = D[s[1]]
        self.p(f"move.l {t},-(a7)")
        self.p(f"moveq #{b - k},d7")
        self.p(f"{'lsr' if left else 'lsl'}.{z} d7,{t}")
        self.p(f"or.{z} {t},d6")
        self.p(f"move.l (a7)+,{t}")
        self.put(d, "d6")

    def i_shrd(self, i): self.i_shld(i, False)

    def i_lea(self, i):
        d, s = i.ops
        _, b, x, sc, disp = s[:5]
        disp = s32(disp)
        if type(b) is tuple:
            raise Bad("lea of a pointer")
        if not plain(d) or d[2] != 4:
            if d == ("r", ESP, 4) and b == EBP and x < 0:
                self.p(f"lea {-disp}(a4),a6")
                self.delta = 0
                return self.wrote(ESP)
            if d == ("r", ESP, 4) and b == ESP and x < 0:
                self.delta -= disp
                return
            if d == ("r", EBP, 4) and b == EBP and x < 0:
                self.p(f"lea {-disp}(a4),a4")
                return self.wrote(EBP)
            a = self.areg()
            e = self.ea(s[:5] + (0,) + s[6:])
            self.p(f"lea {e},a{a}")
            if d[2] == 4 and d[1] == EBP:
                self.p(f"movea.l a{a},a4")
                self.wrote(EBP)
                return
            raise Bad("lea")
        r = D[d[1]]
        if x < 0 and b == d[1]:
            self.addi(disp, r)
            return self.moved(d[1], disp)
        if x < 0 and b in D:
            self.p(f"move.l {D[b]},{r}")
            self.addi(disp, r)
            return self.wrote(d[1])
        if x < 0 and b < 0:
            self.p(f"move.l #${disp & 0xFFFFFFFF:x},{r}")
            return self.wrote(d[1])
        if b in (EBP, ESP) and x < 0:
            a = "a4" if b == EBP else "a6"
            k = -disp + (self.delta if b == ESP else 0)
            if k and -32768 <= k <= 32767 and not 1 <= abs(k) <= 8:
                t = self.areg()
                self.p(f"lea {k}({a}),a{t}")
                self.p(f"move.l a5,{r}")
                self.p(f"sub.l a{t},{r}")
                self.wrote(d[1])
                self.ar[t] = ((d[1], -1, 1), 0)         # B - r
                return
            self.p(f"move.l a5,{r}")
            self.p(f"sub.l {a},{r}")
            self.addi(-k, r)
            return self.wrote(d[1])
        # base + index
        k = {1: 0, 2: 1, 4: 2, 8: 3}[sc]
        if x == EBP or b in (EBP, ESP):
            if x == EBP and b not in (EBP, ESP) and sc == 1:
                b, x = x, b
            if x == EBP:
                raise Bad("lea ebp*n")
            self.p(f"move.l {D[x]},d6")
            for _ in range(k):
                self.p("add.l d6,d6")
            self.p(f"add.l a5,d6")
            self.p(f"sub.l {'a4' if b == EBP else 'a6'},d6")
            self.addi(disp - (self.delta if b == ESP else 0), "d6")
            self.p(f"move.l d6,{r}")
            return self.wrote(d[1])
        if x == d[1]:
            if b == x:
                self.p(f"move.l {r},d6")
            if k:
                self.p(f"add.l {r},{r}" if k == 1 else f"lsl.l #{k},{r}")
            if b >= 0:
                self.p(f"add.l {'d6' if b == x else D[b]},{r}")
        elif b == d[1]:
            t = D[x]
            if k:
                self.p(f"move.l {t},d6")
                self.p("add.l d6,d6" if k == 1 else f"lsl.l #{k},d6")
                t = "d6"
            self.p(f"add.l {t},{r}")
        else:
            self.p(f"move.l {D[x]},{r}")
            if k:
                self.p(f"add.l {r},{r}" if k == 1 else f"lsl.l #{k},{r}")
            if b >= 0:
                self.p(f"add.l {D[b]},{r}")
        self.addi(disp, r)
        self.wrote(d[1])

    # ---- multiplying
    def times(self, r, c, width):
        """r *= c by shifts and additions, if that is short; the steps as text, or None."""
        if c == 0:
            return [f"moveq #0,{r}"]
        t = 0
        while c & 1 == 0:
            c >>= 1
            t += 1
        out = []
        if c > 1:
            dig = []                    # signed digits, the least first
            x = c
            while x:
                if x & 1:
                    q = 2 - (x & 3)
                    dig.append(q)
                    x -= q
                else:
                    dig.append(0)
                x >>= 1
            plain_ = [int(b) for b in bin(c)[:1:-1]]
            if sum(map(abs, plain_)) <= sum(map(abs, dig)):
                dig = plain_
            out.append(f"move.l {r},d6")
            run = 0
            for q in dig[-2::-1]:
                run += 1
                if q:
                    out += self.shl(r, run)
                    out.append(f"{'add' if q > 0 else 'sub'}.l d6,{r}")
                    run = 0
            t += run
        return out + self.shl(r, t)

    @staticmethod
    def shl(r, n):
        out = []
        while n > 0:
            if n <= 2 and n == 1:
                out.append(f"add.l {r},{r}")
                n = 0
            else:
                k = min(n, 8)
                out.append(f"lsl.l #{k},{r}")
                n -= k
        return out

    def i_imul(self, i):
        if self.need:
            raise Bad("flags of imul")
        o = i.ops
        if len(o) == 1:
            return self.wide(i, "muls")
        d, a, b = o if len(o) == 3 else (o[0], o[0], o[1])
        if not plain(d):
            raise Bad("imul ebp")
        r = D[d[1]]
        z = SZ[d[2]]
        w = self.bits.get(a[1]) if a[0] == "r" and a[2] == 4 else None
        if b[0] == "i":
            c = s32(b[1])
            if a != d:
                self.value(a, r)
            if d[2] == 2:
                self.p(f"muls.w #{c},d6" if False else f"muls.w #${c & 0xFFFF:x},{r}" if self.live & reg(d[1]) & ~reg(d[1], 2) == 0 else self.bad("imul 16"))
                return self.wrote(d[1])
            s = self.times(r, abs(c), w)
            small = w and (w[0] == "u" and w[1] <= 16 and 0 <= c < 65536 or w[0] == "s" and w[1] <= 16 and -32768 <= c < 32768 or w[0] == "u" and w[1] < 16 and -32768 <= c < 32768)
            if len(s) <= (7 if small else 9):
                for l in s:
                    self.p(l)
                if c < 0:
                    self.p(f"neg.l {r}")
            elif small:
                self.p(f"{'mulu' if w[0] == 'u' and c >= 0 else 'muls'}.w #${c & 0xFFFF:x},{r}")
            else:
                self.p(f"muls.l #{c},{r}")
            self.wrote(d[1])
            if w and w[0] == "u" and c >= 0:
                self.bits[d[1]] = ("u", w[1] + c.bit_length())
            return
        if a != d:
            raise Bad("imul")
        x = self.bits.get(b[1]) if b[0] == "r" and b[2] == 4 else None
        e = self.src(b)
        if d[2] == 2:
            if self.live & reg(d[1]) & ~reg(d[1], 2):       # the upper half stays
                self.p(f"move.w {r},d7")
                self.p(f"muls.w {e},d7")
                self.p(f"move.w d7,{r}")
            else:
                self.p(f"muls.w {e},{r}")
        elif w and x and w[0] == x[0] == "u" and max(w[1], x[1]) <= 16:
            self.p(f"mulu.w {e},{r}")
        elif w and x and (w[0] == "s" and w[1] <= 16 or w[1] < 16) and (x[0] == "s" and x[1] <= 16 or x[1] < 16):
            self.p(f"muls.w {e},{r}")
        else:
            self.p(f"muls.l {e},{r}")
        self.wrote(d[1])

    def bad(self, s):
        raise Bad(s)

    def i_bsr(self, i):
        d, s = i.ops
        if self.need & ~Z or not plain(d) or d[2] != 4:
            raise Bad("bsr")
        self.value(s, "d6")
        self.p("bfffo d6{0:0},d7")
        self.p("tst.l d6")
        self.p(f"beq.s .z{i.v:05x}")            # of 0 it says nothing
        self.p("eori.b #31,d7")
        self.p(f"move.l d7,{D[d[1]]}")
        self.out.append(f".z{i.v:05x}:")
        if self.need:
            self.p("tst.l d6")
        self.wrote(d[1])
        self.setcc()

    def wide(self, i, op):
        if self.need:
            raise Bad("flags of " + i.mn)
        s = i.ops[0]
        n = s[5] if ismem(s) else s[2]
        if n == 4:
            e = self.src(s)
            if not self.live & reg(EDX):
                self.p(f"{op}.l {e},d0")
            else:
                self.p(f"{op}.l {e},d3:d0")
                self.wrote(EDX)
            return self.wrote(EAX)
        e = self.src(s)
        if n == 1:
            q = "ext.w" if op == "muls" else "and.w #$ff,"
            self.p(f"move.b {e},d6")
            self.p(f"{q}{' ' if q[-1] == 'w' else ''}d6")
            self.p("move.w d0,d7")
            self.p(f"{q}{' ' if q[-1] == 'w' else ''}d7")
            self.p(f"{op}.w d6,d7")
            self.p("move.w d7,d0")
            return self.wrote(EAX)
        self.p(f"move.w {e},d7")
        self.p(f"{op}.w d0,d7")
        self.p("move.w d7,d0")
        self.p("swap d7")
        self.p("move.w d7,d3")
        self.wrote(EAX)
        self.wrote(EDX)

    def i_mul(self, i): self.wide(i, "mulu")

    def i_div(self, i, op="divu"):
        if self.need:
            raise Bad("flags of div")
        s = i.ops[0]
        n = s[5] if ismem(s) else s[2]
        e = self.src(s)
        if n == 4:
            self.p(f"{op}.l {e},d3:d0")
        elif n == 2:
            if e != "d6":
                self.p(f"move.w {e},d6")
            self.p("move.w d3,d7")
            self.p("swap d7")
            self.p("move.w d0,d7")
            self.p(f"{op}.w d6,d7")
            self.p("move.w d7,d0")
            self.p("swap d7")
            self.p("move.w d7,d3")
        else:
            self.p(f"move.b {e},d6")
            if op == "divu":
                self.p("and.w #$ff,d6")
                self.p("moveq #0,d7")
                self.p("move.w d0,d7")
            else:
                self.p("ext.w d6")
                self.p("move.w d0,d7")
                self.p("ext.l d7")
            self.p(f"{op}.w d6,d7")
            self.p("move.b d7,d0")
            self.p("swap d7")
            self.p("lsl.w #8,d7")
            self.p("move.b d0,d7")
            self.p("move.w d7,d0")
        self.wrote(EAX)
        self.wrote(EDX)

    def i_idiv(self, i): self.i_div(i, "divs")

    def i_cdq(self, i):
        self.p("move.l d0,d3")
        self.p("add.l d3,d3")
        self.p("subx.l d3,d3")
        self.wrote(EDX)

    def i_cwde(self, i):
        self.p("ext.l d0")
        self.wrote(EAX)
        self.bits[EAX] = ("s", 16)

    def i_cbw(self, i):
        self.p("ext.w d0")
        self.wrote(EAX)

    # ---- the stack
    def i_push(self, i):
        o = i.ops[0]
        n = 2 if o[0] == "i" and o[2] == 2 or o[0] == "r" and o[2] == 2 or o[0] == "m" and o[5] == 2 else 4
        z = SZ[n]
        if o[0] == "i":
            o = ("i", o[1], n, o[3])
        if o[0] == "s":
            o = ("i", SEL[o[1]], 4, False)
        if o[0] == "i":
            v = s32(o[1])
            e = None
            if v == 0:
                pass
            elif n == 4 and -128 <= v <= 127:
                self.p(f"moveq #{v},d7")
                e = "d7"
            else:
                e = f"#${o[1]:x}"
        else:
            e = self.src(o)
        to = "(a6)+" if self.delta == 0 else f"{self.delta}(a6)"
        self.p(f"clr.{z} {to}" if e is None else f"move.{z} {e},{to}")
        if self.delta:
            self.delta += n
        else:
            self.under(n)

    def under(self, n):
        """a6 has moved on by n, and esp with it."""
        self.ar = {a: k for a, k in self.ar.items() if ESP not in k[0][:2]}

    def i_pop(self, i):
        o = i.ops[0]
        n = 2 if o[0] == "r" and o[2] == 2 or o[0] == "m" and o[5] == 2 else 4
        if o[0] == "s":
            self.delta -= 4
            return
        if self.delta == 0 and not (ismem(o) and ESP in o[1:3]):
            e = "-(a6)"
            self.under(-n)
        else:
            e = f"{self.delta - n}(a6)"
            self.delta -= n
        z = SZ[n]
        if ismem(o):
            self.p(f"move.{z} {e},d6")
            self.p(f"move.{z} d6,{self.ea(o)}")
        elif plain(o):
            self.p(f"move.{z} {e},{D[o[1]]}")
            self.wrote(o[1])
        else:
            self.put(o, e)

    def i_leave(self, i):
        self.p("movea.l a4,a6")
        self.delta = 0
        self.wrote(ESP)
        self.put(("r", EBP, 4), "-(a6)")

    def i_enter(self, i):
        self.i_push(make(i, "push", ("r", EBP, 4)))
        self.p(f"lea {self.delta}(a6),a4" if self.delta else "movea.l a6,a4")
        self.wrote(EBP)
        self.delta += i.ops[0][1]

    def i_pushfd(self, i):
        fl = self.L.stacked.get(i.v, 0)
        if fl:
            if self.cc != "n" or fl & live.P:
                raise Bad("flags to the stack")
            self.exact = True
        self.p("bsr rt_pushff" if fl else "bsr rt_pushf")
        if fl:                          # the others need not be right here
            self.p(f"and.w #${0x200 | live.pushed(fl):x},d6")
        self.p("move.l d6,(a6)+" if not self.delta else f"move.l d6,{self.delta}(a6)")
        if self.delta:
            self.delta += 4

    def i_popfd(self, i):
        self.flush()
        self.p("move.l -(a6),d6")
        self.p("bsr rt_popff" if self.need else "bsr rt_popf")
        self.setcc(True)

    # The Falcon's interrupts go on: only what stands for the PC's looks at this (rt/falcon/host.s)
    def i_cli(self, i): self.p("sf (rt_if).l")
    def i_sti(self, i): self.p("st (rt_if).l")

    def i_pushal(self, i):              # as a whole, and only popal gets it back
        self.p(f"movem.l d0-d5/a4,{self.delta}(a6)")
        self.delta += 32

    def i_popal(self, i):
        self.delta -= 32
        self.p(f"movem.l {self.delta}(a6),d0-d5/a4")
        for r in (*D, EBP):
            self.wrote(r)

    def i_call(self, i):
        if i.to is None:
            o = i.ops[0]
            if ismem(o) and o[1] == o[2] == -1 and DRV <= o[4] < DRV + 4 * NDRV:
                self.flush()
                l = f"I{i.v:05x}"
                self.out.append(f"{l}:")
                self.p(f"jsr (drv_{(o[4] - DRV) // 4}).l")
                self.events.append((l, i.v, 2))
            else:
                self.value(o, "d7")
                self.flush()
                self.p("bsr rt_icall")
        else:
            self.flush()
            if i.to in self.native:
                l = f"I{i.v:05x}"
                self.out.append(f"{l}:")
                self.p(f"jsr ({self.native[i.to]}).l")
                self.events.append((l, i.v, 2))
            else:
                self.p(f"bsr f{i.to:05x}")
        self.ar = {}
        self.bits = {}
        self.setcc()

    def i_ret(self, i):
        k = self.delta - 4 - (i.ops[0][1] if i.ops else 0)
        if k:
            self.p(f"lea {k}(a6),a6")
        self.p("rts")

    def i_iret(self, i):                # who calls it here puts everything back (host.s)
        self.i_ret(i)

    def i_jmp(self, i):
        if i.to is not None:
            return
        o = i.ops[0]
        if i.table is not None:
            t = [self.far(u) for u in self.f.tables[i.table]]
            for u in t:
                if self.b[u].delta is None:
                    self.b[u].delta = self.delta
                elif self.b[u].delta != self.delta:
                    raise Bad("switch with the stack at different heights")
            r, s = (o[1], 1) if o[2] < 0 else (o[2], o[3])
            self.p(f"movea.l (.t{i.v:05x},pc,{D[r]}.l{'*4' if s == 4 else ''}),a0")
            self.p("jmp (a0)")
            self.out.append(f".t{i.v:05x}:")
            for u in t:
                self.p(f"dc.l {self.name(u)}")
            return
        self.value(o, "d7")
        k = self.delta - 4
        if k:
            self.p(f"lea {k}(a6),a6")
        self.p("bra rt_icall")

    def jump(self, i):
        m = i.mn
        if m in ("jecxz", "jcxz"):
            if self.need:
                self.cond[self.at(i)] = ([], m[1:-1])
                return
            self.p("tst.l d2" if m[1] == "e" else "tst.w d2")
            self.cond[self.at(i)] = ([], "eq")
            return
        cc = m[1:]
        if self.cc == "s":
            if cc not in SWAPPED:
                raise Bad("turned " + m)
            c = SWAPPED[cc]
        else:
            if cc not in CCS:
                raise Bad(m)
            c = CCS[cc]
        self.cond[self.at(i)] = ([], c)

    def at(self, i):
        """The block an ending instruction belongs to."""
        return self.ending[i.v]

    def i_loop(self, i):
        self.p("subq.l #1,d2")
        self.wrote(ECX)
        self.cond[self.at(i)] = ([], "ne")

    def i_loopne(self, i):
        self.cond[self.at(i)] = ([], "loopne")
        self.wrote(ECX)

    def i_loope(self, i):
        self.cond[self.at(i)] = ([], "loope")
        self.wrote(ECX)

    def i_set(self, i):
        o = i.ops[0]
        cc = i.mn[3:]
        c = (SWAPPED if self.cc == "s" else CCS).get(cc)
        if c is None:
            raise Bad(i.mn)
        self.p(f"s{c} d6")
        self.p("neg.b d6")
        self.put(o, "d6")

    def i_xchg(self, i):
        a, b = i.ops
        if a == b:
            return
        if plain(a) and plain(b) and a[2] == 4:
            self.p(f"exg {D[a[1]]},{D[b[1]]}")
            self.wrote(a[1])
            return self.wrote(b[1])
        if a[0] == b[0] == "r" and a[2] == 1 and a[1] ^ b[1] == 4:
            r = min(a[1], b[1])
            self.p(f"ror.w #8,{D[r]}")
            return self.wrote(r)
        if ismem(b):
            a, b = b, a
        if ismem(a):
            z = SZ[a[5]]
            e = self.ea(a)
            t = self.src(b, "d7")
            self.p(f"move.{z} {e},d6")
            self.p(f"move.{z} {t},{e}")
            return self.put(b, "d6")
        self.value(a, "d6")
        t = self.src(b, "d7")
        if t != "d7":
            self.p(f"move.{SZ[b[2]]} {t},d7")
        self.put(a, "d7")
        self.put(b, "d6")

    # ---- strings: esi and edi walk down in memory here
    def i_movsn(self, i):
        if i.v in self.down:
            raise Bad("movs downwards")
        a = self.pointer(ESI)
        b = self.pointer(EDI)
        for n in i.ops:
            self.p(f"move.{SZ[n]} -(a{a}),-(a{b})")
        t = sum(i.ops)
        for r, q in (ESI, a), (EDI, b):
            if self.live & reg(r):
                self.addi(t, D[r])
            self.wrote(r)
            self.ar[q] = ((r, -1, 1), 0)
            if not self.live & reg(r):
                del self.ar[q]

    def pointer(self, r):
        """An address register with B - r; what it is used for changes it."""
        for a, (key, k) in self.ar.items():
            if key == (r, -1, 1) and k == 0:
                self.touch(a)
                del self.ar[a]
                return a
        a = self.areg()
        self.p(f"movea.l a5,a{a}")
        self.p(f"suba.l {D[r]},a{a}")
        return a

    def string(self, i, name):
        n = i.ops[0][1]
        if i.v in self.down and not (i.rep and name in ("movs", "stos") or not i.rep and name == "scas"):
            raise Bad(name + " downwards")
        if i.rep:
            self.p(f"bsr rt_{'rep_' if name in ('movs', 'stos') else i.rep.strip() + '_'}{name}{SZ[n]}{'_down' if i.v in self.down else ''}")
            self.ar = {}
        else:
            if name == "stos":
                b = self.pointer(EDI)
                self.p(f"move.{SZ[n]} d0,-(a{b})")
                self.addi(n, "d5")
            elif name == "lods":
                a = self.pointer(ESI)
                self.p(f"move.{SZ[n]} -(a{a}),d0")
                self.addi(n, "d4")
            elif name == "scas" and i.v in self.down:
                b = self.pointer(EDI)
                self.p(f"moveq #{n},d7")
                self.p("tst.b rt_df")
                self.p(f"beq.s .d{i.v:05x}")
                self.p("neg.l d7")
                self.out.append(f".d{i.v:05x}:")
                self.p("add.l d7,d5")
                self.p(f"cmp.{SZ[n]} {-n}(a{b}),d0")
            elif name == "scas":
                self.addi(n, "d5")
                b = self.pointer(EDI)
                self.p(f"cmp.{SZ[n]} (a{b}),d0")
            else:
                self.addi(n, "d4")
                self.addi(n, "d5")
                a = self.pointer(ESI)
                b = self.pointer(EDI)
                self.p(f"move.{SZ[n]} (a{a}),d6")
                self.p(f"cmp.{SZ[n]} (a{b}),d6")
        for r in {"movs": (ESI, EDI, ECX), "stos": (EDI, ECX), "lods": (ESI, EAX), "scas": (EDI, ECX), "cmps": (ESI, EDI, ECX)}[name]:
            self.wrote(r)
        if name in ("scas", "cmps"):
            self.setcc()

    def i_movs(self, i): self.string(i, "movs")
    def i_stos(self, i): self.string(i, "stos")
    def i_scas(self, i): self.string(i, "scas")
    def i_cmps(self, i): self.string(i, "cmps")

    def i_lods(self, i):
        if i.rep:
            raise Bad("rep lods")
        self.string(i, "lods")

    def i_xlatb(self, i):
        a = self.pointer(EBX)
        self.p("moveq #0,d7")
        self.p("move.b d0,d7")
        self.p(f"suba.l d7,a{a}")
        self.p(f"move.b -1(a{a}),d0")
        self.wrote(EAX)

    # ---- the PC
    def event(self, i, name):
        self.flush()
        l = f"I{i.v:05x}"
        self.out.append(f"{l}:")
        self.p(f"jsr ({name}).l")        # six bytes: lock.c steps over them
        self.events.append((l, i.v, 2))
        self.ar = {}
        self.bits = {}
        self.setcc()

    def i_byhand(self, i):              # it leaves the registers as the original's loop does (rt/falcon/sound.s)
        self.event(i, i.rep)

    def i_int(self, i):
        self.event(i, f"rt_int{i.ops[0][1]:02x}")

    def i_in(self, i):
        self.value(i.ops[1], "d7") if i.ops[1][0] == "i" else self.p("move.w d3,d7")
        self.event(i, "rt_in")

    def i_out(self, i):
        self.value(i.ops[0], "d7") if i.ops[0][0] == "i" else self.p("move.w d3,d7")
        self.event(i, "rt_out")

    def i_stc(self, i):
        self.p("ori.b #$11,ccr")
        self.setcc(True)

    def i_sahf(self, i):
        if self.need & ~(C | Z | S):
            raise Bad("sahf")
        self.p("move.w d0,d6")
        self.p("lsr.w #8,d6")
        self.p("move.w d6,d7")
        self.p("lsr.w #4,d7")
        self.p("and.w #$c,d7")
        self.p("and.w #1,d6")
        self.p("or.w d6,d7")
        self.p("move.w d7,ccr")
        self.setcc(False)

    def i_cmc(self, i):
        if self.cc != "n" or self.need & ~C:
            raise Bad("cmc")
        self.p("scc d7")
        self.p("add.b d7,d7")
        self.setcc(True)

    def i_les(self, i):                 # the segment is the flat one
        d, s = i.ops
        self.put(d, self.ea(s[:5] + (d[2],) + s[6:]))

    i_lfs = i_les

    def i_bt(self, i):
        d, s = i.ops
        if s[0] != "i" or not plain(d) or self.need != C:
            raise Bad("bt")
        self.p(f"btst #{s[1]},{D[d[1]]}")
        self.p("sne d7")
        self.p("add.b d7,d7")
        self.setcc(True)


REV = {"vs": "vc", "vc": "vs", "cs": "cc", "cc": "cs", "eq": "ne", "ne": "eq", "ls": "hi", "hi": "ls", "mi": "pl", "pl": "mi", "lt": "ge", "ge": "lt", "le": "gt", "gt": "le"}


if __name__ == "__main__":
    import time
    t = time.time()
    e = Emit()
    text = e.run()
    print(len(text), "lines", round(time.time() - t, 1), "s")
    for k, v in e.errors.most_common(60):
        print(f"{v:5d} {k:35s}", " ".join(f"{x:x}" for x in e.where[k][:8]))
