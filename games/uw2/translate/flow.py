"""Every instruction of UW2.EXE that can be reached, found by following the code.

Starts at the program's entry, at the bodies of the 930 overlay stubs, at far
pointers the relocations give away, and at whatever a decoded instruction calls or
jumps to.  Switch tables are read from the two shapes Borland's compiler uses.  Bytes
nobody reaches are reported, not guessed at.  Target artefact: no DOS counterpart.
"""
import collections
import sys

from capstone import CS_ARCH_X86, CS_MODE_16, Cs
from capstone.x86 import X86_OP_IMM, X86_OP_MEM, X86_OP_REG

import asmunits
from image import EXEINFO, IMAGE, NSEG, Image

JCC = {"ja", "jae", "jb", "jbe", "je", "jne", "jg", "jge", "jl", "jle", "jo", "jno", "js", "jns",
       "jp", "jnp", "jcxz", "jecxz", "loop", "loope", "loopne"}


class Flow:
    def __init__(self, image=None):
        self.im = image or Image()
        self.cs = Cs(CS_ARCH_X86, CS_MODE_16)
        self.cs.detail = True
        self.insns = {}             # file offset -> capstone instruction
        self.unit = {}              # file offset -> Unit
        self.funcs = {}             # entry -> set of reasons
        self.labels = set()
        self.tables = {}            # jump site -> [targets]
        self.tablebytes = set()
        self.calls = {}             # call site -> ("near"|"far", target) or ("ind", None)
        self.unresolved = {}        # site -> why
        self.bad = {}
        self.code_units = [u for u in self.im.units if (u.overlay or u.flags & 1 or u.index in (3, 4)) and u.hi > u.lo]
        self.segmap = collections.defaultdict(list)
        for u in self.im.units:
            self.segmap[u.seg].append(u)
        self.work = []
        self.gapdone = set()
        self.targets = asmunits.targets(self.im)
        self.icalls = {}            # indirect call -> its possible targets

    # ---- addresses -------------------------------------------------------------
    def find_unit(self, a):
        for u in self.code_units:
            if u.lo <= a < u.hi:
                return u
        return None

    def far(self, seg, off, overlay_site):
        """File offset of a far pointer; `seg` is V in an overlay, a segment elsewhere."""
        if overlay_site:
            if seg % 8 or seg // 8 >= len(self.im.info):
                return None
            u = self.im.units[seg // 8]
            seg = u.seg
        for u in self.segmap.get(seg, ()):
            if u.overlay:
                return u.stubs.get(off)
        return IMAGE + seg * 16 + off

    def add(self, a, why, func=False):
        if func:
            self.funcs.setdefault(a, set()).add(why)
        self.labels.add(a)
        if a not in self.insns:
            self.work.append(a)

    # ---- walking ---------------------------------------------------------------
    def run(self):
        while self.work:
            a = self.work.pop()
            if a in self.insns:
                continue
            u = self.find_unit(a)
            if u is None:
                self.bad[a] = "outside code"
                continue
            if a in asmunits.HANDS:
                self.unit[a] = u
                continue
            self.block(a, u)

    def decode(self, a):
        for i in self.cs.disasm(self.im.data[a:a + 16], a, 1):
            return i
        return None

    def block(self, a, u):
        hist = []
        while a not in self.insns:
            if not u.lo <= a < u.hi:
                self.bad[a] = "ran out of its unit"
                return
            i = self.decode(a)
            if i is None:
                self.bad[a] = "undecodable " + self.im.data[a:a + 6].hex()
                return
            self.insns[a] = i
            self.unit[a] = u
            hist.append(i)
            m = i.mnemonic
            nxt = a + i.size
            if m in JCC:
                self.add(self.near(i, u), "jcc")
            elif m == "jmp":
                op = i.operands[0]
                if op.type == X86_OP_IMM:
                    self.add(self.near(i, u), "jmp")
                elif a in self.targets:
                    self.tables[a] = self.targets[a]
                    for t in self.tables[a]:
                        self.add(t, f"jump {a:05x}")
                elif u.index == 4 and op.type == X86_OP_MEM and op.mem.disp == 0x24F4:
                    self.tables[a] = [asmunits.DISPATCH]
                    self.add(asmunits.DISPATCH, "tokens", True)
                else:
                    self.switch(i, u, hist)
                return
            elif m == "ljmp":
                self.farop(i, u, "ljmp")
                return
            elif m == "call":
                op = i.operands[0]
                if op.type == X86_OP_IMM:
                    t = self.near(i, u)
                    self.calls[a] = ("near", t)
                    self.add(t, f"near call {a:05x}", True)
                elif u.index == 4 and op.type == X86_OP_MEM and op.mem.disp == 0x24F4:
                    self.calls[a] = ("near", asmunits.DISPATCH)
                    self.add(asmunits.DISPATCH, "tokens", True)
                else:
                    self.calls[a] = ("ind", None)
                    if a in self.targets:
                        self.icalls[a] = self.targets[a]
                        for t in self.targets[a]:
                            self.add(t, f"call {a:05x}", True)
            elif m == "lcall":
                self.farop(i, u, "lcall")
                if self.calls.get(a, (0, 0))[1] in NORETURN:
                    return
            elif m in ("ret", "retf", "iret"):
                return
            elif m == "int" and (i.operands[0].imm == 0x20 or i.operands[0].imm == 2 and u.index in self.HAND):
                return                  # INT 2 is the authors' mark for "cannot happen"
            a = nxt

    def near(self, i, u):
        """Target of a near transfer: IP wraps in the unit's segment."""
        t = (i.operands[0].imm - u.base) & 0xFFFF
        return u.base + t

    def farop(self, i, u, kind):
        a = i.address
        if len(i.operands) == 2 and i.operands[0].type == X86_OP_IMM:
            seg, off = i.operands[0].imm & 0xFFFF, i.operands[1].imm & 0xFFFF
            site = a + 3
            if u.overlay:
                if site not in u.relocs:
                    self.unresolved[a] = "far target without a fixup"
                    return
            elif site not in self.im.relocs:
                self.unresolved[a] = "far target without a relocation"
                return
            t = self.far(seg, off, u.overlay)
            if t is None or self.find_unit(t) is None:
                self.unresolved[a] = f"far target {seg:x}:{off:x}"
                return
            self.calls[a] = ("far", t)
            self.add(t, f"{kind} {a:05x}", True)
        else:
            self.calls[a] = ("indfar", None)

    # ---- switches --------------------------------------------------------------
    def switch(self, i, u, hist):
        a = i.address
        op = i.operands[0]
        if op.type != X86_OP_MEM or op.mem.segment == 0 or i.reg_name(op.mem.segment) != "cs":
            self.unresolved[a] = "indirect jmp " + i.op_str
            return
        t = op.mem.disp & 0xFFFF
        # value list: mov cx,N / mov bx,LIST / mov ax,cs:[bx] / cmp ax,.. / je / add bx,2 / loop
        n = None
        prev = [self.insns.get(x) for x in range(a - 40, a)]
        prev = [p for p in prev if p]
        for p in prev[::-1]:
            if p.mnemonic == "mov" and p.op_str.startswith("cx, ") and op.mem.disp:
                v = p.operands[1]
                if v.type == X86_OP_IMM and t == self.list_at(prev) + 2 * v.imm:
                    n = v.imm
                    lst = self.list_at(prev)
                    self.tablebytes.update(range(u.base + lst, u.base + lst + 4 * n))
                    break
        if n is None:
            for p in prev[::-1]:
                if p.mnemonic == "cmp" and p.operands[1].type == X86_OP_IMM and p.operands[0].type == X86_OP_REG:
                    n = (p.operands[1].imm & 0xFFFF) + 1
                    nx = self.insns.get(p.address + p.size)
                    if nx is not None and nx.mnemonic == "jae":
                        n -= 1
                    self.tablebytes.update(range(u.base + t, u.base + t + 2 * n))
                    break
        if n is None:
            n = EXTENTS.get(a)
            if n is None:
                self.unresolved[a] = "switch without an extent " + i.op_str
                return
            self.tablebytes.update(range(u.base + t, u.base + t + 2 * n))
        out = []
        for k in range(n):
            x = u.base + self.im.u16(u.base + t + 2 * k)
            if not u.lo <= x < u.hi:
                self.unresolved[a] = f"switch entry {k} of {n} leaves the unit"
                return
            out.append(x)
        self.tables[a] = out
        for x in out:
            self.add(x, f"switch {a:05x}")

    def list_at(self, prev):
        for p in prev[::-1]:
            if p.mnemonic == "mov" and p.op_str.startswith("bx, ") and p.operands[1].type == X86_OP_IMM:
                return p.operands[1].imm & 0xFFFF
        return -99999

    # ---- pointers in data and in immediates ------------------------------------
    def seeds(self, startup=False):
        im = self.im
        if startup:
            self.add(IMAGE + im.cs * 16 + im.ip, "entry", True)
        for u in im.units:
            for so, t in u.stubs.items():
                self.add(t, f"stub {u.index}+{so:x}", True)
        for a in asmunits.ENTRIES:
            self.add(a, "asm entry", True)
        for n, a in im.drvtable.items():
            self.add(a, f"sound driver {n}", True)
        for a in asmunits.OVERFLOW.values():
            self.add(a, "quotient overflow")

    HAND = (3, 4, 23, 24, 48, NSEG) # hand-written modules: data lies between their code
    ASM_UNITS = (24, 48)            # of these replaced as a whole, not translated

    def gaps(self):
        """Decode what nobody calls directly: a C unit is functions end to end."""
        added = 0
        for u in self.code_units:
            if u.index in self.HAND or u.index == RTL:
                continue            # of the library only what somebody calls
            a = u.lo
            while a < u.hi:
                if a in self.insns:
                    a += self.insns[a].size
                elif a in asmunits.COMPILED:
                    a = asmunits.COMPILED[a]
                elif a in self.tablebytes:
                    a += 1
                elif self.im.data[a:a + 3] == b"\x55\x8b\xec" or self.im.data[a] == 0xC8 or self.after_return(a, u):
                    self.add(a, "gap", True)
                    self.run()
                    added += 1
                else:
                    a += 1
        return added

    def after_return(self, a, u):
        """A gap that begins right behind a return, but for one byte of padding, is a function."""
        d = self.im.data
        for k in (1, 2, 3, 4):
            i = self.insns.get(a - k)
            if i is not None:
                return (i.mnemonic in ("ret", "retf", "iret") and i.size in (k, k - 1) and d[a] != 0
                        and all(x == 0 for x in d[a - k + i.size:a]))
        return False

    def pointer_words(self):
        """Relocated words that name a code segment, outside decoded instructions."""
        covered = set()
        for a, i in self.insns.items():
            covered.update(range(a, a + i.size))
        code = {u.seg for u in self.code_units}
        for r in sorted(self.im.relocs):
            if r in covered:
                continue
            seg = self.im.u16(r)
            if seg in code:
                off = self.im.u16(r - 2)
                yield r - 2, seg, off, self.far(seg, off, False)


NORETURN = set()
RTL = 6                                 # Borland's library

EXTENTS = {}


def main():
    f = Flow()
    f.seeds()
    f.run()
    print('gap functions', f.gaps())
    import pickle
    print("instructions", len(f.insns), "functions", len(f.funcs), "switches", len(f.tables))
    print("bad", len(f.bad), [(hex(a), w) for a, w in list(f.bad.items())[:20]])
    print("unresolved", len(f.unresolved))
    for a, w in sorted(f.unresolved.items())[:60]:
        print(f"  {a:05x} {w}")
    ind = collections.Counter(k for k, t in f.calls.values())
    print(ind)
    cov = set()
    for a, i in f.insns.items():
        cov.update(range(a, a + i.size))
    for u in f.code_units:
        miss = [x for x in range(u.lo, u.hi) if x not in cov and x not in f.tablebytes]
        if len(miss) > 8:
            runs = []
            for x in miss:
                if runs and runs[-1][1] == x:
                    runs[-1][1] = x + 1
                else:
                    runs.append([x, x + 1])
            runs = [r for r in runs if r[1] - r[0] > 2]
            print(f"unit {u.index} seg {u.seg:04x} missing {len(miss)} of {u.hi-u.lo}:", " ".join(f"{a:05x}+{b-a}" for a, b in runs[:14]))
    starts = {}
    for a, i in f.insns.items():
        starts.setdefault(a, i)
    owner = {}
    over = 0
    for a, i in f.insns.items():
        for x in range(a, a + i.size):
            if x in owner:
                over += 1
            owner[x] = a
    print("overlapping bytes", over)
    # a relocated word has to be an immediate or the segment of a far target
    odd = []
    rel = set(f.im.relocs)
    for u in f.im.units:
        if u.overlay:
            rel |= u.relocs
    for r in sorted(rel):
        a = owner.get(r)
        if a is not None:
            i = f.insns[a]
            if owner.get(r + 1) != a or r + 2 != a + i.size:
                odd.append((r, a, i.mnemonic, i.op_str))
    print("relocations across instructions", len(odd), [(hex(r), hex(a), m, o) for r, a, m, o in odd[:20]])
    print("relocations outside code units' instructions", sum(1 for r in rel if r not in owner and f.find_unit(r)))
    ptr = list(f.pointer_words())
    print("pointer words", len(ptr))
    for p in ptr[:0]:
        print(f"  {p[0]:05x}: {p[1]:04x}:{p[2]:04x} -> {p[3] and hex(p[3])} {'known' if p[3] in f.insns else ''}")
    return f


if __name__ == "__main__":
    main()
