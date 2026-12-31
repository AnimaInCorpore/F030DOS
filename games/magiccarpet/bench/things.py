"""Magic Carpet's things (trees, creatures, balls ...) as CARPET.EXE (CD of 1994) draws them.

`Things` follows the program's routines at 0x205600 (choice, place, size) and 0x203d60 (pixels), MC94_1:1c600 and
MC94_1:1ad60 in ../analysis/functions/sprites.md, and 0x201580, which makes the lines for a leaning view.
Left out: the ways of mixing with the ground (Things.mixed says for which kinds).

A thing is (flags, next, previous, x, y, z, kind, direction, step): what record_flight.py keeps of each.
"""
import collections
import os
import struct
import sys

import land

THINGS, KINDS, KIND, ROOM = 0x7463, 0x25e678, 14, 0xa4         # in the state; the kinds of pictures
WAYS5, WAYS3, BARE = 0x25af54, 0x25af64, 0x25a930       # BARE: types of ground without shadows
HIDDEN, NEAREST = 0x21, 0x40
MANY, SMALL = 30, 48                    # far trees: things of a kind that make it worth while, and the largest size
UPRIGHT = {0x15} | set(range(0x16, 0x25))


def film(raw, at, w, h):
    """The pictures of a film: the first one, then as each step changes it (FLC; only its blocks of type 7 count, others
    do not occur or are skipped).  DOS: MC94_1:3c9f0, 40dfd, 40e88, 40f71; record: ../analysis/functions/sprites.md#3be50"""
    picture, (steps, _) = bytearray(raw[6:6 + w * h]), struct.unpack_from("<HI", raw, at)
    out, at = [bytes(picture)], at + 6
    for _ in range(steps):
        size, magic, blocks = struct.unpack_from("<IHH", raw, at)
        assert magic == 0xf1fa
        block = at + 16
        for _ in range(blocks):
            length, kind = struct.unpack_from("<IH", raw, block)
            if kind == 7:
                (lines,), p, y = struct.unpack_from("<H", raw, block + 6), block + 8, 0
                while lines:
                    n, p = struct.unpack_from("<H", raw, p)[0], p + 2
                    if n >> 14 == 3:
                        y += 0x10000 - n
                    elif n >> 14 == 2:
                        picture[y * w + w - 1] = n & 255
                    else:
                        x = y * w
                        for _ in range(n):
                            x, k, p = x + raw[p], struct.unpack_from("<b", raw, p + 1)[0], p + 2
                            new = raw[p:p + 2 * k] if k >= 0 else raw[p:p + 2] * -k
                            picture[x:x + len(new)] = new
                            x, p = x + len(new), p + (2 * k if k >= 0 else 2)
                        y, lines = y + 1, lines - 1
            block += length
        assert len(picture) == w * h
        out.append(bytes(picture))
        at += size
    assert out.pop() == out[0]                  # every film ends as it began
    return out


def pictures(game):
    """(width, height, steps of its film: bytes, 0 = nothing) of the game's 529 pictures, unpacked when asked for."""
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "re"))
    import decompress_rnc
    with open(os.path.join(game, "DATA", "TMAPS.TAB"), "rb") as f:
        table = [e for e in struct.iter_unpack("<IIH", f.read())]
    with open(os.path.join(game, "DATA", "TMAPS.DAT"), "rb") as f:
        data = f.read()
    kept = {}

    def one(n):
        if n not in kept:
            raw = data[table[n][1]:table[n + 1][1]]
            if raw[:3] == b"RNC":
                raw = decompress_rnc.unpack(raw)
                raw = raw if isinstance(raw, (bytes, bytearray)) else raw[0]
            w, h = struct.unpack_from("<2H", raw, 2)
            kept[n] = w, h, film(raw, 6 + w * h, w, h) if raw[0] & 1 else [bytes(raw[6:6 + w * h])]
        return kept[n]
    return one


class Things:
    def __init__(self, level, game):
        self.level, self.picture = level, pictures(game)
        m = level.memory
        self.kinds = [struct.unpack_from("<HIHHBBBB", m, KINDS - land.LOW + KIND * k) for k in range(400)]
        self.ways5, self.ways3, self.bare = (m[a - land.LOW:a - land.LOW + n] for a, n in ((WAYS5, 16), (WAYS3, 16), (BARE, 256)))
        self.small = ()
        self.list, self.steps = [], {}          # of the films: picture -> step, 0 if it is not there

    def start(self):
        """The things of the recorded level."""
        state = self.level.state
        if len(state) < land.STATE_BYTES:
            raise SystemExit("level.mem has no things in it: it was recorded by an earlier version, delete it")
        self.put([struct.unpack_from("<I2H", state, a + 0x10) + struct.unpack_from("<2H2h", state, a + 0x48)[:3]
                  + struct.unpack_from("<h", state, a + 0x56) + struct.unpack_from("<H", state, a + 0x1e) + (state[a + 0x58],)
                  for a in range(THINGS, THINGS + 1000 * ROOM, ROOM)])

    def put(self, things):
        """The first thing of each cell: one that is in a list and has nobody before it."""
        self.list, self.first = things, {}
        for n, t in enumerate(things):
            if n and t[0] & 4 and not t[2]:
                self.first[(t[4] >> 8) << 8 | t[3] >> 8] = n
        self.small = self.many()

    def look(self, thing, eye):
        """Number of the picture and whether it is mirrored: from where the thing is seen."""
        first, how = self.kinds[thing[6]][0], self.kinds[thing[6]][6]
        way = ((thing[7] - eye["yaw"]) >> 3 & 0xf0) >> 4
        if how in (0, 1, 0x15):
            return first, False
        if how == 0x11:
            return (first + way, False) if way < 8 else (first + 15 - way, True)
        if how == 0x12:
            return first + way, False
        if how == 0x13:
            return first + self.ways5[way], way >= 8
        if how == 0x14:
            return first + self.ways3[way], way >= 8
        return first + thing[8], False

    def mixed(self, thing):
        return self.kinds[thing[6]][4] not in (0, 1)

    def many(self):
        """The kinds that the level has many of, always with the same picture: trees."""
        kinds = collections.Counter(t[6] for t in self.list if t[0] & 4 and not t[0] & HIDDEN)
        return [k for k, n in sorted(kinds.items()) if n >= MANY and self.kinds[k][6] in (0, 1)]

    def ground(self, x, y):
        """Height of the ground at a place, on the triangle that is drawn there (0x24ae00)."""
        cx, cy, fx, fy = x >> 8 & 255, y >> 8 & 255, x & 255, y & 255
        a, b, c, d = (self.level.height[(cy + j & 255) << 8 | cx + i & 255] for j, i in ((0, 0), (0, 1), (1, 0), (1, 1)))
        if cx + cy & 1:
            if fx + fy < 256:
                return a * 32 + ((b - a) * fx + (c - a) * fy >> 3)
            return c * 32 + ((d - c) * fx + (b - d) * (255 - fy) >> 3)
        if fx > fy:
            return a * 32 + ((b - a) * fx + (d - b) * fy >> 3)
        return a * 32 + ((d - c) * fx + (c - a) * fy >> 3)

    def placed(self, thing, eye, shadow=False):
        """DOS: MC94_1:1c600; record: ../analysis/functions/sprites.md#1c600
        How a thing or its shadow lies in the picture: number, mirrored, upright, X, Y, width, height, light row; or None."""
        level = self.level
        flags, _, _, x, y, z, kind, _, _ = thing
        first, _, _, tall, mix, _, how, _ = self.kinds[kind]
        if flags & HIDDEN or shadow and (mix or how in UPRIGHT and how != 0x15):
            return None
        dx, dy = (((v + 0x8000) & 0xffff) - 0x8000 for v in (x - eye["x"], eye["y"] - y))
        sn, cs = level.sine[eye["yaw"]], level.sine[eye["yaw"] + 512]
        side, ahead = cs * dx - sn * dy >> 16, cs * dy + sn * dx >> 16
        d = side * side + ahead * ahead
        if ahead <= NEAREST or d >= land.FAR:
            return None
        light = 32 if d <= land.FOG else 0 if d >= land.FOG_END else (land.FOG_END - d) * 32 // (land.FOG_END - land.FOG)
        s, quotient = land.scale(eye), land.quotient
        if shadow:
            z = self.ground(x, y)
        px, py = quotient(side * s, ahead), quotient((z - eye["z"]) * s, ahead) + (eye.get("pitch", 0) * eye["w"] >> 8)
        roll = eye["roll"] & 0x7ff
        sr, cr = level.sine[roll], level.sine[roll + 512]
        X, Y = eye["w"] // 2 + (px * cr - py * sr >> 16), eye["h"] // 2 - (px * sr + py * cr >> 16)
        number, mirrored = self.look(thing, eye)
        w, h, _ = self.picture(number)
        high = tall * s // ahead
        wide = w * high // h
        if not shadow:
            return number, mirrored, how in UPRIGHT, X, Y, wide + 1, high + 1, light
        return (number, mirrored, None, X, Y, wide, high >> 2, 32 + (light >> 2)) if wide > 0 and high > 3 else None

    def rows(self, placed, eye):
        """DOS: MC94_1:1ad60; record: ../analysis/functions/sprites.md#1ad60
        What a thing or a shadow covers, row by row: a list of (offset in the picture, y, x) for each, clipped."""
        number, mirrored, upright, X, Y, wide, high, _ = placed
        w, h, _ = self.picture(number)
        sine, roll, W, H = self.level.sine, eye["roll"] & 0x7ff, eye["w"], eye["h"]
        if upright:
            half = wide + high >> 2
            X += (-(sine[roll] * half >> 16)) - half
            Y += (-(sine[roll + 512] * half >> 16)) - half
            across, down = land.quotient((-w if mirrored else w) << 16, wide), (h << 16) // high
            for r in range(max(0, -Y), min(high, H - Y)):
                yield [((r * down >> 16) * w + (c * across >> 16), Y + r, X + c) for c in range(max(0, -X), min(wide, W - X))]
            return
        sr, cr = sine[roll], sine[roll + 512]
        if upright is None:                     # a shadow begins at the foot, with the lowest row
            X, Y = X - (wide * cr >> 17), Y - (-(wide * sr) >> 17)
        else:
            X, Y = X - ((wide * cr >> 1) + high * sr >> 16), Y - (high * cr - (wide * sr >> 1) >> 16)
        a = -roll & 0x7ff
        assert a < 0x100 or a >= 0x700, "a roll that no carpet reaches"
        left = a < 0x100                        # the view leans to the left, the horizon falls to the right
        sn, cs = abs(sr), cr
        columns, count, tan = wide * cs >> 16, (high << 16) // cs, (sn << 8) // (cs >> 8)
        if columns <= 0 or count <= 0:
            return
        down, shift = (h << 16) // count, high * sn // count
        top = Y - (X * tan >> 16) if left else Y - 1 + (X * tan >> 16)
        across = land.quotient((-w if mirrored else w) << 16, columns)
        u = -(columns - 1) * across if mirrored else 0
        for r in range(count):
            x0, line = (X << 16) + (-r if left else r) * shift >> 16, []
            for c in range(max(0, -x0), min(columns, W - x0)):
                y = top + r + ((x0 + c) * tan >> 16) * (1 if left else -1)
                if 0 <= y < H:
                    line.append((((count - 1 - r if upright is None else r) * down >> 16) * w + (u + c * across >> 16), y, x0 + c))
            yield line

    def far(self, thing, eye, shadow):
        """A far tree or its shadow as ../src/things.s, thing_small, draws it: rows as from rows (), and its light row; or
        None.  Not the original's way: the picture keeps the rows and columns that it has in a level view, and is
        placed by its foot.  In a level view it comes to the same."""
        placed = self.placed(thing, eye)
        if thing[6] not in self.small or not placed or self.ground(thing[3], thing[4]) != thing[5] or placed[6] - 1 > SMALL:
            return None
        number, _, _, X, Y, wide, high, light = placed
        w, h, _ = self.picture(number)
        roll = eye["roll"] & 0x7ff
        sr, cr = self.level.sine[roll], self.level.sine[roll + 512]
        tan, step, way = (abs(sr) << 8) // (cr >> 8), sr * cr >> 16, 1 if sr <= 0 else -1
        top = Y - (X * (tan >> 1) * way * 2 >> 16)
        if shadow:
            wide, high, light = wide - 1, high - 1 >> 2, 32 + (light >> 2)
            x0 = X - (wide >> 1) << 16
        else:
            top, x0 = top - high, (X - (wide >> 1) << 16) - high * step
        across, down, rows = (w << 16) // wide, (h << 16) // high, []
        for r in range(high):
            x, at = x0 + r * step >> 16, ((high - 1 - r if shadow else r) * down >> 16) * w
            line = [(at + (c * across >> 16), top + r + way * ((x + c) * tan >> 16), x + c) for c in range(max(0, -x), min(wide, eye["w"] - x))]
            rows.append([p for p in line if 0 <= p[1] < eye["h"]])
        return rows, light

    def draw(self, out, eye, cell, ground, colour, darker, small=False):
        """The things of a cell on ground of a type, each after its shadow: colour(number in the palette, light row),
        darker(what is there, light row).  small: the far trees as things.s has them."""
        n, w = self.first.get(cell, 0), eye["w"]
        while n:
            for shadow in (False,) if self.bare[ground] else (True, False):
                placed = self.placed(self.list[n], eye, shadow)
                if placed:
                    film, light = self.picture(placed[0])[2], placed[7]
                    picture = film[self.steps.get(placed[0], 0) % len(film)]
                    lines = small and self.far(self.list[n], eye, shadow)
                    for line in lines[0] if lines else self.rows(placed, eye):
                        for at, y, x in line:
                            if picture[at]:
                                p = y * w + x
                                out[p] = darker(out[p], light) if shadow else colour(picture[at], light)
            n = self.list[n][1]
