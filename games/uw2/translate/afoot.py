"""The beginning of the story as a player plays it, with nothing but keys and mouse: out of bed, the things in the closet, the
meeting with Lord British, Dupre's key, the cellar, the sewers down to the great gem and through it into the first other world.

    python translate/afoot.py SEED [sound]                   beside the original on the reference PC, every write compared
    python translate/afoot.py SEED falcon [sound] [small]    on the Falcon in Hatari, at the speed the game has there

The game's memory is read to know where one is, but never written.  Nobody is carried, healed or helped; who is attacked strikes
back.  Target artefact: no DOS counterpart.
"""
import math
import sys

import pcrun
from live import Out
from lock import ESC, Lock, Over, Stopped, newgame
from play import LETTERS, sound, store
from quest import Story
from route import TALK, USE, Level, Tapper, kind, walk
from tour import CELLS

LURKER = 0x4D
SEARCH = 2                                      # the third of the last skills a fighter may choose
FIGHT, LOOK = (253, 178), (278, 193)
PACK, OPEN, SWITCH, BUTTON, WRITING, BEDROLL, KEYS = 0x82, 0x83, 0x174, 0x173, 0x16E, 0x121, (0x100, *range(0x102, 0x10F))

WEAR = {(0x20, 0x22): (277, 35), (0x23, 0x25): (277, 50), (0x26, 0x28): (257, 60), (0x29, 0x2B): (277, 66), (0x2C, 0x2E): (277, 15)}


def middle(w):
    """Where in its tile a thing with this second word is."""
    return ((w >> 13) + .5) / 8, ((w >> 10 & 7) + .5) / 8


class Killed(Exception):
    """Killed (one wakes in the castle then), or fallen to where the script knows no way on."""


class Afoot(Tapper, Story):
    fair, wishes = True, False

    def __init__(self, pc, seed):
        super().__init__(pc, seed)
        self.unlocked, self.blows = {}, 0
        self.blocked = {1: {(31, 53)}}          # the throne
        self.deep, self.deaths = 1, 0

    def teleport(self, *where): raise SystemExit("nobody is carried here")

    def felt(self):
        """On the Falcon who is dead stops at once: keys and clicks meant for a door would choose something in the main menu."""
        super().felt()
        if hasattr(self, "onward") and self.w(0x5D56) == 0xFFFF:
            raise Out(f"killed, after {self.pc.ms() / 1000:.0f} s")

    def alive(self):
        self.defend()
        if self.w(0x8282) < self.deep:
            raise Killed

    # ---- the mouse in the view ----
    def column(self, x, y):
        return round(120 + 104 * math.tan(max(-40, min(40, self.off(x, y)[1])) * math.pi / 128))

    def rows(self, x, y, up=0):
        """Where a thing on the floor there may be seen, the likeliest first; up: in tiles."""
        y = 80 + 104 * (.42 - up) / max(.4, self.off(x, y)[0])
        return [max(22, min(140, round(y + d))) for d in (0, -6, 6, -12, 12, -20, 20, -30)]

    def spot(self, what, tile=None):
        """Where the nearest of that kind is, or the one on that tile."""
        x, y, (a, s), *_ = next(x for x in self.lying(what) if tile in (None, x[:2]))
        d = middle(self.pc.w(s, a + 2))
        return x + d[0], y + d[1]

    def word(self, what):
        a, s = self.lying(what)[0][2]
        return self.pc.w(s, a)

    def grab(self, what):
        """Drag it out of the view into the pack."""
        self.command(); self.stow()
        if self.has(what) is not None:          # it lay before something else
            return
        for again in range(9):
            u, v = self.spot(what); self.face(u, v); self.idle()
            for y in self.rows(u, v)[:7]:
                free = next(k for k, i in enumerate(self.slots()[11:]) if not i)
                self.drag(self.column(u, v) + (0, 5, -5)[again % 3], y, *CELLS[free]); self.idle(); self.frames(2); self.stow()
                if self.has(what) is not None:
                    self.log(f"{what:x} picked up", self.pc.events.value)
                    return
            if self.off(u, v)[0] > .8:
                self.hold(LETTERS["w"], 1)
        raise SystemExit(f"{what:x} cannot be reached from {self.at()}, {[hex(self.kind(i)) for i in self.slots() if i]}")

    def press(self, what, stand, up, done, command=USE, tile=None):
        """"Use" on something in the view, or "Look" at it, from the tile stand, until that has worked."""
        u, v = self.spot(what, tile)
        for again in range(21):                 # one's place is known to an eighth of a tile only: right before it that is much
            if again % 7 == 0:
                self.go(*stand, self.w(0x8282), 60, .3)
            self.command(command); self.face(u, v); self.idle()
            aside = (0, 1, -1, 2, -2, 3, -3)[again % 7] * (14 if self.off(u, v)[0] < .9 else 5)
            for y in self.rows(u, v, up)[:5]:
                self.click(max(20, min(220, self.column(u, v) + aside)), y, 2); self.idle(); self.frames(3)
                if done():
                    self.log("used what is at", (round(u, 1), round(v, 1)), self.pc.events.value)
                    return
        raise SystemExit(f"what is at {u}, {v} does nothing")

    # ---- the pack ----
    def open(self):
        """The pack, if it is not."""
        for k in range(4):
            if any(i and self.kind(i) == OPEN for i in self.slots()):
                break
            self.command(USE); self.click(*CELLS[self.has(PACK)], 2); self.idle(); self.frames(2)
        self.command()

    def inside(self):
        """[(kind, number)] in the open pack, as its cells show it."""
        r, k = [], next((i for i in self.slots() if i and self.kind(i) == OPEN), 0)
        k = k and self.pc.w(self.object(k)[1], self.object(k)[0] + 6) >> 6
        while k:
            a, s = self.object(k)
            r.append((self.pc.w(s, a) & 0x1FF, self.pc.w(s, a + 6) & 63))
            k = self.pc.w(s, a + 4) >> 6
        return r

    def key(self, number, level, door, stand):
        """Use the key with that number on a door, from the tile stand."""
        k = Level(level).doors[door]
        a, s = self.object(k)
        lock = self.object(self.pc.w(s, a + 6) >> 6)
        shut = lambda: self.pc.w(lock[1], lock[0]) & 0x200
        d = middle(self.pc.w(s, a + 2)); d = door[0] + d[0], door[1] + d[1]
        for y in (85, 95, 75, 105) * 2:
            self.go(*stand, level, 60, .4)
            for q in range(3):
                self.open(); self.command(USE)
                j = next((j for j, (i, n) in enumerate(self.inside()) if i in KEYS and n == number), None)
                if j is None:
                    raise SystemExit(f"no key {number}: {self.inside()}")
                self.click(*CELLS[j], 2); self.idle(); self.frames(2)
                if self.w(0x24F6) == 2:         # it asks on what
                    break
            self.face(*d); self.click(self.column(*d), y, 2); self.idle(); self.frames(3)
            if not shut():
                self.unlocked.setdefault(level, set()).add(door)
                self.log("door", door, "unlocked with key", number, self.pc.events.value)
                return
        raise SystemExit(f"key {number} does not open {door}, from {self.at()}")

    def wear(self):
        """What there is to wear in the pack: to its place on the body."""
        for k in range(8):
            i = self.slots()[11 + k]
            at = i and next((at for (a, b), at in WEAR.items() if a <= self.kind(i) <= b), None)
            if at:
                what = self.kind(i)
                self.drag(*CELLS[k], *at, 2); self.idle(); self.stow()
                self.log(f"{what:x}", "worn" if self.has(what) is None else "does not fit")

    def rest(self):
        """In the bedroll until one is well."""
        self.busy = True
        for again in range(5):
            if self.health() > 25 or self.w(0x5D56):
                break
            self.open(); self.command(USE)
            j = next((j for j, (i, n) in enumerate(self.inside()) if i == BEDROLL), None)
            if j is None:
                break
            was = self.health()
            self.click(*CELLS[j], 2); self.idle(); self.frames(10); self.command()
            self.log("slept, health", was, "to", self.health(), self.pc.events.value)
        self.busy, self.last = False, self.health()

    def arm(self):
        """The first weapon of the open pack into the right hand."""
        j = next((j for j, (i, n) in enumerate(self.inside()) if i < 16), None)
        if j is not None and not self.slots()[7]:
            self.drag(*CELLS[j], 248, 42, 2); self.idle(); self.stow()
        i = self.slots()[7]
        self.log("at hand:", hex(self.kind(i)) if i else "nothing")

    # ---- people ----
    def where(self, x):
        d = middle(self.pc.w(x[1], x[0] + 2))
        return x[3] + d[0], x[4] + d[1]

    def address(self, who):
        """Go up to somebody and click on them with "Talk"."""
        level = self.w(0x8282)
        for again in range(12):
            x = self.who(who)
            if self.off(*self.where(x))[0] > 1.8:
                m, (u, v) = Level(level), x[3:5]
                shut = m.locked - self.unlocked.get(level, set()) | self.blocked.get(level, set())
                here = tuple(int(q) for q in self.at()[:2])
                walk(self, level, next((p for p in ((u, v), (u, v - 1), (u - 1, v), (u + 1, v), (u, v + 1)) if m.way(here, p, shut)), (u, v)))
            self.idle(); self.command(TALK)
            for y in 75, 100, 62, 88:
                u, v = self.where(self.who(who))
                self.face(u, v); self.click(self.column(u, v) + (0, 14, -14)[(again + y) % 3], y, 2); self.frames(4)
                if self.w(0x5D56):
                    return
        raise SystemExit(f"{who} cannot be spoken to")

    def talking(self):
        return self.w(0x5D56) != 0

    def say(self, who, *want, **more):
        super().say(who, *want, **more)
        self.command()

    # ---- creatures ----
    def foe(self, far=1.6):
        """Whoever is near and wants one's life."""
        here = self.alive_here()
        near = [x for x in self.people() if (x[0] - self.w(0x2578)) // 27 in here and self.hates(x) and self.off(*self.where(x))[0] < far]
        return min(near, key=lambda x: self.off(*self.where(x))[0], default=None)

    def hates(self, x):
        return self.pc.w(x[1], x[0] + 0xD) >> 14 == 0

    def defend(self):
        """Strike with what is at hand until nobody is near who attacks."""
        hurt, self.last = self.health() < self.last, self.health()
        if self.w(0x5D56) or self.busy or not hurt or not self.foe() or self.kind_of(self.foe()) == hex(LURKER):       # from that one swim away
            return
        self.busy = True
        self.idle(); self.command(FIGHT)
        lost, low = 0, [(self.kind_of(x), self.pc.b(x[1], x[0] + 8)) for x in [self.foe()] if x]
        for k in range(80):
            x = self.foe()
            if not x or self.w(0x5D56):
                lost += 1
                if lost > 3 or self.w(0x5D56):
                    break
                self.frames(3); continue
            lost = 0
            self.face(*self.where(x), 16)
            began = self.pc.ms()

            def aim(b):                         # most of them are low
                u, v = self.where(x)
                self.mouse(self.column(u, v), max(70, min(128, round(80 + 104 * (.27 - k % 3 * .1) / max(.4, self.off(u, v)[0])))), b)
            aim(2)
            while self.pc.ms() - began < 900:
                self.frames(1)
            aim(2); aim(0); self.frames(4)
            self.blows += 1
        self.idle(); self.command()
        self.busy, self.last = False, self.health()
        self.log("fought", low, "at", self.at(), "health", self.health(), "blows", self.blows, self.pc.events.value)
        self.rest()

    def kind_of(self, x):
        return hex(self.pc.w(x[1], x[0]) & 0x1FF)

    busy, last = False, 0

    def to(self, level, x, y):
        self.log("level", self.w(0x8282), "at", self.at(), "health", self.health(), "to", level, (x, y), self.pc.events.value)
        self.rest()
        for again in range(4):
            if walk(self, level, (x, y)) or self.w(0x8282) != level:
                self.alive()
                break
        else:
            raise SystemExit(f"no way to {x, y} on level {level}")
        self.idle(); self.frames(5)

    def comes(self, level, *pit):
        """Over a stairway, or down a pit: its floor drops under one's feet, and a step about at the bottom leads on."""
        here = self.w(0x8282)
        for k in range(150):
            if self.w(0x8282) == level:
                break
            self.frames(2); self.alive()
            if pit and k % 10 == 9:
                self.go(*(q + self.r.choice((-.25, 0, .25)) for q in pit), here, 40, .2)
        self.idle(); self.must("level", self.w(0x8282), level)


def castle(t):
    door = Level(1).doors[19, 53]
    for what in [x[3] for x in t.things() if 17 < x[0] < 21 and 46 < x[1] < 50 and 0x20 <= x[3] < 0x2F and not x[4]]:
        t.grab(what)
    t.to(1, 19, 52)
    t.grab(PACK)
    for what in [x[3] for x in t.things() if x[:2] == (18, 52) and x[3] < 0x40 and not x[4]]:       # not the same for every character
        t.grab(what)
    t.wear()
    t.go(19, 52, 1)
    t.press(SWITCH, (18, 52), .38, lambda: kind(t, door) != 0x145)
    t.unlocked[1] = {(19, 53)}
    t.open()
    t.must("the pack open", bool(t.inside()), True)
    t.arm()
    t.say(142, "By all means"); t.must("the meeting", t.quest(109), 1)
    t.say(132); t.must("the key to the sewers", any(i in KEYS and n == 28 for i, n in t.inside()), True)
    t.to(1, 16, 53); t.key(28, 1, (15, 53), (16, 53)); t.to(1, 14, 53); t.comes(3)


def gate(t):
    t.to(3, 16, 54); t.must("act", t.clock(1), 1)
    gate = Level(3).doors[45, 56]
    t.to(3, 43, 55)
    t.press(WRITING, (43, 55), .3, lambda: not t.word(BUTTON) & 0x4000, LOOK, (44, 55))        # who looks at the wall there finds a hidden button
    t.press(BUTTON, (44, 55), .38, lambda: kind(t, gate) != 0x146)
    t.unlocked[3] = {(45, 56)}
    t.frames(60)
    for x, y in (42.2, 54.9), (44, 55.65), (45, 55.8), (46, 56):        # along the wall: beside the gate the floor sinks
        t.go(x, y, 3, 60, .35 if x < 45 else .45)
    if t.w(0x8282) != 3:
        raise Killed


def pit(t):
    t.to(3, 57, 56); t.comes(4, 57, 56)
    if t.at()[0] < 50:
        raise Killed


def water(t):
    t.to(4, 44, 32); t.comes(5)


def gem(t):
    t.to(5, 28, 40); t.comes(9); t.must("act", t.clock(1), 2)


def beginning(t):
    """Step by step, saved before each that one begins in good health, and restored when killed."""
    steps, k, saved = (castle, gate, pit, water, gem), 0, None
    while k < len(steps):
        if k and (t.health() > 20 or not saved):
            t.save(); saved = k, dict(t.unlocked)
        t.deep = t.w(0x8282)
        try:
            steps[k](t); k += 1
        except (Killed, Out) as e:
            t.deaths += 1
            t.log("killed on level", t.deep, t.pc.events.value)
            if not saved or t.deaths > 8:
                raise SystemExit("killed too often")
            t.busy = False
            if isinstance(e, Out):
                t.onward()
            t.restore()
            k, t.unlocked = saved[0], dict(saved[1])
            t.last = t.health()
            t.log("restored on level", t.w(0x8282), "at", t.at(), "health", t.last)


def main():
    seed, more = int(sys.argv[1]), sys.argv[2:]
    if "falcon" in more:
        import hatari
        import live
        hatari.config(*((2, 1) if "sound" in more else (0, 0)))
        pc = live.Falcon(f"afoot{seed}", sound="sound" in more, memory=4 if "small" in more else 14)
        pc.newgame(SEARCH)
        t = live.led(Afoot)(pc, seed)
    else:
        pc = Lock(f"afoot{seed}")
        if "sound" in more:
            sound(pc)
        newgame(pc, skill=SEARCH)
        t = Afoot(pc, seed)
    name = pcrun.OUT / f"play/{'falcon-' if 'falcon' in more else ''}afoot{seed}"
    try:
        t.idle(); t.frames(5); t.low = t.health()
        beginning(t)
        t.log("in the first other world, health", t.health(), "at least", t.low, "after", f"{pc.ms() / 1000:.0f} s of play,", pc.events.value, "events")
    except (Over, Stopped) as e:
        t.log("over", e)
    finally:
        pc.png(f"{name}.png")
        if "falcon" in more:
            t.log(f"{pc.views} views, {pc.torn} packets from the DSP torn")
            pc.close()
        else:
            store(pc, name)
            pc.unread()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main()
