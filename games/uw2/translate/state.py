"""What is known before every instruction, and what is still needed after it.

Two data flows over the whole program, both crossing calls:

  forward   which segment DS, ES and SS hold, constants in registers, whether BP is
            a frame pointer, and what lies on the stack since the function began
  backward  which registers, segment bases and flags somebody still reads

Target artefact: no DOS counterpart.
"""
import collections

from capstone.x86 import X86_OP_IMM, X86_OP_MEM, X86_OP_REG

import asmunits
from flow import JCC, Flow
from image import NSEG

LOAD = 0x1010               # the segment the image is loaded at, as in translate/pc
DG = 0x6608 + LOAD

R16 = {"ax": 0, "cx": 1, "dx": 2, "bx": 3, "sp": 4, "bp": 5, "si": 6, "di": 7}
R8 = {"al": 0, "cl": 1, "dl": 2, "bl": 3, "ah": 4, "ch": 5, "dh": 6, "bh": 7}
R32 = {"eax": 0, "ecx": 1, "edx": 2, "ebx": 3, "esp": 4, "ebp": 5, "esi": 6, "edi": 7}
SREG = ("es", "cs", "ss", "ds", "fs", "gs")

# what liveness tracks: two halves of four registers, SI, DI, BP as a value, bases, flags
AL, CL, DL, BL, AH, CH, DH, BH = (1 << k for k in range(8))
SI_, DI_, BPV, ES_, DS_, FS_, GS_ = (1 << k for k in range(8, 15))
FC, FX, FZ, FS, FO, FP = (1 << k for k in range(15, 21))       # FX: carry an adc or rcl will add
FLAGS = FC | FX | FZ | FS | FO | FP
HI = {k: 1 << 26 + k for k in range(8)}                         # upper halves, for 386 code
HIGH = 0xFF << 26
ESV, DSV, FSV, GSV = (1 << k for k in range(22, 26))            # the segment's number, not its base
ALL = (1 << 34) - 1
W = {0: AL | AH, 1: CL | CH, 2: DL | DH, 3: BL | BH, 4: 0, 5: BPV, 6: SI_, 7: DI_}
B = {k: 1 << k for k in range(8)}
SEGBIT = {"es": ES_, "ds": DS_, "fs": FS_, "gs": GS_}
SEGVAL = {"es": ESV, "ds": DSV, "fs": FSV, "gs": GSV}

COND = {"ja": FC | FZ, "jae": FC, "jb": FC, "jbe": FC | FZ, "je": FZ, "jne": FZ, "jg": FZ | FS | FO, "jge": FS | FO,
        "jl": FS | FO, "jle": FZ | FS | FO, "jo": FO, "jno": FO, "js": FS, "jns": FS, "jp": FP, "jnp": FP}

UNDEF = None


class Op:
    """An operand: kind r16 r8 r32 sr imm mem."""
    __slots__ = ("kind", "n", "size", "seg", "base", "index", "scale", "disp", "defseg", "a32")

    def __init__(self, kind, n=0, size=2):
        self.kind, self.n, self.size = kind, n, size

    def regs(self):
        return [r for r in (self.base, self.index) if r]


def operands(i):
    out = []
    for o in i.operands:
        if o.type == X86_OP_REG:
            nm = i.reg_name(o.reg)
            if nm in R16:
                out.append(Op("r16", R16[nm], 2))
            elif nm in R8:
                out.append(Op("r8", R8[nm], 1))
            elif nm in R32:
                out.append(Op("r32", R32[nm], 4))
            else:
                out.append(Op("sr", nm, 2))
        elif o.type == X86_OP_IMM:
            out.append(Op("imm", o.imm, o.size))
        elif o.type == X86_OP_MEM:
            m = Op("mem", 0, o.size)
            m.base = i.reg_name(o.mem.base) if o.mem.base else None
            m.index = i.reg_name(o.mem.index) if o.mem.index else None
            m.scale = o.mem.scale
            m.disp = o.mem.disp
            m.a32 = i.addr_size == 4
            m.defseg = "ss" if m.base in ("bp", "ebp", "esp") else "ds"
            m.seg = i.reg_name(o.mem.segment) if o.mem.segment else m.defseg
            out.append(m)
    return out


class Ins:
    __slots__ = ("a", "size", "m", "ops", "b", "rep", "cs", "next", "segimm", "trap", "over")

    def __init__(self, i, flow):
        self.a, self.size, self.cs = i.address, i.size, i
        m = i.mnemonic
        self.rep = None
        if " " in m:
            self.rep, m = m.split(" ")
        b = self.b = bytes(i.bytes)
        self.over = {0x2E: "cs", 0x26: "es", 0x36: "ss", 0x64: "fs", 0x65: "gs"}.get(i.prefix[1], "ds")
        self.m = {"cwde": "cwde" if i.prefix[2] else "cbw", "cdq": "cdq" if i.prefix[2] else "cwd"}.get(m, m)
        if m == "cbw":
            self.m = "cbw"
        if m == "cwd":
            self.m = "cwd"
        self.ops = operands(i)
        self.next = i.address + i.size
        if self.a in asmunits.PATCHED:              # the program rewrites the operand: read it where it lies
            o = self.ops[1]
            q = Op("mem", 0, self.size - 1 - (b[0] == 0x66) if o.size != 1 else 1)
            q.base = q.index = None
            q.scale, q.a32, q.defseg, q.seg = 1, False, "ds", "cs"
            q.size = o.size if o.size != 4 or b[0] == 0x66 else 2
            q.disp = self.next - q.size - flow.unit[self.a].base
            self.ops[1] = q
        # an immediate or displacement the loader relocates is a segment
        self.segimm = None
        u = flow.unit[self.a]
        self.trap = m == "int" and self.ops[0].n == 2 and u.index in flow.HAND
        r = self.next - 2
        if u.overlay:
            if r in u.relocs:
                self.segimm = flow.im.info[flow.im.u16(r) // 8][0] + LOAD
        elif r in flow.im.relocs:
            self.segimm = flow.im.u16(r) + LOAD
        if self.segimm is not None and m not in ("mov", "push", "lcall", "ljmp"):   # cmp
            self.ops[-1].n, self.segimm = self.segimm, None


class St:
    """State before an instruction.  Values: ("c", n) known, ("t", name) one unknown value, or "?"."""
    __slots__ = ("ds", "es", "ss", "fs", "gs", "r", "bp", "stack", "frame", "df")

    def __init__(self):
        self.ds = self.es = self.ss = self.fs = self.gs = "?"
        self.r = {}
        self.bp = "?"           # "F" frame pointer, "V" a value
        self.stack = ()         # None: lost track
        self.frame = None
        self.df = 0

    def copy(self):
        s = St()
        s.ds, s.es, s.ss, s.fs, s.gs = self.ds, self.es, self.ss, self.fs, self.gs
        s.r = dict(self.r)
        s.bp, s.stack, s.frame, s.df = self.bp, self.stack, self.frame, self.df
        return s

    def key(self):
        return (self.ds, self.es, self.ss, self.fs, self.gs, tuple(sorted(self.r.items(), key=repr)), self.bp, self.stack, self.frame, self.df)


def meet(a, b, notes=None, at=0):
    s = St()
    for n in ("ds", "es", "ss", "fs", "gs", "bp", "df"):
        x, y = getattr(a, n), getattr(b, n)
        setattr(s, n, x if x == y else "?")
    s.r = {k: v for k, v in a.r.items() if b.r.get(k) == v}
    if a.stack is None or b.stack is None:
        s.stack = None
    elif len(a.stack) == len(b.stack):
        s.stack = tuple(x if x == y else "?" for x, y in zip(a.stack, b.stack))
    else:                       # the compiler forgets a pushed word now and then; `leave` puts it right
        n = min(len(a.stack), len(b.stack))
        s.stack = tuple(x if x == y else "?" for x, y in zip(a.stack[:n], b.stack[:n])) if a.frame and a.frame == b.frame and n >= a.frame else None
        if notes is not None:
            notes[at] = f"stack depth {len(a.stack)} or {len(b.stack)}"
    s.frame = a.frame if a.frame == b.frame else None
    return s


class Program:
    def __init__(self, native=(), flow=None, notes=None):
        self.f = f = flow or Flow()
        if not f.insns:
            f.seeds()
            f.run()
            f.gaps()
        self.native = dict(native)
        self.notes = notes if notes is not None else {}
        self.ins = {a: Ins(i, f) for a, i in f.insns.items()}
        self.im = f.im
        self.leaders()

    # ---- blocks ----------------------------------------------------------------
    def leaders(self):
        f = self.f
        lead = set(f.funcs) | {t for ts in f.tables.values() for t in ts} | set(asmunits.DROPS)
        dropped = {c: b for b, cs in asmunits.DROPS.items() for c in cs}
        for a, i in self.ins.items():
            if i.m in JCC or (i.m == "jmp" and i.ops[0].kind == "imm"):
                lead.add(self.target(i))
            if i.m in JCC or i.m in ("jmp", "ret", "retf", "iret", "ljmp") or a in asmunits.OVERFLOW or i.trap or a in dropped:
                lead.add(i.next)
        lead |= f.labels | set(asmunits.GOON)
        ends = collections.Counter(i.next for i in self.ins.values())
        lead |= {a for a, n in ends.items() if n > 1}   # two readings of the same bytes come together
        self.lead = {a for a in lead if a in self.ins}
        self.block = {}         # leader -> list of addresses
        self.blockof = {}
        for a in sorted(self.lead):
            b = []
            x = a
            while x in self.ins and (x == a or x not in self.lead):
                b.append(x)
                i = self.ins[x]
                if i.m in ("jmp", "ret", "retf", "iret", "ljmp") or i.m in JCC or x in asmunits.OVERFLOW or i.trap:
                    break
                x = i.next
            self.block[a] = b
            for x in b:
                self.blockof[x] = a
        self.succ = {}
        for a, b in self.block.items():
            i = self.ins[b[-1]]
            if i.m in JCC:
                s = [self.target(i), i.next]
            elif i.m == "jmp":
                s = [self.target(i)] if i.ops[0].kind == "imm" else list(f.tables.get(i.a, ()))
            elif i.m in ("ret", "retf", "iret") or i.trap:
                s = []
            elif i.m == "ljmp":
                c = f.calls.get(i.a, (0, None))[1]
                s = [c] if c else []
            else:
                s = [i.next] + [asmunits.OVERFLOW[i.a]] if i.a in asmunits.OVERFLOW else [i.next]
            self.succ[a] = [x for x in s if x in self.block]
        self.flow = dict(self.succ)
        self.left = {}          # block that ends with a call -> where that call may leave without coming back
        for a, b in self.block.items():
            if b[-1] in dropped:
                self.left[a] = dropped[b[-1]]
                self.succ[a] = self.succ[a] + [self.left[a]]
        self.pred = collections.defaultdict(list)
        for a, s in self.succ.items():
            for x in s:
                self.pred[x].append(a)
        # blocks of a function: everything reachable without calls
        self.body = {}
        for e in f.funcs:
            if e not in self.block:
                continue
            seen, w = {e}, [e]
            while w:
                for x in self.succ[w.pop()]:
                    if x not in seen:
                        seen.add(x)
                        w.append(x)
            self.body[e] = seen
        self.kind = {}          # entry -> "far", "near", "int"
        self.pops = {}
        for e, body in self.body.items():
            k = {self.ins[self.block[b][-1]].m for b in body} & {"ret", "retf", "iret"}
            self.kind[e] = {"ret": "near", "retf": "far", "iret": "int"}[k.pop()] if len(k) == 1 else "far" if "retf" in k else None
            for b in body:
                i = self.ins[self.block[b][-1]]
                if i.m in ("ret", "retf") and i.ops:
                    self.pops[e] = i.ops[0].n

    def target(self, i):
        return self.f.near(i.cs, self.f.unit[i.a])

    def callee(self, i):
        """Entry a call goes to, None for an indirect one."""
        k, t = self.f.calls.get(i.a, ("ind", None))
        return t

    def callees(self, i):
        """All a call may go to, [] when that is not known."""
        t = self.callee(i)
        return [t] if t is not None else self.f.icalls.get(i.a, [])

    def compiled(self, e):
        """True for functions that keep to the compiler's convention: DS and BP come back as they were."""
        u = self.f.unit.get(e)
        return u is not None and not self.byhand(e) and e not in ODD

    def byhand(self, e):
        """True for assembler functions with arguments in registers, whether translated or replaced.
        Of the small hand-written units, functions called from compiled code keep to the compiler's rules."""
        u = self.f.unit[e].index        # 0x333A: its outside caller is vga_keep, assembler as well
        if u not in SMALL_ASM:
            return u in self.f.HAND
        if self.outside is None:
            self.outside = {t for a, (k, t) in self.f.calls.items() if t is not None and self.f.unit[a].index not in SMALL_ASM + self.f.HAND}
        e = max(x for x in self.f.funcs if x <= e and self.f.unit[x].index == u)     # any instruction of it
        return e == 0x333A or e not in self.outside and bytes(self.im.data[e:e + 3]) != b"\x55\x8B\xEC"

    # ---- forward ---------------------------------------------------------------
    def stackof(self, e):
        """The stack segment an internal function of the drawing module or the engine runs on, or None."""
        u = self.f.unit[e].index
        return 0x372C + LOAD if u == 3 and self.kind.get(e) == "near" else 0x60D8 + LOAD if u == 4 else None

    def forward(self, roots):
        """roots: entry -> St.  Fills self.at with the state before each instruction.

        A segment register that comes in with different values is a token of its own from the
        start of the function; which ones do is found by going round until no new one turns up."""
        self.vary = set()
        self.other = {}         # functions called with another stack than stackof says
        while True:
            n = len(self.vary)
            self.round(roots)
            if len(self.vary) == n:
                return self.at

    def round(self, roots):
        self.broken = {}
        self.unbalanced, self.savesp, self.savess = {}, {}, {}
        self.entry = {}
        self.out = {}           # entry -> (ds, es, ss, fs, gs, bp) at its returns
        self.at = {}
        self.callers = collections.defaultdict(set)
        bs = {}
        work = collections.deque()
        self.retstate = {}
        inbody = collections.defaultdict(list)
        for e, body in self.body.items():
            for b in body:
                if self.ins[self.block[b][-1]].m in ("ret", "retf", "iret"):
                    inbody[b].append(e)

        def enter(e, s):
            if self.compiled(e):                # the compiler's convention, checked below
                s = St()
                s.ds = s.ss = ("c", DG)
                s.bp = "F"
                s.fs, s.gs = ("t", "efs"), ("t", "egs")
            if self.stackof(e):                 # the module's own stack, checked by lock.py
                s = s.copy()
                if s.ss != "?" and s.ss[0] == "c" and s.ss != ("c", self.stackof(e)):
                    self.other[e] = s.ss[1]
                s.ss = ("c", self.stackof(e))
                if self.f.unit[e].index == 3 and e not in asmunits.OTHER_DS:    # and its data
                    if s.ds != "?" and s.ds[0] == "c" and s.ds != s.ss:
                        self.notes[e] = f"called with ds {s.ds}"
                    s.ds = s.ss
            old = self.entry.get(e)
            n = s.copy() if old is None else meet(old, s)
            for k in ("ds", "es", "ss", "fs", "gs"):
                v = getattr(n, k)
                if v == "?" or v[0] != "c" or (e, k) in self.vary:
                    setattr(n, k, ("t", "e" + k))
                    self.vary.add((e, k))
            if old is None or n.key() != old.key():
                self.entry[e] = n
                push(e, n)

        def push(b, s):
            if b == asmunits.DISPATCH and s.stack:      # commands leave words on the stack for later ones
                s = s.copy()
                s.stack = ()
            old = bs.get(b)
            n = s if old is None else meet(old, s, self.notes, b)
            if old is None or n.key() != old.key():
                bs[b] = n
                if b not in queued:
                    queued.add(b)
                    work.append(b)

        queued = set()
        for e, s in roots.items():
            if e in self.block:
                enter(e, s)
        while work:
            b = work.popleft()
            queued.discard(b)
            s = bs[b].copy()
            dead = False
            for a in self.block[b]:
                if self.f.unit[a].index == 4 and not 0xC461 < a <= 0xC474:      # between them the drawing module's stack
                    s.ss = ("c", self.stackof(a))
                self.at[a] = s.copy()
                i = self.ins[a]
                if i.m in ("call", "lcall"):
                    ts = [t for t in self.callees(i) if t in self.block and t not in self.native]
                    if ts:
                        o = None
                        for t in ts:
                            c = St()
                            c.ds, c.es, c.ss, c.fs, c.gs, c.bp, c.df = s.ds, s.es, s.ss, s.fs, s.gs, s.bp, s.df
                            c.r = {k: ("up",) + v[1:] if v[0] == "sp" else v for k, v in s.r.items()} if self.byhand(t) and self.byhand(a) else {}
                            self.callers[t].add(b)
                            enter(t, c)
                            if self.compiled(t) or self.compiled(a) and self.byhand(t):
                                q = (("c", DG), "?", ("c", DG), ("t", "efs"), ("t", "egs"), s.bp)
                                if s.ds != ("c", DG):
                                    self.notes[a] = f"compiled function {t:x} called with ds {s.ds}"
                                if self.byhand(a):
                                    q = q[:2] + (("t", "ess"),) + q[3:]
                            else:
                                q = self.out.get(t)
                            if q is not None:   # what comes back: together over all it may go to
                                o = q if o is None else tuple(x if x == y else "?" for x, y in zip(o, q))
                        if o is None:
                            dead = True         # nothing known to come back yet
                            break
                        s = self.after_call(i, s, ts[0], o)
                    else:
                        s = self.after_call(i, s, self.callee(i), None)
                else:
                    s = self.step(i, s)
            if dead:
                continue
            last = self.ins[self.block[b][-1]]
            if last.m in ("ret", "retf", "iret"):
                o = (s.ds, s.es, s.ss, s.fs, s.gs, s.bp)
                if self.compiled(inbody[b][0]):
                    if s.ds != ("c", DG) or s.bp != "F" or s.stack != ():
                        self.broken[self.block[b][-1]] = (inbody[b][0], s.ds, s.bp, s.stack)
                    else:
                        self.broken.pop(self.block[b][-1], None)
                self.retstate[b] = o
                for e in inbody[b]:
                    rs = [self.retstate[x] for x in self.body[e] if x in self.retstate and self.ins[self.block[x][-1]].m in ("ret", "retf", "iret")]
                    n = tuple(v[0] if all(x == v[0] for x in v) else "?" for v in zip(*rs))
                    if self.out.get(e) != n:
                        self.out[e] = n
                        for c in self.callers[e]:
                            if c not in queued:
                                queued.add(c)
                                work.append(c)
                continue
            for x in self.flow[b]:
                push(x, s)
        return self.at

    def after_call(self, i, s, t, o):
        s = s.copy()
        if o is not None:
            for k, v in zip(("ds", "es", "ss", "fs", "gs"), o):
                if v != ("t", "e" + k) and not (k == "ss" and v == "?"):
                    setattr(s, k, v if v == "?" or v[0] == "c" else "?")
            if o[5] != s.bp:
                s.bp = o[5]
        else:
            s.es = "?"
        s.r = {k: v for k, v in s.r.items() if isinstance(k, tuple)}
        n = self.pops.get(t, 0) // 2 if t is not None else 0
        far = t is not None and self.kind.get(t) == "far" and i.m == "call"
        if s.stack is not None:
            st = s.stack
            if far and st and st[-1] == "cs":
                st = st[:-1]
            s.stack = st[:len(st) - n] if n <= len(st) else None
        return s

    def value(self, i, o, s):
        """What is known of an operand's value."""
        if o.kind == "imm":
            return ("c", i.segimm if i.segimm is not None else o.n & 0xFFFF)
        if o.kind == "r16":
            return s.r.get(o.n, "?")
        if o.kind == "sr":
            if o.n == "cs":
                return ("c", self.f.unit[i.a].seg + LOAD)
            return getattr(s, o.n)
        k = self.cell(i, o, s) if s is not None else None
        if k in KNOWN:
            return KNOWN[k]
        if k is not None and ("ss",) + k in s.r:
            return s.r[("ss",) + k]
        if o.kind == "mem" and o.seg == "cs" and not o.regs():
            return KNOWN_CS.get((self.f.unit[i.a].index, o.disp & 0xFFFF), "?")
        return "?"

    def cell(self, i, o, s):
        """(segment, offset) of a word with a fixed place, else None."""
        if o.kind != "mem" or o.regs():
            return None
        c = ("c", self.f.unit[i.a].seg + LOAD) if o.seg == "cs" else getattr(s, o.seg)
        return (c[1], o.disp & 0xFFFF) if c != "?" and c[0] == "c" else None

    def step(self, i, s):
        s = s.copy()
        m, ops = i.m, i.ops

        def setr(o, v="?"):
            if o.kind == "r16":
                s.r.pop(o.n, None)
                if v != "?" and v[0] in ("c", "ss", "sp", "up"):
                    s.r[o.n] = v
                if o.n == 5:
                    s.bp = "V"
            elif o.kind == "r8":
                s.r.pop(o.n & 3, None)
            elif o.kind == "r32":
                s.r.pop(o.n, None)
            elif o.kind == "sr":
                setattr(s, o.n, v)

        def pushv(v):
            if s.stack is not None:
                s.stack += (v,)

        if m == "mov":
            d, x = ops
            hand = self.f.unit[i.a].index in self.f.HAND
            if d.kind == "r16" and d.n == 5 and x.kind == "r16" and x.n == 4:
                s.bp = "F"
                s.frame = len(s.stack) if s.stack is not None else None
            elif d.kind == "r16" and d.n == 4:
                if x.kind == "r16" and x.n == 5 and s.bp == "F":
                    s.stack = s.stack[:s.frame] if s.stack is not None and s.frame is not None else None
                else:
                    v = s.r.get(("sp",) + self.cell(i, x, s)) if self.cell(i, x, s) else s.r.get(x.n) if x.kind == "r16" else None
                    if v is not None and v[0] in ("sp", "up"):      # a stack pointer put away before
                        if v[0] == "up" or v[1] != s.stack:
                            self.unbalanced[i.a] = v[2], v[1], s.stack
                        else:
                            self.unbalanced.pop(i.a, None)
                        s.stack = v[1]
                    elif i.a in asmunits.JUMP.values():
                        s.stack = ("?", "?")
                # other loads of SP change stacks; ours stays (see emit.py)
            elif hand and (x.kind == "r16" and x.n == 4 or d.kind == "mem" and x.kind == "r16" and s.r.get(x.n, "?")[0] == "sp"):
                if d.kind == "r16":
                    setr(d, ("sp", s.stack, None))
                elif self.cell(i, d, s):
                    s.r[("sp",) + self.cell(i, d, s)] = "sp", s.stack, self.cell(i, d, s)
                    self.savesp[i.a] = self.cell(i, d, s)
                else:
                    setr(d)
                    self.notes[i.a] = "sp as a value"
            elif hand and (x.kind == "sr" and x.n == "ss" and d.kind != "sr" or d.kind == "mem" and x.kind == "r16" and s.r.get(x.n, "?")[0] == "ss"):
                v = ("ss", s.ss) if x.kind == "sr" else s.r[x.n]        # SS is put away, perhaps by way of a register
                if d.kind == "mem":
                    if self.cell(i, d, s):
                        s.r[("ss",) + self.cell(i, d, s)] = v
                    self.savess[i.a] = self.cell(i, d, s)
                else:
                    setr(d, v)
            else:
                v = self.value(i, x, s)
                if x.kind == "mem" and v == "?" and self.cell(i, x, s) and ("sp",) + self.cell(i, x, s) in s.r:
                    v = s.r[("sp",) + self.cell(i, x, s)]
                if d.kind == "sr" and v != "?" and v[0] == "ss":
                    v = v[1]
                if d.kind == "sr" and d.n == "ss" and v == "?":
                    v = ("c", self.stackof(i.a) or DG)      # the saved stack of the caller comes back
                    self.notes[i.a] = "ss from an unknown place"
                setr(d, v)
        elif m in ("les", "lds", "lss", "lfs", "lgs"):
            setr(ops[0])
            setattr(s, m[1:], "?")
        elif m == "push":
            o = ops[0]
            if o.kind == "r16" and o.n == 5:
                n = self.ins.get(i.next)        # the start of a frame, or a value put away
                pushv(("bp", s.bp, s.frame, n is not None and n.m == "mov" and n.ops[0].kind == n.ops[1].kind == "r16" and (n.ops[0].n, n.ops[1].n) == (5, 4)))
            elif o.kind == "sr" and o.n == "cs":
                pushv("cs")
            elif o.size == 4 and o.kind != "imm":
                pushv("?")
                pushv("?")
            else:
                pushv(self.value(i, o, s))
        elif m == "pop":
            v = "?"
            if s.stack:
                v = s.stack[-1]
                s.stack = s.stack[:-1]
            elif s.stack is not None and self.f.unit[i.a].index not in self.f.HAND:
                s.stack = None
                self.notes[i.a] = "pops more than it pushed"
            o = ops[0]
            if o.kind == "r16" and o.n == 5:
                if isinstance(v, tuple) and v[0] == "bp":
                    s.bp, s.frame = v[1], v[2]
                else:
                    s.bp = "V"
            else:
                if o.size == 4:
                    s.stack = s.stack[:-1] if s.stack else None
                setr(o, ("c", self.f.unit[i.a].seg + LOAD) if v == "cs" else v if isinstance(v, tuple) and v[0] == "c" else "?")
        elif m == "leave":
            if s.stack is not None and s.frame:
                v = s.stack[s.frame - 1]
                s.stack = s.stack[:s.frame - 1]
                if isinstance(v, tuple) and v[0] == "bp":
                    s.bp, s.frame = v[1], v[2]
                else:
                    self.notes[i.a] = "leave without a saved bp"
            else:
                self.notes[i.a] = "leave with an unknown stack"
        elif i.a in asmunits.DROPWORD:
            s.stack = ()
        elif m in ("add", "sub") and ops[0].kind == "r16" and ops[0].n == 4 and ops[1].kind == "imm":
            v = ops[1].n & 0xFFFF
            v = v - 65536 if v >= 32768 else v
            n = (v if m == "add" else -v) // 2
            if s.stack is not None:
                s.stack = s.stack[:len(s.stack) - n] if 0 <= n <= len(s.stack) else s.stack + ("local",) * -n if n < 0 else None
        elif m in ("inc", "dec") and ops[0].kind == "r16" and ops[0].n == 4:
            if s.stack is not None:             # two of them take a word off
                if m == "inc":
                    if s.stack and s.stack[-1] == "half":
                        s.stack = s.stack[:-1]
                    elif s.stack:
                        s.stack = s.stack[:-1] + ("half",)
                else:
                    s.stack = s.stack[:-1] + ("local",) if s.stack and s.stack[-1] == "halfl" else s.stack + ("halfl",)
        elif m == "pushf":
            pushv("flags")
        elif m == "popf":
            if s.stack:
                s.stack = s.stack[:-1]
        elif m in ("pushal", "pushaw"):
            for k in range(8):
                pushv("?")
        elif m in ("popal", "popaw"):
            s.stack = s.stack[:-8] if s.stack is not None and len(s.stack) >= 8 else None
            s.r = {}
        elif m == "cld":
            s.df = 0
        elif m == "std":
            s.df = 1
        elif m == "xor" and ops[0].kind == "r16" and ops[1].kind == "r16" and ops[0].n == ops[1].n:
            setr(ops[0], ("c", 0))
        elif m == "xchg":
            for o in ops:
                setr(o)
        elif m in ("mul", "imul", "div", "idiv") and len(ops) == 1:
            s.r.pop(0, None)
            if ops[0].size != 1:
                s.r.pop(2, None)
        elif m in ("cbw", "cwde", "aam", "aad", "daa", "das", "aaa", "aas", "lahf", "xlatb"):
            s.r.pop(0, None)
        elif m in ("cwd", "cdq"):
            s.r.pop(2, None)
        elif m in ("int",):
            s.r = {}
            if ops[0].n in (0x21,):
                s.es = "?"
        elif m in ("movsb", "movsw", "movsd", "stosb", "stosw", "stosd", "lodsb", "lodsw", "lodsd", "scasb", "scasw", "cmpsb", "cmpsw", "outsb", "insb"):
            for r in (0, 1, 6, 7):
                s.r.pop(r, None)
        elif m in ("loop", "loope", "loopne"):
            s.r.pop(1, None)
        elif m in ("cmp", "test", "cli", "sti", "nop", "out", "ret", "retf", "iret", "jmp", "ljmp", "clc", "stc", "cmc", "sahf") or m in JCC:
            pass
        elif ops:
            setr(ops[0])
        return s

    # ---- backward --------------------------------------------------------------
    def effects(self, i, s):
        """(read, surely written) as liveness bits; `s` the state before."""
        m, ops = i.m, i.ops
        use = d = 0

        def segneed(name, o=None):
            if name == "cs":
                return 0
            v = getattr(s, name)
            if v != "?" and v[0] == "c":
                return 0
            return SEGBIT.get(name, 0)

        def addr(o):
            u = segneed(o.seg)
            for r in o.regs():
                n = R16.get(r, R32.get(r))
                u |= W[n] if not (n == 5 and s.bp == "F") else 0
                if r in R32:
                    u |= HI[n]
            return u

        def rd(o):
            if o.kind == "r16":
                return W[o.n] if not (o.n == 5 and s.bp == "F") else 0
            if o.kind == "r8":
                return B[o.n]
            if o.kind == "r32":
                return W[o.n] | HI[o.n]
            if o.kind == "sr":
                return SEGVAL.get(o.n, 0) if segneed(o.n) else 0
            if o.kind == "mem":
                return addr(o)
            return 0

        def wr(o):
            """(read for the address, written)"""
            if o.kind == "r16":
                return 0, W[o.n]
            if o.kind == "r8":
                return 0, B[o.n]
            if o.kind == "r32":
                return 0, W[o.n] | HI[o.n]
            if o.kind == "sr":
                return 0, SEGBIT.get(o.n, 0) | SEGVAL.get(o.n, 0)
            if o.kind == "mem":
                return addr(o), 0
            return 0, 0

        allf = FC | FX | FZ | FS | FO | FP
        if m == "mov":
            a, w = wr(ops[0])
            use, d = rd(ops[1]) | a, w
            if ops[0].kind == "sr" and ops[0].n == "ss" or ops[0].kind == "r16" and ops[0].n == 4 or i.a in self.savess or i.a in self.savesp:
                use = 0                     # one stack is enough here: nothing is loaded or put away
            if ops[0].kind == "sr" and self.value(i, ops[1], s) != "?" and self.value(i, ops[1], s)[0] == "c":
                use = a
        elif m in ("add", "sub", "and", "or", "xor", "cmp", "test", "adc", "sbb"):
            zero = m in ("xor", "sub") and ops[0].kind != "mem" and ops[1].kind == ops[0].kind and ops[0].n == ops[1].n
            use = 0 if zero else rd(ops[0]) | rd(ops[1])
            if m in ("adc", "sbb"):
                use |= FX
            if m not in ("cmp", "test"):
                d = wr(ops[0])[1]
            d |= allf
        elif m in ("inc", "dec"):
            use, d = rd(ops[0]), wr(ops[0])[1] | FZ | FS | FO | FP
        elif m == "neg":
            use, d = rd(ops[0]), wr(ops[0])[1] | allf
        elif m == "not":
            use, d = rd(ops[0]), wr(ops[0])[1]
        elif m in ("shl", "sal", "shr", "sar"):
            use, d = rd(ops[0]) | rd(ops[1]), wr(ops[0])[1] | allf
        elif m in ("rol", "ror"):
            use, d = rd(ops[0]) | rd(ops[1]), wr(ops[0])[1] | FC | FX | FO
        elif m in ("rcl", "rcr"):
            use, d = rd(ops[0]) | rd(ops[1]) | FX, wr(ops[0])[1] | FC | FX | FO
        elif m in ("shld", "shrd"):
            use, d = rd(ops[0]) | rd(ops[1]) | rd(ops[2]), wr(ops[0])[1] | allf
        elif m == "lea":
            for r in ops[1].regs():
                n = R16.get(r, R32.get(r))
                use |= (W[n] | (HI[n] if r in R32 else 0)) if not (n == 5 and s.bp == "F") else 0
            d = wr(ops[0])[1]
        elif m in ("les", "lds", "lfs", "lgs", "lss"):
            use = addr(ops[1])
            d = wr(ops[0])[1] | SEGBIT.get(m[1:], 0) | SEGVAL.get(m[1:], 0)
        elif m == "push":
            use = rd(ops[0]) if ops[0].kind != "sr" or ops[0].n != "cs" else 0
        elif m == "pop":
            a, d = wr(ops[0])
            use = a
        elif m == "xchg":
            a, w = wr(ops[0])
            a2, w2 = wr(ops[1])
            use, d = rd(ops[0]) | rd(ops[1]) | a | a2, w | w2
        elif m in ("mul", "imul") and len(ops) == 1:
            use = rd(ops[0]) | (AL if ops[0].size == 1 else W[0] | (HI[0] if ops[0].size == 4 else 0))
            d = W[0] | (0 if ops[0].size == 1 else W[2]) | (HI[0] | HI[2] if ops[0].size == 4 else 0) | allf
        elif m == "imul":
            use = rd(ops[1]) | (rd(ops[0]) if len(ops) == 2 else 0)
            d = wr(ops[0])[1] | allf
        elif m in ("div", "idiv"):
            use = rd(ops[0]) | W[0] | (0 if ops[0].size == 1 else W[2]) | (HI[0] | HI[2] if ops[0].size == 4 else 0)
            d = W[0] | (0 if ops[0].size == 1 else W[2]) | (HI[0] | HI[2] if ops[0].size == 4 else 0) | allf
        elif m == "cbw":
            use, d = AL, AH
        elif m == "cwde":
            use, d = W[0], HI[0]
        elif m in ("cwd", "cdq"):
            use, d = W[0] | (HI[0] if m == "cdq" else 0), W[2] | (HI[2] if m == "cdq" else 0)
        elif m in JCC:
            use = COND.get(m, 0)
            if m in ("loop", "loope", "loopne", "jcxz"):
                use, d = W[1], 0
                if m in ("loope", "loopne"):
                    use |= FZ
        elif m in ("clc", "stc"):
            d = FC | FX
        elif m == "cmc":
            use, d = FC, FC | FX
        elif m == "pushf":
            use = FC | FZ | FS | FO if self.f.unit[i.a].index != NSEG or i.a in asmunits.FLAGWORDS else 0
        elif m == "popf":
            d = allf
        elif m == "lahf":
            use, d = FC | FZ | FS, AH
        elif m == "sahf":
            use, d = AH, FC | FX | FZ | FS | FP
        elif m == "xlatb":
            use, d = AL | W[3] | segneed(i.over), AL
        elif m in ("daa", "das", "aaa", "aas"):
            use, d = W[0] | FC | FX, AL | allf
        elif m == "aam":
            use, d = AL, W[0] | allf
        elif m == "aad":
            use, d = W[0], W[0] | allf
        elif m in STR:
            src = next((o.seg for o in ops if o.kind == "mem" and o.regs() and o.regs()[0] in ("si", "esi")), "ds")
            u, w = STR[m]
            use, d = u, w
            if u & SI_:
                use |= segneed(src) | (DSV if i.a in asmunits.PAGED else 0)
            if u & DI_:
                use |= segneed("es")
            if i.rep:
                use |= W[1]
                d |= W[1]
                if m[:4] in ("cmps", "scas"):
                    self.keeping.add(i.a)   # with a count of 0 the flags stay as they were
        elif m in ("in",):
            use, d = (W[2] if ops[1].kind != "imm" else 0), wr(ops[0])[1]
        elif m == "out":
            use = (W[2] if ops[0].kind != "imm" else 0) | rd(ops[1])
        elif m == "int":
            use = W[0] | W[1] | W[2] | W[3] | SI_ | DI_ | (DSV if segneed("ds") else 0) | (ESV if segneed("es") else 0)
            d = FC | FX | FZ | FS | FO | FP
            if ops[0].n == 0x21:
                d |= 0
        elif m in ("ret", "retf", "iret", "jmp", "ljmp"):
            if m in ("jmp", "ljmp") and ops[0].kind != "imm":
                use = rd(ops[0])
        elif m in ("leave", "nop", "cli", "sti", "cld", "std", "int3"):
            pass
        elif m in ("pushal", "pushaw"):
            use = W[0] | W[1] | W[2] | W[3] | SI_ | DI_ | BPV
        elif m in ("popal", "popaw"):
            d = W[0] | W[1] | W[2] | W[3] | SI_ | DI_ | BPV
        elif m in ("movzx", "movsx"):
            use, d = rd(ops[1]), wr(ops[0])[1]
        elif m.startswith("set"):
            use, d = COND["j" + m[3:]] | wr(ops[0])[0], wr(ops[0])[1]
        elif m in ("bt", "bts", "btr", "btc", "bsf", "bsr"):
            use, d = rd(ops[0]) | rd(ops[1]), FC | FX if m[0:2] == "bt" else FZ | wr(ops[0])[1]
        else:
            self.notes[i.a] = f"effects of {m} unknown"
            use = ALL
        if i.a in SMC_USES:
            pass
        if i.a in asmunits.READS_DS:        # the hand-written loop in front of it
            use, d = use | DSV, d & ~DSV
        return use, d

    def backward(self, exits, indirect_use=0):
        """exits: entry -> what its caller outside the program reads.  Fills self.live (after each instruction)."""
        ins, at, nat = self.ins, self.at, self.native
        blocks = [b for b in self.block if b in at]
        eff = {}
        self.keeping = set()
        for b in blocks:
            for a in self.block[b]:
                if a in at and ins[a].m not in ("call", "lcall"):
                    eff[a] = self.effects(ins[a], at[a])
        funcs = [e for e in self.body if e in at]
        ends = ("ret", "retf", "iret")
        # surely written, forward over each body, until calls settle
        MUST = {e: ALL for e in funcs}
        gen = {}
        callsin = collections.defaultdict(set)
        for b in blocks:
            for a in self.block[b]:
                if ins[a].m in ("call", "lcall"):
                    callsin[b].update(self.callees(ins[a]) or [None])
        using = collections.defaultdict(set)
        for e in funcs:
            for b in self.body[e]:
                for t in callsin.get(b, ()):
                    using[t].add(e)

        def out_of(b, v, less=0):
            for a in self.block[b][:-1] if less else self.block[b]:
                if a not in at:
                    return ALL
                if ins[a].m in ("call", "lcall"):
                    w = ALL if self.callees(ins[a]) else 0
                    for t in self.callees(ins[a]):
                        w &= nat[t][1] if t in nat else MUST.get(t, 0)
                    v |= w
                else:
                    v |= eff[a][1] & ~FLAGS if a in self.keeping else eff[a][1]
            return v

        work, queued = collections.deque(funcs), set(funcs)
        while work:
            e = work.popleft()
            queued.discard(e)
            inn = {e: 0}
            w = [e]
            res = ALL
            while w:
                b = w.pop()
                if b not in at:
                    continue
                v = out_of(b, inn[b])
                if ins[self.block[b][-1]].m in ends:
                    gen[b] = v
                for x in self.succ[b]:
                    n = inn.get(x, ALL) & (out_of(b, inn[b], 1) if x == self.left.get(b) else v)
                    if x not in inn or n != inn[x]:
                        inn[x] = n
                        w.append(x)
            for b in inn:
                if b in at and ins[self.block[b][-1]].m in ends:
                    res &= out_of(b, inn[b])
            if res != MUST[e]:
                MUST[e] = res
                for x in using[e]:
                    if x not in queued:
                        queued.add(x)
                        work.append(x)
        owners = collections.defaultdict(list)
        for e in funcs:
            for b in self.body[e]:
                if b in at and ins[self.block[b][-1]].m in ends:
                    owners[b].append(e)
        USE = {e: 0 for e in funcs}
        OUT = {e: 0 for e in funcs}
        self.indout = 0

        def before_call(i, v, s):
            ts = self.callees(i)
            ind = 0
            if self.callee(i) is None and i.ops:
                o = i.ops[0]
                ind = self.effects_addr(o, s) if o.kind == "mem" else W[o.n] if o.kind == "r16" else 0
            if not ts:
                u, w = indirect_use, W[0] | W[1] | W[2] | W[3] | FLAGS | ES_ | ESV
            else:
                u, w = 0, ALL
                for t in ts:
                    a, b = nat[t] if t in nat else (USE.get(t, 0), MUST.get(t, 0))
                    u, w = u | a, w & b
            for k, bit in SEGBIT.items():           # a known base is loaded for the callee at the call
                x = getattr(s, k)
                if x != "?" and x[0] == "c":
                    u &= ~(bit | SEGVAL[k])
            return u | (v & ~w) | ind

        def through(b, v, sites=None):
            for a in reversed(self.block[b]):
                if a not in at:
                    continue
                if sites is not None:
                    sites(a, v)
                if ins[a].m in ("call", "lcall"):
                    v = before_call(ins[a], v, at[a])
                else:
                    u, d = eff[a]
                    v = u | (v & ~(d & ~FLAGS if a in self.keeping else d))
            return v

        def solve(phase, sites=None):
            livein = {b: 0 for b in blocks}
            callb = collections.defaultdict(set)
            for b in blocks:
                for t in callsin.get(b, ()):
                    callb[t].add(b)
            q = collections.deque(sorted(blocks, reverse=True))
            inq = set(q)

            def again(b):
                if b not in inq and b in livein:
                    inq.add(b)
                    q.append(b)

            while q:
                b = q.popleft()
                inq.discard(b)
                last = ins[self.block[b][-1]]
                v = 0
                if last.m in ends:
                    if phase == 2:
                        for e in owners[b]:
                            v |= OUT[e]
                else:
                    for x in self.succ[b]:
                        v |= livein.get(x, 0)
                    if last.m in ("jmp", "ljmp") and not self.succ[b]:
                        v |= OUTJ

                def note(a, live):
                    if phase == 2 and ins[a].m in ("call", "lcall"):
                        ts = self.callees(ins[a]) or list(self.indirect)
                        for t in ts:
                            if t in OUT and live & ~OUT[t]:
                                OUT[t] |= live
                                for x in self.body[t]:
                                    if x in at and ins[self.block[x][-1]].m in ends:
                                        again(x)

                v = through(b, v, note)
                if v & ~livein[b]:
                    livein[b] |= v
                    for x in self.pred[b]:
                        again(x)
                    if phase == 1 and b in USE and livein[b] & ~USE[b]:
                        USE[b] |= livein[b]
                        for x in callb.get(b, ()):
                            again(x)
            return livein

        solve(1)
        for e, v in exits.items():
            if e in OUT:
                OUT[e] |= v
        livein = solve(2)
        self.livein, self.OUT, self.USE, self.MUST, self.eff = livein, OUT, USE, MUST, eff
        self.live = live = {}
        for b in blocks:
            last = ins[self.block[b][-1]]
            v = 0
            if last.m in ends:
                for e in owners[b]:
                    v |= OUT[e]
            else:
                for x in self.succ[b]:
                    v |= livein.get(x, 0)
                if last.m in ("jmp", "ljmp") and not self.succ[b]:
                    v |= OUTJ
            through(b, v, live.__setitem__)

    def live_at(self, b):
        return self.livein.get(b, ALL)

    indout = 0
    indirect = ()
    keeping = set()
    outside = None

    def effects_addr(self, o, s):
        u = 0
        if o.seg != "cs":
            v = getattr(s, o.seg)
            if v == "?" or v[0] != "c":
                u |= SEGBIT.get(o.seg, 0)
        for r in o.regs():
            x = R16.get(r, R32.get(r))
            u |= W[x] if not (x == 5 and s.bp == "F") else 0
        return u


SMALL_ASM = (0, 1, 2)      # sprites' cache, off-screen areas: arguments in registers, any DS
# library helpers (far heap) that come back with another DS
ODD = {0x146AE, 0x1471F, 0x14748, 0x147A7, 0x14808, 0x14841, 0x1464C}
OUTJ = 0
# words of the drawing module's data that never change: (segment, offset) -> value
_G = 0x372C + LOAD
KNOWN = {(_G, 0x3DFC): ("c", 0xA000), (_G, 0x0958): ("c", 0x3D14 + LOAD), (_G, 0x0B0C): ("c", _G),
         (_G, 0x558C): ("c", _G)}
SMC_USES = {}
KNOWN_CS = {(6, 0x245): ("c", DG), (6, 0x3126): ("c", DG)}     # DGROUP, kept in the code segment
STR = {
    "movsb": (SI_ | DI_, SI_ | DI_), "movsw": (SI_ | DI_, SI_ | DI_), "movsd": (SI_ | DI_, SI_ | DI_),
    "stosb": (AL | DI_, DI_), "stosw": (W[0] | DI_, DI_), "stosd": (W[0] | HI[0] | DI_, DI_),
    "lodsb": (SI_, AL | SI_), "lodsw": (SI_, W[0] | SI_), "lodsd": (SI_, W[0] | HI[0] | SI_),
    "scasb": (AL | DI_, DI_ | FLAGS), "scasw": (W[0] | DI_, DI_ | FLAGS),
    "cmpsb": (SI_ | DI_, SI_ | DI_ | FLAGS), "cmpsw": (SI_ | DI_, SI_ | DI_ | FLAGS),
    "outsb": (SI_ | W[2], SI_), "insb": (DI_ | W[2], DI_),
}
