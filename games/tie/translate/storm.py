"""Random players in the lockstep: rooms, flights, every key.

    python translate/storm.py SEED [SECONDS]        ends with what differs, or with what it has seen
    python translate/storm.py all [N] [SECONDS]     N players at once; and which functions nobody has run

Every second player flies in 640 x 480; two in four begin in the cockpit of a mission instead of the opening; four in
five have an Ad Lib and one of three Sound Blasters.

Target artefact: no DOS counterpart.
"""
import ctypes as C
import pickle
import random
import subprocess
import sys
import time

import build
import lock
from pcrun import CODED, OUT, SHIFT
from play import ENTER, ESC, Game

MISSIONS = ("b1m3bm", "b1m1fm", "b3m2bm", "b5m4aw", "b7m4dw", "b9m1dw", "b11m1mw", "b12m4mm", "b13m5aw", "b8m6dm", "hd3m", "b4m5gm")
DOORS = ((105, 77), (240, 77), (288, 80), (62, 110), (148, 96), (16, 128), (92, 46))
FLIGHT = set(range(2, 0x54)) - {0x1D, 0x2A, 0x36, 0x38, 0x3A, 0x45, 0x46}
QUIT = {0x10, 0x2D, 0x2E, 0x19}                 # keys that may end the flight or the game: with Alt or alone


class Storm(Game):
    def flight(self, R):
        """A while in the cockpit: the mouse flies, keys at random."""
        for _ in range(R.randrange(20, 60)):
            if self.state == 110 or self.state >= 100:
                return
            r = R.random()
            if r < 0.5:
                self.lib.pc_event(self.R.count, 2, R.randrange(-60, 60), R.randrange(-40, 40), 0)
                self.buttons(R.choice((0, 0, 1, 1, 2, 3)))
                self.step(R.randrange(2000, 30000))
            elif r < 0.9:
                k = R.choice(sorted(FLIGHT - QUIT))
                self.tap(k, R.randrange(1000, 10000), R.randrange(1000, 5000))
            else:
                shift = R.choice((0x2A, 0x38, 0x1D))
                assert self.lib.lock_key(shift) == 1
                self.tap(R.choice(sorted(FLIGHT - QUIT)), 2000, 2000)
                assert self.lib.lock_key(shift | 0x80) == 1

    def room(self, R):
        r = R.random()
        if self.state == 110 and r < 0.5:
            self.click(*R.choice(DOORS), 40000)
        elif r < 0.9:
            self.click(R.randrange(320), R.randrange(200), R.randrange(5000, 60000), R.choice((1, 1, 1, 2)))
        elif r < 0.94:
            self.tap(R.choice((ESC, ENTER, 0x39)), 20000)
        else:
            self.tap(R.randrange(2, 0x54), 5000, 5000)


def one(seed, seconds):
    R = random.Random(seed)
    mission = MISSIONS[seed // 4 % len(MISSIONS)] if seed % 4 > 1 else None
    G = Storm(f"storm{seed}", ticks=R.choice((400, 400, 200, 800, 1500)), big=seed % 2 == 0, sound=(0, 1, 3, 1, 2)[seed % 5], args="/trebla /320" + (rf" mission\{mission}" if mission else ""))
    G.quiet = True
    t = time.time()
    code = 0
    try:
        if mission:
            G.fly()
        else:
            G.to_menu(R.choice(("bob", "ann", "zoe")))
        G.film = []
        while time.time() - t < seconds:
            if 0 < G.state < 100 or G.state >= 290:
                G.flight(R)
            else:
                G.room(R)
            if len(G.film) < 48 and R.random() < 0.15:
                G.shot()
    except lock.Ended:
        print("the player has left the game")
    except SystemExit as e:
        code = 1
        print("stopped:", e)
    n = (C.c_uint64 * CODED).in_dll(G.lib, "calls_of")
    pickle.dump({a: n[a + SHIFT] for a in G.label if n[a + SHIFT]}, open(OUT / f"storm{seed}.calls", "wb"))
    k = sorted({x for x in G.seen})
    print(f"seed {seed}{', ' + mission if mission else ''}{', 640 x 480' if G.wide else ''}: {G.events.value} events in {time.time() - t:.0f} s, states {k}")
    if G.film:
        G.sheet(OUT / f"storm{seed}.png", 8)
    return code


def every(n, seconds):
    lock.built()                                # before the players, who would all start to make it
    for s in range(1, n + 1):
        (OUT / f"storm{s}.calls").unlink(missing_ok=True)       # not the last run's, if a player ends early
    ps = [subprocess.Popen([sys.executable, __file__, str(s), str(seconds)], stdout=open(OUT / f"storm{s}.txt", "w"), stderr=subprocess.STDOUT) for s in range(1, n + 1)]
    bad = [s for s, p in enumerate(ps, 1) if p.wait()]
    calls = {}
    for s in range(1, n + 1):
        f = OUT / f"storm{s}.calls"
        if f.exists():
            for a, k in pickle.load(open(f, "rb")).items():
                calls[a] = calls.get(a, 0) + k
        print([l for l in open(OUT / f"storm{s}.txt").read().split("\n") if l.startswith(("seed", "event", "stopped"))])
    d = build.translated()
    left = [a for a in d["funcs"] if a not in calls]
    print(len(d["funcs"]) - len(left), "of", len(d["funcs"]), "functions run,", sum(calls.values()), "events; differing players:", bad)
    pickle.dump(left, open(OUT / "storm.left", "wb"))
    return bool(bad)


if __name__ == "__main__":
    if sys.argv[1] == "all":
        raise SystemExit(every(int(sys.argv[2]) if len(sys.argv) > 2 else 8, int(sys.argv[3]) if len(sys.argv) > 3 else 60))
    else:
        raise SystemExit(one(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 60))
