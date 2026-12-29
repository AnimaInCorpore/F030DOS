"""Play UW2 at random with the translation beside the reference, and count what was reached.

    python translate/play.py SEED [events]

Every seed is a new game with its own keys, mouse moves and clicks.  Stops at the first
difference.  Writes build/pc/play/SEED.{png,cov,jumps}.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import random
import sys
from pathlib import Path

import pcrun
from lock import DG, Lock, Over, Stopped, newgame

LETTERS = {c: k for row, k0 in (("1234567890", 2), ("qwertyuiop", 0x10), ("asdfghjkl;", 0x1E), ("zxcvbnm,./", 0x2C)) for k, c in enumerate(row, k0)}
MOVES = "wwwwsadzxcqejrf"
LOOP = 0x1E272                              # screen_update, once in every pass of the main loop
RETRACE = 0x22B16
MODES = [0x3B + k for k in range(10)]       # F1 to F10; 0x97D30 says which keys there are
SHIFT, CTRL, ALT = 0x2A, 0x1D, 0x38


class Player:
    commands = "srmfdhq"                    # with Ctrl: save, restore, music, effects, detail, ..., quit

    def __init__(self, pc, seed):
        self.pc, self.r = pc, random.Random(seed)
        self.x, self.y = 160, 100

    def frames(self, n):
        """On by n of the game's frames, or as long as they last where there are none (menus, conversations)."""
        for k in range(n):
            left = 2
            for j in range(30):
                if self.pc.until(LOOP, 3000):
                    break
                left -= self.pc.lib.pc_at() != RETRACE      # waiting for the screen to change colours
                if not left:
                    break

    def pointer(self):
        x, y = self.pc.w(DG, 0x268), self.pc.w(DG, 0x26A)       # the game counts lines from the bottom
        return (x ^ 0x8000) - 0x8000, 199 - ((y ^ 0x8000) - 0x8000)

    def mouse(self, x, y, b):
        """The pointer to (x, y), then the buttons.  The game moves its pointer by half of what the mouse
        counts and keeps it inside a rectangle, so it is led there step by step."""
        self.x, self.y = x, y
        pc = self.pc
        for k in range(4):
            at = self.pointer()
            if at == (x, y):
                break
            pc.lib.pc_event(pc.R.count, 2, 2 * (x - at[0]), 2 * (y - at[1]), 0)
            for j in range(4):
                self.frames(1)
                if at != self.pointer():
                    break
        pc.lib.pc_event(pc.R.count, 3, b, 0, 0)

    def hold(self, scan, n=2):
        self.pc.down(scan)
        self.frames(n)
        self.pc.up(scan)
        self.frames(1)

    def click(self, x, y, b, n=2):
        self.mouse(x, y, 0)
        self.frames(1)
        self.mouse(x, y, b)
        self.frames(n)
        self.mouse(self.x, self.y, 0)
        self.frames(2)

    def drag(self, x, y, u, v, b=2):
        self.mouse(x, y, 0); self.frames(1)
        self.mouse(x, y, b); self.frames(4)
        self.mouse(u, v, b); self.frames(2)
        self.mouse(u, v, 0); self.frames(2)

    def step(self):
        r = self.r
        k = r.random()
        view = r.randrange(20, 225), r.randrange(20, 130)
        panel = r.randrange(238, 318), r.randrange(5, 125)
        if k < .30:                         # walk, turn, jump
            self.hold(LETTERS[r.choice(MOVES)], r.randrange(2, 25))
        elif k < .34:                       # look up and down, fly
            self.hold(LETTERS[r.choice("123")], r.randrange(1, 8))
        elif k < .40:
            self.hold(r.choice(MODES), 2)
        elif k < .45:                       # fight, use, get, talk, look, options
            self.click(r.choice((253, 278, 308)), r.choice((178, 193)), r.choice((1, 2)))
        elif k < .62:                       # look at, take, use, strike in the view
            self.click(*view, r.choice((1, 2)), r.choice((1, 2, 3, 12)))
        elif k < .70:                       # from the view into the pack and back, and about in it
            self.drag(*r.choice((view, panel)), *r.choice((view, panel, panel)), r.choice((1, 2, 2)))
        elif k < .84:                       # body, pack, runes, or what the options offer
            self.click(*panel, r.choice((1, 2)))
        elif k < .88:                       # flasks, chain, spell
            self.click(r.choice((258, 278, 300)), r.choice((145, 135, 150)), r.choice((1, 2)))
        elif k < .91:                       # compass, active spells, message area
            self.click(r.randrange(10, 230), r.randrange(135, 198), r.choice((1, 2)))
        elif k < .95:                       # answers
            self.hold(LETTERS[r.choice("12345")], 2)
            if r.random() < .5:
                self.hold(0x1C, 2)
        elif k < .965:
            self.hold(r.choice((1, 1, 0x1C, 0x39)), 2)
        elif k < .985:
            c = r.choice((SHIFT, CTRL, CTRL, CTRL, ALT))
            self.pc.down(c)
            self.hold(LETTERS[r.choice("awsdxj" if c == SHIFT else self.commands)], 3)
            self.pc.up(c)
            self.frames(1)
        else:
            self.hold(LETTERS[r.choice(list(LETTERS))], 2)


def sound(pc):
    """As the setup program writes it: Ad Lib and Sound Blaster."""
    (pc.dir / "DATA/UW.CFG").write_text("2 -1 388 -1\r\n1 7 220 1\r\n")


def store(pc, name):
    """What was reached: a byte for every byte of the program, and its indirect jumps."""
    cnt = (C.c_uint32 * 0x100000).in_dll(pc.lib, "cnt")
    Path(f"{name}.cov").write_bytes(bytes((1 if cnt[a] else 0) | pc.cov[a] & 0xFE for a in range(0xA5080)))
    j = (C.c_uint32 * 0x20000).in_dll(pc.lib, "jlog")
    Path(f"{name}.jumps").write_text("\n".join(sorted(f"{j[k]:05x} {j[k + 1]:05x}" for k in range(0, 0x20000, 2) if j[k])))


def main():
    seed = int(sys.argv[1])
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 2_000_000
    out = pcrun.OUT / "play"
    out.mkdir(exist_ok=True)
    pc = Lock(f"play{seed}")
    if "sound" in sys.argv:
        sound(pc)
    newgame(pc)
    p = Player(pc, seed)
    end = pc.events.value + n
    try:
        while pc.events.value < end:
            p.step()
    except Over:
        print("the player quit")
    except Stopped as e:
        print(f"seed {seed}: agree for {pc.events.value} events, to where the original fails: {e}")
    else:
        print(f"seed {seed}: agree for {pc.events.value} events, {pc.ms() / 1000:.0f} s of play")
    finally:
        pc.png(out / f"{seed}.png")
        store(pc, out / str(seed))
        pc.unread()


if __name__ == "__main__":
    main()
