"""Ways through the game, for the reference PC (pcrun.PC) and for the lockstep test (lock.Lock) alike.

Each is played with wait, press and tap; `shot` keeps a picture.  Places are pixels of the 640x480 screen.
Target artefact: no DOS counterpart.
"""
import random

END, FIRST = (609, 430), (609, 118)         # the lowest and the uppermost button


def menu(p):
    """Credits and title to the main menu."""
    p.wait(6000)
    for _ in range(3):
        p.press(" ", 0x39, 3000)
    p.wait(2000)


def poland(p):
    """analysis/scenario-route.md: the Poland scenario to its map."""
    menu(p)
    p.tap(609, 143, 4000)           # S: play a scenario
    p.tap(147, 245, 2000)           # Poland
    p.tap(147, 453, 4000)           # start it
    p.press(" ", 0x39, 6000)
    p.press(" ", 0x39, 7000)


def button(p):
    """What the lowest button shows."""
    s = p.screen()
    return b"".join(s[640 * y + 594:640 * y + 626] for y in range(422, 440))


def endturn(p, ms=8000):
    """End the turn, wait until the map's END is back; whatever is told meanwhile goes with the space bar."""
    if hasattr(p, "turn"):          # on the Falcon: hatari.py
        return p.turn(ms)
    if not hasattr(p, "end"):
        p.mouse(300, 200)           # the pointer is not to be in the picture
        p.wait(200)
        p.end = button(p)
    p.tap(*END, 1500)
    p.tap(*FIRST, ms)
    for _ in range(20):
        if button(p) == p.end:
            break
        p.press(" ", 0x39, 2500)


def turn(p, shot):
    poland(p)
    shot("map")
    p.tap(230, 300)                 # infantry: choose it, move it
    p.tap(275, 275, 4000)
    shot("moved")
    p.tap(*END)                     # out of its menu
    endturn(p)
    shot("turn2")


def fight(p, shot):
    """Three turns with everything pushed eastwards; then the enemy is in reach."""
    poland(p)
    for t in range(3):
        for x, y, u, v in ((95, 322, 185, 300), (95, 372, 185, 350), (140, 395, 230, 395), (230, 200, 320, 200), (230, 300, 320, 250), (230, 350, 320, 350)):
            p.tap(x, y, 900)
            p.tap(u, v, 2500)
            p.tap(*END, 900)
        shot(f"turn{t + 1}")
        endturn(p, 12000)
        p.press(" ", 0x39, 4000)
    shot("after")


def scenario(p, col, row, both=False):
    """One of the 38 on the list: four columns, the first begins two rows lower."""
    menu(p)
    p.tap(609, 143, 4000)
    if both:
        p.tap(520, 93, 1000)        # the Axis to the computer, too
    p.tap((148, 307, 465, 623)[col], 195 + 25 * row, 2000)
    p.tap(147, 453, 4000)
    p.press(" ", 0x39, 6000)
    p.press(" ", 0x39, 7000)


def demo(col, row, seconds=120):
    """The computer against itself."""
    def go(p, shot):
        scenario(p, col, row, True)
        for k in range(4):
            shot(k)
            for _ in range(seconds // 20):
                p.wait(4300)
                p.press(" ", 0x39, 700)
        shot(4)
    return go


def campaign(p):
    menu(p)
    p.tap(*FIRST, 4000)
    p.tap(*FIRST, 6000)             # 1939
    p.press(" ", 0x39, 6000)
    p.press(" ", 0x39, 7000)
    p.press(" ", 0x39, 7000)


def monkey(seed, taps=150, start=poland):
    """Somebody who clicks everywhere."""
    def go(p, shot):
        r = random.Random(seed)
        start(p)
        for k in range(taps):
            q = r.random()
            if q < 0.55:
                p.tap(r.randrange(25, 570), r.randrange(25, 440), r.choice((400, 700, 1500)), 1 if r.random() < 0.85 else 2)
            elif q < 0.93:
                p.tap(609, r.choice((118, 143, 168, 193, 218, 243, 268, 293, 318, 343, 368, 393, 430, 430)), r.choice((400, 700, 1500)))
            else:
                p.press(*r.choice(((" ", 0x39), ("\r", 0x1C), ("\x1b", 0x01), ("y", 0x15), ("n", 0x31), ("m", 0x32), ("e", 0x12), ("1", 0x02))), ms=700)
            if k % (taps // 5) == taps // 5 - 1:
                shot(k + 1)
    return go


def files(p, name):
    """The map's options menu, its last button: save, load, new game, quit."""
    p.tap(*FIRST, 2000)
    p.tap(*END, 2000)
    p.tap(609, {"save": 118, "load": 143}[name], 3000)


def saves(p, shot):
    """Save, move somebody, load, go on, save elsewhere, quit to the menu and load that."""
    poland(p)
    files(p, "save")
    p.tap(609, 118, 2500)
    shot("name")
    for c, k in zip("ONE", (0x18, 0x31, 0x12)):
        p.press(c, k, 400)
    p.press("\r", 0x1C, 1500)       # two fields: a name and a line
    p.press("\r", 0x1C, 4000)
    shot("saved")
    p.tap(230, 300)
    p.tap(275, 275, 4000)
    p.tap(*END)
    endturn(p)
    files(p, "load")
    shot("load")
    p.tap(609, 118, 8000)
    p.press(" ", 0x39, 6000)
    shot("loaded")
    p.tap(230, 200)
    p.tap(275, 175, 4000)
    p.tap(*END)
    files(p, "save")
    p.tap(609, 193, 2500)
    p.press("\r", 0x1C, 1500)
    p.press("\r", 0x1C, 4000)
    files(p, "load")
    p.tap(609, 193, 8000)
    p.press(" ", 0x39, 6000)
    endturn(p)
    shot("end")


KIND = lambda k: (50, 102 + 30 * k)             # the shop: ten kinds, what there is of them (the first in 280, 385), what carries it
ITEM = [(x, y) for y in (42, 102, 162, 222) for x in (175, 280, 385)][1:]
BUY, OUT = (50, 427), (50, 457)


def shop(seed, col=0, row=2, rounds=5):
    """Somebody who buys in the shop, places it, and refits what is there."""
    def go(p, shot):
        r = random.Random(seed)
        scenario(p, col, row)
        for k in range(rounds):
            p.tap(609, 318, 3000)                       # $
            for j in range(3):
                p.tap(*KIND(r.randrange(10)), 1500)
                p.tap(*r.choice(ITEM[:5]), 900)
            if j != 1:
                p.tap(*KIND(k), 1500)
                p.tap(*ITEM[k % 2], 900)
                p.tap(280, 338, 900)
            if k < 2:
                shot(f"shop{k}")
            p.tap(*BUY, 2500)
            for x, y in ((52, 393), (52, 345), (100, 420), (160, 320)):     # one of these takes it
                p.tap(x, y, 900)
            for _ in range(8):
                p.tap(r.randrange(25, 570), r.randrange(25, 440), 700)
            if k < 2:
                shot(f"placed{k}")
            p.tap(*OUT, 1500)
            p.press("\x1b", 0x01, 700)
            for _ in range(3):                          # units one after the other, and what can be done with them
                p.tap(609, 368, 1500)
                p.tap(609, r.randrange(118, 420, 25), 1500)
                p.tap(*r.choice(ITEM[:4]), 900)
                p.tap(*BUY, 1500)
                p.tap(*OUT, 1500)
                p.tap(*END, 900)
            if k == 2:
                endturn(p, 10000)
                p.press(" ", 0x39, 4000)
        shot("end")
    return go


def refit(p, shot):
    """Every button of the unit's menu, with several units."""
    poland(p)
    for u in range(4):
        for y in range(118, 420, 25):
            p.tap((95, 95, 95, 140)[u], (322, 372, 245, 395)[u], 900)
            p.tap(609, y, 1800)
            if u == 1:
                shot(y)
            p.tap(*ITEM[1], 900)
            p.tap(*BUY, 1200)
            p.tap(*OUT, 1200)
            p.press("\x1b", 0x01, 500)
            p.tap(*END, 900)
            p.tap(609, 143, 900)            # no, not the turn's end


def custom(p, shot):
    """The settings of one's own, before the game and in it."""
    r = random.Random(5)
    menu(p)
    p.tap(609, 143, 4000)
    p.tap(148, 157, 2000)
    for k in range(40):
        p.tap(r.randrange(215, 440), r.randrange(95, 160), 500)
    shot("set")
    p.tap(420, 151, 1500)
    p.tap(147, 245, 2000)
    p.tap(147, 453, 4000)
    p.press(" ", 0x39, 6000)
    p.press(" ", 0x39, 7000)
    for k in range(3):
        p.tap(*FIRST, 2000)
        p.tap(609, 143, 1500)
        p.tap(609, 193, 1500)
        shot(k)
        for _ in range(10):
            p.tap(609, r.randrange(118, 440, 25), 700)
        p.tap(*END, 1000)
    endturn(p)


def through(p, shot):
    """The campaign's first scenario, given away: ten turns without a move, what comes of it, and the next."""
    campaign(p)
    for t in range(9):
        endturn(p, 7000)
    p.tap(*END, 1500)
    p.tap(*FIRST, 20000)
    shot("lost")
    p.tap(609, 143, 6000)           # done; go on with the campaign
    p.tap(609, 143, 8000)
    for k in range(4):
        shot(k)
        p.press(" ", 0x39, 7000)
    p.tap(300, 200, 3000)
    endturn(p)
    shot("after")


DEMOS = {"poland": (0, 2), "norway": (0, 4), "france": (0, 6), "sealion": (0, 7), "alamein": (1, 0), "dday": (1, 6), "crete": (2, 3), "barbarossa": (2, 4), "stalingrad": (2, 9), "berlin": (3, 6)}
ROUTES = {"turn": turn, "fight": fight, **{f"monkey{k}": monkey(k) for k in range(1, 7)}, **{f"menu{k}": monkey(100 + k, start=menu) for k in range(1, 4)},
          **{k: demo(*v) for k, v in DEMOS.items()}, **{f"campaign{k}": monkey(200 + k, start=campaign) for k in range(1, 4)},
          "saves": saves, "custom": custom, "through": through, "refit": refit, **{f"shop{k}": shop(300 + k, *c) for k, c in enumerate(((0, 2), (0, 2), (0, 3), (2, 1)), 1)}, "busy1": monkey(401, 200, lambda p: scenario(p, 2, 4)), "busy2": monkey(402, 200, lambda p: scenario(p, 1, 6))}
