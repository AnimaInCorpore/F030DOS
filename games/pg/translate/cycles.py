"""What a Hatari profile (hatari.Session.cycles) spent, by function: python translate/cycles.py FILE.cyc [NAME ...]

With names, their instructions too.  Target artefact: no DOS counterpart.
"""
import bisect
import collections
import re
import sys
from pathlib import Path

import falcon
import hatari


def read(f, base=hatari.LOADED - falcon.ORG):
    sym = sorted((a, n) for n, a in hatari.symbols().items() if not re.match(r"I[0-9a-f]{5}$", n))
    at = [a for a, _ in sym]
    c, lines = collections.Counter(), collections.defaultdict(list)
    calls = {}
    for l in open(f, encoding="latin-1"):
        m = re.match(r"([0-9a-f]{8}) (.*?)\s+[\d,.]+% \((\d+), (\d+), (\d+), (\d+)\)", l)
        if m:
            a = int(m[1], 16)
            j = bisect.bisect_right(at, a - base) - 1
            n = "ROM" if a >= 0xE00000 else sym[j][1] if j >= 0 and falcon.ORG <= a - base < 0x300000 else "elsewhere"
            c[n] += int(m[4])
            calls.setdefault(n, int(m[3]))
            lines[n].append((a - base, m[2], int(m[3]), int(m[4]), int(m[5])))
    return c, calls, lines


if __name__ == "__main__":
    c, calls, lines = read(Path(sys.argv[1]))
    t = sum(c.values())
    print(f"{t / 16.04e6:.2f} s")
    for n, k in c.most_common(30):
        print(f"{100 * k / t:5.1f}% {k:11d} cycles, first instruction {calls[n]} times: {n}")
    for n in sys.argv[2:]:
        print(n)
        for a, x, k, y, miss in lines[n]:
            print(f"  {a:06x} {x[:62]:62s} {k:8d} {y:10d} {y / k:7.1f}  miss {miss}")
