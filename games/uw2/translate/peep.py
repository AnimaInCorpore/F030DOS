"""A look at the translated code, instruction by instruction of the program: an address that is computed for
one access only goes into that access,      lea (a4,d7.w),a0 / move.w (a0),d0   ->   move.w (a4,d7.w),d0

and what known.py needs to go on from there.  d6, d7, a0 and a1 are free from one instruction of the program
to the next.  Target artefact: no DOS counterpart.
"""
import re

INS = re.compile(r"^(?:(g\d+):)? ([a-z][\w.]*)(?: (.*))?$")
CONST = re.compile(r"^#(-?\d+|\$[0-9a-fA-F]+)$")
IDX = re.compile(r"(-?\d*)\((a[0-7]),d7\.w\)")
FLOW = ("jsr", "bsr", "jmp", "rts", "bra", "illegal", "BAD", "movem", "dc", "SEGA", "trap")


def split(a):
    """The operands of an instruction."""
    out, depth, cur = [], 0, ""
    for c in a or "":
        if c == "," and not depth:
            out.append(cur)
            cur = ""
            continue
        depth += (c == "(") - (c == ")")
        cur += c
    return out + [cur] if cur else out


def number(s):
    m = CONST.match(s)
    return None if not m else int(m[1][1:], 16) if m[1][0] == "$" else int(m[1])


def writes(op, args):
    """The registers and cells an instruction changes; None: do not know."""
    if op.startswith(FLOW):
        return None
    w = set()
    for a in args:
        for m in re.finditer(r"\((a[0-7])\)\+|-\((a[0-7])\)", a):
            w.add(m[1] or m[2])
    if op.startswith("exg"):
        return w | set(args)
    if op.startswith("db"):
        return w | {args[0]}
    if op.startswith(("cmp", "tst", "btst")) or re.fullmatch(r"b[a-z]{2}(\.\w)?", op):
        return w
    if args:
        for r in args[-1].split(":"):
            if re.fullmatch(r"[ad][0-7]|g_bp", r):
                w.add(r)
            elif r == "g_ebp":
                w |= {"g_bp"}
    return w


def segment_end(t, k):
    """The first line after k that begins another instruction of the program, or a label."""
    while k < len(t) and not t[k].startswith(";") and not (re.match(r"^[A-Za-z_]\w*:", t[k]) and not t[k].startswith("g")):
        k += 1
    return k


def tidy(t):
    """Addresses used once.  What is there already is known.py's."""
    out, k = [], 0
    n = 0
    while k < len(t):
        l = t[k]
        if l.startswith(";"):
            out.append(l)
            k += 1
            continue
        m = INS.match(l)
        if not m:
            out.append(l)
            k += 1
            continue
        op, args = m[2], split(m[3])
        # an address that is used once
        if op == "lea" and args[1] in ("a0", "a1") and (i := IDX.fullmatch(args[0])):
            e = segment_end(t, k + 1)
            hits = [j for j in range(k + 1, e) if re.search(rf"\b{args[1]}\b", t[j])]
            a = args[1]
            if hits and len(hits) == 1:
                j = hits[0]
                u = INS.match(t[j])
                free = u and not any(writes(*w) is None or writes(*w) & {"d7", i[2]} for w in ((q[2], split(q[3])) for q in map(INS.match, t[k + 1:j]) if q))
                if free and all(INS.match(q) or q.startswith(" GREL") for q in t[k + 1:j]):
                    x = re.sub(rf"(?<![\w)])(-?\d*)\({a}\)(?!\+)", lambda p: at(p[1], i), t[j]) if f"-({a})" not in t[j] else t[j]
                    if x != t[j] and not re.search(rf"[ ,(]{a}\b", x.replace(f"({i[2]},d7.w)", "")):
                        t[j] = x
                        n += 1
                        k += 1
                        continue
        out.append(l)
        k += 1
    return out, n


def at(disp, i):
    d = int(disp or 0) + int(i[1] or 0)
    return f"{d or ''}({i[2]},d7.w)"


def reuse(lines, delta):
    """The rest of an instruction with d7 off by delta, or None."""
    out = []
    for q, l in enumerate(lines):
        if "d7" not in l:
            out.append(l)
            continue
        m = INS.match(l)
        if not m:
            return None
        args = split(m[3])
        bad = []

        def change(p):
            d = int(p[1] or 0) + delta
            if not -128 <= d <= 127:
                bad.append(1)
            return f"{d or ''}({p[2]},d7.w)"
        x = IDX.sub(change, l)
        rest = IDX.sub("", l)
        if bad:
            return None
        w = writes(m[2], args)
        if re.search(r"\bd7\b", rest):
            if w and "d7" in w and args[-1] == "d7" and m[2].startswith("move") and "d7" not in IDX.sub("", ",".join(args[:-1])):
                return out + [x] + lines[q + 1:]        # d7 gets a new value: from here on as it was
            return None
        out.append(x)
    return out
