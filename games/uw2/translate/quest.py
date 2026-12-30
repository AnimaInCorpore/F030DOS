"""Play the main quest of UW2 in its order, from the meeting to the ending, in one session with the translation beside the reference.

    python translate/quest.py SEED [sound]                  build/pc/play/questSEED.{png,cov,jumps}
    python translate/quest.py SEED falcon [sound] [small]   on the Falcon in Hatari, with 14 MB or 4, see live.py

Every talk, door, trap, trigger, spell and scene that moves the story on is the game's own, and each step is checked in the
game's own quest flags and clocks.  Set by hand is what stands for a player's time and skill: one is carried to where a step takes
place instead of walking there; health is filled up; a fight is one blow of the game's damage function, but for the Listener's,
who must be struck with the dagger, and so is weakened and held at the height of the eyes; and "Get", "use" and "cast" are called
as the mouse would have them called.

Target artefact: no DOS counterpart.
"""
import math
import sys

import pcrun
from lock import DG, ENTER, ESC, SPACE, Lock, Over, Stopped, newgame
from play import LETTERS, sound, store
from route import Walker
from tour import ARK, CAST, CELLS, SLEEP, TALK, USE

import strings_decode

TAKE = 0x28ABE                                  # "Get", when the mouse has found something
DAMAGE = 0x28092                                # to whom, by whom, where (for what lies about), how much, of what kind
FULL = 0x90                                     # how far one reaches
OURS = [(x, y) for y in (21, 39, 57) for x in (132, 153)]      # the player's half of the table when goods change hands
QUESTIONS, ASKED = (0x7C86A, 0x7CA49), 0x7CF6E  # babl_menu and babl_fmenu: answers to choose from; babl_ask: a text to type
TEXTS = strings_decode.Strings((ARK.path.parent.parent.parent / "D1/DATA/STRINGS.PAK").read_bytes())


class Story(Walker):
    def answer(self, k=0):
        """No random keys: wait; then go on with what is said or shown; only then as the tour does."""
        if k < 12:
            self.frames(2)
        elif k < 200:
            self.hold(SPACE if k % 3 or self.w(0x5D56) == 2 else ESC, 1)
        else:
            super().answer(k)

    def quest(self, n):
        """As get_quest, 0x77722, and the traps' 0xA1B9E see it: 128 bits, four in each long, and 16 bytes."""
        p = self.w(0x827A)
        return self.pc.b(DG, p + 0xE6 + n - 128) if n > 127 else self.pc.b(DG, p + 0x66 + n // 4 * 4) >> n % 4 & 1

    def clock(self, n):
        return self.pc.b(DG, self.w(0x827A) + 0x36D + n)

    def alive_here(self):
        """The numbers of the level's creatures, as 0x9E286 goes through them."""
        o, s = self.w(0x2586), self.w(0x2588)
        return {self.pc.b(s, k) for k in range(o, self.w(0x257C))}

    def who(self, who):
        """The one on this level whose conversation has that number (0x1A)."""
        here = self.alive_here()
        return next((x for x in self.people() if x[2] == who and (x[0] - self.w(0x2578)) // 27 in here), None)

    def slots(self):
        """What is worn and carried: 11 to 18 are the pack."""
        return [self.w(0x6A88 + 2 * k) >> 6 for k in range(19)]

    def kind(self, k):
        a, s = self.object(k)
        return self.pc.w(s, a) & 0x1FF

    def has(self, kind):
        """In which cell of the pack one of that kind lies."""
        return next((k - 11 for k, i in enumerate(self.slots()) if k > 10 and i and self.kind(i) == kind), None)

    def hand(self):
        return self.w(0x6AFC) | self.w(0x6AFE)

    def stow(self):
        """What is in the hand into an empty cell of the pack."""
        for again in range(8):
            if not self.hand():
                return
            self.idle()
            free = [k for k, i in enumerate(self.slots()[11:]) if not i]
            if not free:
                raise SystemExit("the pack is full")
            self.click(*CELLS[free[again % len(free)]], 2); self.idle()
        raise SystemExit("the hand stays full")

    def lying(self, kind):
        """[(x, y, far pointer, kind, 0)] of what lies about, the nearest first."""
        return sorted((x for x in self.things() if x[3] == kind and not x[4]), key=lambda x: self.off(x[0] + .5, x[1] + .5)[0])

    def take(self, kind):
        """The nearest of that kind that lies about: go there, and "Get" with what the mouse would have set."""
        pc = self.pc
        self.idle()
        r = self.lying(kind)
        if not r:
            raise SystemExit(f"there is no {kind:x} on level {self.w(0x8282)}")
        x, y, (a, s), *_ = r[0]
        self.teleport(self.w(0x8282), x, y); self.idle()
        tile = self.w(0x2F5E) + 4 * (64 * y + x)
        for at, v in ((0x24E8, x), (0x24EA, y), (0x24E4, tile), (0x24E6, self.w(0x2F60)), (0x24EC, a), (0x24EE, s), (0x24F2, tile + 2), (0x24F4, self.w(0x2F60)), (0x386, FULL), (0x390, 1)):
            pc.poke(at, v)
        self.ask(TAKE)
        self.stow()
        self.must(f"{kind:x} from {x}, {y} in the pack", self.has(kind) is not None, True)

    def kill(self, who):
        """With one blow, or two for who gives in at the first; then until the body has fallen."""
        self.idle()
        x = self.who(who)
        if not x:
            raise SystemExit(f"nobody is {who} on level {self.w(0x8282)}")
        self.alive()
        self.teleport(self.w(0x8282), x[3], x[4]); self.idle()
        a, s = self.who(who)[:2]
        dead = lambda: (a - self.w(0x2578)) // 27 not in self.alive_here()
        for k in range(400):
            if k % 40 == 0 and k < 200 and not dead():
                self.idle(); self.ask(DAMAGE, a, s, *self.me(), 0, 0, 255, 4)
            self.frames(5); self.alive()
            if dead():
                break
        self.idle()
        self.log("killed" if dead() else "struck", who, "clock", self.clock(1), "events", self.pc.events.value)

    def wield(self, kind):
        """From the pack into the right hand."""
        c = self.has(kind)
        self.drag(*CELLS[c], 248, 42, 2)
        self.stow()                             # what was there before
        i = self.slots()[7]
        self.must(f"{kind:x} at hand", i and self.kind(i), kind)

    def stand(self, who):
        """Before somebody, as near as a blow reaches, and turned to where they are now."""
        for k in range(4):
            x = self.who(who)
            if not x:
                return None
            w = self.pc.w(x[1], x[0] + 2)
            u, v = x[3] + ((w >> 13) + .5) / 8, x[4] + ((w >> 10 & 7) + .5) / 8
            self.face(u, v, 16)                 # on the Falcon one pass turns by more than 10
            d = self.off(u, v)[0]
            if .3 < d < .7:
                break
            self.hold(LETTERS["w" if d > .5 else "x"], 2)
        return x

    def fight(self, who):
        """Go up to somebody whom something has already weakened, and strike with what is at hand until they are off the level's list."""
        self.idle()
        level, blows = self.w(0x8282), 0
        self.click(253, 178, 2)                 # "Fight"
        for k in range(150):
            self.alive()
            x = self.who(who)
            if not x:
                break
            self.pc.poke(x[0] + 8, 1, 1, x[1])
            if k % 3 == 0 and k or self.off(x[3] + .5, x[4] + .5)[0] > 2.5:
                self.teleport(level, *x[3:5]); self.idle()
            self.stand(who)
            self.mouse(120, 85, 2); self.frames(8)      # draws back
            x = self.stand(who)                 # who has moved on meanwhile
            if x:
                (a, s), (o, h) = x[:2], self.me()
                self.pc.poke(a + 2, self.pc.w(s, a + 2) & ~127 | (self.pc.w(h, o + 2) & 127) + 8, 2, s)      # who flies comes down
            self.mouse(120, 85, 0); self.frames(6); blows += 1
        self.click(253, 178, 2); self.idle()
        self.log("fought", who, "with", blows, "blows, clock", self.clock(1), "events", self.pc.events.value)

    def use_on(self, kind, u, v):
        """Use what is in the pack; the game asks on what; what stands at (u, v) is clicked, higher or lower until that is done with."""
        for y in 104, 125, 115, 96, 85:
            a, s = self.object(self.slots()[11 + self.has(kind)])
            self.pc.begin(USE, *self.me(), a, s, 1); self.frames(2)
            if self.w(0x24F6) != 2:
                raise SystemExit(f"{kind:x} asks for nothing to be used on, {self.w(0x24F6)}")
            self.click(round(120 + 104 * math.tan(max(-40, min(40, self.off(u, v)[1])) * math.pi / 128)), y, 2); self.frames(3)
            if self.w(0x24F6):
                self.hold(ESC, 2)
            self.idle()
            yield

    def merge(self, kind):
        """Use a small gem on the great one."""
        n = self.clock(2)
        self.teleport(5, 29, 40); self.idle(); self.face(28.5, 40.5); self.idle()
        for _ in self.use_on(kind, 28.5, 40.5):
            if self.clock(2) == n + 1:
                break
        self.must("the gems that merged", self.clock(2), n + 1)

    def show(self, kind, n=0):
        """From the pack onto the player's half of the table."""
        c = self.has(kind)
        if c is None:
            raise SystemExit(f"no {kind:x} to show")
        self.drag(*CELLS[c], *OURS[n], 2)

    def address(self, who):
        """Go up to somebody and have the talk begin."""
        self.teleport(self.w(0x8282), *self.who(who)[3:5]); self.idle()
        a, s = self.who(who)[:2]
        if self.pc.w(s, a) & 0x1C0 != 0x40:
            raise SystemExit(f"{who} is nobody to talk to")
        self.pc.begin(TALK, a, s)

    def talking(self):
        return self.pc.calling

    def say(self, who, *want, never=(), typed=(), goods=()):
        """Talk to somebody and answer: with what is wanted as soon as it is offered, else with what was not said yet,
        and in the end with the last answer, which mostly is the farewell."""
        pc = self.pc
        x = self.who(who)
        if not x:
            raise SystemExit(f"nobody is {who} on level {self.w(0x8282)}")
        texts, said, want, typed, n = TEXTS.block(0xE00 + who), set(), list(want), list(typed), 0
        asked = lambda: (sum(pc.cnt[q] for q in QUESTIONS), pc.cnt[ASKED])
        was = asked()
        self.address(who)
        for k in range(1500):
            if not self.talking():
                break
            if self.quest(143) == 3:        # the last answer of all
                self.log("talked to", who, "for the last time, events", pc.events.value)
                return
            now = asked()
            if now[1] != was[1]:
                self.frames(4)
                q = typed.pop(0) if typed else "nothing"
                self.log("      types", q)
                for c in q:
                    self.hold(LETTERS[c], 1)
                self.hold(ENTER, 2)
                was = now
            elif now[0] != was[0] and self.w(0x4916) > 1:
                self.frames(2)
                offered = [self.w(0x4902 + 2 * j) for j in range(1, self.w(0x4916))]
                t = [texts[q] if q < len(texts) else "?" for q in offered]
                pick, w = next(((j, w) for w in want for j, q in enumerate(t) if w in q), (None, None))
                if w is not None:
                    want.remove(w)
                else:
                    free = [j for j, q in enumerate(t) if not any(w in q for w in never)] or [len(t) - 1]
                    pick = next((j for j in free if offered[j] not in said), free[-1])
                    if want:
                        self.log("      among", [q[:60] for q in t])
                said.add(offered[pick])
                for place, (when, g) in enumerate(goods):
                    if when in t[pick] and self.has(g) is not None:
                        self.show(g, place)
                n += 1
                self.log("      answers", repr(t[pick][:90]), "of", len(t))
                self.hold(LETTERS[str(pick + 1)], 1)
                was = now
            else:
                self.frames(1)
                if k % 4 == 3:
                    self.hold(SPACE, 1)
        else:
            raise SystemExit(f"{who} talks for ever")
        self.idle()
        self.stow()                         # what they gave is in the hand
        self.log("talked to", who, "clock", self.clock(1), self.clock(2), self.clock(3), "events", pc.events.value)
        if want:
            self.log("   never offered:", want)

    def castle(self, who, *want, **k):
        """Talk to one of Lord British's people on the first level."""
        self.teleport(1, 30, 49); self.idle()
        self.say(who, *want, **k)

    def treat(self, kind):
        """Nystul makes a small gem fit to be used on the great one."""
        self.castle(130, "I have a gem for thee", "Perhaps this is what", "Certainly", "I shall", goods=[("Certainly", kind)])
        a, s = self.object(self.slots()[11 + self.has(kind)])
        self.must(f"{kind:x} treated", self.pc.w(s, a + 6) & 63 != 0, True)

    def drop(self, kind, level, x, y, u, v):
        """Out of the pack and in front of who stands at (x, y) and looks to (u, v), or thrown a little farther where there is no room for it."""
        for k in range(24):
            if k % 6 == 0:
                self.teleport(level, x, y); self.idle(); self.face(u, v); self.idle(); self.alive()
            if not self.hand():
                self.drag(*CELLS[self.has(kind)], 120, 120, 2); self.idle()
            else:
                self.click((110, 60, 180)[k // 6 % 3], 125 - 15 * (k % 6), 2); self.idle()
            if not self.hand() and self.has(kind) is None:
                break
        self.frames(20); self.alive(); self.idle()
        self.must(f"{kind:x} out of the pack", self.has(kind) is None and not self.hand(), True)

    def until(self, what, got, wanted, sleep=True):
        """Wait, and sleep now and then, until something has come about."""
        for k in range(40):
            if got() == wanted:
                break
            self.idle(); self.alive()
            self.ask(SLEEP, 1) if sleep and k % 4 == 3 else self.frames(60)
        self.idle()
        self.must(what, got(), wanted)

    def must(self, what, got, wanted):
        if got != wanted:
            raise SystemExit(f"{what} is {got} instead of {wanted}, after {self.pc.events.value} events")
        self.log(what, "is", got)


def castle(t):
    """The castle under the dome, and the way through the sewers."""
    t.say(142, "By all means")
    t.must("the meeting", t.quest(109), 1)
    for who in 139, 130, 136, 137, 138, 140, 141, 131, 143:
        t.say(who)
    t.teleport(3, 16, 52); t.idle(); t.go(16, 54, 3, 300); t.idle()
    t.must("act", t.clock(1), 1)


def tower(t):
    """The great gem, the Prison Tower, its gem from a goblin, and the way out."""
    for again in range(5):                      # whoever does not meet its open face is thrown back
        if t.w(0x8282) == 5 or not again:
            t.teleport(5, 28, 43); t.idle(); t.go(28, 40, 5, 400); t.idle()
    t.must("level", t.w(0x8282), 9)
    t.must("act", t.clock(1), 2)
    t.teleport(14, 34, 33); t.idle(); t.kill(3); t.take(0x118)
    t.teleport(14, 28, 34); t.idle(); t.go(28, 36, 14, 300); t.idle()
    t.must("act", t.clock(1), 3)
    t.treat(0x118); t.merge(0x118)
    t.castle(136)
    t.must("act", t.clock(1), 4)


def keep(t):
    """Killorn Keep: Mystell, Altara, her dagger, and the Listener in the sewers."""
    t.teleport(16, 27, 33); t.idle(); t.say(6)
    t.teleport(17, 35, 49); t.idle()
    t.say(41, "What wouldst thou like to say", "more of thy philosophy", "What are the rest of the virtues", "I prefer drunkenness", "Indeed, but I cannot tarry")
    t.say(42, "Where art thou from", "a traveler like yourself")
    t.must("the Guardian's virtues, a country to be from", (t.quest(9), t.quest(8)), (1, 1))
    t.teleport(17, 23, 52); t.idle()
    t.say(44, "Aye", "@GS8.", "Javra", "Mashan", "Silence", "What topics", "I shall do it")
    t.teleport(17, 19, 52); t.idle()
    t.say(45, "I am a foe", "Hello, I am", "I am the Avatar", "Wilt thou help", "What happened", "I would like to help", "@SS1", never=("Goodbye", "I must go"))
    t.log(t.slots(), [hex(t.kind(i)) for i in t.slots() if i])
    t.must("the dagger given", t.has(0x0A) is not None, True)
    t.wield(0x0A)
    t.teleport(4, 49, 7); t.idle(); t.fight(145)
    t.must("the Listener dead", t.quest(11), 1)


def murder(t):
    """What happens in the castle meanwhile comes by itself, some time after the sixth act has begun."""
    t.until("act", lambda: t.clock(1), 7)
    t.castle(136)
    t.must("act", t.clock(1), 8)


def gems(t):
    """Of ice, of the Scintillus Academy, of Talorus."""
    for k, (level, x, y, kind) in enumerate(((26, 28, 7, 0x11A), (48, 37, 30, 0x11C), (34, 30, 34, 0x11B))):
        t.teleport(level, x, y); t.idle(); t.take(kind)
        t.treat(kind); t.merge(kind)
        t.must("act", t.clock(1), 9 + k)


def search(t):
    """Miranda has the servants' rooms searched; Nelson, and what Patterson does when he is found out."""
    t.castle(136)
    t.must("act", t.clock(1), 12)
    t.castle(139); t.castle(140)


def traitor(t):
    """Patterson turns on whoever finds him out."""
    t.teleport(1, 31, 37); t.idle(); t.kill(140)
    t.must("act", t.clock(1), 13)


def more_gems(t):
    """From the Pits, off a guard; from Killorn Keep, the Tomb of Praecor Loth, the Void."""
    t.teleport(57, 4, 52); t.idle(); t.kill(99)
    for k, (level, x, y, kind) in enumerate(((57, 3, 52, 0x11E), (18, 56, 52, 0x119), (49, 23, 41, 0x11D), (69, 32, 28, 0x11F))):
        t.teleport(level, x, y); t.idle(); t.take(kind)
        t.treat(kind); t.merge(kind)
        t.must("gems", t.clock(2), 5 + k)


def staff(t):
    """Altara makes a staff out of a pearl, an egg and a rod; it cuts the eight worlds off from the Guardian."""
    t.teleport(17, 19, 52); t.idle()
    t.say(45, "@SS1", "What may I do", "I will obtain")
    for level, x, y, kind in (4, 51, 51, 0x113), (33, 31, 60, 0x117):
        t.teleport(level, x, y); t.idle(); t.take(kind)
    t.teleport(17, 19, 52); t.idle()
    t.say(45, "@SS1", "Here they are", "Yes, it is", "What must I do", "I shall do this", goods=[("Here they are", k) for k in (0xA8, 0x113, 0x117)])
    t.must("the staff", t.has(0x112) is not None, True)
    for n, (level, x, y) in enumerate(((16, 30, 33), (18, 28, 30), (26, 19, 49), (33, 58, 4), (48, 37, 31), (49, 23, 41), (57, 31, 61), (69, 32, 28))):
        t.teleport(level, x, y); t.idle()
        for k in range(40):                     # "You are not yet ready to cast another spell"
            a, s = t.object(t.slots()[11 + t.has(0x112)])
            t.ask(USE, *t.me(), a, s, 1); t.idle(); t.alive(); t.frames(60)
            if t.quest(128) == (2 << n) - 1:
                break
        t.must("lines cut", t.quest(128), (2 << n) - 1)
    t.must("all lines cut", t.quest(14), 1)


def pits(t):
    """The Pits of Carnage: what Zoranthus the mage knows."""
    t.teleport(58, 54, 3); t.idle(); t.say(96)
    t.must("Zoranthus: act", t.clock(1), 5)


def tomb(t):
    """The Tomb of Praecor Loth: its lord, and the horn that breaks blackrock."""
    t.teleport(52, 30, 31); t.idle(); t.say(31)
    t.teleport(52, 30, 6); t.idle(); t.say(32)
    t.must("Loth's tale", t.quest(107), 1)
    t.log(t.slots(), [hex(t.kind(i)) for i in t.slots() if i])


def daemon(t):
    """An air daemon carried in one's own body: mud with basilisk oil, lava, Iron Flesh; and set free at the sigil in the Void."""
    t.teleport(65, 60, 57); t.idle(); t.take(0xAA)
    t.teleport(58, 54, 3); t.idle()
    t.say(96, "May I have thy djinn-bottle", "Aye, here it is", "Yes, here", "I thank thee. May we", goods=[("Aye, here it is", 0xAA), ("Yes, here", 0xAA)])
    t.must("the bottle", t.has(0x116) is not None, True)
    t.teleport(59, 53, 41); t.idle(); t.take(0xE6)
    t.drop(0xE6, 26, 60, 16, 58.5, 16.5)
    t.must("oil in the mud", t.clock(3), 2)
    t.go(58, 15, 26, 300); t.idle()
    t.must("covered with mud", t.clock(3), 3)
    t.teleport(57, 20, 18)
    t.until("baked in lava", lambda: t.clock(3), 4, sleep=False)
    t.teleport(57, 20, 22); t.idle()
    t.ask(CAST, 2, 5, *t.me(), *t.me())
    t.must("Iron Flesh", t.clock(3), 5)
    for x, y in (22, 53), (21, 54), (23, 53), (20, 52), (22, 55), (21, 52):
        t.drop(0x116, 69, x, y, 21.9, 52.9)
        bottle = t.lying(0x116)[0]
        t.log("the bottle lies at", bottle[:2])
        if bottle[0] in (21, 22) and bottle[1] in (52, 53):
            break
        t.take(0x116)
    t.ask(DAMAGE, *bottle[2], *t.me(), *bottle[:2], 255, 4); t.idle()
    t.must("the daemon free", t.clock(3), 6)
    t.must("act", t.clock(1), 14)


def book(t):
    """Mors Gotha's spell book from the Keep, which is going down; Nystul reads it and asks where and when it was cast."""
    t.teleport(17, 21, 43); t.idle(); t.alive()
    t.log("in the Keep", t.at(), [x[2] for x in t.people() if x[2]])
    t.take(0x138)
    t.castle(130, "Of course", "Aye, here it is", "Other", "Other", "Where are they", goods=[("Aye, here it is", 0x138)], typed=("throne", "4"))
    t.must("the book read", t.quest(120), 1)
    t.must("act", t.clock(1), 16)
    t.must("the way out known", t.quest(110), 1)


def ritual(t):
    """Mors Gotha and her soldiers come through the gem; then the horn is blown."""
    t.teleport(1, 31, 49); t.idle()
    t.log("in the castle", t.at(), [x[2] for x in t.people() if x[2]])
    t.kill(47)
    t.must("Mors Gotha beaten", t.quest(64), 1)
    t.castle(130, "Aye, Nystul")
    t.must("the ritual", t.quest(143), 3)
    for k in range(4000):
        if t.w(0x5D56) == 0xFFFF:
            break
        pc = t.pc
        pc.go(60000)
        if k % 50 == 0:
            pc.png(f"{t.out}-end{k // 50:02d}.png")
        if k % 100 == 99:
            t.hold(SPACE, 1)
    t.must("the menu after the credits: mode", t.w(0x5D56), 0xFFFF)


def story(t):
    """The clocks: 1 counts the acts, 2 the gems that Nystul has treated and that were used on the great one."""
    t.idle(); t.frames(5)
    for part in castle, tower, pits, keep, murder, gems, search, traitor, more_gems, staff, tomb, daemon, book, ritual:
        t.log(f"-- {part.__name__}")
        part(t)
        t.pc.png(f"{t.out}-{part.__name__}.png")


def falcon(seed):
    """The same on the Falcon in Hatari, where nothing is compared: does it go all the way?"""
    import hatari
    import live
    loud = "sound" in sys.argv
    hatari.config(*((2, 1) if loud else (0, 0)))
    pc = live.Falcon(f"quest{seed}", sound=loud, memory=4 if "small" in sys.argv else 14)
    try:
        pc.newgame()
        t = live.led(Story)(pc, seed)
        t.out = pcrun.OUT / f"play/falcon{seed}"
        story(t)
        t.log(f"the end, after {pc.ms() / 1000:.0f} s of play")
    finally:
        t.log(f"{pc.views} views, {pc.torn} packets from the DSP torn")
        pc.png(pcrun.OUT / f"play/falcon{seed}.png")
        pc.close()


def main():
    seed = int(sys.argv[1])
    if "falcon" in sys.argv:
        return falcon(seed)
    pc = Lock(f"quest{seed}")
    if "sound" in sys.argv:
        sound(pc)
    newgame(pc)
    t = Story(pc, seed)
    t.out = out = pcrun.OUT / f"play/quest{seed}"
    try:
        story(t)
        t.log(f"agree for {pc.events.value} events, {pc.ms() / 1000:.0f} s of play")
    except Over:
        t.log(f"agree to the end of the program, {pc.events.value} events")
    except Stopped as e:
        t.log(f"agree for {pc.events.value} events, to where the original fails: {e}")
    finally:
        pc.png(f"{out}.png")
        store(pc, out)
        pc.unread()


if __name__ == "__main__":
    main()
