#!/usr/bin/env python3
"""Record what the original draws, one record for every picture it presents.

    python work/dos_capture.py logo            the LucasArts logo, logo_f
    python work/dos_capture.py title           the title: Star Wars, and the text that scrolls
    python work/dos_capture.py menu            the main menu: the pointer visits every door, then clicks
    python work/dos_capture.py tech            the Tech Room behind door 3: its buttons, some ships, the way out
    python work/dos_capture.py ships           the same, one ship after the other for eight frames each
    python work/dos_capture.py register        the registration before the menu: the list, its pages, who may not leave
    python work/dos_capture.py erase           the same: a pilot is deleted, a new one signs in with the keys
    python work/dos_capture.py reg2            the same room behind door 5: the pilot is known, keys, the door
    python work/dos_capture.py films 10 20 30  scenes of the film table, by the number of their state; all of them without one
    python work/dos_capture.py logo --times    how long its frames take

The game runs in DOSBox Staging (work/dos_oracle.py).  It is stopped at
0x9FFEC, the end of each step of the present routine 0x9FDC0: one step for a
plain frame, 16 or more for a frame with a transition.  A record holds the
320x200 screen as the VGA has it, the 256 colours last written
to the DAC, the scene's frame, the step within it and the game's 250 Hz clock.
The clock stands still while the harness reads.

For the menu a script plays: Enter leaves the logo, a new pilot signs in, and
TOUR moves the pointer.  Keys go into the BIOS buffer, the pointer and its button into
the variables that the game's mouse routine 0x8F2A4 keeps.  Its records also
hold the input the game took for the frame and where it drew the pointer.  The
registration gets pilots made here (PILOTS) in the copy that the game runs from.

The films need no way through the game: the table that says what follows a film
(0xD0CB0, 0xD0D5C) is changed in the game's memory, so that each asked for follows
the one before; Enter leaves the logo.  A film goes to film-<state>.

The result goes to build/dos/capture/<scene>.bin and .json.  It is a capture of
the original: local evidence, never committed.
"""
import argparse, base64, json, sys, time, zlib
from pathlib import Path
import dos_oracle as dos
import lin

OUT = dos.ROOT / "build/dos/capture"
PRESENTED, FRAME_DONE = 0x9FFEC, 0x9F48B
FILM, SHADOW, RATE, HEAP, ORDER = 0xF64A8, 0xD2C58, 0xD2B82, 0xD2F84, 0xFB3F6
GAME, TITLE_FRAME = 0xF56F8, 0xF5688
SCENES = {"logo": 6, "title": 8, "register": 100, "erase": 100, "reg2": 101, "menu": 110, "tech": 150, "ships": 150}   # numbers of the state machine 0x672DF
REGISTER = 100
VIEW, MOUSE, PRESSED, BUTTON, UP, TAKEN, DRAWN, PILOT = 0xD2F64, 0xD2BE6, 0xD2BEA, 0xD2BFA, 0xD2BFE, 0xD2BE2, 0xD2E62, 0xFAE30
# frame of the menu: where the pointer goes, and whether the button is down
TOUR = {8: (100, 77, 0), 20: (100, 60, 0), 21: (150, 78, 0), 34: (152, 95, 0), 47: (235, 75, 0), 60: (290, 80, 0),
        73: (16, 128, 0), 86: (60, 110, 0), 92: (190, 100, 0), 94: (16, 128, 0), 96: (60, 110, 0), 99: (319, 199, 0),
        104: (0, 0, 0), 108: (235, 75, 0), 111: (235, 75, 1), 114: (240, 77, 1), 116: (240, 77, 0)}
TO_TECH = {3: (235, 75, 0), 5: (235, 75, 1), 8: (235, 75, 0)}
TO_DESK = {3: (16, 128, 0), 5: (16, 128, 1), 8: (16, 128, 0)}
BEFORE, NEXT, TURN, BACK, DOOR = (77, 157), (279, 157), (77, 171), (279, 171), (40, 70)      # places in the Tech Room


def clicks(*what):
    """{frame: (x, y, down)} from (frame, place, frames that the button is down) and so on."""
    out = {}
    for f, (x, y), n in what:
        out[f] = (x, y, 0)
        if n:
            out[f + 1], out[f + 1 + n] = (x, y, 1), (x, y, 0)
    return out


TECH = clicks((20, (200, 100), 0), (165, TURN, 1), (175, TURN, 30), (215, BACK, 9), (232, BEFORE, 2), (260, NEXT, 1), (268, NEXT, 12),
              (300, BEFORE, 1), (310, BEFORE, 1), (320, BEFORE, 1), (480, DOOR, 0), (490, (300, 100), 0), (500, DOOR, 0), (505, DOOR, 2))
SHIPS = clicks(*((8 * k + 8, NEXT, 1) for k in range(72)), (8 * 73, DOOR, 2))
TOURS = {"menu": {"menu": TOUR}, "tech": {"menu": TO_TECH, "tech": TECH}, "ships": {"menu": TO_TECH, "tech": SHIPS},
         "register": {}, "erase": {}, "reg2": {"menu": TO_DESK}}
NAME, PAGE_BACK, PAGE_ON, ERASE, YES, NO = (100, 181), (80, 193), (122, 193), (170, 194), (98, 110), (220, 110)     # places in the registration
OUT_, AWAY, DELETE, ENTER = (280, 115), (200, 60), "\x08", "\r"


def line(n):
    return 100, 99 + 7 * n


def visit(*what):
    """{stop: (x, y, down) or a key} from (stop, place, stops that the button is down) and (stop, keys):
    the registration's dialog does not count frames, so this counts the pictures."""
    out = {}
    for n, w, *down in what:
        if isinstance(w, str):
            out.update({n + 3 * i: c for i, c in enumerate(w)})
        else:
            out.update(clicks((n, w, *down)))
    return out


# the 17 pictures of the fade, then one for every frame
DESK = {"register": visit(
    (40, OUT_, 0), (52, OUT_, 2), (58, AWAY, 0), (66, line(4), 1), (130, PAGE_ON, 1), (136, line(2), 2), (144, PAGE_ON, 1),
    (150, PAGE_BACK, 1), (156, PAGE_BACK, 5), (168, line(3), 1), (235, OUT_, 1), (246, AWAY, 0), (250, line(2), 1),
    (272, OUT_, 0), (282, line(10), 1), (288, (300, 60), 0), (292, (300, 60), 1), (296, OUT_, 1)),
    "erase": visit(
    (30, line(2), 1), (50, ERASE, 1), (56, ENTER), (60, NO, 3), (68, ERASE, 2), (76, YES, 1), (83, (160, 95), 2), (87, YES, 1),
    (92, AWAY, 0), (96, line(9), 1), (102, line(10), 1), (108, PAGE_ON, 1), (114, line(5), 1), (120, DELETE * 9 + "bo" + DELETE + "ob"),
    (172, ENTER)),
    "reg2": visit(
    (30, AWAY, 0), (90, "7" + DELETE + "_- '9xyzab"), (135, DELETE * 9), (170, NAME, 1), (176, "anna"), (192, (300, 60), 0),
    (200, (300, 60), 1), (205, OUT_, 0), (212, OUT_, 1))}
# name: (what became of the pilot, rank, level, score)
PILOTS = {"ANNA": (0, 2, 0, 1234567), "BORIS": (1, 3, 2, 89000), "CARLA": (2, 4, 1, 4294967295), "D_7": (0, 1, 1, 10), "E-X": (0, 0, 0, 0),
          "WWWWWWWW": (0, 5, 2, 250000), "FRITZ": (0, 3, 1, 77777), "I": (0, 2, 2, 1), "GUSTAV": (2, 0, 0, 5)}
DESKS = SCENES["register"], SCENES["reg2"]
BLINK, KEY, DIALOG, ROLES = 0x8F935, 0xD2C04, 0xFBCD8, 0xD2EE8          # of the registration: 0x8F930 has the clock in eax
LAST, LEVEL = 0xD14D6, 0xF5042                                          # the last pilot's name, his level
CHOSEN, FIRST, PILOTS_HERE, COUNTED, LIST, SHOWN = 0xD11FC, 0xD11FE, 0xD1200, 0xD1202, 0xF6E52, 0xF6DD0
SHIP, WRITTEN, TURNED, ROUND = 0xFB3FE, 0xF599A, 0xF6534, 0xF6546      # of the Tech Room: which ship, how far its text is, its angles


STATES, AFTER, ENTERED, FILMS_AT, FILMS = 0xD0C02, 0xD0CB0, 0xD0D5C, 0xD082E, 86      # the film table of 0x77CE0


def films():
    """{state: its place in the table}, those whose film is on the CD and is not seen elsewhere."""
    have, out, seen = {p.name for p in (dos.GAME / "TIECD/RESOURCE").glob("*.LFD")}, {}, set()
    for i in range(FILMS):
        n = int.from_bytes(lin.MEM[STATES + 2 * i:STATES + 2 * i + 2], "little")
        names = [lin.MEM[a:a + k].split(b"\0")[0].decode() for a, k in ((0xD037A + 14 * i, 14), (FILMS_AT + 10 * i, 10))]
        if n and names[0].upper() in have and names[1] not in seen | {"lnch_f"}:
            seen.add(names[1])
            out[n] = i
    return out


FILM_STATES = films()


def pointer(b, handle):
    """0x8BA84: a memory handle to its address in the guest."""
    g, heap = b.g, b.u32(HEAP)
    first = g.u32(heap + (handle >> 12) * 16)
    return first + g.u32(g.u32(heap + 0x102) + ((handle & 0xFFF) - 1) * 8)


def frame(b):
    """(the scene the game is in, its frame): a film counts its own, the title has a variable."""
    scene = b.g.u16(b.u32(GAME) + 0x14)
    if scene == SCENES["title"]:
        return scene, b.u16(TITLE_FRAME)
    if scene in (SCENES["menu"], SCENES["tech"], *DESKS):
        return scene, b.g.u16(b.u32(VIEW) + 0xE8)
    film = b.u32(FILM) if scene == SCENES["logo"] or scene in FILM_STATES else 0        # another scene leaves it dangling
    return scene, b.g.u16(film + 0x2E) if film else -1


class Player:
    """Plays the way to the menu and the tours through the rooms, one call for every stop."""

    def __init__(self, b, name):
        self.b, self.scene, self.stops, self.done = b, None, 0, -1
        self.tours = {SCENES[k]: v for k, v in TOURS[name].items()}
        self.desk = {SCENES[name]: DESK[name]} if name in DESK else {}
        self.down = 0

    def key(self, ch, scan):
        """A key into the BIOS buffer at 40:1E."""
        g = self.b.g
        tail = g.u16(0x41C)
        g.write(0x400 + tail, bytes((ch, scan)))
        g.write(0x41C, (tail + 2 if tail < 0x3C else 0x1E).to_bytes(2, "little"))

    def __call__(self, scene, frame):
        if scene != self.scene:
            self.stops, self.done = -1, -1
            if scene in self.desk:                      # let go of the menu's door
                self.down = 0
        self.stops += 1
        self.scene = scene
        if scene in (SCENES["logo"], SCENES["title"]) and self.stops == 5:
            self.key(13, 0x1C)
        elif scene in self.desk:
            what = self.desk[scene].get(self.stops)
            if isinstance(what, str):
                self.key(ord(what), 0x1E)
            elif what:
                x, y, self.down = what
                self.at = x.to_bytes(2, "little") + y.to_bytes(2, "little")
                self.b.g.write(self.b.host(MOUSE), self.at)
            if self.down:                               # or 0x8F5A8 takes a held button for clicks
                self.b.g.write(self.b.host(UP), bytes(2))
            self.press()
        elif scene == REGISTER and self.stops in (30, 33, 36, 45):
            self.key(*{30: (98, 0x30), 33: (111, 0x18), 36: (98, 0x30), 45: (13, 0x1C)}[self.stops])
        elif scene in self.tours:
            for f, (x, y, down) in self.tours[scene].items():
                if self.done < f <= frame:
                    self.at = x.to_bytes(2, "little") + y.to_bytes(2, "little")
                    self.b.g.write(self.b.host(MOUSE), self.at)
                    self.down, self.done = down, f
            if self.done >= 0:
                self.press()

    def press(self):
        """0x8F2A4 keeps where a button was seen down."""
        if self.down:
            self.b.g.write(self.b.host(PRESSED), self.at)
            self.b.g.write(self.b.host(BUTTON), b"\1\0")


def times(name, port, seconds):
    """The game's ticks from the end of one frame to the end of the next, with
    nothing stopped in between."""
    work = dos.prepare(f"times-{name}")
    _, g = dos.start(work, port=port)
    out = []
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(FRAME_DONE)
        play = Player(b, name) if name in TOURS else None
        end = time.time() + seconds
        while time.time() < end and b.wait(10):
            scene, f = frame(b)
            if scene == SCENES[name]:
                out.append((f - (name == "logo"), b.clock))
            elif out:
                break
            play and play(scene, f)
            b.go()
    finally:
        dos.stop(work)
    return [(f, c - p) for (_, p), (f, c) in zip(out, out[1:])]


def record(b):
    g, c = b.g, b.cpu
    shadow = pointer(b, g.u16(b.u32(SHADOW) + 0x10))
    scene, f = frame(b)
    r = dict(scene=scene, frame=f, step=c["ebp"], clock=b.clock, rate=b.u16(RATE))
    if scene == SCENES["tech"]:
        r.update(ship=b.u16(SHIP), written=b.u16(WRITTEN), angles=[b.u16(TURNED), b.u16(ROUND)])
    if scene in DESKS:
        n, h = b.u16(COUNTED), b.u16(LIST)
        t = g.read(pointer(b, h), 20 * n) if h else b""
        shown = b.u32(SHOWN)
        r.update(key=b.u16(KEY), dialog=b.u32(DIALOG) != 0, blink=b.blink, roles=[b.u16(ROLES + 2 * i) for i in range(6)],
                 chosen=b.u16(CHOSEN), first=b.u16(FIRST), pilots=b.u16(PILOTS_HERE), shown=g.u16(shown + 0x1F),
                 files=[t[i:i + 9].split(b"\0")[0].decode("ascii") for i in range(0, len(t), 20)])
        b.blink = None
    if scene in (SCENES["menu"], SCENES["tech"], *DESKS):
        r.update(taken=[b.u16(TAKEN), b.u16(TAKEN + 2)], buttons=b.u16(0xD2BF8),
                 drawn=[b.u16(DRAWN), b.u16(DRAWN + 2)], pilot=b.u16(PILOT))
    return r, \
        g.read(0xA0000, 64000) + g.read(shadow, 768)


def enlist(folder, short):
    """Pilots of our own, as 0x7BE54 and 0x80244 read them: 0xF10 bytes, mostly 0.  A file
    that is too short makes the original pick the wrong pilot when the room opens."""
    for name, (fate, rank, level, score) in PILOTS.items():
        (folder / f"{name}.TFR").write_bytes(bytes((0, fate, rank, level)) + score.to_bytes(4, "little") + bytes(0xF08))
    if short:
        (folder / "SHORT.TFR").write_bytes(bytes(100))


def pilots(folder):
    """The pilots' files, in the order that DOSBox lists them."""
    return [(p.stem.upper(), base64.b64encode(p.read_bytes()).decode()) for p in sorted(folder.glob("*.TFR"), key=lambda p: p.name.upper())]


def capture(name, port, seconds):
    work = dos.prepare(f"capture-{name}")
    if name in DESK:
        enlist(work / "C/TIECD", name == "reg2")
        had = dict(before=pilots(work / "C/TIECD"))
    _, g = dos.start(work, port=port)
    index, data, begun = [], [], False
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(PRESENTED)
        b.blink = None
        if name in DESK:
            b.set(BLINK)
        play = Player(b, name) if name in TOURS else None
        end = time.time() + seconds
        while time.time() < end and (at := b.wait(10)):
            if at == BLINK:                             # the name's cursor: which half of its second it is
                b.blink = b.cpu["eax"] >> 6 & 1
                b.go()
                continue
            scene, f = frame(b)
            if scene == SCENES[name]:
                if name in DESK and not begun:
                    had.update(last=b.g.read(b.host(LAST), 13).split(b"\0")[0].decode("ascii"), level=b.u16(LEVEL))
                begun = True
                r, d = record(b)
                index.append(r); data.append(d)
            elif begun:
                break
            play and play(scene, f)
            b.go()
    finally:
        dos.stop(work)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.json").write_text(json.dumps(index))
    (OUT / f"{name}.bin").write_bytes(zlib.compress(b"".join(data), 6))
    if name in DESK:
        (OUT / f"{name}.pilots.json").write_text(json.dumps(dict(had, after=pilots(work / "C/TIECD"))))
    return index


def save(name, index, data):
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.json").write_text(json.dumps(index))
    (OUT / f"{name}.bin").write_bytes(zlib.compress(b"".join(data), 6))
    print(f"{name}: {len(index)} pictures, frames {index[0]['frame']}..{index[-1]['frame']}, rate {index[0]['rate']}", flush=True)


def capture_films(states, port, seconds, order):
    """Every film of `states`, one after the other in one run of the game.  `order` is the
    pilot's rank in the Emperor's order: 390 plays a film by it, 420 shows its medals."""
    work = dos.prepare(f"capture-films-{port}")
    _, g = dos.start(work, port=port)
    word = lambda n: n.to_bytes(2, "little")
    index, data, now, left = [], [], None, list(states)
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(PRESENTED)
        for a, n in zip([SCENES["logo"], *states], states):
            for table in (AFTER, ENTERED):
                g.write(b.host(table + 2 * FILM_STATES.get(a, 0)), word(n))
        name = lambda n: f"film-{n}-{order}" if n in (390, 420) else f"film-{n}"
        end, stops, ready = time.time() + seconds, 0, False
        while time.time() < end and b.wait(15):
            scene, f = frame(b)
            stops += 1
            if scene == SCENES["logo"] and stops == 5:
                g.write(b.host(ORDER), word(order))
                Player.key(type("", (), {"b": b})(), 13, 0x1C)
            if scene != now:
                if index:
                    save(name(now), index, data)
                    left.remove(now)
                    index, data = [], []
                now = scene
                if ready and not left:
                    break
            if scene in left:
                ready = True
                r, d = record(b)
                index.append(r); data.append(d)
            b.go()
        if index and time.time() < end:                 # the last one, and the game waits in the next room
            save(name(now), index, data)
            left.remove(now)
    finally:
        dos.stop(work)
    return left


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("scene", choices=[*SCENES, "films"])
    ap.add_argument("states", type=int, nargs="*", help="with films: which")
    ap.add_argument("--port", type=int, default=8093)
    ap.add_argument("--seconds", type=float, default=180)
    ap.add_argument("--order", type=int, default=1, help="with films 390 and 420: the rank in the Emperor's order")
    ap.add_argument("--times", action="store_true", help="only how long the frames take")
    a = ap.parse_args()
    if a.scene == "films":
        left = capture_films(a.states or [n for n in FILM_STATES if n != SCENES["logo"]], a.port, a.seconds, a.order)
        sys.exit(f"not recorded: {left}" if left else 0)
    if a.times:
        r = times(a.scene, a.port, a.seconds)
        print(" ".join(f"{f}:{n}" for f, n in r))
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / f"{a.scene}.times.json").write_text(json.dumps(r))
        sys.exit(not r)
    t = time.time()
    r = capture(a.scene, a.port, a.seconds)
    if not r:
        sys.exit("nothing was recorded")
    frames = [x["frame"] for x in r]
    print(f"{len(r)} pictures, frames {min(frames)}..{max(frames)}, "
          f"rate {sorted(set(x['rate'] for x in r))}, {time.time() - t:.0f} s")
