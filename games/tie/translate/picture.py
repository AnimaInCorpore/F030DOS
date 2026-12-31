"""Are the Falcon's pictures in flight those that the original draws?

    python translate/picture.py MISSION [first] [every] [how many] [seed]
    python translate/picture.py all [how many] [seed]   several missions at once
    python translate/picture.py again MISSION [seed]    the comparison alone, with the last flight's pictures

The Falcon build flies the mission in Hatari with keys and mouse at random.  For some pictures its PC memory is
taken where the drawing begins (0x56574) and the page when the instruments are done (after 0x3FB04).  The original
program then draws the same picture from that memory on the reference PC, and all pixels are compared.  In the
environment: BIG=1 the flight is in 640 x 480; WHAT=desk the pictures are of the flight recorder's desk, WHAT=pages of
the views and pages behind the flight's keys (the map, damage, goals, ...).  These two also leave a sheet.png.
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

HERE = Path(__file__).resolve().parent
NOTHING = 0xF0                          # view.s
BIG = int(os.environ.get("BIG", "0"))
WHAT = os.environ.get("WHAT", "")               # "": the view in flight; "desk": the recorder; "pages": every key of the flight
WIDTH, HEIGHT = (640, 480) if BIG else (320, 200)
SIZE = WIDTH * HEIGHT
MISSIONS = ("b1m3bm", "b1m1fm", "b3m2bm", "b5m4aw", "b7m4dw", "b9m1dw", "b11m1mw", "b12m4mm", "b13m5aw", "b8m6dm", "hd3m", "b4m5gm")
QUIT = {0x01, 0x10, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40, 0x41, 0x42, 0x43, 0x44, 0x57, 0x58, 0x2E, 0x1D, 0x38, 0x2A, 0x36, 0x19, 0x23, 0x1C,
        0x25, 0x32, 0x26, 0x22, 0x20, 0x2F}   # leave the flight, or a page of its own: keys, map, messages, goals, damage, film


def steps(s, last, seed):
    """Keys and mouse at random, long enough for all the pictures."""
    s.fly()
    r = random.Random(seed)
    s.pictures(1)
    for k in range((last + 60) * 2 // 3):
        if r.random() < 0.65:
            s.move(r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
        else:
            s.key(r.choice([x for x in range(2, 0x54) if x not in QUIT]), after=.02)
        s.wait(1.2 if BIG else .2)
    s.move(0, 0)


def desk(s, count, seed):
    """The camera on, a flight, out of it, the film: the recorder's desk (0x47CF4) with keys and mouse at random."""
    s.fly()
    r = random.Random(seed)
    s.pictures(2)
    s.key("c")
    for k in range(24):
        if r.random() < 0.65:
            s.move(r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
        else:
            s.key(r.choice(["t", "r", "w", "s", 0x0C, 0x0D, 0x0E, 0x1A, 0x1B]), after=.02)
        s.wait(.6 if BIG else .3)
    s.move(0, 0)
    s.key("c")
    s.pictures(2)
    s.key("q", after=1)
    s.pictures(2)
    s.key(0x39, after=6)                        # the end of the mission; 0x55F7A asks if the film is to be seen
    s.key("y", after=8)
    for k in range(count):
        for _ in range(r.randrange(2, 6)):
            x = r.random()
            if x < .4:
                s.key("p", after=r.choice((.3, 1, 3)))
            elif x < .8:
                s.key(r.choice([*"rpaftcdmvizo", 0x48, 0x50, 0x4B, 0x4D, 0x0C, 0x0D, 0x1A, 0x1B, 0x33, 0x34, 2, 3, 4, 5]))
            else:
                s.move(r.randrange(-90, 90), r.randrange(-60, 60), r.choice((0, 1, 1, 2)))
        s.move(0, 0)
        s.wait(1)
        s.step(7, k + 1)
        s.wait(3 if BIG else 1.5)
    s.wait(5)


def pages(s, count, seed):
    """Every key that does not end the flight: the map, the outside and side views, goals, damage, messages, the list of keys."""
    s.fly()
    r = random.Random(seed)
    s.pictures(2)
    for k in range(count):
        for _ in range(r.randrange(2, 7)):
            if r.random() < 0.4:
                s.move(r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
            else:
                s.key(r.choice([x for x in range(2, 0x59) if x not in LEAVE]), after=.1)
            s.wait(.4 if BIG else .2)
        s.move(0, 0)
        if r.random() < .8:
            s.key(0x3B)                         # F1 leaves every page: nothing is drawn behind one
        s.step(7, k + 1)
        s.wait(3 if BIG else 1.5)
    s.key(0x3B)
    s.wait(5)


LEAVE = {0x10, 0x2E, 0x2F, 0x1D, 0x2A, 0x36, 0x38, 0x3A, 0x45, 0x46, 0x39, 0x19}


def fly(first, every, count, seed):
    """In Hatari: for each picture N.reg, N.mem, N.pages, N.front (at its begin), N.page, N.count (when it is done)."""
    import hatari
    hatari.build()
    s = hatari.Session(f"{NAME}{seed}")
    if WHAT:
        {"desk": desk, "pages": pages}[WHAT](s, count, seed)
    else:
        steps(s, first + every * count, seed)
    names = {n: a for a, n in s.names()}
    move = hatari.falcon.BASE + hatari.MEMTOP - TOP_AT
    at = lambda n: names["big_" + n if BIG and "big_" + n in names else n] - move
    d = hatari.PLACE / "pictures" / s.name
    d.mkdir(parents=True, exist_ok=True)
    for f in d.glob("*"):
        f.unlink()
    p = lambda n: (d / n).as_posix()
    begin = f"b pc = ${at('F_56574'):x}"
    # the next picture after so many; or after the script's mark
    when = lambda k, f: f"b ($3fc).w > {k} :once :trace :quiet :file {p(f'{k}m.ini')}\n" if WHAT else f"{begin} && (${at('test_views'):x}).l > ${first + every * k - 1:x} :once :trace :quiet :file {p(f)}\n"
    for k in range(count):
        (d / f"{k}m.ini").write_text(f"{begin} :once :trace :quiet :file {p(f'{k}a.ini')}\n")
        (d / f"{k}a.ini").write_text(f"r\nsavebin {p(f'{k}.stk')} a7 $4\nsavebin {p(f'{k}.mem')} '($3f8).l' ${hatari.MEMTOP:x}\nsavebin {p(f'{k}.pages')} '(${at('page_at'):x}).l' ${3 * SIZE:x}\nsavebin {p(f'{k}.front')} ${at('view_front'):x} 2\nb pc = ${at('test_shown'):x} :once :trace :quiet :file {p(f'{k}b.ini')}\n")
        (d / f"{k}b.ini").write_text(f"savebin {p(f'{k}.page')} '(${at('screen'):x}).l' ${SIZE:x}\nsavebin {p(f'{k}.count')} ${at('test_native'):x} $dc\nsavebin {p(f'{k}.pal')} ${at('colours'):x} $400\n"
                                     + (when(k + 1, f"{k + 1}a.ini") if k + 1 < count else "quit 0\n"))
    catch = ""
    if os.environ.get("CATCH"):                 # all memory where check.s finds the first group that is not noted
        (d / "caught.ini").write_text(f"r\nsavebin {p('caught.ram')} $0 $e00000\n")
        catch = f"b pc = ${at('caught'):x} :once :trace :quiet :file {p('caught.ini')}\n"
        if Path(os.environ["CATCH"]).exists():  # or a file with other commands for the debugger
            catch = Path(os.environ["CATCH"]).read_text()
    out = s.run(int(50 * (90 + count * (16 if BIG else 10) if WHAT else 40 + (first + every * count) * (3 if BIG else .5))), keep=True, debug=when(0, "0a.ini") + catch)
    (d / "calls.txt").write_text("".join(f"{a - move:x} {b:x}\n" for a, b in calls()))
    regs = re.findall(r"  D0 [0-9A-F]{8}.*?\n.*?\n.*?\n.*?A7 [0-9A-F]{8}", (out / "out.txt").read_text(encoding="utf-8"), re.S)
    for k, r in enumerate(regs):
        (d / f"{k}.reg").write_text(r)


def calls():
    """What comes after each call of 0x56574 and 0x56270: the 68030's address, the original's"""
    import hatari
    at = 0
    for l in open(hatari.PLACE / "falcon.lst", encoding="latin-1"):
        if m := re.match(r"^\d\d:([0-9A-F]{8}) (\w+)\s+\d+:\s*bsr F_(56574|56270)\s*$", l):
            at = int(m[1], 16) + len(m[2]) // 2
        elif at and (m := re.search(r":\s*;([0-9a-f]+) ", l)):
            yield at, int(m[1], 16)
            at = 0


def taken(mission, seed):
    """The folder, [(number, registers, PC memory, page, view.s's counts, the three pages before, the one shown, the caller), ...]"""
    d, o = HERE.parent / f"build/falcon/{mission}/pictures/{NAME}{seed}", []
    there = {int(a, 16): int(b, 16) for a, b in map(str.split, (d / "calls.txt").read_text().splitlines())}
    for f in sorted(d.glob("*.page"), key=lambda f: int(f.stem)):
        b = lambda x: f.with_suffix(x).read_bytes()
        v = {a: int(n, 16) for a, n in re.findall(r"([AD]\d) ([0-9A-F]{8})", f.with_suffix(".reg").read_text())}
        o.append((int(f.stem), v, b(".mem")[::-1], b(".page"), struct.unpack(">7L4H4L4H4L4H4L4H4L4H4L4H4L4H4L4H4L", b(".count")), b(".pages"), b(".front")[1], there[int.from_bytes(b(".stk"), "big")]))
    return d, o


NAME = WHAT + ("big" if BIG else "" if WHAT else "picture")
TOP_AT = 0xB90000                               # TOP in this machine; the crash report's a5


def chunky(page):
    import numpy as np
    w = np.frombuffer(page, ">u2").reshape(HEIGHT, WIDTH // 16, 8)
    o = np.zeros((HEIGHT, WIDTH // 16, 16), np.uint8)
    for x in range(16):
        for p in range(8):
            o[:, :, x] |= ((w[:, :, p] >> 15 - x & 1) << p).astype(np.uint8)
    return o.reshape(HEIGHT, WIDTH)


class Original:
    """The reference PC, that goes on from the Falcon's memory."""
    def __init__(self, name):
        import falcon
        import hatari
        import lock
        import pcrun
        place = hatari.PLACE                    # what flew, not what has been built since
        self.pc = pc = pcrun.PC(name, falcon.ARGS, lib=lock.library(), vesa=2 * BIG)
        if pc.until(lock.MAIN) != lock.MAIN:
            raise SystemExit("the reference does not reach main()")
        L = pc.lib
        b = (place / "falcon.bin").read_bytes()
        base = falcon.BASE + falcon.MEMTOP - falcon.PROGRAM - falcon.HEAD
        move = falcon.BASE + falcon.MEMTOP - TOP_AT
        evtab, _, last, _ = struct.unpack_from(">4I", b, 0)
        tk, ta = (C.c_uint8 * 0xA00000).in_dll(L, "tkind"), (C.c_uint32 * 0xA00000).in_dll(L, "taddr")
        p = evtab - base
        while True:
            h, x = struct.unpack_from(">2I", b, p)
            p += 8
            if not h:
                break
            tk[h - move >> 1], ta[h - move >> 1] = x >> 24, (x & 0xFFFFFF) + pcrun.SHIFT
        for l in open(place / "falcon.lst", encoding="latin-1"):
            m = re.match(r"^([0-9A-F]{8}) imuse\s*$", l)
            if m:
                ta[int(m[1], 16) - move >> 1] = self.quiet = 0x15000
        C.c_uint32.in_dll(L, "plo").value, C.c_uint32.in_dll(L, "phi").value = base + falcon.HEAD - move, last - move
        L.lock_pointers()
        C.c_int.in_dll(L, "manual_time").value = 1
        self.code = bytes(pc.mem[0x110000:0x1BB000])

    def picture(self, mem, v, first, back=0x56402):
        from pcrun import EAX, EBP, EBX, ECX, EDI, EDX, ESI, ESP, SHIFT
        pc = self.pc
        C.memmove(pc.mem, mem, len(mem))
        C.memmove(C.addressof(pc.mem) + 0x110000, self.code, len(self.code))
        C.memmove(C.addressof(pc.mem) + self.quiet, b"\x31\xc0\xc3", 3)             # the sound driver: xor eax,eax; ret
        if pc.mem[0xA0000] == NOTHING:
            pc.mem[0xA0000] = first                                                 # it never clears this one
        r = pc.R.r
        for k, n in ((EAX, "D0"), (EBX, "D1"), (ECX, "D2"), (EDX, "D3"), (ESI, "D4"), (EDI, "D5"), (EBP, "D6")):
            r[k] = v[n]
        r[ESP] = TOP_AT - v["A6"] - 4
        pc.R.ip = 0x56574 + SHIFT
        struct.pack_into("<I", pc.mem, r[ESP], back + SHIFT)                        # where 0x56270 goes on, most often with 0x3FB04
        end = back + 5 if back in (0x563C8, 0x56402) else back
        C.c_int.in_dll(pc.lib, "brkmask").value = 128
        if pc.until(end, limit=10**9) != end:
            raise SystemExit("the reference does not come back: " + pc.error())
        return bytes(pc.mem[0xA0000:0xA0000 + SIZE])


def colours(f):
    import numpy as np
    from tour import falcon_colours
    return np.array(falcon_colours(f.read_bytes()), np.uint8).reshape(256, 3)


def check(mission, first=5, every=7, count=20, seed=1):
    os.environ["FLIGHT"] = mission
    os.environ.setdefault("DEFINES", "CHECK")
    fly(first, every, count, seed)
    return subprocess.run([sys.executable, __file__, "again", mission, str(seed)]).returncode   # the build has changed the program's image here


def compare(mission, seed=1):
    os.environ["FLIGHT"] = mission
    import numpy as np
    from pcrun import write_png
    d, pictures = taken(mission, seed)
    if not pictures:
        raise SystemExit(f"{mission}: no pictures")
    a, bad, last, n0, left = Original(f"{NAME}_{mission}_{seed}"), 0, None, 0, 0
    sheet = []
    for k, v, mem, page, counts, pages, front, back in pictures:
        got = chunky(page)
        first = chunky(pages[SIZE * front:][:SIZE])[0, 0]
        want = np.frombuffer(a.picture(mem, v, first, back), np.uint8).reshape(HEIGHT, WIDTH).copy()
        if got[0, 0] == first > 0xFB == want[0, 0]:     # a star at 0, 0 stays (flight.md#space); here it does not, for the
            want[0, 0] = first                          # notes of what the last picture had in a line, [CDDF0], are old ones
        lost = want == NOTHING                          # another window than in the picture before: there the last view is left
        left += lost.sum()
        y, x = np.nonzero((got != want) & ~lost)
        if len(x):
            bad += 1
            print(f"{mission} picture {k} ({'flight.s' if counts[0] > n0 else 'translated'}): {len(x)} pixels, {x.min()}..{x.max()} x {y.min()}..{y.max()}: {got[y[0], x[0]]:x} for {want[y[0], x[0]]:x}")
            if counts[0] > n0:
                was = chunky(pages[SIZE * ((front + 1) % 3):][:SIZE])
                print(f"    {(was[y, x] == got[y, x]).sum()} of them had been so on this page before")
            pal = colours(d / f"{k}.pal").tobytes()
            write_png(d / f"{k}_falcon.png", WIDTH, HEIGHT, got.tobytes(), pal)
            write_png(d / f"{k}_dos.png", WIDTH, HEIGHT, want.tobytes(), pal)
        if WHAT:
            sheet.append(colours(d / f"{k}.pal")[got][::HEIGHT // 200 or 1, ::WIDTH // 320][:200])
        last, n0 = counts, counts[0]
    if sheet:                                           # what they were pictures of
        from PIL import Image
        o = Image.new("RGB", (5 * 320, -(-len(sheet) // 5) * 204))
        for k, x in enumerate(sheet):
            o.paste(Image.fromarray(x), (k % 5 * 320, k // 5 * 204))
        o.save(d / "sheet.png")
    for k in range(min(last[3], 8)):
        print(f"    not noted: view {last[7 + 8 * k]}, page shown {last[8 + 8 * k]}, line {last[9 + 8 * k]}, group {last[10 + 8 * k]}:", *(f"{x:08x}" for x in last[11 + 8 * k:15 + 8 * k]))
    print(f"{mission}: {len(pictures)} pictures, {bad} differ; views by flight.s {last[0]}, translated {last[1]}, refused {last[2]:x}, not noted {last[3]} ({last[4]:x}), painted without a mark {last[5]} ({last[6]:x}), {left} pixels of earlier views not compared", flush=True)
    return bad


def main():
    if sys.argv[1] == "all":
        count = sys.argv[2] if len(sys.argv) > 2 else "20"
        seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
        for m in MISSIONS:                      # all with the same program, one after the other
            subprocess.run([sys.executable, __file__, "build"], check=True, env=dict(os.environ, FLIGHT=m, DEFINES=os.environ.get("DEFINES", "CHECK")))

        def one(k):
            r = subprocess.run([sys.executable, __file__, MISSIONS[k], "5", "9", count, str(seed + k)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            print("\n".join(l for l in r.stdout.splitlines() if not re.match(r"^ *\d+ +\d+\.\d\d s|^\d+ pictures", l)), flush=True)
            return r.returncode
        with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("JOBS", "8"))) as pool:
            failed = [m for m, code in zip(MISSIONS, list(pool.map(one, range(len(MISSIONS))))) if code]     # list: any() alone would stop the rest
        print(f"{len(MISSIONS) - len(failed)} of {len(MISSIONS)} missions without a difference" + (": not " + " ".join(failed) if failed else ""))
        sys.exit(bool(failed))
    if sys.argv[1] == "build":
        import hatari
        hatari.build()
        return
    if sys.argv[1] == "again":
        sys.exit(1 if compare(sys.argv[2], *map(int, sys.argv[3:])) else 0)
    a = [int(x) for x in sys.argv[2:]]
    sys.exit(1 if check(sys.argv[1], *a) else 0)


if __name__ == "__main__":
    sys.path[:0] = [str(HERE)]
    main()
