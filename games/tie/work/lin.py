#!/usr/bin/env python3
"""Z_TIE__.EXE as it stands in memory: both objects, LE fixups applied.

disas_at.py shows the file's unrelocated operands; here every operand is the
address the program really uses, so strings, variables and call targets can be
read off the listing.  These are link addresses: DOS/4GW loads the program
elsewhere (work/dos_oracle.py finds where).

    python work/lin.py dis 0x88950 0x889C0      # or: dis 0x88950 60  (instructions)
    python work/lin.py fn 0x88950               # the function around an address
    python work/lin.py xref 0xC0D46             # who refers to an address
    python work/lin.py calls 0x88950            # direct calls and jumps to it
    python work/lin.py -q fn 0xA8870            # asserts collapsed to one line
    python work/lin.py str "imuse"              # strings, with their addresses
"""
import bisect
import os
import re
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
os.chdir(HERE.parent)
sys.path.insert(0, str(HERE))
import audit_fixups as af          # noqa: E402
import module_map as mm            # noqa: E402
from capstone import CS_ARCH_X86, CS_MODE_32, Cs   # noqa: E402

CODE, DATA, FILE_CODE = 0x10000, 0xC0000, 0x3D800
CODE_END = CODE + af.objs[0]["vsize"]
DATA_END = DATA + af.objs[1]["vsize"]


def load():
    """(memory from linear 0, {source: target}) with every fixup applied."""
    mem = bytearray(DATA_END)
    for i in range(af.num_pages):
        at, src = af.linear_of_page(i), af.page_file_off(i)
        page = af.data[src:src + af.page_size]
        mem[at:at + len(page)] = page
    fix = {}
    for i in range(af.num_pages):
        at = af.linear_of_page(i)
        for r in af.decode_page(i)[0]:
            for so in r["srcoffs"]:
                fix[at + so] = af.objs[r["objn"] - 1]["base"] + r["toff"]
    for s, t in fix.items():
        struct.pack_into("<I", mem, s, t)
    return mem, fix


MEM, FIX = load()
STARTS = sorted(int(line.split()[0], 16) - FILE_CODE + CODE
                for line in open("analysis/32bit/functable_v2.txt") if line.startswith("0x"))
STARTS = [s for s in STARTS if CODE <= s < CODE_END]
NAMES = {}
for m in re.finditer(r"^\| `(\w+)` \| 0x([0-9A-Fa-f]+) \|", open("analysis/functions.md", encoding="utf8").read(), re.M):
    NAMES[int(m[2], 16)] = m[1]


def modules():
    names, sites = mm.source_names(af.data), mm.reference_sites()
    out = []
    for off, name in names.items():
        a = sites.get((2, off))
        if a:
            out.append((min(a), max(a), name))
    return sorted(out)


MODULES = modules()


def module(at):
    return next((n for lo, hi, n in MODULES if lo <= at <= hi), "")


def start(at):
    i = bisect.bisect_right(STARTS, at) - 1
    return STARTS[i] if i >= 0 else CODE


def name(at):
    return NAMES.get(at) or f"FUN_{at:08X}"


def string(at):
    if not DATA <= at < DATA_END and not CODE <= at < CODE_END:
        return None
    e = MEM.find(0, at, at + 120)
    s = bytes(MEM[at:e]) if e > 0 else b""
    return s.decode("ascii") if len(s) > 2 and all(32 <= c < 127 or c in (10, 13) for c in s) else None


def dis(lo, hi=None, count=None):
    md = Cs(CS_ARCH_X86, CS_MODE_32)
    n = 0
    at = lo
    while (hi is None or at < hi) and (count is None or n < count):
        i = next(md.disasm(bytes(MEM[at:at + 16]), at, 1), None)
        if i is None:
            yield at, bytes(MEM[at:at + 1]), "db", f"{MEM[at]:#04x}", ""
            at += 1
            n += 1
            continue
        note = ""
        for o in range(at, at + i.size):
            if o in FIX:
                s = string(FIX[o])
                note += f" ; {FIX[o]:#x}" + (f" {s!r}" if s else "")
        if i.mnemonic in ("call", "jmp") and i.op_str.startswith("0x"):
            t = int(i.op_str, 16)
            if i.mnemonic == "call" or t in NAMES:
                note += f" ; {name(t)} {module(t)}"
        yield at, i.bytes, i.mnemonic, i.op_str, note
        at += i.size
        n += 1


def quiet(rows):
    """The listing without the calls of the assert function (0x9F20C): the
    code that only prepares their arguments goes too, back to the push."""
    out = []
    for r in rows:
        out.append(r)
        if r[2] == "call" and r[3] == "0x9f20c":
            line, k = "?", len(out) - 2
            while k >= 0 and len(out) - k < 40:
                if out[k][2] == "mov" and out[k][3].startswith("edx, 0x") and line == "?":
                    line = int(out[k][3][5:], 16)
                if out[k][2] == "push" and out[k][3] in ("1", "3", "2"):
                    break
                k -= 1
            keep = [x for x in out[k + 1:-1] if x[2] in ("test", "cmp") or x[2] == "call"]
            cond = "; ".join(f"{x[2]} {x[3]}" for x in keep if x[3] != "0xb0814")
            del out[k:]
            out.append((r[0], b"", "assert", f"line {line}", f" ; {cond}"))
    return out


def show(lo, hi=None, count=None):
    rows = dis(lo, hi, count)
    for at, b, m, o, note in quiet(rows) if QUIET else rows:
        if at in STARTS or at in NAMES:
            print(f"--- {name(at)} {module(at)}")
        print(f"{at:08x}  {b.hex():<20} {m:<7} {o}{note}")


QUIET = False


def main():
    global QUIET
    if "-q" in sys.argv:
        QUIET = True
        sys.argv.remove("-q")
    cmd, arg = sys.argv[1], sys.argv[2]
    if cmd == "dis":
        lo, n = int(arg, 0), int(sys.argv[3], 0) if len(sys.argv) > 3 else 40
        show(lo, n) if n > lo else show(lo, count=n)
    elif cmd == "fn":
        s = start(int(arg, 0))
        i = bisect.bisect_right(STARTS, s)
        show(s, STARTS[i] if i < len(STARTS) else CODE_END)
    elif cmd == "xref":
        t = int(arg, 0)
        for s in sorted(s for s, v in FIX.items() if v == t):
            f = start(s)
            print(f"{s:08x} in {name(f)} +{s - f:#x} {module(s)}" if s < CODE_END else f"{s:08x} (data)")
    elif cmd == "calls":
        t = int(arg, 0)
        for s in range(CODE, CODE_END - 5):
            if MEM[s] in (0xE8, 0xE9) and s + 5 + struct.unpack_from("<i", MEM, s + 1)[0] == t:
                print(f"{s:08x} {'call' if MEM[s] == 0xE8 else 'jmp '} in {name(start(s))} +{s - start(s):#x} {module(s)}")
    elif cmd == "str":
        for m in re.finditer(rb"[\x20-\x7e\r\n]{3,}", MEM):
            s = m.group().decode()
            if arg.lower() in s.lower():
                print(f"{m.start():08x} {s!r}")


if __name__ == "__main__":
    main()
