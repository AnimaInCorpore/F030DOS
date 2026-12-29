"""What rt/falcon/ and the 16-bit view do, held against DOS.  lock.py does not reach that code.

    python translate/compare.py scene NAME          the same keys and clicks in DOS (the reference PC) and on the
                                                    Falcon (Hatari), and every screen of the two side by side.  NAME: SCENES
    python translate/compare.py both LEVEL X Y [N [DETAIL]]  N views on the Falcon, each drawn twice: by the translation as bytes,
                                                    and by the 68030 and the DSP in 16 bits
    python translate/compare.py speed DETAIL SOUND LEVEL X Y     views a second, walking north and then turning.
                                                    DETAIL: low medium high very; SOUND: 0 1; LEVEL 0: the first room, only turning

Several can run at once, after `python -c "import hatari; hatari.build()"`: each has a copy of the build
in build/falcon/compare/.  Everything there is made from the game: never commit it.
Target artefact: no DOS counterpart.
"""
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image

import falcon
import hatari
from hatari import ENTER, ESC, Session, config
from play import LETTERS

OUT = falcon.ROOT / "build/falcon/compare"
VIEW = np.zeros((200, 320), bool)
VIEW[17:144, 16:224] = True
AT = 58, 80                     # where the 320 x 200 are in Hatari's picture, which has them twice as large
DETAILS = {"low": 48, "medium": 64, "high": 80, "very": 96}


def own(name):
    """A copy of the build for this run alone."""
    built, p = hatari.PLACE, OUT / name
    shutil.rmtree(p, ignore_errors=True)
    p.mkdir(parents=True)
    shutil.copytree(built / "C", p / "C", ignore=shutil.ignore_patterns("LIVE.*"))        # live.py's, which may be at work there
    shutil.copy(built / "falcon.lst", p)
    hatari.PLACE, hatari.build = p, lambda: p / "C"
    return p


# ---- the same on both -----------------------------------------------------------------------------

def pointer(q):
    """Over the view, the frame, the pack, the messages, at the view's edges, and back."""
    q.shot()
    for x, y in ((100, 60), (16, 20), (180, 140), (222, 100), (90, 8), (60, 170), (17, 145), (100, 100), (104, 103)):
        q.aim(x, y)
        q.shot()


def start(q):
    """The first room: the pointer everywhere, things taken, used and put back."""
    q.newgame()
    pointer(q)
    q.click(308, 178); q.shot(); q.click(196, 129, 2)
    for x, y in ((100, 60), (200, 100), (232, 90), (30, 130)):
        q.aim(x, y); q.shot()
    q.click(265, 95); q.shot()
    q.click(278, 193); q.click(100, 40, 2); q.shot(); q.click(180, 120, 2); q.shot(); q.click(253, 178); q.shot()


def room(q):
    """Another world: the pointer everywhere, and looking at things."""
    q.newgame(); q.teleport(9, 31, 32); q.wait(22)     # until it is as bright as it gets
    pointer(q)
    q.click(278, 193)
    for x, y in ((60, 110), (120, 100), (30, 120), (180, 60), (100, 30)):
        q.click(x, y, 2); q.aim(140, 60); q.shot()


def talk(q):
    """A conversation."""
    q.newgame(); q.click(308, 178); q.click(196, 129, 2); q.click(265, 95); q.click(253, 193)
    q.teleport(1, 40, 47); q.wait(9); q.shot()
    q.click(112, 95, 2); q.wait(4); q.shot()
    for c in "11112":
        q.key(c); q.wait(4); q.shot()
    q.aim(100, 60); q.shot()


def options(q):
    """Saving with a name, restoring, the four details."""
    q.newgame(); q.click(308, 193); q.shot(); q.click(278, 16); q.shot(); q.click(278, 32); q.shot()
    for c in "falcon":
        q.key(c)
    q.shot(); q.key(ENTER); q.wait(9); q.shot(); q.aim(100, 60); q.shot()
    q.click(308, 193); q.click(278, 32); q.shot(); q.click(278, 32); q.wait(9); q.shot()
    for y in DETAILS.values():
        q.click(308, 193); q.click(278, 80); q.click(278, y); q.shot(); q.click(278, 112); q.click(278, 112); q.wait(2)
        q.shot(); q.aim(100, 60); q.shot(); q.aim(100, 120)
    q.click(308, 193); q.click(278, 96); q.shot(); q.click(278, 64); q.wait(2); q.shot()


def panels(q):
    """The keys F1 to F10, the pages of the right side."""
    q.newgame()
    for k in range(0x3B, 0x45):
        q.key(k); q.wait(4); q.aim(100, 60); q.shot(); q.key(ESC); q.wait(2); q.shot()
    for x, y in ((248, 150), (275, 130), (253, 8)):
        q.click(x, y); q.wait(2); q.shot()


def restored(q):
    """A restored game, which the game shows on its other video page: the pointer, a thing in the hand, another level."""
    q.newgame(); q.click(308, 193); q.click(278, 16); q.click(278, 32); q.key("a"); q.key(ENTER); q.wait(9)
    q.click(308, 193); q.click(278, 32); q.click(278, 32); q.wait(9)
    pointer(q)
    q.click(308, 178); q.click(196, 129, 2)
    for x, y in ((100, 60), (200, 100), (30, 130)):
        q.aim(x, y); q.shot()
    q.click(265, 95); q.shot()
    q.teleport(9, 31, 32); q.wait(22)
    pointer(q)


SCENES = {"start": start, "room": room, "talk": talk, "options": options, "panels": panels, "restored": restored}


class OnFalcon(Session):
    def key(self, c, after=.6): Session.key(self, c, after=after)

    def shot(self):
        self.wait(.6)
        Session.shot(self)

    def aim(self, x, y, b=0):
        Session.aim(self, x, y, b)
        self.wait(.3)

    def click(self, x, y, b=1):
        Session.aim(self, x, y); self.wait(.2)
        Session.aim(self, x, y, b); self.wait(.35)
        Session.aim(self, x, y); self.wait(1.2)


class InDos:
    def __init__(self, place, name):
        import lock
        self.place, self.n, self.pc = place, 0, lock.Lock("compare" + name)

    def newgame(self):
        import lock
        import tour
        lock.newgame(self.pc)
        self.t = tour.Tour(self.pc, 1)
        self.t.answer = lambda k=0: None            # its random keys and clicks draw the weapon or raise the eyes, which nobody does on the Falcon
        self.t.idle()
        self.t.frames(5)

    def wait(self, s):
        """By the clock: in a still room the game's loop turns a thousand times a second."""
        end = self.pc.ms() + 1000 * s
        while self.pc.ms() < end:
            self.t.frames(2)

    def aim(self, x, y, b=0):
        self.t.mouse(x, y, b)
        self.t.frames(3)

    def click(self, x, y, b=1):
        self.t.click(x, y, b)
        self.t.frames(4)

    def key(self, c):
        self.t.hold(LETTERS[c] if isinstance(c, str) else c, 2)
        self.t.frames(3)

    def teleport(self, *a):
        self.t.teleport(*a)
        self.t.idle()
        self.t.frames(4)

    def shot(self):
        self.wait(.3)
        self.n += 1
        self.pc.png(self.place / f"dos{self.n:03d}.png")


def scene(name, vbls=0):
    p = own(name)
    config(None, None)
    s = OnFalcon("run")
    SCENES[name](s)
    d = s.run(int(vbls) or (13000 if name in ("options", "panels") else 9000), sound=False)
    SCENES[name](InDos(p, name))
    mode = {n: k for (n, *_), k in zip(s.logs, s.sixteen)}
    rows, (ox, oy) = [], AT
    for f in sorted(p.glob("dos*.png")):
        g = d / f"{int(f.stem[3:]):03d}.png"
        if not g.exists():
            print("Hatari ended before", g.name)
            break
        a, b = (np.array(Image.open(x).convert("RGB")).astype(int) for x in (f, g))
        b = b[oy:oy + 400:2, ox:ox + 640:2]
        far = np.abs(a - b).max(2) > 24             # 16-bit colours have three bits less
        print(name, g.name, "other pixels: in the view", int((far & VIEW).sum()), "around it", int((far & ~VIEW).sum()),
              "16 bits" if mode.get(int(f.stem[3:])) else "8 planes")
        rows.append(np.concatenate([a, b, np.repeat(far[:, :, None] * 255, 3, 2)], 1).astype(np.uint8))
    for n in range(0, len(rows), 8):                # DOS, the Falcon, where they differ
        Image.fromarray(np.concatenate(rows[n:n + 8])).save(p / f"sheet{n // 8}.png")
    print(p)


# ---- on the Falcon alone ----------------------------------------------------------------------------

def detail(s, how):
    if how != "very":                               # what the game starts with
        for a, b in ((308, 193), (278, 80), (278, DETAILS[how]), (278, 112), (278, 112)):
            s.click(a, b, after=1.2)


def both(level, x, y, n=8, how="very", vbls=7000):
    own(f"both{level}_{x}_{y}" + ("" if how == "very" else "_" + how))
    config(None, None)
    s = Session("run")
    s.newgame(); detail(s, how); s.teleport(int(level), int(x), int(y)); s.wait(22)     # until it is as bright as it gets
    for k in range(int(n)):                         # a new view needs something that moves
        s.down(LETTERS["a"]); s.both(); s.views(2); s.up(LETTERS["a"]); s.wait(.3)
    d = s.run(int(vbls), sound=False)
    for k, other, far in hatari.pairs(d, True):
        print("level", level, "at", x, y, *([] if how == "very" else [how]), "view", k, "other pixels", other, "another colour over 5 x 5", far)


def walk(s, level, x, y):
    """To the place, then north for 2.5 seconds and to the left for 5, as long on every machine: box86.py, too."""
    if level:
        s.teleport(level, x, y)
        s.wait(22)                                  # the game darkens and lightens the view for so long
    s.aim(100, 60); s.wait(1); s.shot()
    if level:
        s.log(101); s.down(LETTERS["w"]); s.wait(2.5); s.log(102); s.up(LETTERS["w"]); s.shot(); s.wait(1)
    s.log(103); s.down(LETTERS["a"]); s.wait(5); s.log(104); s.up(LETTERS["a"]); s.shot()


def speed(how, sound, level, x, y, vbls=7600):
    own(f"speed_{how}_{sound}_{level}_{x}_{y}")
    config(*((2, 1) if int(sound) else (None, None)))
    s = Session("run")
    s.newgame()
    detail(s, how)
    walk(s, int(level), int(x), int(y))
    s.run(int(vbls), sound=False)
    t = {n: (a / 256, v) for n, a, v, _ in s.logs}
    r = ["-" if b not in t or a not in t else f"{(t[b][1] - t[a][1]) / (t[b][0] - t[a][0]):.2f}" for a, b in ((101, 102), (103, 104))]
    print("speed", how, "sound" if int(sound) else "silent", "level", level, "at", x, y, "walking", r[0], "turning", r[1])


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("scene", "both", "speed"):
        sys.exit(__doc__)
    globals()[sys.argv[1]](*sys.argv[2:])
