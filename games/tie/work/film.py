#!/usr/bin/env python3
"""FILM records, the scene scripts (analysis/LFD.md section 6b).

    python work/film.py census                 # check the framing over the whole tree
    python work/film.py dump LOGO.LFD          # one file's scripts, readable
"""
import collections
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lfd                                                          # noqa: E402
from lfd_delt import decode_film                                    # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
TREE = ROOT / "game/SWTieCD/TIECD"


def films(tree=TREE):
    for f in sorted(tree.rglob("*.LF[DB]")):
        for r in lfd.parse(f.read_bytes())[0]:
            if r.type == "FILM":
                yield f, r


def census():
    n = nb = no = bad = late = 0
    args, last, first, order = collections.defaultdict(collections.Counter), collections.Counter(), collections.Counter(), 0
    for f, r in films():
        n += 1
        try:
            _, frames, bl = decode_film(r.data)
        except (ValueError, struct.error) as e:
            bad += 1
            print("BAD", f.name, r.name, e)
            continue
        for kind, name, ops in bl:
            if kind == "END":
                continue
            nb += 1
            no += len(ops)
            first[ops[0][0]] += 1
            last[ops[-1][0]] += 1
            times = [a[0] for op, a in ops if op == 3]
            order += times != sorted(times)
            late += sum(t >= frames for t in times)
            for op, a in ops:
                args[op][len(a)] += 1
    print(f"{n} films, {nb} blocks, {no} ops; {bad} do not parse")
    print("first op of a block:", dict(first), " last op:", dict(last))
    print("blocks whose op-3 values are not ascending:", order, " op-3 values >= the film's frame count:", late)
    for op in sorted(args):
        print(f"  op {op:2d}: {sum(args[op].values()):6d}  argument counts {dict(args[op])}")


def main():
    if sys.argv[1] == "census":
        return census()
    for f, r in films():
        if f.name.upper() == sys.argv[2].upper():
            v, frames, bl = decode_film(r.data)
            print(f"{f.name} {r.name}: {frames} frames")
            for kind, name, ops in bl:
                print(f"  {kind} {name}")
                line = []
                for op, a in ops:
                    if op == 3 and line:
                        print("     " + " ".join(line))
                        line = []
                    line.append(f"@{a[0]}" if op == 3 else f"{op}({','.join(map(str, a))})")
                print("     " + " ".join(line))


if __name__ == "__main__":
    main()
