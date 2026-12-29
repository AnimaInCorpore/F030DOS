"""The game on the Falcon in Hatari, led from outside while it runs, by what stories and tours for lock.py ask of it.

    from live import Falcon, led
    class There(led(Story)): ...
    pc = Falcon("name"); pc.newgame(); t = There(pc, seed)

    python translate/live.py film [small]       every refresh of the screen while the player walks, turns, fights, talks; small: 4 MB

film() finds what no still picture shows: Hatari leaves refreshes out when it is in a hurry, so a view that is on the screen while it is still
drawn, for one refresh, had never been in a test's picture.

rt/falcon/test.s says how orders and answers go to and fro, in files on the Falcon's hard disk.  Between two orders
the game stands still, but for its interrupts.  What is compared here is nothing: that is lock.py's work.  This shows that the
program for the Falcon, with its files, memory, sound and pictures, goes the whole way.
Target artefact: no DOS counterpart.
"""
import bisect
import os
import re
import shutil
import struct
import subprocess
import sys
import time

import numpy as np
from PIL import Image

import falcon
from hatari import ENTER, PLACE, Session, build
from lock import DG, ESC
from play import LETTERS
from tour import TALK

TICKS = 256                                     # a second
PICTURES = 400


class Counts:
    """How often a function was entered, as far as can be seen: it is under way now and was not before, or its question is another one."""
    def __init__(self, pc):
        self.pc, self.n, self.last = pc, {}, {}

    def __getitem__(self, at):
        self.n.setdefault(at, 0)
        return self.n[at]

    def look(self):
        for at in self.n:
            now = at in self.pc.chain and (self.pc.w(DG, 0x471A), self.pc.mem[DG * 16 + 0x4902:DG * 16 + 0x4918])
            if now and now != self.last.get(at):
                self.n[at] += 1
            self.last[at] = now


class Events:
    """In place of lock.py's: ticks."""
    def __init__(self, pc): self.pc = pc
    @property
    def value(self): return self.pc.ticks


class Falcon:
    ticks = 0

    def __init__(self, name, *more, sound=False, memory=14, minutes=600, pictures=PICTURES, **options):
        self.pictures = pictures
        self.dir = PLACE / name
        self.c = self.dir / "C"                 # its own, so that several can play at a time
        shutil.rmtree(self.dir, ignore_errors=True)
        shutil.copytree(build(), self.c, ignore=shutil.ignore_patterns("LIVE.*", "SAVE?"))
        (self.c / "UW2.KEY").write_bytes(bytes(8))
        (self.c / "LIVE.ON").write_bytes(b"")
        for k in range(pictures + 1):           # each sets the breakpoint for the next
            (self.dir / f"{k:03d}.ini").write_text((f"screenshot {(self.dir / f'{k:03d}.png').as_posix()}\n" if k else "")
                                                   + (f"b ($3fc).w = {k + 1} :once :trace :quiet :file {(self.dir / f'{k + 1:03d}.ini').as_posix()}\n" if k < pictures else ""))
        lst = (PLACE / "falcon.lst").read_text(encoding="latin-1")
        self.label = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (\w+)\s*$", lst, re.M)}
        self.funcs = sorted((a, int(n[1:], 16)) for n, a in self.label.items() if re.fullmatch(r"f[0-9a-f]{3,5}", n))
        self.starts = [a for a, _ in self.funcs]
        self.end = self.label.get("drv_hole", 1 << 32)
        self.out = open(self.dir / "out.txt", "w", encoding="utf-8")
        more += ("--sound", "44100") if sound else ("--sound", "off")
        self.run = subprocess.Popen(falcon.hatari(self.c, "--fast-forward", "true", "--run-vbls", str(minutes * 3000), "--parse", str(self.dir / "000.ini"),
                                                  "--log-file", str(self.dir / "log.txt"), "--conout", "2", "--natfeats", "true", *more, memory=memory, **options),
                                    stdout=self.out, stderr=subprocess.STDOUT)
        self.orders, self.mem, self.chain, self.shots = [], b"", [], 0
        self.cnt, self.events = Counts(self), Events(self)
        self.answer()

    # ---- to and fro ----
    def answer(self):
        f = self.c / "LIVE.OUT"
        began = time.time()
        while True:
            try:
                b = f.read_bytes()
                f.unlink()
                break
            except (FileNotFoundError, PermissionError):
                if self.run.poll() is not None:
                    raise SystemExit(f"Hatari has ended: {(self.dir / 'out.txt').read_text(errors='replace')[-600:]}")
                if time.time() - began > 300:
                    self.run.terminate()
                    raise SystemExit("the Falcon does not answer any more")
                time.sleep(.0005)
        v = struct.unpack_from(">16L", b)
        self.passes, self.here, self.calling, r, self.playing, self.views, serial, self.ticks, self.vbls, self.sixteen, self.a7, self.a6, samples, self.torn, self.early, self.pages = v
        self.ax, self.dxv = r >> 16, r & 0xFFFF
        self.lost, self.came = serial >> 16, serial & 0xFFFF            # bytes of the keyboard processor
        self.moved = samples - self.label["test_samples"]
        self.mem = bytearray(b[64 + 4096:][::-1])
        self.chain = []                         # the functions under way, the innermost first
        for k in range(64, 64 + 4092, 2):
            a = struct.unpack_from(">L", b, k)[0] - self.moved
            if self.starts[0] <= a < self.end and not a & 1:
                self.chain.append(self.funcs[bisect.bisect_right(self.starts, a) - 1][1])
        self.cnt.look()

    def on(self, flags=2, passes=1, ticks=10):
        """Send what is ordered; the game goes on so far."""
        b = b"".join(self.orders) + struct.pack(">HHLL", 0, flags, passes, ticks)
        assert len(b) <= 32768
        self.orders = []
        t = self.c / "LIVE.TMP"
        t.write_bytes(b)
        while True:
            try:
                os.replace(t, self.c / "LIVE.IN")
                break
            except PermissionError:
                time.sleep(.0005)
        self.answer()

    def steps(self, *steps, wait=True, limit=20 * TICKS):
        self.orders.append(struct.pack(">HH", 2, len(steps)) + b"".join(struct.pack(">4H", *(x & 0xFFFF for x in (*s, 0, 0, 0)[:4])) for s in steps))
        if wait:
            self.on(2 | 4, ticks=limit)

    # ---- as pcrun.PC and lock.Lock ----
    def b(self, seg, off): return self.mem[(seg << 4) + (off & 0xFFFF)]
    def w(self, seg, off): return self.b(seg, off) | self.b(seg, off + 1) << 8

    def poke(self, off, v, n=2, seg=DG):
        a, v = seg * 16 + off, [v >> 8 * k & 255 for k in range(n)]
        self.mem[a:a + n] = bytes(v)
        self.orders.append(struct.pack(f">HLH{n}H", 1, a, n, *v))

    def begin(self, at, *words):
        assert not self.calling
        self.orders.append(struct.pack(f">HLH{len(words)}H", 3, self.label[f"f{at:x}"] + self.moved, len(words), *(w & 0xFFFF for w in words)))
        self.on(2, ticks=8)

    def call(self, at, *words, limit=60):
        self.begin(at, *words)
        while self.calling:
            limit -= 1
            assert limit, f"{at:x} does not come back"
            self.on(8 | 2, ticks=TICKS)
        return self.ax

    @property
    def dx(self):
        return type("DX", (), {"value": self.dxv})

    def go(self, n):
        """As many events as the reference has in some time."""
        self.on(2, ticks=max(4, n * TICKS // 1000000))

    def down(self, scan): self.steps((3, scan))
    def up(self, scan): self.steps((3, scan | 0x80))
    def ms(self): return self.ticks * 1000 / TICKS

    def png(self, path):
        """A picture as Hatari shows it."""
        if self.shots < self.pictures:
            self.shots += 1
            self.steps((7, self.shots), (1, 8))
            f = self.dir / f"{self.shots:03d}.png"
            for k in range(100):
                if f.exists():
                    break
                self.on(2, ticks=8)
            shutil.copy(f, path)

    def newgame(self, skill=0):
        s = Session("newgame")
        s.newgame(skill)
        self.steps(*s.steps, limit=300 * TICKS)

    def close(self):
        self.run.terminate()
        self.run.wait()
        self.out.close()
        shutil.rmtree(self.c, ignore_errors=True)
        for f in self.dir.glob("*.ini"):
            f.unlink()
        for f in self.dir.glob("*.png"):
            if not f.stat().st_size:
                f.unlink()


class Out(SystemExit):
    """In the main menu again: killed, or the story is over."""


def led(kind):
    """That story or tour, played on the Falcon."""
    class Led(kind):
        base = None

        def frames(self, n):
            self.pc.on(1 | 2, n, n * (16 if self.w(0x5D56) else 100))       # there are no passes while somebody talks
            getattr(self, "felt", int)()        # what a Walker's own frames() does after them

        def mouse(self, x, y, b):
            self.x, self.y = x, y
            self.pc.steps((8, x, y, b))

        def idle(self):
            pc = self.pc
            for k in range(1000):
                if not pc.here or pc.calling or pc.orders:
                    pc.on(1 | 2, 1, 40)
                if pc.here and not pc.calling:
                    if self.base is None and not self.w(0x5D56):
                        self.base = pc.a7       # called by the main loop, nothing else under way
                    if pc.a7 == self.base:
                        return
                if self.w(0x5D56) == 0xFFFF:
                    raise Out(f"out of the game, after {pc.ms() / 1000:.0f} s")
                if not pc.here:
                    self.answer(k)
                else:
                    pc.on(1 | 2, 1, 40)
            raise SystemExit(f"no way back to the main loop, mode {self.w(0x5D56)}, {[hex(x) for x in pc.chain[:12]]}")

        def onward(self):
            """From the main menu into the first of the saved games: "Journey Onward" is chosen already.  Who dies with a button held down
            and lets go of it there, as after a blow, has chosen what lies under the pointer, in DOS as well: Escape leads back."""
            self.pc.steps((8, 4, 4, 0), *((3, LETTERS[q] | 0x80) for q in "wasdzxc"), (1, 700), (3, ESC), (1, 24), (3, ESC | 0x80), (1, 700))
            for k in range(12):
                self.pc.steps((3, ENTER), (1, 24), (3, ENTER | 0x80), (1, 700))
                if self.w(0x5D56) != 0xFFFF:
                    break
            self.idle(); self.frames(5)
    return Led


def film(small=False):
    """Views that stay for a single refresh: after them the picture was another one again, so they were not whole."""
    from quest import Story
    pc = Falcon("film4" if small else "film", "--frameskips", "0", sound=True, memory=4 if small else 14, pictures=1000)
    seen = {}

    def take(what, n, *acts):
        """n refreshes.  acts: (when, step)"""
        first, steps, acts = pc.shots + 1, [], sorted(acts, key=lambda x: x[0])
        for k in range(n):
            while acts and acts[0][0] <= k:
                steps.append(acts.pop(0)[1])
            pc.shots += 1
            steps += [(7, pc.shots), (1, 5)]
        views, early = pc.views, pc.early
        pc.steps(*steps, *(x[1] for x in acts), limit=40 * TICKS)
        seen[what] = first, pc.shots, pc.views - views, pc.early - early

    def key(c, a, b): return (a, (3, LETTERS[c])), (b, (3, LETTERS[c] | 0x80))
    def click(x, y, b, at, n=8): return (at, (8, x, y, 0)), (at + 1, (8, x, y, b)), (at + n, (8, x, y, 0))
    try:
        pc.newgame()
        t = led(Story)(pc, 1)
        t.idle(); t.frames(20)
        take("walk", 100, *key("w", 0, 95), *key("d", 30, 60))
        t.idle(); t.alive()
        take("fight", 110, *click(253, 178, 1, 0), *click(120, 85, 2, 20, 40), *click(120, 85, 2, 60, 70), *click(253, 178, 1, 95))
        t.idle(); t.teleport(1, *t.who(142)[3:5]); t.idle(); t.frames(30)
        pc.begin(TALK, *t.who(142)[:2])
        for k in range(60):
            if not pc.calling:
                break
            t.hold(LETTERS["1"] if k % 3 == 2 else 0x39, 1)
        take("after a talk", 90)
        t.idle(); take("look up and down", 90, *key("1", 0, 20), *key("3", 25, 45), *key("2", 50, 60))
        for level, x, y in (9, 31, 32), (16, 27, 33):
            t.teleport(level, x, y); t.idle(); t.frames(60); take(f"turn on level {level}", 140, *key("d", 0, 135))
        t.teleport(5, 29, 26); t.idle(); t.frames(20); take("walk and turn on level 5", 120, *key("w", 0, 60), *key("d", 50, 115))
    finally:
        pc.close()
    print(pc.pages, "pages for views")
    for what, (a, b, views, early) in seen.items():
        stay, last = [], None
        for k in range(a, b + 1):
            v = np.array(Image.open(pc.dir / f"{k:03d}.png").convert("RGB"))[80:480:2, 58:698:2][17:144, 16:224]
            if last is not None and (v == last).all():
                stay[-1][1] += 1
            else:
                stay.append([k, 1])
            last = v
        print(f"{what}: {views} views, {len(stay)} pictures of them, for one refresh only {[k for k, n in stay[1:-1] if n == 1]}, pages taken too early {early}")


if __name__ == "__main__":
    if sys.argv[1:2] != ["film"]:
        sys.exit(__doc__)
    film("small" in sys.argv)
