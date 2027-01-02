"""Play the game in the lockstep: keys, mouse and pictures.

    python translate/play.py menu|rooms|random [seed] [rounds]

Target artefact: no DOS counterpart.
"""
import ctypes as C
import random
import sys
import time

from lock import Lock
from pcrun import CODED, OUT, SHIFT

ESC, ENTER, SPACE = 1, 0x1C, 0x39
LETTERS = {c: s for row, s0 in (("qwertyuiop", 0x10), ("asdfghjkl", 0x1E), ("zxcvbnm", 0x2C)) for s, c in enumerate(row, s0)}


class Game(Lock):
    def __init__(self, name="play", ticks=400, big=False, **k):
        """big: the flight in 640 x 480"""
        self.wide = big
        super().__init__(name, vesa=2 if big else 0, **k)
        self.start()
        C.c_uint32.in_dll(self.lib, "tick_every").value = ticks
        self.film, self.seen, self.quiet = [], [], False

    # what the program holds
    @property
    def state(self):
        p = self.u32(0xF56F8)
        return self.u16(p - SHIFT + 0x14) if SHIFT < p < 0x207000 else -1

    @property
    def ticks(self):
        return C.c_uint32.in_dll(self.lib, "tick_count").value

    def both(self, a, v, n=2):
        """Change memory on both sides."""
        for k in range(n):
            b = v >> 8 * k & 255
            self.mem[a + SHIFT + k] = b
            self.host[0xFFFFFF - a - SHIFT - k] = b

    # input
    def point(self, x, y):
        self.both(0xD2BE6, x)
        self.both(0xD2BE8, y)

    def buttons(self, b):
        self.lib.pc_event(self.R.count, 3, b, 0, 0)

    def step(self, n=20000):
        """On by n events; notes the states it comes through."""
        self.go(n)
        s = self.state
        if not self.seen or self.seen[-1] != s:
            self.seen.append(s)
            if not self.quiet:
                print(f"  state {s} at event {self.events.value}, tick {self.ticks}", flush=True)

    def shot(self):
        self.film.append(self.picture())

    def click(self, x, y, wait=60000, b=1):
        self.point(x, y)
        self.step(20000)
        self.buttons(b)
        self.step(20000)
        self.buttons(0)
        self.step(wait)

    def tap(self, scan, wait=30000, hold=20000):
        assert self.lib.lock_key(scan) == 1, self.lerr()
        self.step(hold)
        assert self.lib.lock_key(scan | 0x80) == 1, self.lerr()
        self.step(wait)

    def word(self, text):
        for c in text:
            self.tap(LETTERS[c], 10000, 5000)

    def until_state(self, *states, tries=200, key=None, wait=50000):
        for _ in range(tries):
            if self.state in states:
                return self.state
            if key:
                self.tap(key, wait)
            else:
                self.step(wait)
        raise SystemExit(f"state {self.state}, not {states}")

    def sheet(self, path, cols=6):
        from PIL import Image
        w, h = 320, 240
        s = Image.new("RGB", (cols * w, -(-len(self.film) // cols) * h))
        for k, (iw, ih, px, pal) in enumerate(self.film):
            im = Image.frombytes("P", (iw, ih), px)
            im.putpalette(pal)
            im = im.convert("RGB")
            s.paste(im if iw == w else im.resize((w, h), Image.LANCZOS), (k % cols * w, k // cols * h))
        s.resize((s.width // 2, s.height // 2), Image.LANCZOS).save(path)
        self.film = []

    def fly(self):
        """With a mission in the arguments: 0x1020D switches the direct start off, this puts it back until 0x673EA has seen it."""
        calls = (C.c_uint64 * CODED).in_dll(self.lib, "calls_of")
        before = calls[0x56574 + SHIFT]
        for k in range(10000):
            self.both(0xD3548, k < 2000)
            self.go(500)
            if calls[0x56574 + SHIFT] > before:
                return
        raise SystemExit("no flight")

    def to_menu(self, name="bob"):
        """Through the opening and the registration of a new pilot."""
        self.until_state(100, 101, key=ENTER, wait=30000)
        self.step(300000)
        self.shot()
        self.word(name)
        self.tap(ENTER, 200000)
        self.shot()
        self.until_state(110, wait=100000)
        self.step(300000)
        self.shot()


if __name__ == "__main__":
    t = time.time()
    G = Game()
    try:
        G.to_menu()
    finally:
        print(G.events.value, "events", round(time.time() - t), "s")
        G.shot()
        G.sheet(OUT / "play.png")
