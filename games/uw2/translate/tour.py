"""Visit the levels of UW2 with the translation beside the reference: talk to who lives there,
set off its triggers, use things, cast every spell, sleep, save and restore, die.

    python translate/tour.py SEED PLACE... [sound]      build/pc/play/tSEED-PLACE.{png,cov,jumps}

A PLACE is a level's number, `spells`, `scenes`, `items`, `pack`, `map`, `options`, `death`, `story`, `later`,
`ending` or `talks0` to `talks3`.  Random play (play.py) seldom comes to these.  Here both sides are
taken there: their memory is changed and functions of the game are called, the same on both.  Stops at the first difference.  Target artefact: no DOS counterpart.
"""
import random
import struct
import sys
from pathlib import Path

import pcrun
from image import LOAD
from lock import DG, ENTER, ESC, SPACE, Lock, Over, Stopped, create, newgame
from pcrun import SP, SS
from play import LETTERS, LOOP, Player, sound, store

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "work"))
from ark import Ark  # noqa: E402

GAMELOOP = 0x2B54, 0x12     # where its return address leads when the main loop called it: nothing is under way
TALK = 0x7BE50              # what "Talk" does with the object under the mouse
CAST = 0x9CEC9              # spell_effect_dispatch(kind, number, target, caster)
TRIGGERS = 0x87210          # fire_triggers_in_tile(x, y), whatever they wait for
FIRE = 0xA169B              # fire_obj_trigger(actor, object, trigger, event or -1)
USE = 0x35FA8               # what "Use" does: (who, object, 1 = in the pack)
HOLD = 0x8F514              # what "Get" does with what it took off the floor: into the player's hand
MAKE = 0x33C2F              # obj_create(kind, 1 = moves) -> far pointer
SLEEP = 0x9BC2A             # sleep_begin(on what)
MENU = 0x994EC              # menu_choose
EVENT = 0x8A008             # scd_event(record)
SPELLS = 0x66880 - 0x2E00 + LOAD * 16
ARK = Ark(Path(__file__).resolve().parent.parent / "work/extracted/D3/DATA/LEV.ARK")
CELLS = [(x, y) for y in (87, 105) for x in (248, 267, 285, 304)]           # the pack
TABLE = [(x, y) for y in (27, 44, 61) for x in (80, 103, 129, 152)]         # what each side offers


def open_tiles(level):
    """[(x, y)] where the level's floor is open and flat: elsewhere who arrives dies."""
    t = struct.unpack_from("<4096I", ARK.record(level - 1)[0])
    return [(k & 63, k >> 6) for k in range(4096) if t[k] & 15 == 1]


class Tour(Player):
    commands = "srmfdh"                     # quitting would end the tour

    def __init__(self, pc, seed):
        super().__init__(pc, seed)
        self.deaths = 0
        self.trade = False

    def w(self, off):
        return self.pc.w(DG, off)

    def idle(self):
        """To the main loop, where another function may be called: the overlay manager finds only
        return addresses with a frame below them, so the caller must not be an overlay.  A
        conversation or a question on the way is answered; after death there is a new character."""
        pc, menus = self.pc, self.pc.cnt[MENU]
        for k in range(1000):
            self.frames(1)
            if pc.lib.pc_at() == LOOP and not pc.calling:
                sp, ss = pc.R.r[SP] & 0xFFFF, pc.R.s[SS]
                if pc.w(ss, sp) == GAMELOOP[1] and pc.w(ss, sp + 2) == GAMELOOP[0]:
                    return
            if self.w(0x5D56) == 0xFFFF and pc.cnt[MENU] != menus:
                create(pc)
                menus = pc.cnt[MENU]
                self.deaths += 1
            else:
                self.answer(k)
        raise SystemExit(f"no way back to the main loop, mode {self.w(0x5D56)}, after {pc.events.value} events")

    def ask(self, at, *words):
        """Call a function from the main loop and answer what it asks."""
        pc = self.pc
        self.idle()
        pc.begin(at, *words)
        for k in range(1000):
            if not pc.calling:
                return
            self.answer(k)
        raise SystemExit(f"{at:x} {words} does not come back, mode {self.w(0x5D56)}, after {pc.events.value} events")

    def answer(self, k=0):
        """k = how many before this one: a conversation that does not end gets the last answer offered."""
        r = self.r
        if self.w(0x5D56) == 2 and self.w(0x46FA) > 0x7A0:              # 0x74EDF gives a conversation's stack 0x800 words
            raise Stopped("a conversation that calls itself for each question has filled its stack")
        if self.trade and self.w(0x5D56) == 2 and r.random() < .35:     # goods to and fro between pack and table
            self.drag(*r.choice(CELLS + TABLE), *r.choice(CELLS + TABLE), r.choice((1, 2, 2)))
            return
        c = r.random()
        if k > 100 and k % 3:
            for q in "54321":
                self.hold(LETTERS[q], 1)
        elif c < .5:
            self.hold(LETTERS[r.choice("1234512312")], 1)
        elif c < .7:
            self.hold(r.choice((ENTER, LETTERS["1"])), 1)
        elif c < .85:                       # an answer, or barter: what is offered and by whom
            self.click(r.randrange(20, 300), r.randrange(10, 195), r.choice((1, 2)))
        elif c < .9:
            for q in r.choice(("name", "bye", "avatar", "guardian", "12")):
                self.hold(LETTERS[q], 1)
            self.hold(ENTER, 2)
        else:
            self.hold(ESC, 2)

    def teleport(self, level, x, y):
        pc = self.pc
        self.idle()
        pc.poke(0x5DF6, x); pc.poke(0x5DF8, y); pc.poke(0x5DFA, level)
        pc.poke(0x5D9C, self.w(0x5D9C) | 8)          # its handler: 0x88FF0
        pc.go(3000)

    def alive(self):
        """Strong and well again."""
        pc, p = self.pc, self.w(0x827A)
        o, s = self.w(0x827E), self.w(0x8280)
        pc.poke(o + 8, 200, 1, s)
        pc.poke(p + 0x37, 60, 1); pc.poke(p + 0x38, 60, 1); pc.poke(p + 0x3D, 16, 1); pc.poke(p + 0x39, 200, 1)
        pc.poke(p + 0x60, pc.b(DG, p + 0x60) & ~0x1E, 1)

    def people(self):
        """[(object's address, who)] of the level's creatures."""
        o, s = self.w(0x827E) - 27, self.w(0x8280)
        r = []
        for k in range(2, 256):
            a = o + 27 * k
            i = self.pc.w(s, a) & 0x1FF
            if 0x40 <= i < 0x80 and self.pc.b(s, a + 8) and self.pc.w(s, a + 0x16):
                r.append((a, s, self.pc.b(s, a + 0x1A), self.pc.w(s, a + 0x16) >> 10, self.pc.w(s, a + 0x16) >> 4 & 63))
        return r

    def me(self):
        return self.w(0x827E), self.w(0x8280)

    def object(self, k):
        """Far pointer to object k: 27 bytes for the first 256, 8 for the others."""
        return (self.w(0x2578) + 27 * k, self.w(0x257A)) if k < 256 else (self.w(0x25A6) + 8 * (k - 256), self.w(0x25A8))

    def things(self):
        """[(x, y, far pointer, kind, how deep in something else)] of all there is."""
        pc, r, seen = self.pc, [], set()

        def chain(k, x, y, deep=0):
            while k and k not in seen:
                seen.add(k)
                a, s = self.object(k)
                w = [pc.w(s, a + 2 * j) for j in range(4)]
                r.append((x, y, (a, s), w[0] & 0x1FF, deep))
                if k >= 256 and not w[0] & 0x8000:      # not a number of them, but what is inside
                    chain(w[3] >> 6, x, y, deep + 1)
                k = w[2] >> 6
        g, s = self.w(0x188C), self.w(0x188E)
        for t in range(4096):
            chain(pc.w(s, g + 4 * t + 2) >> 6, t & 63, t >> 6)
        return r

    def talk(self, who):
        pc = self.pc
        self.idle()
        a, s = who[:2]
        if pc.w(s, a) & 0x1C0 != 0x40:
            return False
        pc.poke(a + 0xD, pc.w(s, a + 0xD) | 0xC000, 2, s)       # a friend
        self.ask(TALK, a, s)
        return True

    def cast(self, kind, number):
        self.idle()
        self.alive()
        self.ask(CAST, kind, number, *self.me(), *self.me())
        self.target()

    def sleep(self):
        """On the floor, a bed, a bedroll, or passing out, which waits for ever while something worn keeps the player flying."""
        fly = self.pc.b(DG, self.w(0x827A) + 0x306) & 5
        self.ask(SLEEP, self.r.choice((0, 1, 2) if fly else (0, 1, 2, -2)))

    def target(self):
        self.frames(1)
        if self.w(0x24F6):                  # it asks for a target
            self.click(self.r.randrange(60, 190), self.r.randrange(30, 120), 2)
        self.frames(3)

    def play(self, n):
        end = self.pc.events.value + n
        while self.pc.events.value < end:
            self.step()
            self.alive()


def visit(t, level, log):
    pc, r = t.pc, t.r
    free = open_tiles(level)

    def there():
        for k in range(5):
            if t.w(0x8282) == level:
                return True
            t.alive()
            t.teleport(level, *r.choice(free))
            t.idle()
        return False
    log("level", t.w(0x8282) if there() else "not", "wanted", level)
    who = t.people()
    named = [x for x in who if x[2]]
    r.shuffle(named)
    things = t.things()
    log(len(who), "creatures,", len(named), "with a name,", len(things), "things")
    for x in named[:6]:
        there(); t.teleport(level, x[3], x[4])
        ok = t.talk(x)
        log("talked to", x[2], ok, pc.events.value)
        t.play(50000)
    for k in range(8):
        there(); t.teleport(level, *(r.choice(who)[3:5] if who and k & 1 else r.choice(free)))
        t.play(150000)
    log("played", pc.events.value)
    fire = sorted({x[:2] for x in things if x[3] >> 6 == 6})
    r.shuffle(fire)
    for x in fire[:25]:
        there(); t.alive()
        t.ask(TRIGGERS, *x)
        t.frames(3)
    log(len(fire), "places with triggers", pc.events.value)
    r.shuffle(things)
    n = 0
    for x in things:
        if there() and n < 25 and not x[4] and pc.w(x[2][1], x[2][0]) & 0x1FF == x[3] and x[3] >> 6 != 1:
            n += 1
            t.alive()
            # Whoever calls USE has noted the thing's tile here.  Without it what a barrel holds goes to the
            # list of another tile, and leaving the level looks for it for ever.
            pc.poke(0x24E8, x[0]); pc.poke(0x24EA, x[1])
            t.ask(*((FIRE, 0, 0, 0, 0, *x[2], -1) if x[3] >> 5 == 13 else (USE, *t.me(), *x[2], 0)))
            t.target()
    log("used", n, pc.events.value)


def items(t, log):
    """Use one of every kind of thing, as if it lay on the ground and as if from the pack."""
    kinds = [k for k in range(0x80, 0x180)]
    for k in kinds:
        for pack in 0, 1:
            t.idle()
            t.alive()
            a = t.pc.call(MAKE, k, 0)
            s = t.pc.dx.value
            if s:
                t.ask(USE, *t.me(), a, s, pack)
                t.target()
        log(f"used {k:x}", t.pc.events.value)


def pack(t, log):
    """Carry things of all kinds, wear and combine them, open bags, drop and use what is there, trade."""
    pc, r = t.pc, t.r
    body = [(248, 22), (248, 42), (304, 22), (304, 42), (277, 15), (277, 35), (277, 50), (277, 66), (257, 60), (297, 60)]

    def place():
        k = r.random()
        return r.choice(CELLS) if k < .6 else r.choice(body) if k < .9 else (r.randrange(20, 225), r.randrange(60, 130))
    for n in range(50):
        t.idle(); t.alive()
        kind = n * 4 % 0x140 + r.randrange(4)
        if kind >> 6 != 1 and not t.w(0x6AFC) | t.w(0x6AFE):
            a = pc.call(MAKE, kind, 0)
            s = pc.dx.value
            if s:
                pc.poke(a + 4, pc.w(s, a + 4) & ~63 | r.randrange(64), 2, s)        # how worn it is
                t.ask(HOLD, a, s)
                t.frames(1)
                t.click(*r.choice(CELLS + body), r.choice((1, 2)))
        for k in range(6):
            c = r.random()
            if c < .3:                                              # fight, use, get, look
                t.click(*r.choice(((253, 178), (278, 178), (308, 178), (278, 193))), 1)
            elif c < .7:
                t.click(*place(), r.choice((1, 2, 2)))
            elif c < .95:
                t.drag(*place(), *place(), r.choice((1, 2, 2)))
            else:                                                   # an answer to "how many?"
                t.hold(LETTERS[r.choice("123")], 1); t.hold(ENTER, 1)
        if n % 12 == 11:
            level = r.choice((1, 2, 3, 5, 9, 12, 25, 41, 43, 49, 50, 52, 65, 69))
            t.idle(); t.teleport(level, *r.choice(open_tiles(level))); t.idle()
            who = [x for x in t.people() if x[2]]
            for x in r.sample(who, min(2, len(who))):
                t.teleport(level, x[3], x[4])
                t.talk(x)
            t.idle()
            t.sleep()
            log("pack", n, "level", level, pc.events.value)


def talks(t, log, part):
    """A quarter of the 102 conversations, each held twice by whoever is near, in another state of the story and with goods
    to trade.  The creature's byte 0x1A says which conversation is its own (0x7BECF)."""
    pc, r = t.pc, t.r
    b = (ARK.path.parent.parent.parent / "D4/DATA/CNV.ARK").read_bytes()
    own = [k for k, at in enumerate(struct.unpack_from("<320I", b, 2)) if at][part::4]
    t.trade = True
    for n, number in enumerate(own * 2):
        t.idle(); t.alive()
        if n % 5 == 0:
            level = r.choice((1, 2, 3, 5, 9, 12, 25, 41, 43, 49, 50, 65, 69))
            t.teleport(level, *r.choice(open_tiles(level))); t.idle()
        story = t.w(0x827A) + 0x66                  # get_quest, 0x77722: 128 bits, four in each long, and 16 bytes
        some = r.choice((0, .1, .3, .6, .9))
        for k in range(32):
            pc.poke(story + 4 * k, sum((r.random() < some) << j for j in range(4)), 1)
        for k in range(0x80, 0x8F):                 # not 0x8F, a cutscene to be played: 3 would end the game
            pc.poke(story + k, r.choice((0, 0, 1, 2, 3)), 1)
        if not t.w(0x6AFC) | t.w(0x6AFE):
            a = pc.call(MAKE, r.choice((0xA0, 0xA1, 0xA2, 0xA6, 0xB0, 0xE0, 0x10, 0x20, 0x90, 0xC0, 0x120)) + r.randrange(8), 0)
            t.ask(HOLD, a, pc.dx.value); t.frames(1); t.click(*r.choice(CELLS), 2)
        t.idle()
        who = [x for x in t.people() if pc.w(x[1], x[0] + 0xB) & 15 != 15]
        if not who:
            continue
        x = r.choice(who)
        t.teleport(t.w(0x8282), x[3], x[4]); t.idle()
        pc.poke(x[0] + 0x1A, number, 1, x[1])
        log("conversation", number, t.talk(x), pc.events.value)


def story(t, log):
    """Carry out every event of SCD.ARK, what the world does as time goes by and the player gets on: 16 bytes, of which
    byte 2 is the level (above 0xF5 any in one of the worlds, 0xFF everywhere) and 4 the kind.  They wait for a clock of
    the story in turn; here all go through 0x8A008, one after another."""
    pc, r = t.pc, t.r
    ark = Ark(ARK.path.parent.parent.parent / "D1/DATA/SCD.ARK")
    there = 0x0C                                # in the copyright text at the head of DGROUP, which nobody reads
    for k in range(16):
        b = ark.record(k)[0]
        for j in range(b[0]):
            e = bytearray(b[0x144 + 16 * j:][:16])
            e[3] = 0                            # else it is struck off the list, where this one is not
            level = max(1, e[2]) if e[2] < 80 else r.choice((1, 9, 17, 25)) if e[2] == 0xFF else (e[2] - 0xF6) * 8 + r.choice((1, 2))
            if not ARK.record(level - 1)[0]:    # a world with one level only
                level -= 1
            t.idle(); t.alive()
            if t.w(0x8282) != level or r.random() < .1:
                t.teleport(level, *r.choice(open_tiles(level))); t.idle()
            for q in range(16):
                pc.poke(there + q, e[q], 1)
            t.ask(EVENT, there, DG)
            t.play(20000)
            if j % 8 == 7 or j == b[0] - 1:
                log("events", k, j, "kind", e[4], "level", t.w(0x8282), pc.events.value)


MOVES = (2, 0xFE)           # the kinds of event that put somebody elsewhere


def postponed(folder, r):
    """Have SCD.ARK's events of that kind fail and be put off: byte 12 says by how many hours, and is 0 in the whole file as
    it was sold.  So play never comes to the functions that do it, 0x9AD56 to 0x9AB6C."""
    path = folder / "C/DATA/SCD.ARK"
    d = bytearray(path.read_bytes())
    for k in range(16):
        o = struct.unpack_from("<I", d, 6 + 4 * k)[0]
        for e in range(o + 0x144, o + 0x144 + 16 * d[o], 16):
            if d[e + 4] in MOVES:
                free = open_tiles(d[e + 2])
                rock = [(x, y) for x in range(4, 60) for y in range(4, 60) if not any((x + a, y + b) in free for a in (-1, 0, 1) for b in (-1, 0, 1))]
                d[e + 5:e + 7] = bytes(r.choice(rock)); d[e + 10] = 1; d[e + 12] = r.choice((1, 1, 2, 5))
    path.write_bytes(d)


def later(t, log):
    """Turn the story's clocks on, level by level, with events that come too early for their place (postponed())."""
    pc, r = t.pc, t.r
    for n, level in enumerate([1] * 30 + [14, 41] * 3):
        t.idle(); t.alive()
        if t.w(0x8282) != level:
            t.teleport(level, *r.choice(open_tiles(level))); t.idle()
        clocks = t.w(0x827A) + 0x36D
        for c in range(16):
            pc.poke(clocks + c, (pc.mem[DG * 16 + clocks + c] + r.choice((1, 1, 2))) % (0x48 if c == 0 else 0x100), 1)
        pc.call(0x9AA96, 1, limit=30000)
        t.idle(); t.play(3000)
    log("events put off", pc.cnt[0x9AD56], "and set again", pc.cnt[0x9AB6C], pc.events.value)


def ending(t, log):
    """The game is won: the last cutscene, the page of the player's deeds, the credits, and out."""
    pc = t.pc
    t.idle(); t.alive()
    pc.poke(t.w(0x827A) + 0xF5, 3, 1)
    pc.begin(0x9C224)
    for k in range(4000):
        if not pc.calling or t.w(0x5D56) == 0xFFFF:
            break
        pc.go(60000)
        if k % 100 == 99:
            pc.png(pcrun.OUT / f"play/ending{k // 100}.png")
            t.hold(SPACE, 1)
    log("the ending", "back" if not pc.calling else "goes on", "mode", t.w(0x5D56), pc.events.value)
    t.idle()


def chart(t, log):
    """The map: open it on several levels, write and erase notes, turn its pages, look at the other worlds, close it."""
    pc, r = t.pc, t.r
    for n, level in enumerate((1, 2, 9, 17, 25, 33, 41, 49, 57, 65)):
        t.alive(); t.teleport(level, *r.choice(open_tiles(level))); t.play(40000); t.idle()
        for k in range(20):                         # put away what is in the hand
            if not t.w(0x6AFC) | t.w(0x6AFE):
                break
            t.click(*r.choice(((248, 87), (267, 87), (285, 87), (304, 87), (120, 110))), 2); t.idle()
        else:
            log("map", n, "the hand stays full"); continue
        a = pc.call(MAKE, 0x13A, 0)                 # the map; it opens from the pack only
        s = pc.dx.value
        t.ask(HOLD, a, s); t.frames(2)              # nowhere at all, it would make leaving the level fail (D014)
        t.click(r.choice((248, 267, 285, 304)), 105, 2); t.idle()
        t.ask(USE, *t.me(), a, s, 1)
        for k in range(24):
            if t.w(0x5D56) != 1:
                break
            c = r.random()
            if c < .35:                             # a note, or with the eraser one less
                t.click(r.randrange(15, 230), r.randrange(15, 185), 1)
                for q in r.choice(("hello", "x", "over there", "")):
                    t.hold(LETTERS.get(q, 0x39), 1)
                t.hold(r.choice((ENTER, ENTER, ESC, 0x0E)), 1)
            elif c < .5:
                t.click(278, 120, 1)                # eraser
            elif c < .75:
                t.click(*r.choice(((300, 20), (300, 185))), 1)      # a level up, down
            else:
                t.click(r.randrange(255, 305), r.randrange(60, 110), 1)     # the worlds' gem
            t.frames(3)
        shown = pc.cnt[0x73233]
        for k in range(9):
            if t.w(0x5D56) == 1:
                t.hold(ESC, 1)
                t.click(280, 152, 1); t.frames(4)
        log("map", n, "level", level, "drawn", shown, "closed" if t.w(0x5D56) != 1 else "still open", pc.events.value)


def options(t, log):
    """The panel of options: save, restore, detail, music, sound; sleep in between."""
    for k in range(6):
        for row in 1, 3, 4, 5, 2:           # save, music, sound, detail, restore
            t.idle(); t.frames(2)
            t.click(308, 193, 1); t.frames(2)
            t.click(278, 16 * row, 1, 3); t.frames(2)
            t.click(278, 16 * t.r.randrange(2, 7), 1, 3); t.frames(2)
            if row == 1:
                for c in "game":
                    t.hold(LETTERS[c], 1)
                t.hold(ENTER); t.frames(5)
            elif row > 2:
                t.click(278, 16 * t.r.randrange(2, 7), 1, 3); t.frames(2)
                t.click(278, 80 if row < 5 else 112, 1, 3)
            log("option", row, pc_calls(t), t.pc.events.value)
        t.play(100000)
        t.sleep()
        log("slept", t.pc.events.value)


def pc_calls(t):
    return "saved", t.pc.cnt[0x99E24], "restored", t.pc.cnt[0x99D5B]


def death(t, log):
    """Die of this and that, and begin again."""
    pc = t.pc
    for k, level in enumerate((1, 2, 9, 17, 42, 65)):
        t.alive()
        t.teleport(level, *t.r.choice(open_tiles(level))); t.idle()
        n = t.deaths
        for j in range(12):
            o, s = t.me()
            pc.poke(o + 8, 0 if k & 1 else 1, 1, s)
            t.idle()
            for i in range(4):
                t.step()
            if t.deaths != n:
                break
        log("level", level, "died", t.deaths, pc.events.value)


def spells(t, log):
    """The 69 of the program's table (0x2700:0, four bytes each), and what enchanted things do."""
    pc = t.pc
    table = [(pc.mem[SPELLS + 4 * k] >> 3, pc.mem[SPELLS + 4 * k + 3]) for k in range(69)]
    for kind, number in table + [(k, n) for k in (12, 13) for n in range(16)]:
        t.cast(kind, number)
        log("spell", kind, number, pc.events.value)


def scenes(t, log):
    """Kind 14 plays a cutscene; number 2 is the end of the game, minutes long."""
    pc = t.pc
    for number in (*range(8), 9, 10, *range(24, 33), 0o403):
        t.idle(); t.alive()
        pc.begin(CAST, 14, number, *t.me(), *t.me())
        for k in range(2000):
            if not pc.calling:
                break
            pc.go(100000)
            if number & 1:
                t.hold(ESC, 2)
        log("scene", number, "back" if not pc.calling else "does not come back", pc.events.value)
        if pc.calling:
            return


def main():
    seed, levels = int(sys.argv[1]), [x for x in sys.argv[2:] if x != "sound"]
    name = f"{seed}-{levels[0]}" + "s" * ("sound" in sys.argv)
    pc = Lock(f"tour{name}")
    if "sound" in sys.argv:
        sound(pc)
    out = pcrun.OUT / "play" / f"t{name}"
    out.parent.mkdir(exist_ok=True)

    def log(*a):
        print(*a, flush=True)
    if "later" in levels:
        postponed(pcrun.OUT / f"tour{name}", random.Random(seed))
    newgame(pc)
    t = Tour(pc, seed)
    try:
        for x in levels:
            if x[:5] == "talks":
                talks(t, log, int(x[5:]))
            elif x in ("spells", "scenes", "items", "pack", "map", "options", "death", "story", "later", "ending"):
                globals()["chart" if x == "map" else x](t, log)
            else:
                visit(t, int(x), log)
            pc.png(f"{out}-{x}.png")
        log(f"agree for {pc.events.value} events, {pc.ms() / 1000:.0f} s of play, {t.deaths} deaths")
    except Over:
        log(f"agree to the end of the program, {pc.events.value} events")
    except Stopped as e:
        log(f"agree for {pc.events.value} events, to where the original fails: {e}")
    finally:
        pc.png(f"{out}.png")
        store(pc, out)
        pc.unread()


if __name__ == "__main__":
    main()
