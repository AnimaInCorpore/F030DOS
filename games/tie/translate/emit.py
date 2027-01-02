"""Z_TIE__.EXE's code as MC68030 source, instruction by instruction.

Memory is reversed: the PC's byte at linear address L is the byte at host address TOP-1-L.
A word or long then has the 68030's byte order at TOP-2-L or TOP-4-L, so no access swaps
bytes, and pointers, structures and overlapping copies stay as they are on the PC.

    d0 eax  d1 ebx  d2 ecx  d3 edx  d4 esi  d5 edi  d6 ebp     d7 a0-a3 free everywhere
    a5 TOP  a4 TOP-ANCHOR, so that d16(a4) reaches the busiest 64 KB of the data
    a6 TOP-esp: the program's stack grows upwards here; a7 the 68030's own with the return
       addresses.  Where DOS has a return address there is a hole of four bytes.

Every function begins with a6 still in front of that hole.  `pend` is what a6 lacks: pushes,
pops and `sub esp` only change it, and it is made good before a call or a branch.
Target artefact: no DOS counterpart.  What it writes is derived from the player's program
and is never committed.
"""
import collections
import re

from capstone.x86 import X86_OP_IMM, X86_OP_MEM, X86_OP_REG

import drivers
import flow
import times
from pcrun import SHIFT

R68 = {"eax": "d0", "ebx": "d1", "ecx": "d2", "edx": "d3", "esi": "d4", "edi": "d5", "ebp": "d6"}
PART = {}
for r in "abcd":
    PART |= {f"e{r}x": (f"e{r}x", 4, 0), f"{r}x": (f"e{r}x", 2, 0), f"{r}l": (f"e{r}x", 1, 0), f"{r}h": (f"e{r}x", 1, 8)}
for r in ("si", "di", "bp", "sp"):
    PART |= {f"e{r}": (f"e{r}", 4, 0), r: (f"e{r}", 2, 0)}
SZ = {1: "b", 2: "w", 4: "l"}
SEGV = {"cs": 0x160, "ds": 0x168, "es": 0x168, "fs": 0, "gs": 0x20, "ss": 0x168}    # flat, and only ever passed around
SEGS = set(SEGV)
M32 = 0xFFFFFFFF
CC = {"e": ("eq", "Z"), "ne": ("ne", "Z"), "b": ("cs", "C"), "ae": ("cc", "C"), "be": ("ls", "CZ"), "a": ("hi", "CZ"), "s": ("mi", "S"), "ns": ("pl", "S"),
      "l": ("lt", "SO"), "ge": ("ge", "SO"), "le": ("le", "SOZ"), "g": ("gt", "SOZ"), "o": ("vs", "O"), "no": ("vc", "O")}
ALL = frozenset("CZSO")
# Never moved to where their flags are read, and nothing is moved across them: they act outside the
# registers and memory that effects() sees.
FIXED = ("call", "int", "in", "out", "cli", "sti", "cld", "std", "pushfd", "popfd")
KEEP = ("lea", "movea", "adda", "suba", "movem", "exg", "pea", "bsr", "jsr", "jmp", "bra", "rts", "nop", "dc.", "illegal", "trap", ";")
LOGIC = {"and", "or", "xor", "test"}
STRING = {"movsb", "movsw", "movsd", "stosb", "stosw", "stosd", "lodsb", "lodsw", "lodsd", "scasb", "scasw", "scasd", "cmpsb", "cmpsw", "cmpsd"}
ANCHOR = 0xEA000 + SHIFT                        # set from a profile: see build.py


FLAGS = {0xB3739: "Z"}                          # functions whose flags the caller looks at
TAKES = {0xB64EC: "C"}                          # and one that looks at the caller's


class Refused(Exception):
    pass


def s32(v):
    v &= M32
    return v - (1 << 32) if v >> 31 else v


def flags_read(m):
    if m in flow.JCC and m not in ("jecxz", "jcxz", "loop"):
        return CC[m[1:]][1] if m[1:] in CC else "P"
    if m.startswith("set"):
        return CC[m[3:]][1] if m[3:] in CC else "P"
    return {"adc": "C", "sbb": "C", "rcl": "C", "rcr": "C", "cmc": "C", "pushfd": "CZSO", "lahf": "CZS"}.get(m, "")


def flags_written(m, i):
    """(flags defined, flags destroyed)"""
    m = m.split()[-1]
    if m in ("add", "sub", "cmp", "neg", "adc", "sbb") or m in LOGIC or m[:4] in ("scas", "cmps") and m in STRING:
        return "CZSO"
    if m in ("inc", "dec"):
        return "ZSO"
    if m in ("shl", "shr", "sar", "sal", "shld", "shrd"):
        return "CZSO" if i.operands[-1].type == X86_OP_IMM and i.operands[-1].imm & 31 else ""
    if m in ("rol", "ror", "rcl", "rcr", "cmc", "clc", "stc"):
        return "C"
    if m in ("mul", "imul", "div", "idiv", "sahf", "popfd", "int"):
        return "CZSO"
    return ""


class Val:
    """What is known of a register: value number + offset, known bits, sign extension."""
    __slots__ = ("vn", "off", "mask", "val", "sx")

    def __init__(self, vn, off=0, mask=0, val=0, sx=False):
        self.vn, self.off, self.mask, self.val, self.sx = vn, off & M32, mask, val & mask, sx

    @property
    def const(self):
        return self.val if self.mask == M32 else None


class Emit:
    def __init__(self, fl, native, skip, anchor=ANCHOR, roots=(0x10010, drivers.ENG, drivers.FM), drop=(), wrap=(), mark=()):
        self.f, self.native, self.skip, self.anchor, self.drop, self.wrap = fl, native, skip, anchor, set(drop), set(wrap)
        order = sorted(fl.funcs)
        self.marked = [(m, order[order.index(m) + 1]) for m in mark]
        self.refused, self.notes = {}, []
        self.uid = 0
        self.select(roots)
        self.pops = {}
        for a in self.entries:
            self.pops[a] = self.popped(a)
        self.depths()
        self.flag_liveness()

    # ---- which code -------------------------------------------------------------------
    def succ(self, a):
        """Addresses the instruction leads to within the program, calls left out."""
        i = self.f.insns[a]
        m = i.mnemonic.replace("notrack ", "")
        if m == "jmp":
            if a in self.f.tables:
                return self.f.tables[a][1]
            return [i.operands[0].imm] if i.operands[0].type == X86_OP_IMM else []
        if m in ("ret", "retf", "iretd", "iret", "hlt"):
            return []
        if m in flow.JCC:
            return [a + i.size, i.operands[0].imm]
        return [a + i.size]

    def select(self, roots):
        """All that can be reached from `roots` and the pointers in the data, but for native functions."""
        f = self.f
        self.entries, self.code, work = set(), set(), []

        def func(a):
            if a not in self.entries:
                self.entries.add(a)
                if a not in self.native and a not in self.skip and a not in self.drop:
                    work.append(a)
        for a in roots:
            func(a)
        for s, t in f.pointers.items():
            if s >= flow.DATA and not flow.code(s):
                func(t)
        self.wanted_by = {}
        while work:
            a = work.pop()
            if a in self.code or a not in f.insns:
                continue
            self.code.add(a)
            i = f.insns[a]
            if i.mnemonic == "call" and i.operands[0].type == X86_OP_IMM:
                self.wanted_by.setdefault(i.operands[0].imm, a)
                func(i.operands[0].imm)
            for s in range(a, a + i.size):
                if s in f.pointers:
                    self.wanted_by.setdefault(f.pointers[s], a)
                    func(f.pointers[s])
            for t in self.succ(a):
                if t in f.funcs and t not in self.entries:
                    self.wanted_by.setdefault(t, a)
                    func(t)
                if t not in self.code and t not in self.native and t not in self.skip and t not in self.drop:
                    work.append(t)

    def rets(self, a):
        seen, work = set(), [a]
        while work:
            b = work.pop()
            if b not in seen and b in self.f.insns:
                seen.add(b)
                work += self.succ(b)
        return [b for b in seen if self.f.insns[b].mnemonic == "ret"]

    def popped(self, a):
        """How many bytes of arguments the function's `ret` takes off the stack."""
        seen, work, out = set(), [a], set()
        while work:
            b = work.pop()
            if b in seen or b not in self.f.insns:
                continue
            seen.add(b)
            i = self.f.insns[b]
            if i.mnemonic == "ret":
                out.add(i.operands[0].imm if i.operands else 0)
            work += self.succ(b)
        if len(out) > 1:
            self.notes.append(f"{a:x} returns in different ways: {out}")
        return min(out) if out else 0

    # ---- analyses -----------------------------------------------------------------------
    def depths(self):
        """Before each block: esp and ebp relative to the function's entry, where they are known."""
        self.at = {}                            # address -> (d, f): esp = E - d, ebp = E - f
        self.leaders = set(self.entries & self.code)        # what is known ends at these
        for a in self.code:
            i = self.f.insns[a]
            m = i.mnemonic.replace("notrack ", "")
            if m == "jmp" or m in flow.JCC:
                self.leaders.update(t for t in self.succ(a) if t in self.code and (m == "jmp" or t != a + i.size))
        self.preds = collections.Counter()
        for a in self.code:
            for t in self.succ(a):
                self.preds[t] += 1
        work = []
        for a in self.entries & self.code:
            self.at[a] = (0, None)
            work.append(a)
        while work:
            a = work.pop()
            d, f = self.at[a]
            while True:
                i = self.f.insns[a]
                d, f = self.step(i, a, d, f)
                nxt = [t for t in self.succ(a) if t in self.code and t not in self.entries]
                go = None
                for t in nxt:
                    if t == a + i.size and t not in self.leaders:
                        go = t
                    elif t not in self.at:
                        self.at[t] = (d, f)
                        work.append(t)
                    else:
                        o = self.at[t]
                        n = (o[0] if o[0] == d else None, o[1] if o[1] == f else None)
                        if n != o:
                            self.at[t] = n
                            work.append(t)
                if go is None:
                    break
                a = go

    def step(self, i, a, d, f):
        """The effect of one instruction on (d, f)."""
        m = i.mnemonic
        ops = i.operands
        if m == "push":
            return (None if d is None else d + (4 if ops[0].type != X86_OP_REG or ops[0].size == 4 or i.reg_name(ops[0].reg) in SEGS else 2)), f
        if m == "pop":
            n = i.reg_name(ops[0].reg) if ops[0].type == X86_OP_REG else ""
            d = None if d is None else d - (4 if ops[0].size == 4 or n in SEGS else 2)
            return (None if n == "esp" else d), (None if n in ("ebp", "bp") else f)
        if m == "call":
            if ops[0].type == X86_OP_IMM:
                n = self.pops.get(ops[0].imm, 0)
                return (None if d is None else d - n), f
            return d, f
        if m == "leave":
            return (None if f is None else f - 4), None
        if m == "enter":
            return (None if d is None else d + 4 + ops[0].imm), (None if d is None else d + 4)
        if ops and ops[0].type == X86_OP_REG and m not in ("cmp", "test"):
            n = i.reg_name(ops[0].reg)
            if n == "esp":
                if m in ("add", "sub") and ops[1].type == X86_OP_IMM:
                    return (None if d is None else d + (ops[1].imm if m == "sub" else -ops[1].imm)), f
                if m == "mov" and ops[1].type == X86_OP_REG and i.reg_name(ops[1].reg) == "ebp":
                    return f, f
                if m == "lea" and i.reg_name(ops[1].mem.base) == "ebp" and not ops[1].mem.index:
                    return (None if f is None else f - ops[1].mem.disp), f
                return None, f
            if n in ("ebp", "bp"):
                if m == "mov" and ops[1].type == X86_OP_REG and i.reg_name(ops[1].reg) == "esp":
                    return d, d
                if m in ("add", "sub") and ops[1].type == X86_OP_IMM and n == "ebp":
                    return d, (None if f is None else f + (ops[1].imm if m == "sub" else -ops[1].imm))
                return d, None
        if m == "xchg" and any(o.type == X86_OP_REG and i.reg_name(o.reg) in ("ebp", "esp") for o in ops) or m == "popal":
            return d, None
        return d, f

    def flag_liveness(self):
        """The flags that are still read after each instruction."""
        order = sorted(self.code, reverse=True)
        self.returns = {b: w for a, w in FLAGS.items() if a in self.code for b in self.rets(a)}
        live_in = {a: frozenset() for a in order}
        self.live = {a: frozenset() for a in order}
        preds = collections.defaultdict(list)
        for a in order:
            for t in self.succ(a):
                if t in live_in:
                    preds[t].append(a)
        work = collections.deque(order)
        queued = set(order)
        while work:
            a = work.popleft()
            queued.discard(a)
            i = self.f.insns[a]
            m = i.mnemonic
            if m in ("call", "ret", "jmp") and (m != "jmp" or a in self.f.icalls):
                out = frozenset(self.returns.get(a, "")) if m == "ret" else frozenset()
                if m == "call" and live_in.get(a + i.size):
                    out = live_in[a + i.size]
            else:
                out = frozenset().union(*(live_in[t] for t in self.succ(a) if t in live_in))
            self.live[a] = out
            n = out - set(flags_written(m, i)) | set(flags_read(m))
            if m == "call":
                n = frozenset(TAKES.get(i.operands[0].imm, "") if i.operands[0].type == X86_OP_IMM else "")
            n = frozenset(n)
            if n != live_in[a]:
                live_in[a] = n
                for p in preds[a]:
                    if p not in queued:
                        queued.add(p)
                        work.append(p)
        self.live_in = live_in
        for a in order:
            if self.f.insns[a].mnemonic == "call" and self.live[a] and self.f.insns[a].operands[0].imm not in FLAGS:
                self.notes.append(f"{a:x}: flags {''.join(self.live[a])} are read after a call")
            if a in self.entries and live_in[a]:
                self.notes.append(f"{a:x}: a function reads flags {''.join(live_in[a])} it did not set")

    # ---- output ----------------------------------------------------------------------------
    def o(self, line):
        """One line of source; keeps track of what the condition codes hold."""
        self.out.append("\t" + line)
        w = line.split(None, 1)
        m, arg = w[0], w[1] if len(w) > 1 else ""
        if m.startswith(KEEP):
            return
        b = m.split(".")[0]
        if b[0] == "s" and b not in ("sub", "subq", "subi", "swap", "subx") or b[0] == "b" and b not in ("btst", "bset", "bclr", "bchg") and not b.startswith("bf") or b[:2] == "db":
            return                              # scc, bcc, dbcc
        if arg.split(",")[-1].strip() in ("a0", "a1", "a2", "a3", "a4", "a5", "a6", "a7") or b == "move" and "ccr" in arg.split(",")[0]:
            return
        self.cc = frozenset()
        if b in ("add", "addq", "addi", "sub", "subq", "subi", "neg", "lsl", "lsr", "asl", "asr", "addx", "subx", "negx", "roxl", "roxr"):
            self.xc = False

    def label(self, name):
        self.out.append(name + ":")

    def fresh(self, off=0, mask=0, val=0, sx=False):
        self.uid += 1
        return Val(self.uid, off, mask, val, sx)

    def forget(self):
        self.reg = {r: self.fresh() for r in R68}
        self.reg["esp"] = self.fresh()
        self.addr = [None] * 4                  # a0-a3: (terms, constant) with an = TOP - terms - constant
        self.used = [0] * 4
        self.tick = 0
        self.retest = None

    def calls(self):
        """After a call: only the stack is as it was."""
        e = self.reg["esp"]
        b = self.reg["ebp"]
        self.reg = {r: self.fresh() for r in R68}
        self.reg["esp"] = e
        if b.vn == e.vn:
            self.reg["ebp"] = b
        self.addr = [None] * 4
        self.retest = None
        self.cc, self.xc = frozenset(), False

    def set(self, r, v=None):
        """Register r (32 bits) has a new value."""
        self.reg[r] = v or self.fresh()
        if self.retest and self.retest[0][:2] == R68.get(r):
            self.retest = None

    def set_part(self, r, n, high, mask=0, val=0):
        """Its lowest 8 or 16 bits, or bits 8 to 15, have; `mask` of them are known."""
        old = self.reg[r]
        field = (0xFFFF if n == 2 else 0xFF) << high
        self.set(r, self.fresh(0, old.mask & ~field | mask << high, old.val & ~field | val << high))

    # ---- addresses ---------------------------------------------------------------------------
    def fixup(self, i, a, offset, v):
        """A displacement or immediate as it is at run time: SHIFT above the link address, if relocated."""
        t = flow.FIX.get(a + offset)            # not v: flow.MOVED may have put it elsewhere
        return v if t is None else t + SHIFT

    def terms(self, i, a, op):
        """The address of a memory operand as (terms, constant)."""
        mm = op.mem
        disp = self.fixup(i, a, i.disp_offset, mm.disp & M32) if i.disp_offset else mm.disp & M32
        t = collections.Counter()
        c = disp
        for reg, k in ((mm.base, 1), (mm.index, mm.scale)):
            if not reg:
                continue
            n = i.reg_name(reg)
            if n not in self.reg:
                raise Refused(f"addressing by {n}")
            v = self.reg[n]
            if v.const is not None:
                c += v.const * k
            else:
                t[(v.vn, n)] += k
                c += v.off * k
        s = collections.Counter()
        for (vn, n), k in t.items():
            s[vn] += k
        self.name = {vn: n for vn, n in t}      # a register that holds each term, plus its offset
        return frozenset(s.items()), c & M32

    def lru(self):
        free = [k for k in range(4) if k not in self.lock]
        for k in free:
            if self.addr[k] is None:
                return k
        return min(free, key=lambda k: self.used[k])

    def ea(self, i, a, op, n):
        """The 68030's operand for n bytes of memory."""
        t, c = self.terms(i, a, op)
        return self.at_terms(t, c, n)

    def at_terms(self, t, c, n):
        e = self.reg["esp"]
        self.tick += 1
        if t == frozenset(((e.vn, 1),)):        # on the stack: TOP - esp = a6 + pend
            d = s32(e.off - c) - n + self.pend
            if -32768 <= d <= 32767:
                return f"{d}(a6)"
        if not t:                               # a fixed address
            d = self.anchor - c - n
            if -32768 <= d <= 32767:
                return f"{d}(a4)"
            return f"TOP-${c + n:x}"
        for k in range(4):
            if self.addr[k] and self.addr[k][0] == t:
                d = s32(self.addr[k][1] - c) - n
                if -32768 <= d <= 32767:
                    self.used[k] = self.tick
                    self.lock.add(k)
                    return f"{d}(a{k})" if d else f"(a{k})"
        k = self.lru()
        self.lock.add(k)
        self.used[k] = self.tick
        x = f"a{k}"
        sc = s32(c)
        rest = dict(t)
        name = dict(self.name)
        if e.vn in rest and rest[e.vn] >= 1:
            # an = a6 + pend + e.off: TOP minus the stack's term
            c0 = e.off
            self.o(f"lea {self.pend}(a6),{x}" if self.pend else f"movea.l a6,{x}")
            rest[e.vn] -= 1
        elif abs(sc) < 0x4000:
            c0 = 0
            self.o(f"movea.l a5,{x}")
        elif abs(sc - self.anchor) < 0x7000:
            c0 = self.anchor
            self.o(f"movea.l a4,{x}")
        else:
            c0 = c
            d = self.anchor - c0
            self.o(f"lea {d}(a4),{x}" if -32768 <= d <= 32767 else f"movea.l #TOP-${c0:x},{x}")
        c0 = c0 & M32
        for vn, m in rest.items():
            if not m:
                continue
            r = name.get(vn) or next((q for q, v in self.reg.items() if v.vn == vn and q != "esp"), None)
            if r is None or r == "esp":
                raise Refused("esp as an index")
            v = self.reg[r]
            c0 += v.off * m                     # the register holds vn + off
            if m <= 2 or self.keepcc and m <= 4:
                for _ in range(m):
                    self.o(f"suba.l {R68[r]},{x}")
            elif self.keepcc:
                raise Refused("a scaled index while flags are live")
            else:
                self.o(f"move.l {R68[r]},d7")
                self.shift_d7(m)
                self.o(f"suba.l d7,{x}")
        # an = TOP - terms - c0'  where every register r = vn + off contributed vn*m + off*m
        self.addr[k] = (t, c0 & M32)
        d = s32(c0 - c) - n
        if not -32768 <= d <= 32767:
            # too far: move the base
            self.o(f"adda.l #{s32(c0 - c)},{x}")
            self.addr[k] = (t, c)
            d = -n
        return f"{d}(a{k})"

    def shift_d7(self, m):
        k = m.bit_length() - 1
        if m == 1 << k:
            self.o(f"lsl.l #{k},d7")
        elif m in (3, 5, 9):
            raise Refused(f"index times {m}")
        else:
            raise Refused(f"index times {m}")

    # ---- operands ------------------------------------------------------------------------------
    def part(self, i, op):
        n = i.reg_name(op.reg)
        if n not in PART:
            raise Refused(f"register {n}")
        return PART[n]

    def imm(self, i, a, op, n):
        """An immediate as text, and its value or None if it is the address of code."""
        v = op.imm
        if i.imm_offset and a + i.imm_offset in flow.FIX:
            t = flow.FIX[a + i.imm_offset]
            if a + i.imm_offset in self.f.pointers:
                return f"#{self.fname(t)}", None
            v = t + SHIFT
        v &= (1 << 8 * n) - 1
        return f"#${v:x}", v

    def fname(self, t):
        return f"F_{t:05x}"

    def known(self, r, n, high):
        """The value of a register's part, if it is known."""
        v, m = self.reg[r], ((1 << 8 * n) - 1) << high
        return (v.val & m) >> high if v.mask & m == m else None

    def source(self, i, a, op, n, scratch="d7"):
        """An operand that can be read: register, #immediate or memory."""
        if op.type == X86_OP_IMM:
            return self.imm(i, a, op, n)[0]
        if op.type == X86_OP_MEM:
            return self.ea(i, a, op, n)
        r, z, high = self.part(i, op)
        if r == "esp":
            self.esp_value(scratch, 0)
            return scratch
        if high:
            self.o(f"move.w {R68[r]},{scratch}")
            self.o(f"lsr.w #8,{scratch}")
            return scratch
        return R68[r]

    def esp_value(self, d, add):
        """d = esp + add"""
        self.o(f"move.l a5,{d}")
        self.o(f"sub.l a6,{d}")
        self.plus(d, add - self.pend)

    def plus(self, d, v, z="l"):
        v = s32(v)
        if not v:
            return
        if -8 <= v <= 8:
            self.o(f"{'addq' if v > 0 else 'subq'}.{z} #{abs(v)},{d}")
        elif z == "l" and -128 <= v <= 127 and d != "d7":
            self.o(f"moveq #{v},d7")
            self.o(f"add.l d7,{d}")
        else:
            self.o(f"add.{z} #{v},{d}")

    def store_high(self, r, src="d7"):
        self.o(f"bfins {src},{R68[r]}{{16:8}}")

    # ---- the stack -------------------------------------------------------------------------------
    def settle(self, want=0):
        """Make a6 what it should be, but for `want`."""
        d = self.pend - want
        if d:
            self.o(f"{'addq' if d > 0 else 'subq'}.l #{abs(d)},a6" if -8 <= d <= 8 else f"lea {d}(a6),a6")
        self.pend = want

    def move_esp(self, by):
        """esp += by"""
        self.pend -= by
        e = self.reg["esp"]
        self.reg["esp"] = Val(e.vn, e.off + by)

    # ---- the program ------------------------------------------------------------------------------
    def function_order(self):
        return sorted(self.code)

    def program(self):
        """The source of all selected code."""
        self.out, order = [], self.function_order()
        self.pend, self.keepcc, self.lock = 0, False, set()
        self.forget()
        self.cc, self.xc = frozenset(), False
        self.traps = set()
        prev = None                             # address the code before runs on to
        k = 0
        self.skipping = self.dead_signs(order)
        self.moved = self.sink(order)
        self.walks, self.later = self.table_walks(order), []
        while k < len(order):
            a = order[k]
            if a in self.leaders or prev != a:
                if prev == a:
                    try:
                        self.leave(a)
                    except Refused as e:
                        self.refused[order[k - 1]] = f"running on into {a:x}: {e}"
                elif prev is not None:
                    self.go(prev)
                if prev != a:
                    self.walk_code()
                if a in self.entries:
                    self.label(f"T_{a:05x}" if a in self.wrap else self.fname(a))
                    self.enter(a)
                    self.pend = 4
                    self.cc = frozenset(TAKES.get(a, ""))
                    if a in self.leaders and self.loops(a):
                        pass
                else:
                    self.label(f"L_{a:05x}")
                    self.enter(a)
                    self.pend = 0
                    self.cc = ALL if self.live_in[a] else frozenset()
            i = self.f.insns[a]
            seq = self.moved.get(a)
            n = 1
            if seq:                             # a run of instructions in another order
                for b in seq:
                    self.one(b, b != a)
                n = len(seq)
                last = max(seq)
                prev = last + self.f.insns[last].size
            else:
                n = self.several(order, k)
                if n:
                    last = order[k + n - 1]
                    prev = last + self.f.insns[last].size
                else:
                    self.one(a)
                    n = 1
                    m = i.mnemonic.replace("notrack ", "")
                    prev = None if m in ("jmp", "ret") else a + i.size
            k += n
        if prev is not None:
            self.go(prev)
        self.walk_code()
        return self.out

    # ---- walks through a table ----------------------------------------------------------------------
    def table_walks(self, order):
        """The program looks through its tables of objects, shots and ships like this:

            next: inc c             body: imul r, q, SIZE
                  xor q, q                cmp byte [r + TABLE], 0
                  mov q16, c16            je  next
                  cmp q, N                ...
                  jl  body

        Most entries are empty.  {address of the je: what walk_code needs to pass over a run of them}"""
        out, insns, reg = {}, self.f.insns, self.reg_of
        back, last = collections.defaultdict(list), {}
        for k, a in enumerate(order):
            for t in self.succ(a):
                back[t].append(a)
            if k and order[k - 1] + insns[order[k - 1]].size == a:
                last[a] = order[k - 1]

        def before(a, n):
            for _ in range(n):
                a = last.get(a, a)
            return a
        for a in order:
            i = insns[a]
            if i.mnemonic != "je" or a in self.leaders or i.operands[0].imm in self.entries:
                continue
            nxt = i.operands[0].imm
            if nxt not in self.code or self.live_in[nxt] or self.live[a] or nxt not in self.leaders:
                continue
            # what follows an entry
            incs, b = [], nxt
            while b in insns and insns[b].mnemonic == "inc" and insns[b].operands[0].size == 4:
                incs.append(b)
                b += insns[b].size
            if not incs or b not in insns:
                continue
            h = self.walk_test(b)
            if h is None or any(z in self.entries for z in range(nxt, h[-1])):
                continue
            q, key, n, body, ca, jl = h
            if not any(self.place(insns[k], insns[k].operands[0]) == key for k in incs):
                continue
            into = [k for k in back[body] if k != jl]
            if any((self.walk_test(before(k, 3)) or (0,) * 6)[:4] != h[:4] and (self.walk_test(before(k, 2)) or (0,) * 6)[:4] != h[:4] for k in into):
                continue
            # what stands before the je
            way, b = [], body
            while b in insns and b != a and len(way) < 9:
                if b not in self.code or b in self.leaders and b != body:
                    break
                way.append(b)
                b += insns[b].size
            if b != a or len(way) < 2:
                continue
            t = insns[way[-1]]
            if t.mnemonic != "cmp" or t.operands[0].type != X86_OP_MEM or t.operands[0].size != 1 or t.operands[1].type != X86_OP_IMM or t.operands[1].imm:
                continue
            mm = t.operands[0].mem
            if mm.index or not mm.base:
                continue
            at = self.fixup(t, way[-1], t.disp_offset, mm.disp & M32) if t.disp_offset else 0
            r, rest, more = t.reg_name(mm.base), way[:-1], []
            m = insns[rest[-1]]
            if m.mnemonic == "add" and len(rest) >= 3 and reg(m, m.operands[0]) == r and reg(m, m.operands[1]) in R68:
                v = insns[rest[-2]]             # imul q..; mov r, TABLE; add r, q; cmp [r + 4]
                if v.mnemonic != "mov" or reg(v, v.operands[0]) != r or v.operands[1].type != X86_OP_IMM:
                    continue
                at += self.imm(v, rest[-2], v.operands[1], 4)[1] or 0
                more, r, rest = [r], reg(m, m.operands[1]), rest[:-2]
                m = insns[rest[-1]]
            if m.mnemonic != "imul" or len(m.operands) != 3 or reg(m, m.operands[0]) != r or reg(m, m.operands[1]) != q or not 0 < m.operands[2].imm < 0x4000:
                continue
            plain = True
            for b in rest[:-1]:                 # they may only ask about the entry, and lead to its end
                x = insns[b]
                _, wr = x.regs_access()
                if x.mnemonic in ("cmp", "test"):
                    plain = False
                elif not (x.mnemonic == "je" and x.operands[0].imm == nxt):
                    break
            else:
                if r != q and self.still_read(r, nxt) and not plain or any(self.still_read(z, nxt) for z in more):
                    self.notes.append(f"{a:x}: a walk through a table whose register {r} is read afterwards")
                    continue
                out[a] = dict(nxt=nxt, incs=incs, q=q, c=(ca, insns[ca].operands[1]), n=n, r=r, at=at & M32, size=m.operands[2].imm, again=r != q and self.still_read(r, nxt))
        return out

    @staticmethod
    def reg_of(i, o):
        return i.reg_name(o.reg) if o.type == X86_OP_REG else None

    def walk_test(self, b):
        """`xor q, q; mov q16, c16` or `movsx q, c16`, then `cmp q, N; jl body` from address b:
        (q, place of c, N, body, address of the instruction with c, address of the jl)."""
        insns, reg = self.f.insns, self.reg_of
        x = insns.get(b)
        if x is None:
            return None
        if x.mnemonic == "movsx":
            if x.operands[0].size != 4 or x.operands[1].size != 2:
                return None
            q = reg(x, x.operands[0])
        elif x.mnemonic == "xor" and reg(x, x.operands[0]) == reg(x, x.operands[1]) in R68:
            q = reg(x, x.operands[0])
            b += x.size
            x = insns[b]
            if x.mnemonic != "mov" or x.operands[0].size != 2 or x.operands[0].type != X86_OP_REG or self.part(x, x.operands[0])[0] != q:
                return None
        else:
            return None
        key, ca = self.place(x, x.operands[1]), b
        b += x.size
        x = insns.get(b)
        if x is None or x.mnemonic != "cmp" or reg(x, x.operands[0]) != q or x.operands[1].type != X86_OP_IMM or not 2 <= x.operands[1].imm <= 0x1000:
            return None
        y = insns.get(b + x.size)
        if y is None or y.mnemonic != "jl" or key is None or key[0] == q:
            return None
        return q, key, x.operands[1].imm, y.operands[0].imm, ca, y.address

    def place(self, i, op):
        """The register or stack word an operand names, whatever part of it."""
        if op.type == X86_OP_REG:
            n = self.part(i, op)
            return (n[0],) if not n[2] else None
        if op.type == X86_OP_MEM and i.reg_name(op.mem.base) == "esp" and not op.mem.index:
            return "esp", op.mem.disp
        return None

    def still_read(self, r, a):
        """Whether register r may still be read from address a on; calls and returns count as reading."""
        seen, work = set(), [a]
        while work:
            b = work.pop()
            if b in seen:
                continue
            seen.add(b)
            i = self.f.insns.get(b)
            if i is None or i.mnemonic in ("call", "ret", "int", "pushal", "popal") or b != a and b in self.entries or b in self.f.icalls:
                return True
            m = i.mnemonic
            clears = m == "xor" and i.operands[0].type == X86_OP_REG and i.operands[1].type == X86_OP_REG and i.operands[0].reg == i.operands[1].reg
            rd, wr = i.regs_access()
            if not clears and any(PART.get(i.reg_name(q), (0,))[0] == r for q in rd):
                return True
            if any(i.reg_name(q) == r for q in wr):
                continue
            work += self.succ(b)
        return False

    def walk_code(self):
        """The runs of empty entries, for the walks whose `je` has been written: d7 counts the
        entries that are left, a0 is the byte that is 0 in an empty one."""
        for a in self.later:
            w = self.walks[a]
            nxt = w["nxt"]
            self.enter(nxt)
            self.pend = 0
            self.lock = set()
            self.keepcc = False
            self.label(f"W_{a:05x}")
            self.out.append(f"\t;{a:05x} the empty entries of {w['at'] - SHIFT:x}, {w['size']:#x} bytes each")
            ca, c = w["c"]
            i = self.f.insns[ca]
            self.o(f"move.w #{w['n'] - 1},d7")
            self.o(f"sub.w {self.source(i, ca, c, 2)},d7")
            self.o(f"bls L_{nxt:05x}")
            self.o(f"movea.l #TOP-${w['at'] + 1:x},a0")
            self.o(f"suba.l {R68[w['r']]},a0")
            self.o(f"movea.w #-{w['size']},a1")
            self.o("subq.w #1,d7")
            self.o("movea.w d7,a2")
            self.label(f"W_{a:05x}n")
            self.o("adda.l a1,a0")
            self.o("tst.b (a0)")
            self.o(f"dbne d7,W_{a:05x}n")
            self.o("neg.w d7")
            self.o("add.w a2,d7")
            self.o(f"beq L_{nxt:05x}")
            self.o("ext.l d7")
            for b in w["incs"]:
                x = self.f.insns[b]
                self.o(f"add.l d7,{R68[x.reg_name(x.operands[0].reg)] if x.operands[0].type == X86_OP_REG else self.ea(x, b, x.operands[0], 4)}")
            if w["again"]:
                x = R68[w["r"]]
                self.o(f"moveq #0,{x}")
                self.o(f"move.w {self.source(i, ca, c, 2)},{x}")
                for line in times.lines(w["size"], x, "l", times.WORD) or [f"mulu.w #{w['size']},{x}"]:
                    self.o(line)
            self.o(f"bra L_{nxt:05x}")
        self.later = []

    def loops(self, a):
        return False

    def enter(self, a):
        """The state at the start of a block."""
        self.forget()
        d, f = self.at.get(a, (None, None))
        self.xc = False
        if d is not None:
            e = self.reg["esp"] = self.fresh(-d)
            if f is not None:
                self.reg["ebp"] = Val(e.vn, -f)

    def leave(self, t):
        """Before the program runs on into, or jumps to, address t: a6 and the flags as they are expected there."""
        self.settle(4 if t in self.entries else 0)
        need = self.live_in.get(t, frozenset())
        if need and not need <= self.cc:
            self.want(need)

    def want(self, need):
        """Have the condition codes hold these flags."""
        if set(need) <= self.cc:
            return
        if self.retest and set(need) <= self.retest[2]:
            d, n, fl = self.retest
            if d[-1] == "h":                    # the byte above the lowest
                self.o(f"move.w {d[:-1]},d7")
                self.o("and.w #$ff00,d7")
            else:
                self.o(f"tst.{SZ[n]} {d}")
            self.cc = fl
            return
        raise Refused(f"flags {''.join(sorted(need))} are gone")

    def go(self, t):
        self.leave(t)
        self.o(f"bra {self.target(t)}")

    def target(self, t):
        if t in self.entries:
            self.traps.add(t)
            return self.fname(t)
        return f"L_{t:05x}"

    def one(self, a, early=False):
        """One instruction.  early: before the one whose flags it was said to keep."""
        i = self.f.insns[a]
        m = i.mnemonic.replace("notrack ", "")
        self.out.append(f"\t;{a:05x} {m} {i.op_str}")
        if a in self.skipping:
            return
        self.lock = set()
        after = self.live[a]
        keeps = set() if early else set(after) - set(flags_written(m, i))       # flags that must survive it
        self.early = early
        self.keepcc = False
        at, was, wasx, wasre = len(self.out), self.cc, self.xc, self.retest
        self.a = a
        try:
            self.do(i, a, m)
        except Refused as e:
            self.refused[a] = f"{m} {i.op_str}: {e}"
            del self.out[at:]
            self.o("illegal")
            if m == "call" or m in STRING:
                self.calls()
            return
        if keeps and not (m in flow.JCC or m in ("jmp", "ret", "call")):
            if not (keeps <= self.cc and ("C" not in keeps or not wasx or self.xc or True)):
                if keeps <= was:
                    if self.retest and wasre and self.retest[:2] == wasre[:2] and keeps <= wasre[2]:
                        return
                    self.out.insert(at, "\tmove.w ccr,-(a7)")
                    self.out.append("\tmove.w (a7)+,ccr")
                    self.cc, self.xc = was, wasx
                elif not (self.retest and keeps <= self.retest[2]):
                    self.refused[a] = f"{m} {i.op_str}: flags {keeps} are lost here"

    # ---- several instructions at once ------------------------------------------------------------------
    def several(self, order, k):
        """Runs of pushes and pops as MOVEM.  Returns how many instructions it did."""
        a = order[k]
        i = self.f.insns[a]
        if i.mnemonic not in ("push", "pop") or i.operands[0].type != X86_OP_REG:
            return 0
        want, regs, j = i.mnemonic, [], k
        while j < len(order):
            b = order[j]
            x = self.f.insns[b]
            if x.mnemonic != want or x.operands[0].type != X86_OP_REG or x.operands[0].size != 4 or j > k and (b in self.leaders or order[j - 1] + self.f.insns[order[j - 1]].size != b):
                break
            r = x.reg_name(x.operands[0].reg)
            if r not in R68 or regs and (R68[r] <= regs[-1] if want == "push" else R68[r] >= regs[-1]):
                break
            regs.append(R68[r])
            j += 1
        n = j - k
        if n < 2:
            return 0
        self.out.append(f"\t;{a:05x} {want} {' '.join(regs)}")
        lst = "/".join(regs)
        if want == "push":
            if n == 2 and not self.pend:
                for r in regs:
                    self.o(f"move.l {r},(a6)+")
                self.reg["esp"] = Val(self.reg["esp"].vn, self.reg["esp"].off - 8)
            else:
                self.o(f"movem.l {lst},{self.pend}(a6)" if self.pend else f"movem.l {lst},(a6)")
                self.move_esp(-4 * n)
        else:
            d = self.pend - 4 * n
            self.o(f"movem.l {d}(a6),{lst}")
            self.move_esp(4 * n)
            for b in order[k:j]:
                x = self.f.insns[b]
                self.set(x.reg_name(x.operands[0].reg))
        return n

    def dead_signs(self, order):
        """`mov edx, eax; sar edx, 31; idiv r`: the 68030 divides 32 bits by 32 without the sign in
        edx.  Returns the instructions to leave out; self.short has the divisions."""
        self.short, out = set(), set()
        blk = []
        for a in order:
            if a in self.leaders or blk and blk[-1] + self.f.insns[blk[-1]].size != a:
                blk = []
            blk.append(a)
            i = self.f.insns[a]
            if i.mnemonic != "idiv" or i.operands[0].size != 4:
                continue
            sar = mov = None
            for b in reversed(blk[:-1]):
                x = self.f.insns[b]
                rd, wr = x.regs_access()
                rd, wr = {x.reg_name(q) for q in rd}, {x.reg_name(q) for q in wr}
                rd = {PART[q][0] for q in rd if q in PART}
                wr = {PART[q][0] for q in wr if q in PART}
                if x.mnemonic == "call":
                    break
                if sar is None:
                    if x.mnemonic == "cdq":
                        self.short.add(a)
                        out.add(b)
                        break
                    if x.mnemonic == "sar" and x.op_str.replace(" ", "") == "edx,0x1f":
                        sar = b
                        continue
                    if "edx" in rd or "edx" in wr or "eax" in wr:
                        break
                else:
                    if x.mnemonic == "mov" and x.op_str == "edx, eax":
                        self.short.add(a)
                        out |= {sar, b}
                        break
                    if "edx" in rd or "edx" in wr or "eax" in wr:
                        break
        return out

    def sink(self, order):
        """Flags are read some instructions after they were made: bring the two together where the
        order does not matter.  {first address: new order}"""
        out, blk = {}, []

        def close():
            for k, a in enumerate(blk):
                i = self.f.insns[a]
                if not flags_written(i.mnemonic, i) or not self.live[a] or i.mnemonic in FIXED or a in self.skipping:
                    continue
                need = set(self.live[a])
                j = k + 1
                while j < len(blk) and not flags_read(self.f.insns[blk[j]].mnemonic):
                    if flags_written(self.f.insns[blk[j]].mnemonic, self.f.insns[blk[j]]) or self.f.insns[blk[j]].mnemonic in FIXED + ("push", "pop"):
                        break
                    j += 1
                if j == k + 1 or j == len(blk) or not flags_read(self.f.insns[blk[j]].mnemonic):
                    continue
                if any(b in out or b in self.skipping for b in blk[k:j]):
                    continue
                p = self.effects(a)
                if all(self.swappable(p, self.effects(b)) for b in blk[k + 1:j]):
                    out[a] = blk[k + 1:j] + [a]
                need.clear()
        for a in order:
            if a in self.leaders or blk and (blk[-1] + self.f.insns[blk[-1]].size != a):
                close()
                blk = []
            blk.append(a)
        close()
        return out

    def effects(self, a):
        x = self.f.insns[a]
        rd, wr = x.regs_access()
        rd = {PART[x.reg_name(q)][0] for q in rd if x.reg_name(q) in PART}
        wr = {PART[x.reg_name(q)][0] for q in wr if x.reg_name(q) in PART}
        mem_r = mem_w = False
        for op in x.operands:
            if op.type == X86_OP_MEM and x.mnemonic != "lea":
                mem_r |= bool(op.access & 1)
                mem_w |= bool(op.access & 2)
        if x.mnemonic.split()[-1] in STRING:
            mem_r = mem_w = True
        return rd, wr, mem_r, mem_w

    @staticmethod
    def swappable(p, q):
        return not (p[1] & (q[0] | q[1]) or p[0] & q[1] or p[3] and (q[2] or q[3]) or p[2] and q[3])

    # ---- the instructions ----------------------------------------------------------------------------------
    def do(self, i, a, m):
        ops = i.operands
        if self.live[a] and not flags_written(m, i) and self.cc and not self.early:
            self.keepcc = not (self.retest and self.live[a] <= self.retest[2])
        if m in flow.JCC:
            return self.jcc(i, a, m)
        if m.startswith("set"):
            return self.setcc(i, a, m)
        w = m.split()
        if w[-1] in STRING:
            return self.string(i, a, w)
        h = getattr(self, "i_" + m, None)
        if h is None:
            raise Refused("no rule")
        for op in ops:
            if op.type == X86_OP_MEM and op.mem.segment and i.reg_name(op.mem.segment) in ("fs", "gs", "es", "ss", "ds", "cs") and i.reg_name(op.mem.segment) == "cs" and m != "jmp" and not self.data_there(i, a):
                raise Refused("data in the code")
        h(i, a, ops)

    @staticmethod
    def data_there(i, a):
        """An operand in the code object that flow.MOVED puts among the data."""
        return bool(i.disp_offset) and flow.FIX.get(a + i.disp_offset, 0) >= flow.DATA

    def result(self, i, op, n, logic=False, flags=ALL):
        """After an operation on `op`: the condition codes hold its flags."""
        self.cc = frozenset(flags)
        self.retest = None
        if op.type == X86_OP_REG:
            r, z, high = self.part(i, op)
            if not high and r in R68:
                self.retest = (R68[r], n, ALL if logic else frozenset("ZS") & frozenset(flags))

    # moves
    def i_mov(self, i, a, ops):
        d, s = ops
        n = d.size
        if d.type == X86_OP_REG and i.reg_name(d.reg) in SEGS:
            return                              # segments are flat
        if s.type == X86_OP_REG and i.reg_name(s.reg) in SEGS:
            if d.type == X86_OP_REG:
                r, z, high = self.part(i, d)
                return self.load(r, z, 0, SEGV[i.reg_name(s.reg)])
            self.o(f"move.w #{SEGV[i.reg_name(s.reg)]},{self.ea(i, a, d, 2)}")
            return
        if d.type == X86_OP_REG:
            r, z, high = self.part(i, d)
            if r == "esp":
                if n == 4 and s.type == X86_OP_REG and i.reg_name(s.reg) == "ebp":
                    b, e = self.reg["ebp"], self.reg["esp"]
                    if b.vn == e.vn:
                        return self.move_esp(s32(b.off - e.off))
                    self.o("movea.l a5,a6")
                    self.o("suba.l d6,a6")
                    self.pend = 0
                    self.reg["esp"] = Val(b.vn, b.off)
                    return
                raise Refused("esp is set")
            x = R68[r]
            if s.type == X86_OP_IMM:
                t, v = self.imm(i, a, s, n)
                if v is None:
                    self.o(f"move.l {t},{x}")
                    return self.set(r)
                return self.load(r, n, high, v)
            if s.type == X86_OP_REG:
                q, _, h2 = self.part(i, s)
                if q == "esp":
                    self.esp_value(x, 0)
                    e = self.reg["esp"]
                    return self.set(r, Val(e.vn, e.off))
                v = self.known(q, n, h2)
                if v is not None and (n < 4 or -128 <= s32(v) <= 127):
                    return self.load(r, n, high, v)
                if n == 4:
                    self.o(f"move.l {R68[q]},{x}")
                    return self.set(r, self.reg[q])
                if not high and not h2:
                    self.o(f"move.{SZ[n]} {R68[q]},{x}")
                elif high and not h2:
                    self.o(f"bfins {R68[q]},{x}{{16:8}}")
                else:
                    self.o(f"move.w {R68[q]},d7")
                    self.o("lsr.w #8,d7")
                    if high:
                        self.store_high(r)
                    else:
                        self.o(f"move.b d7,{x}")
                return self.set_part(r, n, high)
            e = self.ea(i, a, s, n)
            if high:
                self.o(f"move.b {e},d7")
                self.store_high(r)
                return self.set_part(r, 1, 8)
            self.o(f"move.{SZ[n]} {e},{x}")
            return self.set(r) if n == 4 else self.set_part(r, n, 0)
        # to memory
        if s.type == X86_OP_IMM:
            t, v = self.imm(i, a, s, n)
        else:
            q, _, h2 = self.part(i, s)
            v = None if q == "esp" else self.known(q, n, h2)
            t = None
        e = self.ea(i, a, d, n)
        if v == 0:
            self.o(f"clr.{SZ[n]} {e}")
        elif v is not None and (s.type == X86_OP_IMM or n == 1):
            if n == 4 and -128 <= s32(v) <= 127:
                self.o(f"moveq #{s32(v)},d7")
                self.o(f"move.l d7,{e}")
            else:
                self.o(f"move.{SZ[n]} #${v:x},{e}")
        elif t:
            self.o(f"move.l {t},{e}")
        else:
            self.o(f"move.{SZ[n]} {self.source(i, a, s, n)},{e}")
        if n == 1:
            self.mark(a, e)

    def mark(self, a, e):
        """The byte that was written at e may lie in the display's page: rt/falcon/view.s, `marks`."""
        m = re.match(r"(-?\d+)?\((a[0-3])\)$", e)
        if m and any(p <= a < q for p, q in self.marked):
            k = int(m[1] or 0)
            self.o(f"move.w {m[2]},d7")
            if k:
                self.o(f"{'add' if k > 0 else 'sub'}{'q' if abs(k) < 9 else ''}.w #{abs(k)},d7")
            self.o("lsr.w #4,d7")
            self.o("st (marks-$60,d7.w)")

    def load(self, r, n, high, v):
        """A constant into a register's part."""
        x = R68[r]
        if n == 4:
            self.o(f"moveq #{s32(v)},{x}" if -128 <= s32(v) <= 127 else f"move.l #${v:x},{x}")
            return self.set(r, self.fresh(0, M32, v))
        old = self.reg[r]
        if self.known(r, n, high) != v:
            if high:
                if v == 0:
                    self.o(f"and.w #$ff,{x}")
                elif v == 0xFF:
                    self.o(f"or.w #$ff00,{x}")
                else:
                    self.o(f"moveq #{v - 256 if v > 127 else v},d7")
                    self.store_high(r)
            elif n == 2:
                self.o(f"clr.w {x}" if v == 0 else f"move.w #${v:x},{x}")
            else:
                self.o(f"clr.b {x}" if v == 0 else f"move.b #${v:x},{x}")
        self.set_part(r, n, high, (1 << 8 * n) - 1, v)

    def i_movzx(self, i, a, ops):
        d, s = ops
        r, z, high = self.part(i, d)
        x, n = R68[r], s.size
        if s.type == X86_OP_REG:
            q, _, h2 = self.part(i, s)
            if h2:
                self.o(f"bfextu {R68[q]}{{16:8}},{'d7' if z == 2 else x}")
                if z == 2:
                    self.o(f"move.w d7,{x}")
            elif q == r and z == 4:
                self.o(f"and.l #${(1 << 8 * n) - 1:x},{x}")
            elif q == r:
                self.o(f"and.w #$ff,{x}")
            elif z == 4:
                self.o(f"moveq #0,{x}")
                self.o(f"move.{SZ[n]} {R68[q]},{x}")
            else:
                self.o(f"clr.w {x}")
                self.o(f"move.b {R68[q]},{x}")
        else:
            mm = s.mem
            uses = {i.reg_name(q) for q in (mm.base, mm.index) if q}
            e = self.ea(i, a, s, n)
            if z == 4:
                self.o(f"moveq #0,{x}")
            else:
                self.o(f"clr.w {x}")
            self.o(f"move.{SZ[n]} {e},{x}")
        if z == 4:
            self.set(r, self.fresh(0, M32 & ~((1 << 8 * n) - 1), 0))
        else:
            self.set_part(r, 2, 0, 0xFF00, 0)

    def i_movsx(self, i, a, ops):
        d, s = ops
        r, z, high = self.part(i, d)
        x, n = R68[r], s.size
        if s.type == X86_OP_REG:
            q, _, h2 = self.part(i, s)
            if h2:
                self.o(f"bfexts {R68[q]}{{16:8}},{'d7' if z == 2 else x}")
                if z == 2:
                    self.o(f"move.w d7,{x}")
            else:
                if q != r:
                    self.o(f"move.{SZ[n]} {R68[q]},{x}")
                self.o(f"ext{'b.l' if n == 1 and z == 4 else '.w' if n == 1 else '.l'} {x}")
        else:
            self.o(f"move.{SZ[n]} {self.ea(i, a, s, n)},{x}")
            self.o(f"ext{'b.l' if n == 1 and z == 4 else '.w' if n == 1 else '.l'} {x}")
        if z == 4:
            self.set(r, self.fresh(sx=True))
        else:
            self.set_part(r, 2, 0)

    def i_cwde(self, i, a, ops):
        self.o("ext.l d0")
        self.set("eax", self.fresh(sx=True))

    def i_cbw(self, i, a, ops):
        self.o("ext.w d0")
        self.set_part("eax", 2, 0)

    def i_cdq(self, i, a, ops):
        self.o("move.l d0,d3")
        self.o("add.l d3,d3")
        self.o("subx.l d3,d3")
        self.set("edx")

    def i_cwd(self, i, a, ops):
        self.o("tst.w d0")
        self.o("smi d7")
        self.o("ext.w d7")
        self.o("move.w d7,d3")
        self.set_part("edx", 2, 0)

    def i_lea(self, i, a, ops):
        d, s = ops
        r, z, high = self.part(i, d)
        if z != 4:
            raise Refused("lea of 16 bits")
        t, c = self.terms(i, a, s)
        if r == "esp":
            e = self.reg["esp"]
            if t == frozenset(((e.vn, 1),)):
                return self.move_esp(s32(c - e.off))
            raise Refused("esp is set")
        x, mm = R68[r], s.mem
        b, k = i.reg_name(mm.base) if mm.base else None, i.reg_name(mm.index) if mm.index else None
        disp = s32(self.fixup(i, a, i.disp_offset, mm.disp & M32) if i.disp_offset else mm.disp)
        e = self.reg["esp"]
        new = self.fresh()
        if not t:
            self.load(r, 4, 0, c)
            return
        if len(t) == 1 and next(iter(t))[1] == 1:
            vn = next(iter(t))[0]
            new = Val(vn, c)
            if vn == e.vn:                      # an address on the stack
                self.o(f"move.l a5,{x}")
                self.o(f"sub.l a6,{x}")
                self.plus(x, s32(c - e.off) - self.pend)
                return self.set(r, new)
        if b == "esp":
            raise Refused("esp with an index")
        if b and not k:
            if b != r and -32768 <= disp <= 32767 and not -128 <= disp <= 127:
                j = self.lru()
                self.addr[j] = None
                self.o(f"movea.l {R68[b]},a{j}")
                self.o(f"lea {disp}(a{j}),a{j}")
                self.o(f"move.l a{j},{x}")
            else:
                if b != r:
                    self.o(f"move.l {R68[b]},{x}")
                self.plus(x, disp)
        elif k and not b:
            if k != r:
                self.o(f"move.l {R68[k]},{x}")
            n = mm.scale.bit_length() - 1
            if n == 1:
                self.o(f"add.l {x},{x}")
            elif n:
                self.o(f"lsl.l #{n},{x}")
            self.plus(x, disp)
        elif mm.scale == 1 and (b == r or k == r):
            self.o(f"add.l {R68[k if b == r else b]},{x}")
            self.plus(x, disp)
        elif mm.scale == 1 and -128 <= disp <= 8:
            self.o(f"move.l {R68[b]},{x}")
            self.o(f"add.l {R68[k]},{x}")
            self.plus(x, disp)
        else:
            j = self.lru()
            self.addr[j] = None
            self.o(f"movea.l {R68[b]},a{j}")
            self.o(f"lea ({f'{disp},' if disp else ''}a{j},{R68[k]}.l*{mm.scale}),a{j}")
            self.o(f"move.l a{j},{x}")
        self.set(r, new)

    def i_xchg(self, i, a, ops):
        d, s = ops
        if d.type == X86_OP_MEM or s.type == X86_OP_MEM:
            if d.type == X86_OP_REG:
                d, s = s, d
            r, n, high = self.part(i, s)
            if high:
                raise Refused("a high byte")
            e = self.ea(i, a, d, n)
            self.o(f"move.{SZ[n]} {e},d7")
            self.o(f"move.{SZ[n]} {R68[r]},{e}")
            self.o(f"move.{SZ[n]} d7,{R68[r]}")
            return self.set(r) if n == 4 else self.set_part(r, n, 0)
        (r, n, h1), (q, _, h2) = self.part(i, d), self.part(i, s)
        if r == q and h1 != h2:
            self.o(f"ror.w #8,{R68[r]}")
            return self.set_part(r, 2, 0)
        if h1 or h2 or "esp" in (r, q):
            raise Refused("xchg of high bytes")
        if n == 4:
            self.o(f"exg {R68[r]},{R68[q]}")
            self.reg[r], self.reg[q] = self.reg[q], self.reg[r]
            self.retest = None
            return
        self.o(f"move.{SZ[n]} {R68[r]},d7")
        self.o(f"move.{SZ[n]} {R68[q]},{R68[r]}")
        self.o(f"move.{SZ[n]} d7,{R68[q]}")
        self.set_part(r, n, 0)
        self.set_part(q, n, 0)

    # the stack
    def i_push(self, i, a, ops):
        s = ops[0]
        if s.type == X86_OP_IMM:
            t, v = self.imm(i, a, s, 4)
            if self.skips(a, i):                # the size for the stack check
                return
            if v is not None and -128 <= s32(v) <= 127 and v:
                self.o(f"moveq #{s32(v)},d7")
                t = "d7"
            line = "clr.l " if v == 0 else f"move.l {t},"
        elif s.type == X86_OP_REG and i.reg_name(s.reg) in SEGS:
            line = f"move.l #{SEGV[i.reg_name(s.reg)]},"
        elif s.size != 4:
            if s.type != X86_OP_REG:
                raise Refused("push of 16 bits from memory")
            self.o(f"move.w {self.source(i, a, s, 2)},{self.pend}(a6)")
            return self.move_esp(-2)
        else:
            line = f"move.l {self.source(i, a, s, 4)},"
        if self.pend:
            self.o(f"{line}{self.pend}(a6)")
            self.move_esp(-4)
        else:
            self.o(f"{line}(a6)+")
            e = self.reg["esp"]
            self.reg["esp"] = Val(e.vn, e.off - 4)

    def skips(self, a, i):
        """`push n; call` of a function that is left out, which takes n off again."""
        b = self.f.insns.get(a + i.size)
        if b and b.mnemonic == "call" and b.operands[0].type == X86_OP_IMM and b.operands[0].imm in self.skip and self.pops.get(b.operands[0].imm) == 4:
            self.skipping.add(a + i.size)
            return True
        return False

    def i_pop(self, i, a, ops):
        s = ops[0]
        if s.type == X86_OP_REG and i.reg_name(s.reg) in SEGS:
            return self.move_esp(4)
        if s.size != 4 or s.type != X86_OP_REG:
            raise Refused("pop to memory or of 16 bits")
        r = i.reg_name(s.reg)
        d = self.at.get(self.a)
        if self.pend:
            self.o(f"move.l {self.pend - 4}(a6),{R68[r]}" if self.pend != 4 else f"move.l (a6),{R68[r]}")
            self.move_esp(4)
        else:
            self.o(f"move.l -(a6),{R68[r]}")
            e = self.reg["esp"]
            self.reg["esp"] = Val(e.vn, e.off + 4)
        self.set(r)

    def i_leave(self, i, a, ops):
        b, e = self.reg["ebp"], self.reg["esp"]
        if b.vn == e.vn:
            self.move_esp(s32(b.off - e.off))
        else:
            self.o("movea.l a5,a6")
            self.o("suba.l d6,a6")
            self.pend = 0
            self.reg["esp"] = Val(b.vn, b.off)
        self.o(f"move.l {self.pend - 4}(a6),d6")
        self.move_esp(4)
        self.set("ebp")

    def i_enter(self, i, a, ops):
        if ops[1].imm:
            raise Refused("nested enter")
        self.o(f"move.l d6,{self.pend}(a6)")
        self.move_esp(-4)
        self.esp_value("d6", 0)
        e = self.reg["esp"]
        self.set("ebp", Val(e.vn, e.off))
        self.move_esp(-ops[0].imm)

    # arithmetic
    def alu(self, i, a, ops, m):
        d, s = ops
        n = d.size
        z = SZ[n]
        logic = m in LOGIC
        if d.type == X86_OP_REG:
            r, _, high = self.part(i, d)
            if r == "esp":
                if m in ("add", "sub") and s.type == X86_OP_IMM:
                    return self.move_esp(s.imm if m == "add" else -s.imm)
                if m == "cmp":
                    self.esp_value("d7", 0)
                    self.o(f"cmp.l {self.source(i, a, s, 4)},d7")
                    self.cc = ALL
                    return
                if m == "sub" and s.type == X86_OP_REG:         # alloca
                    self.settle()
                    self.o(f"adda.l {self.source(i, a, s, 4)},a6")
                    self.reg["esp"] = self.fresh()
                    return
                raise Refused("arithmetic with esp")
            x = R68[r]
            old = self.reg[r]
            if m in ("xor", "sub") and s.type == X86_OP_REG and s.reg == d.reg:
                self.load(r, n, high, 0)
                if self.live[a]:
                    self.o("moveq #0,d7")
                    self.cc = ALL
                return
            v = None
            if s.type == X86_OP_IMM:
                t, v = self.imm(i, a, s, n)
                if v is None:
                    raise Refused("arithmetic with a code address")
            elif s.type == X86_OP_REG:
                q, _, h2 = self.part(i, s)
                if q != "esp" and n < 4:
                    v = self.known(q, n, h2) if s.reg != d.reg else None
            if high:
                return self.alu_high(i, a, ops, m, r)
            if m in ("or", "and") and s.type == X86_OP_REG and s.reg == d.reg:
                m = "test"
            if m == "test" and s.type == X86_OP_REG and s.reg == d.reg:
                self.o(f"tst.{z} {x}")
                self.cc, self.retest = ALL, (x, n, ALL)
                return
            if m == "test":
                if v is not None:
                    if n == 4 and -128 <= s32(v) <= 127:
                        self.o(f"moveq #{s32(v)},d7")
                        self.o(f"and.l {x},d7")
                    elif v & v - 1 == 0 and self.live[a] <= {"Z"}:
                        self.o(f"btst #{v.bit_length() - 1},{x}")
                        self.cc = frozenset("Z")
                        self.retest = None
                        return
                    else:
                        self.o(f"move.{z} {x},d7")
                        self.o(f"and.{z} #${v:x},d7")
                else:
                    e = self.source(i, a, s, n)
                    if e == "d7":
                        self.o(f"and.{z} {x},d7")
                    else:
                        self.o(f"move.{z} {e},d7")
                        self.o(f"and.{z} {x},d7")
                self.cc, self.retest = ALL, None
                return
            if m == "cmp":
                if v == 0:
                    self.o(f"tst.{z} {x}")
                    self.cc, self.retest = ALL, (x, n, ALL)
                    return
                if v is not None and n == 4 and -128 <= s32(v) <= 127:
                    self.o(f"moveq #{s32(v)},d7")
                    self.o(f"cmp.l d7,{x}")
                else:
                    self.o(f"cmp.{z} {f'#${v:x}' if v is not None else self.source(i, a, s, n)},{x}")
                self.cc, self.retest = ALL, None
                return
            if m in ("add", "sub"):
                if v is not None:
                    w = s32(v) if n == 4 else v - (1 << 8 * n) if v >> 8 * n - 1 else v
                    if w == -(1 << 8 * n - 1):
                        self.o(f"{m}.{z} #${v:x},{x}")
                    elif self.live[a] & {"C", "O"}:
                        self.o(f"{m}{'q' if 1 <= w <= 8 else ''}.{z} #{w if 1 <= w <= 8 else f'${v:x}'},{x}")
                    else:
                        self.plus(x, w if m == "add" else -w, z)
                    if not v:
                        self.o(f"tst.{z} {x}")
                    if n == 4:
                        k = v if m == "add" else -v
                        self.set(r, self.fresh(0, M32, old.const + k) if old.const is not None else Val(old.vn, old.off + k))
                    else:
                        self.set_part(r, n, 0)
                else:
                    self.o(f"{m}.{z} {self.source(i, a, s, n)},{x}")
                    self.set(r) if n == 4 else self.set_part(r, n, 0)
                self.result(i, d, n)
                self.xc = True
                return
            # and, or, xor
            op = {"xor": "eor"}.get(m, m)
            if v is not None:
                full = (1 << 8 * n) - 1
                if m == "and":
                    low = old.mask & ~old.val & full            # bits known to be 0
                    if v | low == full:                         # nothing to clear
                        if self.live[a]:
                            self.o(f"tst.{z} {x}")
                    elif n == 4 and -128 <= s32(v) <= 127:
                        self.o(f"moveq #{s32(v)},d7")
                        self.o(f"and.l d7,{x}")
                    elif n == 4 and v >> 16 == 0xFFFF and not self.live[a]:
                        self.o(f"and.w #${v & 0xFFFF:x},{x}")
                    elif n == 4 and v >> 16 == 0 and (low >> 16) == 0xFFFF and v and v < 0x8000:
                        self.o(f"and.w #${v:x},{x}")
                    else:
                        self.o(f"and.{z} #${v:x},{x}")
                    mask = old.mask | ~v & full
                    self.set(r, self.fresh(0, mask, old.val & v)) if n == 4 else self.set_part(r, n, 0, mask & full, old.val & v & full)
                else:
                    if n == 4 and -128 <= s32(v) <= 127:
                        self.o(f"moveq #{s32(v)},d7")
                        self.o(f"{op}.l d7,{x}")
                    elif n == 4 and v < 0x10000 and not self.live[a]:
                        self.o(f"{op}.w #${v:x},{x}")
                    else:
                        self.o(f"{op}.{z} #${v:x},{x}")
                    mask = old.mask & full | (v if m == "or" else 0)
                    val = (old.val | v if m == "or" else old.val ^ v) & mask
                    self.set(r, self.fresh(0, mask, val)) if n == 4 else self.set_part(r, n, 0, mask, val)
            else:
                e = self.source(i, a, s, n)
                if m == "xor" and not (e[0] == "d" and len(e) == 2):
                    self.o(f"move.{z} {e},d7")
                    e = "d7"
                self.o(f"{op}.{z} {e},{x}")
                o2 = self.reg[self.part(i, s)[0]] if s.type == X86_OP_REG and not self.part(i, s)[2] and self.part(i, s)[0] != "esp" else None
                if n == 4 and o2:
                    zeros = old.mask & ~old.val & o2.mask & ~o2.val if m != "and" else old.mask & ~old.val | o2.mask & ~o2.val
                    self.set(r, self.fresh(0, zeros, 0))
                else:
                    self.set(r) if n == 4 else self.set_part(r, n, 0)
            self.result(i, d, n, logic=True)
            return
        # memory first
        if s.type == X86_OP_IMM:
            t, v = self.imm(i, a, s, n)
            if v is None:
                raise Refused("arithmetic with a code address")
        else:
            q, _, h2 = self.part(i, s)
            v = self.known(q, n, h2) if q != "esp" and n < 4 else None
            t = None
        e = self.ea(i, a, d, n)
        self.retest = None
        if m in ("cmp", "test") and v is not None:
            if m == "cmp":
                self.o(f"tst.{z} {e}" if v == 0 else f"cmp.{z} #${v:x},{e}")
            elif v == (1 << 8 * n) - 1:
                self.o(f"tst.{z} {e}")
            elif n == 4 and -128 <= s32(v) <= 127:
                self.o(f"moveq #{s32(v)},d7")
                self.o(f"and.l {e},d7")
            else:
                self.o(f"move.{z} {e},d7")
                self.o(f"and.{z} #${v:x},d7")
            self.cc = ALL
            return
        if m in ("cmp", "test"):
            if self.part(i, s)[2]:
                self.o(f"move.w {R68[self.part(i, s)[0]]},-(a7)")
                self.o(f"move.b {e},d7")
                self.o(f"{'cmp' if m == 'cmp' else 'and'}.b (a7)+,d7")
                self.cc = ALL
                return
            self.o(f"move.{z} {e},d7")
            self.o(f"{'cmp' if m == 'cmp' else 'and'}.{z} {R68[self.part(i, s)[0]]},d7")
            self.cc = ALL
            return
        op = {"xor": "eor"}.get(m, m)
        if v is not None:
            w = v - (1 << 8 * n) if v >> 8 * n - 1 else v
            if m in ("add", "sub") and 1 <= w <= 8:
                self.o(f"{m}q.{z} #{w},{e}")
            elif m in ("add", "sub") and -8 <= w <= -1 and not self.live[a] & {"C", "O"}:
                self.o(f"{'subq' if m == 'add' else 'addq'}.{z} #{-w},{e}")
            else:
                self.o(f"{op}.{z} #${v:x},{e}")
        else:
            self.o(f"{op}.{z} {self.source(i, a, s, n)},{e}")
        self.cc = ALL
        self.xc = m in ("add", "sub")

    def alu_high(self, i, a, ops, m, r):
        """Operations on ah, bh, ch, dh."""
        d, s = ops
        x = R68[r]
        v = self.imm(i, a, s, 1)[1] if s.type == X86_OP_IMM else None
        if s.type == X86_OP_REG:
            q, _, h2 = self.part(i, s)
            v = self.known(q, 1, h2)
        if v is None and s.type == X86_OP_REG and h2 and s.reg != d.reg:
            y = R68[q]
            if m in ("xor", "or", "add", "sub") and not self.live[a]:
                self.o(f"move.w {y},d7")
                self.o("clr.b d7")
                self.o(f"{'eor' if m == 'xor' else m}.w d7,{x}")
                return self.set_part(r, 1, 8)
            self.o(f"move.w {x},-(a7)")
            self.o(f"move.w {y},-(a7)")
            self.o("move.b 2(a7),d7")
            if m == "xor":
                raise Refused("flags of xor of two high bytes")
            self.o(f"{'and' if m == 'test' else m}.b (a7),d7")
            self.o("addq.l #4,a7")
            self.cc, self.retest = ALL, None
            if m not in ("cmp", "test"):
                if self.live[a]:
                    raise Refused("flags of two high bytes")
                self.store_high(r)
                self.set_part(r, 1, 8)
            return
        if m == "test" and v is not None:
            self.o(f"move.w {x},d7")
            self.o(f"and.w #${v << 8:x},d7")
            self.cc, self.retest = ALL, None
            return
        if m in ("cmp", "test", "or", "and") and (s.type == X86_OP_REG and s.reg == d.reg and m != "cmp" or m == "cmp" and v == 0):
            self.o(f"move.w {x},d7")
            self.o("lsr.w #8,d7")
            self.o("tst.b d7")
            self.cc, self.retest = ALL, None
            return
        e = f"#${v:x}" if v is not None else self.ea(i, a, s, 1) if s.type == X86_OP_MEM else "d7" if h2 else R68[q]
        if m in ("and", "or", "xor") and v is not None and not self.live[a]:
            w = v << 8 | (0xFF if m == "and" else 0)
            self.o(f"{'eor' if m == 'xor' else m}.w #${w:x},{x}")
            return self.set_part(r, 1, 8)
        self.o(f"move.w {x},d7")
        self.o("lsr.w #8,d7")
        if m == "test":
            self.o(f"and.b {e},d7")
        elif m == "xor" and e[0] != "d" and e[0] != "#":
            raise Refused("xor of a high byte with memory")
        else:
            self.o(f"{'eor' if m == 'xor' else m}.b {e},d7")
        self.cc, self.retest = ALL, None
        if m in ("cmp", "test"):
            return
        if self.live[a]:
            self.o("move.w ccr,-(a7)")
            self.store_high(r)
            self.o("move.w (a7)+,ccr")
            self.cc = ALL
        else:
            self.store_high(r)
        self.set_part(r, 1, 8)

    def i_add(self, i, a, ops): self.alu(i, a, ops, "add")
    def i_sub(self, i, a, ops): self.alu(i, a, ops, "sub")
    def i_cmp(self, i, a, ops): self.alu(i, a, ops, "cmp")
    def i_and(self, i, a, ops): self.alu(i, a, ops, "and")
    def i_or(self, i, a, ops): self.alu(i, a, ops, "or")
    def i_xor(self, i, a, ops): self.alu(i, a, ops, "xor")
    def i_test(self, i, a, ops): self.alu(i, a, ops[::-1] if ops[0].type == X86_OP_IMM else ops, "test")

    def carry_x(self):
        """The 68030's X flag as the carry."""
        if self.xc:
            return
        if "C" not in self.cc:
            raise Refused("the carry is gone")
        self.o("scs d7")
        self.o("add.b d7,d7")
        self.xc = True

    def adcsbb(self, i, a, ops, m):
        d, s = ops
        n, z = d.size, SZ[d.size]
        if m == "subx" and d.type == s.type == X86_OP_REG and d.reg == s.reg:
            r, _, high = self.part(i, d)
            if high:
                raise Refused("a high byte")
            if "C" in self.cc:
                self.o(f"scs {R68[r]}")
                if n > 1:
                    self.o(f"ext{'b.l' if n == 4 else '.w'} {R68[r]}")
            elif self.xc:
                self.o(f"subx.{z} {R68[r]},{R68[r]}")
            else:
                raise Refused("the carry is gone")
            if self.live[a]:
                raise Refused("flags after sbb r, r")
            return self.set(r) if n == 4 else self.set_part(r, n, 0)
        self.carry_x()
        if d.type == X86_OP_REG:
            r, _, high = self.part(i, d)
            if high or r == "esp":
                raise Refused("a high byte")
            k = self.source(i, a, s, n)
            if not (k[0] == "d" and len(k) == 2):
                if k[0] == "#" and n == 4 and -128 <= s32(int(k[2:], 16)) <= 127:
                    self.o(f"moveq #{s32(int(k[2:], 16))},d7")
                else:
                    self.o(f"move.{z} {k},d7")
                k = "d7"
            self.o(f"{m}.{z} {k},{R68[r]}")
            self.set(r) if n == 4 else self.set_part(r, n, 0)
        else:
            e = self.ea(i, a, d, n)
            k = self.source(i, a, s, n)
            # into d7, and the other operand has to be a register
            if k[0] == "#":
                j = self.lru()
                self.addr[j] = None
                self.o(f"movea.l d0,a{j}")
                self.o(f"move.{z} {k},d0")
                self.o(f"move.{z} {e},d7")
                self.o(f"{m}.{z} d0,d7")
                self.o(f"move.l a{j},d0" if False else f"exg d0,a{j}")
            else:
                self.o(f"move.{z} {e},d7")
                self.o(f"{m}.{z} {k},d7")
            self.xc = True
            if self.live[a] - {"C"}:
                raise Refused("flags after adc to memory")
            c = self.cc
            self.o(f"movem.l d7,-(a7)" if False else f"move.{z} d7,{e}")
            self.xc = True
            self.cc = frozenset()
            if self.live[a]:
                pass                            # the carry is still in X
            self.retest = None
            return
        self.cc, self.xc, self.retest = frozenset("CSO"), True, (R68[r], n, frozenset("ZS"))

    def i_adc(self, i, a, ops): self.adcsbb(i, a, ops, "addx")
    def i_sbb(self, i, a, ops): self.adcsbb(i, a, ops, "subx")

    def incdec(self, i, a, ops, by):
        d = ops[0]
        n, z = d.size, SZ[d.size]
        if "C" in self.live[a]:
            raise Refused("the carry must survive inc or dec")
        m = "addq" if by > 0 else "subq"
        if d.type == X86_OP_REG:
            r, _, high = self.part(i, d)
            if r == "esp":
                return self.move_esp(by)
            if high:
                self.o(f"{'add' if by > 0 else 'sub'}.w #$100,{R68[r]}")
                self.set_part(r, 1, 8)
                self.cc, self.retest = frozenset("SO"), (R68[r] + "h", 1, frozenset("ZS"))
                return
            old = self.reg[r]
            self.o(f"{m}.{z} #1,{R68[r]}")
            if n == 4:
                self.set(r, self.fresh(0, M32, old.const + by) if old.const is not None else Val(old.vn, old.off + by))
            else:
                self.set_part(r, n, 0)
        else:
            self.o(f"{m}.{z} #1,{self.ea(i, a, d, n)}")
        self.result(i, d, n, flags="ZSO")

    def i_inc(self, i, a, ops): self.incdec(i, a, ops, 1)
    def i_dec(self, i, a, ops): self.incdec(i, a, ops, -1)

    def unary(self, i, a, ops, m):
        d = ops[0]
        n = d.size
        if d.type == X86_OP_REG:
            r, _, high = self.part(i, d)
            if high:
                self.o(f"move.w {R68[r]},d7")
                self.o("lsr.w #8,d7")
                self.o(f"{m}.b d7")
                self.store_high(r)
                if self.live[a] and m == "neg":
                    raise Refused("flags of a high byte")
                return self.set_part(r, 1, 8)
            self.o(f"{m}.{SZ[n]} {R68[r]}")
            self.set(r) if n == 4 else self.set_part(r, n, 0)
        else:
            self.o(f"{m}.{SZ[n]} {self.ea(i, a, d, n)}")
        if m == "neg":
            self.result(i, d, n)
            self.xc = True

    def i_neg(self, i, a, ops): self.unary(i, a, ops, "neg")
    def i_not(self, i, a, ops): self.unary(i, a, ops, "not")

    # shifts
    def shift(self, i, a, ops, m):
        d, s = ops if len(ops) == 2 else (ops[0], None)
        n, z = d.size, SZ[d.size]
        op = {"shl": "lsl", "sal": "lsl", "shr": "lsr", "sar": "asr", "rol": "rol", "ror": "ror", "rcl": "roxl", "rcr": "roxr"}[m]
        c = 1 if s is None else (s.imm & 31) if s.type == X86_OP_IMM else None
        if op[:3] == "rox":
            self.carry_x()
        mem = d.type == X86_OP_MEM
        if mem:
            e = self.ea(i, a, d, n)
            if c == 1 and n == 2:
                self.o(f"{op}.w {e}")
                self.cc, self.xc, self.retest = frozenset("CZS"), op[:2] != "ro" or op[:3] == "rox", None
                return
            if c is None and op[:3] == "rox":
                raise Refused("rotate through the carry by cl")
            j = None
            x = "d7"
            if c is None or c > 8:
                j = self.lru()                  # a second scratch register
                self.lock.add(j)
                self.addr[j] = None
                self.o(f"movea.l d0,a{j}" if e else "")
                if e.endswith("(a%d)" % j):
                    raise Refused("no address register left")
                self.o(f"move.{z} {e},d0" if False else f"move.{z} {e},d7")
                if c is None:
                    self.o("moveq #31,d0")
                    self.o("and.l d2,d0")
                else:
                    self.o(f"moveq #{c},d0")
                self.o(f"{op}.{z} d0,d7")
                if self.live[a]:
                    raise Refused("flags of a shift in memory by many bits")
                self.o(f"exg d0,a{j}")
                self.o(f"move.{z} d7,{e}")
                self.retest = None
                return
            self.o(f"move.{z} {e},d7")
            self.shift_by(op, z, c, "d7", n)
            if "C" in self.live[a]:
                self.xc = True
                raise Refused("the carry of a shift in memory")
            self.o(f"move.{z} d7,{e}")
            self.cc, self.retest = frozenset("ZS"), None
            return
        r, _, high = self.part(i, d)
        if high:
            if c is None and not self.live[a] and r == "ecx" and op == "lsr":        # ch by cl
                k = self.lru()
                self.addr[k] = None
                self.o(f"movea.l d0,a{k}")
                self.o("move.w d2,d0")
                self.o("lsr.w #8,d0")
                self.o("moveq #31,d7")
                self.o("and.l d2,d7")
                self.o("lsr.b d7,d0")
                self.store_high(r, "d0")
                self.o(f"move.l a{k},d0")
                self.cc, self.xc, self.retest = frozenset(), False, None
                return self.set_part(r, 1, 8)
            if c is None and not self.live[a] and r != "ecx" and op in ("lsl", "lsr"):
                self.o("move.l d2,-(a7)")
                self.o("and.w #31,d2")
                self.o(f"move.w {R68[r]},d7")
                self.o("lsr.w #8,d7")
                self.o(f"{op}.b d2,d7")
                self.store_high(r)
                self.o("move.l (a7)+,d2")
                self.cc, self.retest = frozenset(), None
                return self.set_part(r, 1, 8)
            if c is None or self.live[a]:
                raise Refused("shift of a high byte")
            self.o(f"move.w {R68[r]},d7")
            if op == "lsr":
                self.o("lsr.w #8,d7")
                self.o(f"lsr.b #{c},d7")
            elif op == "lsl":
                self.o("lsr.w #8,d7")
                self.o(f"lsl.b #{c},d7")
            else:
                raise Refused("shift of a high byte")
            self.store_high(r)
            return self.set_part(r, 1, 8)
        x, old = R68[r], self.reg[r]
        if c is None:
            if op[:3] == "rox":
                raise Refused("rotate through the carry by cl")
            k = self.known("ecx", 1, 0)
            if self.reg["ecx"].mask & 0xE0 == 0xE0 and not self.reg["ecx"].val & 0xE0 and self.reg["ecx"].mask & 0xFF == 0xFF:
                self.o(f"moveq #{k},d7")
            else:
                self.o("moveq #31,d7")
                self.o("and.l d2,d7")
            if op == "asr" and n == 4 and False:
                pass
            self.o(f"{op}.{z} d7,{x}")
            self.cc, self.xc = frozenset(), False
            self.retest = (x, n, frozenset("ZS"))
            self.set(r) if n == 4 else self.set_part(r, n, 0)
            self.retest = None
            if self.live[a]:
                self.retest = (x, n, frozenset("ZS"))
            return
        if not c:
            return
        self.shift_by(op, z, c, x, n)
        exact = self.exact
        full = (1 << 8 * n) - 1
        if n == 4 and op in ("lsl", "lsr"):
            mask = (old.mask << c | (1 << c) - 1) & M32 if op == "lsl" else old.mask >> c | ~(M32 >> c) & M32
            val = old.val << c & M32 if op == "lsl" else old.val >> c
            self.set(r, self.fresh(0, mask, val))
        elif n == 4 and op == "asr":
            self.set(r, self.fresh(0, 0, 0, sx=c >= 16 or old.sx))
        else:
            self.set(r) if n == 4 else self.set_part(r, n, 0)
        self.result(i, d, n, flags="CZS" if exact and op[:2] != "ro" else "C" if exact else "")
        if not exact:
            self.retest = (x, n, frozenset("ZS")) if op[:2] != "ro" else None
        self.xc = exact and op not in ("rol", "ror")

    def shift_by(self, op, z, c, x, n):
        """x = x op c.  self.exact: the condition codes are those of the shift."""
        self.exact = True
        if op == "lsl" and c == 1:
            self.o(f"add.{z} {x},{x}")
        elif op == "lsl" and c == 2 and z == "l" and False:
            pass
        elif n == 4 and c == 16 and op in ("lsl", "lsr", "asr", "rol", "ror"):
            self.exact = False
            if op == "lsl":
                self.o(f"swap {x}")
                self.o(f"clr.w {x}")
            elif op == "lsr":
                self.o(f"clr.w {x}")
                self.o(f"swap {x}")
            elif op == "asr":
                self.o(f"swap {x}")
                self.o(f"ext.l {x}")
            else:
                self.o(f"swap {x}")
        elif op == "asr" and c == 31 and n == 4:
            self.exact = False
            self.o(f"add.l {x},{x}")
            self.o(f"subx.l {x},{x}")
        elif c <= 8:
            self.o(f"{op}.{z} #{c},{x}")
        elif x == "d7":
            self.o(f"{op}.{z} #8,{x}")
            c -= 8
            while c > 0:
                self.o(f"{op}.{z} #{min(c, 8)},{x}")
                c -= 8
        elif n == 4 and op in ("asr", "lsr") and c > 16 and c <= 24:
            self.exact = False
            if op == "asr":
                self.o(f"swap {x}")
                self.o(f"ext.l {x}")
            else:
                self.o(f"clr.w {x}")
                self.o(f"swap {x}")
            self.o(f"{op}.{'w' if op == 'lsr' else 'l'} #{c - 16},{x}")
        else:
            self.o(f"moveq #{c},d7")
            self.o(f"{op}.{z} d7,{x}")

    def i_shl(self, i, a, ops): self.shift(i, a, ops, "shl")
    def i_sal(self, i, a, ops): self.shift(i, a, ops, "shl")
    def i_shr(self, i, a, ops): self.shift(i, a, ops, "shr")
    def i_sar(self, i, a, ops): self.shift(i, a, ops, "sar")
    def i_rol(self, i, a, ops): self.shift(i, a, ops, "rol")
    def i_ror(self, i, a, ops): self.shift(i, a, ops, "ror")
    def i_rcl(self, i, a, ops): self.shift(i, a, ops, "rcl")
    def i_rcr(self, i, a, ops): self.shift(i, a, ops, "rcr")

    def double(self, i, a, ops, left):
        d, s, k = ops
        if d.type != X86_OP_REG or d.size != 4:
            raise Refused("a double shift that is not of a register's 32 bits")
        r, q = i.reg_name(d.reg), i.reg_name(s.reg)
        x, y = R68[r], R68[q]
        if k.type != X86_OP_IMM:                # by cl
            if "ecx" in (r, q) or self.live[a]:
                raise Refused("a double shift of ecx by cl")
            self.o("moveq #31,d7")
            self.o("and.l d2,d7")
            self.o(f"beq.s .z{a:x}")
            self.o(f"{'lsl' if left else 'lsr'}.l d7,{x}")
            if left:
                self.o(f"bfextu {y}{{0:d7}},d7")
                self.o(f"or.l d7,{x}")
            else:
                self.o(f"bfins {y},{x}{{0:d7}}")
            self.label(f".z{a:x}")
            self.set(r)
            self.cc, self.xc, self.retest = frozenset(), False, None
            return
        c = k.imm & 31
        if c == 16:
            if left:
                self.o(f"swap {x}")
                self.o(f"swap {y}")
                self.o(f"move.w {y},{x}")
                self.o(f"swap {y}")
            else:
                self.o(f"move.w {y},{x}")
                self.o(f"swap {x}")
        elif left:                              # the upper c bits of y come in below
            self.o(f"bfextu {y}{{0:{c}}},d7")
            if c <= 8:
                self.o(f"lsl.l #{c},{x}")
                self.o(f"or.l d7,{x}")
            else:
                j = self.lru()
                self.addr[j] = None
                self.o(f"movea.l d7,a{j}")
                self.o(f"moveq #{c},d7")
                self.o(f"lsl.l d7,{x}")
                self.o(f"move.l a{j},d7")
                self.o(f"or.l d7,{x}")
        else:                                   # the lower c bits of y come in above
            if c <= 8:
                self.o(f"lsr.l #{c},{x}")
            else:
                self.o(f"moveq #{c},d7")
                self.o(f"lsr.l d7,{x}")
            self.o(f"bfins {y},{x}{{0:{c}}}")
        self.set(r)
        self.cc, self.retest = frozenset(), (x, 4, frozenset("ZS"))

    def i_shld(self, i, a, ops): self.double(i, a, ops, True)
    def i_shrd(self, i, a, ops): self.double(i, a, ops, False)

    # multiplication and division
    def narrow(self, r):
        """Which 16-bit range a register's 32 bits are known to be in."""
        v = self.reg[r]
        z = v.mask & ~v.val
        return "u" if z >> 16 == 0xFFFF and not z & 0x8000 else "us" if z >> 15 == 0x1FFFF else "s" if v.sx else ""

    def i_imul(self, i, a, ops):
        if self.live[a]:
            raise Refused("flags of a multiplication")
        n = ops[0].size
        if len(ops) == 1:
            if n == 4:
                e = self.source(i, a, ops[0], 4)
                self.o(f"muls.l {e},d3:d0")
                self.set("eax")
                return self.set("edx")
            if n == 2:
                e = self.source(i, a, ops[0], 2)
                self.o(f"move.w {e},d7")
                self.o("muls.w d0,d7")
                self.o("move.w d7,d0")
                self.o("swap d7")
                self.o("move.w d7,d3")
                self.set_part("eax", 2, 0)
                return self.set_part("edx", 2, 0)
            e = self.source(i, a, ops[0], 1)
            if e != "d7":
                self.o(f"move.b {e},d7")
            self.o("ext.w d7")
            self.o("ext.w d0")
            self.o("muls.w d7,d0") if False else self.o("move.w d0,-(a7)")
            self.o("muls.w (a7)+,d7")
            self.o("move.w d7,d0")
            return self.set_part("eax", 2, 0)
        d = ops[0]
        r = self.part(i, d)[0]
        x = R68[r]
        src = ops[1]
        k = None
        if len(ops) == 3:
            k = self.imm(i, a, ops[2], n)[1]
            if k is None:
                raise Refused("multiplied by an address")
        if n == 2:
            if k is not None:
                e = self.source(i, a, src, 2)
                c = k & 0xFFFF
                w = times.lines(c - (c >> 15 << 16), x, "w", times.WORD)
                if w is not None:
                    if e != x:
                        self.o(f"move.w {e},{x}")
                    for line in w:
                        self.o(line)
                    return self.set_part(r, 2, 0)
                self.o(f"move.w {e},d7")
                self.o(f"muls.w #${k:x},d7")
            else:
                e = self.source(i, a, src, 2)
                self.o(f"move.w {e},d7")
                self.o(f"muls.w {x},d7")
            self.o(f"move.w d7,{x}")
            return self.set_part(r, 2, 0)
        if n != 4:
            raise Refused("imul")
        if k is not None:
            c = s32(k)
            q = i.reg_name(src.reg) if src.type == X86_OP_REG else None
            rng = self.narrow(q) if q else ""
            if q != r:
                self.o(f"move.l {self.source(i, a, src, 4)},{x}")
            short = "u" in rng and 0 <= c <= 0xFFFF or "s" in rng and -0x8000 <= c <= 0x7FFF
            w = times.lines(c, x, "l", times.WORD if short else times.LONG)
            if w is not None:
                for line in w:
                    self.o(line)
            elif "u" in rng and 0 <= c <= 0xFFFF:
                self.o(f"mulu.w #{c},{x}")
            elif short:
                self.o(f"muls.w #{c},{x}")
            else:
                self.o(f"muls.l #{c},{x}")
            return self.set(r)
        if src.type == X86_OP_REG:
            q = i.reg_name(src.reg)
            a1, a2 = self.narrow(r), self.narrow(q)
            if "u" in a1 and "u" in a2:
                self.o(f"mulu.w {R68[q]},{x}")
                return self.set(r)
            if "s" in a1 and "s" in a2:
                self.o(f"muls.w {R68[q]},{x}")
                return self.set(r)
        self.o(f"muls.l {self.source(i, a, src, 4)},{x}")
        self.set(r)

    def i_mul(self, i, a, ops):
        if self.live[a]:
            raise Refused("flags of a multiplication")
        n = ops[0].size
        e = self.source(i, a, ops[0], n)
        if n == 4:
            self.o(f"mulu.l {e},d3:d0")
            self.set("eax")
            return self.set("edx")
        if n == 2:
            self.o(f"move.w {e},d7")
            self.o("mulu.w d0,d7")
            self.o("move.w d7,d0")
            self.o("swap d7")
            self.o("move.w d7,d3")
            self.set_part("eax", 2, 0)
            return self.set_part("edx", 2, 0)
        if e != "d7":
            self.o("moveq #0,d7")
            self.o(f"move.b {e},d7")
        else:
            self.o("and.w #$ff,d7")
        self.o("and.w #$ff,d0")
        self.o("mulu.w d0,d7")
        self.o("move.w d7,d0")
        self.set_part("eax", 2, 0)

    def i_idiv(self, i, a, ops):
        n = ops[0].size
        s = ops[0]
        if s.type == X86_OP_REG and i.reg_name(s.reg) in ("eax", "edx", "ax", "dx", "al", "ah", "dl", "dh") and n > 1:
            raise Refused("divided by a part of itself")
        if n == 4:
            e = self.source(i, a, s, 4)
            self.o(f"{'divsl' if a in self.short else 'divs'}.l {e},d3:d0")
            self.set("eax")
            return self.set("edx")
        if n == 2:
            e = self.source(i, a, s, 2)
            self.o("move.w d3,d7")
            self.o("swap d7")
            self.o("move.w d0,d7")
            self.o(f"divs.w {e},d7")
            self.o("move.w d7,d0")
            self.o("swap d7")
            self.o("move.w d7,d3")
            self.set_part("eax", 2, 0)
            return self.set_part("edx", 2, 0)
        raise Refused("idiv of 8 bits")

    def i_div(self, i, a, ops):
        n = ops[0].size
        s = ops[0]
        if s.type == X86_OP_REG and i.reg_name(s.reg) in ("eax", "edx", "ax", "dx", "al", "ah") and n > 1:
            raise Refused("divided by a part of itself")
        if n == 4:
            e = self.source(i, a, s, 4)
            zero = self.known("edx", 4, 0) == 0
            self.o(f"{'divul' if zero else 'divu'}.l {e},d3:d0")
            self.set("eax")
            return self.set("edx")
        if n == 2:
            e = self.source(i, a, s, 2)
            self.o("move.w d3,d7")
            self.o("swap d7")
            self.o("move.w d0,d7")
            self.o(f"divu.w {e},d7")
            self.o("move.w d7,d0")
            self.o("swap d7")
            self.o("move.w d7,d3")
            self.set_part("eax", 2, 0)
            return self.set_part("edx", 2, 0)
        # al = ax / s, ah = the rest
        e = self.source(i, a, s, 1)
        if e != "d7":
            self.o("moveq #0,d7")
            self.o(f"move.b {e},d7")
        else:
            self.o("and.w #$ff,d7")
        self.o("move.w d7,-(a7)")
        self.o("moveq #0,d7")
        self.o("move.w d0,d7")
        self.o("divu.w (a7)+,d7")
        self.o("move.b d7,d0")
        self.o("swap d7")
        self.store_high("eax")
        self.set_part("eax", 2, 0)

    # branches
    def jcc(self, i, a, m):
        t = i.operands[0].imm
        if m in ("loop", "jecxz"):
            if m == "loop":
                self.settle(4 if t in self.entries else 0)
                self.o("subq.l #1,d2")
                self.set("ecx")
                self.o(f"bne {self.target(t)}")
            else:
                self.settle(4 if t in self.entries else 0)
                self.o("tst.l d2")
                self.o(f"beq {self.target(t)}")
            return
        if m[1:] not in CC:
            raise Refused("parity")
        c, need = CC[m[1:]]
        self.want(set(need))
        self.settle(4 if t in self.entries else 0)
        if a in self.walks:
            self.later.append(a)
            return self.o(f"b{c} W_{a:05x}")
        self.o(f"b{c} {self.target(t)}")

    def setcc(self, i, a, m):
        if m[3:] not in CC:
            raise Refused("parity")
        c, need = CC[m[3:]]
        d = i.operands[0]
        if d.type == X86_OP_MEM:
            self.keepcc = True
            e = self.ea(i, a, d, 1)
            self.want(set(need))
            self.o(f"s{c} d7")
            self.o("neg.b d7")
            self.o(f"move.b d7,{e}")
            return
        r, _, high = self.part(i, d)
        self.want(set(need))
        if high:
            self.o(f"s{c} d7")
            self.o("neg.b d7")
            self.store_high(r)
            return self.set_part(r, 1, 8, 0xFE, 0)
        self.o(f"s{c} {R68[r]}")
        self.o(f"neg.b {R68[r]}")
        self.set_part(r, 1, 0, 0xFE, 0)

    def i_jmp(self, i, a, ops):
        if a in self.f.tables:
            base, targets = self.f.tables[a]
            mm = ops[0].mem
            self.settle()
            if mm.index and mm.scale == 4 and not mm.base:
                k, x = i.reg_name(mm.index), 2
            elif not mm.index:
                k, x = i.reg_name(mm.base), 0
            else:
                raise Refused("a switch of another kind")
            if any(t in self.entries for t in targets):
                raise Refused("a switch into a function")
            if x:
                self.o(f"move.w (.t{a:x},pc,{R68[k]}.l*2),d7")
            else:
                self.o(f"move.l {R68[k]},d7")
                self.o("lsr.l #1,d7")
                self.o(f"move.w (.t{a:x},pc,d7.l),d7")
            self.o(f"jmp (.t{a:x},pc,d7.w)")
            self.label(f".t{a:x}")
            for t in targets:
                self.o(f"dc.w {self.target(t)}-.t{a:x}")
            return
        if ops[0].type == X86_OP_IMM:
            return self.go(ops[0].imm)
        self.settle(4)
        e = self.source(i, a, ops[0], 4)
        k = self.lru()
        self.o(f"movea.l {e},a{k}")
        self.o(f"jmp (a{k})")

    def i_call(self, i, a, ops):
        if ops[0].type == X86_OP_IMM:
            t = ops[0].imm
            if t in self.skip:
                return
            self.want(TAKES.get(t, ""))
            self.settle()
            self.traps.add(t)
            self.o(f"bsr {self.fname(t)}")
            n = self.pops.get(t, 0)
        else:
            e = self.source(i, a, ops[0], 4)
            k = self.lru()
            self.o(f"movea.l {e},a{k}")
            self.settle()
            self.o(f"jsr (a{k})")
            n = 0
        self.calls()
        e = self.reg["esp"]
        self.reg["esp"] = Val(e.vn, e.off + n)
        if self.live[a] and ops[0].type == X86_OP_IMM and ops[0].imm in FLAGS:
            self.cc = frozenset(FLAGS[ops[0].imm])

    def i_ret(self, i, a, ops):
        self.pend -= 4 + (ops[0].imm if ops else 0)
        self.want(self.live[a])
        self.settle()
        self.o("rts")

    # DOS, the DOS extender and the ports: the Falcon's rt/falcon/*.s answer.  They keep every register but
    # d7, a0-a3 and those the PC's service gives back; the carry comes back in C.
    def i_int(self, i, a, ops):
        n = ops[0].imm
        if n not in (0x21, 0x31):
            raise Refused(f"interrupt {n:x}")
        self.traps.add(None)
        self.o(f"bsr rt_int{n:02x}")
        self.addr, self.retest = [None] * 4, None
        for r in ("eax", "ebx", "ecx", "edx", "esi", "edi")[:4 if n == 0x21 else 6]:
            self.set(r)
        self.cc, self.xc = frozenset("C"), True # and in X

    def i_in(self, i, a, ops):
        if ops[1].type != X86_OP_REG or ops[0].size != 1:
            raise Refused("a port by number")
        self.o("bsr rt_inb")
        self.addr, self.retest, self.cc, self.xc = [None] * 4, None, frozenset(), False
        self.set_part("eax", 1, 0)

    def i_out(self, i, a, ops):
        if ops[0].type != X86_OP_REG or ops[1].size != 1:
            raise Refused("a port by number")
        self.o("bsr rt_outb")
        self.addr, self.retest, self.cc, self.xc = [None] * 4, None, frozenset(), False

    def i_cli(self, i, a, ops): pass
    def i_sti(self, i, a, ops): pass

    def i_cmc(self, i, a, ops):
        self.want({"C"})
        self.o("move.w ccr,d7")
        self.o("eori.w #1,d7")
        self.o("move.w d7,ccr")
        self.cc, self.xc, self.retest = frozenset("C"), False, None

    def i_lsl(self, i, a, ops):                 # the data segment is flat
        r = i.reg_name(ops[0].reg)
        self.o(f"moveq #-1,{R68[r]}")
        self.set(r, self.fresh(0, M32, M32))

    def i_nop(self, i, a, ops): pass
    def i_cld(self, i, a, ops): pass
    def i_wait(self, i, a, ops): pass

    def i_les(self, i, a, ops):
        r = i.reg_name(ops[0].reg)
        self.o(f"move.l {self.ea(i, a, ops[1], 4)},{R68[r]}")
        self.set(r)

    def i_clc(self, i, a, ops):
        self.o("moveq #0,d7")
        self.cc, self.retest = frozenset("C"), None

    def i_stc(self, i, a, ops):
        self.o("moveq #-1,d7")
        self.o("add.b d7,d7")
        self.cc, self.xc, self.retest = frozenset("C"), True, None

    # strings: a0 and a1 go down, as the memory is reversed
    def string(self, i, a, w):
        op, rep = w[-1], next(({0xF2: "repne", 0xF3: "rep"}[b] for b in i.bytes[:-1] if b in (0xF2, 0xF3)), None)       # capstone does not name each
        n, m = {"b": 1, "w": 2, "d": 4}[op[-1]], op[:-1]
        z = SZ[n]
        self.addr = [None] * 4
        if rep:
            if m in ("movs", "stos"):
                self.traps.add(None)
                self.o(f"bsr rt_{m}{op[-1]}")
                for r in {"movs": ("esi", "edi", "ecx"), "stos": ("edi", "ecx")}[m]:
                    self.set(r)
                self.set("ecx", self.fresh(0, M32, 0))
                self.cc, self.xc = frozenset(), False
                return
            self.o(f"bsr rt_{'repe' if rep in ('repe', 'rep') else 'repne'}_{m}{op[-1]}")
            for r in {"scas": ("edi", "ecx"), "cmps": ("esi", "edi", "ecx")}[m]:
                self.set(r)
            self.cc, self.xc, self.retest = ALL, False, None
            return
        if m in ("movs", "lods", "cmps"):
            self.o("movea.l a5,a0")
            self.o("suba.l d4,a0")
        if m in ("movs", "stos", "scas", "cmps"):
            self.o("movea.l a5,a1")
            self.o("suba.l d5,a1")
        if m == "movs":
            self.o(f"move.{z} {-n}(a0),{-n}(a1)")
        elif m == "stos":
            self.o(f"move.{z} d0,{-n}(a1)")
        elif m == "lods":
            self.o(f"move.{z} {-n}(a0),d0")
            self.set("eax") if n == 4 else self.set_part("eax", n, 0)
        if m in ("movs", "lods"):
            self.o(f"addq.l #{n},d4")
        if m in ("movs", "stos"):
            self.o(f"addq.l #{n},d5")
        if m == "scas":
            self.o(f"addq.l #{n},d5")
            self.o(f"cmp.{z} {-n}(a1),d0")
        if m == "cmps":
            self.o(f"addq.l #{n},d4")
            self.o(f"addq.l #{n},d5")
            self.o(f"move.{z} {-n}(a0),d7")
            self.o(f"cmp.{z} {-n}(a1),d7")
        for r, ms in (("esi", ("movs", "lods", "cmps")), ("edi", ("movs", "stos", "scas", "cmps"))):
            if m in ms:
                v = self.reg[r]
                self.set(r, Val(v.vn, v.off + n) if v.const is None else self.fresh(0, M32, v.const + n))
        if m in ("scas", "cmps"):
            self.cc, self.retest = ALL, None
