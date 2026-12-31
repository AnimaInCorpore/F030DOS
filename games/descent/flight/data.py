#!/usr/bin/env python3
"""The flight demo's data, made from the player's own disc.

  data.py build GAMEDIR OUT [LEVEL]  OUT/FLIGHT.DAT and what run.py compares with;
                                     level01 if none is named, as in DESCENT.HOG
  data.py dsp DSP.LOD OUT            OUT/flight_dsp.bin, flight_dsp.i

The DSP holds everything it draws: the cells that can be seen on the way from the
start of the level to the reactor, as far as they fit, and their textures with 14
colours each, 4 bits a texel (F030TREX, OPTIMIZATION.md 3.22 and 3.23).  What the
ship may enter are the cells of that way and those beside it that show nothing more
than fits.

FLIGHT.DAT, big-endian: "DFL1", then longs, offsets from the file's start:
  loads     for the DSP: command (1 X, 2 Y), address, count, words; ends with 0
  palettes  64 KB around the stack pointer while code from the DSP runs: 16 longs (the
            colour twice; 14 used) for each light level that a texture is seen in
  where     by texture: its address in the DSP less 64, 0 X or 1 Y, and where its
            palette for level 0 is or would be, seen from the stack pointer
  textures  how many
  cells     by cell the ship may enter: offset of its record, else 0
  tour, n   the way flown by itself, TOUR_RATE places a second
  test, n   run.py's places
A place: eye (3 longs, 1/1024 unit), cell (word), the ship's right, up and forward
(9 words, 1 = 16384), 32 bytes.
A cell: centre (3 longs), then two counts (words) and that many
  ways out: normal (3 words, inwards), cell behind, distance (long), and how far the
            eye has to stay away (long): a way seen edge on leads nowhere, and most
            have corners that do not lie in one plane
  walls:    normal (3 words), corners (word, + 256 if it is this cell's and not a
            neighbour's), distance (long), then for each edge its normal in the
            wall's plane, inwards (3 words), 0, distance
Distances and places in a cell are in 1/256 unit from its centre, times 16384.
"""
import collections
import hashlib
import inspect
import math
import multiprocessing
import os
import pickle
import random
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import convert                                                          # noqa: E402
import refrender                                                        # noqa: E402
from scene import hog, sub, dot, cross, norm, mean                      # noqa: E402

LEVELS = 34
STACK = 32768                   # in the palettes' 64 KB; below it, for interrupts:
STACK_BYTES = 2048
COLOURS = 14
UNIT = convert.UNIT
VIEW = .75 * 200 / 240          # x' and z' of 256x200, as the benchmark's
TOUR_RATE = 50                  # places a second
TOUR_SPEED = 20                 # units a second

# dsp.asm's memory (the same names there)
X_RECORDS, X_RECORDS_END = 0x0800, 0x1569
X_TEXTURES, X_END = 0x1569, 0x3ea9
Y_VERTS, Y_VERTS_END = 0x0900, 0x10e0
Y_TEXTURES, Y_END = 0x10e0, 0x4000
TEX_WORDS = 11 * 64
SLOTS_X = (X_END - X_TEXTURES) // TEX_WORDS
SLOTS_Y = (Y_END - Y_TEXTURES) // TEX_WORDS
MAX_CELLS = 90
Y_RECIP = 0x01ec
VERTEX = 7                      # stamp, seen from the eye (3), in the level (3)

AROUND = [((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((-1, 0, 0), (0, 1, 0), (0, 0, -1)),
          ((0, 0, -1), (0, 1, 0), (1, 0, 0)), ((0, 0, 1), (0, 1, 0), (-1, 0, 0)),
          ((1, 0, 0), (0, 0, -1), (0, 1, 0)), ((1, 0, 0), (0, 0, 1), (0, -1, 0))]


class Level:
    def __init__(self, disk, game, name):
        self.data = refrender.Data(disk)
        h = hog(os.path.join(game, "DESCENT.HOG"))
        self.verts, self.segs = convert.read_level(h[name + ".rdl"])
        reactor = next(i for i, s in enumerate(self.segs) if s["special"] == 3)
        self.way = convert.route(self.segs, 0, reactor)

    def quad(self, cell, side):
        return [self.verts[v] for v in convert.side_quad(self.segs[cell], side)]

    def doors(self):
        """Sides with a door on the way: open, as in the benchmark."""
        out = set()
        for a, b in zip(self.way, self.way[1:]):
            out |= {(x, self.segs[x]["kids"].index(y)) for x, y in ((a, b), (b, a))}
        return out


def place_words(eye, right, up, fwd, cell):
    m = [round(c * 16384) for r in (right, up, fwd) for c in r]
    return [round(c * UNIT) for c in eye], [max(-16384, min(16384, c)) for c in m], cell


def as_path(place):
    """A place as refrender's camera, from the numbers the Falcon has."""
    eye, m, cell = place
    k = (.75, 1.0, .75)          # refrender scales the 200 rows itself
    return tuple([c & 0xffffff for c in eye] + [convert.q23(c / 16384 * k[i // 3]) for i, c in enumerate(m)] + [cell])


LEVEL = None


def look(job):
    """What n places in a cell show, looking all round: cells, and per face the pixels."""
    cell, n, seed = job
    data, segs, verts = LEVEL.data, LEVEL.segs, LEVEL.verts
    rnd = random.Random(seed * 7919 + cell)
    corners = [verts[v] for v in segs[cell]["verts"]]
    c = convert.centre(verts, segs[cell])
    points = [c] + [tuple(c[k] + .85 * (v[k] - c[k]) for k in range(3)) for v in corners]
    while len(points) < n:
        w = [math.log(rnd.random()) ** 2 for _ in corners]          # many near corners
        t = sum(w)
        points.append(tuple(.97 * sum(a * v[k] for a, v in zip(w, corners)) / t + .03 * c[k] for k in range(3)))
    cells, faces = set(), collections.Counter()
    for p in points:
        if not convert.inside(verts, segs[cell], p):
            continue
        for right, up, fwd in AROUND:
            data.path[0] = as_path(place_words(p, right, up, fwd, cell))
            queue, windows, build = refrender.walk(data, 0, 0)
            cells.update(queue)
            for k in queue:
                x0, y0, x1, y1 = windows[k]
                for i, (kind, _, vofs, att, _) in enumerate(data.segment(k)):
                    pts = build(vofs, att) if kind == "face" else None
                    if not pts:
                        continue
                    xs, ys = [a[0] for a in pts], [a[1] for a in pts]
                    if (max(x0, math.ceil(min(xs))) >= min(x1, math.ceil(max(xs)))
                            or max(y0, math.ceil(min(ys))) >= min(y1, math.ceil(max(ys)))):
                        continue
                    for plane in (lambda a: a[0] - x0, lambda a: x1 - a[0], lambda a: a[1] - y0, lambda a: y1 - a[1]):
                        pts = refrender.clip(pts, plane)
                        if len(pts) < 3:
                            break
                    faces[k, i] += 1 + (abs(refrender.area(pts)) / 2 if len(pts) >= 3 else 0)
    return cell, cells, faces


class Area:
    """The cells the ship may enter, and what they show."""

    def __init__(self, level, disk):
        global LEVEL
        LEVEL = level
        self.level = level
        data = level.data
        # textures that are the same picture are one
        same, self.alias = {}, {}
        for t in range(len(data.tex) // 16384):
            self.alias[t] = same.setdefault(data.tex[t * 16384:t * 16384 + 16384], t)
        # what can be seen from where takes a minute of eight cores: kept beside the level
        key = hashlib.sha256(open(os.path.join(disk, "LEVEL.DSP"), "rb").read() + inspect.getsource(look).encode()
                             + repr((VIEW, AROUND)).encode()).hexdigest()
        kept = os.path.join(disk, "seen.pickle")
        known = pickle.load(open(kept, "rb")) if os.path.exists(kept) else {}
        if known.get("key") != key:
            known = {"key": key}
        with multiprocessing.get_context("fork").Pool() as pool:
            got = {}

            def views(jobs):
                new = [j for j in jobs if j not in known]
                for j, v in zip(new, pool.imap(look, new)):
                    known[j] = v
                return [known[j] for j in jobs]

            def add(cells, n):
                for cell, seen, faces in views([(c, n, 1) for c in cells if c not in got]):
                    got[cell] = seen, faces

            # of a larger level only the way's first cells
            full, level.way = level.way, []
            for i in range(0, len(full), 8):
                add(full[i:i + 8], 60)
                while len(level.way) < min(i + 8, len(full)):
                    if not self.fits(self.size([got[k] for k in full[:len(level.way) + 1]])):
                        break
                    level.way.append(full[len(level.way)])
                if len(level.way) < min(i + 8, len(full)):
                    break
            print("%d of the %d cells to the reactor" % (len(level.way), len(full)))
            self.enter = list(level.way)
            while True:
                beside = {k for c in self.enter for s, k in enumerate(level.segs[c]["kids"])
                          if k >= 0 and k not in self.enter and level.segs[c]["walls"][s] == -1}
                add(beside, 60)
                fits = [(z["words"], z["textures"], c) for c in beside
                        for z in [self.size([got[k] for k in self.enter + [c]])] if self.fits(z)]
                if not fits:
                    break
                self.enter.append(min(fits)[2])
            # and now thoroughly: a face left out would be a hole
            while True:
                seen = views([(c, 80, s) for c in self.enter for s in range(2, 8)])
                z = self.size([v[1:] for v in seen] + [got[c] for c in self.enter])
                if self.fits(z) or len(level.way) < 3:
                    break
                # more than it seemed: without the cell that came last, or the way's end
                if len(self.enter) > len(level.way):
                    self.enter.pop()
                else:
                    level.way.pop()
                    self.enter = list(level.way)
        with open(kept, "wb") as f:
            pickle.dump(known, f)
        seen += [(c, *got[c]) for c in self.enter]
        self.pixels = collections.Counter()
        cells = set()
        for _, c, f in seen:
            cells |= c
            self.pixels.update(f)
        self.cells = self.enter + sorted(cells - set(self.enter))       # the ship's come first
        self.number = {c: i for i, c in enumerate(self.cells)}
        z = self.size([(cells, self.pixels)])
        if not self.fits(z):
            raise SystemExit("the area does not fit the DSP: %s" % z)
        print("the ship may enter %d cells and sees %d: %d faces, %d ways, %d vertices, %d textures"
              % (len(self.enter), len(cells), z["faces"], z["ways"], z["vertices"], z["textures"]))
        print("  %d words of cells in X (%d fit), %d of vertices in Y (%d fit), %d textures fit"
              % (z["words"], X_RECORDS_END - X_RECORDS, z["vertices"] * VERTEX, Y_VERTS_END - Y_VERTS, SLOTS_X + SLOTS_Y))

    def size(self, seen):
        cells, faces = set(), set()
        for c, f in seen:
            cells |= c
            faces |= set(f)
        textures, vertices, ways = set(), set(), 0
        for c in cells:
            for i, (kind, x, vofs, _, _) in enumerate(self.level.data.segment(c)):
                if kind == "portal":
                    ways += x in cells
                    vertices.update(vofs if x in cells else ())
                elif (c, i) in faces:
                    textures.add(self.alias[x])
                    vertices.update(vofs)
        return {"cells": len(cells), "faces": len(faces), "ways": ways, "textures": len(textures),
                "vertices": len(vertices), "words": 2 * len(cells) + 9 * len(faces) + 3 * ways}

    @staticmethod
    def fits(z):
        return (z["cells"] <= MAX_CELLS and z["textures"] <= SLOTS_X + SLOTS_Y
                and z["words"] <= X_RECORDS_END - X_RECORDS and z["vertices"] * VERTEX <= Y_VERTS_END - Y_VERTS)


# ---- textures ----------------------------------------------------------------
def rgb(c):
    return ((c >> 11) * 255 / 31, (c >> 5 & 63) * 255 / 63, (c & 31) * 255 / 31)


def fourteen(data, texture):
    """The 64 x 64 colour numbers, and which of the game's colours each number is for,
    with how often: the mean of those is taken at every light level."""
    tex = data.tex
    texels = b"".join(tex[texture * 16384 + 256 * y:texture * 16384 + 256 * y + 64] for y in range(64))
    count = collections.Counter(texels)
    full = {i: rgb(data.shade[31 * 256 + i]) for i in count}
    if len(count) <= COLOURS:
        groups = [[i] for i in sorted(count)]
    else:
        dist = lambda a, b: 2 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2
        centres = [full[count.most_common(1)[0][0]]]
        while len(centres) < COLOURS:
            centres.append(full[max(count, key=lambda i: count[i] ** .5 * min(dist(full[i], c) for c in centres))])
        for _ in range(30):
            groups = [[] for _ in centres]
            for i in count:
                groups[min(range(len(centres)), key=lambda j: dist(full[i], centres[j]))].append(i)
            centres = [tuple(sum(full[i][k] * count[i] for i in g) / sum(count[i] for i in g) for k in range(3))
                       if g else c for g, c in zip(groups, centres)]
    number = {i: j for j, g in enumerate(groups) for i in g}
    return [number[t] for t in texels], [[(i, count[i]) for i in g] for g in groups]


def palette(data, groups, level):
    out = []
    for g in groups:
        n = sum(c for _, c in g) or 1
        m = [sum(rgb(data.shade[level * 256 + i])[k] * c for i, c in g) / n for k in range(3)]
        out.append(int(m[0] * 31 / 255 + .5) << 11 | int(m[1] * 63 / 255 + .5) << 5 | int(m[2] * 31 / 255 + .5))
    return out + [0] * (16 - len(out))


def texture_words(texels):
    """Column of words after column of words, 64 rows each, six texels to a word.  The
    first of a word is brought down by a multiplication by -1, so it lies negated."""
    out = []
    for word in range(11):
        for y in range(64):
            w = 0
            for k in range(6):
                c = texels[64 * y + min(63, 6 * word + k)]
                w |= (-c & 15 if k == 0 else c) << 4 * k
            out.append(w)
    return out


# ---- walls -------------------------------------------------------------------
def plane_words(n, d):
    """Normal and distance as the 68030 multiplies them (places in 1/256 unit)."""
    w = [round(c * 16384) for c in n]
    return struct.pack(">3h", *w), round(d * 256 * 16384)


def cell_record(area, cell):
    level = area.level
    c = [round(v * UNIT) for v in convert.centre(level.verts, level.segs[cell])]
    centre = [v / UNIT for v in c]
    rel = lambda p: tuple(p[k] - centre[k] for k in range(3))
    assert max(abs(a) for v in level.segs[cell]["verts"] for a in rel(level.verts[v])) < 120     # 1/256 unit in a word
    outs, walls, bends = [], [], area.bends
    opened = level.doors()

    def sides(k):
        for s, kid in enumerate(level.segs[k]["kids"]):
            is_open = kid >= 0 and (level.segs[k]["walls"][s] == -1 or (k, s) in opened)
            yield s, kid if is_open and kid in area.enter else None

    near = [cell] + [kid for _, kid in sides(cell) if kid is not None]
    for k in near:
        for s, kid in sides(k):
            q = [rel(p) for p in level.quad(k, s)]
            n = norm(cross(sub(q[2], q[0]), sub(q[3], q[1])))
            if kid is not None:
                if k == cell:
                    head, d = plane_words(n, dot(n, mean(q)))
                    bend = max(abs(dot(sub(p, mean(q)), n)) for p in q)
                    bends.append(bend)
                    outs.append(head + struct.pack(">hii", area.number[kid], d, round((.2 + bend) * 256) * 16384))
                continue
            flat = abs(dot(sub(q[3], q[0]), norm(cross(sub(q[1], q[0]), sub(q[2], q[0]))))) <= .05
            for poly in [q] if flat else [q[:3], [q[0], q[2], q[3]]]:
                m = n if flat else norm(cross(sub(poly[1], poly[0]), sub(poly[2], poly[0])))
                head, d = plane_words(m, dot(m, mean(poly)))
                wall = head + struct.pack(">hi", len(poly) + 256 * (k == cell), d)
                for i, a in enumerate(poly):
                    e = norm(cross(m, sub(poly[(i + 1) % len(poly)], a)))
                    assert dot(sub(mean(poly), a), e) > 0, (cell, k, s)
                    head, d = plane_words(e, dot(e, a))
                    wall += head + struct.pack(">hi", 0, d)
                walls.append(wall)
    return struct.pack(">3i2h", *c, len(outs), len(walls)) + b"".join(outs) + b"".join(walls)


def solid_walls(area, cell):
    """The polygons that stop the ship, of a cell and those beside it, for run.py."""
    level, opened, out = area.level, area.level.doors(), []
    for k in [cell] + [k for k in level.segs[cell]["kids"] if k in area.enter]:
        for s, kid in enumerate(level.segs[k]["kids"]):
            is_open = kid >= 0 and (level.segs[k]["walls"][s] == -1 or (k, s) in opened) and kid in area.enter
            if not is_open and (k == cell or not beyond(level, cell, k)):
                q = level.quad(k, s)
                out += [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]
    return out


def beyond(level, cell, k):
    """Is k behind something shut, seen from the cell?"""
    s = level.segs[cell]["kids"].index(k)
    return level.segs[cell]["walls"][s] != -1 and (cell, s) not in level.doors()


def away(p, tri):
    """How far p is from a triangle."""
    a, b, c = tri
    n = norm(cross(sub(b, a), sub(c, a)))
    d = dot(sub(p, a), n)
    q = tuple(p[k] - d * n[k] for k in range(3))
    if all(dot(cross(sub(v, u), sub(q, u)), n) >= 0 for u, v in ((a, b), (b, c), (c, a))):
        return abs(d)
    best = 1e9
    for u, v in ((a, b), (b, c), (c, a)):
        e = sub(v, u)
        t = max(0, min(1, dot(sub(p, u), e) / (dot(e, e) or 1)))
        best = min(best, math.dist(p, tuple(u[k] + t * e[k] for k in range(3))))
    return best


# ---- ways --------------------------------------------------------------------
def tour(level):
    """From the start to the reactor at TOUR_SPEED, looking about, banking in turns."""
    verts, segs, way = level.verts, level.segs, level.way
    points = []
    for i, s in enumerate(way):
        points.append(convert.centre(verts, segs[s]))
        if i + 1 < len(way):
            points.append(mean(level.quad(s, segs[s]["kids"].index(way[i + 1]))))
    step = TOUR_SPEED / TOUR_RATE
    p = convert.spline(points, step)
    # a ship has weight: round the corners of place and view
    def smooth(v, r):
        out = []
        for i in range(len(v)):
            k = min(r, i, len(v) - 1 - i)
            out.append(tuple(sum(a[j] for a in v[i - k:i + k + 1]) / (2 * k + 1) for j in range(3)))
        return out
    p = smooth(p, 5)
    ahead = int(22 / step)
    aims = smooth([norm(sub(p[min(i + ahead, len(p) - 1)], p[i])) if i + 5 < len(p) else (0, 0, 0)
                   for i in range(len(p))], 20)
    out, up, at, outside, bank = [], (0.0, 1.0, 0.0), way[0], 0, 0.0
    for i, eye in enumerate(p[:-ahead // 2]):
        t = i / TOUR_RATE
        fwd = norm(aims[i])
        right = norm(cross(up, fwd))
        level_up = cross(fwd, right)
        up = norm(tuple(.98 * level_up[j] + .02 * (j == 1) for j in range(3)))
        turn = dot(norm(aims[min(i + 15, len(aims) - 30)]), right)
        bank += .06 * (max(-.45, min(.45, 1.1 * turn)) - bank)
        yaw, pitch = math.radians(16) * math.sin(t * 2 * math.pi / 7), math.radians(7) * math.sin(t * 2 * math.pi / 11)
        f = norm(tuple(fwd[j] * math.cos(yaw) + right[j] * math.sin(yaw) for j in range(3)))
        r = norm(cross(level_up, f))
        u = cross(f, r)
        f, u = (tuple(f[j] * math.cos(pitch) + u[j] * math.sin(pitch) for j in range(3)),
                tuple(u[j] * math.cos(pitch) - f[j] * math.sin(pitch) for j in range(3)))
        r, u = (tuple(r[j] * math.cos(bank) - u[j] * math.sin(bank) for j in range(3)),
                tuple(u[j] * math.cos(bank) + r[j] * math.sin(bank) for j in range(3)))
        eye, at, ok = settle(level, eye, at, way)
        outside += not ok
        out.append(place_words(eye, r, u, f, at))
    if outside:
        raise SystemExit("the tour leaves the level %d times" % outside)
    return out


def settle(level, eye, at, cells):
    """The cell the eye is in, and the eye a little inside it: a way out seen edge on
    would lead nowhere."""
    best = max([at] + [k for k in cells if k != at], key=lambda k: (min(.25, convert.depth(level.verts, level.segs[k], eye)), k == at))
    for _ in range(30):
        d = convert.depth(level.verts, level.segs[best], eye)
        if d >= .25:
            break
        c = convert.centre(level.verts, level.segs[best])
        n = norm(sub(c, eye))
        eye = tuple(eye[j] + .05 * n[j] for j in range(3))
    return eye, best, d >= .2


def anywhere(area, count, seed=5):
    """Places all over the area, turned at random, at least the ship's distance from walls."""
    rnd, out = random.Random(seed), []
    level = area.level
    while len(out) < count:
        cell = rnd.choice(area.enter)
        corners = [level.verts[v] for v in level.segs[cell]["verts"]]
        w = [-math.log(rnd.random()) for _ in corners]
        eye = tuple(sum(a * v[k] for a, v in zip(w, corners)) / sum(w) for k in range(3))
        if convert.depth(level.verts, level.segs[cell], eye) < 2:
            continue
        f = norm(tuple(rnd.gauss(0, 1) for _ in range(3)))
        r = norm(cross(norm(tuple(rnd.gauss(0, 1) for _ in range(3))), f))
        out.append(place_words(eye, r, cross(f, r), f, cell))
    return out


# ---- the file ----------------------------------------------------------------
def build(game, out, name="level01"):
    disk = os.path.join(out, "level")
    argv, sys.argv = sys.argv, ["convert.py", os.path.join(game, "DESCENT.HOG"), os.path.join(game, "DESCENT.PIG"), disk,
                                "--level", name]
    convert.main()
    sys.argv = argv
    level = Level(disk, game, name)
    data = level.data
    area = Area(level, disk)

    # the most shown textures into X, whose loads never meet a program fetch
    share = collections.Counter()
    for (c, i), n in area.pixels.items():
        kind = list(data.segment(c))[i]
        share[area.alias[kind[1]]] += n
    order = [t for t, _ in share.most_common()]
    slot = {t: i for i, t in enumerate(order)}
    print("  textures by pixels shown: " + ", ".join("%d: %.2f%%" % (t, 100 * n / sum(share.values()))
                                                      for t, n in share.most_common()[-6:]) + " are the last six")

    x, y = {}, {}
    vertex = {}
    y_verts = []

    def corner(v):
        if v not in vertex:
            vertex[v] = VERTEX * len(vertex)
            y_verts.extend([0, 0, 0, 0] + [a & 0xffffff for a in data.vertex(v)])
        return vertex[v]

    records, table = [], []
    for c in area.cells:
        ways, faces = [], []
        raw = data.x[0x100 + c]
        a = raw & 0xffff
        for i, (kind, k, vofs, _, _) in enumerate(data.segment(c)):
            size = 3 if kind == "portal" else 9
            word = [data.x[a + j] for j in range(size)]
            a += size
            if kind == "portal" and k in area.number or kind == "face" and (c, i) in area.pixels:
                v = [corner(o) for o in vofs]
                v += [v[-1]] * (4 - len(v))
                v = [v[0] | v[1] << 12, v[2] | v[3] << 12]
                if kind == "portal":
                    ways.append([area.number[k]] + v)
                else:
                    faces.append([len(vofs) | slot[area.alias[k]] << 8] + v + word[3:])
        table.append((ways, faces))
    at = X_RECORDS + 2 * len(area.cells)
    heads = []
    for ways, faces in table:
        for group in (ways, faces):
            heads.append(at | len(group) << 16)
            for r in group:
                records += r
                at += len(r)
    assert at <= X_RECORDS_END and len(y_verts) <= Y_VERTS_END - Y_VERTS

    loads = [(1, 0, [(0x2CC0 + n) << 8 for n in range(16)]),            # move.l Rn,(a6)+
             (2, 0, [(0x3CC0 + n) << 8 for n in range(16)]),            # move.w Rn,(a6)+
             (2, 0x40, [1 << 23 >> 4 * (c % 6) for c in range(64)]),
             (2, Y_RECIP, [0, 0x7fffff] + [(1 << 23) // n for n in range(2, 17)]),
             (1, X_RECORDS, heads + records),
             (2, Y_VERTS, y_verts)]
    block, at, where, error = bytearray(65536), 0, [], []
    light = {}
    for c, i in area.pixels:
        _, t, _, att, _ = list(data.segment(c))[i]
        lo, hi = light.get(area.alias[t], (LEVELS, 0))
        # (rounding may take a corner's light to the next level)
        light[area.alias[t]] = (min(lo, max(0, int(min(a[2] for a in att)) - 1)),
                                max(hi, min(LEVELS - 1, int(max(a[2] for a in att)) + 1)))
    pictures = {}
    for t in order:
        texels, groups = fourteen(data, t)
        i = slot[t]
        space, base = (1, X_TEXTURES + i * TEX_WORDS) if i < SLOTS_X else (2, Y_TEXTURES + (i - SLOTS_X) * TEX_WORDS)
        loads.append((space, base, texture_words(texels)))
        colours = [palette(data, groups, l) for l in range(LEVELS)]
        lo, hi = light[t]
        size = 64 * (hi - lo + 1)
        if at < STACK and at + size > STACK - STACK_BYTES:
            at = STACK
        if at + size > 65536 - 4:
            raise SystemExit("the palettes need more than 64 KB")
        # rows count from 64; the return address lies on the stack
        where += [base - 64, space - 1, at - 64 * lo - (STACK - 4) & 0xffff]
        for row in colours[lo:hi + 1]:
            block[at:at + 64] = struct.pack(">16I", *(c << 16 | c for c in row))
            at += 64
        pictures[t] = texels, colours
        e = 0
        for y0 in range(64):
            for x0 in range(64):
                p, q = rgb(data.shade[31 * 256 + data.tex[t * 16384 + 256 * y0 + x0]]), rgb(colours[31][texels[64 * y0 + x0]])
                e += sum((a - b) ** 2 for a, b in zip(p, q))
        error.append((e / 4096 / 3) ** .5)
    print("  14 colours a texture: rms error %.1f of 255 on average, %.1f at worst" % (sum(error) / len(error), max(error)))

    places = {"tour": tour(level)}
    camera = convert.camera_path(level.verts, level.segs, level.way, 300)       # the benchmark's
    places["test"] = ([place_words(eye, r, u, f, c) for eye, r, u, f, c in camera] + anywhere(area, 300)
                      + places["tour"][::max(1, len(places["tour"]) // 100)][:100])
    print("tour: %d places, %.0f s" % (len(places["tour"]), len(places["tour"]) / TOUR_RATE))

    blob = bytearray(64)
    offset = {}

    def put(name, b):
        while len(blob) & 3:
            blob.append(0)
        offset[name] = len(blob)
        blob.extend(b)

    put("loads", b"".join(struct.pack(">3I%dI" % len(w), s, a, len(w), *w) for s, a, w in loads) + bytes(4))
    put("palettes", block)
    put("where", struct.pack(">%dI" % len(where), *where))
    area.bends = []
    cells = [cell_record(area, c) for c in area.enter]
    print("ways out: %d, %d with corners out of their plane by more than .1 unit, %.2f at most"
          % (len(area.bends), sum(b > .1 for b in area.bends), max(area.bends)))
    first = len(blob) + 4 * MAX_CELLS
    starts = []
    for c in cells:
        assert not len(c) & 1
        starts.append(first)
        first += len(c)
    put("cells", struct.pack(">%dI" % MAX_CELLS, *(starts + [0] * (MAX_CELLS - len(starts)))) + b"".join(cells))
    for name in ("tour", "test"):
        put(name, b"".join(struct.pack(">3ih9h", *e, area.number[c], *m) for e, m, c in places[name]))
    head = [offset["loads"], offset["palettes"], offset["where"], len(order), offset["cells"],
            offset["tour"], len(places["tour"]), offset["test"], len(places["test"])]
    blob[:4 + 4 * len(head)] = b"DFL1" + struct.pack(">%dI" % len(head), *head)
    with open(os.path.join(out, "FLIGHT.DAT"), "wb") as f:
        f.write(blob)
    print("FLIGHT.DAT: %d bytes; palettes up to %d of 65532" % (len(blob), at))

    # for run.py: the same places with the level's own cell numbers, and the pictures
    with open(os.path.join(out, "reference.pickle"), "wb") as f:
        pickle.dump({"test": [as_path(p) for p in places["test"]], "alias": area.alias, "textures": pictures,
                     "faces": set(area.pixels), "cells": area.cells, "segs": level.segs, "verts": level.verts,
                     "solid": {c: solid_walls(area, c) for c in area.enter}}, f)


def dsp(lod, out):
    """Dsp_ExecBoot's 512 words, and the rest as Y memory (the same RAM)."""
    mem, space, a = {}, None, 0
    for line in open(lod):
        if line.startswith("_"):
            f = line.split()
            space = f[0] == "_DATA" and f[1]
            a = int(f[2], 16) if space else 0
            if space and space != "P":
                raise SystemExit("%s: only P memory can be loaded" % lod)
        elif space:
            for w in line.split():
                mem[a] = int(w, 16)
                a += 1
    top = max(mem)
    if not 0x200 <= top < Y_VERTS:
        raise SystemExit("the DSP program ends at P:$%x, it has to stay below $%x" % (top, Y_VERTS))
    inside = max(a for a in mem if a < 0x200)
    with open(os.path.join(out, "flight_dsp.bin"), "wb") as f:
        f.write(b"".join(mem.get(i, 0).to_bytes(3, "big") for i in range(0x200)))
        f.write(b"".join(struct.pack(">I", mem.get(i, 0)) for i in range(0x200, top + 1)))
    with open(os.path.join(out, "flight_dsp.i"), "w") as f:
        f.write("; Written by data.py\nDSP_REST\tequ\t%d\n" % (top - 0x1ff))
    print("DSP program: P:$%x of $1ff on the chip, P:$%x of $%x" % (inside, top, Y_VERTS - 1))


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5) or sys.argv[1] not in ("build", "dsp"):
        raise SystemExit(__doc__)
    (build if sys.argv[1] == "build" else dsp)(*sys.argv[2:])
