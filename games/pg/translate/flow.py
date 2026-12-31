"""Every instruction of PANZER.EXE that can be reached, and the way between them.

    flow = flow.load()              cached in build/translate/flow.bin
    flow.insns[v] -> I              v is a vaddr, as in the port's sub_ names

Code is followed from the entry point, from re/seeds.txt and from every address of code that the program itself
holds: a relocated long in object 2, or a relocated immediate.  A switch goes through a table of relocated longs in
object 1.  The two sound drivers (drivers.py) are followed from their own tables of functions; what else of them an
instruction names is data, but for the interrupt handlers.  `python translate/flow.py` prints what is not understood.  Target artefact: no DOS counterpart.
"""
import pickle
import re
import struct
import sys
from pathlib import Path

import drivers
import image

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "build/translate/flow.bin"
LO, HI = 0x10000, 0x80000
CODE = bytes(image.TEXT[LO:])
PROGRAM = 0x73000                           # behind it only the drivers
HAND = {drivers.V[k] + a: (drivers.V[k] + b, n) for k, h in drivers.HAND.items() for a, (b, n) in h.items()}
REG32 = "eax ecx edx ebx esp ebp esi edi".split()
REG16 = "ax cx dx bx sp bp si di".split()
REG8 = "al cl dl bl ah ch dh bh".split()
SEGS = "es cs ss ds fs gs".split()
REGS = {**{n: (k, 4) for k, n in enumerate(REG32)}, **{n: (k, 2) for k, n in enumerate(REG16)}, **{n: (k, 1) for k, n in enumerate(REG8)}}
EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI = range(8)

CC = "o no b ae e ne be a s ns p np l ge le g".split()
ALIAS = {"jc": "jb", "jnae": "jb", "jnb": "jae", "jnc": "jae", "jz": "je", "jnz": "jne", "jna": "jbe", "jnbe": "ja", "jpe": "jp", "jpo": "jnp",
         "jnge": "jl", "jnl": "jge", "jng": "jle", "jnle": "jg", "sal": "shl", "iretd": "iret", "retn": "ret"}


class I:
    """One instruction.  ops: ("r", number, size), ("i", value, size, relocated), ("s", segment) or
    ("m", base, index, scale, disp, size, relocated, segment); base and index are -1 if there is none."""
    __slots__ = "v size mn ops rep to table".split()

    def __repr__(self):
        def o(x):
            if x[0] == "r":
                return (REG32 if x[2] == 4 else REG16 if x[2] == 2 else REG8)[x[1]]
            if x[0] == "s":
                return SEGS[x[1]]
            if x[0] == "x":
                return x[1]
            if x[0] == "i":
                return ("@" if x[3] else "") + f"{x[1]:#x}"
            p = [REG32[x[1]]] * (x[1] >= 0) + [f"{REG32[x[2]]}*{x[3]}"] * (x[2] >= 0) + [("@" if x[6] else "") + f"{x[4]:#x}"] * (x[4] != 0 or x[1] < 0 and x[2] < 0)
            return {1: "byte", 2: "word", 4: "long"}.get(x[5], str(x[5])) + (" " + SEGS[x[7]] + ":" if x[7] >= 0 else " ") + "[" + "+".join(p) + "]"
        return f"{self.v:x} {self.rep}{self.mn} " + ", ".join(o(x) for x in self.ops) + (f" -> {self.to:x}" if self.to is not None else "")


# tables and texts among the code whose use does not show it: names handed over, and two tables for xlatb
DATA_IN_CODE = {0x67A62, 0x5C8BC, 0x70141, 0x703FD}
STRINGS = {"movs", "cmps", "stos", "lods", "scas", "ins", "outs"}


class Flow:
    def __init__(self):
        self.insns = {}         # v -> I
        self.entries = {}       # functions: v -> where the address comes from
        self.pointed = set()    # those of them whose address the program holds: it may call them through a pointer
        self.tables = {}        # table's v -> its entries' targets
        self.data = set()       # constants among the code
        self.odd = []

    def fall(self, i):
        """Does the next instruction follow?"""
        return not (i.mn in ("jmp", "ret", "retf", "iret", "hlt"))

    def next(self, i):
        out = [i.v + i.size] if self.fall(i) else []
        if i.mn != "call" and i.to is not None:
            out.append(i.to)
        if i.table is not None:
            out += self.tables[i.table]
        return out


def decode(md, x86, v):
    if v in HAND:                   # a loop done by hand (drivers.py) counts as one instruction, with its name in rep
        i = I()
        i.v, i.size, i.mn, i.ops, i.rep, i.to, i.table = v, HAND[v][0] - v, "byhand", [], HAND[v][1], None, None
        return i
    ins = next(md.disasm(CODE[v - LO:v - LO + 15], v, 1), None)
    if ins is None:
        return None
    i = I()
    i.v, i.size, i.to, i.table = v, ins.size, None, None
    mn = ins.mnemonic.split()
    i.rep = ""
    if mn[0] in ("rep", "repe", "repne", "repz", "repnz", "lock"):
        i.rep = {"rep": "rep ", "repe": "repe ", "repz": "repe ", "repne": "repne ", "repnz": "repne ", "lock": ""}[mn[0]]
        mn = mn[1:]
    i.mn = ALIAS.get(mn[0], mn[0])
    m = re.fullmatch(r"(movs|cmps|stos|lods|scas|ins|outs)([bwd])", i.mn)
    if m:                           # the operands say no more than the size
        p = CODE[v - LO:v - LO + 3]     # and capstone keeps the F2 of F2 A5 to itself
        q = next((b for b in p if b not in (0x66, 0x26, 0x2E, 0x36, 0x3E)), 0)
        i.rep = {0xF2: "repne ", 0xF3: "repe " if m[1] in ("cmps", "scas") else "rep "}.get(q, "")
        i.mn, i.ops = m[1], [("i", {"b": 1, "w": 2, "d": 4}[m[2]], 0, False)]
        return i
    i.ops = []
    dfix = ins.disp_offset and ins.disp_size == 4 and image.linear(v) + ins.disp_offset in image.FIX
    ifix = ins.imm_offset and ins.imm_size == 4 and image.linear(v) + ins.imm_offset in image.FIX
    for o in ins.operands:
        if o.type == x86.X86_OP_REG:
            n = ins.reg_name(o.reg)
            if n in REGS:
                i.ops.append(("r", *REGS[n]))
            elif n in SEGS:
                i.ops.append(("s", SEGS.index(n)))
            else:
                i.ops.append(("x", n))
        elif o.type == x86.X86_OP_IMM:
            i.ops.append(("i", o.imm & 0xFFFFFFFF, o.size, bool(ifix)))
        else:
            b, x, s, d = o.mem.base, o.mem.index, o.mem.scale, o.mem.disp & 0xFFFFFFFF
            bn, xn = REGS[ins.reg_name(b)] if b else (-1, 4), REGS[ins.reg_name(x)] if x else (-1, 4)
            if bn[1] != 4 or xn[1] != 4:
                i.ops.append(("x", "16-bit address"))
                continue
            if x and s == 1 and not b:
                bn, xn = xn, (-1, 4)
            seg = SEGS.index(ins.reg_name(o.mem.segment)) if o.mem.segment else -1
            i.ops.append(("m", bn[0], xn[0], s if xn[0] >= 0 else 1, d, o.size, bool(dfix), seg))
    if i.mn == "call" or i.mn[0] == "j" or i.mn.startswith("loop"):
        if i.ops[0][0] == "i":
            i.to = i.ops[0][1]
    return i


def follow():
    import capstone
    from capstone import x86
    md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)
    md.detail = True
    f = Flow()
    fixtab = {image.vaddr(a): image.vaddr(t) for a, t in image.FIX.items()}     # relocated longs, as vaddrs
    ends = sorted(v for v in fixtab if v < HI)
    f.entries[image.vaddr(image.ENTRY)] = "entry"
    for line in (ROOT / "re/seeds.txt").read_text(encoding="utf-8").splitlines():
        m = re.match(r"(FUNC|CODE) vaddr=(0x[0-9A-Fa-f]+)", line)
        if m:
            f.entries[int(m[2], 16)] = "seed"
            f.pointed.add(int(m[2], 16))
    # code addresses in initialised data
    for a, t in fixtab.items():
        if a >= 0x80000 and LO <= t < HI:
            f.entries.setdefault(t, f"data {a:x}")
            f.pointed.add(t)
    for k, (_, _, _, fs) in enumerate(image.DRIVERS):
        for o in (*fs, *drivers.VECTORS.get(k, ())):
            f.entries[drivers.V[k] + o] = f"driver {drivers.FILES[k]}"
            f.pointed.add(drivers.V[k] + o)
    owner = {}                      # byte -> instruction
    work = list(f.entries)
    immediates = {}
    while work:
        v = work.pop()
        while v not in f.insns:
            if not LO <= v < HI or v in owner:
                f.odd.append((v, "in the middle of " + hex(owner.get(v, 0))))
                break
            i = decode(md, x86, v)
            if i is None:
                f.odd.append((v, "not an instruction"))
                break
            f.insns[v] = i
            for b in range(v, v + i.size):
                if b in owner:
                    f.odd.append((v, f"overlaps {owner[b]:x}"))
                owner[b] = v
            for o in i.ops:
                if o[0] == "x" and i.mn[0] != "f":
                    f.odd.append((v, repr(i)))
                if o[0] == "i" and len(o) > 3 and o[3] and v < PROGRAM and LO <= image.vaddr(o[1]) < HI:
                    immediates.setdefault(image.vaddr(o[1]), v)
            if i.to is not None:
                if i.mn == "call":
                    f.entries.setdefault(i.to, f"call {v:x}")
                work.append(i.to)
            elif i.mn == "jmp":
                o = i.ops[0]
                if o[0] == "m" and o[6] and (o[2] >= 0 and o[3] == 4 or o[2] < 0) and image.iscode(o[4]):
                    t = image.vaddr(o[4])
                    if t not in f.tables:
                        e, tab = t, []
                        while e in fixtab and LO <= fixtab[e] < HI and (e == t or e not in tabs_at):
                            tab.append(fixtab[e])
                            e += 4
                        f.tables[t] = tab
                        work += tab
                    i.table = t
                else:
                    f.odd.append((v, "jump " + repr(i)))
            if not f.fall(i):
                break
            v += i.size
        if not work:                # addresses in instructions: functions, unless they turned out to be tables
            for t, at in immediates.items():
                i = f.insns[at]
                after = [f.insns[u].mn for u in (at + i.size, at + i.size + 2) if u in f.insns]
                if t in DATA_IN_CODE or i.ops[0] in (("r", ESI, 4), ("r", EDI, 4)) and STRINGS & set(after):
                    f.data.add(t)       # a constant copied to the stack
                elif t not in f.entries and t not in f.tables:
                    f.entries[t] = f"immediate {at:x}"
                    f.pointed.add(t)
                    work.append(t)
                elif t in f.entries:
                    f.pointed.add(t)
    # a table ends where the next begins
    for t in sorted(f.tables):
        for u in f.tables:
            if t < u < t + 4 * len(f.tables[t]):
                f.tables[t] = f.tables[t][:(u - t) // 4]
    return f


tabs_at = set()


def switch_tables():
    """Where the tables of `jmp cs:[reg*4+table]` begin, so that one does not run into the next."""
    for m in re.finditer(rb"\x2e\xff\x24[\x85\x8d\x95\x9d\xad\xb5\xbd](....)", CODE, re.S):
        tabs_at.add(image.vaddr(struct.unpack("<I", m[1])[0]))
    for m in re.finditer(rb"\x2e\xff[\xa0-\xa3\xa5-\xa7](....)", CODE, re.S):     # an index already times 4
        tabs_at.add(image.vaddr(struct.unpack("<I", m[1])[0]))
    for m in re.finditer(rb"\xff\x24[\x85\x8d\x95\x9d\xad\xb5\xbd](....)", CODE, re.S):
        t = struct.unpack("<I", m[1])[0]
        if image.iscode(t):
            tabs_at.add(image.vaddr(t))


def load():
    if CACHE.exists() and CACHE.stat().st_mtime > max(x.stat().st_mtime for x in (Path(__file__), ROOT / "re/seeds.txt", Path(drivers.__file__), Path(image.__file__))):
        return pickle.loads(CACHE.read_bytes())
    sys.modules.setdefault("flow", sys.modules[__name__])
    switch_tables()
    f = follow()
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_bytes(pickle.dumps(f))
    return f


if __name__ == "__main__":
    import flow
    f = flow.load()
    cov = sum(i.size for i in f.insns.values())
    print(f"{len(f.insns)} instructions, {cov} bytes, {sum(v >= PROGRAM for v in f.insns)} of them in the drivers, {len(f.entries)} functions, {len(f.pointed)} by address, {len(f.tables)} tables")
    for v, why in f.odd:
        print(f"  {v:x}: {why}")
