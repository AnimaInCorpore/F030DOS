"""Every state of the game in the lockstep: rooms, talks, films, the launch, the flight, its playback, every mission.

    python translate/states.py                          the players below, several at once
    python translate/states.py PLAYER [0|1] [state ...] one of them (PLAYERS); 1 = the flights in 640 x 480
    python translate/states.py missions [seconds] [ticks]   every mission of the game, flown at random
    python translate/states.py left [how many]          the functions that no run in build/pc has met yet

ROUNDS=150 in the environment: so many clicks in each room of the player `rooms` instead of 25.

What storm.py meets by chance only.  A player goes the normal way as far as it matters (a pilot, a tour of duty, a
recorded flight), then [0xD2F48], the number that a click on a door stores (0x9F15C), sends it on.  In each state there are
clicks and keys at random.  Pictures: build/pc/states_PLAYER.png.  Target artefact: no DOS counterpart.
"""
import concurrent.futures
import ctypes as C
import os
import pickle
import random
import re
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path

import build
import lock
from pcrun import CODED, GAME, OUT, SHIFT
from play import ENTER, LETTERS, SPACE
from storm import Storm

ME = Path(__file__).resolve()
NEXT, CAMERA = 0xD2F48, 0x2E
BATTLE = 0xFB3F6                                # 390 and the Secret Order's scenes are the battle's; a pilot without one has -1
FILMS = (6, 10, 20, 25, 30, 31, 32, 40, 50, 60, 61, 70, 71, 72, 120, 130, 170, 210, 231, 240, *range(250, 264), 270, *range(280, 286), 390, *range(400, 412),
         420, 500, 510, 520, 530, 531, 540, 550, 560, *range(570, 574), 580, 581, 590, 591, *range(600, 604), 610, *range(620, 624), 700, 710, 720, 730, 740)      # 0xD0C02
ROUNDS = int(os.environ.get("ROUNDS", "25"))
ROOMS = (8, 80, 90, 91, 100, 101, 110, 121, 122, 123, 131, 133, 134, 140, 150, 160, 179, 180, 181, 182, 183, 190, 192, 275)


class Tour(Storm):
    def calls(self, f):
        return (C.c_uint64 * CODED).in_dll(self.lib, "calls_of")[f + SHIFT]

    def answer(self, *keys):
        """For a DOS call that waits for a key: down and up again, as soon as one does."""
        q = (C.c_int * 16).in_dll(self.lib, "answer")
        codes = [c for k in keys for c in (k, k | 0x80)]
        q[:len(codes)] = codes
        C.c_int.in_dll(self.lib, "answers").value = len(codes)

    def send(self, state):
        """Out of this room and into `state`."""
        self.both(NEXT, state)
        for _ in range(100):
            self.step(3000)
            if self.state == state:
                return True
            if self.state != self.was and self.state > 0:           # another one between, a film for example
                self.was = self.state
                self.both(NEXT, state)
        print(f"  {state} not reached, {self.state}", flush=True)
        return False

    def visit(self, state, R, rounds, pictures=3, back=False):
        """Clicks and keys in a state; `back`: into it again if one of them leads out."""
        self.was = self.state
        if not self.send(state):
            return
        n = self.events.value
        for k in range(rounds):
            self.step(R.randrange(20000, 80000))
            if self.state != state:
                if back and self.state == 290:                         # a film from its room: its desk, and out of it
                    desk(self, R, 8, "")
                self.was = self.state
                if not back or 0 < self.state < 5 or not self.send(state):
                    break
            if k in (1, rounds // 2, rounds - 1)[:pictures]:
                self.shot()
            r = R.random()
            if r < .75:
                self.click(R.randrange(320), R.randrange(200), R.randrange(5000, 60000))
            elif r < .9:
                self.tap(R.choice((ENTER, SPACE, 0x48, 0x50, 0x4B, 0x4D)), 5000, 5000)
        print(f"  {state}: {self.events.value - n} events, then {self.state}", flush=True)


def films(G, R, todo):
    G.to_menu("bob")
    while todo:
        G.both(BATTLE, R.randrange(1, 8))
        G.visit(todo.pop(0), R, 12, 2)


def rooms(G, R, todo):
    G.to_menu("ann")
    while todo:
        G.both(BATTLE, R.randrange(1, 8))
        G.visit(todo.pop(0), R, ROUNDS, back=ROUNDS > 25)
        if 0 < G.state < 5:
            flown(G, R, False, 1)


def flown(G, R, camera, length=6):
    """A flight, with the camera on in between; then out of it (Q) and on until a room comes."""
    while not (0 < G.state < 5):
        G.step(20000)
    G.step(400000)
    for k in range(length):
        if camera and k in (1, length - 1):
            G.tap(CAMERA, 20000, 5000)
        G.shot()
        G.flight(R)
        if not 0 < G.state < 5:
            print("  the flight ends by itself", flush=True)
            break
    else:
        G.tap(LETTERS["q"], 200000)
        G.shot()
        n = G.calls(0x47CF4)
        G.answer(LETTERS["y"])                  # 0x55F7A: see the film now?
        for _ in range(20):
            G.tap(SPACE, 60000)
            if G.calls(0x47CF4) > n or not 0 < G.state < 5:
                break
        G.answer()
        if G.calls(0x47CF4) > n:
            G.step(100000)
            desk(G, R)
        elif camera:
            print("  no desk", flush=True)
    G.until_state(*ROOMS, key=SPACE, wait=100000)
    G.step(300000)
    G.shot()
    print(f"  after the flight: {G.state}", flush=True)


DESK = [LETTERS[c] for c in "rpaftcdmvizo"] + [0x48, 0x50, 0x4B, 0x4D, 0x1A, 0x1B, 0x33, 0x34, 0x0C, 0x0D, *range(0x3B, 0x45), 2, 3, 4, 5]


def desk(G, R, rounds=60, name="film"):
    """The recorder's desk (0x47CF4) after a flight or in state 290: buttons and keys at random, the film saved, Exit."""
    n, left = G.events.value, G.calls(0x55A60)
    for k in range(rounds):
        r = R.random()
        if r < .3:
            G.tap(LETTERS["p"], R.randrange(50000, 300000), 5000)
        elif r < .75:
            G.tap(R.choice(DESK), R.randrange(5000, 60000), 5000)
        else:                                   # the mouse: a move, a button
            for _ in range(R.randrange(1, 5)):
                G.lib.pc_event(G.R.count, 2, R.randrange(-90, 90), R.randrange(-60, 60), 0)
                G.step(4000)
            G.buttons(R.choice((1, 1, 2)))
            G.step(R.randrange(4000, 40000))
            G.buttons(0)
        G.step(R.randrange(5000, 40000))
        if k % 8 == 1:
            G.shot()
        if not 0 < G.state < 5 and G.state != 290:
            break
    else:
        if name:
            G.tap(LETTERS["s"], 100000)
            G.shot()
            G.answer(LETTERS["y"])              # over one of the same name?
            G.word(name)
            G.tap(ENTER, 200000)
        G.answer(LETTERS["y"], LETTERS["y"])
        for _ in range(8):
            G.tap(LETTERS["e"], 200000)
            G.shot()
            if not 0 < G.state < 5 and G.state != 290:
                break
    print(f"  the desk: {G.events.value - n} events, state {G.state}", flush=True)


def playback(G, R):
    """The film room: the film that has been saved, then the desk; then 290 as the debriefing asks for it."""
    G.was = G.state
    G.send(140)
    G.step(300000)
    G.shot()
    n = G.calls(0x47CF4)
    for x, y in ((160, 60), (160, 70), (160, 80), (160, 100), (160, 120), (160, 175), (100, 175), (220, 175)):
        if G.state != 140:
            break
        G.click(x, y, 100000)
        G.shot()
    if G.state != 290:
        G.was = G.state
        G.send(290)
    G.step(200000)
    if G.calls(0x47CF4) > n:
        desk(G, R, 30, "")
    print(f"  playback: {G.calls(0x47CF4) - n} times at the desk, state {G.state}", flush=True)


def camera(G, R, todo):
    """A mission of the combat chamber with the camera on, the debriefing, the film room, the playback."""
    G.to_menu("kim")
    G.visit(131, R, 1)
    G.send(133)
    G.step(500000)
    G.click(240, 184, 100000)
    G.until_state(3, wait=50000)
    flown(G, R, True)
    G.visit(140, R, 10)
    playback(G, R)
    G.visit(140, R, 120, back=True)             # a film is there now: everything that can be done with it


def people(G, R, todo):
    """The registration: pilots deleted and kept, the list's pages; places as in work/dos_capture.py."""
    PAGE_BACK, PAGE_ON, ERASE, YES, NO = (80, 193), (122, 193), (170, 194), (98, 110), (220, 110)
    G.until_state(100, 101, key=ENTER, wait=30000)
    G.step(300000)
    for k, name in enumerate(("eva", "tom", "ida", "max", "lea", "jan", "uwe", "ada", "ole", "kai", "pia", "udo")):
        G.word(name)                            # more pilots than a page of the list holds
        G.tap(ENTER, 200000)
        G.until_state(110, wait=100000)
        G.was = G.state
        G.send(101)
        G.step(200000)
        for _ in range(12):
            G.tap(0x0E, 3000, 3000)             # its name goes from the line
    for k in range(30):
        G.click(100, 99 + 7 * R.randrange(11), 60000)
        G.shot()
        G.click(*R.choice((ERASE, ERASE, ERASE, PAGE_BACK, PAGE_ON)), 60000)
        if k % 3 == 0:
            G.tap(R.choice((ENTER, SPACE, LETTERS["y"], LETTERS["n"])), 20000)
        G.click(*R.choice((YES, YES, NO)), 60000)
        if G.state not in (100, 101):
            G.was = G.state
            G.send(101)
            G.step(200000)
    todo.clear()


def duty(G, R, todo):
    """A tour of duty: the desk, a battle, the briefing, the map, the talks, the launch, the flight, the debriefing."""
    G.to_menu("zoe")
    if todo[0] == 160:
        G.click(105, 77, 200000)                # to the officer of the tours, and through his door
        G.until_state(160)
        G.step(300000)
        G.click(300, 100, 100000)
        G.until_state(180, key=SPACE)
        for s in (180, 181, 182, 183):
            G.visit(s, R, 40)
        G.visit(275, R, 1)
        for _ in range(20):
            if G.state != 275:
                break
            G.click(40, 164, 100000)            # LAUNCH
        G.until_state(2, 3, 4, wait=100000)
        flown(G, R, True, 3)
        todo[0] = 190
    G.shot()
    if G.state != 190:
        G.visit(190, R, 40, 3)
    for s in (182, 183, 190):
        G.visit(s, R, 40)
    todo.clear()


def missions(seconds="25", ticks="150"):
    """Each mission flown at random: many orders of the other ships are in a few missions only."""
    names = sorted(f.stem.lower() for f in (GAME / "TIECD/MISSION").glob("*.TIE"))
    bad = several([("mission", m, seconds, ticks) for m in names], ("event", " ref", " tra", " way", "stopped", "Error", *names))
    print(f"{len(names)} missions, {bad} stopped")
    return bad


def several(jobs, lines):
    """This program once for each job, several at once; of their output what begins with one of `lines`."""
    def run(job):
        r = subprocess.run([sys.executable, str(ME), *job], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        print("\n".join(x[:300] for x in r.stdout.splitlines() if x.startswith(lines)), flush=True)
        return r.returncode != 0
    lock.built()                                # before the players, who would all start to make it
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("JOBS", max(1, min(10, (os.cpu_count() or 4) - 4))))) as pool:
        return sum(list(pool.map(run, jobs)))


def left(count="20"):
    """What no run has met: the functions, their size, who calls them."""
    d = build.translated()
    run = set()
    for f in OUT.glob("*.calls"):
        run |= set(pickle.load(open(f, "rb")))
    size, callers, at = defaultdict(int), defaultdict(set), None
    for x in d["text"]:
        if m := re.match(r"F_([0-9a-f]{5,6}):", x):
            at = int(m[1], 16)
        elif m := re.match(r"\t;[0-9a-f]{5,6} (.*)", x):
            size[at] += 1
            for y in re.findall(r"0x([0-9a-f]{5,6})\b", m[1]):
                callers[int(y, 16)].add(at)
    todo = sorted((a for a in d["funcs"] if a not in run), key=lambda a: -size[a])
    n = len(d["funcs"])
    print(f"{n - len(todo)} of {n} functions have run; {sum(size[a] for a in todo)} of {sum(size.values())} instructions are in the others")
    for a in todo[:int(count)]:
        print(f"  {a:x}: {size[a]} instructions, called in", *(f"{x:x}{'' if x in run else ' (not run)'}" for x in sorted(callers[a] - {a})[:6]))
    return 0


def mission(name, seconds, ticks):
    R, t, code = random.Random(name), time.time(), 0
    G = Storm(f"mission_{name}", ticks=int(ticks), big=False, args=rf"/trebla /320 mission\{name}")
    G.quiet = True
    try:
        G.fly()
        while time.time() - t < float(seconds) and 0 <= G.state < 100:
            G.flight(R)
    except lock.Ended:
        pass
    except SystemExit as e:
        code = 1
        print("stopped:", e)
    n = (C.c_uint64 * CODED).in_dll(G.lib, "calls_of")
    pickle.dump({a: n[a + SHIFT] for a in G.label if n[a + SHIFT]}, open(OUT / f"mission_{name}.calls", "wb"))
    print(f"{name}: {G.events.value} events, {G.ticks} ticks")
    return code


PLAYERS = {"rooms": (rooms, ROOMS), "duty": (duty, (160,)), "camera": (camera, (0,)), "people": (people, (0,)), **{f"films{k}": (films, FILMS[k::5]) for k in range(5)}}


def one(name, big="0", *todo):
    R = random.Random(name + big + str(todo))
    who, all_ = PLAYERS[name]
    todo, code, t = [int(x) for x in todo] or list(all_), 0, time.time()
    G = Tour(f"states_{name}{big}_{len(todo)}", ticks=400, big=big == "1", args="/trebla /320")
    G.quiet, G.was = True, 0
    try:
        who(G, R, todo)
    except lock.Ended:
        print("the player has left the game")
    except SystemExit as e:
        code = 1
        print("stopped:", e, "; called from", *(f"{v - SHIFT:x}" for v in (int.from_bytes(bytes(G.mem[G.R.r[4] + 4 * k:G.R.r[4] + 4 * k + 4]), "little") for k in range(24)) if 0x10000 < v - SHIFT < 0xBB000))
    n = (C.c_uint64 * CODED).in_dll(G.lib, "calls_of")
    f = OUT / f"states_{name}{big}.calls"
    calls = pickle.load(open(f, "rb")) if f.exists() else {}
    pickle.dump({a: n[a + SHIFT] + calls.get(a, 0) for a in G.label if n[a + SHIFT] or a in calls}, open(f, "wb"))
    print(f"{name}{big}: {G.events.value} events in {time.time() - t:.0f} s, states {sorted({x for x in G.seen})}, left {todo}")
    if G.film:
        G.sheet(OUT / f"states_{name}{big}_{len(all_) - len(todo)}.png", 6)
    os.chdir(ME.parent)                         # the next one makes its folder anew
    sys.stdout.flush()
    return (todo and who in (films, rooms) and subprocess.run([sys.executable, str(ME), name, big, *map(str, todo)]).returncode) or code


def main():
    a = sys.argv[1:]
    if not a:
        jobs = [("duty", "0"), ("duty", "1"), ("camera", "0"), ("camera", "1"), *((p, "0") for p in PLAYERS if p not in ("duty", "camera"))]
        bad = several(jobs, ("event", " ref", " tra", " way", "stopped", "Error", *PLAYERS))
        print(f"{len(jobs)} players, {bad} stopped")
        return bad
    return {"mission": mission, "missions": missions, "left": left}.get(a[0], lambda *x: one(*a))(*a[1:])


if __name__ == "__main__":
    raise SystemExit(main())
