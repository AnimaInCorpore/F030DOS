"""What each instruction reads and writes, and what is still needed after it.

    use, kill = effect(i)           bit masks: three for each register (al, ah, the upper half), then the flags
    L = Live(flow); L.out[v]        what is needed after the instruction at v

What a function gives back is what any of its callers goes on to use, and a register that a function only puts away
and gets back is not used by it.  Target artefact: no DOS counterpart.
"""
import pickle
import sys
from collections import defaultdict
from pathlib import Path

import flow as F
from flow import EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "build/translate/live.bin"
C, Z, S, O, P = (1 << b for b in range(24, 29))
ARITH = C | Z | S | O | P
ALLREGS = 0xFFFFFF
CCUSE = {"o": O, "no": O, "b": C, "ae": C, "e": Z, "ne": Z, "be": C | Z, "a": C | Z, "s": S, "ns": S, "p": P, "np": P,
         "l": S | O, "ge": S | O, "le": Z | S | O, "g": Z | S | O}


def pushed(fl):
    """These flags as PUSHF has them."""
    return sum(b for a, b in ((C, 1), (Z, 0x40), (S, 0x80), (O, 0x800)) if fl & a)


def reg(k, size=4):
    if size == 4:
        return 7 << 3 * k
    if size == 2:
        return 3 << 3 * k
    return 1 << 3 * k if k < 4 else 2 << 3 * (k - 4)


def addr(o):
    """A base can itself be a pointer in memory (emit.py makes such)."""
    return (addr(o[1]) if type(o[1]) is tuple else reg(o[1]) if o[1] >= 0 else 0) | (reg(o[2]) if o[2] >= 0 else 0)


def rd(o):
    return reg(o[1], o[2]) if o[0] == "r" else addr(o) if o[0] == "m" else 0


def wr(o):
    """(what writing to it reads, what it kills)"""
    return (0, reg(o[1], o[2])) if o[0] == "r" else (addr(o), 0) if o[0] == "m" else (0, 0)


A4, D4, SP4 = reg(EAX), reg(EDX), reg(ESP)
# what an interrupt looks at and gives back; by number, then by AH or AX if the emulator's log shows them.  Generous.
INT_USE, INT_KILL = ALLREGS & ~SP4, reg(EAX) | C | Z


def effect(i):
    m, o = i.mn, i.ops
    u = k = 0
    if m in ("mov", "movzx", "movsx"):
        a, b = wr(o[0])
        return a | rd(o[1]), b
    if m in ("add", "sub", "and", "or", "xor", "adc", "sbb", "cmp", "test"):
        u = rd(o[0]) | rd(o[1])
        if m in ("xor", "sub") and o[0] == o[1] and o[0][0] == "r":
            u = 0
        if m == "sbb" and o[0] == o[1]:
            u = 0
        if m in ("adc", "sbb"):
            u |= C
        if m not in ("cmp", "test"):
            a, k = wr(o[0])
            u |= a
        return u, k | ARITH
    if m in ("inc", "dec", "neg", "not"):
        a, k = wr(o[0])
        return a | rd(o[0]), k | {"inc": ARITH & ~C, "dec": ARITH & ~C, "neg": ARITH, "not": 0}[m]
    if m == "push":
        return rd(o[0]) | SP4, SP4
    if m == "pop":
        a, k = wr(o[0])
        return a | SP4, k | SP4
    if m == "lea":
        return addr(o[1]), reg(o[0][1], o[0][2])
    if m in ("shl", "shr", "sar", "rol", "ror", "rcl", "rcr"):
        a, k = wr(o[0])
        u = a | rd(o[0])
        if m in ("rcl", "rcr"):
            u |= C
        fl = C | O if m[0] == "r" else ARITH
        if len(o) > 1 and o[1][0] == "r":
            return u | rd(o[1]), k          # by 0, the flags stay
        return u, k | fl
    if m in ("shld", "shrd"):
        a, k = wr(o[0])
        return a | rd(o[0]) | rd(o[1]) | rd(o[2]), k | (ARITH if o[2][0] == "i" else 0)
    if m == "imul" and len(o) > 1:
        return rd(o[-1]) | rd(o[-2] if len(o) == 3 else o[0]), reg(o[0][1], o[0][2]) | ARITH
    if m in ("mul", "imul"):
        n = o[0][5] if o[0][0] == "m" else o[0][2]
        return rd(o[0]) | reg(EAX, n), (reg(EAX, 2) if n == 1 else reg(EAX, n) | reg(EDX, n)) | ARITH
    if m in ("div", "idiv"):
        n = o[0][5] if o[0][0] == "m" else o[0][2]
        return rd(o[0]) | (reg(EAX, 2) if n == 1 else reg(EAX, n) | reg(EDX, n)), (reg(EAX, 2) if n == 1 else reg(EAX, n) | reg(EDX, n)) | ARITH
    if m[0] == "j" and m != "jmp":
        if m in ("jecxz", "jcxz"):
            return reg(ECX, 4 if m[1] == "e" else 2), 0
        return CCUSE[m[1:]], 0
    if m == "jmp":
        return (rd(o[0]) if i.to is None else 0), 0
    if m.startswith("loop"):
        return reg(ECX) | (Z if m != "loop" else 0), reg(ECX)
    if m.startswith("set"):
        a, k = wr(o[0])
        return a | CCUSE[m[3:]], k
    if m == "xchg":
        a, k = wr(o[0])
        b, l = wr(o[1])
        return a | b | rd(o[0]) | rd(o[1]), k | l
    if m == "cdq":
        return A4, D4
    if m == "cwde":
        return reg(EAX, 2), A4
    if m == "cbw":
        return reg(EAX, 1), reg(EAX, 2)
    if m == "call":
        return (rd(o[0]) if i.to is None else 0) | SP4, 0
    if m in ("ret", "retf", "iret"):
        return SP4, SP4
    if m == "leave":
        return reg(EBP), reg(EBP) | SP4
    if m == "enter":
        return reg(EBP) | SP4, reg(EBP) | SP4
    if m == "pushal":
        return ALLREGS, SP4
    if m == "popal":
        return SP4, ALLREGS
    if m == "pushfd":
        return SP4, SP4                     # for the interrupt flag; where the others are read, too: Live.stacked
    if m == "popfd":
        return SP4, ARITH | SP4
    if m in F.STRINGS:
        n = o[0][1]
        u = reg(ECX) if i.rep else 0
        k = 0                               # with ECX 0 nothing happens
        if m in ("movs", "cmps", "lods", "outs"):
            u |= reg(ESI)
        if m in ("movs", "cmps", "stos", "scas", "ins"):
            u |= reg(EDI)
        if m in ("stos", "scas"):
            u |= reg(EAX, n)
        if m in ("ins", "outs"):
            u |= reg(EDX, 2)
        if m == "lods" and not i.rep:
            k |= reg(EAX, n)
        if m in ("cmps", "scas") and not i.rep:
            k |= ARITH
        return u | (reg(ESI) if m in ("movs", "cmps", "lods", "outs") else 0), k
    if m == "xlatb":
        return reg(EBX) | reg(EAX, 1), reg(EAX, 1)
    if m == "int":
        return INT_USE, INT_KILL
    if m == "in":
        return rd(o[1]), reg(o[0][1], o[0][2])
    if m == "out":
        return rd(o[0]) | rd(o[1]), 0
    if m == "byhand":
        if i.rep == "rt_opl":               # the register, the value; ah is a counter, al the card's answer
            return reg(EBX, 1) | reg(ECX, 1), ARITH | reg(EAX, 2)
        return reg(EBP), ARITH | reg(EAX) | reg(EBX) | reg(ECX) | reg(EDX)
    if m in ("cld", "std", "cli", "sti", "wait", "nop", "int3", "hlt", "sidt", "fninit"):
        return (addr(o[0]) if o and o[0][0] == "m" else 0), 0
    if m in ("stc", "clc"):
        return 0, C
    if m == "cmc":
        return C, C
    if m == "sahf":
        return reg(4, 1), C | Z | S | P
    if m == "bsr":
        return rd(o[1]), Z | reg(o[0][1], o[0][2])
    if m == "bt":
        return rd(o[0]) | rd(o[1]), C
    if m in ("les", "lfs", "lds", "lgs", "lss", "lsl"):
        return rd(o[1]), reg(o[0][1], o[0][2]) | (Z if m == "lsl" else 0)
    if m[0] == "f":
        return (addr(o[0]) if o and o[0][0] == "m" else 0), (reg(EAX, 2) if "sw" in m and o[0][0] == "r" else 0)
    raise ValueError(repr(i))


# functions whose callers look at the flags they come back with
GIVES_FLAGS = set()
TAKES_FLAGS = {0x6FFC6, 0x6FFD8}            # and those that look at the flags they are called with
SAVED = (EBX, ECX, EDX, ESI, EDI, EBP)


class Function:
    """v, its instructions, what it puts away at its beginning and gets back at every end."""

    def __init__(self, f, v):
        self.v = v
        seen, work = set(), [v]
        self.tails = set()              # other functions it goes on into
        while work:
            u = work.pop()
            while u not in seen and u in f.insns:
                if u != v and u in f.entries:
                    self.tails.add(u)
                    break
                seen.add(u)
                i = f.insns[u]
                n = f.next(i)
                if not n:
                    break
                work += n[1:]
                u = n[0]
        self.body = seen
        # push..., [mov ebp, esp], [sub esp, n]
        u, self.saves, self.frame, self.room = v, [], False, 0
        self.pro = []
        i = f.insns.get(u)
        while i and i.mn == "push" and i.ops[0][0] == "r" and i.ops[0][2] == 4 and i.ops[0][1] in SAVED and i.ops[0][1] not in self.saves:
            self.saves.append(i.ops[0][1])
            self.pro.append(u)
            u += i.size
            i = f.insns.get(u)
        if i and i.mn == "mov" and i.ops[0] == ("r", EBP, 4) and i.ops[1] == ("r", ESP, 4) and EBP in self.saves:
            self.frame = True
            self.pro.append(u)
            u += i.size
            i = f.insns.get(u)
            if i and i.mn == "sub" and i.ops[0] == ("r", ESP, 4) and i.ops[1][0] == "i":
                self.room = i.ops[1][1]
                self.pro.append(u)
                u += i.size
        self.after = u
        self.rets = [w for w in seen if f.insns[w].mn == "ret"]
        self.odd = [w for w in seen if f.insns[w].mn in ("retf", "iret") or f.insns[w].mn == "jmp" and f.insns[w].to is None and f.insns[w].table is None]
        # every end: [mov esp, ebp | leave], pop..., ret
        self.epi = {}                   # the instruction it begins with -> its instructions
        ok = bool(self.saves) and not self.odd and not self.tails and bool(self.rets) and not set(self.pro) & {t for w in seen for t in f.next(f.insns[w])[0 if f.insns[w].mn == "jmp" else 1:]}
        back = {}
        for w in seen:
            i = f.insns[w]
            if f.fall(i):
                back[w + i.size] = w
        for r in self.rets:
            seq, u = [r], r
            for x in self.saves:
                u = back.get(u)
                if u is None or f.insns[u].mn != "pop" or f.insns[u].ops[0] != ("r", x, 4):
                    ok = False
                    break
                seq.insert(0, u)
            if not ok:
                break
            if self.frame:
                u = back.get(u)
                if u is not None and f.insns[u].mn == "mov" and f.insns[u].ops[0] == ("r", ESP, 4) and f.insns[u].ops[1] == ("r", EBP, 4):
                    seq.insert(0, u)
            self.epi[seq[0]] = seq
        self.neat = ok
        if not ok:
            self.epi = {}


class Live:
    def __init__(self, f):
        self.f = f
        self.functions = {v: Function(f, v) for v in f.entries if v in f.insns}
        owner = defaultdict(set)
        for v, g in self.functions.items():
            for w in g.body:
                owner[w].add(v)
        self.owner = owner
        # the pushes and pops that only keep registers: they use nothing
        self.keep = set()
        for g in self.functions.values():
            if g.neat and all(owner[w] == {g.v} for w in g.body):
                self.keep |= {w for w in g.pro if f.insns[w].mn == "push"} | {w for s in g.epi.values() for w in s if f.insns[w].mn == "pop"}
            else:
                g.neat = False
        eff = {}
        for v, i in f.insns.items():
            u, k = effect(i)
            if v in self.keep:          # what is got back is what the caller had: see `must`
                u, k = SP4, SP4 | (k if i.mn == "pop" else 0)
            eff[v] = u, k
        self.eff = eff
        callers = defaultdict(list)         # function -> what follows its calls
        icalls = []
        for v, i in f.insns.items():
            if i.mn == "call":
                if i.to is not None:
                    callers[i.to].append(v + i.size)
                else:
                    icalls.append(v)
        self.callers, self.icalls = callers, icalls
        # which functions a ret can end: those whose body has it, and those that go on into such a one
        ends = defaultdict(set)
        for v, g in self.functions.items():
            for w in g.body:
                if f.insns[w].mn in ("ret", "retf", "iret") or f.insns[w].mn == "jmp" and f.insns[w].to is None and f.insns[w].table is None:
                    ends[w].add(v)
        tail = defaultdict(set)             # function -> those that go on into it
        for v, g in self.functions.items():
            for t in g.tails:
                tail[t].add(v)
        for w, s in ends.items():
            work = list(s)
            while work:
                for t in tail[work.pop()]:
                    if t not in s:
                        s.add(t)
                        work.append(t)
        pred = defaultdict(list)            # instruction -> those whose `out` depends on its `in`
        for v, i in f.insns.items():
            for n in f.next(i):
                pred[n].append(v)
            if i.mn == "call" or i.mn == "jmp" and i.to is None and i.table is None:
                for t in ([i.to] if i.to is not None else f.pointed):
                    pred[t].append(v)
        for w, s in ends.items():
            for g in s:
                for n in callers[g]:
                    pred[n].append(w)
                if g in f.pointed:
                    for c in icalls:
                        pred[c + f.insns[c].size].append(w)
        # What a call lets through: nothing is known of the callee's kills here, so what is needed after the call is
        # needed before it, too, unless every way through the callee writes it (must).
        must = self.must_write(eff)
        self.must = must
        inn = defaultdict(int)
        out = defaultdict(int)
        work = sorted(f.insns, reverse=True)
        inq = set(work)
        rets = {w: [n for g in s for n in callers[g]] + [c + f.insns[c].size for g in s if g in f.pointed for c in icalls] for w, s in ends.items()}
        rets = {w: sorted(set(n)) for w, n in rets.items()}
        outside = ALLREGS                   # a function called from outside: everything may count
        self.stacked = {}                   # a pushfd whose flags some popfd of its function brings back to be read: which
        while work or self.flags_stacked(out, inq, work):
            v = work.pop()
            inq.discard(v)
            i = f.insns[v]
            o = 0
            for n in f.next(i):
                o |= inn[n]
            if v in rets:
                for n in rets[v]:
                    o |= inn[n] & (~ARITH if not ends[v] & GIVES_FLAGS else ~0)
            u, k = eff[v]
            if i.mn == "jmp" and i.to is None and i.table is None:      # into a function, through a pointer
                for t in f.pointed:
                    o |= inn[t] & ~ARITH
            if i.mn == "call":
                if i.to is not None:
                    n = u | inn[i.to] & (~0 if i.to in TAKES_FLAGS else ~ARITH) | o & ~must.get(i.to, 0)
                else:                       # through a pointer: also the display driver, which looks at the stack
                    n = u | o
                    for t in f.pointed:
                        n |= inn[t] & ~ARITH
            else:
                n = u | o & ~k
            out[v] = o
            if n != inn[v]:
                inn[v] = n
                for w in pred[v]:
                    if w not in inq:
                        inq.add(w)
                        work.append(w)
        self.out, self.inn = dict(out), dict(inn)

    def flags_stacked(self, out, inq, work):
        """With all known but this: which flags each pushfd has to keep.  Is there something new to follow?"""
        f = self.f
        for g in self.functions.values():
            fl = 0
            for w in g.body:
                if f.insns[w].mn == "popfd":
                    fl |= out[w] & ARITH
            for w in g.body:
                if f.insns[w].mn == "pushfd" and fl & ~self.stacked.get(w, 0):
                    self.stacked[w] = self.stacked.get(w, 0) | fl
                    self.eff[w] = self.eff[w][0] | fl, self.eff[w][1]
                    if w not in inq:
                        inq.add(w)
                        work.append(w)
        return bool(work)

    def must_write(self, eff):
        """What each function writes on every way through it, seen from its caller."""
        f, res = self.f, {}
        fs = self.functions
        for v in fs:
            res[v] = ALLREGS | ARITH
        change = True
        while change:
            change = False
            for v, g in fs.items():
                # forward: the kills on all ways, by iteration over the body
                st = {v: 0}
                work = [v]
                end = None
                while work:
                    w = work.pop()
                    i = f.insns[w]
                    s = st[w] | eff[w][1]
                    if w in self.keep:
                        s = st[w]
                    if i.mn == "call":
                        s |= res.get(i.to, 0) if i.to is not None else 0
                    n = f.next(i)
                    if not n or i.mn == "jmp" and i.to is None and i.table is None:
                        end = s if end is None else end & s
                    for t in n:
                        if t != v and t in fs:
                            e = s | res[t]
                            end = e if end is None else end & e
                        elif t in g.body:
                            q = st.get(t)
                            r = s if q is None else q & s
                            if r != q:
                                st[t] = r
                                work.append(t)
                e = 0 if end is None else end
                e &= ~SP4
                if g.neat:
                    for r in g.saves:
                        e &= ~reg(r)
                if e != res[v]:
                    res[v] = e
                    change = True
        return res


def load():
    if CACHE.exists() and CACHE.stat().st_mtime > max(p.stat().st_mtime for p in (Path(__file__), Path(F.__file__), F.CACHE)):
        return pickle.loads(CACHE.read_bytes())
    sys.modules.setdefault("live", sys.modules[__name__])
    L = Live(F.load())
    CACHE.write_bytes(pickle.dumps(L))
    return L


if __name__ == "__main__":
    import live
    L = live.load()
    f = L.f
    neat = [g for g in L.functions.values() if g.neat]
    print(f"{len(L.functions)} functions, {len(neat)} put registers away in the usual way")
    print("not:", " ".join(f"{g.v:x}" for g in L.functions.values() if not g.neat and g.saves))
    # flags that are needed further on than the next instruction
    far = []
    for v, i in f.insns.items():
        if L.eff[v][1] & ARITH & L.out[v]:
            u = v + i.size
            n = f.insns.get(u)
            if n is None or not L.eff[u][0] & ARITH:
                far.append(v)
    print(len(far), "flags used later:")
    for v in far[:60]:
        print("  ", f.insns[v], ";", f.insns.get(v + f.insns[v].size))
