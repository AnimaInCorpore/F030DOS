#!/usr/bin/env python3
"""Record flights of the original: what its 3D renderer draws in every frame.

    python work/dos_flight.py record b8m6dm --seconds 40    fly a mission and record it
    python work/dos_flight.py record b8m6dm --close ships   start near a large ship, or near "fighters"
    python work/dos_flight.py record b8m6dm --memory 40     and keep the memory of every 40th frame
    python work/dos_flight.py record b1m3bm --missiles      fire the ship's other weapon as well
    python work/dos_flight.py check b8m6dm b8m6dm-ships     redraw every frame from its record
    python work/dos_flight.py stats b8m6dm b8m6dm-ships     what a frame holds

The game runs in DOSBox Staging (work/dos_oracle.py), in a copy with one byte
changed: the program takes a mission's name as an argument and starts its
flight at once, but the last instruction of that code switches it off again
(0x10207).  The copy leaves it on until the flight begins.  The view is
320x200, as the game's own option sets it.

Hooks in the renderer write a record for every mesh, polygon, edge, run of
pixels and so on into memory that the game does not use.  They read, and
change nothing.  After the picture (0x57114) the game stops with its clock held,
and the log and the screen are taken.  A simple pilot steers towards the
nearest enemy: one more hook gives its answer to the next frame, after the game
has read the stick (0x5C63D).

`check` proves that the log is complete: it draws the frame again from the runs
alone and compares every pixel of the view with DOS's screen.

With --memory N the whole memory of the machine is kept as it is when the main
view of every Nth frame begins (0x5657A): all that the renderer reads, and the
screen it draws over.  work/flight_check.mjs draws from it.

Recordings go to build/dos/flight/.  They are captures of the original:
local evidence, never committed.
"""
import argparse, hashlib, json, shutil, struct, sys, time, zlib
from pathlib import Path
import numpy as np
import dos_oracle as dos
import lin

OUT = dos.ROOT / "build/dos/flight"
SWITCH = 0x3D800 + 0x1020D - 0x10000    # file offset of the value that turns the direct start off
SESSION, STEERED, BEGIN, DRAWN = 0x55A60, 0x5C63D, 0x5657A, 0x57114
DIRECT, RESOLUTION, MODE = 0xD3548, 0xCE3D0, 0xCD180
HIGH, LOG, LOG_SIZE = 0x1C00000, 0x1C10000, 0x2F0000     # linear addresses, 28 MB up
HEAD = LOG - 16                         # where the log ends, then the pilot's x, y, buttons, key
STACK = LOG - 32                        # of the hooks, downwards; the game's ESP is kept there
RECORD = 32
VIEW_H = 189                            # lines of the 3D view

# name: (where, what to note).  w, d, b: a word, long or byte at a link address; r: a register;
# s: a long on the stack; p: a long that eax points to
HOOKS = {
    "view":    (0x56574, []),                                   # the main view begins
    "object":  (0x56C06, ["r esi"]),                            # a craft in the object table
    "near":    (0x1B1AF, ["w d4048", "d eac5c"]),               # it is in view and near enough
    "part":    (0x1B42F, []),                                   # a component is looked at
    "mesh":    (0x1DDEC, ["w d4048", "w d404a", "w d4026", "w d4024", "w d402c", "d eac5c"]),
    "visible": (0x1DFE5, ["w d4048", "w d4022", "w d4024"]),    # and has faces that show
    "far":     (0x5A058, ["w d4026"]),                          # vertices the other way, 0x5A050
    "project": (0x5ACC4, []),                                   # one divide each
    "project2": (0x5AD60, []),
    "face":    (0x59278, ["r eax"]),
    "line":    (0x1F328, []),
    "edge":    (0x593F0, []),                                   # an edge met for the first time
    "sprite":  (0x486F8, ["p 0", "p 4", "p 8", "p c", "p 10", "p 14", "p 18"]),   # its corners, but one y
    "blit":    (0x497A2, ["d dbc70", "d dbc74", "d dbc78", "d dbc7c", "d d797c", "d dbc84"]),
    "run":     (0x640A8, ["d f4f9c", "d f4f94", "d f4fa8", "w f4ff2", "d cddec", "d f4f90"]),
    "flat":    (0x6452E, ["s 34"]),                             # its colour
    "shaded":  (0x64481, ["r ecx", "s 18", "s 14", "r edx"]),   # start, step, ramp, line's error
    "even":    (0x644CE, ["r ecx", "s 14", "s 4", "r eax"]),    # a ramp without a step
    "stars":   (0x4E39E, ["s f68"]),
}
IDS = {n: i + 1 for i, n in enumerate(HOOKS)}
REGS = {"edi": 0, "esi": 4, "ebp": 8, "ebx": 16, "edx": 20, "ecx": 24, "eax": 28}


def d32(v):
    return (v & 0xFFFFFFFF).to_bytes(4, "little")


def targets(link):
    """Where the jumps of the function around a hook lead to, by table too."""
    lo = lin.start(link)
    hi = next(x for x in lin.STARTS + [lin.CODE_END] if x > link)
    out = {int(i[3], 16) for i in lin.dis(lo, hi) if i[2][0] == "j" and i[3].startswith("0x")}
    return out | {t for t in lin.FIX.values() if lo <= t < hi}


class Hooks:
    """Notes in high memory.  A hook is a jump over whole instructions, five
    bytes at least, that no jump of the program leads into.  It works on a stack
    of its own: the game reads words of its stack that it never set (0x1B690,
    [esp+0xC]), so nothing may be written below its ESP."""

    def __init__(self, b):
        self.b, self.g, self.at, self.code = b, b.g, HIGH + 16, {}
        mark = b"\xa5\x0f\xf0\x5a"             # DOS/4GW's memory test leaves one in each 16 KB
        for at in range(HIGH, LOG + LOG_SIZE, 0x40000):
            if self.g.read(at, 0x40000).replace(mark, bytes(4)).strip(b"\0"):
                raise RuntimeError("the high memory is in use")
        self.g.write(HEAD, d32(LOG))
        for name, (link, what) in HOOKS.items():
            self.set(link, IDS[name], what)

    def place(self, link, c):
        from capstone import CS_ARCH_X86, CS_MODE_32, Cs
        n = 0
        for i in Cs(CS_ARCH_X86, CS_MODE_32).disasm(bytes(self.b.mem[link:link + 24]), link):
            if i.mnemonic[0] == "j" or i.mnemonic in ("call", "ret", "loop"):
                raise ValueError(f"{link:#x}: {i.mnemonic} cannot be moved")
            n += i.size
            if n >= 5:
                break
        inside = [t for t in targets(link) if link < t < link + n]
        if inside:
            raise ValueError(f"{link:#x}: a jump leads to {inside[0]:#x}")
        c = (b"\x89\x25" + d32(STACK) + b"\xbc" + d32(STACK) + b"\x9c\x60" + c       # mov [STACK], esp; mov esp, STACK
             + b"\x61\x9d\x8b\x25" + d32(STACK) + self.b.read(link, n))              # pushfd pushad ... popad popfd
        c += b"\xe9" + d32(self.b.host(link + n) - (self.at + len(c) + 5))
        self.g.write(self.at, c)
        self.code[self.at] = c
        self.g.write(self.b.host(link), b"\xe9" + d32(self.at - self.b.host(link + 5)) + b"\x90" * (n - 5))
        self.at += len(c) + 15 & ~15

    def set(self, link, number, what):
        c = b"\x8b\x3d" + d32(HEAD) + b"\xc7\x07" + d32(number)        # edi = end of the log
        for k, item in enumerate(what):
            kind, v = item.split()
            if kind in "wdb":
                c += {"w": b"\x0f\xb7\x05", "b": b"\x0f\xb6\x05", "d": b"\xa1"}[kind] + d32(self.b.host(int(v, 16)))
            elif kind == "p":
                c += b"\x8b\x44\x24\x1c\x8b\x40" + bytes([int(v, 16)])
            elif kind == "s":
                c += b"\xa1" + d32(STACK) + b"\x8b\x80" + d32(int(v, 16))
            else:
                c += b"\x8b\x84\x24" + d32(REGS[v])
            c += b"\x89\x47" + bytes([4 + 4 * k])
        self.place(link, c + b"\x83\x05" + d32(HEAD) + bytes([RECORD]))

    def stick(self, link):
        """Here the game takes the pilot's stick, and a key once."""
        c = b""
        for k, to in enumerate((STICK_X, STICK_Y, BUTTONS, KEY)):
            c += b"\x66\xa1" + d32(HEAD + 4 + 2 * k) + b"\x66\xa3" + d32(self.b.host(to))
        self.place(link, c + b"\x66\xc7\x05" + d32(HEAD + 10) + bytes(2))

    def take(self):
        first = self.g.read(HEAD, 0x18000)
        n = int.from_bytes(first[:4], "little") - LOG
        if n > LOG_SIZE:
            raise RuntimeError("the log ran over")
        have = len(first) - 16
        return first[16:16 + n] + b"".join(self.g.read(LOG + i, min(0x40000, n - i)) for i in range(have, n, 0x40000))

    def answer(self, x, y, buttons, key):
        """Empties the log and gives the next frame its stick."""
        self.g.write(HEAD, struct.pack("<IhhHH", LOG, x, y, buttons, key))

    def intact(self):
        return all(self.g.read(at, len(c)) == c for at, c in self.code.items())


HZ = 250                                # of the counter behind the ticks, measured
RAMPS = 0xC190C                         # 16 shades for each colour of the 3D view
KEY, STICK_X, STICK_Y, BUTTONS = 0xEB6E8, 0xEB6D2, 0xEB6CE, 0xEB6DE
STATE, STATE_END = 0xE2D8C, 0xEB800     # camera, objects and the flight's variables
OBJECTS, OBJECT, PLAYER, TARGET, TICKS, CAMERA = 0xE38BC, 0x58, 0xEB160, 0xEB16A, 0xEB712, 0xE2D98


class State:
    def __init__(self, data):
        self.data = data

    def u16(self, link):
        return int.from_bytes(self.data[link - STATE:link - STATE + 2], "little")

    def object(self, k):
        at = OBJECTS + k * OBJECT - STATE
        return self.data[at:at + OBJECT]

    def place(self, k):
        return struct.unpack("<3i", self.object(k)[6:18])

    def distance(self, a, b):
        return sum((p - q) ** 2 for p, q in zip(self.place(a), self.place(b))) ** .5


class Pilot:
    """Turns towards an enemy and shoots; closer than NEAR it turns away, so
    that it does not fly into it.  The enemy is the target that the game's own
    key R chose.  With `close` the pilot does not make the long way there: it
    sets the ship down JUMP before a fighter ("fighters") or before a large ship
    ("ships", any side).  That changes the scene, not how the game draws it."""

    NEAR = {"fighters": 0x800, "ships": 0x3000}
    JUMP = {"fighters": 0x2000, "ships": 0xA000}

    def __init__(self, b, close=None, missiles=False):
        self.b, self.n, self.away, self.seen, self.close = b, 0, 0, None, close
        self.keys = {5: 0x72, 10: 8}                        # R: nearest enemy; backspace: full throttle
        if missiles:
            self.keys[15] = 0x77                            # W: the ship's other weapon

    def choose(self, st):
        """The number of the object to fly to, or None."""
        me, t = st.u16(PLAYER), st.u16(TARGET)
        if self.close == "ships":
            large = [k for k in range(0x20) if st.object(k)[3] == 4 and st.object(k)[4] and k != me]
            return min(large, key=lambda k: st.distance(me, k)) if large else None
        return t if t < 0x20 and t != me and st.object(t)[4] else None

    def __call__(self, st):
        self.n += 1
        key = self.keys.get(self.n % 150, 0)
        x = y = fire = 0
        t, self.seen = self.choose(st), None
        if t is not None:
            me, kind = st.u16(PLAYER), self.close or "fighters"
            if self.close and self.n % 50 == 20 and st.distance(me, t) > 2 * self.JUMP[kind]:
                a, c = st.place(me), st.place(t)
                far = st.distance(me, t)
                to = [int(q + (p - q) * self.JUMP[kind] / far) for p, q in zip(a, c)]
                self.b.g.write(self.b.host(OBJECTS + me * OBJECT + 6), struct.pack("<3i", *to))
            cx, cy, cz = struct.unpack("<3i", self.b.g.read(struct.unpack("<I", st.object(t)[0x54:0x58])[0] + 0xE, 12))
            self.seen = cx, cy, cz                          # where the target is in the view
            far = max(1, (cx * cx + cy * cy + cz * cz) ** .5)
            if far < self.NEAR[kind]:
                self.away = 30
            u, v = cx / far, cy / far
            if cz < 0:                                      # behind: a full turn
                u = 1 if u >= 0 else -1
            if self.away:
                self.away -= 1
                u, v = -1 if u >= 0 else 1, .5
            elif abs(u) < .05 and abs(v) < .05 and cz > 0:
                fire = int(self.n % 4 == 0)
            x, y = (int(max(-1, min(1, 4 * k)) * 0x3F00) for k in (u * TURN_X, v * TURN_Y))
        return x, y, fire, key


TURN_X, TURN_Y = 1, -1


class Memory:
    """What the machine held at chosen times.  A page of 64 KB that did not
    change, or is met again, is stored once."""

    PAGE = 0x10000

    def __init__(self, path):
        self.f, self.at, self.have, self.shots = path.open("wb"), 0, {}, []

    def take(self, g, frame):
        pages = []
        for at in range(0, HIGH, self.PAGE * 4):
            block = g.read(at, self.PAGE * 4)
            for p in (block[i:i + self.PAGE] for i in range(0, len(block), self.PAGE)):
                h = hashlib.sha256(p).digest()
                if h not in self.have:
                    z = zlib.compress(p, 1)
                    self.have[h] = [self.at, len(z)]
                    self.at += self.f.write(z)
                pages.append(self.have[h])
        self.shots.append(dict(frame=frame, pages=pages))


def record(mission, port, seconds, close=None, every=0, missiles=False):
    name = "-".join(x for x in (mission, close, "missiles" * missiles, f"mem{every}" if every else None) if x)
    work = dos.prepare(f"flight-{name}")
    exe = work / "C/TIECD/Z_TIE__.EXE"
    b = bytearray(exe.read_bytes())
    assert b[SWITCH] == 0
    b[SWITCH] = 1
    exe.write_bytes(b)
    _, g = dos.start(work, port=port, command=f"dos4gw z_tie__.exe /trebla /320 mission\\{mission}", memory=32)
    OUT.mkdir(parents=True, exist_ok=True)
    index, at, ramps, memory = [], 0, "", Memory(OUT / f"{name}.mem") if every else None
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(SESSION)
        b.set(DRAWN)
        if every:
            b.set(BEGIN)
        if b.wait(20) != SESSION:
            raise RuntimeError("the flight did not begin")
        g.write(b.host(RESOLUTION), bytes(4))
        g.write(b.host(MODE), b"\x13\0")
        hooks, pilot = Hooks(b), Pilot(b, close, missiles)
        hooks.stick(STEERED)
        b.go()
        end = time.time() + seconds
        with (OUT / f"{name}.bin").open("wb") as f:
            while time.time() < end and (where := b.wait(8)):
                if where == BEGIN:
                    if index and len(index) % every == 0:
                        memory.take(g, len(index))
                    b.go()
                    continue
                if not index:
                    g.write(b.host(DIRECT), bytes(4))       # only the start needs it
                log, state, screen = hooks.take(), b.read(STATE, STATE_END - STATE), g.read(0xA0000, 64000)
                st = State(state)
                answer = pilot(st)
                hooks.answer(*answer)
                b.go()
                parts = [zlib.compress(p, 1) for p in (log, state, screen)]
                index.append(dict(at=at, sizes=[len(p) for p in parts], ticks=st.u16(TICKS), target=st.u16(TARGET),
                                  seen=pilot.seen, stick=answer))
                for p in parts:
                    at += f.write(p)
        ramps = b.read(RAMPS, 0x1100).hex()
        if not hooks.intact():
            raise RuntimeError("the game wrote over the hooks")
    finally:
        dos.stop(work)
        (OUT / f"{name}.json").write_text(json.dumps(dict(data=dat, code=code, ramps=ramps, frames=index,
                                                           memory=memory.shots if memory else [])))
    shutil.rmtree(work, ignore_errors=True)     # 100 MB; after an error it stays, with DOSBox's log
    return index


def frames(mission):
    """(index entry, log as rows of eight i32, state, screen) for each frame."""
    index = json.loads((OUT / f"{mission}.json").read_text())["frames"]
    with (OUT / f"{mission}.bin").open("rb") as f:
        for e in index:
            f.seek(e["at"])
            p = [zlib.decompress(f.read(n)) for n in e["sizes"]]
            yield e, np.frombuffer(p[0], "<i4").reshape(-1, RECORD // 4), State(p[1]), p[2]


def run_pixels(run, fill, ramps, data):
    """The colours that one run puts on the screen (0x64088), or None: left as it is."""
    n = run[3] - run[2]
    if fill[0] == IDS["flat"]:
        return [fill[1] & 255] * n if fill[1] & 255 else None
    even = fill[0] == IDS["even"]
    level, step = fill[1], 0 if even else fill[2]
    at = fill[2 if even else 3] - data - RAMPS
    # The 17th shade is the 16th again.  The game does not limit the level: now
    # and then a run goes on into the next colours, here as there.
    shade = lambda k: ramps[at + (15 if k == 16 else k)]
    if even and (level >> 11 == 15 or level & 0x7FF == 0):
        return [shade(level >> 11)] * n
    out, error = [], (run[1] & 1) << 10             # what the last pixel left over goes on
    for _ in range(n):
        error += level
        level += step
        out.append(shade(error >> 11))
        error &= 0x7FF
    return out


def redraw(log, before, ramps, data):
    """(screen, covered): the frame drawn from its runs over the screen before it."""
    out, covered = bytearray(before.tobytes()), bytearray(64000)
    rows = log.tolist()
    for run, fill in zip(rows, rows[1:]):
        if run[0] != IDS["run"] or run[3] <= run[2]:
            continue
        at = run[5] + run[6] + run[2] - 0xA0000
        px = run_pixels(run, fill, ramps, data)
        if px is not None:
            out[at:at + len(px)] = bytes(px)
            covered[at:at + len(px)] = b"\1" * len(px)
    return np.frombuffer(bytes(out), "u1").reshape(200, 320), np.frombuffer(bytes(covered), "u1").reshape(200, 320)


def differences(mission):
    """(entry, state, the screen, the frame redrawn, the pixels that runs covered, the screen before)"""
    head, before = json.loads((OUT / f"{mission}.json").read_text()), None
    for e, log, st, screen in frames(mission):
        now = np.frombuffer(screen, "u1").reshape(200, 320)
        if before is not None:
            yield e, st, now, *redraw(log, before, bytes.fromhex(head["ramps"]), head["data"]), before
        before = now


STARS = (252, 256)                      # the colours of the stars
SPACE = 251


def quads(log):
    """The sprites' corners on the screen, four (x, y) each: rectangles, turned
    and scaled.  The hook notes them before the game turns y round."""
    return [((x0, VIEW_H - y0), (x1, VIEW_H - y1), (x2, VIEW_H - y2), (x3, VIEW_H - y0 - y2 + y1))
            for _, x0, y0, x1, y1, x2, y2, x3 in log[log[:, 0] == IDS["sprite"]].tolist()]


def check(mission):
    """Is the log complete?  Every pixel of a run must stand on DOS's screen, but
    for the stars, which are set afterwards.  Where no run went, the view may
    change by a star that comes or goes and inside a sprite, and nowhere else."""
    head, before, rows, view = json.loads((OUT / f"{mission}.json").read_text()), None, [], {}
    ramps, late = bytes.fromhex(head["ramps"]), []
    for e, log, st, screen in frames(mission):
        now = np.frombuffer(screen, "u1").reshape(200, 320)
        if before is not None:
            at = np.flatnonzero(log[:, 0] == IDS["view"])
            log = log[at[0]:] if len(at) else log[:0]           # the main view alone
            mine, covered = redraw(log, before, ramps, head["data"])
            covered = covered == 1
            outside = st.u16(CAMERA) == 0xFFFF                  # the whole screen, without the cockpit
            view[outside] = view.get(outside, False) | covered
            wrong, star = mine != now, now >= STARS[0]
            gone = (now == SPACE) & (before >= STARS[0])
            near = np.zeros((200, 320), bool)
            for q in quads(log):
                x, y = [p[0] for p in q], [p[1] for p in q]
                near[max(0, min(y) - 2):max(0, max(y) + 3), max(0, min(x) - 2):max(0, max(x) + 3)] = True
            rows.append((covered.sum(), (wrong & covered & star).sum(), (wrong & covered & ~star).sum(),
                         (wrong & ~covered & (star | gone)).sum(), (wrong & ~covered & ~star & ~gone & near).sum()))
            late.append((outside, np.packbits(wrong & ~covered & ~star & ~gone & ~near)))
        before = now
    r = np.array(rows).sum(0)
    view = {k: np.packbits(v) for k, v in view.items()}
    rest = sum(int(np.unpackbits(x & view[k]).sum()) for k, x in late)
    print(f"{mission}: {len(rows)} frames, {r[0]:,} pixels of runs: {r[1]:,} under stars, {r[2]:,} wrong. "
          f"Elsewhere in the view: stars {r[3]:,}, sprites {r[4]:,}, unexplained {rest:,}")
    return r[2], rest


# What the sibling ports measured in Hatari (analysis/dsp-3d.md), microseconds: a face that shows,
# with its transform, a run and a textured pixel in Underworld; a filled pixel in Underworld II.
FACE, RUN, TEXEL, FILL = 23.5, 2.2, 1.49, 0.36
LENGTHS = (1, 2, 4, 8, 16, 32, 64, 1000)


def measure(mission):
    """(one row of counts for each frame flown, runs of the models by length).  Two
    pictures are in a frame, the view and the target's small one in the cockpit."""
    out, lengths = [], np.zeros((2, len(LENGTHS)), int)
    for e, log, st, screen in frames(mission):
        at = np.flatnonzero(log[:, 0] == IDS["view"])
        if not len(at) or st.u16(CAMERA) == 0xFFFF:         # from outside: the ship is lost
            continue
        main = np.arange(len(log)) >= at[0]
        kind = {n: log[log[:, 0] == i] for n, i in IDS.items()}
        view = {n: log[main & (log[:, 0] == i)] for n, i in IDS.items()}
        fill = np.flatnonzero(log[:, 0] == IDS["run"])
        fill = fill[fill + 1 < len(log)]
        run, how = log[fill], log[fill + 1, 0]
        n = np.maximum(run[:, 3] - run[:, 2], 0)
        back, sprite = run[:, 4] == 0, run[:, 4] >= 0x80
        model = ~back & ~sprite
        smooth = model & (how == IDS["shaded"])
        k = np.searchsorted(LENGTHS, n[model])
        lengths += np.array([np.bincount(k, minlength=len(LENGTHS)),
                             np.bincount(k, weights=n[model], minlength=len(LENGTHS)).astype(int)])
        row = {
            "ticks": e["ticks"],
            "craft in the table": len(kind["object"]), "craft drawn in the view": len(np.unique(view["near"][:, 1])),
            "components looked at": len(kind["part"]), "meshes transformed": len(kind["mesh"]),
            "vertices": kind["mesh"][:, 3].sum(), "vertices projected": len(kind["project"]),
            "faces tested": kind["mesh"][:, 4].sum(), "faces that show": kind["visible"][:, 2].sum(),
            "polygons": len(kind["face"]), "lines": len(kind["line"]), "edges": len(kind["edge"]),
            "sprites": len(kind["sprite"]), "stars": kind["stars"][:, 1].sum(),
            "runs": len(run), "of them space": back.sum(), "smooth": smooth.sum(),
            "one shade": (model & ~smooth).sum(), "sprites' runs": sprite.sum(),
            "pixels": n.sum(), "pixels of models": n[model].sum(), "space": n[back].sum(), "smooth pixels": n[smooth].sum(),
            "shades their runs cross": (abs((log[fill + 1, 1] + log[fill + 1, 2] * (n - 1) >> 11)
                                            - (log[fill + 1, 1] >> 11)) + 1)[smooth].sum(),
            "pixels of one shade": n[model & ~smooth].sum(), "sprites' pixels": n[sprite].sum(),
            "vertices of the small picture": log[~main & (log[:, 0] == IDS["mesh"]), 3].sum(),
            "faces of the small picture": log[~main & (log[:, 0] == IDS["visible"]), 2].sum(),
            "pixels of the small picture": n[~main[fill]].sum()}
        row["estimate, ms"] = (row["faces that show"] * FACE + row["runs"] * RUN + row["smooth pixels"] * TEXEL
                               + (row["pixels"] - row["smooth pixels"]) * FILL) / 1000
        row["the same, smooth runs in pieces"] = (
            row["faces that show"] * FACE + row["pixels"] * FILL
            + (row["runs"] - row["smooth"] + row["shades their runs cross"]) * RUN) / 1000
        out.append({k: float(v) for k, v in row.items()})
    return out, lengths


def stats(names):
    groups = {}
    print("| flight | frames | pictures a second | craft | faces that show | runs | pixels | most pixels |"
          "\n|---|---:|---:|---:|---:|---:|---:|---:|")
    for m in names:
        r, lengths = measure(m)
        mean = lambda k: np.mean([x[k] for x in r])
        print(f"| `{m}` | {len(r)} | {HZ / mean('ticks'):.0f} | {mean('craft drawn in the view'):.1f} | "
              f"{mean('faces that show'):.0f} | {mean('runs'):.0f} | {mean('pixels'):,.0f} | "
              f"{max(x['pixels'] for x in r):,.0f} |")
        rows, all_lengths = groups.setdefault(m.partition("-")[2] or "from the start", ([], []))
        rows += r
        all_lengths.append(lengths)
    print("\n| a frame: median / 95 % / most | " + " | ".join(f"{g}, {len(r)} frames" for g, (r, _) in groups.items())
          + " |\n|---|" + "---:|" * len(groups))
    for k in next(iter(groups.values()))[0][0]:
        cells = []
        for r, _ in groups.values():
            v = np.array([x[k] for x in r])
            cells.append(f"{np.median(v):,.0f} / {np.percentile(v, 95):,.0f} / {v.max():,.0f}")
        print(f"| {k} | " + " | ".join(cells) + " |")
    print("\nRuns of the models, length up to: " + ", ".join(map(str, LENGTHS[:-1])) + ", more")
    for g, (_, l) in groups.items():
        l = np.sum(l, 0)
        print(f"{g}: % of runs " + " ".join(f"{100 * x / l[0].sum():.0f}" for x in l[0])
              + "; % of pixels " + " ".join(f"{100 * x / l[1].sum():.0f}" for x in l[1]))


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("what", choices=("record", "check", "stats"))
    a.add_argument("mission", nargs="+")
    a.add_argument("--seconds", type=float, default=40)
    a.add_argument("--close", choices=("fighters", "ships"), help="start near them, recorded as MISSION-fighters")
    a.add_argument("--memory", type=int, default=0, metavar="N",
                   help="keep the memory of every Nth frame, recorded as MISSION-memN")
    a.add_argument("--missiles", action="store_true", help="fire those as well, recorded as MISSION-missiles")
    a.add_argument("--port", type=int, default=8110)
    a = a.parse_args()
    if a.what == "record":
        t = time.time()
        r = record(a.mission[0], a.port, a.seconds, a.close, a.memory, a.missiles)
        print(f"{a.mission[0]}: {len(r)} frames, {time.time() - t:.0f} s")
        return not r
    if a.what == "check":
        return any(wrong for m in a.mission for wrong in check(m))
    if a.what == "stats":
        stats(a.mission)


if __name__ == "__main__":
    sys.exit(main())
