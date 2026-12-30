"""The translated sound driver against the original's, call by call.

    python translate/drvlock.py [seconds]

The game runs on the reference PC with the Ad Lib driver.  Each time it calls the driver, from
the program or from the timer, the translation does the same call from the same memory: every byte
written, every register of the card and the result must agree.  Target artefact: no DOS counterpart.
"""
import collections
import ctypes as C
import random
import sys

from asmunits import DRV
from image import DRIVER, DRVSEG, Image
from lock import ENTER, ESC, MAIN, Lock
from pcrun import OUT, SP, SS

REGISTER = 0x25BC0                      # AIL_register_driver(far driver)
RESULT = {100: 2, 150: 1, 151: 1, 153: 1, 155: 1, 157: 1, 174: 1, 177: 1}      # functions with one


class Driver(Lock):
    def __init__(self, name="drv", **k):
        super().__init__(name, **k)
        (self.dir / "DATA/UW.CFG").write_text("2 -1 388 -1\r\n1 7 220 1\r\n")
        self.image = Image()
        self.calls = collections.Counter()
        self.writes = 0
        self.entry = {}
        for n, a in self.image.drvtable.items():
            self.entry.setdefault(a, n)
        self.entry.pop(self.image.drvtable[101])        # detection: always there

    def start(self):
        super().start()
        C.c_int.in_dll(self.lib, "manual_time").value = 0
        C.c_uint64.in_dll(self.lib, "next_event").value = 0
        self.brkmask.value = 4
        for a in (REGISTER, *self.entry):
            self.brk[a] |= 4

    def place(self):
        """The game has loaded a driver and registers it: put it where the translation has it."""
        seg, off = self.arg(1), self.arg(0)
        v = self.image.driver
        size = len(self.image.data) - v
        frm = (seg << 4) + off
        if bytes(self.mem[frm:frm + size]) != DRIVER.read_bytes():
            return                      # the one for the effects
        org = (C.c_uint32 * 0x110000).in_dll(self.lib, "org")
        for k in range(size):
            self.mem[(DRVSEG << 4) + k] = self.host[0x800000 + ((0x76180 + 1) & 0xFFFF) - (DRVSEG << 4) - k] = self.mem[frm + k]
            org[(DRVSEG << 4) + k] = v + k + 1
        sp, ss = self.R.r[SP] & 0xFFFF, self.R.s[SS]
        self.set(ss, sp + 4, 0)
        self.set(ss, sp + 6, DRVSEG)

    def steps(self, ms):
        end = self.R.count + int(ms * self.ips.value / 1000)
        while self.R.count < end:
            s = self.run(end - self.R.count)
            if s != 1:
                assert s == 0, (s, self.error())
                break
            a = self.R.at
            if a == REGISTER:
                self.place()
                continue
            n = self.entry[a]
            r = self.lib.shadow(self.label[a], RESULT.get(n, 0))
            if r < 0:
                print(f"function {n} at {a - DRV:x}, call {self.calls[n]}:", self.lerr())
                self.report()
                raise SystemExit(1)
            self.calls[n] += 1
            self.writes += r

    def tap(self, scan, ms=700):
        self.key(scan)
        self.steps(ms)


def session(pc, ms):
    """The opening, a new character, then keys and clicks at random."""
    pc.steps(20000)
    while not pc.cnt[0x994EC]:
        pc.tap(ESC, 1500)
    pc.steps(3000)
    for k in range(9):
        pc.tap(ENTER)
    for k in (0x1E, 0x2F, 0x1E, 0x14, ENTER, ENTER):
        pc.tap(k)
    dice = random.Random(1)
    while pc.ms() < ms:       # keys and clicks at random
        if dice.random() < .7:
            pc.tap(dice.choice((0x11, 0x1F, 0x1E, 0x20, 0x34, 0x33, 0x39, 0x24, 0x25, 0x26, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F)), 400)
        else:
            x, y, b = dice.randrange(320), dice.randrange(200), dice.choice((1, 2, 2))
            pc.mouse(x, y, 0)
            pc.mouse(x, y, b, 60)
            pc.mouse(x, y, 0, dice.choice((160, 900)))
            pc.steps(1000)


if __name__ == "__main__":
    t = float(sys.argv[1]) if len(sys.argv) > 1 else 30
    pc = Driver()
    pc.start()
    session(pc, t * 1000)
    pc.png(OUT / "drv.png")
    u = [a for a in pc.info["own"] if a >= DRV]
    not_run = [a - DRV for a in u if not pc.cnt[a]]
    print(len(u) - len(not_run), "of", len(u), "instructions of the driver ran; not", " ".join(f"{a:x}" for a in not_run))
    print("agree:", dict(sorted(pc.calls.items())), pc.writes, "register writes in", round(pc.ms() / 1000), "s")
