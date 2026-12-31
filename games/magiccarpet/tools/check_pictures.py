#!/usr/bin/env python3
"""The models of the landscape and its things (../bench/land.py, things.py) against pictures of the original in flight.

    check_pictures.py BUILD FOLDER/levelNpictures.screens ...

record_flight.py --pictures has kept each screen together with the view record it was drawn from, the things of
that moment and the steps of their films.  For each the model draws the same view; counted are the pixels that have
exactly the original's colour, below the panel: of the ground, of things (every single one must be right), of shadows.
As a counter-check the ground is also drawn with the pitch and the roll taken the wrong way round.
"""
import json
import multiprocessing
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bench"))
import data                                                                             # noqa: E402
import land                                                                             # noqa: E402
import things                                                                           # noqa: E402

TOP = 72                                # rows of the panel and the map
SCREEN, THINGS, FILMS = 28, 28 + 64000, 28 + 64000 + 20000      # in a picture of the recording
GROUND, SHADOW, THING, BOTH = range(4)                          # what a pixel is; BOTH: a shadow on a thing


def load(path):
    with open(path, "rb") as f:
        head = json.loads(f.readline())
        parts = {k: f.read(n) for k, n in head["parts"].items()}
    size = head["stride"]
    shots = [parts["snapshots"][i:i + size] for i in range(0, len(parts["snapshots"]), size)]
    return head, parts, [(struct.unpack_from("<2Hh3H", s), struct.unpack_from("<I2i", s, 16), s[SCREEN:THINGS],
                          [struct.unpack_from("<IHH2HhhHH", s, THINGS + 20 * i) for i in range(1000)],
                          {p: q - 2 for p, q in struct.iter_unpack("<2H", s[FILMS:]) if q}) for s in shots]


def eye_of(view, turn):                  # turn: the counter and how far the eye is off the place
    x, y, z, yaw, pitch, roll = view
    turn, aside, along = turn
    return dict(x=x + aside & 0xffff, y=y + along & 0xffff, z=z + 0x80, yaw=yaw & 0x7ff, pitch=pitch - (pitch >> 15 << 16), roll=roll & 0x7ff, turn=turn, w=320, h=200)


def one(job):
    """(pixels, right ones) of each kind, then of the ground with the pitch and the roll the wrong way."""
    level, view, turn, screen, here, steps = job
    stock = things.Things(level, data.GAME)
    stock.put(here)
    stock.steps = steps
    eye, out = eye_of(view, turn), []
    for changed in ({}, dict(pitch=-eye["pitch"]), dict(roll=-eye["roll"] & 0x7ff)):
        seen = dict(eye, **changed)
        own = land.draw(level, seen, lambda kind, u, v, light: (level.table[
            (int(light) >> 16) * 256 + level.tiles[kind][(int(v) >> 16 & 31) * 32 + (int(u) >> 16 & 31)]], GROUND), None,
            things=None if changed else lambda out, cell, kind: stock.draw(
                out, seen, cell, kind, lambda c, l: (c if l == 32 else level.table[l * 256 + c], THING),
                lambda p, l: p and (level.table[l * 256 + p[0]], p[1] | SHADOW)))
        for kind in (GROUND,) if changed else (GROUND, SHADOW, THING, BOTH):
            at = [i for i in range(320 * TOP, 64000) if own[i] is not None and own[i][1] == kind]
            out.append((len(at), sum(own[i][0] == screen[i] for i in at)))
    return out


def main():
    bad = 0
    for path in sys.argv[2:]:
        head, parts, shots = load(path)
        level = land.Level(os.path.join(sys.argv[1], "land%d" % head["level"], "level.mem"))
        for k in ("height", "type", "shade", "angle"):
            setattr(level, k, parts[k])
        shots = shots[1:]                       # the first one: before the recorder's first tick
        if any(t not in level.tiles for t in set(level.type)):
            raise SystemExit("another set of tiles")
        with multiprocessing.get_context("fork").Pool(4) as pool:
            got = pool.map(one, [(level,) + s for s in shots], 1)
        print("%s: %d pictures%s" % (os.path.basename(path), len(shots),
                                    "; the map changed on the way: " + ", ".join(head["changed"]) if head["changed"] else ""))
        total = [[sum(g[k][i] for g in got) for i in (0, 1)] for k in range(6)]
        for name, k in (("ground", 0), ("  pitch the wrong way", 4), ("  roll the wrong way", 5), ("things", 2),
                        ("shadows on the ground", 1), ("shadows on things", 3)):
            print("  %-22s %6.2f%% of %d pixels have the same colour" % (name, 100 * total[k][1] / max(1, total[k][0]), total[k][0]))
        worst = sorted(range(len(got)), key=lambda i: got[i][0][1] / max(1, got[i][0][0]))[:4]
        print("  worst: " + "; ".join("%d, %.0f%% of %d, pitch %d, roll %d" % (
            i + 1, 100 * got[i][0][1] / max(1, got[i][0][0]), got[i][0][0], struct.unpack("<h", struct.pack("<H", shots[i][0][4]))[0],
            struct.unpack("<h", struct.pack("<H", shots[i][0][5]))[0]) for i in worst))
        bad += total[0][1] <= max(total[4][1], total[5][1]) or any(n != right for n, right in (total[THING], total[BOTH]))
    raise SystemExit(bad)


if __name__ == "__main__":
    main()
