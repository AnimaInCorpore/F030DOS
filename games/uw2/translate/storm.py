"""A mouse in constant motion, by the emulated keyboard processor, in every situation of the game: is a byte ever lost?

    python translate/storm.py SEED [small]      on the Falcon in Hatari, with sound; small: 4 MB.  Windows only

The other scripts put their keys and moves behind the interrupt handler.  This one posts moves to the window of its own Hatari, without
taking the focus or the pointer, so they come as bytes, one each 1.28 ms, and each must be fetched before the next.  The test version counts
those that come and those that the chip reports as lost.  A lost one can turn a mouse's way into a key that stays held down.
Target artefact: no DOS counterpart.
"""
import ctypes
import random
import sys
import threading
import time

import hatari
import live
from play import LETTERS
from quest import Story

ESC, KEYS = 1, 0x70E80 + 0x1EB                  # DOS's table of the keys that are held
MOVES = 250                                     # a second; the keyboard processor puts several into a packet
PANELS = (308, 193), (278, 16), (278, 193), (253, 178), (278, 178), (308, 178)
PLACES = (2, 40, 45), (9, 31, 32), (17, 44, 33), (57, 31, 15), (33, 31, 60), (5, 44, 34)
ROUND = (9, 31, 32), (1, 20, 48), (25, 31, 32), (9, 31, 32), (49, 23, 41)


def flood(pid, seed):
    """Moves for the window of that process, for as long as it is there."""
    from ctypes import wintypes as w
    user, found = ctypes.windll.user32, []
    user.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]

    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def look(window, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(window, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(window):
            found.append(window)
        return True

    user.EnumWindows(look, 0)
    r, x, y = random.Random(seed), 250, 250
    while user.IsWindow(found[0]):
        x, y = max(100, min(600, x + r.randrange(-60, 61))), max(100, min(500, y + r.randrange(-60, 61)))
        user.PostMessageW(found[0], 0x200, 0, y << 16 | x)
        time.sleep(1 / MOVES)


class Storm:
    def __init__(self, seed, memory):
        self.r, self.name = random.Random(seed), f"storm{seed}{'small' if memory == 4 else ''}"
        self.pc = pc = live.Falcon(self.name, sound=True, memory=memory, pictures=20)
        self.lost = self.came = self.stuck = 0
        self.before = pc.lost, pc.came, pc.ms()
        threading.Thread(target=flood, args=(pc.run.pid, seed), daemon=True).start()
        pc.newgame()
        self.t = live.led(Story)(pc, seed)
        self.t.idle(); self.t.frames(5)
        self.report("opening, new character")

    def report(self, what):
        pc, (lost, came, ms) = self.pc, self.before
        self.before = pc.lost, pc.came, pc.ms()
        lost, came = pc.lost - lost & 0xFFFF, pc.came - came & 0xFFFF
        held = [hex(k) for k, v in enumerate(pc.mem[KEYS:KEYS + 0x80]) if v]
        self.lost += lost; self.came += came; self.stuck += len(held)
        print(f"{what:28s} {lost:3d} lost of {came:6d} bytes in {(pc.ms() - ms) / 1000:4.0f} s", "held " + " ".join(held) if held else "", flush=True)

    def walk(self, n):
        for k in range(n):
            key = LETTERS["dwaadsdw"[k // 25 % 8]]
            if k % 25 == 0:
                self.pc.down(key)
            self.t.frames(1)
            if k % 25 == 22:
                self.pc.up(key)

    def there(self, *place):
        try:
            self.t.teleport(*place); self.t.idle(); self.t.frames(10); self.walk(50)
        except live.Out as e:
            print("out", place, e, flush=True)
            self.t.onward()
        self.report(f"level {place[0]}")

    def play(self):
        t, r = self.t, self.r
        self.walk(150); self.report("walking")
        for _ in range(12):
            t.click(*r.choice(PANELS), 1); t.frames(8)
        t.idle(); self.report("panels")
        t.keep(); t.keep(); self.report("saving and restoring")
        for who in (142, 139, 130, 136) + 3 * (137, 138, 140, 141, 131, 143):
            t.say(who)
        self.report("22 talks")
        for place in PLACES + 3 * ROUND:
            self.there(*place)
        for _ in range(30):
            t.click(120 + r.randrange(-60, 60), 80, 2); t.frames(6)
        self.report("fighting, looking, using")
        for key in 3 * tuple(range(0x3B, 0x45)):
            t.hold(key, 2); t.idle(); t.hold(ESC, 2); t.idle()
        self.report("function keys")


def main():
    seed = int(sys.argv[1])
    hatari.config(2, 1)
    s = Storm(seed, 4 if "small" in sys.argv else 14)
    try:
        s.play()
    finally:
        print(f"seed {seed}: {s.lost} lost of {s.came} bytes in {s.pc.ms() / 1000:.0f} s, {s.stuck} keys held; {s.pc.views} views, {s.pc.torn} packets from the DSP torn")
        s.pc.close()
    sys.exit(bool(s.lost or s.stuck))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main()
