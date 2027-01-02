"""The same keys and mouse moves on the Falcon (Hatari) and on the reference PC: compare the pictures.

    python translate/tour.py NAME ...       some of the tours below, several at once
    python translate/tour.py                all of them

Two comparisons for each picture.  "shown": what Hatari shows against the VGA memory and the
colours the program has at that moment; both come from one run, so every pixel has to agree.
Hatari shows the last whole frame, though, and the program may have begun the next picture since: then
the display's own memory, taken together with the VGA's, has to agree ("a moment before"), but for
the one group of 16 pixels that may be on its way just then.
"differs": the program's picture against the reference PC's after the same steps; the two clocks
are not the same, so what moves by itself may differ.
build/tour/NAME.png has the pictures side by side: Falcon, PC, difference.

Target artefact: no DOS counterpart.
"""
import ctypes as C
import subprocess
import sys

import numpy as np
from PIL import Image

import falcon
import hatari
import pcrun
from hatari import BIG, ENTER, ESC, ROOT, SPACE, Session
from pcrun import SHIFT

OUT = ROOT / ("build/tour6" if BIG else "build/tour")
NOTHING = 0xF0                          # view.s
F1 = 0x3B


def door(x, y):
    def f(s):
        s.to_menu()
        s.click(x, y, after=6)
        s.shot(True)
        return s
    return f


def register(s):
    s.until(100, 101)
    s.wait(8)
    s.shot(True)
    s.word("maarek")
    s.wait(1)
    s.shot(True)
    s.key(ENTER, after=2)
    s.shot(True)
    s.state(110)
    s.wait(4)
    s.shot(True)


def menu(s):
    s.to_menu()
    for x, y in ((105, 77), (240, 77), (288, 80), (62, 110), (148, 96), (16, 128), (92, 46), (160, 190)):
        s.point(x, y)
        s.wait(2)
        s.shot(True)


def tech(s):
    s.to_menu()
    s.click(240, 77, after=8)
    s.shot(True)
    for x, y in ((40, 180), (100, 180), (160, 180), (220, 180), (280, 180), (160, 60)):
        s.click(x, y, after=3)
        s.shot(True)


def rooms(*at):
    """Through a door, then clicks at these places."""
    def f(s):
        s.to_menu()
        for x, y, w in at:
            s.click(x, y, after=w)
            s.shot(True)
    return f


def combat(s):
    """The combat chamber, its first mission, the briefing, the flight, out of it and the report."""
    s.to_menu()
    s.click(148, 96, after=6)
    s.shot(True)
    s.click(160, 175, after=4)
    s.shot(True)


def low(s):
    """The pilot's options bring 640 x 480 for the flight: without BIG=1 take 320 x 200, as the option does (0x6666C)."""
    if BIG:
        return
    s.poke(0xCE3D0, 0)
    s.poke(0xCE3D2, 0)
    s.poke(0xCD180, 0x13)


def mission(s):
    """A new pilot; the combat chamber, the briefing, the flight, out of it, the debriefing and back."""
    s.to_menu("maarek")
    low(s)
    s.click(148, 96, after=1)
    s.state(131, 132)
    s.wait(8)
    s.shot(True)
    s.click(270, 152, after=1)              # enter briefing
    s.state(133)
    s.wait(8)
    s.shot(True)
    s.click(240, 184, after=1)              # enter mission
    s.state(3)
    s.wait(40 if BIG else 25)
    s.shot(True)
    s.key("t", after=2)
    s.shot(True)
    s.key(SPACE, after=3)
    s.shot(True)
    s.key("q", after=6)
    s.shot(True)
    s.until(134, key=SPACE)
    s.wait(10)
    s.shot(True)
    s.click(80, 183, after=5)               # the next question
    s.shot(True)
    s.click(276, 183, after=1)              # out of the debriefing
    s.state(132)
    s.wait(8)
    s.shot(True)


def resolution(s):
    """The flight's resolution in the pilot's options: the other one, a flight, the first again, a flight."""
    s.to_menu("maarek")
    for k, x in enumerate((191, 239) if BIG else (239, 191)):
        s.key(ESC, after=5)
        s.click(273, 162, after=4)
        s.click(x, 121, after=2)            # 320 x 200, 640 x 480
        s.shot(True)
        s.click(130, 153, after=3)          # back to the game
        s.shot(True)
        if not k:
            s.click(148, 96, after=1)       # the combat chamber
        s.state(131, 132)
        s.wait(6)
        s.shot(True)
        s.click(270, 152, after=1)          # enter briefing
        s.state(133)
        s.wait(8)
        s.click(240, 184, after=1)          # enter mission
        s.state(3)
        s.wait(30 if k == (not BIG) else 40)
        s.shot(True)
        s.key("t", after=2)
        s.shot(True)
        s.key("q", after=6)
        s.until(134, key=SPACE)
        s.wait(10)
        s.shot(True)
        s.click(276, 183, after=1)          # out of the debriefing
        s.state(132)
        s.wait(8)
        s.shot(True)


def camera(s):
    """A mission with the camera on; the recorder's desk, the film saved; the film room, the film again."""
    s.to_menu("maarek")
    low(s)
    s.click(148, 96, after=1)
    s.state(131, 132)
    s.wait(8)
    s.click(270, 152, after=1)              # enter briefing
    s.state(133)
    s.wait(8)
    s.click(240, 184, after=1)              # enter mission
    s.state(3)
    s.wait(30 if BIG else 20)
    s.key("c", after=2)
    s.shot(True)
    s.key(SPACE, after=3)
    s.key("c", after=2)
    s.shot(True)
    s.key("q", after=6)
    s.shot(True)
    s.key(SPACE, after=8)
    s.shot(True)                            # 0x55F7A: see the film?
    s.key("y", after=20)
    s.shot(True)
    for k in ("p", "p", "r", "f", "t"):     # play, stop, rewind, follow, track
        s.key(k, after=4)
        s.shot(True)
    s.key("s", after=2)
    s.word("film")
    s.shot(True)
    s.key(ENTER, after=6)
    s.key("e", after=6)
    s.shot(True)
    s.until(134, key=SPACE)
    s.wait(8)
    s.shot(True)
    s.click(276, 183, after=1)              # out of the debriefing
    s.state(132)
    s.wait(8)
    s.key(ESC, after=6)
    s.shot(True)


def leave(s):
    """The pilot's panel: medals, record, backup, options; then out to the system."""
    s.to_menu("maarek")
    s.key(ESC, after=5)
    s.shot(True)
    for x, y in ((171, 162), (207, 162), (239, 162), (130, 65), (178, 99), (273, 162), (210, 107), (273, 162)):
        s.click(x, y, after=4)              # ..., backup pilot, yes, options, hard
        s.shot(True)
    s.click(130, 180, after=3)              # DOS
    s.shot(True)
    s.click(178, 99, after=6)               # yes
    s.shot()


TOURS = {
    "register": register,
    "menu": menu,
    "tech": tech,
    "combat": combat,
    "training": rooms((62, 110, 6), (160, 100, 4), (160, 175, 6)),
    "films": rooms((105, 77, 6), (100, 100, 4), (160, 180, 4)),
    "door140": rooms((288, 80, 6), (160, 100, 4), (160, 180, 4)),
    "tour": rooms((92, 46, 8), (160, 100, 4), (160, 180, 4)),
    "mission": mission,
    "camera": camera,
    "leave": leave,
    "resolution": resolution,
}


class Reference(pcrun.PC):
    """The steps of a Session on the reference PC."""

    def state(self):
        p = self.u32(0xF56F8)
        return self.u16(p - SHIFT + 0x14) if SHIFT < p < 0x207000 else -1

    def ms_on(self, ms):
        return self.run(int(ms * self.ips.value / 1000)) != 2

    def play(self, steps, most=600_000):
        """The pictures it takes: {number: (pixels, colours)}"""
        o = {}
        for what, a, b, c in steps:
            if self.ms() > most:
                break
            if what == 1:
                self.ms_on(a * 4)
            elif what == 3:
                self.lib.pc_event(self.R.count, 0, a, 0, 0)
                self.ms_on(20)
            elif what == 4:
                self.poke(0xD2BE6, a)
                self.poke(0xD2BE8, b)
                self.lib.pc_event(self.R.count, 3, c, 0, 0)
                self.ms_on(20)
            elif what == 6:
                while self.state() not in (a, b or a) and self.ms() < most and self.ms_on(20):
                    pass
            elif what == 7:
                o[a] = self.picture()
            elif what == 8:
                self.lib.pc_event(self.R.count, 2, a - (a >> 15 << 16), b - (b >> 15 << 16), c)
                self.ms_on(20)
            elif what == 9:
                self.poke(c << 16 | a, b)
            elif what == 10:
                k = 0
                while self.state() not in (b, c or b) and self.ms() < most:
                    self.lib.pc_event(self.R.count, 0, a | k, 0, 0)
                    k ^= 128
                    self.ms_on(240)
        return o


def falcon_colours(raw):
    """vga.s keeps RR GG 00 BB, the way the Falcon wants them."""
    return [(raw[k], raw[k + 1], raw[k + 3]) for k in range(0, 1024, 4)]


def planes(raw, n):
    """The Falcon's eight planes as bytes"""
    w = np.unpackbits(np.frombuffer(raw, np.uint8).reshape(n // 16, 8, 2), axis=2)
    return np.packbits(w[:, ::-1].transpose(0, 2, 1), axis=2).ravel()


def compare(name, d, pc, s):
    rows, bad = [], 0
    for k in sorted(s.dumps):
        f = d / f"{k:03d}.mem"
        if not f.exists():
            print(f"  {name} {k}: no picture")
            bad += 1
            continue
        im = Image.open(d / f"{k:03d}.png").convert("RGB")
        w, y = (640, 480) if im.size[0] == 740 else (320, 200)                  # how wide Hatari's window is
        mem = np.frombuffer(f.read_bytes(), np.uint8, w * y, 0xA0000).reshape(y, w)
        want = np.array(falcon_colours((d / f"{k:03d}.pal").read_bytes()), np.uint8)[mem]
        im = im.crop((40, 39, 680, 519) if w == 640 else (58, 80, 698, 480)).resize((w, y), Image.NEAREST)
        got = np.array(im)
        off = lambda a, b, n: np.abs(a.astype(int) - b.astype(int)).max(2) > n
        view = mem == NOTHING                                                   # flight.s has it on the display alone
        if view.sum() < w * y // 10:
            view[:] = False
        shown, moment = (off(got, want, 4) & ~view).sum(), ""
        if shown and not view.any():
            now = np.argwhere(planes((d / f"{k:03d}.scr").read_bytes()[:w * y], w * y).reshape(y, w) != mem)
            shown = len({(a, b // 16) for a, b in now}) > 1
            moment = f", a moment before; now {len(now)}"
        line = f"  {name} {k}: {w} x {y}, shown {(off(got, want, 4) & ~view).sum()}{moment}" + (f", the view has {view.sum()} pixels" if view.any() else "")
        ref, dif = Image.new("RGB", (w, y)), Image.new("RGB", (w, y))
        if k in pc and pc[k][:2] != (w, y):
            line += ", another resolution on the PC"
            bad += 1
        elif k in pc:
            ref = Image.frombytes("P", (w, y), pc[k][2])
            ref.putpalette(pc[k][3])
            ref = ref.convert("RGB")
            m = off(np.array(ref), got, 6)
            dif = Image.fromarray((m * 255).astype(np.uint8)).convert("RGB")
            line += f", differs {m.sum()}"
        print(line)
        bad += shown > 0
        rows.append((im, ref, dif))
    if rows:
        w, y = max(x[0].size for x in rows)
        s2 = Image.new("RGB", (2 * 3 * w + 10, (len(rows) + 1) // 2 * (y + 4)))
        for k, row in enumerate(rows):
            for j, im in enumerate(row):
                s2.paste(im, (k % 2 * (3 * w + 10) + j * w, k // 2 * (y + 4)))
        s2.save(OUT / f"{name}.png")
    return bad


def files(name, pc):
    """What the two runs have left on their disks: the pilots, their backups and the settings."""
    from pcrun import GAME
    a, b, bad = hatari.PLACE / "drives" / (name + "6" * BIG) / "hd/C/TIECD", pc.dir / "TIECD", 0
    a, b = ({f.name.upper(): f.read_bytes() for f in d.iterdir() if f.is_file()} for d in (a, b))
    came = {f.name.upper(): f.read_bytes() for f in (GAME / "TIECD").iterdir() if f.is_file()}
    for f in sorted((a.keys() | b.keys()) - {'IMUSE.INI'}):          # pcrun.folder takes the sound drivers out of that one
        if a.get(f) != b.get(f):
            n = [k for k, (x, y) in enumerate(zip(a.get(f, b""), b.get(f, b""))) if x != y]
            print(f"  {name}: {f} differs, {len(a.get(f, b''))} and {len(b.get(f, b''))} bytes, {len(n)} places: {' '.join(f'{x:x}' for x in n[:20])}")
            bad += 1
        elif a[f] != came.get(f):
            print(f"  {name}: {f} is new or changed, {len(a[f])} bytes, the same on both")
    return bad


class Patient(Session):
    """Films and fades take longer here than on a PC, with sound more so: a click that comes before a room is there is lost."""
    def wait(self, s):
        super().wait(s * 2.5 if s > 1 else s)

    def key(self, scan, hold=.06, after=.25):           # the flight's questions ("q") take an answer for some seconds only
        super().key(scan, hold, 0)
        super().wait(after)


def one(name, seconds=1000):
    OUT.mkdir(parents=True, exist_ok=True)
    s = Patient(name + "6" * BIG)
    TOURS[name](s)
    d = s.run(50 * seconds)
    pc = Reference(f"tour{'6' if BIG else ''}_{name}", falcon.ARGS, vesa=2, big=BIG)
    return compare(name, d, pc.play(s.steps), s) + files(name, pc)


if __name__ == "__main__":
    names = sys.argv[1:] or list(TOURS)
    if len(names) == 1:
        raise SystemExit(bool(one(names[0])))
    hatari.build()
    pcrun.library()
    ps = [(n, subprocess.Popen([sys.executable, __file__, n], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)) for n in names]
    for n, p in ps:
        print(n, "\n" + p.communicate()[0], flush=True)
    bad = [n for n, p in ps if p.returncode]
    print("differ or ended early:", *(bad or ["none"]))
    raise SystemExit(bool(bad))
