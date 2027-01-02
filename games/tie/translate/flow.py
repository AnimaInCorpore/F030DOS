"""Every instruction of Z_TIE__.EXE that can be reached, found by following the code.

Starts at the program's entry and at every address of the code object that the load
module's fixups give away outside of jump tables; the same for the two sound drivers (drivers.py).  Switch tables are read as far as
their fixups go.  Bytes nobody reaches are reported, not guessed at.  Addresses are the
link addresses of work/lin.py.  Target artefact: no DOS counterpart.

    python translate/flow.py            what was found, and what was not
"""
import collections
import sys
from pathlib import Path

from capstone import CS_ARCH_X86, CS_MODE_32, Cs
from capstone.x86 import X86_OP_IMM, X86_OP_MEM

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "work"))
import drivers                                                                      # noqa: E402
import lin                                                                          # noqa: E402

JCC = {"ja", "jae", "jb", "jbe", "je", "jne", "jg", "jge", "jl", "jle", "jo", "jno", "js", "jns", "jp", "jnp",
       "jcxz", "jecxz", "loop", "loope", "loopne"}
# In 640 x 480 the game draws through a window of 64 KB (or 60) onto lines of 1024 bytes.  Both sizes stand in
# variables, which 0x56048 sets.  With these numbers there it draws the whole picture into plain memory from A0000
# on, 640 bytes a line, one "bank" of just that size; the last three ask whether a letter reaches the next bank.
# {where: (what the program has there, what it gets)}
LINEAR = {0x560A1: (0x10000, 0x4B000), 0x56100: (0x80, 0x50), 0x5611B: (0x400, 0x280), 0x56120: (0x400, 0x280),
          0x4C646: (0xFFFF, 0x4AFFF), 0x4CB60: (0xFFFF, 0x4AFFF), 0x4CF7E: (0xFFFF, 0x4AFFF)}


def linear(mem, back=False):
    for a, v in LINEAR.items():
        if int.from_bytes(mem[a:a + 4], "little") != v[back]:
            raise SystemExit(f"{a:x} does not hold {v[back]:x}")
        mem[a:a + 4] = v[not back].to_bytes(4, "little")


linear(lin.MEM)
CODE, CODE_END, DATA, DATA_END, MEM, FIX = lin.CODE, lin.CODE_END, lin.DATA, lin.DATA_END, bytes(lin.MEM), lin.FIX
TABLES = {0x23EF0: 8, 0x8B558: 4, 0xB17A6: 0x30, drivers.ENG + 0x2E17: 0x30}     # tables among the code whose address is taken: bytes
# Data among the code, and where it goes: behind the program's stack, so that the PC's memory need not
# hold the code.  Both sides of the lockstep see it there.
MOVED = {0x23EF0: (0x106480, 8), 0xB17A6: (0x106488, 0x30), 0xB75EF: (0x1064B8, 37), 0xB768B: (0x1064E0, 37)}
for _at, (_to, _n) in MOVED.items():
    lin.MEM.extend(bytes(max(0, _to + _n - len(lin.MEM))))
    lin.MEM[_to:_to + _n] = lin.MEM[_at:_at + _n]
    for _s, _t in list(FIX.items()):
        if _at <= _t < _at + _n:
            FIX[_s] = _t - _at + _to
        if _at <= _s < _at + _n:
            FIX[_s - _at + _to] = _t
# and the sound drivers, which the game loads behind itself
MEM, FIX = bytearray(MEM), dict(FIX)
for _at, _n, _b, _f in drivers.load().values():
    MEM.extend(bytes(max(0, _at + _n - len(MEM))))
    MEM[_at:_at + _n] = _b
    FIX.update(_f)
MEM = bytes(MEM)
ENTRY = lin.af.objs[lin.af.eip_obj - 1]["base"] + lin.af.eip if hasattr(lin.af, "eip_obj") else None


def code(a):
    return CODE <= a < CODE_END or drivers.code(a)


class Flow:
    def __init__(self, entry):
        self.cs = Cs(CS_ARCH_X86, CS_MODE_32)
        self.cs.detail = True
        self.insns, self.funcs, self.tables, self.tablebytes = {}, {}, {}, set()
        self.labels, self.bad, self.icalls, self.pointers, self.codedata = set(), {}, set(), {}, {}
        self.work = []
        for a in (entry, drivers.ENG, drivers.FM):
            self.add(a, "entry", True)
        self.run()
        for s, t in sorted(FIX.items()):            # pointers in the data object
            if s >= DATA and not code(s) and code(t):
                self.pointers[s] = t
                self.add(t, f"data {s:05x}", True)
        self.run()

    def add(self, a, why, func=False):
        if func:
            self.funcs.setdefault(a, set()).add(why)
        self.labels.add(a)
        if a not in self.insns:
            self.work.append(a)

    def run(self):
        while self.work:
            a = self.work.pop()
            if a not in self.insns:
                self.block(a)

    def block(self, a):
        while a not in self.insns:
            if not code(a):
                self.bad[a] = "outside code"
                return
            i = next(self.cs.disasm(MEM[a:a + 16], a, 1), None)
            if i is None:
                self.bad[a] = "undecodable " + MEM[a:a + 6].hex()
                return
            self.insns[a] = i
            m = i.mnemonic.replace("notrack ", "")
            fix = [(s, FIX[s]) for s in range(a, a + i.size) if s in FIX]
            if m in JCC:
                self.add(i.operands[0].imm, "jcc")
            elif m == "jmp":
                op = i.operands[0]
                if op.type == X86_OP_IMM:
                    self.add(op.imm, "jmp")
                elif op.type == X86_OP_MEM and fix and code(fix[0][1]):
                    self.switch(a, fix[0][1])
                else:
                    self.icalls.add(a)
                return
            elif m == "call":
                op = i.operands[0]
                if op.type == X86_OP_IMM:
                    self.add(op.imm, f"call {a:05x}", True)
                else:
                    self.icalls.add(a)
            elif m in ("ret", "retf", "iretd", "iret", "hlt"):
                return
            else:
                for s, t in fix:
                    if code(t):
                        if t in TABLES:
                            self.codedata[s] = t
                        elif i.operands[-1].type == X86_OP_IMM and i.imm_offset == s - a:
                            self.pointers[s] = t
                            self.add(t, f"code {a:05x}", True)
                        else:
                            self.codedata[s] = t
            a += i.size

    def switch(self, a, table):
        t, out = table, []
        while t in FIX and code(FIX[t]) and (t == table or t not in self.tablestart):
            out.append(FIX[t])
            self.tablebytes.update(range(t, t + 4))
            t += 4
        self.tables[a] = (table, out)
        for x in out:
            self.add(x, f"switch {a:05x}")

    @property
    def tablestart(self):
        return {t for t, _ in self.tables.values()}


def program():
    import struct
    d, le = lin.af.data, lin.af.le if hasattr(lin.af, "le") else None
    if le is None:
        le = next(i for i in range(0, len(d) - 4) if d[i:i + 4] == b"LE\0\0")
    obj, eip = struct.unpack_from("<2I", d, le + 0x18)
    sobj, esp = struct.unpack_from("<2I", d, le + 0x20)
    return lin.af.objs[obj - 1]["base"] + eip, lin.af.objs[sobj - 1]["base"] + esp


if __name__ == "__main__":
    entry, esp = program()
    print(f"entry {entry:x}, esp {esp:x}, code {CODE:x}-{CODE_END:x}, data {DATA:x}-{DATA_END:x}")
    f = Flow(entry)
    print(len(f.insns), "instructions,", len(f.funcs), "functions,", len(f.tables), "switches,", len(f.icalls), "indirect calls or jumps")
    print("bad", {f"{a:x}": w for a, w in list(f.bad.items())[:40]}, len(f.bad))
    # pointers into the code from the code that are no known function
    odd = {t for t in f.pointers.values() if t not in f.funcs}
    print(len(odd), "code addresses taken in code that are no function:", " ".join(f"{x:x}" for x in sorted(odd)[:60]))
    used = bytearray(CODE_END - CODE)
    for a, i in f.insns.items():
        for k in range(a, a + i.size):
            used[k - CODE] += 1
    for k in f.tablebytes:
        used[k - CODE] = 1
    print("bytes used twice:", sum(1 for x in used if x > 1))
    gaps, k = [], 0
    while k < len(used):
        if used[k]:
            k += 1
            continue
        j = k
        while j < len(used) and not used[j]:
            j += 1
        gaps.append((k + CODE, j - k))
        k = j
    print(sum(n for _, n in gaps), "bytes not reached in", len(gaps), "gaps; the largest:")
    for a, n in sorted(gaps, key=lambda x: -x[1])[:40]:
        print(f"  {a:x} {n:6} {lin.module(a)} {MEM[a:a+16].hex()}")
    c = collections.Counter(i.mnemonic for i in f.insns.values())
    print(dict(c.most_common()))
