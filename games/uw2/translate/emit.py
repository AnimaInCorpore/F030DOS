"""68030 assembler source for the compiled part of UW2.EXE.

Reads the analysis of state.py and writes one source file, build/translate/uw2.s, for
vasm.  Conventions (documented in analysis/translation.md):

  memory   the PC's memory lies byte-reversed: linear address L is host address GTOP-L,
           so words and longs have the 68030's order
  d0-d5    AX BX CX DX SI DI; d6 d7 a0 a1 scratch
  a4       DGROUP, a2 = DS, a3 = ES; each points at the segment's offset 0x7FFF
  a5       frame: word [bp+d] is at -d(a5)
  a6       next free word of the guest's stack, which grows upwards here
  a7       return addresses, saved a5, saved flags

GTOP is chosen so that a5 = -BP modulo 65536.  Target artefact: no DOS counterpart; the
output is derived from the player's UW2.EXE and is never kept in the repository.
"""
import collections
import copy
import re
import sys

import asmunits
from flow import JCC, Flow
from image import NSEG
from natives import NATIVE, RET, TAKEN, add_units
from peep import INS, split, writes
from state import (AH, AL, ALL, B, BH, BL, BPV, CH, CL, DG, DH, DI_, DL, DS_, DSV, ES_, ESV, FC, FLAGS, GS_, GSV, FO, FP, FS, FX, FZ,
                   HI, HIGH, LOAD, R16, R32, SEGBIT, SEGVAL, SI_, St, STR, W, Program)

DN = {0: "d0", 1: "d2", 2: "d3", 3: "d1", 6: "d4", 7: "d5"}     # x86 register number -> data register
SZ = {1: "b", 2: "w", 4: "l"}
CC = {"ja": "hi", "jae": "cc", "jb": "cs", "jbe": "ls", "je": "eq", "jne": "ne", "jg": "gt", "jge": "ge", "jl": "lt",
      "jle": "le", "jo": "vs", "jno": "vc", "js": "mi", "jns": "pl"}
SEGREG = {"ds": "a2", "es": "a3"}

# what an assembler line does to N Z V C and to X
KEEPS = {"movea", "lea", "exg", "movem", "bra", "jsr", "bsr", "jmp", "rts", "suba", "adda", "pea", "nop", "dbra", "sf", "st"}
ONLYNZ = {"move", "moveq", "cmp", "cmpi", "tst", "and", "andi", "or", "ori", "eor", "eori", "not", "clr", "ext", "swap",
          "mulu", "muls", "divu", "divs", "btst", "extb", "bfextu", "bfins", "bset", "bclr", "rol", "ror"}


# Locals the program reads although it may not have set them.  On the PC they hold what earlier
# calls or interrupts left on the stack; here they get the value seen there most often, and the
# comparison (lock.py) gives the reference the same.  {entry: ((bp offset, byte),)}
UNSET = {
    0x18A15: ((-1, 0xA8),),     # a critter's new heading when it decides not to turn (high byte of a saved BP)
    0x27336: ((-3, 0x05),),     # "the strike key is still down" while no strike began with a key
    # how hard a slope pushes the player, on flat ice behind one: as on the slope itself
    0x1C772: ((-4, 0x2F), (-3, 0)),
    # 0x2D108 leaves out one byte for things that lie still.  With bit 2 a hit on one has an effect one time in five
    0x2CCD3: ((-3, 0x37),),
    0x1F955: ((-0xC, 0),),      # "the effects were stopped for this one", which decides whether to have them go on
    # which tiles the search for a free one has seen: the program clears 9 of the 20 bytes.  Here the rest as well
    0x835F0: tuple((k, 0) for k in range(-0x71, -0x66)),
    # what a way has cost a creature so far (0x165CF and four others add to it).  It may cost nothing, so with this it is
    # too dear, and as good as always with what lies there on the PC; with 0xF2 to 0xFF there a creature climbs once
    0x177C9: ((-2, 0xEC),), 0x170BB: ((-0xE, 0xED),),
}
SAVEBP = {0x14DB1}          # part of realloc: makes a frame and leaves BP changed


class Unsupported(Exception):
    pass


def clobbers(line):
    m = line.split(None, 1)
    op = m[0].split(".")[0]
    if op == "jsr" and re.search(r" rt_(rep|v_|in[bwl]|out|ems)", line):
        return FLAGS
    if line.endswith(":") or op in KEEPS or op.startswith("b") and op not in ONLYNZ:
        return 0
    if op == "move" and (",ccr" in line or ",sr" in line):
        return 0
    if op == "move" and re.search(r",a[0-7]$", line):
        return 0
    if op in ("addq", "subq", "add", "sub") and re.search(r",a[0-7]$", line):
        return 0
    if op in ONLYNZ:
        return FC | FZ | FS | FO | FP
    return FLAGS


def immval(e):
    return int(e[2:], 16) if e[1] == "$" else int(e[1:])


class Out:
    """Lines of one x86 instruction; the line that sets its flags is marked."""

    def __init__(self):
        self.lines = []
        self.mark = None
        self.grel = []

    def __call__(self, line, flags=False):
        if flags:
            self.mark = len(self.lines)
        self.lines.append(line)


class Far:
    """A far pointer variable whose segment is still in a3: what the translation knows of it.

    `cell` is where the variable lies.  With W its value at this point of the program (its offset): register
    `r` holds W - c, a0 the host address of the word at W - at (None: nothing known); the variable
    in memory still lacks `late`, which was added to it.  For the program the register holds W - `due`
    when that is not None: it is only made so if somebody needs it.  `es`: the program's ES is this one."""
    def __init__(self, cell, r):
        self.cell, self.r, self.c, self.at, self.late, self.due, self.es = cell, r, 0, None, 0, None, True

    def move(self, k):
        """The variable grows by k."""
        self.late += k
        for x in "c", "at", "due":
            v = getattr(self, x)
            setattr(self, x, None if v is None else v + k)

    def off(self):
        return self.c if self.due is None else self.due


# what may stand between two uses of such a pointer, as long as it stays away from the variable
QUIET = {"mov", "les", "shl", "sal", "shr", "sar", "and", "or", "xor", "add", "sub", "adc", "sbb", "inc", "dec", "neg", "not", "cbw", "cwde",
         "cwd", "cdq", "imul", "mul", "lea", "push", "nop", "movzx", "movsx"}
TESTS = {"cmp", "test", "jmp", "idiv", "div", *CC}


class Emit:
    far = None                  # the pointer known now, see Far
    fars = True                 # False: do without, for one instruction

    def __init__(self, p):
        self.p = p
        self.im = p.im
        self.grel = 0
        self.errors = collections.Counter()
        self.where = collections.defaultdict(list)
        self.near_units = set()
        self.spcells, self.stackcells, self.traps = set(), {c for c in asmunits.SAVED}, []
        self.dropped = set()
        self.cslists = {}
        self.stats = collections.Counter()

    # ---- operands --------------------------------------------------------------
    def reg(self, n):
        return DN[n]

    def hl(self, n):
        """True when the upper half of register `n` is still needed."""
        return self.cur & HI[n]

    def segconst(self, s, name, a):
        if name == "cs":
            return self.p.f.unit[a].seg + LOAD
        v = getattr(s, name)
        return v[1] if v != "?" and v[0] == "c" else None

    def absolute(self, lin, size):
        """Guest address as an absolute operand; the loader adds GTOP."""
        return f"(G-${lin + size - 1:x}).l"

    def code(self, a, size=1):
        """A byte or word of the program's code, which it rewrites."""
        u = self.p.f.unit.get(a) or self.p.f.find_unit(a)
        return self.absolute((u.seg + LOAD) * 16 + a - u.base, size)

    def ea(self, o, s, a, out, size=None, idx="d7"):
        """Effective address of a memory operand, index work written to `out`."""
        size = size or o.size
        regs = o.regs()
        disp = o.disp & 0xFFFF
        if o.a32:
            raise Unsupported("32-bit address")
        base = None
        if "bp" in regs and s.bp == "F" and o.seg == "ss":
            d = disp - 65536 if disp >= 32768 else disp
            other = [r for r in regs if r != "bp"]
            k = 2 - size - d
            if not other:
                return f"{k}(a5)" if k else "(a5)"
            out(f"move.w {self.reg(R16[other[0]])},{idx}")
            out(f"neg.w {idx}")
            if -128 <= k <= 127:
                return f"{k}(a5,{idx}.w)"
            out(f"add.w #{k},{idx}")
            return f"(a5,{idx}.w)"
        if "bp" in regs and s.bp == "F":
            raise Unsupported("frame pointer with another segment")
        c = self.segconst(s, o.seg, a)
        if c == asmunits.VGASEG:
            raise Unsupported("operand in the video memory")
        w = self.far
        if w and self.fars and w.es and o.seg == "es" and c is None and w.off() is not None and len(regs) == 1 and R16[regs[0]] == w.r:
            d = disp - 65536 if disp >= 32768 else disp
            if w.at is not None and -128 <= (k := 2 - size + w.off() - w.at - d) <= 32767:
                self.used_a0 = True
                return f"{k}(a0)" if k else "(a0)"
            if self.again(w):
                out(f"move.w #{(0x8000 - size - disp + 32768) % 65536 - 32768},{idx}")
                out(f"sub.w {self.reg(w.r)},{idx}")
                out(f"lea (a3,{idx}.w),A0")         # in capitals: peep.py leaves it
                w.at = w.c - d - size + 2
                self.used_a0 = True
                return "(a0)"
        if o.seg == "cs" and self.p.f.unit[a].overlay:
            return self.cslist(o, a, out, idx, size)
        k = 0x8000 - size - disp        # offset from An of the operand's lowest host address
        if c is not None and c != DG:
            if not regs:
                return self.absolute(c * 16 + disp, size)
            out(f"move.l #G-${c * 16 + 0x7FFF:x},a0")
            base = "a0"
        elif c == DG:
            base = "a4"
        elif o.seg in SEGREG:
            base = SEGREG[o.seg]
        elif o.seg == "gs":
            out("move.l g_gsb,a0")
            base = "a0"
        else:
            raise Unsupported(f"unknown {o.seg}")
        if not regs:
            if k < -32768:
                raise Unsupported("operand across the segment's end")
            return f"{k}({base})" if k else f"({base})"
        k = (k + 32768) % 65536 - 32768
        rs = [R16[r] for r in regs]
        if 5 in rs:
            out("move.w g_bp,-(a7)") if False else None
        first = True
        out(f"move.w #{k},{idx}")
        for r in rs:
            out(f"sub.w {'g_bp' if r == 5 else self.reg(r)},{idx}")
        return f"({base},{idx}.w)"

    def cslist(self, o, a, out, idx, size):
        """A switch's value list in an overlay: copied beside the code, not reversed."""
        u = self.p.f.unit[a]
        regs = o.regs()
        if regs != ["bx"]:
            raise Unsupported("code segment operand in an overlay")
        for t, (lo, hi) in self.lists.items():
            if t == a:
                self.cslists[(u.base + lo, u.base + hi)] = 1
                out(f"move.w d1,{idx}")
                out(f"lea S{u.base + lo:05x}-{lo}(pc),a0" if False else f"move.l #S{u.base + lo:05x}-{lo},a0")
                return f"(a0,{idx}.w)"
        raise Unsupported("code segment operand in an overlay")

    def src(self, o, s, a, out, scr="d6"):
        """Operand as a source at its size."""
        if o.kind == "imm":
            v = o.n & ((1 << 8 * o.size) - 1)
            return f"#{v}"
        if o.kind == "r16":
            if o.n == 5:
                if s.bp == "F":
                    out(f"move.w a5,{scr}")
                    out(f"neg.w {scr}")
                    return scr
                return "g_bp"
            if o.n == 4:
                out(f"moveq #2,{scr}")
                out(f"sub.w a6,{scr}")
                return scr
            return self.reg(o.n)
        if o.kind == "r8":
            if o.n < 4:
                return self.reg(o.n)
            out(f"move.w {self.reg(o.n & 3)},{scr}")
            out(f"lsr.w #8,{scr}")
            return scr
        if o.kind == "r32":
            return self.reg(o.n) if o.n != 5 else "g_ebp"
        if o.kind == "mem":
            return self.ea(o, s, a, out)
        if o.kind == "sr":
            c = self.segconst(s, o.n, a)
            if o.n == "ss" and c is None:
                raise Unsupported("ss as a value")
            return f"#${c:x}" if c is not None else f"g_{o.n}"
        raise Unsupported(o.kind)

    # ---- segments --------------------------------------------------------------
    def loadseg(self, name, i, s, a, live, out, v=None):
        """d6.w holds the segment unless its value `v` is known: load the base somebody needs."""
        base, val = live & SEGBIT.get(name, 0), live & SEGVAL.get(name, 0)
        if name not in SEGREG:
            if name == "ss":
                return
            if name == "gs":
                if v is not None:
                    out("moveq #0,d6")
                    out(f"move.w #${v:x},d6")
                if live & GSV:
                    out("move.w d6,g_gs")
                if live & GS_:
                    out("SEGA a0")
                    out("move.l a0,g_gsb")
                return
            raise Unsupported("fs")
        r = SEGREG[name]
        if v is not None:
            if val:
                out(f"move.w #${v:x},g_{name}")
            if base:
                if v == DG:
                    out(f"move.l a4,{r}")
                elif 0xE000 <= v < 0xF000:
                    out(f"move.l #${v:x},d6")
                    out(f"SEGA {r}")
                else:
                    out(f"move.l #G-${v * 16 + 0x7FFF:x},{r}")
            return
        if val:
            out(f"move.w d6,g_{name}")
        if base:
            out(f"SEGA {r}")

    # ---- one instruction -------------------------------------------------------
    def frame_ret(self, a):
        """Bytes of the return address the caller's call would have pushed."""
        ks = {self.p.kind.get(e) for e in self.owner.get(self.p.blockof[a], ())}
        ks.discard(None)
        if ks == {"far"}:
            return 4
        if ks == {"near"}:
            return 2
        if ks == {"int"}:
            return 6
        raise Unsupported(f"return size {ks}")

    def alu(self, i, s, a, live, out):
        m, (d, x) = i.m, i.ops
        size = d.size
        z = SZ[size]
        op68 = {"add": "add", "sub": "sub", "and": "and", "or": "or", "xor": "eor", "cmp": "cmp"}
        needx = live & FX
        same = d.kind == x.kind and d.kind in ("r16", "r8", "r32") and d.n == x.n
        if m == "test":
            if same or x.kind == "imm" and (x.n & ((1 << 8 * size) - 1)) == (1 << 8 * size) - 1:
                if d.kind == "r8" and d.n >= 4:
                    out(f"move.w {self.reg(d.n & 3)},d6")
                    out("and.w #$ff00,d6", True)
                else:
                    out(f"tst.{z} {self.src(d, s, a, out)}", True)
                return
            if d.kind == "r8" and d.n >= 4 and x.kind == "imm":
                out(f"move.w {self.reg(d.n & 3)},d6")
                out(f"and.w #${(x.n & 255) << 8:x},d6", True)
                return
            e = self.src(d, s, a, out)
            if e != "d6":
                out(f"move.{z} {e},d6")
            out(f"and.{z} {self.src(x, s, a, out, 'd7')},d6", True)
            return
        if m in ("and", "or", "xor") and needx:
            self.cur = live & ~FX
            self.alu(i, s, a, live & ~FX, out)
            out.lines.append("and.b #$ef,ccr")
            out.mark = len(out.lines) - 1
            return
        if m == "xor" and same:
            if d.kind == "r8":
                if d.n < 4:
                    out(f"clr.b {self.reg(d.n)}", True)
                else:
                    out(f"and.w #$ff,{self.reg(d.n & 3)}")
                    if live & FLAGS:
                        out("cmp.w d7,d7", True)
                return
            if d.kind == "r16" and d.n != 5 and self.hl(d.n):
                out(f"clr.{z} {self.reg(d.n)}", True)
            elif d.kind == "r32" and d.n == 5:
                out("clr.l g_ebp", True)
            else:
                out(f"moveq #0,{self.reg(d.n)}" if d.n != 5 else "clr.w g_bp", True)
            return
        if m == "sub" and same:
            if d.kind == "r8":
                if d.n < 4:
                    out(f"sub.b {self.reg(d.n)},{self.reg(d.n)}", True)
                else:
                    out(f"and.w #$ff,{self.reg(d.n & 3)}")
                    out("sub.w d7,d7", True)
                return
            if d.n == 5:
                if needx:
                    raise Unsupported("sub of itself")
                out("clr.w g_bp" if d.kind == "r16" else "clr.l g_ebp", True)
                return
            if needx or live & FC or d.kind == "r16" and self.hl(d.n):
                out(f"sub.{z} {self.reg(d.n)},{self.reg(d.n)}", True)
            else:
                out(f"moveq #0,{self.reg(d.n)}", True)
            return
        if m in ("or", "and") and same:
            if d.kind == "r8" and d.n >= 4:
                out(f"move.w {self.reg(d.n & 3)},d6")
                out("and.w #$ff00,d6", True)
            else:
                out(f"tst.{z} {self.reg(d.n) if d.n != 5 or d.kind == 'r8' else 'g_bp'}", True)
            return
        if m in ("adc", "sbb"):
            o68 = "addx" if m == "adc" else "subx"
            if d.kind == "r8" and d.n >= 4:         # rol leaves X alone
                r = self.reg(d.n & 3)
                if x.kind == "r8" and x.n >= 4:
                    out(f"move.w {self.reg(x.n & 3)},d6")
                    out("rol.w #8,d6")
                else:
                    e = self.src(x, s, a, out)
                    if e != "d6":
                        out(f"move.b {e},d6")
                out(f"rol.w #8,{r}")
                if live & FZ:
                    out("cmp.w d7,d7")
                out(f"{o68}.b d6,{r}", True)
                out(f"rol.w #8,{r}")
                return
            if d.kind == "mem" or d.kind == "r16" and d.n == 5:
                e = "g_bp" if d.kind == "r16" else self.src(d, s, a, out)
                if x.kind == "r8" and x.n >= 4:
                    raise Unsupported("adc mem, high byte")
                if x.kind == "imm" and "d7" in e:
                    out(f"lea {e},a0")
                    e = "(a0)"
                xs = "d7" if x.kind == "imm" else self.reg(x.n)
                if x.kind == "imm":
                    out(f"move.{z} #{x.n & ((1 << 8 * size) - 1)},d7")
                out(f"move.{z} {e},d6")
                if live & FZ:
                    out("cmp.w d6,d6")
                out(f"{o68}.{z} {xs},d6", True)
                out(f"move.{z} d6,{e}")
                return
            e = self.src(x, s, a, out)
            if not same and (x.kind not in ("r16", "r8", "r32") or not e.startswith("d")):
                if e != "d6":
                    out(f"move.{z} {e},d6")
                e = "d6"
            if live & FZ:
                out("cmp.w d7,d7")
            out(f"{o68}.{z} {e},{self.reg(d.n)}", True)
            return
        o68 = op68[m]
        if m == "cmp":
            if needx:                           # a comparison leaves X alone, a subtraction does not
                e = self.src(d, s, a, out, "d7")
                if e != "d7":
                    out(f"move.{z} {e},d7")
                out(f"sub.{z} {self.src(x, s, a, out)},d7", True)
                return
            zero = x.kind == "imm" and x.n & ((1 << 8 * size) - 1) == 0
            if d.kind == "mem":
                e = self.src(d, s, a, out)
                if zero:
                    out(f"tst.{z} {e}", True)       # C and V come out clear, as the comparison leaves them
                elif x.kind == "imm":
                    out(f"cmp.{z} {self.src(x, s, a, out)},{e}", True)
                else:
                    out(f"move.{z} {e},d6")
                    out(f"cmp.{z} {self.src(x, s, a, out, 'd7')},d6", True)
                return
            if d.kind == "r8" and d.n >= 4:
                if x.kind == "imm":
                    out(f"move.w {self.reg(d.n & 3)},d6")
                    out("lsr.w #8,d6")
                    out(f"tst.b d6" if zero else f"cmp.b {self.src(x, s, a, out)},d6", True)
                    return
                e = self.src(x, s, a, out, "d7")
                out(f"move.w {self.reg(d.n & 3)},d6")
                out("lsr.w #8,d6")
                out(f"cmp.b {e},d6", True)
                return
            r = self.src(d, s, a, out, "d7") if d.kind == "r16" and d.n in (4, 5) or d.kind == "r32" and d.n == 5 else self.reg(d.n)
            if zero:
                out(f"tst.{z} {r}", True)
                return
            if r in ("g_bp", "g_ebp"):
                if x.kind == "mem":
                    e = self.src(x, s, a, out)
                    out(f"move.{z} {r},d6")
                    out(f"cmp.{z} {e},d6", True)
                    return
                if x.kind == "r16" and x.n == 5:
                    out("cmp.w d7,d7", True)
                    return
                out(f"move.{z} {r},d7")
                r = "d7"
            out(f"cmp.{z} {self.src(x, s, a, out)},{r}", True)
            return
        # add sub and or xor
        if d.kind == "mem":
            e = self.src(d, s, a, out)
            if x.kind == "imm" and i.segimm is not None:
                out(f"{o68}.{z} #{i.segimm},{e}", True)
            elif x.kind == "imm":
                v = x.n & ((1 << 8 * size) - 1)
                if m in ("add", "sub") and 1 <= v <= 8:
                    out(f"{o68}q.{z} #{v},{e}", True)
                elif m in ("add", "sub") and (1 << 8 * size) - 8 <= v and not live & (FC | FX):
                    out(f"{'subq' if m == 'add' else 'addq'}.{z} #{(1 << 8 * size) - v},{e}", True)
                else:
                    out(f"{o68}.{z} #{v},{e}", True)
            else:
                out(f"{o68}.{z} {self.dreg(x, s, a, out)},{e}", True)
            return
        if d.kind == "r8" and d.n >= 4:
            r = self.reg(d.n & 3)
            if x.kind == "imm" and m in ("and", "or", "xor") and not (live & (FZ | FP)):
                v = (x.n & 255) << 8 | (0xFF if m == "and" else 0)
                out(f"{o68}.w #${v:x},{r}", True)
                return
            if x.kind == "imm":
                xs = self.src(x, s, a, out)
            elif x.kind == "mem" and m != "xor":
                xs = self.src(x, s, a, out)
            else:
                xs = self.dreg(x, s, a, out)
                if xs == r:
                    out(f"move.b {xs},d6")
                    xs = "d6"
            out(f"rol.w #8,{r}")
            out(f"{o68}.b {xs},{r}", True)
            out(f"rol.w #8,{r}")
            return
        r = ("g_bp" if d.kind == "r16" else "g_ebp") if d.kind != "r8" and d.n == 5 else self.reg(d.n)
        if x.kind == "imm":
            v = x.n & ((1 << 8 * size) - 1)
            if m in ("add", "sub") and 1 <= v <= 8:
                out(f"{o68}q.{z} #{v},{r}", True)
            elif m in ("add", "sub") and (1 << 8 * size) - 8 <= v and not live & (FC | FX):
                out(f"{'subq' if m == 'add' else 'addq'}.{z} #{(1 << 8 * size) - v},{r}", True)
            else:
                out(f"{o68}.{z} #{v},{r}", True)
            return
        if m == "xor" or r in ("g_bp", "g_ebp"):
            xs = self.dreg(x, s, a, out)
        else:
            xs = self.src(x, s, a, out)
        out(f"{o68}.{z} {xs},{r}", True)

    def dreg(self, x, s, a, out, scr="d6"):
        """Operand in a data register."""
        if x.kind == "r8" and x.n >= 4 or x.kind == "r16" and x.n in (4, 5) or x.kind == "r32" and x.n == 5:
            e = self.src(x, s, a, out, scr)
            if e == scr:
                return scr
        elif x.kind in ("r16", "r8", "r32"):
            return self.reg(x.n)
        else:
            e = self.src(x, s, a, out, scr)
        out(f"move.{SZ[x.size]} {e},{scr}")
        return scr

    def store(self, d, s, a, out, e):
        """Write a value (an effective address or #n) to an operand."""
        z = SZ[d.size]
        if d.kind == "mem":
            t = self.ea(d, s, a, out)
            out(f"clr.{z} {t}" if e == "#0" else f"move.{z} {e},{t}")
        elif d.kind == "r8" and d.n >= 4:
            r = self.reg(d.n & 3)
            if e == "#0":
                out(f"and.w #$ff,{r}")
            else:
                if e.startswith("#"):
                    out(f"move.w #{immval(e) << 8},d6")
                else:
                    out(f"move.b {e},d6")
                    out("lsl.w #8,d6")
                out(f"move.b {r},d6")
                out(f"move.w d6,{r}")
        elif d.kind == "r16" and d.n == 5:
            out(f"move.w {e},g_bp")
        elif d.kind == "r32" and d.n == 5:
            out(f"move.l {e},g_ebp")
        elif d.kind in ("r16", "r32") and d.n == 4:
            raise Unsupported("store to sp")
        else:
            r = self.reg(d.n)
            if e.startswith("#"):
                v = immval(e)
                sv = v - (1 << 8 * d.size) if v >= 1 << (8 * d.size - 1) else v
                if (d.size == 2 and not self.hl(d.n) or d.size == 4) and -128 <= sv <= 127:
                    out(f"moveq #{sv},{r}")
                    return
            out(f"clr.{z} {r}" if e == "#0" else f"move.{z} {e},{r}")

    def spcell(self, c):
        """Where the translation keeps its own stack pointers for a place the program saves SP to."""
        k = c[0] * 16 + c[1]
        self.spcells.add(k)
        return k

    def mov(self, i, s, a, live, out):
        d, x = i.ops
        p = self.p
        if d.kind == "mem" and self.segconst(s, d.seg, a) == asmunits.VGASEG:
            if d.size != 1:
                raise Unsupported("mov to video memory")
            self.address(None, d, s, a, out)
            if x.kind == "r8" and x.n >= 4:
                out(f"move.w {self.reg(x.n & 3)},d7")
                out("lsr.w #8,d7")
            else:
                out(f"move.b {self.src(x, s, a, out, 'd7')},d7")
            out("jsr rt_v_store")
            return
        if x.kind == "mem" and self.segconst(s, x.seg, a) == asmunits.VGASEG:
            if d.kind != "r8" or x.regs() == ["bp"]:
                raise Unsupported("mov from video memory")
            self.address(None, x, s, a, out)
            out("jsr rt_v_get")
            self.store(d, s, a, out, "d7")
            return
        if a in asmunits.JUMP:
            out(f"movem.l a5-a7,h_sp{self.spcell((0, a)):x}")
            return
        if a in asmunits.NEWSTACK:
            out(f"move.l #G-${DG * 16 + asmunits.NEWSTACK[a] - 1:x},a6")
            return
        if a in p.savesp:
            if any(q[0] == p.savesp[a] for q in p.unbalanced.values()):
                out(f"movem.l a5-a7,h_sp{self.spcell(p.savesp[a]):x}")
            self.stackcells |= {p.savesp[a]} - {None}
            return
        if a in p.savess:
            self.stackcells |= {p.savess[a]} - {None}
            return
        if self.hand and (x.kind == "sr" and x.n == "ss" or x.kind == "mem" and d.kind == "r16" and p.cell(i, x, s) in p.savesp.values()) and d.kind != "sr" and not (d.kind == "r16" and d.n == 4):
            if d.kind == "r16" and live & W[d.n]:
                if x.kind == "sr" and s.ss != "?" and s.ss[0] == "c":
                    out(f"move.w #${s.ss[1]:x},{self.reg(d.n)}")
                # a stack pointer that seems to be a result: nobody reads it
            return
        if d.kind == "sr":
            v = self.p.value(i, x, s)
            v = v[1] if v != "?" and v[0] == "c" else None
            if d.n == "ss":
                return
            if v is None:
                need = live & (SEGBIT[d.n] | SEGVAL[d.n])
                if need:
                    if x.kind == "mem" or x.kind == "sr":
                        e = self.src(x, s, a, out)
                        out("moveq #0,d6")
                        out(f"move.w {e},d6")
                    else:
                        out("moveq #0,d6")
                        out(f"move.w {self.src(x, s, a, out)},d6")
                    self.loadseg(d.n, i, s, a, live, out)
            else:
                self.loadseg(d.n, i, s, a, live, out, v)
            return
        if d.kind == "r16" and d.n == 4:
            if x.kind == "r16" and x.n == 5 and s.bp == "F":
                out("lea 2(a5),a6")
                return
            if self.asm:
                if a in asmunits.JUMP.values():
                    out(f"movem.l h_sp{self.spcell((0, next(k for k, v in asmunits.JUMP.items() if v == a))):x},a5-a7")
                elif a in p.unbalanced:
                    out(f"movem.l h_sp{self.spcell(p.unbalanced[a][0]):x},a5-a7")
                return
            raise Unsupported("mov sp")
        if d.kind == "r16" and d.n == 5 and x.kind == "r16" and x.n == 4:
            if a in SAVEBP:
                out("move.l a5,-(a7)")
            out("lea -2(a6),a5")        # bp was saved some pushes ago; find_skips has made room for the return
            return
        w = self.far
        if w and self.fars and w.due is None and x.kind == "mem" and d.kind == "r16" and d.n == w.r and w.c is not None and not live & FLAGS and self.cell(x, s, a) == w.cell and x.size == 2:
            self.reload(w, d.n, None, out)
            return
        if x.kind == "imm" and i.segimm is not None:
            e = f"#{i.segimm}"
        else:
            e = None
        if d.kind == "mem" and x.kind == "r8" and x.n >= 4 or d.kind == "mem" and x.kind == "r16" and x.n in (4, 5):
            e = self.src(x, s, a, out, "d6")
            self.store(d, s, a, out, e)
            return
        if e is None:
            if d.kind == "r16" and d.n not in (4, 5) and x.kind == "r16" and x.n in (4, 5):
                e = self.src(x, s, a, out, self.reg(d.n))
                if e != self.reg(d.n):
                    out(f"move.w {e},{self.reg(d.n)}")
                return
            e = self.src(x, s, a, out)
        self.store(d, s, a, out, e)

    # ---- far pointers kept from one instruction to the next --------------------
    def cell(self, o, s, a):
        """A variable at a fixed place, of DGROUP or of the frame."""
        if o.kind != "mem" or o.a32:
            return None
        r = o.regs()
        if not r and self.segconst(s, o.seg, a) == DG:
            return "dg", o.disp & 0xFFFF
        if r == ["bp"] and s.bp == "F" and o.seg == "ss":
            return "bp", o.disp & 0xFFFF
        return None

    def reload(self, w, n, e, out):
        """Register `n` gets the pointer's offset."""
        self.kept = True
        if n == w.r and w.c is not None:
            if w.c:
                out(f"{'addq' if 0 < w.c <= 8 else 'add'}.w #{w.c},{self.reg(n)}")
        else:
            self.mustflush = True
            out(f"move.w {e},{self.reg(n)}")

    def again(self, w):
        """Is the pointer used once more before something ends what is known of it?"""
        p = self.p
        a, blk = self.after, p.blockof[self.after - 1] if self.after - 1 in p.blockof else None
        blk = self.blk
        while a in p.ins and p.blockof.get(a) == blk and a in p.at:
            i, s = p.ins[a], p.at[a]
            if i.m not in QUIET and i.m not in TESTS:
                return False
            for o in i.ops:
                if o.kind == "mem" and o.seg == "es" and o.regs() == [["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"][w.r]] and not o.a32:
                    return True
                if o.kind == "mem" and o.seg != "es" and self.segconst(s, o.seg, a) not in (DG, None):
                    return False
            if i.m == "les" and self.cell(i.ops[1], s, a) != w.cell or i.m != "les" and p.eff.get(a, (0, 0))[1] & ES_:
                return False
            a = i.next
        return False

    def flush(self, w):
        k, w.late = w.late, 0
        k = (k + 32768) % 65536 - 32768
        if not k:
            return []
        e = self.place(w)
        return [f"addq.w #{k},{e}" if 0 < k <= 8 else f"subq.w #{-k},{e}" if -8 <= k < 0 else f"add.w #{k},{e}"]

    def touches(self, w, o, s, a, size=None):
        """Does operand `o` lie on the variable, or could it?  1: yes, 2: somewhere."""
        if o.kind != "mem":
            return 0
        c = self.cell(o, s, a)
        if c:
            size = size or o.size
            return int(c[0] == w.cell[0] and c[1] < w.cell[1] + 4 and w.cell[1] < c[1] + size)
        if o.seg == "es" and w.es and w.off() is not None and [R16[r] for r in o.regs()] == [w.r]:
            return 0
        return 2

    def settle(self, w):
        """The register as the program has it."""
        if w.due is None:
            return []
        k, n = w.due, self.reg(w.r)
        w.due = None
        if w.c is None:
            kind, disp = w.cell
            o = [f"move.w {self.place(w)},{n}"]
            d = w.late - k
        else:
            o, d = [], w.c - k
        w.c = k
        if d:
            o.append(f"{'addq' if 0 < d <= 8 else 'add'}.w #{d},{n}")
        return o

    def place(self, w):
        kind, disp = w.cell
        return f"{0x7FFE - disp}(a4)" if kind == "dg" else f"{-(disp - 65536 if disp >= 32768 else disp)}(a5)"

    def served(self, w, i, s):
        """Every use of the pointer's register goes by way of a0."""
        if w.at is None or i.m not in QUIET and i.m not in TESTS or i.m in ("les", "lea", "imul", "mul", "div", "idiv"):
            return False
        n = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"][w.r]
        for o in i.ops:
            if o.kind == "mem":
                if n in o.regs() and (o.regs() != [n] or o.seg != "es" or not w.es or o.a32):
                    return False
            elif o.kind in ("r16", "r32") and o.n == w.r or o.kind == "r8" and w.r < 4 and o.n & 3 == w.r:
                return False
        return True

    def before(self, w, a):
        """Lines that have to come before the instruction at `a`: the register, if it is wanted."""
        i, s, (used, defd) = self.p.ins[a], self.p.at[a], self.p.eff.get(a, (0, 0))
        if w.due is None:
            return []
        part = defd & W[w.r] and defd & W[w.r] != W[w.r]
        live = self.p.live.get(a, 0)
        if i.m not in QUIET and i.m not in TESTS or live & defd & FLAGS or i.m in TESTS or part:
            # what comes next may be anything
            if used & W[w.r] or live & W[w.r] or part:
                return self.settle(w)
        elif used & W[w.r] and not self.served(w, i, s):
            return self.settle(w)
        return []

    def step(self, i, s, a):
        """`add [the pointer's offset], constant` with no use for the flags: how much, or None."""
        w = self.far
        if not w or i.m not in ("add", "sub", "inc", "dec") or i.ops[0].size != 2 or self.cell(i.ops[0], s, a) != w.cell:
            return None
        if self.p.live.get(a, 0) & self.p.eff.get(a, (0, 0))[1] & FLAGS:
            return None
        if i.m in ("inc", "dec"):
            k = 1
        elif i.ops[1].kind == "imm" and i.segimm is None:
            k = (i.ops[1].n + 32768) % 65536 - 32768
        else:
            return None
        return -k if i.m in ("sub", "dec") else k

    def follow(self, a, end, lines):
        """What is known after the instructions from `a` up to `end`; lines that have to come before them."""
        p, w = self.p, self.far
        pre = []
        q = a
        while q < end:
            i, s = p.ins[q], p.at[q]
            live, (used, defd) = p.live.get(q, 0), p.eff.get(q, (0, 0))
            if w:
                calm = i.m in QUIET and not live & defd & FLAGS
                hit = [self.touches(w, o, s, q) for o in i.ops]
                loads = i.m in ("les", "mov") and len(i.ops) == 2 and self.cell(i.ops[1], s, q) == w.cell
                stores = i.m not in ("cmp", "test", "push", "les", "lea") and i.ops and hit[0]
                if not calm or stores or self.mustflush or any(h == 1 for h in hit) and not (loads and self.kept):
                    pre += self.flush(w)
                if i.m not in QUIET and i.m not in TESTS or stores:
                    assert w.due is None or not (live | used) & W[w.r], hex(q)
                    w = None
            if i.m == "les":
                c = self.cell(i.ops[1], s, q)
                if not c or not live & ES_ or i.ops[0].n in (4, 5):
                    if w:
                        pre += self.flush(w)
                    w = None
                else:
                    if not w or w.cell != c:
                        if w:
                            pre += self.flush(w)
                        w = Far(c, i.ops[0].n)
                    w.es = True
                    if self.lazy:               # les has seen to it
                        pass
                    elif live & W[i.ops[0].n]:
                        w.r, w.c, w.due = i.ops[0].n, 0, None
                    elif defd & W[w.r]:
                        w.c = w.due = None
            elif w:
                if defd & (ES_ | ESV):
                    if any(re.search(r"\ba3$", l) or "jsr" in l for l in lines):
                        pre += self.flush(w)
                        w = None
                    else:
                        w.es = False
                if not w:
                    pass
                elif loads and i.m == "mov" and i.ops[0].kind == "r16" and i.ops[0].n == w.r:
                    w.c = 0
                elif defd & W[w.r]:
                    w.c = w.due = None
            q = i.next
        if w and w.at is not None:
            for l in lines:
                m = INS.match(" " + l if not l.startswith(" ") else l)
                k = writes(m[2], split(m[3])) if m else set() if l.endswith(":") else None
                if l.endswith(",A0"):
                    continue
                if k is None or "a0" in k:
                    w.at = None
        self.far = w
        return pre

    def unary(self, i, s, a, live, out):
        m, d = i.m, i.ops[0]
        z = SZ[d.size]
        self.quiet = False
        if m in ("inc", "dec"):
            t = "addq.%s #1," % z if m == "inc" else "subq.%s #1," % z
            if live & (FC | FX):
                if live & (FZ | FS | FO | FP):
                    raise Unsupported("carry across inc/dec")
                self.quiet = True               # nobody asks for its flags: those before it are kept
        else:
            t = f"{m}.{z} "
        if d.kind == "r8" and d.n >= 4:
            r = self.reg(d.n & 3)
            out(f"rol.w #8,{r}")
            out(t + r, m != "not" and not self.quiet)
            out(f"rol.w #8,{r}")
        else:
            e = self.src(d, s, a, out) if d.kind == "mem" or d.n == 5 and d.kind != "r8" else self.reg(d.n)
            out(t + e, m != "not" and not self.quiet)

    def shift(self, i, s, a, live, out, n=None):
        m, d = i.m, i.ops[0]
        z = SZ[d.size]
        o68 = {"shl": "lsl", "sal": "lsl", "shr": "lsr", "sar": "asr", "rol": "rol", "ror": "ror", "rcl": "roxl", "rcr": "roxr"}[m]
        x = i.ops[1]
        if n is None and x.kind == "imm":
            n = x.n & 31
        if m in ("rol", "ror") and live & FX:
            raise Unsupported("X after a rotation")
        if n == 0:
            return
        hi = d.kind == "r8" and d.n >= 4
        if d.kind == "mem" and n == 1 and d.size == 2:
            out(f"{o68}.w {self.ea(d, s, a, out)}", True)
            return
        if d.kind == "mem":
            e = self.ea(d, s, a, out)
            out(f"move.{z} {e},d6")
            r = "d6"
        elif hi:
            out(f"move.w {self.reg(d.n & 3)},d6")
            out("lsr.w #8,d6")
            r = "d6"
        elif d.n == 5 and d.kind != "r8":
            e = "g_bp" if d.size == 2 else "g_ebp"
            out(f"move.{z} {e},d6")
            r = "d6"
        else:
            r = self.reg(d.n)
        if n is None and x.kind == "mem":       # a count the program writes into its code
            if r == "d6":
                raise Unsupported("shift count")
            out(f"move.b {self.ea(x, s, a, out)},d7")
            out(f"{o68}.{z} d7,{r}", True)
        elif n is None:
            if not (x.kind == "r8" and x.n == 1):
                raise Unsupported("shift count")
            out(f"{o68}.{z} d2,{r}", True)
        elif d.size == 4 and n >= 16 and o68 in ("lsl", "lsr", "asr", "rol", "ror") and not live & FLAGS:
            if o68 == "lsr":
                out(f"clr.w {r}")
            out(f"swap {r}")
            if o68 == "lsl":
                out(f"clr.w {r}")
            if o68 == "asr":
                out(f"ext.l {r}")
            if n > 16:
                out(f"{o68}.l #{n - 16},{r}" if n <= 24 else f"{o68}.l #8,{r}")
                if n > 24:
                    out(f"{o68}.l #{n - 24},{r}")
        elif n == 1 and o68 == "lsl":
            out(f"add.{z} {r},{r}", True)
        else:
            while n > 8:
                out(f"{o68}.{z} #8,{r}")
                n -= 8
            out(f"{o68}.{z} #{n},{r}", True)
        if hi:
            out("lsl.w #8,d6")
            out(f"move.b {self.reg(d.n & 3)},d6")
            out(f"move.w d6,{self.reg(d.n & 3)}")
        elif r == "d6":
            out(f"move.{z} d6,{e}")

    def muldiv(self, i, s, a, live, out, ext=False):
        m, ops = i.m, i.ops
        if m == "imul" and len(ops) > 1:
            d = ops[0]
            if live & (FC | FO | FX):
                raise Unsupported("flags of imul")
            if d.n == 5:
                raise Unsupported("imul of another kind")
            r = self.reg(d.n)
            if d.size == 4 or self.hl(d.n):
                z = SZ[d.size]
                e = self.src(ops[-2] if len(ops) == 3 else d, s, a, out)
                if e != "d6":
                    out(f"move.{z} {e},d6")
                e = f"#{ops[2].n & ((1 << 8 * d.size) - 1)}" if len(ops) == 3 else self.src(ops[1], s, a, out, "d7")
                out(f"muls.{z} {e},d6")
                out(f"move.{z} d6,{r}")
                return
            if len(ops) == 3:
                x, k = ops[1], ops[2].n & 0xFFFF
                k = k - 65536 if k >= 32768 else k
                e = self.src(x, s, a, out)
                if e != r:
                    out(f"move.w {e},{r}")
                q = abs(k)
                if q and q & (q - 1) == 0 and q <= 256:
                    n = q.bit_length() - 1
                    if n:
                        out(f"lsl.w #{n},{r}" if n > 1 else f"add.w {r},{r}")
                    if k < 0:
                        out(f"neg.w {r}")
                else:
                    out(f"muls.w #{k},{r}")
            else:
                out(f"muls.w {self.src(ops[1], s, a, out)},{r}")
            return
        x = ops[0]
        if live & FLAGS and m in ("mul", "imul"):
            raise Unsupported("flags of mul")
        if x.size == 1:
            sg = "s" if m[0] == "i" else "u"
            if m in ("mul", "imul"):
                e = self.src(x, s, a, out)
                if e != "d6":
                    out(f"move.b {e},d6")
                if sg == "s":
                    out("ext.w d6")
                    out("ext.w d0")
                else:
                    out("and.w #$ff,d6")
                    out("and.w #$ff,d0")
                out(f"mul{sg}.w d6,d0")
                return
            e = self.src(x, s, a, out)
            if e != "d6":
                out(f"move.b {e},d6")
            if sg == "s":
                out("ext.w d6")
                out("ext.l d0")
            else:
                out("and.w #$ff,d6")
                out("and.l #$ffff,d0")
            out(f"div{sg}.w d6,d0")
            if live & AH:
                out("move.l d0,d6")
                out("swap d6")
                out("lsl.w #8,d6")
                out("move.b d0,d6")
                out("move.w d6,d0")
            return
        if x.size == 4:
            sg = "s" if m[0] == "i" else "u"
            e = self.src(x, s, a, out)
            if m in ("mul", "imul"):
                out(f"mul{sg}.l {e},d3:d0")
            else:
                out(f"div{sg}.l {e},d3:d0")
                self.trap(a, out)
            return
        if m in ("mul", "imul"):
            sg = "s" if m[0] == "i" else "u"
            if self.hl(0) or self.hl(2):
                out("move.w d0,d6")
                out(f"mul{sg}.w {self.src(x, s, a, out, 'd7')},d6")
                out("move.w d6,d0")
                out("swap d6")
                out("move.w d6,d3")
                return
            out(f"mul{sg}.w {self.src(x, s, a, out)},d0")
            if live & W[2]:
                out("move.l d0,d3")
                out("swap d3")
            return
        sg = "s" if m[0] == "i" else "u"
        if ext:
            if ext == "s":
                out("ext.l d0")
            else:
                out("and.l #$ffff,d0") if ext == "z" else None
            e = self.src(x, s, a, out)
            out(f"div{sg}.w {e},d0")
            if live & W[2]:
                out("move.l d0,d3")
                out("swap d3")
            return
        e = self.src(x, s, a, out)
        if e in ("d3", "d0"):
            out(f"move.w {e},d7")
            e = "d7"
        if x.kind == "r8":
            raise Unsupported("div")
        out("move.w d3,d6")
        out("swap d6")
        out("move.w d0,d6")
        out(f"div{sg}.w {e},d6")
        if self.p.f.unit[a].index == 4:
            self.trap(a, out)
        out("move.w d6,d0")
        if live & W[2]:
            out("swap d6")
            out("move.w d6,d3")

    def trap(self, a, out):
        """Behind a division of the engine: a quotient that does not fit, or no divisor, is INT 0."""
        out(f"bvs Z{a:05x}")
        out(f"Y{a:05x}:")
        self.traps.append(a)

    def lea(self, i, s, a, live, out):
        d, x = i.ops
        self.address(d, x, s, a, out)

    def address(self, d, x, s, a, out):
        """The offset of a memory operand into a word register, or into d6 for others."""
        r = self.reg(d.n) if d is not None and d.kind == "r16" and d.n not in (4, 5) else "d6"
        if d is not None and d.kind == "r32":
            if x.index or not x.a32 or x.base in ("ebp", "esp") or d.n == 5:
                raise Unsupported("32-bit lea")
            r = self.reg(d.n)
            if R32[x.base] != d.n:
                out(f"move.l {self.reg(R32[x.base])},{r}")
            if x.disp:
                out(f"add.l #{x.disp},{r}")
            return r
        if x.a32:
            raise Unsupported("32-bit address")
        regs = x.regs()
        disp = x.disp & 0xFFFF
        sd = disp - 65536 if disp >= 32768 else disp
        if "bp" in regs and s.bp == "F":
            others = [self.reg(R16[q]) for q in regs if q != "bp"]
            t = "d6" if r in others else r
            if self.p.f.unit[a].index in self.p.f.HAND and s.ss not in (("c", DG), ("t", "ess")):
                raise Unsupported("address of a local on another stack")
            out(f"moveq #{sd},{t}" if -128 <= sd <= 127 and not (t == r != "d6" and self.hl(d.n)) else f"move.w #{sd},{t}")
            out(f"sub.w a5,{t}")
            for q in others:
                out(f"add.w {q},{t}")
            if t != r:
                out(f"move.w {t},{r}")
        else:
            rs = ["g_bp" if R16[q] == 5 else self.reg(R16[q]) for q in regs]
            if not rs:
                out(f"move.w #{sd},{r}")
            else:
                if r in rs:
                    rs.remove(r)
                else:
                    out(f"move.w {rs.pop(0)},{r}")
                for q in rs:
                    out(f"add.w {q},{r}")
                if 1 <= sd <= 8:
                    out(f"addq.w #{sd},{r}")
                elif -8 <= sd <= -1:
                    out(f"subq.w #{-sd},{r}")
                elif sd:
                    out(f"add.w #{sd},{r}")
        return r

    def string(self, i, s, a, live, out):
        m = i.m
        base, z = m[:4], {"b": 1, "w": 2, "d": 4}[m[4]]
        back = s.df == 1
        if back and (i.rep and base not in ("movs", "stos") or not i.rep and base not in ("movs", "stos", "lods")):
            raise Unsupported("backward string operation")
        step = "subq" if back else "addq"
        src = next((o.seg for o in i.ops if o.kind == "mem" and o.regs() and o.regs()[0] in ("si", "esi")), "ds")

        def ptr(seg, r, reg, after):
            """Host address of seg:r, or the address just behind it."""
            c = self.segconst(s, seg, a)
            b = SEGREG.get(seg)
            if seg == "cs" and self.p.f.unit[a].overlay:
                raise Unsupported("string from an overlay")
            if c == DG:
                b = "a4"
            elif c is not None:
                out(f"move.l #G-${c * 16 + 0x7FFF:x},{reg}")
                b = reg
            elif b is None:
                raise Unsupported("string segment")
            out(f"move.w #{0x7FFF + 1 if after else 0x8000 - z},d7" if False else f"move.w #{32767 if after else 32768 - z},d7")
            out(f"sub.w {r},d7")
            out(f"lea {'1' if after else ''}({b},d7.w),{reg}")

        L = SZ[z]
        VGA = asmunits.VGASEG
        to = base in ("movs", "stos") and self.segconst(s, "es", a) == VGA
        frm = base in ("movs", "lods") and self.segconst(s, src, a) == VGA
        if to or frm:
            if to and frm or base == "lods" or i.rep and base == "stos":
                if back and not i.rep and not (to and frm) or z == 4 or z == 2 and base != "stos" or i.rep and base == "lods":
                    raise Unsupported("video string")
                out(f"jsr rt_v_{'rep_' if i.rep else ''}{m}{'_back' if back else ''}")
            elif base == "stos" and z == 1 and not back:
                out("move.b d0,d7")
                out("jsr rt_v_put")
            elif a in asmunits.PAGED:
                c = self.segconst(s, "ds", a)
                out(f"move.w #${c:x},d6" if c is not None else "move.w g_ds,d6")
                out("jsr rt_v_movsb_paged")
            elif base == "movs" and to and z == 1 and not back and not i.rep:
                ptr(src, "d4", "a0", False)
                out("move.b (a0),d7")
                out("addq.w #1,d4")
                out("jsr rt_v_put")
            elif base == "movs" and z == 1 and not i.rep:
                out("move.w d4,d6")
                out("jsr rt_v_get")
                out("move.b d7,d6")
                ptr("es", "d5", "a1", False)
                out("move.b d6,(a1)")
                out(f"{step}.w #1,d4")
                out(f"{step}.w #1,d5")
            else:
                raise Unsupported("video string")
            return
        if i.rep and base in ("cmps", "scas"):
            out("move.w ccr,-(a7)")
        if i.rep:
            if base == "movs":
                ptr(src, "d4", "a0", not back)
                ptr("es", "d5", "a1", not back)
            elif back:
                ptr("es", "d5", "a1", False)
            elif base in ("stos", "scas"):
                ptr("es", "d5", "a1", True)
            elif base == "cmps":
                ptr(src, "d4", "a0", True)
                ptr("es", "d5", "a1", True)
            elif base == "outs":
                ptr(src, "d4", "a0", True)
            else:
                raise Unsupported(i.rep + m)
            tail = "ne" if i.rep == "repne" else "e" if base in ("cmps", "scas") else ""
            out(f"jsr rt_rep{tail}_{base}{L}{'_back' if back else ''}", base in ("cmps", "scas"))
            if base in ("cmps", "scas"):
                out("addq.l #2,a7")
            return
        if base == "stos":
            ptr("es", "d5", "a1", False)
            out(f"move.{L} d0,(a1)")
            out(f"{step}.w #{z},d5")
        elif base == "lods":
            ptr(src, "d4", "a0", False)
            out(f"move.{L} (a0),d0")
            out(f"{step}.w #{z},d4")
        elif base == "movs":
            ptr(src, "d4", "a0", False)
            ptr("es", "d5", "a1", False)
            out(f"move.{L} (a0),(a1)")
            out(f"{step}.w #{z},d4")
            out(f"{step}.w #{z},d5")
        elif base == "scas":
            ptr("es", "d5", "a1", False)
            out(f"addq.w #{z},d5")
            out(f"cmp.{L} (a1),d0", True)
        elif base == "cmps":
            ptr(src, "d4", "a0", False)
            ptr("es", "d5", "a1", False)
            out(f"addq.w #{z},d4")
            out(f"addq.w #{z},d5")
            out(f"move.{L} (a0),d6")
            out(f"cmp.{L} (a1),d6", True)
        else:
            raise Unsupported(m)

    def segs_for_call(self, use, s, out):
        """Bases the callee reads although this function knows them as constants."""
        for k in ("ds", "es"):
            v = getattr(s, k)
            if v != "?" and v[0] == "c" and use & (SEGBIT[k] | SEGVAL[k]):
                self.loadseg(k, None, s, 0, use, out, v[1])

    def call(self, i, s, a, live, out):
        p = self.p
        k, t = p.f.calls.get(a, ("ind", None))
        if t is not None:
            if t in NATIVE:
                nm, use, _ = NATIVE[t]
                self.used_natives.add(t)
                self.segs_for_call(use, s, out)
                out(f"jsr {nm}")
            else:
                if t not in p.at:
                    raise Unsupported(f"call to undecoded {t:x}")
                self.segs_for_call(p.USE.get(t, 0), s, out)
                out("jsr ([tokens,d1.w*2])" if t == asmunits.DISPATCH else f"jsr f{t:05x}")
            return
        if a in p.f.icalls:
            self.near(i, s, a, out)
            return
        o = i.ops[0]
        if i.m == "call" and o.size == 2:
            u = p.f.unit[a]
            self.near_units.add(u.index)
            e = self.src(o, s, a, out)
            if e != "d6":
                out(f"move.w {e},d6")
            out(f"swap d6")
            out(f"move.w #${u.seg + LOAD:x},d6")
            out("swap d6")
            out("jsr rt_callfar")
            return
        q = copy.copy(o)
        q.size = 4
        e = self.ea(q, s, a, out)
        out(f"move.l {e},d6")
        out("jsr rt_callfar")

    def near(self, i, s, a, out):
        """A computed jump or call inside a hand-written module, to one of a known set of places."""
        p = self.p
        ts = p.f.icalls[a] if i.m == "call" else p.f.tables[a]
        if i.m == "call":
            use = 0
            for t in ts:
                if t not in p.at and t not in NATIVE:
                    raise Unsupported("call to undecoded")
                use |= p.USE.get(t, 0) if t not in NATIVE else NATIVE[t][1]
            self.segs_for_call(use, s, out)
        if a == asmunits.VARIANT:
            at, v = asmunits.VARIED
            out(f"cmp.b #${v:x},{self.code(at)}")
            out(f"beq {self.label(ts[1])}")
            out(f"bra {self.label(ts[0])}")
            return
        if len(ts) == 1:
            if ts[0] in NATIVE:
                self.used_natives.add(ts[0])
                out(f"jsr {NATIVE[ts[0]][0]}")
                return
            if ts[0] == asmunits.DISPATCH:
                out(f"{'jsr' if i.m == 'call' else 'jmp'} ([tokens,d1.w*2])")
            else:
                out(f"jsr f{ts[0]:05x}" if i.m == "call" else f"bra {self.label(ts[0])}")
            return
        if a == asmunits.DISPATCH:              # the engine's next command: build.py has the table
            self.need.update(ts)
            out("jmp ([tokens,d1.w*2])")
            return
        e = self.src(i.ops[0], s, a, out)
        if e != "d6":
            out(f"move.w {e},d6")
        u = p.f.unit[a].index
        for t in ts:
            if t in NATIVE:
                self.used_natives.add(t)
            elif t not in p.block or t not in p.at:
                raise Unsupported("jump to undecoded")
            else:
                self.need.add(t)
            self.nears[u].add(t)
        out(f"{'jsr' if i.m == 'call' else 'jmp'} rt_near{u}")

    def double(self, i, s, a, live, out):
        """shld, shrd between two long registers."""
        d, x, n = i.ops
        if live & FLAGS or n.kind != "imm" or d.kind != "r32" or x.kind != "r32" or 5 in (d.n, x.n):
            raise Unsupported(i.m)
        d, x, n = self.reg(d.n), self.reg(x.n), n.n & 31
        if i.m == "shrd" and n == 16:
            out(f"move.w {x},{d}")
            out(f"swap {d}")
        elif i.m == "shld" and n == 16:
            out(f"swap {d}")
            out(f"move.l {x},d6")
            out("swap d6")
            out(f"move.w d6,{d}")
        elif i.m == "shld":
            if n > 8:
                out(f"moveq #{n},d6")
            out(f"lsl.l {'d6' if n > 8 else f'#{n}'},{d}")
            out(f"bfextu {x}{{0:{n}}},d6")
            out(f"or.l d6,{d}")
        elif i.m == "shrd":
            if n > 8:
                out(f"moveq #{n},d6")
            out(f"lsr.l {'d6' if n > 8 else f'#{n}'},{d}")
            out(f"bfins {x},{d}{{0:{n}}}")
        else:
            raise Unsupported(f"{i.m} {n}")

    def unset(self, a, out):
        for k, v in UNSET.get(a, ()):
            out(f"move.b #{v},{1 - k}(a5)")

    def one(self, a, nxt):
        """Emit the instruction at `a`, perhaps with following ones; returns the next address."""
        p, ins = self.p, self.p.ins
        i, s = ins[a], p.at[a]
        live = p.live.get(a, 0)
        m, ops = i.m, i.ops
        out = Out()
        self.cur = live
        self.asm = p.byhand(a)
        self.hand = p.f.unit[a].index in p.f.HAND
        blk = p.blockof[a]
        end = i.next
        used, defd = p.eff.get(a, (0, 0))

        def follows(x):
            """The next instruction if it belongs to this block."""
            return ins[x] if x in ins and p.blockof.get(x) == blk and x in p.at else None

        n1 = follows(i.next)
        last = a
        if m == "push" and ops[0].kind == "r16" and ops[0].n == 5 and n1 is not None and n1.m == "mov" and n1.ops[0].kind == "r16" \
                and n1.ops[0].n == 5 and n1.ops[1].kind == "r16" and n1.ops[1].n == 4:
            r = self.frame_ret(a)
            n = 0
            n2 = follows(n1.next)
            end, last = n1.next, n1.a
            if n2 is not None and n2.m == "sub" and n2.ops[0].kind == "r16" and n2.ops[0].n == 4 and n2.ops[1].kind == "imm":
                n = n2.ops[1].n & 0xFFFF
                end, last = n2.next, n2.a
            else:
                while n2 is not None and n2.m == "dec" and n2.ops[0].kind == "r16" and n2.ops[0].n == 4:
                    n += 1
                    end, last = n2.next, n2.a
                    n2 = follows(n2.next)
            if n & 1:
                raise Unsupported("odd frame")
            out("move.l a5,-(a7)")
            out(f"lea {r}(a6),a5")
            out(f"lea {r + 2 + n}(a6),a6")
            self.unset(a, out)
        elif m == "enter":
            r = self.frame_ret(a)
            n = ops[0].n
            out("move.l a5,-(a7)")
            out(f"lea {r}(a6),a5")
            out(f"lea {r + 2 + n}(a6),a6")
            self.unset(a, out)
        elif m == "leave" or m == "pop" and ops[0].kind == "r16" and ops[0].n == 5 and s.stack and isinstance(s.stack[-1], tuple) \
                and s.stack[-1][0] == "bp" and s.bp == "F" and s.frame == len(s.stack):
            r = self.frame_ret(a)
            out(f"lea -{r}(a5),a6")
            out("move.l (a7)+,a5")
        elif m == "mov":
            d, x = ops
            if d.kind == "r16" and d.n == 4 and n1 is not None and n1.m == "pop" and n1.ops[0].kind == "r16" and n1.ops[0].n == 5:
                return end, out, live, used, defd, last         # the pop puts the stack right
            z = None
            # mov al,X / mov ah,0  and  mov al,X / xor ah,ah
            if d.kind == "r8" and d.n < 4 and n1 is not None and (
                    n1.m == "mov" and n1.ops[0].kind == "r8" and n1.ops[0].n == d.n + 4 and n1.ops[1].kind == "imm" and n1.ops[1].n == 0
                    or n1.m == "xor" and n1.ops[0].kind == "r8" and n1.ops[0].n == d.n + 4 and n1.ops[1].kind == "r8" and n1.ops[1].n == d.n + 4
                    and not p.live[n1.a] & FLAGS) and not self.hl(d.n):
                r = self.reg(d.n)
                e = self.src(x, s, a, out)
                if e == "d6" or x.kind == "r8" and x.n & 3 == d.n:
                    if e != r:
                        out(f"move.b {e},{r}")
                    out(f"and.w #$ff,{r}")
                elif x.kind == "imm":
                    out(f"move.w #{x.n & 255},{r}")
                else:
                    out(f"moveq #0,{r}")
                    out(f"move.b {e},{r}")
                return n1.next, out, p.live[n1.a], used, defd | W[d.n], n1.a
            # mov reg,X / push reg   and  mov reg,X / mov mem,reg   with reg dead afterwards
            if n1 is not None and d.kind in ("r16", "r8") and (d.kind == "r8" or d.n not in (4, 5)) and x.kind in ("mem", "imm") and a not in p.savesp and a not in p.savess \
                    and not (n1.a in p.savesp or n1.a in p.savess) and p.cell(i, x, s) not in p.savesp.values():
                w = W[d.n] if d.kind == "r16" else B[d.n]
                l1 = p.live[n1.a]
                if not l1 & w and d.kind == "r16" and n1.m == "push" and n1.ops[0].kind == "r16" and n1.ops[0].n == d.n:
                    v = i.segimm if i.segimm is not None else None
                    e = f"#{v}" if v is not None else self.src(x, s, a, out)
                    out("clr.w (a6)+" if e == "#0" else f"move.w {e},(a6)+")
                    self.stats["mov push"] += 1
                    return n1.next, out, l1, used, 0, n1.a
                if not l1 & w and n1.m == "mov" and n1.ops[0].kind == "mem" and n1.ops[1].kind == d.kind and n1.ops[1].n == d.n \
                        and not any(R16[q] & 3 == d.n & 3 and (d.kind == "r8" or R16[q] == d.n) or d.kind == "r16" and R16[q] == d.n for q in n1.ops[0].regs()) \
                        and self.simple(x, s) + self.simple(n1.ops[0], s) >= 1:
                    v = i.segimm
                    e = f"#{v}" if v is not None else self.src(x, s, a, out)
                    if x.kind == "imm" or self.simple(n1.ops[0], s) or self.simple(x, s):
                        t = self.ea(n1.ops[0], s, n1.a, out)
                        z = SZ[d.size]
                        out(f"clr.{z} {t}" if e == "#0" else f"move.{z} {e},{t}")
                        self.stats["mov mov"] += 1
                        return n1.next, out, l1, used, 0, n1.a
                out = Out()
            self.mov(i, s, a, live, out)
        elif m in ("add", "sub") and ops[0].kind == "r16" and ops[0].n == 4:
            v = ops[1].n & 0xFFFF
            v = v - 65536 if v >= 32768 else v
            v = -v if m == "add" else v
            if v & 1 or live & FLAGS & defd:
                raise Unsupported("odd stack change")
            if s.stack is not None and -v // 2 > len(s.stack):      # return addresses go: near ones, of two bytes
                if not self.asm or "bp" in str(s.stack):
                    raise Unsupported("return address dropped")
                w = a in asmunits.DROPWORD
                out(f"lea {4 * (-v // 2 - len(s.stack) - w)}(a7),a7")
                v = -2 * (len(s.stack) + w)
                self.dropped.add(a)
            self.a6(v, out)
        elif m in ("inc", "dec") and ops[0].kind == "r16" and ops[0].n == 4:
            if n1 is None or n1.m != m or n1.ops[0].kind != "r16" or n1.ops[0].n != 4:
                raise Unsupported("half a stack word")
            out("subq.l #2,a6" if m == "inc" else "addq.l #2,a6")
            end, last = n1.next, n1.a
        elif m in ("inc", "dec") and n1 is not None and n1.m == m and not live & 0 and self.same(ops[0], n1.ops[0]) and ops[0].kind in ("r16", "r8") \
                and (ops[0].kind == "r16" and ops[0].n not in (4, 5) or ops[0].kind == "r8" and ops[0].n < 4) and not p.live[n1.a] & (FC | FX):
            out(f"{'addq' if m == 'inc' else 'subq'}.{SZ[ops[0].size]} #2,{self.reg(ops[0].n)}", True)
            end, last, live = n1.next, n1.a, p.live[n1.a]
        elif a == asmunits.ADDSUB:
            c = self.segconst(s, "ds", a)
            if live & (FC | FO | FX):
                raise Unsupported("carry of a rewritten add")
            out(f"move.w #$7ffe,d7")
            out(f"sub.w {self.code(a + 2, 2)},d7")
            if c is None:
                out("lea (a2,d7.w),a0")
            else:
                out(f"move.l #G-${c * 16 + 0x7FFF:x},a0")
                out("add.w d7,a0")
            out(f"cmp.b #$2b,{self.code(a)}")
            out(f"beq.s .s{a:05x}")
            out("add.w (a0),d0")
            out(f"bra.s .e{a:05x}")
            out(f".s{a:05x}:")
            out("sub.w (a0),d0")
            out(f".e{a:05x}:")
        elif m in ("add", "sub", "and", "or", "xor", "cmp", "test", "adc", "sbb"):
            self.alu(i, s, a, live, out)
        elif m in ("inc", "dec", "neg", "not"):
            self.unary(i, s, a, live, out)
            if self.quiet:
                defd &= ~FLAGS
        elif m in ("shl", "sal", "shr", "sar", "rol", "ror", "rcl", "rcr"):
            n = None
            if m in ("shl", "shr", "sar") and ops[1].kind == "imm":
                n = ops[1].n & 31
                while n1 is not None and n1.m == m and self.same(ops[0], n1.ops[0]) and n1.ops[1].kind == "imm" and ops[0].kind != "mem" and n + (n1.ops[1].n & 31) < 16:
                    n += n1.ops[1].n & 31
                    end, last, live = n1.next, n1.a, p.live[n1.a]
                    n1 = follows(n1.next)
            self.shift(i, s, a, live, out, n)
        elif m == "cwd" and n1 is not None and n1.m == "idiv" and n1.ops[0].size == 2 and not (n1.ops[0].kind == "r16" and n1.ops[0].n in (0, 2)) \
                and p.f.unit[a].index != 4 and not self.hl(0) and not self.hl(2):
            end, last, live = n1.next, n1.a, p.live[n1.a]
            self.muldiv(n1, s, a, live, out, "s")
        elif m == "xor" and False:
            pass
        elif m in ("mul", "imul", "div", "idiv"):
            self.muldiv(i, s, a, live, out)
        elif m == "cbw":
            out("ext.w d0")
        elif m == "cwde":
            out("ext.l d0")
        elif m == "cwd":
            if live & W[2] and self.hl(2):
                out("move.w d0,d6")
                out("ext.l d6")
                out("swap d6")
                out("move.w d6,d3")
            elif live & W[2]:
                out("move.w d0,d3")
                out("ext.l d3")
                out("swap d3")
        elif m == "cdq":
            out("move.l d0,d3")
            out("add.l d3,d3")
            out("subx.l d3,d3")
        elif m in ("movzx", "movsx"):
            d, x = ops
            if d.size != 4 or d.n == 5 and m == "movzx":
                raise Unsupported(m)
            r = self.reg(d.n) if d.n != 5 else "d6"
            e = self.src(x, s, a, out)
            if m == "movzx":
                out("moveq #0,d7" if e == r else f"moveq #0,{r}")
                out(f"move.{SZ[x.size]} {e},{'d7' if e == r else r}")
                if e == r:
                    out(f"move.l d7,{r}")
            else:
                if e != r:
                    out(f"move.{SZ[x.size]} {e},{r}")
                out(f"ext{'b' if x.size == 1 else ''}.l {r}")
                if d.n == 5:
                    out("move.l d6,g_ebp")
        elif m in ("shrd", "shld"):
            self.double(i, s, a, live, out)
        elif m == "pushaw":
            out("movem.w d0/d2/d3/d1,-(a7)") if False else None
            for r in ("d0", "d2", "d3", "d1"):
                out(f"move.w {r},(a6)+")
            out("addq.l #2,a6")
            for r in ("g_bp", "d4", "d5"):
                out(f"move.w {r},(a6)+")
        elif m == "popaw":
            for r in ("d5", "d4", "g_bp"):
                out(f"move.w -(a6),{r}")
            out("subq.l #2,a6")
            for r in ("d1", "d3", "d2", "d0"):
                out(f"move.w -(a6),{r}")
        elif m == "lea":
            r = self.address(ops[0], ops[1], s, a, out)
            if ops[0].n == 5:
                out("move.w d6,g_bp")
        elif m in ("les", "lds", "lgs"):
            q = copy.copy(ops[1])
            q.size = 4
            seg = m[1:]
            need = live & (SEGBIT[seg] | SEGVAL[seg])
            r = self.reg(ops[0].n) if ops[0].n != 5 else "g_bp"
            wr = live & W[ops[0].n]
            w = self.far
            if w and self.fars and seg == "es" and self.cell(ops[1], s, a) == w.cell and need == SEGBIT["es"]:
                self.kept = True
                w.es = True
                if wr and w.at is not None and ops[0].n == w.r and not live & FLAGS:
                    w.due = 0
                    self.lazy = True
                elif wr:
                    self.reload(w, ops[0].n, self.ea(ops[1], s, a, out), out)
            elif need and wr:
                e = self.ea(q, s, a, out)
                out(f"move.l {e},d6")
                out(f"move.w d6,{r}")
                out("clr.w d6")
                out("swap d6")
                self.loadseg(seg, i, s, a, live, out)
            elif need:
                q.size = 2
                q.disp = (q.disp + 2) & 0xFFFF
                e = self.ea(q, s, a, out)
                out("moveq #0,d6")
                out(f"move.w {e},d6")
                self.loadseg(seg, i, s, a, live, out)
            elif wr:
                q.size = 2
                out(f"move.w {self.ea(q, s, a, out)},{r}")
        elif m == "push":
            o = ops[0]
            if o.kind == "r16" and o.n == 5:
                if s.bp != "V":
                    out("move.l a5,-(a7)")
                out("move.w g_bp,(a6)+" if self.asm and s.bp != "F" else "addq.l #2,a6")
            elif o.kind == "r32":
                out(f"move.l {self.src(o, s, a, out)},(a6)+")
            elif o.kind == "sr" and o.n == "cs":
                # push cs before a near call to a far function: the call looks after it
                if n1 is not None and n1.m == "call" and p.callee(n1) is not None and (p.kind.get(p.callee(n1)) == "far" or p.callee(n1) in asmunits.COMPILED):
                    pass
                else:
                    out(f"move.w #${p.f.unit[a].seg + LOAD:x},(a6)+")
            else:
                e = f"#{i.segimm}" if i.segimm is not None else self.src(o, s, a, out)
                if o.kind == "imm" and i.segimm is None:
                    e = f"#{o.n & 0xFFFF}"
                if o.kind == "r8":
                    raise Unsupported("push r8")
                out("clr.w (a6)+" if e == "#0" else f"move.w {e},(a6)+")
        elif m == "pop":
            self.pop(i, s, a, live, out, n1, follows)
            if self.popend:
                end, last, live = self.popend
        elif m == "xchg":
            x, y = ops
            if x.kind == "r16" and y.kind == "r16" and 5 not in (x.n, y.n) and 4 not in (x.n, y.n):
                if self.hl(x.n) or self.hl(y.n):
                    out(f"move.w {self.reg(x.n)},d6")
                    out(f"move.w {self.reg(y.n)},{self.reg(x.n)}")
                    out(f"move.w d6,{self.reg(y.n)}")
                else:
                    out(f"exg {self.reg(x.n)},{self.reg(y.n)}")
            elif x.kind == "r32" and y.kind == "r32" and 5 not in (x.n, y.n):
                out(f"exg {self.reg(x.n)},{self.reg(y.n)}")
            elif x.kind == "mem" or y.kind == "mem":
                if y.kind == "mem":
                    x, y = y, x
                if y.kind == "r8" and y.n >= 4 or y.kind == "r16" and y.n in (4, 5):
                    raise Unsupported("xchg")
                e = self.ea(x, s, a, out)
                z = SZ[x.size]
                out(f"move.{z} {e},d6")
                out(f"move.{z} {self.reg(y.n)},{e}")
                out(f"move.{z} d6,{self.reg(y.n)}")
            elif x.kind == "r8" and x.n & 3 == y.n & 3:
                out(f"rol.w #8,{self.reg(x.n & 3)}")
            elif x.kind == "r8" and x.n < 4 and y.n < 4:
                out(f"move.b {self.reg(x.n)},d6")
                out(f"move.b {self.reg(y.n)},{self.reg(x.n)}")
                out(f"move.b d6,{self.reg(y.n)}")
            elif x.kind == "r8":
                hi, lo = (x, y) if x.n >= 4 else (y, x)
                if lo.n >= 4:
                    h, l = self.reg(hi.n & 3), self.reg(lo.n & 3)
                    out(f"rol.w #8,{h}")
                    out(f"rol.w #8,{l}")
                    out(f"move.b {h},d6")
                    out(f"move.b {l},{h}")
                    out(f"move.b d6,{l}")
                    out(f"rol.w #8,{h}")
                    out(f"rol.w #8,{l}")
                    return end, out, live, used, defd, last
                h, l = self.reg(hi.n & 3), self.reg(lo.n)
                out(f"move.b {l},d7")
                out(f"rol.w #8,{h}")
                out(f"move.b {h},{l}")
                out(f"move.b d7,{h}")
                out(f"rol.w #8,{h}")
            else:
                q = y if x.kind == "r16" and x.n == 5 else x
                if q.n in (4, 5):
                    raise Unsupported("xchg bp")
                out(f"move.w g_bp,d6")
                out(f"move.w {self.reg(q.n)},g_bp")
                out(f"move.w d6,{self.reg(q.n)}")
        elif m in ("call", "lcall"):
            self.call(i, s, a, live, out)
        elif m in ("ret", "retf", "iret"):
            if s.stack is not None and any(x != "?" for x in ()):
                pass
            n = ops[0].n if ops else 0
            e = self.owner[blk][0] if self.owner.get(blk) else None
            if e in SAVEBP:
                out("move.l (a7)+,a5")
            self.a6(-n - self.skip.get(e, 0), out)
            out("rts")
        elif m == "jmp" or m == "ljmp":
            if ops[0].kind == "imm":
                t = p.target(i) if m == "jmp" else p.callee(i)
                if self.owner[blk][0] in self.skip and p.blockof.get(t) not in p.body[self.owner[blk][0]]:
                    self.a6(-self.skip[self.owner[blk][0]], out)
                self.jump(t, nxt, out)
            elif a in p.f.targets or p.f.tables.get(a) == [asmunits.DISPATCH]:
                self.near(i, s, a, out)
            else:
                self.switch(i, s, a, out)
        elif m in JCC:
            t = p.target(i)
            if a in asmunits.JCC:               # the program writes jg or jl here
                if live & FLAGS:
                    raise Unsupported("flags behind a rewritten jump")
                out("move.w ccr,-(a7)")
                out(f"cmp.b #$7c,{self.code(a)}")
                out(f"beq.s .l{a:05x}")
                out("move.w (a7)+,ccr")
                out(f"bgt {self.label(t)}")
                out(f"bra.s .n{a:05x}")
                out(f".l{a:05x}:")
                out("move.w (a7)+,ccr")
                out(f"blt {self.label(t)}")
                out(f".n{a:05x}:")
            elif m in CC:
                out(f"b{CC[m]} {self.label(t)}")
            elif m == "jcxz":
                if live & FLAGS:
                    out("move.w ccr,d7")
                    out("tst.w d2")
                    out(f"bne.s .n{a:05x}")
                    out("move.w d7,ccr")
                    out(f"bra {self.label(t)}")
                    out(f".n{a:05x}:")
                    out("move.w d7,ccr")
                    return end, out, 0, 0, 0, last
                out("tst.w d2")
                out(f"beq {self.label(t)}")
            elif m == "loop":
                if live & FLAGS:
                    out("move.w ccr,d7")
                    out("subq.w #1,d2")
                    out(f"beq.s .n{a:05x}")
                    out("move.w d7,ccr")
                    out(f"bra {self.label(t)}")
                    out(f".n{a:05x}:")
                    out("move.w d7,ccr")
                    return end, out, 0, 0, 0, last
                out("subq.w #1,d2")
                out(f"bne {self.label(t)}")
            elif m in ("loope", "loopne"):
                if live & FLAGS & ~FZ:
                    raise Unsupported("flags across loope")
                sk = f".n{a:05x}"
                out("subq.l #1,d2") if False else None
                out(f"b{'ne' if m == 'loope' else 'eq'}.s .x{a:05x}")
                out("subq.w #1,d2")
                out(f"bne {self.label(t)}")
                out(f"bra.s .y{a:05x}")
                out(f".x{a:05x}:")
                out("subq.w #1,d2")
                if live & FZ:                   # Z is what it was: the loop's own count changes no flags
                    if p.live_at(t) & FZ:
                        raise Unsupported("Z at the head of loope")
                    out(f"{'and.b #$fb' if m == 'loope' else 'or.b #4'},ccr")
                    out(f"bra.s .z{a:05x}")
                    out(f".y{a:05x}:")
                    out(f"{'or.b #4' if m == 'loope' else 'and.b #$fb'},ccr")
                    out(f".z{a:05x}:")
                    return end, out, 0, 0, 0, last
                out(f".y{a:05x}:")
            else:
                raise Unsupported(m)
        elif m in ("nop", "cld", "std"):
            pass
        elif m in ("pushf", "cli", "popf") and p.f.unit[a].index == NSEG and a not in asmunits.FLAGWORDS:
            # the sound driver keeps its own interrupt out: a word that `timers` looks at
            if m == "popf" and live & (FC | FZ | FS | FO):
                raise Unsupported("flags after popf")
            out({"pushf": "move.w g_quiet,-(a7)", "cli": "move.w #1,g_quiet", "popf": "move.w (a7)+,g_quiet"}[m], True)
            if m != "cli":
                out("addq.l #2,a6" if m == "pushf" else "subq.l #2,a6")
        elif m in ("cli", "sti") and self.hand:
            pass                                # they guard the changes of stacks, which are not made
        elif m == "cli":
            out("ori #$700,sr") if False else out("move.w #$2700,sr")
        elif m == "sti":
            out("move.w #$2300,sr")
        elif m == "clc":
            out("and #$fe,ccr" if not live & FX else "and #$ee,ccr", True)
        elif m == "stc":
            out("or #1,ccr" if not live & FX else "or #$11,ccr", True)
        elif m == "cmc":
            out("eor #1,ccr" if not live & FX else "eor #$11,ccr", True)
        elif m == "pushf":
            out("move.w ccr,-(a7)" if p.f.unit[a].index in (4, NSEG) else "move.w sr,-(a7)")
            out("addq.l #2,a6")
        elif m == "popf":
            out("subq.l #2,a6")
            out("move.w (a7)+,ccr" if p.f.unit[a].index in (4, NSEG) else "move.w (a7)+,sr", True)
        elif m in STR:
            self.string(i, s, a, live, out)
        elif m == "xlatb":
            seg = i.over
            c = self.segconst(s, seg, a)
            if seg == "cs" and p.f.unit[a].overlay or c is None and seg not in SEGREG:
                raise Unsupported("xlatb segment")
            b = "a4" if c == DG else SEGREG.get(seg)
            if c is not None and c != DG:
                out(f"move.l #G-${c * 16 + 0x7FFF:x},a0")
                b = "a0"
            out("moveq #0,d6")
            out("move.b d0,d6")
            out("move.w #$7fff,d7")
            out("sub.w d1,d7")
            out("sub.w d6,d7")
            out(f"move.b ({b},d7.w),d0")
        elif m == "in":
            out(f"move.w {'d3' if ops[1].kind != 'imm' else '#%d' % (ops[1].n & 255)},d6")
            out(f"jsr rt_in{SZ[ops[0].size]}")
            out(f"move.{SZ[ops[0].size]} d7,d0")
        elif m == "out":
            out(f"move.{SZ[ops[1].size]} d0,d7")
            out(f"move.w {'d3' if ops[0].kind != 'imm' else '#%d' % (ops[0].n & 255)},d6")
            out(f"jsr rt_out{SZ[ops[1].size]}")
        elif m == "int3" or m == "int" and ops[0].n == 2:
            out(f"BAD ${a:x}")
        elif m == "int":
            for k in ("ds", "es"):
                v = getattr(s, k)
                if v != "?" and v[0] == "c":
                    out(f"move.w #${v[1]:x},g_{k}")
            out(f"jsr rt_int{ops[0].n:02x}", True)
            if live & (ES_ | ESV) and ops[0].n == 0x21:
                out("moveq #0,d6")
                out("move.w g_es,d6")
                self.loadseg("es", i, s, a, live & ~ESV, out)
        elif m == "bsf" and not live & (FZ | FX) and ops[0].kind == "r16":
            r = self.reg(ops[0].n)              # the lowest bit that is set
            out(f"move.w {self.src(ops[1], s, a, out)},d6")
            out("move.w d6,d7")
            out("neg.w d7")
            out("and.w d6,d7")
            out("bfffo d7{16:16},d7")
            out("moveq #31,d6")
            out("sub.w d7,d6")
            out(f"move.w d6,{r}")
        elif m == "lahf":                       # only the carry is asked for, 0x113DB
            out("move.w ccr,d6")
            out("and.w #1,d6")
            out("lsl.w #8,d6")
            out("move.b d0,d6")
            out("move.w d6,d0")
        elif m == "sahf":
            out("move.w d0,d6")
            out("lsr.w #8,d6")
            out("move.w d6,ccr", True)
        elif m in ("aam", "aad", "daa", "das", "aaa", "aas"):
            raise Unsupported(m)
        else:
            raise Unsupported(m)
        if last != a:
            k = i.next
            while True:                 # what the merged instructions read and write
                u, d = p.eff.get(k, (0, 0))
                used, defd = used | u & ~defd, defd | d
                if k == last:
                    break
                k = ins[k].next
        return end, out, live, used, defd, last

    popend = None

    def pop(self, i, s, a, live, out, n1, follows):
        self.popend = None
        p = self.p
        o = i.ops[0]
        v = s.stack[-1] if s.stack else None
        if o.kind == "r16" and o.n == 5:
            if not (isinstance(v, tuple) and v[0] == "bp"):
                if not self.asm or s.stack is None:
                    raise Unsupported("bp from something else")
                out("move.w -(a6),g_bp")
                return
            if v[3]:                            # put away by a prologue, which has made room for the return
                out(f"lea -{self.frame_ret(a)}(a5),a6")
                out("move.l (a7)+,a5")
                return
            out("move.w -(a6),g_bp" if self.asm and v[1] != "F" else "subq.l #2,a6")
            if v[1] != "V":
                out("move.l (a7)+,a5")
            return
        if isinstance(v, tuple) and v[0] == "bp" and v[1] != "V":
            raise Unsupported("a frame pointer as data")
        if o.kind == "r32":
            out(f"move.l -(a6),{self.reg(o.n) if o.n != 5 else 'g_ebp'}")
            return
        if a in asmunits.DROPPOP:
            if s.stack != ():
                raise Unsupported("return address expected")
            out("addq.l #4,a7")             # the return address goes: the function returns to its caller's caller
            self.dropped.add(a)
            return
        if s.stack == () and self.hand:
            self.stats[f"pops a word of an earlier command {a:05x}"] += 1
        if s.stack is None and self.hand:
            raise Unsupported("pop from an unknown depth")
        if o.kind == "sr":
            v = s.stack[-1] if s.stack else "?"
            c = v[1] if isinstance(v, tuple) and v[0] == "c" else p.f.unit[a].seg + LOAD if v == "cs" else None
            need = o.n in SEGBIT and live & (SEGBIT[o.n] | SEGVAL[o.n])
            if c is not None or not need:
                out("subq.l #2,a6")
                if need:
                    self.loadseg(o.n, i, s, a, live, out, c)
            else:
                out("moveq #0,d6")
                out("move.w -(a6),d6")
                self.loadseg(o.n, i, s, a, live, out)
            return
        if o.kind == "r16" and not live & W[o.n]:
            n, last = 2, a
            while n1 is not None and n1.m == "pop" and n1.ops[0].kind == "r16" and n1.ops[0].n not in (4, 5) and not p.live[n1.a] & W[n1.ops[0].n]:
                n += 2
                last = n1.a
                n1 = follows(n1.next)
            self.a6(-n, out)
            if last != a:
                self.popend = p.ins[last].next, last, p.live[last]
            return
        if o.kind == "mem":
            out(f"move.w -(a6),{self.ea(o, s, a, out)}")
            return
        if o.n == 4:
            raise Unsupported("pop sp")
        out(f"move.w -(a6),{self.reg(o.n)}")

    def a6(self, v, out):
        if v == 0:
            return
        if 1 <= v <= 8:
            out(f"addq.l #{v},a6")
        elif -8 <= v <= -1:
            out(f"subq.l #{-v},a6")
        else:
            out(f"lea {v}(a6),a6")

    def same(self, x, y):
        return x.kind == y.kind and x.kind != "mem" and x.n == y.n

    def simple(self, o, s):
        """True for an operand whose address needs no work."""
        if o.kind == "imm":
            return 1
        r = o.regs()
        if o.seg == "cs":
            return 0
        return int(not r or r == ["bp"] and s.bp == "F" and o.seg == "ss")

    def label(self, t):
        self.need.add(t)
        return f"L{t:05x}"

    def jump(self, t, nxt, out):
        if t in NATIVE:
            self.used_natives.add(t)
            out(f"jmp {NATIVE[t][0]}")
        elif t == asmunits.DISPATCH:
            out("jmp ([tokens,d1.w*2])")
        elif t != nxt:
            out(f"bra {self.label(t)}")
        else:
            self.need.add(t)

    def switch(self, i, s, a, out):
        o = i.ops[0]
        ts = self.p.f.tables.get(a)
        if ts is None or o.kind != "mem" or o.seg != "cs":
            raise Unsupported("indirect jump")
        r = o.regs()
        if r != ["bx"]:
            raise Unsupported("switch register")
        # bx is twice the case number, or the place in a value list
        d = o.disp & 0xFFFF
        lo = 0
        if a in self.lists_at:
            lo = self.lists_at[a]
        out(f"move.w d1,d7")
        if lo:
            out(f"sub.w #{lo},d7")
        out(f"move.l (T{a:05x},pc,d7.w*2),a0")
        out("jmp (a0)")
        self.tab.append((a, ts))
        self.need.update(ts)

    # ---- the whole -------------------------------------------------------------
    def wrap(self, a, out, live, used, defd):
        """Keep the flags that are still needed out of the way of lines that change them."""
        L = out.lines
        thru = live & FLAGS & ~defd
        if thru and any(clobbers(x) & thru for x in L):
            if any(re.match(r"b(?!f|t|s[et]|cl)|rts|jmp|move\.w \(a7\)\+,sr", x) for x in L):
                raise Unsupported("flags across a jump")
            return ["move.w ccr,-(a7)"] + L + ["move.w (a7)+,ccr"]
        k = out.mark if out.mark is not None else len(L)
        mine = used & FLAGS if not (L and L[0] == "move.w ccr,-(a7)") else 0
        if mine:
            use = k if out.mark is not None else next((n for n, x in enumerate(L) if re.match(r"b[a-z]{2}[. ]", x)), len(L))
            if any(clobbers(x) & mine for x in L[:use]):
                L = ["move.w ccr,-(a7)"] + L[:use] + ["move.w (a7)+,ccr"] + L[use:]
                k += 2
        after = live & defd & FLAGS
        if after:
            if out.mark is None and i_sets(L, after):
                raise Unsupported("flags not computed")
            if any(clobbers(x) & after for x in L[k + 1:]):
                L = L[:k + 1] + ["move.w ccr,-(a7)"] + L[k + 1:] + ["move.w (a7)+,ccr"]
        return L

    def find_lists(self):
        """Value lists of switches: where the code reads them and what the jump's register starts from."""
        f = self.p.f
        self.lists, self.lists_at = {}, {}
        for j, ts in f.tables.items():
            u = f.unit[j]
            if u.index in f.HAND:
                continue
            i = self.p.ins[j]
            t = i.ops[0].disp & 0xFFFF
            prev = [x for x in range(j - 40, j) if x in self.p.ins]
            for x in prev:
                q = self.p.ins[x]
                if q.m == "mov" and q.ops[1].kind == "mem" and q.ops[1].seg == "cs" and q.ops[1].regs() == ["bx"]:
                    lst = next((self.p.ins[y].ops[1].n & 0xFFFF for y in reversed(prev) if y < x and self.p.ins[y].m == "mov"
                                and self.p.ins[y].ops[0].kind == "r16" and self.p.ins[y].ops[0].n == 3 and self.p.ins[y].ops[1].kind == "imm"), None)
                    if lst is not None:
                        self.lists[x] = (lst, lst + 2 * len(ts))
                        self.lists_at[j] = lst

    def find_skips(self):
        """Functions without a frame that call others: they step over their return address
        themselves, so that what they call finds the stack where the PC has it."""
        p = self.p
        self.skip = {}
        self.noskip = []
        for e, body in p.body.items():
            if e not in p.at or not p.compiled(e):
                continue
            ins = [p.ins[a] for b in body if b in p.at for a in p.block[b] if a in p.at]
            sets = [i for i in ins if i.m == "mov" and i.ops[0].kind == "r16" and i.ops[0].n == 5 and i.ops[1].kind == "r16" and i.ops[1].n == 4]
            late = any(not (i.a - 1 in p.ins and p.ins[i.a - 1].m == "push" and p.ins[i.a - 1].ops[0].kind == "r16" and p.ins[i.a - 1].ops[0].n == 5) for i in sets)
            frame = sets or any(i.m == "enter" for i in ins)
            if not late and (frame or not any(i.m in ("call", "lcall", "int") for i in ins)):
                continue
            if any(self.owner[b] != [e] for b in body if b in p.at):
                self.noskip.append(e)
                if late:
                    self.errors["late frame in shared code"] += 1
                    self.where["late frame in shared code"].append(e)
                continue
            self.skip[e] = {"far": 4, "near": 2, "int": 6}[p.kind[e]]

    def run(self, units=None):
        p = self.p
        f = p.f
        for x in set(p.other) - set(asmunits.OTHER_SS):
            self.errors["called with another stack"] += 1
            self.where["called with another stack"].append(x)
        self.find_lists()
        self.owner = collections.defaultdict(list)
        for e, body in p.body.items():
            if e in p.at:
                for b in body:
                    self.owner[b].append(e)
        self.used_natives = set()
        self.need = set(asmunits.GOON)
        self.nears = collections.defaultdict(set)
        self.find_skips()
        text = []
        self.funcs = [e for e in f.funcs if e in p.at and (units is None or f.unit[e].index in units)]
        blocks = [b for b in sorted(p.block) if b in p.at and (units is None or f.unit[b].index in units)]
        nextof = {b: n for b, n in zip(blocks, blocks[1:])}
        prevs = collections.defaultdict(set)
        for b, ts in p.flow.items():
            for t in ts:
                prevs[t].add(b)
        shut = {*asmunits.GOON, *asmunits.SHORTCUTS, *asmunits.WHOLE, *f.funcs}
        known = {}                  # block -> the pointer at its end
        body = []
        for b in blocks:
            self.tab = []
            body.append(("block", b))
            if b in f.funcs:
                body.append(("func", b))
                if b in self.skip:
                    body.append(("ins", None, [f"addq.l #{self.skip[b]},a6"]))
                    self.need.discard(b)
            a = b
            q = next(iter(prevs[b])) if len(prevs[b]) == 1 else None
            self.far = copy.copy(known.get(q)) if q != b and b not in shut else None
            self.blk = b
            compiled = not p.byhand(b)
            lastins = None
            chain = p.block[b]
            stop = p.ins[chain[-1]].next
            while a < stop and a in p.at and p.blockof[a] == b:
                i = p.ins[a]
                k = self.step(i, p.at[a], a)
                if k is not None:
                    self.far.move(k)
                    self.stats["steps"] += 1
                    body.append(("ins", a, []))
                    lastins = i
                    a = i.next
                    continue
                try:
                    end, out, live, used, defd, last = self.careful(a, nextof.get(b))
                    lines = self.wrap(a, out, live, used, defd)
                    lines = (self.first + self.follow(a, end, lines) if compiled else []) + lines
                except Unsupported as x:
                    self.errors[str(x)] += 1
                    self.where[str(x)].append(a)
                    lines = [f"BAD ${a:x}"]
                    self.far = None
                    end = i.next
                    last = a
                body.append(("ins", a, lines))
                lastins = p.ins[last]
                a = end
            if self.far:
                if self.far.due is not None:
                    q = self.settle(self.far) if p.live.get(lastins.a, 0) & W[self.far.r] else []
                    self.far.due = None
                    body.append(("ins", None, q))
                body.append(("ins", None, self.flush(self.far)))
                known[b] = self.far
            if lastins is not None and lastins.m not in ("jmp", "ljmp", "ret", "retf", "iret") and not lastins.trap:
                t = lastins.next
                if t in NATIVE:
                    body.append(("ins", None, [f"jmp {NATIVE[t][0]}"]))
                elif t != nextof.get(b):
                    if t in p.at:
                        body.append(("ins", None, [f"bra {self.label(t)}"]))
                    else:
                        body.append(("ins", None, [f"BAD ${t:x}"]))
            for j, ts in self.tab:
                body.append(("ins", None, [f"T{j:05x}:"] + [f"dc.l L{t:05x}" for t in ts]))
            if lastins is None or lastins.m not in ("jmp", "ljmp", "ret", "retf", "iret") and not "".join(body[-1][2][-1:]).startswith("bra "):
                continue                        # goes on into the next block
            for t in self.traps:
                w = 0 if t in asmunits.OVERFLOW else p.ins[t].ops[0].size
                if not w:
                    self.need.add(asmunits.OVERFLOW[t])
                body.append(("ins", None, [f"Z{t:05x}:"] + ([f"jsr rt_ovf{SZ[w]}", f"bra Y{t:05x}"] if w else [f"bra L{asmunits.OVERFLOW[t]:05x}"])))
            self.traps = []
        self.check_drops()
        return body

    def careful(self, a, nxt):
        """one(), and once more without the known pointer if both want the same registers."""
        p, w = self.p, self.far
        self.mustflush = self.kept = self.lazy = False
        self.first = []
        if not w:
            return self.one(a, nxt)
        self.first = self.before(w, a)
        keep = copy.copy(w)
        n = len(self.traps), len(self.tab)
        self.used_a0 = False
        self.after = p.ins[a].next
        r = self.one(a, nxt)
        bad = False
        if self.used_a0:
            for l in r[1].lines:
                if l.endswith(",A0"):
                    continue
                m = INS.match(" " + l)
                k = writes(m[2], split(m[3])) if m else set() if l.endswith(":") else None
                bad |= k is None or "a0" in k
        q = a
        while p.ins[q].next < r[0]:         # several at once: the pointer has to be the same for all of them
            i, d = p.ins[q], p.eff.get(q, (0, 0))[1]
            bad |= bool(d & (W[keep.r] | ES_ | ESV)) or any(self.touches(keep, o, p.at[q], q) for o in i.ops[:1])
            q = i.next
            u = p.eff.get(q, (0, 0))[0] & W[keep.r]
            bad |= keep.due is not None and bool(u) and not self.served(keep, p.ins[q], p.at[q])
        if bad:
            self.stats["far again"] += 1
            del self.traps[n[0]:], self.tab[n[1]:]
            self.far = keep
            if p.eff.get(a, (0, 0))[0] & W[keep.r]:
                self.first += self.settle(keep)
            self.mustflush, self.kept, self.lazy = True, False, False
            self.fars = False
            r = self.one(a, nxt)
            self.fars = True
            keep.at = None
        return r

    def check_drops(self):
        """Every call that code behind it can leave for good has to stand in asmunits.DROPS."""
        p = self.p

        def reach(b):
            seen, w = {b}, [b]
            while w:
                for x in p.flow[w.pop()]:
                    if x not in seen:
                        seen.add(x)
                        w.append(x)
            return seen

        inner = {e: reach(e) for e in p.body if p.f.unit[e].index in p.f.HAND and e in p.at}
        listed = {c: reach(b) for b, cs in asmunits.DROPS.items() for c in cs}
        for a in self.dropped:
            b = p.blockof[a]
            own = {e for e, s in inner.items() if b in s}
            for c in p.ins:
                if p.ins[c].m in ("call", "lcall") and c in p.at and own & set(p.callees(p.ins[c])) and b not in listed.get(c, ()):
                    self.errors["call that does not come back"] += 1
                    self.where["call that does not come back"].append(c)
                    print(f"  {a:05x} leaves the call at {c:05x}")

    def source(self, body):
        o = []
        n = 0
        for x in body:
            if x[0] == "block":
                if x[1] in self.need:
                    o.append(f"L{x[1]:05x}:")
                if x[1] in asmunits.SHORTCUTS and x[1] not in self.p.f.funcs:
                    o.append(f" jsr x_{x[1]:05x}")
                if x[1] in asmunits.WHOLE:
                    o.append(f" jmp x_{x[1]:05x}")
                    o.append(f"R{x[1]:05x}:")
            elif x[0] == "func":
                o.append(f"f{x[1]:05x}:")
                if x[1] in asmunits.SHORTCUTS:
                    o.append(f" jsr x_{x[1]:05x}")
            else:
                if x[1] is not None:
                    i = self.p.ins[x[1]]
                    o.append(f"; {x[1]:05x} {i.cs.mnemonic} {i.cs.op_str}")
                for l in x[2]:
                    if l.endswith(":"):
                        o.append(l)
                        continue
                    # the loader adds GTOP to every absolute guest address
                    if "G-$" in l:
                        m = re.search(r"G-\$", l)
                        at = 2
                        if l.startswith("move.l #G-"):
                            pass
                        else:
                            q = re.match(r"\w+\.(\w) #", l)
                            if q and not re.match(r"(addq|subq|moveq|lsl|lsr|asr|rol|ror)", l):
                                at += 4 if q.group(1) == "l" else 2
                        o.append(f"g{n}: " + l)
                        o.append(f" GREL g{n}+{at}")
                        n += 1
                        if l.count("G-$") > 1:
                            o.append(f" GREL g{n - 1}+{at + 4}")
                    else:
                        o.append(" " + l)
        for (lo, hi) in sorted(self.cslists):
            o.append(f"S{lo:05x}:")
            for k in range(lo, hi, 2):
                o.append(f" dc.w {self.im.u16(k)}")
        self.ngrel = n
        return o


def i_sets(lines, after):
    return not any(clobbers(x) & after for x in lines)


def program():
    f = Flow()
    f.seeds()
    f.run()
    f.gaps()
    add_units(f, f.ASM_UNITS)
    p = Program(native={a: (u, w) for a, (n, u, w) in NATIVE.items()}, flow=f)
    called = {t for k, t in f.calls.values() if t}
    roots = {e: St() for e in f.funcs if f.unit.get(e) and f.unit[e].index not in f.ASM_UNITS and e not in called and e not in NATIVE}
    for e in TAKEN:                 # assembler functions called through pointers only
        roots[e] = s = St()
        s.ds, s.ss, s.bp = ("c", DG), ("c", DG), "F"
    p.forward(roots)
    p.indirect = list(roots)
    # A function may also be called through a pointer: what the compiler promises holds at every return.
    p.backward({e: W[0] | W[2] | SI_ | DI_ for e in f.funcs if e in roots or p.compiled(e) or e in TAKEN})
    return p


if __name__ == "__main__":
    import time
    t = time.time()
    p = program()
    e = Emit(p)
    C = [u.index for u in p.f.code_units if u.index not in p.f.ASM_UNITS]
    body = e.run(C)
    src = e.source(body)
    print("frameless callers", len(e.skip), "shared", [hex(x) for x in e.noskip])
    print("emitted", len(src), "lines", round(time.time() - t, 1), "s", dict(e.stats))
    print("errors", sum(e.errors.values()))
    for k, v in e.errors.most_common(60):
        print(f"  {v:5d} {k}", " ".join(f"{x:05x}" for x in e.where[k][:8]))
