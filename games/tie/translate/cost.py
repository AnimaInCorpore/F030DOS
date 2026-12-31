"""Cycles of the 68030 for each function of the Falcon build, from Hatari's profiler.

    python translate/cost.py MISSION [from] [seconds] [least %]     a flight that starts at once
Prints for each function: % with those it calls, % of its own, calls, ms a picture.
Interrupts are in the function that they interrupted.  Target artefact: no DOS counterpart.
"""
import collections
import os
import re
import sys

CLOCK = 16_042_494


def read(path, names):
    """{name: [cycles with callees, own cycles, calls]}, all cycles; names: {address: name}"""
    own, total, cur, at = collections.Counter(), 0, None, 0
    full, calls = collections.Counter(), collections.Counter()
    tail = False
    keys = sorted(names)
    import bisect

    def of(a):
        j = bisect.bisect_right(keys, a) - 1
        return names[keys[j]] if j >= 0 and a < keys[-1] else "TOS" if a >= 0xE00000 else "elsewhere"
    for l in open(path, encoding="latin-1"):
        if l.startswith("# <callee>"):
            tail = True
        if not tail:
            m = re.match(r"^\$?([0-9A-Fa-f]{8}) .*% \((\d+), (\d+), (\d+), (\d+)\)$", l)
            if m:
                c = int(m[3])
                own[of(int(m[1], 16))] += c
                total += c
        else:
            m = re.match(r"^0x([0-9a-f]+): (.*), (\w+)$", l.strip())
            if not m:
                continue
            for x in re.finditer(r"0x([0-9a-f]+) = (\d+) (\w)(?: (\d+)/(\d+)/(\d+)/(\d+)/(\d+))?", m[2]):
                if x[3] == "s" and x[4]:
                    caller = of(int(x[1], 16))
                    if caller != m[3]:          # not itself again
                        full[m[3]] += int(x[6])
                    calls[m[3]] += int(x[2])
    return own, full, calls, total


def main():
    os.environ["FLIGHT"] = sys.argv[1]
    import hatari
    begin = float(sys.argv[2]) if len(sys.argv) > 2 else 17
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 else 8
    least = float(sys.argv[4]) if len(sys.argv) > 4 else 1
    hatari.build()
    s = hatari.Session(("costbig" if hatari.BIG else "cost") + os.environ.get("MONITOR", ""))
    s.fly()
    s.wait(begin)
    s.cycles(True)
    s.wait(seconds)
    s.cycles(False)
    s.shot()
    move = hatari.falcon.BASE + hatari.MEMTOP - RUNS_AT
    names = {a - move: n for a, n in s.names() if a - move > 0}
    f = hatari.PLACE / f"symbols{hatari.BIG}.txt"
    f.write_text("".join(f"{a:08x} T {n}\n" for a, n in names.items() if not n.startswith("test_") and n.upper() != n))
    d = s.run(int(75 * (begin + seconds + 30)), debug=f"symbols {f.as_posix()}\n")
    show(d / "002.cyc", names, s.logs[1][2] - s.logs[0][2], least)


RUNS_AT = 0xB90000                              # TOP in this machine; the crash report's a5


def show(path, names, pictures, least=1):
    own, full, calls, total = read(path, names)
    print(f"{total / CLOCK:.2f} s, {pictures} pictures: {total / CLOCK * 1000 / max(pictures, 1):.0f} ms each")
    for n in sorted(set(own) | set(full), key=lambda n: -max(full[n], own[n])):
        a, b = 100 * full[n] / total, 100 * own[n] / total
        if max(a, b) >= least:
            print(f"{n:12s} {a:6.1f} % {b:6.1f} % {calls[n]:7d}  {max(full[n], own[n]) / CLOCK * 1000 / max(pictures, 1):7.1f} ms  own {own[n] / CLOCK * 1000 / max(pictures, 1):6.1f}")


if __name__ == "__main__":
    main()
