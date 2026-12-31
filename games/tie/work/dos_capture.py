#!/usr/bin/env python3
"""Record what the original draws, one record for every picture it presents.

    python work/dos_capture.py logo            the LucasArts logo, logo_f
    python work/dos_capture.py title           the title: Star Wars, and the text that scrolls
    python work/dos_capture.py menu            the main menu: the pointer visits every door, then clicks
    python work/dos_capture.py tech            the Tech Room behind door 3: its buttons, some ships, the way out
    python work/dos_capture.py ships           the same, one ship after the other for eight frames each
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
hold the input the game took for the frame and where it drew the pointer.

The result goes to build/dos/capture/<scene>.bin and .json.  It is a capture of
the original: local evidence, never committed.
"""
import argparse, json, sys, time, zlib
from pathlib import Path
import dos_oracle as dos
import lin

OUT = dos.ROOT / "build/dos/capture"
PRESENTED, FRAME_DONE = 0x9FFEC, 0x9F48B
FILM, SHADOW, RATE, HEAP = 0xF64A8, 0xD2C58, 0xD2B82, 0xD2F84
GAME, TITLE_FRAME = 0xF56F8, 0xF5688
SCENES = {"logo": 6, "title": 8, "menu": 110, "tech": 150, "ships": 150}   # numbers of the state machine 0x672DF
REGISTER = 100
VIEW, MOUSE, PRESSED, BUTTON, TAKEN, DRAWN, PILOT = 0xD2F64, 0xD2BE6, 0xD2BEA, 0xD2BFA, 0xD2BE2, 0xD2E62, 0xFAE30
# frame of the menu: where the pointer goes, and whether the button is down
TOUR = {8: (100, 77, 0), 20: (100, 60, 0), 21: (150, 78, 0), 34: (152, 95, 0), 47: (235, 75, 0), 60: (290, 80, 0),
        73: (16, 128, 0), 86: (60, 110, 0), 92: (190, 100, 0), 94: (16, 128, 0), 96: (60, 110, 0), 99: (319, 199, 0),
        104: (0, 0, 0), 108: (235, 75, 0), 111: (235, 75, 1), 114: (240, 77, 1), 116: (240, 77, 0)}
TO_TECH = {3: (235, 75, 0), 5: (235, 75, 1), 8: (235, 75, 0)}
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
TOURS = {"menu": {"menu": TOUR}, "tech": {"menu": TO_TECH, "tech": TECH}, "ships": {"menu": TO_TECH, "tech": SHIPS}}
SHIP, WRITTEN, TURNED, ROUND = 0xFB3FE, 0xF599A, 0xF6534, 0xF6546      # of the Tech Room: which ship, how far its text is, its angles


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
    if scene in (SCENES["menu"], SCENES["tech"]):
        return scene, b.g.u16(b.u32(VIEW) + 0xE8)
    film = b.u32(FILM) if scene == SCENES["logo"] else 0        # another scene leaves it dangling
    return scene, b.g.u16(film + 0x2E) if film else -1


class Player:
    """Plays the way to the menu and the tours through the rooms, one call for every stop."""

    def __init__(self, b, name):
        self.b, self.scene, self.stops, self.done = b, None, 0, -1
        self.tours = {SCENES[k]: v for k, v in TOURS[name].items()}

    def key(self, ch, scan):
        """A key into the BIOS buffer at 40:1E."""
        g = self.b.g
        tail = g.u16(0x41C)
        g.write(0x400 + tail, bytes((ch, scan)))
        g.write(0x41C, (tail + 2 if tail < 0x3C else 0x1E).to_bytes(2, "little"))

    def __call__(self, scene, frame):
        if scene != self.scene:
            self.stops, self.done = -1, -1
        self.stops += 1
        self.scene = scene
        if scene in (SCENES["logo"], SCENES["title"]) and self.stops == 5:
            self.key(13, 0x1C)
        elif scene == REGISTER and self.stops in (30, 33, 36, 45):
            self.key(*{30: (98, 0x30), 33: (111, 0x18), 36: (98, 0x30), 45: (13, 0x1C)}[self.stops])
        elif scene in self.tours:
            for f, (x, y, down) in self.tours[scene].items():
                if self.done < f <= frame:
                    self.at = x.to_bytes(2, "little") + y.to_bytes(2, "little")
                    self.b.g.write(self.b.host(MOUSE), self.at)
                    self.down, self.done = down, f
            if self.done >= 0 and self.down:            # 0x8F2A4 keeps where a button was seen down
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
    if scene in (SCENES["menu"], SCENES["tech"]):
        r.update(taken=[b.u16(TAKEN), b.u16(TAKEN + 2)], buttons=b.u16(0xD2BF8),
                 drawn=[b.u16(DRAWN), b.u16(DRAWN + 2)], pilot=b.u16(PILOT))
    return r, \
        g.read(0xA0000, 64000) + g.read(shadow, 768)


def capture(name, port, seconds):
    work = dos.prepare(f"capture-{name}")
    _, g = dos.start(work, port=port)
    index, data, begun = [], [], False
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(PRESENTED)
        play = Player(b, name) if name in TOURS else None
        end = time.time() + seconds
        while time.time() < end and b.wait(10):
            scene, f = frame(b)
            if scene == SCENES[name]:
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
    return index


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("scene", choices=SCENES)
    ap.add_argument("--port", type=int, default=8093)
    ap.add_argument("--seconds", type=float, default=180)
    ap.add_argument("--times", action="store_true", help="only how long the frames take")
    a = ap.parse_args()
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
