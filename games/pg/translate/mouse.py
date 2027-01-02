"""The mouse and the keys as the Falcon's keyboard processor sends them, about 2 min; Windows only.

    python translate/mouse.py

hatari.py puts its keys into TOS's ring and its clicks behind the mouse's packets.  Here keys are posted to the window
of an own Hatari, without taking the focus, so that they arrive as bytes at the ACIA.  With Alt held the arrows move
TOS's mouse by eight pixels and Insert is its button: TOS makes packets of them and hands them to the same vector as
the mouse's own.  (Posted moves of the mouse are no use: SDL puts the pointer back to where the real one is.)  The
debugger writes what the game has made of it to a file every 20 blanks.  The pointer has to stop at the edges and to
reach the second button of the main menu; the click has to bring the list of scenarios, another choose Poland, its
button start it, and the space bar go on to the map.  Target artefact: no DOS counterpart.
"""
import ctypes
import os
import subprocess
import sys
import time
from ctypes import wintypes as w

import falcon
import hatari
from hatari import H, W

EVERY = 20                                      # vertical blanks
user = ctypes.windll.user32


def window(pid):
    found = []

    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def look(h, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(h, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(h):
            found.append(h)
        return True

    user.EnumWindows(look, 0)
    return found[0] if found else None


class Play:
    def __init__(self):
        s = hatari.Session("mouse", True)
        s.wait(6000)
        for _ in range(3):
            s.press(" ", 0x39, 3000)
        c, self.d = s.prepare()
        sym = hatari.symbols()
        x = f"'($3f8).l - {sym['shown'] - sym['mouse_b']}'"
        n = 400
        for k in range(n):
            (self.d / f"{k:03d}.ini").write_text((f"savebin {(self.d / 'shown').as_posix()}.{k:03d} '($3f8).l' {W * H}\nsavebin {(self.d / 'mouse').as_posix()}.{k:03d} {x} 6\n" if k else "")
                                                 + (f"b VBL > {2700 + k * EVERY} :once :trace :quiet :file {(self.d / f'{k + 1:03d}.ini').as_posix()}\n" if k < n - 1 else ""))
        self.p = subprocess.Popen(falcon.hatari(c, "--parse", str(self.d / "000.ini"), "--sound", "off"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                  env=dict(os.environ, SDL_AUDIODRIVER="dummy", SDL_WINDOW_ACTIVATE_WHEN_SHOWN="0"))
        self.k, self.h, self.alt, self.last, self.taken = 0, None, 0, 0, 0
        user.PostMessageW.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_size_t, ctypes.c_ssize_t]

    def state(self, skip=1):
        """A snapshot from now on, the next but `skip`: the pointer in pixels, its buttons, the screen."""
        self.k = max([int(f.suffix[1:]) for f in self.d.glob("mouse.*")], default=0)
        self.k = max(self.k, int(self.taken) + 1) + 1 + skip
        f, g = self.d / f"mouse.{self.k:03d}", self.d / f"mouse.{self.k + 1:03d}"
        end = time.time() + 3600                # the computer may have other things to do
        while not g.exists():                   # then this one is complete
            if time.time() > end or self.p.poll() is not None:
                raise SystemExit(f"no snapshot {self.k}")
            time.sleep(.02)
        b, x, y = (int.from_bytes(f.read_bytes()[j:j + 2], "big", signed=True) for j in (0, 2, 4))
        self.shown = (self.d / f"shown.{self.k:03d}").read_bytes()[::-1]
        return x / 8, y / 8, b

    def post(self, *message):
        """Hatari takes one key a blank.  On a busy computer they wait, so it is counted when the last will have been taken."""
        user.PostMessageW(self.h, *message)
        while (self.d / f"mouse.{self.last + 1:03d}").exists():
            self.last += 1
        self.taken = max(self.taken, self.last + 1) + 1 / EVERY
        time.sleep(.045)

    def key(self, scan, code, times=1, extended=1, up=True):
        """code is Windows' own; with Alt held it says so in every message."""
        if not self.h:
            self.h = window(self.p.pid)
        for _ in range(times):
            self.post(0x104 if self.alt else 0x100, code, 1 | scan << 16 | extended << 24 | self.alt << 29)
            if up:
                self.post(0x101, code, 1 | scan << 16 | extended << 24 | 3 << 30)

    def hold(self, on):
        self.alt = 0
        self.key(0x38, 0x12, 1, 0, not on)
        self.alt = int(on)

    def move(self, dx, dy):
        """In steps of eight pixels.  Alt again each time: when another window gets the focus, SDL lets go of all keys."""
        self.hold(True)
        self.key(0x4D if dx > 0 else 0x4B, 0x27 if dx > 0 else 0x25, abs(dx))
        self.key(0x50 if dy > 0 else 0x48, 0x28 if dy > 0 else 0x26, abs(dy))

    def click(self, x, y):
        for _ in range(8):
            u, v, _ = self.state()
            dx, dy = round((x - u) / 8), round((y - v) / 8)
            if not dx and not dy:
                self.hold(True)
                return self.key(0x52, 0x2D)
            self.move(dx, dy)
        raise SystemExit(f"the pointer does not get to {x}, {y}: {u}, {v}")


def part(s, x, y, u, v):
    return b"".join(s[W * j + x:W * j + u] for j in range(y, v))


def main():
    p = Play()
    ok = []

    def check(what, good):
        ok.append(good)
        print(f"{'yes' if good else 'NO '} {what}", flush=True)
    try:
        p.state()
        menu = p.shown
        p.hold(True)
        p.move(-82, -62)
        x, y, _ = p.state()
        check(f"the pointer stops at the upper left corner: {x:.0f}, {y:.0f}", x == 0 and y == 0)
        p.move(3, 5)
        x, y, _ = p.state()
        check(f"and goes where it is sent: {x:.0f}, {y:.0f}", x == 24 and y == 40)
        p.move(82, 62)
        x, y, _ = p.state()
        check(f"but not over the lower right corner: {x:.0f}, {y:.0f}", x == 639 and y == 479)
        p.click(609, 143)
        p.state(8)
        lists = p.shown
        check("a click on the second button brings another picture", sum(a != b for a, b in zip(menu, lists)) > W * H // 3)
        text = part(lists, 270, 60, 440, 160)
        p.click(147, 245)
        p.state(6)
        check("a click on Poland writes about it", part(p.shown, 270, 60, 440, 160) != text)
        p.click(147, 453)
        p.state(16)
        check("the scenario starts", sum(a != b for a, b in zip(lists, p.shown)) > W * H // 3)
        p.hold(False)
        for _ in range(2):
            p.key(0x39, 0x20, 1, 0)
            p.state(24)
        from pcrun import write_png
        write_png(p.d / "map.png", p.shown, bytes(v for k in range(256) for v in (k, k, k)))
        end = part(p.shown, 594, 422, 626, 440)
        check("two keys bring the map with its buttons", len(set(end)) > 8)
    finally:
        p.p.terminate()
        p.p.wait()
        for f in (*p.d.glob("*.ini"), *p.d.glob("shown.*"), *p.d.glob("mouse.*")):
            f.unlink()
    sys.exit(not all(ok))


if __name__ == "__main__":
    main()
