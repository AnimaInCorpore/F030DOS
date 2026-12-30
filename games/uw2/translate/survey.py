"""How fast the view turns at places all over the game, on the Falcon in Hatari, at Very High in full resolution with sound.

    python translate/survey.py SEED [N [small]]     N places (45), a level at a time in the order of SEED; small: 4 MB

compare.py's speed measures a few places closely.  This says how common the fast and the slow ones are.  Each place is an open tile chosen
at random; the player is put there, the view gets bright, and he turns for 2.5 seconds and then walks for 2.  Turning is the measure:
who walks may come to a wall, where nothing moves and the game draws no view, or into what takes one to another level.  Places that do so
with who only stands there are left out.
Target artefact: no DOS counterpart.
"""
import math
import random
import sys

import hatari
import live
from play import LETTERS
from quest import Story
from tour import open_tiles


def levels():
    """Those that have some ground to stand on."""
    r = {}
    for k in range(1, 81):
        try:
            r[k] = open_tiles(k)
        except Exception:                       # no record for that level
            continue
    return {k: x for k, x in r.items() if len(x) > 20}


def views(t, key, ms):
    """Views a second while the key is held, and the longest wait for one, in ms."""
    pc = t.pc
    pc.down(key); t.frames(2)
    began, first, longest = pc.ms(), pc.views, 0
    while pc.ms() - began < ms and not t.w(0x5D56):
        at = pc.ms()
        t.frames(1)
        longest = max(longest, pc.ms() - at)
    r = (pc.views - first) * 1000 / (pc.ms() - began)
    pc.up(key); t.idle()
    return r, longest


def main():
    seed, n = int(sys.argv[1]), int((sys.argv[2:] or ["45"])[0])
    r, ground, turning = random.Random(seed), levels(), []
    order = r.sample(sorted(ground), len(ground))
    hatari.config(2, 1)
    pc = live.Falcon(f"survey{seed}", sound=True, memory=4 if "small" in sys.argv else 14)
    pc.newgame()
    t = live.led(Story)(pc, seed)
    t.idle(); t.frames(5)
    for k in range(n):
        level = order[k % len(order)]
        x, y = r.choice(ground[level])
        try:
            t.teleport(level, x, y); t.idle(); t.alive()
            at = pc.ms()
            while pc.ms() - at < 2500:
                t.frames(2)
            here = t.w(0x8282), *t.at()[:2]
            a, p = views(t, LETTERS["a"], 2500)
            if math.dist(here, (t.w(0x8282), *t.at()[:2])) > .5:       # what is seen then is the view darkened and lightened again
                print(f"level {level:2d} ({x},{y}): taken elsewhere", flush=True)
                continue
            b, q = views(t, LETTERS["w"], 2000)
            turning.append(a)
            print(f"level {level:2d} ({x},{y}): turning {a:4.1f} a second, at most {p:.0f} ms for one; walking", f"{b:4.1f}, {q:.0f} ms" if t.w(0x8282) == here[0] else "to another level", flush=True)
        except live.Out as e:
            print("out", level, (x, y), e, flush=True)
            t.onward()
    turning.sort()
    print(f"{len(turning)} places, turning: median {turning[len(turning) // 2]:.1f};", ", ".join(f"{sum(x < q for x in turning) * 100 / len(turning):.0f} % under {q}" for q in (4, 6, 8, 10)))
    print(f"{pc.views} views, {pc.torn} packets from the DSP torn")
    pc.close()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main()
