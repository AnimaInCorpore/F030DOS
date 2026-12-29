"""Walk a connected route from a new game with the keys and the mouse alone: out of the bedroom, through the castle, down
to the sewers by one stairway and back by another, through the cellar two levels down, and back to the bedroom; opening
doors, speaking to whoever stands near, and saving and restoring on the way.

    python translate/route.py lock SEED [sound] [fair]  with the translation beside the reference, every write compared
    python translate/route.py falcon SEED [sound] [small] [fair]  on the Falcon in Hatari, led by live.py; small: 4 MB

The way is searched in LEV.ARK.  Whoever walks it only holds down W, A and D and clicks, as a player does; but their
health is refilled, which no player's is, and locks open as if they had every key.  Not so with "fair": then nothing in the game's
memory is touched, and the way is another one, through all of castle and sewers that is open to a new character: down and up by three stairways.
The key to the cellar is somebody's in the story.  Target artefact: no DOS counterpart.
"""
import heapq
import math
import struct
import sys

from lock import ENTER
from play import LETTERS
from tour import ARK, Tour

USE, TALK = (278, 178), (253, 193)              # the commands' pictures
COMMANDS = {USE: 1, (253, 178): 2, (278, 193): 3, (308, 178): 4, TALK: 5}       # what [0x24E0] is then
UP, DOWN = 1, 3                                 # how many of a tile's 16 heights one walks up or drops
SOLID = {2: ((-1, 0), (0, 1)), 3: ((1, 0), (0, 1)), 4: ((-1, 0), (0, -1)), 5: ((1, 0), (0, -1))}       # sides of the halved tiles
# level, where to, and what is done there
WAY = [(1, (44, 52), "talk"), (2, (39, 33), "save"), (1, (14, 53), "talk"), (3, (43, 53), ""), (4, (44, 55), "save"), (3, (13, 53), ""), (1, (19, 48), "")]

FAIR = [(1, (40, 38), "talk"), (1, (44, 52), ""), (2, (46, 47), "save"), (2, (43, 52), ""), (1, (39, 34), "talk"), (2, (41, 44), ""), (2, (39, 33), ""),
        (1, (37, 39), ""), (2, (13, 45), "save"), (2, (11, 42), ""), (1, (19, 48), "")]


class Level:
    def __init__(self, n):
        self.b = b = ARK.record(n - 1)[0]
        self.t = struct.unpack_from("<4096I", b)
        self.doors, self.bridges, self.leads, self.full, self.arch = {}, {}, {}, set(), set()
        for t in range(4096):
            k, at = self.t[t] >> 22, (t & 63, t >> 6)
            while k:
                w = self.object(k)
                i, q = w[0] & 0x1FF, w[3] >> 6
                if 0x140 <= i < 0x150:
                    self.doors[at] = k
                elif i == 0x164:
                    self.bridges.setdefault(at, []).append((w[1] & 127) // 8)
                elif i in (0x16E, 0x16F):               # a stairway's dark opening, on the tile's edge
                    x, y = w[1] >> 13, w[1] >> 10 & 7
                    side = (1, 0) if x == 7 else (-1, 0) if x == 0 else (0, 1) if y == 7 else (0, -1)
                    self.arch.add((at, (at[0] + side[0], at[1] + side[1])))
                elif 0x40 <= i < 0x80 or 0x150 <= i < 0x160 or i == 0x167:             # somebody, furniture, a pillar
                    self.full.add(at)
                elif i == 0x1A0 and q and self.object(q)[0] & 0x1FF == 0x181:       # who steps here is taken to (level, x, y)
                    d = self.object(q)
                    self.leads[at] = d[1] & 127, d[2] & 63, d[3] & 63
                k = w[2] >> 6
        self.locked = {p for p, k in self.doors.items() if self.object(k)[0] & 0x1FF < 0x148 and self.lock(k)}

    def lock(self, k):
        """Is there a lock in this door, and shut?"""
        w = self.object(k)
        k = 0 if w[0] & 0x8000 else w[3] >> 6
        while k:
            w = self.object(k)
            if w[0] & 0x1FF == 0x10F:
                return bool(w[0] & 0x200)
            k = w[2] >> 6
        return False

    def object(self, k):
        return struct.unpack_from("<4H", self.b, 0x4000 + 27 * k if k < 256 else 0x5B00 + 8 * (k - 256))

    def way(self, a, b, avoid=()):
        """[(x, y)] from a to b, None if there is none.  A stairway begins behind an opening, and its tile may be solid."""
        def kind(p): return self.t[p[1] * 64 + p[0]] & 15
        def height(p): return max([self.t[p[1] * 64 + p[0]] >> 4 & 15] + self.bridges.get(p, []))
        q, before = [(0, a, None)], {}
        while q:
            cost, p, last = heapq.heappop(q)
            if p in before:
                continue
            before[p] = last
            if p == b:
                r = [b]
                while before[r[-1]]:
                    r.append(before[r[-1]])
                return r[::-1]
            for d in (1, 0), (-1, 0), (0, 1), (0, -1):
                n = p[0] + d[0], p[1] + d[1]
                if n in before or not (0 <= n[0] < 64 and 0 <= n[1] < 64) or n != b and (not kind(n) or n in self.leads or n in avoid):
                    continue
                if n == b and any(to == b for _, to in self.arch):
                    if (p, n) not in self.arch:
                        continue
                elif d in SOLID.get(kind(p), ()) or (-d[0], -d[1]) in SOLID.get(kind(n), ()):
                    continue
                rise = height(n) - height(p) if kind(n) else 0
                slope = (kind(p) > 5) + (kind(n) > 5)
                if -DOWN - slope <= rise <= UP + slope:
                    heapq.heappush(q, (cost + 1 + 8 * (n in self.doors) + 5 * (n in self.full) + (2 <= kind(n) <= 5) + abs(rise) * .7, n, p))
        return None


class Walker(Tour):
    log = staticmethod(lambda *a: print(*a, flush=True))
    fair, low = False, 255
    unlocked, blocked = {}, {}                  # level: doors that somebody has opened with key or switch; tiles nobody gets through

    def frames(self, n):
        super().frames(n)
        self.felt()

    def felt(self):
        self.low = min(self.low, self.health())

    def alive(self):
        if not self.fair:
            super().alive()

    def health(self):
        return self.pc.b(self.w(0x8280), self.w(0x827E) + 8)

    def at(self):
        """x, y in tiles and the heading, 256 to a turn: 0 north, 64 east."""
        pc, (o, s) = self.pc, self.me()
        w, v = pc.w(s, o + 2), pc.w(s, o + 0x16)
        return (v >> 10) + ((w >> 13) + .5) / 8, (v >> 4 & 63) + ((w >> 10 & 7) + .5) / 8, (w >> 7 & 7) * 32 + (pc.b(s, o + 0x18) & 31)

    def off(self, x, y):
        """How far (x, y) is, and how much to turn for it."""
        u, v, h = self.at()
        return math.hypot(x - u, y - v), (round(math.atan2(x - u, y - v) * 128 / math.pi) - h + 128) % 256 - 128

    def face(self, x, y, near=5):
        """Turn to (x, y), the key held down until it is there.  On the Falcon one pass may turn by more than near: be content with more each time."""
        for tries in range(8):
            d, near = self.off(x, y)[1], max(near, 3 * tries)
            if abs(d) <= near:
                return True
            key = LETTERS["d" if d > 0 else "a"]
            self.pc.down(key)
            for k in range(400):
                self.frames(1)
                if self.off(x, y)[1] * d <= near * abs(d):
                    break
            self.pc.up(key)
            self.frames(4)
        return False

    def go(self, x, y, level, limit=1500):
        """To the middle of tile (x, y), or off this level: W held down, A and D as it needs them."""
        x += .5; y += .5
        self.idle(); self.alive()
        if self.off(x, y)[0] > .3:
            self.face(x, y, 10)
        was, still, held = self.at(), 0, set()

        def hold(*keys):
            for q in held - set(keys):
                self.pc.up(LETTERS[q])
            for q in set(keys) - held:
                self.pc.down(LETTERS[q])
            held.clear(); held.update(keys)
        there = False
        for k in range(limit):
            if self.w(0x8282) != level or self.w(0x5D56):       # elsewhere, or somebody talks
                there = self.w(0x8282) != level
                if there:
                    break
                hold(); self.idle()
            far, turn = self.off(x, y)
            if far < .3:
                there = True
                break
            side = "d" if turn > 5 else "a" if turn < -5 else ""
            hold(*("w" if abs(turn) < 25 else ""), *side)
            self.frames(2)
            if k % 60 == 59:
                self.alive()
                now = self.at()
                if math.hypot(now[0] - was[0], now[1] - was[1]) < .15:      # somebody or something is in the way: around it
                    still += 1
                    if still > 5:
                        break
                    hold(self.r.choice("zcx")); self.frames(60)
                was = now
        hold()
        self.frames(2)
        return there

    def command(self, picture=None):
        """Choose one of the commands, or none: it stays chosen until it is clicked once more, [0x24E0]."""
        for k in range(4):
            now = self.w(0x24E0)
            if now == COMMANDS.get(picture, 0):
                break
            self.click(*(picture or next((p for p, n in COMMANDS.items() if n == now), USE)), 1); self.idle(); self.frames(3)

    def use(self, x, y, j=0):
        """Click on what stands on that place, a little higher or lower each time."""
        self.idle(); self.face(x, y); self.idle()
        self.click(round(120 + 104 * math.tan(max(-40, min(40, self.off(x, y)[1])) * math.pi / 128)), (95, 85, 105)[j % 3], 2)


    def speak(self):
        """To whoever is nearest, if that is not too far.  The answers are any: Tour.answer()"""
        u, v, _ = self.at()
        near = sorted((math.hypot(x + .5 - u, y + .5 - v), x, y) for *_, x, y in self.people())
        for far, x, y in near[:3]:
            if far < 2.5:
                self.idle(); self.click(*TALK, 1); self.face(x + .5, y + .5); self.frames(20)
                for j in range(3):
                    self.click(round(120 + 104 * math.tan(max(-40, min(40, self.off(x + .5, y + .5)[1])) * math.pi / 128)), (75, 60, 90)[j], 2)
                    self.frames(20)
                    if self.w(0x5D56):
                        self.log("talks with somebody at", (x, y)); self.idle()
                        self.click(*TALK, 1)
                        return True
                self.click(*TALK, 1)
        return False

    def save(self):
        """By the panel of options."""
        self.idle()
        for p in (308, 193), (278, 16), (278, 32):
            self.click(*p, 1); self.frames(20)
        for q in "abc":
            self.hold(LETTERS[q], 2)
        self.hold(ENTER, 2); self.idle(); self.frames(60)

    def restore(self):
        for p in (308, 193), (278, 32), (278, 32):
            self.click(*p, 1); self.frames(20)
        self.idle(); self.frames(60)

    def keep(self):
        self.save()
        was = self.w(0x8282), self.at()
        self.restore()
        self.log("saved at", was, "restored at", (self.w(0x8282), self.at()), self.pc.events.value)


class Tapper(Walker):
    """At a few passes a second: one pass turns by 10 to 20 of 256 and goes a quarter of a tile, so tap, look, tap again."""
    def tap(self, turn, most=60):
        """The key held until as much is turned; what the last pass turned comes once more after it is up."""
        key, was, done = LETTERS["d" if turn > 0 else "a"], self.at()[2], 0
        self.pc.down(key)
        for k in range(most):
            self.frames(1)
            now = abs((self.at()[2] - was + 128) % 256 - 128)
            step, done = now - done, now
            if now + step * 1.5 >= abs(turn) and (step or k > 1):
                break
        self.pc.up(key); self.frames(2)

    def face(self, x, y, near=10):
        for tries in range(10):
            turn = self.off(x, y)[1]
            if abs(turn) <= max(near, 10) + 2 * tries:      # one tap may be more than that: then there is nothing better than nearly
                return True
            self.tap(turn)
        return False

    def go(self, x, y, level, limit=250, near=.45):
        x += .5; y += .5
        self.idle(); self.alive()
        w, on, spots, taps = LETTERS["w"], False, [], 0
        try:
            for k in range(limit):
                if self.w(0x8282) != level:
                    return True
                if self.w(0x5D56):                          # somebody talks
                    self.pc.up(w); on = False; self.idle()
                far, turn = self.off(x, y)
                if far < near:
                    return True
                if on and abs(turn) > 30:                   # turn standing
                    self.pc.up(w); on = False; self.frames(1); continue
                if abs(turn) > (10 if far > 1 else 16) + 4 * taps:
                    taps += 1; self.tap(turn, 60 if not on else 1); continue
                if not on:
                    self.pc.down(w); on = True
                self.frames(1); taps = 0
                spots.append(self.at()[:2])
                if len(spots) > 12 and math.dist(spots[-1], spots[-12]) < .15:       # somebody or something is in the way: around it
                    self.pc.up(w); on = False; self.alive()
                    q = LETTERS[self.r.choice("zcx")]
                    self.pc.down(q); self.frames(self.r.randrange(2, 6)); self.pc.up(q); self.frames(2)
                    self.stuck, spots = self.stuck + 1, []
            return False
        finally:
            self.pc.up(w); self.frames(1)

    stuck = calls = 0

    def frames(self, n):
        super().frames(n if n < 20 else n // 10)            # waits, given for the reference's quick passes

    def speak(self):
        self.calls += 1
        return self.calls % 4 == 0 and super().speak()


def kind(t, k):
    a, s = t.object(k)
    return t.pc.w(s, a) & 0x1FF


def unlock(t, door):
    """As with a key: the lock is one of the things linked inside the door."""
    pc, (a, s) = t.pc, t.object(door)
    k = pc.w(s, a + 6) >> 6 if not pc.w(s, a) & 0x8000 else 0
    while k:
        a, s = t.object(k)
        w = pc.w(s, a)
        if w & 0x1FF == 0x10F and w & 0x200:
            pc.poke(a, w & ~0x200, 2, s)
            return True
        k = pc.w(s, a + 4) >> 6
    return False


def walk(t, level, to):
    """From here to a place on this level, opening what is shut."""
    m = Level(level)
    shut = (m.locked if t.fair else set()) - t.unlocked.get(level, set()) | t.blocked.get(level, set())
    avoid = set(shut)
    for again in range(12):
        x, y, _ = t.at()
        way = m.way((int(x), int(y)), to, avoid)
        if not way and avoid != shut:       # what was in the way may have gone, or it was only a corner
            avoid = set(shut)
            way = m.way((int(x), int(y)), to, avoid)
        if not way:
            t.log("no way from", (int(x), int(y)), "to", to)
            return False
        first = way[:1] if way[0] in m.doors and kind(t, m.doors[way[0]]) < 0x148 else []       # one stands in the door's tile, but before it
        for p, q in zip(first + way, first + way[1:]):
            if q in m.doors:
                k = m.doors[q]
                w = m.object(k)[1]
                d = q[0] + ((w >> 13) + .5) / 8, q[1] + ((w >> 10 & 7) + .5) / 8        # some are at the tile's other side
                key = not t.fair and kind(t, k) < 0x148 and unlock(t, k)
                if kind(t, k) < 0x148 and t.off(*d)[0] > 1.2:
                    t.go(*q, level)
                for j in range(9):              # 0x140 to 0x147 are shut, 0x148 to 0x14F open, 0x1CF on the way
                    if kind(t, k) >= 0x148:
                        break
                    t.command(USE)
                    t.use(*d, j); t.idle(); t.frames(6)
                t.log("door", q, "with a key" if key else "", f"is {kind(t, k):x} after", j, "clicks", t.pc.events.value)
                t.frames(200)
            if p != q and not t.go(*q, level):
                t.log("stuck before", q, "at", t.at(), t.pc.events.value)
                avoid.add(q)
                t.go(*p, level, 200)
                break
            if t.w(0x8282) != level:
                return True
            if t.wishes and t.speak():
                t.wishes = False
                break                           # from here: it may have turned
        else:
            return True
    return False


def lock(seed, *more):
    import pcrun
    from lock import Lock, Over, Stopped, newgame
    from play import sound, store
    import tour
    pc = Lock(f"route{seed}")
    if "sound" in more:
        sound(pc)
    newgame(pc)
    t = Walker(pc, int(seed))
    t.fair = "fair" in more
    t.low = t.health()
    create = tour.create

    def again(pc):                              # Tour.idle() takes the main menu for a death
        t.log("the main menu, mode", hex(t.w(0x5D56)), "level", t.w(0x8282), "at", t.at(), "health", t.health(), pc.events.value)
        create(pc)
    tour.create = again
    try:
        trip(t, seed, "route")
    except Over:
        t.log("over")
    except Stopped as e:
        t.log(e)
    t.log("route", seed, "level", t.w(0x8282), "at", t.at(), "health", t.health(), "at least", t.low, "agree for", pc.events.value, "events")
    store(pc, pcrun.OUT / f"play/route{seed}")


def falcon(seed, *more):
    """The same on the Falcon in Hatari, at the speed the game has there; nothing is compared."""
    import hatari
    import live
    loud = "sound" in more
    hatari.config(*((2, 1) if loud else (0, 0)))
    pc = live.Falcon(f"route{seed}", sound=loud, memory=4 if "small" in more else 14)
    try:
        pc.newgame()
        t = live.led(Tapper)(pc, int(seed))
        t.fair = "fair" in more
        whole = trip(t, seed, "falcon-route")
        t.log("the whole way" if whole else "not the whole way", "level", t.w(0x8282), "at", t.at(), "health", t.health(), "at least", t.low)
        t.log(f"{pc.ms() / 1000:.0f} s of play, held up {t.stuck} times, {pc.views} views, {pc.torn} packets from the DSP torn")
    finally:
        pc.close()


def trip(t, seed, name):
    """All legs of the way; back over a stairway if it was taken by accident."""
    import pcrun
    pc = t.pc
    t.idle(); t.frames(5)
    t.low = t.health()
    legs, n = FAIR if t.fair else WAY, 0
    for count in range(3 * len(legs)):
        if n == len(legs):
            break
        here = t.w(0x8282)
        if here != legs[n][0]:              # back over the stairs by accident: from there once more
            t.log("on level", here, "instead of", legs[n][0], pc.events.value)
            while n and here != legs[n][0]:
                n -= 1
        level, to, what = legs[n]
        t.log("level", t.w(0x8282), "at", t.at(), "health", t.health(), "to", level, to, pc.events.value)
        if here != level:
            break
        if what == "save":
            t.keep()
        t.wishes = what == "talk"
        ok = walk(t, level, to)
        t.idle(); t.frames(8)
        pc.png(pcrun.OUT / f"play/{name}{seed}_{n}.png")
        if not ok:
            break
        n += 1
    return n == len(legs)


if __name__ == "__main__":
    if sys.argv[1:2] not in (["lock"], ["falcon"]):
        sys.exit(__doc__)
    globals()[sys.argv[1]](*sys.argv[2:])
