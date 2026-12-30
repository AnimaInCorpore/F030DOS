"""Play the Falcon build in Hatari from a list of keys and mouse moves.

    from hatari import Session
    s = Session("name"); s.key(1); s.views(10); s.shot(); s.run()

Steps are written to UW2.KEY and played by rt/falcon/test.s inside the game, through the
code that the keyboard processor's bytes go through.  Pictures and a log of the clock go to
build/falcon/test/NAME.  Target artefact: no DOS counterpart.
"""
import bisect
import os
import re
import shutil
import struct
import subprocess
import time
import wave

import falcon
from play import LETTERS

DEFINES = os.environ.get("DEFINES", "").split()
os.environ.setdefault("SDL_WINDOW_ACTIVATE_WHEN_SHOWN", "0")     # else whoever types meanwhile types into the game
PLACE = falcon.ROOT / "build/falcon/test"
ESC, ENTER, SPACE, CURSOR_DOWN = 1, 0x1C, 0x39, 0x50


def config(music, effects):
    """UW.CFG as the game's setup program writes it: numbers of drivers, 0 is none.  None, None: no file."""
    f = PLACE / "C/DATA/UW.CFG"
    f.unlink(missing_ok=True)
    if music is not None:
        f.write_text(f"{music} -1 388 -1\r\n{effects} 7 220 1\r\n", newline="")


def build():
    f = PLACE / "C/UW2F030.DAT"
    if not f.exists() or any(x.stat().st_mtime > f.stat().st_mtime for x in [*falcon.HERE.glob("*.py"), *falcon.HERE.glob("rt/**/*.s"), *falcon.HERE.glob("rt/**/*.asm")] if x.name not in ("hatari.py", "compare.py", "drvlock.py", "play.py", "lock.py", "show.py", "views.py", "tour.py", "pcrun.py", "route.py", "texels.py", "box86.py", "quest.py", "live.py")):
        falcon.make(PLACE, defines=("TEST", *DEFINES))
    return PLACE / "C"


def soundtrack(avi, wav):
    """The sound of a recording as a file of its own.  Hatari does not finish the recording when
    it stops after --run-vbls: the lengths of the lists are 0, so they are not looked at."""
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
            f.seek(at + n)              # not rounded up


def opl_writes(f):
    """[(256ths of a second, register << 8 | value)] of a file that Session.writes() made."""
    v = struct.unpack(">8193L", f.read_bytes())
    r = [v[1 + k % 8192] for k in range(max(0, v[0] - 8192), v[0])]
    out, up = [], 0
    for x in r:
        t = x >> 16
        if out and t + 0x8000 < (out[-1][0] & 0xFFFF):
            up += 0x10000
        out.append((t + up, x & 0xFFFF))
    return out


def pairs(d, show=False):
    """The views of Session.both(): how many pixels are not the byte's colour, and over 5 x 5 pixels, in which
    a texel more or less does not count, how many are clearly another colour.  show: NNN-both.png"""
    import numpy as np
    o = []
    for f in sorted(d.glob("*.page")):
        m = np.frombuffer(f.with_suffix(".mem").read_bytes(), np.uint8)
        t = m[0x473C0 + 0x95C:][:256].reshape(128, 2).astype(int) @ [1, 256]
        colours = np.frombuffer(f.with_suffix(".pal").read_bytes(), ">u2").astype(int)
        a = colours[m[0x4D240 + t[:, None] + np.arange(208)]][::-1]
        b = np.frombuffer(f.read_bytes(), ">u2").reshape(128, 320)[:, :208].astype(int)
        x, y = (np.stack([(p >> 11) * 8, (p >> 5 & 63) * 4, (p & 31) * 8], 2) for p in (a, b))

        def mean(p):
            p = np.pad(p, ((2, 2), (2, 2), (0, 0)), mode="edge").cumsum(0).cumsum(1)
            p = np.pad(p, ((1, 0), (1, 0), (0, 0)))
            return (p[5:, 5:] - p[:-5, 5:] - p[5:, :-5] + p[:-5, :-5]) / 25
        far = np.abs(mean(x) - mean(y)).max(2) > 14
        o.append((int(f.stem), int((a != b).sum()), int(far.sum())))
        if show:
            from PIL import Image
            Image.fromarray(np.concatenate([x, y, far[:, :, None] * np.array([255, 255, 255])], 1).astype(np.uint8)).resize((1248, 256), 0).save(d / f"{f.stem}-both.png")
    return o


class Session:
    def __init__(self, name):
        self.name, self.steps, self.n, self.dumps, self.prof, self.cyc = name, [], 0, set(), set(), {}
        self.opl, self.pairs = set(), set()

    def step(self, what, a=0, b=0, c=0):
        self.steps.append((what, a & 0xFFFF, b & 0xFFFF, c & 0xFFFF))

    def wait(self, s): self.step(1, round(s * 256))
    def views(self, n): self.step(2, n)
    def asked(self, n): self.step(6, n)
    def down(self, scan): self.step(3, scan)
    def up(self, scan): self.step(3, scan | 0x80)
    def mouse(self, x, y, b=0): self.step(4, x, y, b)
    def aim(self, x, y, b=0): self.step(8, x, y, b)
    def log(self, n): self.step(5, n)
    def poke(self, at, v, bits=0): self.step(9, at, v, bits)
    def health(self, n=60): self.step(9, 0x827E, n, 2)

    def teleport(self, level, x, y):
        """As in tour.py: the event of a spell or a trap that takes the player elsewhere."""
        self.poke(0x5DF6, x); self.poke(0x5DF8, y); self.poke(0x5DFA, level); self.poke(0x5D9C, 8, 1)
        self.wait(1); self.views(2)

    def click(self, x, y, b=1, hold=.35, after=.6):
        self.aim(x, y)
        self.wait(.1)
        self.aim(x, y, b)
        self.wait(hold)
        self.aim(x, y)
        self.wait(after)

    def key(self, scan, hold=.06, after=.25):
        if isinstance(scan, str):
            scan = LETTERS[scan]
        self.down(scan)
        self.wait(hold)
        self.up(scan)
        self.wait(after)

    def profile(self):
        """What the program did since the last time, up to 32 seconds, 256 samples a second."""
        self.n += 1
        self.step(7, self.n)
        self.prof.add(self.n)

    def cycles(self, on):
        """Hatari's profiler, from cycles(True) to cycles(False): NNN.cyc."""
        self.n += 1
        self.step(7, self.n)
        self.cyc[self.n] = on

    def writes(self):
        """The last 8,192 writes to the Ad Lib card's registers, NNN.opl: see opl_writes()."""
        self.n += 1
        self.step(7, self.n)
        self.opl.add(self.n)

    def shot(self, memory=False):
        """A picture NNN.png, and the PC's memory, NNN.mem, if wanted."""
        self.n += 1
        self.step(7, self.n)
        if memory:
            self.dumps.add(self.n)

    def both(self):
        """The next view twice, in bytes by the translation and in 16-bit pixels: see pairs()."""
        self.n += 1
        self.step(10, self.n)
        self.pairs.add(self.n)
        self.dumps.add(self.n)

    def newgame(self, skill=0):
        """As lock.newgame()"""
        for k in range(30):
            self.key(ESC, after=.9)
        for k in range(9):
            for down in range(skill if k == 6 else 0):
                self.key(CURSOR_DOWN, after=.5)
            self.key(ENTER, after=1)
        for c in "avat":
            self.key(c)
        self.key(ENTER, after=1)
        self.key(ENTER, after=1)
        self.views(1)
        self.wait(3)                        # until the colours are there

    def profiles(self, d, o):
        import collections
        names = []
        for l in open(PLACE / "falcon.lst", encoding="latin-1"):
            m = re.match(r"^([0-9A-F]{8}) (\w+)\s*$", l)
            if m and not l[9:].startswith(("L", "l_", "$")):
                names.append((int(m.group(1), 16), m.group(2)))
        names.sort()
        at = [a for a, _ in names]
        g = int(re.search(r"value at \(\$3f4\).l = \$([0-9a-f]+)", o).group(1), 16) - dict((n, a) for a, n in names)["test_samples"]
        last = 0
        for f in sorted(d.glob("*.prof")):
            v = struct.unpack(">8193L", f.read_bytes())
            n, c = v[0], collections.Counter()
            for k in range(max(last, n - 8192), n):
                pc = v[1 + k % 8192] - g
                j = bisect.bisect_right(at, pc) - 1
                c["ROM" if v[1 + k % 8192] >= 0xE00000 else names[j][1] if 0 <= j and falcon.ORG <= pc < falcon.TOP else "elsewhere"] += 1
            t = sum(c.values())
            print(f.name, f"{t / 256:.1f} s:", ", ".join(f"{x} {100 * y / t:.1f}" for x, y in c.most_common(40)))
            last = n

    def run(self, vbls, *more, sound=False, saves=None, debug="", **options):
        """saves: a game's folder to take the saved games from, such as that of a run on the reference PC."""
        c = build()
        for k in range(5):                  # a saved game changes the main menu's first answer
            shutil.rmtree(c / f"SAVE{k}", ignore_errors=True)
            if saves and (saves / f"SAVE{k}").exists():
                shutil.copytree(saves / f"SAVE{k}", c / f"SAVE{k}")
        (c / "UW2.KEY").write_bytes(b"".join(struct.pack(">4H", *x) for x in self.steps) + bytes(8))
        d = PLACE / self.name
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        for k in range(self.n + 1):         # every picture sets the breakpoint for the next
            f = d / f"{k:03d}.ini"
            f.write_text((f"screenshot {(d / f'{k:03d}.png').as_posix()}\n" if k else f"b VBL = {vbls - 20} :once :trace :quiet :file {(d / 'last.ini').as_posix()}\n")
                         + (f"savebin {(d / f'{k:03d}.mem').as_posix()} '($3f8).l' $a0000\n" if k in self.dumps else "")
                         + (f"savebin {(d / f'{k:03d}.page').as_posix()} '($3ec).l' {128 * 640}\nsavebin {(d / f'{k:03d}.pal').as_posix()} '($3e8).l' 512\n" if k in self.pairs else "")
                         + ("" if k not in self.cyc else "profile on\n" if self.cyc[k] else f"profile save {(d / f'{k:03d}.cyc').as_posix()}\nprofile off\n")
                         + (f"savebin {(d / f'{k:03d}.prof').as_posix()} '($3f4).l' $8004\n" if k in self.prof else "")
                         + (f"savebin {(d / f'{k:03d}.opl').as_posix()} '($3f0).l' $8004\n" if k in self.opl else "")
                         + (f"b ($3fc).w = {k + 1} :once :trace :quiet :file {(d / f'{k + 1:03d}.ini').as_posix()}\n" if k < self.n else ""))
        if debug:                           # more commands for the debugger, at the start
            with open(d / "000.ini", "a", newline="\n") as f:
                f.write(debug)
        at = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (faces_slips|test_samples)$", (PLACE / "falcon.lst").read_text(encoding="latin-1"), re.M)}
        slips = d / "slips.bin"             # rt/faces.s: words the 68030 took before the DSP had them
        (d / "last.ini").write_text(f"screenshot {(d / 'last.png').as_posix()}\nsavebin {slips.as_posix()} '($3f4).l - {at['test_samples'] - at['faces_slips']}' 2\n")
        if sound:                           # NAME/sound.wav
            more = ("--sound", "44100", "--avirecord", "true", "--avi-vcodec", "png", "--avi-file", str(d / "run.avi"), *more)
        else:
            more = ("--sound", "off", *more)
        t = time.time()
        r = subprocess.run(falcon.hatari(c, "--fast-forward", "true", "--run-vbls", str(vbls), "--parse", str(d / "000.ini"),
                                         "--log-file", str(d / "log.txt"), "--conout", "2", "--natfeats", "true", *more, **options), capture_output=True, text=True, errors="replace")
        o = r.stdout + r.stderr
        (d / "out.txt").write_text(o, encoding="utf-8")
        if sound:
            soundtrack(d / "run.avi", d / "sound.wav")
            (d / "run.avi").unlink()
        for f in d.glob("*.ini"):
            f.unlink()
        for f in d.glob("*.mem"):
            f.write_bytes(f.read_bytes()[::-1])
        if self.prof and "($3f4).l = " in o:
            self.profiles(d, o)
        logs = [tuple(int(x, 16) for x in m) for m in re.findall(r"([0-9a-f]{8}) ([0-9a-f]{8}) ([0-9a-f]{8}) ([0-9a-f]{8}) ", o)]
        self.logs = [(n, ticks, views, frames & 0x7FFFFFFF) for n, ticks, views, frames in logs]
        self.sixteen = [frames >> 31 for *_, frames in logs]        # while the game is played it should be 1: test.s
        for (n, ticks, views, frames), k in zip(self.logs, self.sixteen):
            print(f"{n:6d} {ticks / 256:8.2f} s {views:5d} views {frames:6d} frames {'16 bits' if k else '8 planes'}")
        if "stopped" in o:
            print(o[o.index("stopped") - 6:][:700])
        n = int.from_bytes(slips.read_bytes(), "big") if slips.exists() else None
        print(f"{len(list(d.glob('*.png')))} pictures, {time.time() - t:.0f} s" + (", ended early" if n is None else f", {n} PACKETS FROM THE DSP TORN" if n else ""))
        return d
