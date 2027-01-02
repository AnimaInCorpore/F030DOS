"""Play the Falcon build in Hatari from a list of keys and mouse moves.

    from hatari import Session
    s = Session("name"); s.until(100, key=ENTER); s.word("bob"); s.shot(); s.run()
    python translate/hatari.py menu         through the opening and the registration to the main room

Steps are written to TIE.KEY and played by rt/falcon/test.s inside the game.  Pictures and a log of
the clock go to build/falcon/test/NAME.  Target artefact: no DOS counterpart.
"""
import bisect
import collections
import contextlib
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import wave

import falcon
from falcon import HERE, MEMTOP, OUT, ROOT
from play import ENTER, ESC, LETTERS, SPACE

os.environ.setdefault("SDL_WINDOW_ACTIVATE_WHEN_SHOWN", "0")     # else whoever types meanwhile types into the game
DEFINES = os.environ.get("DEFINES", "").split()
FLIGHT = os.environ.get("FLIGHT", "")                            # a mission: the program starts its flight at once
BIG = int(os.environ.get("BIG", "0"))
PLACE = ROOT / ("build/falcon/" + (FLIGHT or "test"))
NOT = {"hatari.py", "tour.py", "cost.py", "play.py", "storm.py", "lock.py", "falcon.py", "picture.py", "seam.py", "handover.py", "leaf.py", "frames.py", "states.py", "blocks.py", "compare.py", "synth.py", "pace.py"}             # changes here need no new build


def taken(f):
    """Lock an open file, or OSError if another process has."""
    if os.name == "nt":
        import msvcrt
        msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
    else:
        import fcntl
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)


@contextlib.contextmanager
def alone(name):
    """One process at a time: the others wait."""
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / f"{name}.lock", "w") as f:
        while True:
            try:
                taken(f)
                break
            except OSError:
                time.sleep(.2)
        yield                                   # it ends with the file


def build():
    with alone("build"):
        return made()


def made():
    f, with_ = PLACE / "hd/C/TIEF030.DAT", PLACE / "defines.txt"
    if not f.exists() or not (PLACE / "falcon.bin").exists() or not with_.exists() or with_.read_text() != " ".join(DEFINES) or any(x.stat().st_mtime > f.stat().st_mtime for x in [*HERE.glob("*.py"), *HERE.glob("rt/**/*.s"), falcon.FILM / "flight.asm", *(falcon.FILM / f"{v}.s" for v in ("planar", "dspio", *falcon.VIEW))] if x.name not in NOT):
        falcon.make(PLACE, defines=("TEST", *DEFINES), args=f"{falcon.ARGS} mission\\{FLIGHT}" if FLIGHT else falcon.ARGS)
        with_.write_text(" ".join(DEFINES))
    return PLACE


def soundtrack(avi, wav):
    """The sound of a recording as a file of its own.  Hatari does not finish the recording when it stops after
    --run-vbls: the lengths of the lists are 0, so they are not looked at."""
    kind = None
    with open(avi, "rb") as f, wave.open(str(wav), "wb") as w:
        while len(h := f.read(8)) == 8:
            k, n = struct.unpack("<4sL", h)
            at = f.tell()
            if k in (b"RIFF", b"LIST"):
                n = 4
            elif k == b"strh":
                kind = f.read(4)
            elif k == b"strf" and kind == b"auds":
                _, c, rate, _, _, bits = struct.unpack("<HHLLHH", f.read(16))
                w.setparams((c, bits // 8, rate, 0, "NONE", ""))
            elif k == b"01wb":
                w.writeframesraw(f.read(n))
            f.seek(at + n)


class Session:
    def __init__(self, name):
        self.name, self.steps, self.n, self.dumps, self.prof, self.cyc, self.drive = name, [], 0, set(), set(), {}, name

    def step(self, what, a=0, b=0, c=0):
        self.steps.append((what, a & 0xFFFF, b & 0xFFFF, c & 0xFFFF))

    def wait(self, s): self.step(1, round(s * 250))
    def pictures(self, n): self.step(2, n)
    def point(self, x, y, b=0): self.step(4, x, y, b)
    def log(self, n): self.step(5, n)
    def state(self, a, b=0): self.step(6, a, b)
    def move(self, x, y, b=0): self.step(8, x, y, b)
    def poke(self, at, v): self.step(9, at, v, at >> 16)
    def until(self, a, b=0, key=ENTER): self.step(10, key, a, b)

    def key(self, scan, hold=.06, after=.25):
        if isinstance(scan, str):
            scan = LETTERS[scan]
        self.step(3, scan)
        self.wait(hold)
        self.step(3, scan | 0x80)
        self.wait(after)

    def word(self, text):
        for c in text:
            self.key(c)

    def click(self, x, y, b=1, hold=.3, after=.6):
        self.point(x, y)
        self.wait(.2)
        self.point(x, y, b)
        self.wait(hold)
        self.point(x, y)
        self.wait(after)

    def _take(self):
        self.n += 1
        self.step(7, self.n)

    def shot(self, memory=False):
        """A picture NNN.png, and the PC's memory, NNN.mem, if wanted."""
        self._take()
        if memory:
            self.dumps.add(self.n)

    def profile(self):
        """What the program did since the last time, up to 32 seconds, 250 samples a second."""
        self._take()
        self.prof.add(self.n)

    def cycles(self, on):
        """Hatari's profiler, from cycles(True) to cycles(False): NNN.cyc."""
        self._take()
        self.cyc[self.n] = on

    def fly(self):
        """With FLIGHT: 0x1020D switches the direct start off, this puts it back until 0x673EA has seen it."""
        for k in range(200):
            self.poke(0xD3548, 1)
            self.wait(.02)
        self.poke(0xD3548, 0)

    def to_menu(self, name="bob"):
        self.until(100, 101)
        self.wait(6)
        self.shot()
        self.word(name)
        self.key(ENTER, after=1)
        self.shot()
        self.wait(2)
        self.until(110)                         # the door has opened: through it
        self.wait(4)
        self.shot()

    def names(self):
        o = []
        for l in open(PLACE / "falcon.lst", encoding="latin-1"):
            m = re.match(r"^([0-9A-F]{8}) (\w+)\s*$", l)
            if m and not l[9:].startswith(("L_", "W_", "l_", "$")):
                o.append((int(m[1], 16), m[2]))
        return sorted(o)

    def profiles(self, d, o):
        names = self.names()
        at = [a for a, _ in names]
        g = int(re.search(r"value at \(\$3f4\)\.l = \$([0-9a-f]+)", o)[1], 16) - dict((n, a) for a, n in names)["test_samples"]
        last = 0
        for f in sorted(d.glob("*.prof")):
            v = struct.unpack(">8193L", f.read_bytes())
            n, c = v[0], collections.Counter()
            for k in range(max(last, n - 8192), n):
                pc = v[1 + k % 8192] - g
                j = bisect.bisect_right(at, pc) - 1
                c["ROM" if v[1 + k % 8192] >= 0xE00000 else names[j][1] if 0 <= j and falcon.BASE <= pc < falcon.BASE + MEMTOP else "elsewhere"] += 1
            t = sum(c.values())
            print(f.name, f"{t / 250:.1f} s:", ", ".join(f"{x} {100 * y / t:.1f}" for x, y in c.most_common(40)))
            last = n

    # until the last picture, vbls retraces at most (keep: always)
    def run(self, vbls, *more, keep=False, sound=False, debug="", **options):
        build()
        place = PLACE / "drives" / self.drive   # each session has its own copy of the game: several can run at once
        c = place / "hd/C"
        falcon.game(place)
        fresh(c / "TIECD")
        option(c / "TIECD", BIG)
        if os.environ.get("SILENT"):            # as for a PC without a sound card
            f = c / "TIECD/IMUSE.INI"
            f.write_bytes(bytes(28) + f.read_bytes()[28:])
        if os.environ.get("MUSIC"):             # no sound effects
            f = c / "TIECD/IMUSE.INI"
            f.write_bytes(f.read_bytes()[:14] + bytes(14) + f.read_bytes()[28:])
        for f in ("TIEF030.DAT", "TIEF030.PRG"):
            shutil.copyfile(PLACE / "hd/C" / f, c / f)
        (c / "TIE.KEY").write_bytes(b"".join(struct.pack(">4H", *x) for x in self.steps) + bytes(8))
        d = PLACE / self.name
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        at = {n: a for a, n in self.names()}    # $3f0: where `colours` is
        for k in range(self.n + 1):             # every picture sets the breakpoint for the next
            f = d / f"{k:03d}.ini"
            f.write_text((f"screenshot {(d / f'{k:03d}.png').as_posix()}\n" if k else f"b VBL = {vbls - 20} :once :trace :quiet :file {(d / 'last.ini').as_posix()}\n")
                         + (f"savebin {(d / f'{k:03d}.mem').as_posix()} '($3f8).l' ${MEMTOP:x}\nsavebin {(d / f'{k:03d}.pal').as_posix()} '($3f0).l' $400\n"
                            f"savebin {(d / f'{k:03d}.scr').as_posix()} '(($3f0).l-${at['colours'] - at['screen']:x}).l' {640 * 480}\n" if k in self.dumps else "")
                         + (f"savebin {(d / f'{k:03d}.prof').as_posix()} '($3f4).l' $8004\n" if k in self.prof else "")
                         + (f"b ($3fc).w = {k + 1} :once :trace :quiet :file {(d / f'{k + 1:03d}.ini').as_posix()}\n" if k < self.n else "")
                         + ("" if k not in self.cyc else "profile on\n" if self.cyc[k] else f"profile save {(d / f'{k:03d}.cyc').as_posix()}\nprofile off\n")
                         + (f"savebin {(d / 'writes.bin').as_posix()} '($3ec).l' {12 * 32768}\nsavebin {(d / 'sound.bin').as_posix()} '($3e8).l' 4800\n" if k == self.n and k else "")
                         + ("quit 0\n" if k == self.n and k and not keep else ""))      # behind "profile on" nothing is read
        if debug:                               # more commands for the debugger, at the start
            with open(d / "000.ini", "a", newline="\n") as f:
                f.write(debug)
        (d / "last.ini").write_text(f"screenshot {(d / 'last.png').as_posix()}\n")
        t = time.time()                         # without a window: the mouse on the desktop would fly along
        if sound:
            more = ("--sound", "44100", "--avirecord", "true", "--avi-vcodec", "png", "--png-level", "1", "--avi-file", str(d / "run.avi"), *more)
        r = subprocess.run(falcon.hatari(place, "--fast-forward", "true", "--run-vbls", str(vbls), "--parse", str(d / "000.ini"), "--log-file", str(d / "log.txt"),
                                         "--conout", "2", "--natfeats", "true", *(() if sound else ("--sound", "off")), *more, **options), env=dict(falcon.ENV, SDL_VIDEODRIVER="dummy"), capture_output=True, text=True, errors="replace")
        o = r.stdout + r.stderr
        (d / "out.txt").write_text(o, encoding="utf-8")
        for f in d.glob("*.ini"):
            f.unlink()
        if (d / "run.avi").exists():
            soundtrack(d / "run.avi", d / "sound.wav")
            (d / "run.avi").unlink()
        for f in d.glob("*.mem"):
            f.write_bytes(f.read_bytes()[::-1])
        if self.prof and "($3f4).l = " in o:
            self.profiles(d, o)
        self.logs = [tuple(int(x, 16) for x in m) for m in re.findall(r"^([0-9a-f]{8}) ([0-9a-f]{8}) ([0-9a-f]{8}) ([0-9a-f]{8}) $", o, re.M)]
        for n, ticks, views, state in self.logs:
            print(f"{n:6d} {ticks / 250:8.2f} s {views:5d} pictures, state {state - (state >> 31 << 32)}")
        for m in re.finditer(r"^sound ((?:[0-9a-f]{8} )+)", o, re.M):
            gaps, least, dark, waited, periods, late, pages = (int(x, 16) for x in m[1].split())
            least -= least >> 31 << 32
            print(f"       sound: {periods} periods, {gaps} gaps, at least {least / 24.585 if least < 1 << 30 else 0:.0f} ms ahead, {dark / 24.585:.0f} ms for a picture, which waited {waited * 4} ms for it; {late} registers written too late; {pages} pages after the picture's begin")
        for m in re.finditer(r"stopped ((?:[0-9a-f]{8} )+)", o):
            self.crash([int(x, 16) for x in m[1].split()])
        print(f"{len(list(d.glob('*.png')))} pictures, {time.time() - t:.0f} s" + ("" if (d / "last.png").exists() or (d / f"{self.n:03d}.png").exists() else ", ended early"))
        return d

    def crash(self, v):
        names = self.names()
        at = [a for a, _ in names]
        base = falcon.BASE
        j = bisect.bisect_right(at, v[0] + base) - 1
        print(f"stopped: pc {v[0] + base:x} ({names[j][1]} + {v[0] + base - at[j]:x})  sr {v[2]:x}")
        print("  d", " ".join(f"{x:x}" for x in v[3:11]), "\n  a", " ".join(f"{x:x}" for x in v[11:18]), "\n  stack", " ".join(f"{x:x}" for x in v[18:30]))
        g, o = v[16] - falcon.BASE - MEMTOP, []      # a5: where the program is, against the listing
        for x in v[18:]:
            j = bisect.bisect_right(at, x - g) - 1
            if at[0] <= x - g < base + MEMTOP and names[j][1].startswith("F_") and x - g - at[j] < 0x4000:
                o.append(f"{names[j][1]}+{x - g - at[j]:x}")
        print("  from", " ".join(o))


def option(c, big):
    """FOPTION.CFG: eleven words, and the flight's resolution: 0 320 x 200, 1 640 x 480."""
    b = bytearray((c / "FOPTION.CFG").read_bytes())
    b[22] = big
    (c / "FOPTION.CFG").write_bytes(b)


def fresh(c):
    """The game as it came: what earlier runs saved or changed goes."""
    from pcrun import GAME
    for f in c.rglob("*"):
        g = GAME / "TIECD" / f.relative_to(c)
        if not g.exists():
            f.unlink()
        elif f.is_file() and (f.stat().st_size, f.stat().st_mtime) != (g.stat().st_size, g.stat().st_mtime):
            shutil.copy2(g, f)
    for g in (GAME / "TIECD").rglob("*"):
        f = c / g.relative_to(GAME / "TIECD")
        if g.is_file() and not f.exists():
            shutil.copy2(g, f)


def sheet(d, cols=4):
    from PIL import Image
    f = sorted(d.glob("*.png"))
    im = [Image.open(x).convert("RGB") for x in f]
    if not im:
        return
    w, h = im[0].size
    s = Image.new("RGB", (cols * w, -(-len(im) // cols) * h))
    for k, x in enumerate(im):
        s.paste(x.resize((w, h)), (k % cols * w, k // cols * h))
    s.save(d / "sheet.png")


if __name__ == "__main__":
    s = Session("menu")
    s.to_menu()
    sheet(s.run(50 * 90))
