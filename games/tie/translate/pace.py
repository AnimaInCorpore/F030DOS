"""How long the films and the ways between rooms take, beside the reference PC, and where the time goes.

    python translate/pace.py                all the routes below, several at once: seconds here and on the PC
    python translate/pace.py ROUTE ...      some of them
    python translate/pace.py cost ROUTE [least %]   and the 68030's cycles for each function between the marks

LABEL=before: the program in build/falcon/pace-before as it is there, not built anew.  SILENT=1 without a sound
card, as in hatari.py.  Each route has marks; the times are those between them, on the program's own clock of 250
ticks a second.  Target artefact: no DOS counterpart.
"""
import contextlib
import json
import os
import re
import shutil
import sys
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

import cost
import hatari
import tour
from hatari import ENTER, MEMTOP, Session
from pcrun import OUT, SHIFT

NEXT = 0xD2F48                          # the state that the program goes to, as a click on a door stores it


class Route(Session):
    """A session with marks; with `deep` Hatari's profiler counts between them."""
    def __init__(self, name, deep=False):
        super().__init__(name)
        self.deep, self.marks, self.fade = deep, [], []

    def mark(self, what):
        if self.deep and self.marks:
            self.cycles(False)
        self.marks.append((what, self.n + 1))
        if self.deep:
            self.cycles(True)
        else:
            self.shot()

    def end(self, what=""):
        if self.deep:
            self.cycles(False)
        else:
            self.shot()
        self.marks.append((what, self.n))
        self.wait(.1)
        self.shot()                     # Hatari ends with the last one, before the program has told its time

    def watch(self, seconds):
        """Pictures, to see when a room is as bright as it gets"""
        if self.deep:
            return self.wait(seconds)
        for _ in range(4 * seconds):
            self.wait(.25)
            self.shot()
            self.fade.append(self.n)

    def menu(self):
        """To the main menu as somebody new, with no key left over: one would end the next film."""
        self.until(100, 101)
        self.wait(6)
        self.word("maarek")
        self.until(110)
        for at in (0x41A, 0x41C):       # the BIOS's ring of keys, in the PC's first megabyte
            self.poke(at - SHIFT, 0x1E)
        self.wait(5)

    def film(self, what, state, *then):
        """A film from the menu, until the program goes on to one of the next states"""
        self.menu()
        self.poke(NEXT, state)
        self.state(state)
        self.mark(what)
        self.state(*then)
        self.end()

    def press(self, x, y):
        self.point(x, y, 1)
        self.wait(.1)
        self.point(x, y)


def logo(s):
    """6, LOGO.LFD: 73 film frames"""
    s.state(6)
    s.mark("6: logo")
    s.state(8)
    s.end()


def title(s):
    """8: the text that scrolls away, the ships"""
    s.state(8)
    s.mark("8: title")
    s.state(10)
    s.end()


def stream(s):
    """10: whole pictures from the CD's stream OS1-V3"""
    s.film("10: film from a stream", 10, 20)


def scene(s):
    """60: ships in front of a picture"""
    s.film("60: film of pictures", 60, 61)


def chamber(s):
    """From the menu into the combat chamber and the briefing"""
    s.menu()
    s.point(148, 96)
    s.wait(.3)
    s.mark("click to chamber")
    s.press(148, 96)
    s.state(131, 132)
    s.mark("chamber, its first 8 s")
    s.wait(8)
    s.point(270, 152)
    s.wait(.3)
    s.mark("click to briefing")
    s.press(270, 152)
    s.state(133)
    s.mark("briefing, its first 20 s")
    s.watch(20)
    s.end()


ROUTES = {f.__name__: f for f in (logo, title, stream, scene, chamber)}
VBLS = {"logo": 50 * 60, "title": 50 * 300, "stream": 50 * 320, "scene": 50 * 300, "chamber": 50 * 300}
SILENT = "-silent" if os.environ.get("SILENT") else ""
LABEL = os.environ.get("LABEL", "")
if LABEL:
    hatari.PLACE = hatari.ROOT / f"build/falcon/pace-{LABEL}"
    hatari.build = lambda: hatari.PLACE
JOBS = 3


@contextlib.contextmanager
def drive():
    """A copy of the game has 95 MB: as many as run at once, also from several processes, and used again."""
    d = hatari.ROOT / "build/falcon/pace-drives"
    d.mkdir(parents=True, exist_ok=True)
    while True:
        for k in range(JOBS):
            with open(d / f"{k}.lock", "w") as f:
                try:
                    hatari.taken(f)
                except OSError:
                    continue
                yield d / str(k)
                return
        time.sleep(1)


class Clock(tour.Reference):
    """The reference PC; where a session takes a picture it notes the time."""
    def poke(self, a, v, n=2):
        super().poke(a - (a >> 31 << 32), v, n)

    def picture(self):
        self.when.append(self.ms() / 1000)
        o = w, h, pixels, colours = super().picture()
        light = np.frombuffer(colours, np.uint8).reshape(-1, 3).sum(1)[np.frombuffer(pixels, np.uint8)]
        self.light.append(float(light.reshape(h, w)[h // 2:].mean()))
        return o


def complete(s, when, light):
    """Seconds from a room's mark until its lower half, where no text comes, is there and stays so for two seconds"""
    for k, n in enumerate(s.fade):
        a = light[n - 1]
        if a > 1 and all(abs(light[m - 1] - a) < .01 * a for m in s.fade[k:k + 9]):
            return when[n - 1] - when[s.marks[-2][1] - 1]


def on_pc(name):
    """The PC's times do not change, so they are kept; a route that has changed is measured anew."""
    s, kept = Route("pc"), hatari.falcon.OUT / f"pace-{name}.json"
    ROUTES[name](s)
    if kept.exists() and (old := json.loads(kept.read_text()))["steps"] == [list(x) for x in s.steps]:
        return old["when"], old["light"]
    pc = Clock(f"pace-{name}", hatari.falcon.ARGS)
    pc.when, pc.light = [], []
    pc.play(s.steps)
    when, light = [pc.when[n - 1] for _, n in s.marks], complete(s, pc.when, pc.light)
    kept.write_text(json.dumps({"steps": s.steps, "when": when, "light": light}))
    shutil.rmtree(OUT / f"pace-{name}", ignore_errors=True)
    return when, light


def on_falcon(name, deep=False, least=1.5):
    s = Route(("cost-" if deep else "pace-") + name + SILENT, deep)
    ROUTES[name](s)
    names, debug = None, ""
    if deep:
        move = hatari.falcon.BASE + MEMTOP - cost.RUNS_AT
        names = {a - move: n for a, n in s.names() if a - move > 0}
        f = hatari.PLACE / f"symbols-{name}{SILENT}.txt"
        f.write_text("".join(f"{a:08x} T {n}\n" for a, n in names.items() if not n.startswith("test_") and n.upper() != n))
        debug = f"symbols {f.as_posix()}\n"
    with drive() as s.drive:
        d = s.run(VBLS[name], debug=debug)
    at = {n: t / 250 for n, t, *_ in s.logs}
    when = [at.get(n) for _, n in s.marks]
    if deep:
        for k, (what, n) in enumerate(s.marks[:-1]):
            print(f"== {what}{SILENT}")
            cost.show(d / f"{s.marks[k + 1][1] - (k + 2 < len(s.marks)):03d}.cyc", names, 1, least)
    light = None
    if s.fade and not deep:
        half = lambda f: float(np.asarray(Image.open(f).convert("L"))[190:330].mean())
        light = complete(s, [at.get(n, 0) for n in range(1, s.n + 1)], [half(d / f"{n:03d}.png") if n in s.fade else 0 for n in range(1, s.n + 1)])
    return [what for what, _ in s.marks], when, light


def main():
    a = sys.argv[1:]
    deep = a[:1] == ["cost"]
    least = 1.5
    if deep:
        a = a[1:]
        if len(a) > 1 and re.match(r"^[\d.]+$", a[-1]):
            least = float(a.pop())
    hatari.build()
    a = a or list(ROUTES)
    if deep:
        for name in a:
            on_falcon(name, True, least)
        return
    # each PC needs a process of its own (one library, one machine)
    import subprocess
    with ThreadPoolExecutor(JOBS) as pool, ThreadPoolExecutor(2) as other:
        ours = {n: pool.submit(on_falcon, n) for n in a}
        pcs = {n: other.submit(subprocess.run, [sys.executable, __file__, "pc", n], capture_output=True, text=True) for n in a}
        for n in a:
            (what, x, light), out = ours[n].result(), pcs[n].result().stdout
            y = [float(v) for v in re.findall(r"at ([\d.]+)", out)]
            for k in range(len(what) - 1):
                f = lambda v: f"{v[k + 1] - v[k]:7.2f} s" if k + 1 < len(v) and None not in (v[k], v[k + 1]) else "      ?  "
                print(f"{what[k]:28s} {f(x)} here{SILENT}, {f(y)} on the PC", flush=True)
            if light is not None:
                there = float(re.search(r"light ([\d.]+)", out)[1])
                print(f"{'  until it is all there':28s} {light:7.2f} s here{SILENT}, {there:7.2f} s on the PC", flush=True)


if __name__ == "__main__":
    if sys.argv[1:2] == ["pc"]:
        when, light = on_pc(sys.argv[2])
        print("\n".join(f"at {t:.3f}" for t in when), f"\nlight {light}")
    else:
        main()
