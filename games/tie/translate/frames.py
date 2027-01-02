"""Does the Falcon build compute the flight as the original does?

    python translate/frames.py MISSION [pairs] [seed]
    python translate/frames.py all [pairs] [seed]       several missions at once
    python translate/frames.py again MISSION [seed]     the comparison alone, with the last flight's memory

The lockstep proves the translation and picture.py what is drawn; this one takes the whole program with what is
written by hand in it.  In Hatari it flies with keys and mouse at random; now and then nothing is pressed, and its
memory is taken where the drawing of a picture begins (0x56574) and where that of the next one does.  The original
goes on from the first on the reference PC, with the time that the Falcon took, and all its memory has to be the
second.  Left out are the display, what lies below the stack pointer, what an interrupt counts, and what the
original's view (0x6258C, 0x626C0) writes: flight.s draws without that.  Of those places the ones that something
outside of the view reads would show in the rest.  It flies without a sound card: the sound engine's interrupt calls
the program when a piece of music comes to a mark, and ends a voice that the program waits for, and the reference has
no interrupts here; the lockstep has both.  SILENT= in the environment: with sound, one step in fourteen then differs there.  With BIG=1 in the environment the flight is in 640 x 480.
Target artefact: no DOS counterpart.
"""
import concurrent.futures
import ctypes as C
import os
import random
import re
import struct
import subprocess
import sys
from pathlib import Path

os.environ.setdefault("SILENT", "1")            # before hatari.py looks at it

import drivers
import picture
from picture import BIG, MISSIONS, QUIT, TOP_AT, calls
from pcrun import EAX, EBP, EBX, ECX, EDI, EDX, ESI, ESP, SHIFT

NAME = "bframes" if BIG else "frames"
BEGIN, LOOP, TICK, VIEW, CLOCK, GUN = 0x56574, 0x55DC8, 0x56281, 0x6258C, 0xEB71C, 0x37B25
DWORDS = {0xFB650, 0xFB64C, 0xFB65A, 0xEB138, 0xD2B15, 0xD2B19,         # host.s, timer: the interrupt counts there
          0xD2B09, 0xFB840}                     # and the sound engine's, which the reference leaves out


def fly(pairs, seed):
    """In Hatari: for each pair Na.reg, Na.mem (where a picture begins), Nb.reg, Nb.mem (where the next one does)"""
    import hatari
    hatari.build()
    s = hatari.Session(f"{NAME}{seed}")
    s.fly()
    r = random.Random(seed)
    s.pictures(1)
    for k in range(pairs):
        for _ in range(r.randrange(8, 20)):
            if r.random() < 0.65:
                s.move(r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
            else:
                s.key(r.choice([x for x in range(2, 0x54) if x not in QUIT]), after=.02)
            s.wait(.2 if not BIG else .4)
        s.move(0, 0)
        s.pictures(4)                           # the mouse's last way comes in packets: none may be left
        s.step(5, k + 1)                        # test.s logs it; the breakpoint below waits for that
        s.step(7, k + 1)
        s.pictures(4)
    names = {n: a for a, n in s.names()}
    move = hatari.falcon.BASE + hatari.MEMTOP - TOP_AT
    d = hatari.PLACE / "pictures" / s.name
    d.mkdir(parents=True, exist_ok=True)
    for f in d.glob("*"):
        f.unlink()
    p = lambda n: (d / n).as_posix()
    begin, tick = (f"b pc = ${names[f] - move:x} :once :trace :quiet :file " for f in ("F_56574", "F_56270"))
    for k in range(pairs):
        (d / f"{k}.ini").write_text(begin + p(f"{k}a.ini") + "\n")
        (d / f"{k}a.ini").write_text(f"r\nsavebin {p(f'{k}a.stk')} a7 $8\nsavebin {p(f'{k}a.mem')} '($3f8).l' ${hatari.MEMTOP:x}\n{tick}{p(f'{k}t.ini')}\n")
        (d / f"{k}t.ini").write_text(f"{begin}{p(f'{k}b.ini')}\n")         # not at once: the same breakpoint would hold where it stands
        (d / f"{k}b.ini").write_text(f"r\nsavebin {p(f'{k}b.mem')} '($3f8).l' ${hatari.MEMTOP:x}\n"
                                     + (f"b ($3fc).w = {k + 2} :once :trace :quiet :file {p(f'{k + 1}.ini')}\n" if k + 1 < pairs else "quit 0\n"))
    out = s.run(int(50 * (60 + pairs * (30 if BIG else 15))), keep=True, debug=f"b ($3fc).w = 1 :once :trace :quiet :file {p('0.ini')}\n")
    (d / "calls.txt").write_text("".join(f"{a - move:x} {b:x}\n" for a, b in calls()))
    regs = re.findall(r"  D0 [0-9A-F]{8}.*?\n.*?\n.*?\n.*?A7 [0-9A-F]{8}", (out / "out.txt").read_text(encoding="utf-8"), re.S)
    for k, r in enumerate(regs):
        (d / f"{k // 2}{'ab'[k % 2]}.reg").write_text(r)


def regs(f):
    return {a: int(n, 16) for a, n in re.findall(r"([AD]\d) ([0-9A-F]{8})", f.read_text())}


class Original(picture.Original):
    def next(self, mem, v, elapsed, back):
        """From one picture's begin to the next one's: its memory, the registers, and what its view has written"""
        pc = self.pc
        L = pc.lib
        C.memmove(pc.mem, mem, len(mem))
        C.memmove(C.addressof(pc.mem) + 0x110000, self.code, len(self.code))
        C.memmove(C.addressof(pc.mem) + self.quiet, b"\x31\xc0\xc3", 3)
        r = pc.R.r
        for k, n in ((EAX, "D0"), (EBX, "D1"), (ECX, "D2"), (EDX, "D3"), (ESI, "D4"), (EDI, "D5"), (EBP, "D6")):
            r[k] = v[n]
        r[ESP] = TOP_AT - v["A6"] - 4
        pc.R.ip = BEGIN + SHIFT
        struct.pack_into("<I", pc.mem, r[ESP], back + SHIFT)                    # the 68030 has return addresses on its own stack:
        struct.pack_into("<I", pc.mem, r[ESP] + 16, LOOP + SHIFT)               # these two are needed
        C.c_int.in_dll(L, "brkmask").value = 128
        C.c_int.in_dll(L, "dirty_on").value = 1
        n = C.c_uint32.in_dll(L, "ndirty")
        dirty = (C.c_uint32 * (1 << 20)).in_dll(L, "dirty")
        L.dirty_clear()
        view = set()

        def to(*at):
            while (got := pc.until(*at, GUN, limit=4 * 10**8)) == GUN:          # what it writes here for a weapon that does not
                w = r[EDI] + 0xD7                                               # fire comes from a variable without a value;
                view.update({w} if not pc.mem[w - 2] else ())                   # 0x2D5AF reads it only for one that does
                L.pc_run(1)
            if got not in at:
                raise SystemExit(f"the reference comes to {pc.R.ip - SHIFT:x}: {pc.error()}")
            return got
        if to(VIEW, back) == VIEW:
            L.dirty_clear()
            to(back)
            view.update(dirty[:n.value])
            pc.mem[0xEBF22 + SHIFT:0xEBF24 + SHIFT] = mem[0xEBF22 + SHIFT:0xEBF24 + SHIFT]      # the light's step, which flight.s leaves as
                                                    # it was: a face without light takes it into its edge's points, where nobody reads it
        L.dirty_clear()
        to(TICK)
        to(TICK + 5)                            # it has read the clock: the time that the Falcon took
        r[EAX] = r[EAX] & 0xFFFF0000 | elapsed - pc.u16(CLOCK) & 0xFFFF
        to(BEGIN)
        return bytes(pc.mem[:len(mem)]), {n: r[k] for k, n in ((EAX, "D0"), (EBX, "D1"), (ECX, "D2"), (EDX, "D3"), (ESI, "D4"), (EDI, "D5"), (EBP, "D6"), (ESP, "A6"))}, view

    def mapped(self, v):
        """The original's address for the 68030's address of a function"""
        lo, hi = (C.c_uint32.in_dll(self.pc.lib, x).value for x in ("plo", "phi"))
        return (C.c_uint32 * 0xA00000).in_dll(self.pc.lib, "taddr")[v >> 1] or v if lo <= v < hi else v


def text(w, *mems):
    """Is this in a message (84 bytes, its text from the 15th on), behind the end of the text?  0x330CC copies all of it
    from the stack: what is there comes from whatever was called before."""
    def behind(m, at):
        k = at + (w - at) // 84 * 84 + 15
        return 0 <= w - at < 300 * 84 and 0 in m[k:w]
    return all(behind(m, 0xD4C8C + SHIFT) or behind(m, struct.unpack_from("<I", m, 0xD5038 + SHIFT)[0]) for m in mems)


def compare(mission, seed=1):
    os.environ["FLIGHT"] = mission
    import numpy as np
    import falcon
    d = picture.HERE.parent / f"build/falcon/{mission}/pictures/{NAME}{seed}"
    pairs = [k for k in range(1000) if (d / f"{k}b.reg").exists()]
    if not pairs:
        raise SystemExit(f"{mission}: no pairs")
    o, bad, other, last = Original(f"{NAME}_{mission}_{seed}"), 0, 0, 0
    there = {int(a, 16): int(b, 16) for a, b in map(str.split, (d / "calls.txt").read_text().splitlines())}
    for k in pairs:
        a, b = ((d / f"{k}{x}.mem").read_bytes()[::-1] for x in "ab")
        va, vb = regs(d / f"{k}a.reg"), regs(d / f"{k}b.reg")
        elapsed = struct.unpack_from("<H", b, 0xEB6A2 + SHIFT)[0]
        back = [there.get(x) for x in struct.unpack(">2I", (d / f"{k}a.stk").read_bytes())]
        if back[1] != LOOP:
            other += 1                                              # while the window changes: another part calls it
            continue
        got, r, view = o.next(a, va, elapsed, back[0])
        x, y = np.frombuffer(got, np.uint8), np.frombuffer(b, np.uint8)
        lost = np.zeros(len(b), bool)
        lost[falcon.LOW:0x110000] = True                            # the Falcon's own code and variables, the display, the reference's services
        lost[0x46C:0x470] = True                                    # the BIOS's clock
        lost[0x110000:0x110000 + len(o.code)] = True                # the program, for the reference alone
        lost[o.quiet:o.quiet + 16] = True
        for w in DWORDS:
            lost[w + SHIFT:w + SHIFT + 4] = True
        for at, size, *_ in drivers.load().values():                # the engine and its driver go on in that interrupt
            lost[at + SHIFT:at + size + SHIFT] = True
        esp = r["A6"]
        lost[esp - 0x8000:esp + 4] = lost[esp + 16:esp + 20] = True     # and a return address
        for t in (0xDC7E4, 0xDD3E4):                                # where the last picture's stars are: view.s fills the one of
            lost[t + SHIFT:t + SHIFT + 0xC00] = True                # them that is needed, when the original draws stars again
        if a[0xEB6B2 + SHIFT]:                                      # a new window: its cockpit is on the Falcon's screen, but not
            lost[0xD5078 + SHIFT:0xD5AF8 + SHIFT] = True            # in `a`, where the original looks if a dot of the scanner fits,
            lost[0xDC414 + SHIFT:0xDC7E4 + SHIFT] = True            # and takes what is below a mark (0x4D6B8)
        seen = np.fromiter((w for w in view if w < len(b)), np.int64)
        lost[seen] = True
        q = np.nonzero((x != y) & ~lost)[0]
        words = [int(w) for w in q if not text(int(w), b, got)]
        left, done = [], set()
        for w in words:                                             # pointers to functions: the 68030's, some of them at odd places
            if w in done:
                continue
            for s in range(w - 3, w + 1):
                f, g = struct.unpack_from("<I", b, s)[0], struct.unpack_from("<I", got, s)[0]
                if f != g and o.mapped(f) == o.mapped(g):
                    done |= {s, s + 1, s + 2, s + 3}
                    break
            else:
                left.append(w)
        names = [n for n in ("D0", "D1", "D2", "D3", "D4", "D5", "D6") if o.mapped(vb[n]) != o.mapped(r[n])]
        esp_there = TOP_AT - vb["A6"] - 4
        if left or esp_there != esp:
            bad += 1
            print(f"{mission} pair {k}: {len(left)} bytes differ: " + " ".join(f"{w - SHIFT:x}:{y[w]:02x}/{x[w]:02x}" for w in left[:24]) + (f"  esp {esp_there:x}/{esp:x}" if esp_there != esp else ""), flush=True)
        if names and os.environ.get("REGS"):
            print("   registers:", " ".join(f"{n} {vb[n]:x}/{r[n]:x}" for n in names))
        last = len(view)
    print(f"{mission}: {len(pairs) - other} pictures from begin to begin, {bad} with a difference; {len(b)} bytes, {last} of them the view's; {other} while the window changed", flush=True)
    if not bad:
        for f in d.glob("*.mem"):
            f.unlink()
    return bad


def main():
    if sys.argv[1] == "all":
        pairs = sys.argv[2] if len(sys.argv) > 2 else "8"
        seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
        for m in MISSIONS:
            subprocess.run([sys.executable, __file__, "build"], check=True, stdout=subprocess.DEVNULL, env=dict(os.environ, FLIGHT=m, DEFINES=os.environ.get("DEFINES", "")))

        def one(k):
            r = subprocess.run([sys.executable, __file__, MISSIONS[k], pairs, str(seed + k)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            print("\n".join(l for l in r.stdout.splitlines() if not re.match(r"^ *\d+ +\d+\.\d\d s|^\d+ pictures", l)), flush=True)
            return r.returncode
        with concurrent.futures.ThreadPoolExecutor(6) as pool:
            failed = [m for m, code in zip(MISSIONS, list(pool.map(one, range(len(MISSIONS))))) if code]     # list: any() alone would stop the rest
        print(f"{len(MISSIONS) - len(failed)} of {len(MISSIONS)} missions without a difference" + (": not " + " ".join(failed) if failed else ""))
        sys.exit(bool(failed))
    if sys.argv[1] == "build":
        import hatari
        hatari.build()
    elif sys.argv[1] == "again":
        sys.exit(compare(sys.argv[2], *map(int, sys.argv[3:4])) > 0)
    else:
        os.environ["FLIGHT"] = sys.argv[1]
        pairs, seed = (int(x) for x in (sys.argv[2:4] + ["8", "1"][len(sys.argv) - 2:]))
        fly(pairs, seed)
        sys.exit(subprocess.run([sys.executable, __file__, "again", sys.argv[1], str(seed)]).returncode)


if __name__ == "__main__":
    main()
