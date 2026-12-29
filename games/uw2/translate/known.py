"""What the registers still have: the translated code does not load it again.

The game's compiler kept nothing in registers from one statement to the next: `mov bx,[2552h]` stands before
every use of the pointer, and each costs the 68030 a fetch of the instruction and one of the word.  This pass
goes over the text after peep.py and gives every value a number: a word of the data segment (disp(a4)) or
of the frame (disp(a5)), the halves of the data registers, segment registers, the index in d7, a0 and a1.

  a load of what the register has           goes away, or is `tst` where its flags are looked at
  a load of what another register has       takes it from there, also as an operand
  `les` and `mov es` of the same segment    SEGA goes away and d6 with it
  index and base that are still there       as in peep.py, but also across forward branches

A label keeps what all ways to it agree on, if all of them are branches further up; nothing is known at any
other label, behind a call or around cli and sti (g_quiet).  A store through a pointer or an index makes all
of the memory unknown; one to a fixed cell only the cells it touches (the stack does not reach into the
data segment's variables, and what is pushed not into the frame: lock.py compares both).  An interrupt's
change of a cell can be seen later than before, but at the next turn of a loop at the latest.

Then the branches: `jcc over / jmp far` of a compiler for the 8086 becomes one branch, a branch to a branch
goes to its end, and one to a function's end is that end.  Target artefact: no DOS counterpart.
"""
import collections
import re

from peep import INS, number, reuse, segment_end, split, writes

NAMED = re.compile(r"^(-?\d*)\((a[45])\)$|^(g_(?:es|ds|gs|bp))$")
LABEL = re.compile(r"^([A-Za-z_]\w*):$")
WORDS = re.compile(r"(?<![\w$.])([A-Za-z_]\w*)")
DATA = re.compile(r"^d[0-7]$")
ADDR = re.compile(r"^a[0-6]$")
SOURCES = {"move", "add", "sub", "cmp", "and", "or", "tst", "muls", "mulu", "divs", "divu"}
SETS = {"moveq", "clr", "and", "or", "eor", "not", "tst", "cmp", "add", "sub", "addq", "subq", "lsl", "lsr", "asr", "asl", "ext", "extb", "swap",
        "mulu", "muls", "divu", "divs", "neg", "move", "SEGA"}
NEUTRAL = {"lea", "exg", "movem", "btst", "bset", "bclr", "pea", "nop"}
ENDS = {"bra", "jmp", "rts", "illegal", "BAD"}
INVERSE = {"eq": "ne", "cc": "cs", "hi": "ls", "ge": "lt", "gt": "le", "pl": "mi", "vc": "vs"}
INVERSE |= {v: k for k, v in INVERSE.items()}
BCC = re.compile(r"^b(" + "|".join(INVERSE) + r")(\.\w)?$")


def low(v):
    """The number of a word's low byte."""
    return ("c", v[1] & 255) if v[0] == "c" else ("b", v)


class State:
    __slots__ = "r", "m", "b", "a"

    def __init__(self, o=None):
        self.r = {k: list(v) for k, v in o.r.items()} if o else {}      # data register: [high word, low word, low byte]
        self.m = dict(o.m) if o else {}                                # (base, offset): the word there
        self.b = dict(o.b) if o else {}                                # the byte
        self.a = dict(o.a) if o else {}                                # address register

    def meet(self, o):
        for k, v in list(self.r.items()):
            w = o.r.get(k, (None,) * 3)
            self.r[k] = [x if x == y else None for x, y in zip(v, w)]
        for d, e in ((self.m, o.m), (self.b, o.b), (self.a, o.a)):
            for k in [k for k, v in d.items() if e.get(k) != v]:
                del d[k]


class Pass:
    def __init__(self, t, outside):
        self.t, self.n, self.count = t, 0, collections.Counter()
        self.where = {m[1]: k for k, l in enumerate(t) if (m := LABEL.match(l))}
        self.left = collections.Counter()
        for l in t:
            if not l.startswith(";") and not LABEL.match(l):
                self.left.update(x for x in WORDS.findall(l) if x in self.where)
        self.outside = outside

    def new(self):
        self.n += 1
        return ("n", self.n)

    # ---- values ------------------------------------------------------------------------------
    def reg(self, r):
        v = self.s.r.setdefault(r, [None, None, None])
        for k in (0, 1):
            if v[k] is None:
                v[k] = self.new()
        if v[2] is None:
            v[2] = low(v[1])
        return v

    def name(self, x):
        """(base, offset) of a cell with a name."""
        m = NAMED.match(x)
        return None if not m else (m[3], 0) if m[3] else (m[2], int(m[1] or 0))

    def word(self, c):
        if c not in self.s.m:
            self.s.m[c] = self.new()
            self.s.b.setdefault((c[0], c[1] + 1), low(self.s.m[c]))
        return self.s.m[c]

    def value(self, x, z):
        """A move's source: [high, low, byte], as much of it as its size has; None: not known here."""
        c = self.name(x)
        if c:
            if z == "l":
                h, l = self.word(c), self.word((c[0], c[1] + 2))
                return [h, l, low(l)]
            if z == "w":
                l = self.word(c)
                return [None, l, self.s.b.setdefault((c[0], c[1] + 1), low(l))]
            return [None, None, self.s.b.setdefault(c, self.new())]
        if DATA.match(x):
            v = self.reg(x)
            return [v[0] if z == "l" else None, v[1] if z != "b" else None, v[2]]
        n = number(x)
        if n is not None:
            return [("c", n >> 16 & 0xFFFF) if z == "l" else None, ("c", n & 0xFFFF) if z != "b" else None, ("c", n & 255)]
        return None

    def put(self, r, v, z):
        o = self.reg(r)
        if z == "l":
            o[0] = v[0] if v else self.new()
        if z != "b":
            o[1] = v[1] if v else self.new()
            o[2] = v[2] if v else low(o[1])
        else:
            o[1], o[2] = self.new(), v[2] if v else self.new()

    def forget(self, c, z):
        """What a store to a cell touches; c None: anywhere."""
        s = self.s
        if c is None:
            s.m = {k: v for k, v in s.m.items() if k[0][0] == "g"}
            s.b = {k: v for k, v in s.b.items() if k[0][0] == "g"}
            return
        n = {"b": 1, "w": 2, "l": 4}[z]
        for k in range(c[1] - 1, c[1] + n):
            s.m.pop((c[0], k), None)
        for k in range(c[1], c[1] + n):
            s.b.pop((c[0], k), None)

    def store(self, c, v, z):
        self.forget(c, z)
        if v is None:
            return
        s, (b, o) = self.s, c
        if z == "b":
            s.b[c] = v[2]
            return
        if z == "l":
            s.m[c], s.b[b, o + 1] = v[0], low(v[0])
            o += 2
        s.m[b, o], s.b[b, o + 1] = v[1], v[2]

    # ---- flags -------------------------------------------------------------------------------
    def quiet(self, k):
        """Are the flags set again before somebody looks at them, from line k on?"""
        t = self.t
        while k < len(t):
            e = self.effect(t[k])
            if e is not None:
                return e
            k += 1
        return False

    def effect(self, l):
        """A line and the flags: True sets them, False may look at them, None neither."""
        if l.startswith((";", " GREL")) or LABEL.match(l):
            return None
        m = INS.match(l)
        op = m[2].split(".")[0] if m else l.split()[0]
        a = split(m[3]) if m else []
        if op in NEUTRAL or op in ("move", "add", "sub", "addq", "subq") and a and re.fullmatch(r"a[0-7]", a[-1]):
            return None
        return op in SETS and not any("ccr" in x or x == "sr" for x in a)

    # ---- the pass ----------------------------------------------------------------------------
    def run(self):
        t, out = self.t, []
        came = collections.defaultdict(list)            # label: what is known at the branches to it
        self.s, k, group = State(), 0, 0
        while k < len(t):
            l = t[k]
            m = LABEL.match(l)
            if l.startswith(";") or m:
                self.dead6(out, group, k)
                if self.s:
                    self.s.r.pop("d6", None)
                out.append(l)
                group = len(out)
                k += 1
                if m:
                    q = m[1]
                    if q in self.outside or q[0] in "fR" or len(came[q]) != self.left[q]:
                        self.s = State()
                    elif came[q]:
                        ways = came[q] + ([self.s] if self.s else [])
                        self.s = State(ways[0])
                        for w in ways[1:]:
                            self.s.meet(w)
                    elif self.s is None:
                        self.s = State()
                    came.pop(q, None)
                continue
            if self.s is None:                          # behind a jump, and nobody comes here
                self.s = State()
            m = INS.match(l)
            if l.startswith(" SEGA"):
                k += 1
                self.segment(l, out)
                continue
            if not m:
                out.append(l)
                k += 1
                if l.startswith(" BAD"):
                    self.s = None
                elif not l.startswith(" GREL"):
                    self.s = State()
                continue
            k = self.one(k, l, m[1], m[2], split(m[3]), out, came)
        self.dead6(out, group, k)
        return out

    def segment(self, l, out):
        r, s = l.split()[1].lower(), self.s
        v = self.reg("d6")
        w = ("seg", v[1]) if v[0] == ("c", 0) else None
        if w and s.a.get(r) == w:
            self.count["segment"] += 1
            self.calm = True
            return
        out.append(l)
        for x in ("d6", "d7"):
            s.r.pop(x, None)
        s.a.pop("a0", None)
        s.a.pop(r, None)
        if w:
            s.a[r] = w

    def one(self, k, l, lab, op, a, out, came):
        t, s = self.t, self.s
        base, _, z = op.partition(".")
        g = f"{lab}:" if lab else ""

        def keep(text=None):
            out.append(l if text is None else text)
            if lab and k + 1 < len(t) and t[k + 1].startswith(" GREL"):
                out.append(t[k + 1])

        nxt = k + 2 if lab and k + 1 < len(t) and t[k + 1].startswith(" GREL") else k + 1
        # branches
        if base in ENDS or base.startswith("b") and (base[1:] in INVERSE or base == "bsr") or base.startswith("db") or base == "jsr":
            out.append(l)
            if base in ("jsr", "bsr"):
                self.s = State()
            elif a and a[-1] in self.where:
                came[a[-1]].append(State(s))
                if base.startswith("db") and DATA.match(a[0]):
                    came[a[-1]][-1].r.pop(a[0], None)
                    s.r.pop(a[0], None)
            if base in ENDS:
                self.s = None
            return nxt
        # the index
        if op == "move.w" and a[1] == "d7" and number(a[0]) is not None and k + 1 < len(t) and (q := INS.match(t[k + 1])) and q[2] == "sub.w":
            r = split(q[3])
            if r[1] == "d7" and (DATA.match(r[0]) and r[0] < "d6" or r[0] == "g_bp"):
                v = self.reg(r[0])[1] if r[0] != "g_bp" else self.word(("g_bp", 0))
                c, d7 = number(a[0]) & 0xFFFF, self.reg("d7")
                h = d7[1]
                if h[0] == "x" and h[2] == v:
                    e = segment_end(t, k + 2)
                    new = reuse(t[k + 2:e], (c - h[1] + 0x8000 & 0xFFFF) - 0x8000)
                    if new is not None:
                        t[k + 2:e] = new
                        self.count["index"] += 1
                        return k + 2
                out.extend([l, self.operand(t[k + 1], k + 1)])
                d7[1] = ("x", c, v)
                d7[2] = low(d7[1])
                return k + 2
        if base == "move" and z in "bwl" and len(a) == 2 and not any(x in ("ccr", "sr") for x in a):
            return self.move(k, l, g, op, z, a, keep, nxt)
        if op == "moveq" or base == "clr" and DATA.match(a[0]):
            n = number(a[0]) if op == "moveq" else 0
            z = "l" if op == "moveq" else z
            n = n - 256 if op == "moveq" and n > 127 else n
            v = [("c", n >> 16 & 0xFFFF), ("c", n & 0xFFFF), ("c", n & 255)]
            r = a[-1]
            if self.same(r, v, z) and self.quiet(nxt):
                self.count["constant"] += 1
                return nxt
            keep()
            self.put(r, v, z)
            return nxt
        if base == "clr":
            keep()
            c = self.name(a[0])
            v = [("c", 0)] * 3
            self.store(c, v, z) if c else self.wild(a[0])
            return nxt
        if op == "swap":
            keep()
            v = self.reg(a[0])
            v[0], v[1] = v[1], v[0]
            v[2] = low(v[1])
            return nxt
        if op == "ext.l" or op == "ext.w":
            v = self.reg(a[0])
            q = ("s", v[1]) if z == "l" else ("t", v[2])
            if v[0 if z == "l" else 1] == q and self.quiet(nxt):
                self.count["constant"] += 1
                return nxt
            keep()
            b = v[2]
            v[0 if z == "l" else 1] = q
            v[2] = b
            return nxt
        if op == "exg":
            keep()
            if all(DATA.match(x) for x in a):
                s.r[a[0]], s.r[a[1]] = self.reg(a[1]), self.reg(a[0])
            else:
                for x in a:
                    s.r.pop(x, None)
                    s.a.pop(x, None)
            return nxt
        if op == "lea" and re.fullmatch(r"[aA][01]", a[1]) and (q := re.fullmatch(r"(-?\d*)\((a[0-4]),d7\.w\)", a[0])):
            b = "a4" if q[2] == "a4" else s.a.get(q[2])
            r = a[1].lower()
            v = ("lea", b, self.reg("d7")[1], q[1]) if b else None
            if v and s.a.get(r) == v:
                self.count["lea"] += 1
                return nxt
            keep()
            s.a.pop(r, None)
            if v:
                s.a[r] = v
            return nxt
        # everything else: operands that are in a register, then what it changes
        w = writes(op, a)
        if w is None:
            keep()
            self.s = State()
            return nxt
        x = self.operand(l, k)
        step = number(a[0]) if op in ("addq.w", "add.w", "subq.w", "sub.w") and len(a) == 2 and DATA.match(a[1]) else None
        keep(x)
        for r in w:
            r = r.lower()
            if DATA.match(r):
                o = self.reg(r)
                was = o[1]
                self.put(r, None, z if z in ("b", "w") and base not in ("muls", "mulu", "divs", "divu", "extb", "bfextu", "bfexts", "bfffo") else "l")
                h = s.r.get("d7", [None] * 3)[1]
                if step is not None and h and h[0] == "x" and h[2] == was:
                    s.r["d7"][1] = ("x", h[1] + (step if base[0] == "a" else -step) & 0xFFFF, o[1])
                    s.r["d7"][2] = None
            elif r == "g_bp":
                self.forget(("g_bp", 0), "w")
            else:
                self.address(r)
        if op == "lea" and a[1].lower() in ("a0", "a1"):
            s.a.pop(a[1].lower(), None)
        if a and base not in ("cmp", "tst", "btst", "lea", "pea"):
            d = a[-1]
            if "(" in d or d.startswith("g_"):
                c = self.name(d)
                self.forget(c, z or "b") if c else self.wild(d)
        if any("g_quiet" in x or "g_ebp" in x for x in a):
            self.s = State()
        return nxt

    def address(self, r):
        self.s.a.pop(r, None)
        if r == "a5":
            for d in (self.s.m, self.s.b):
                for c in [c for c in d if c[0] == "a5"]:
                    del d[c]

    def wild(self, d):
        """A store to an address without a name."""
        if d in ("(a6)+", "-(a7)", "(a7)", "(a6)"):     # pushed: behind the frame, or not the program's memory at all
            return
        self.forget(None, "b")

    def same(self, r, v, z):
        o = self.s.r.get(r)
        return bool(o) and (z != "l" or o[0] == v[0] and v[0] is not None) and (z == "b" or o[1] == v[1] and v[1] is not None) \
            and (o[2] if o[2] is not None or o[1] is None else low(o[1])) == v[2] and v[2] is not None

    def holder(self, x, z):
        """A data register that has what a cell has."""
        c = self.name(x)
        if not c or z not in ("b", "w", "l"):
            return None
        v = self.value(x, z)
        for r in ("d0", "d1", "d2", "d3", "d4", "d5", "d6", "d7"):
            if self.same(r, v, z):
                return r
        return None

    def operand(self, l, k):
        """The instruction with an operand from a register that has it instead of from memory."""
        m = INS.match(l)
        a = split(m[3])
        base, _, z = m[2].partition(".")
        if base in SOURCES and a and (r := self.holder(a[0], z)):
            a[0] = r
        elif base in ("cmp", "btst") and len(a) == 2 and (r := self.holder(a[1], z if base == "cmp" else "b")) and (base == "cmp" or number(a[0]) is not None and number(a[0]) < 8):
            a[1] = r
        else:
            return l
        self.count["operand"] += 1
        return (f"{m[1]}: " if m[1] else " ") + m[2] + " " + ",".join(a)

    def move(self, k, l, g, op, z, a, keep, nxt):
        s, t = self.s, self.t
        x, d = a
        # a base of rt's memory map
        if ADDR.match(d):
            v = ("k", x) if x.startswith("#") else None
            if v and s.a.get(d) == v:
                self.count["base"] += 1
                return nxt
            y = self.operand(l, k) if z != "b" else l
            keep(y)
            for r in writes(op, a):
                self.address(r) if not DATA.match(r) else s.r.pop(r, None)
            if v:
                s.a[d] = v
            return nxt
        v = self.value(x, z)
        if DATA.match(d):
            if v and self.same(d, v, z):
                self.count["load"] += 1
                if not self.quiet(nxt):
                    keep(f"{g} tst.{z} {d}")
                return nxt
            y = l
            if not DATA.match(x) and (r := self.holder(x, z)):
                y = f"{g} move.{z} {r},{d}"
                self.count["operand"] += 1
            keep(y)
            for r in writes(op, a) - {d}:
                self.address(r) if not DATA.match(r) else s.r.pop(r, None)
            self.put(d, v, z)
            return nxt
        c = self.name(d)
        if c and v and c[0] in ("g_es", "g_ds", "g_gs") and s.m.get(c) == v[1] and z == "w" and self.quiet(nxt):
            self.count["segment word"] += 1
            return nxt
        y = l
        if not DATA.match(x) and (r := self.holder(x, z)):
            y = f"{g} move.{z} {r},{d}"
            self.count["operand"] += 1
        keep(y)
        for r in writes(op, a):
            if ADDR.match(r):
                self.address(r)
        if d == "g_ebp":
            self.s = State()
        elif c:
            self.store(c, v, z)
        else:
            self.wild(d)
        return nxt

    calm = False                # a SEGA went away: nobody looks at the flags it would have left

    def dead6(self, out, at, k):
        """d6 is free at the end of an instruction of the program, line k: what was only for a segment that is
        known goes."""
        live, calm = False, self.calm or None
        self.calm = False
        for j in range(len(out) - 1, at - 1, -1):
            l = out[j]
            m = INS.match(l)
            if l.startswith(" SEGA") or m and m[2] == "jsr":
                live = True
                continue
            if not m or not re.search(r"\bd6\b", l):
                continue
            a = split(m[3])
            base = m[2].partition(".")[0]
            alone = a[-1] == "d6" and base in ("move", "moveq", "clr", "swap", "lsl", "lsr", "and", "ext") and not any("ccr" in x or ")+" in x or "-(" in x for x in a) and not m[1]
            if not live and alone:
                if calm is None:
                    calm = self.quiet(k)
                if next((e for e in map(self.effect, out[j + 1:]) if e is not None), calm):
                    del out[j]
                    self.count["d6"] += 1
                    continue
            live = not (a[-1] == "d6" and (base == "moveq" or m[2] == "move.l" and "d6" not in a[0]))
        # only the low half of a long is left: les with a segment that is known
        r = [j for j in range(at, len(out)) if re.search(r"\bd6\b", out[j])]
        if len(r) == 2 and r[1] == r[0] + 1 and (m := re.match(r"^ move\.l (-?\d*)\((a[45])\),d6$", out[r[0]])) and (q := re.match(r"^ move\.w d6,(d[0-5])$", out[r[1]])):
            out[r[0]:r[1] + 1] = [f" move.w {int(m[1] or 0) + 2 or ''}({m[2]}),{q[1]}"]
            self.count["d6"] += 1


def branches(t, outside):
    """Fewer jumps, no other code."""
    where = {m[1]: k for k, l in enumerate(t) if (m := LABEL.match(l))}
    n = collections.Counter()

    def real(k, many=1):
        """The first instructions from line k on, over labels and remarks."""
        r = []
        while k < len(t) and len(r) < many:
            if t[k] and not t[k].startswith(";") and not LABEL.match(t[k]):
                r.append(t[k])
            k += 1
        return r

    def end(q):
        for _ in range(8):
            r = real(where[q])
            m = r and re.match(r"^ bra(?:\.\w)? (\w+)$", r[0])
            if not m or m[1] not in where or m[1] == q:
                break
            q = m[1]
        return q
    out = list(t)
    for k, l in enumerate(t):
        m = re.match(r"^ (b(?:ra|%s))((?:\.\w)?) (\w+)$" % "|".join(INVERSE), l)
        if not m or m[3] not in where or out[k] is None:
            continue
        q = end(m[3])
        if q != m[3]:
            out[k] = f" {m[1]} {q}"
            n["further"] += 1
        if m[1] != "bra":                               # over a jump: the other way round
            j = k + 1
            while t[j].startswith(";"):
                j += 1
            b = re.match(r"^ bra(?:\.\w)? (\w+)$", t[j])
            i = j + 1
            while i < len(t) and (t[i].startswith(";") or LABEL.match(t[i])) and t[i] != m[3] + ":":
                i += 1
            if b and b[1] in where and i < len(t) and t[i] == m[3] + ":":
                out[k] = f" b{INVERSE[m[1][1:]]} {end(b[1])}"
                out[j] = None
                n["over"] += 1
        elif out[k] is not None:                        # to the end of the function
            r = real(where[q], 3)
            for e in ([" rts"], [" move.l (a7)+,a5", " rts"]):
                if r[:len(e)] == e:
                    out[k] = "\n".join(e)
                    n["end"] += 1
            if re.match(r"^ lea -?\d+\(a5\),a6$", r[0]) and r[1:] == [" move.l (a7)+,a5", " rts"]:
                out[k] = "\n".join(r)
                n["end"] += 1
    r = []
    for l in out:
        if l is not None:
            r += l.split("\n")
    return r, n


def tidy(t, outside):
    """outside: every name that something else than this text goes to."""
    p = Pass(list(t), outside)
    a = p.run()
    b, n = branches(a, outside)
    return b, p.count + n


if __name__ == "__main__":
    import build

    build.OUT.joinpath("uw2.lines").unlink(missing_ok=True)
    build.translated()
