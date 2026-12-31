#!/usr/bin/env python3
"""LAND.DAT for the landscape test, and the DSP's program.

  data.py unpack DISC FOLDER            the game's files, from the player's CD image
  data.py record DOSBOX DISC GAME OUT N  level N of the original, running: OUT/level.mem
  data.py build OUT                     OUT/LAND.DAT and OUT/reference.pickle
  data.py dsp DSP.LOD OUT               OUT/land_dsp.bin and OUT/land_dsp.i

LAND.DAT, big endian: "MCL4", then 32-bit places of: the DSP's memory (command, address, count,
words; 0 ends), the palettes (64 light rows of 16 colours each) and their number, the map (a corner a long: the type, which only
the 68030 looks at, and 24 bits as in dsp.asm), the pictures and
their number, the sky's colour twice, the places of the pictures (x, y, z, yaw, roll, turn of the
sea, pitch), a sine table, the four quadrants, an arctangent table, the player's start (words x, y, z,
direction), the number of all places: after the flight's come some that the original was seen from;
what things.py has: the things (words: the next one in the cell, x, y, z, kind, direction, step, flags),
the cells' first ones (a word y, x of the cell and one for the thing) and their number, the kinds
(words: first picture, height; bytes: way of choosing the picture, way of mixing; a word for small ()), where a
picture is (a long each, 0 if no thing of the level can need it: words width, height, for each row the
first opaque pixel and the one after the last, then the pixels, for kinds with small pictures as colours, 0 = clear), 256 colours in 33 rows of light, the
types of ground without shadows and the two tables of pictures for a direction, the small pictures of small ().
The flags have their top bit set if the kind has small pictures and the thing stands on the ground.
"""
import json
import math
import multiprocessing
import os
import pickle
import random
import struct
import sys

import land
import things

W, H, PICTURES, SEEN = 256, 200, 300, 145
GAME = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "cd1994")
WORDS = 192                             # a tile: 6 columns of 32 words
ROOM = (0, 0x400, 0x800), (0, 0x1000, 0x3ea9), (1, 0xd48, 0x4000)      # X or Y memory for tiles
PALETTES = 32
SMALLEST, FOGGED, SMALL_TABLE = 9, 19, 1024     # small (): sizes from here on, those in the fog; bytes
PLACES = [(a, s) for s, low, top in ROOM for a in range(low, top - WORDS + 1, WORDS)]


def unpack(disc, folder):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "descent", "tools"))
    import isols
    with open(disc, "rb") as f:
        for path, at, size in isols.listing(disc):
            if path.endswith("/") or path.startswith(("PARK/", "INTRO/", "DATA/SNDS")) or ".." in path:
                continue
            out = os.path.join(folder, path)
            os.makedirs(os.path.dirname(out), exist_ok=True)
            f.seek(at * 2048)
            with open(out, "wb") as g:
                g.write(f.read(size))


def palette(game):
    """256 colours of 8 bits, from DATA/PALETTE.DAT."""
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools", "re"))
    import decompress_rnc
    raw = decompress_rnc.unpack(open(os.path.join(game, "DATA", "PALETTE.DAT"), "rb").read())
    raw = raw if isinstance(raw, (bytes, bytearray)) else raw[0]
    return [tuple(v << 2 | v >> 4 for v in raw[3 * i:3 * i + 3]) for i in range(256)]


def far(a, b):
    return 3 * (a[0] - b[0]) ** 2 + 6 * (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2


def groups_of(points, seeds=3):
    """Up to 16 groups of (colour, weight, number), k-means."""
    best = None
    for seed in range(seeds):
        dice = random.Random(seed)
        centres = [max(points, key=lambda p: p[1])[0]]
        while len(centres) < min(16, len({p[0] for p in points})):
            weight = [p[1] * min(far(p[0], c) for c in centres) for p in points]
            centres.append(dice.choices(points, weight)[0][0] if seed else points[weight.index(max(weight))][0])
        for _ in range(20):
            groups = [[] for _ in centres]
            for p in points:
                groups[min(range(len(centres)), key=lambda i: far(p[0], centres[i]))].append(p)
            new = [tuple(sum(p[0][k] * p[1] for p in g) / sum(p[1] for p in g) for k in range(3)) if g else c
                   for g, c in zip(groups, centres)]
            if new == centres:
                break
            centres = new
        error = sum(p[1] * min(far(p[0], c) for c in centres) for p in points)
        if best is None or error < best[0]:
            best = error, [g for g in groups if g], [c for g, c in zip(groups, centres) if g]
    return best[1:]


def misfit(job):
    points, palettes = job
    return [sum(n * min(far(c, k) for k in centres) for c, n, _ in points) for centres in palettes]


def share(pool, tiles, table, colours, most):
    """The tiles (texels) with at most `most` palettes of 16 colours: for each tile its palette and
    its texels as numbers in it; the palettes at all 64 light rows; for each tile how far it is off."""
    points = []
    for texels in tiles:
        count = {}
        for t in texels:
            count[t] = count.get(t, 0) + 1
        points.append([(colours[table[32 * 256 + t]], n, t) for t, n in count.items()])
    own = [c for _, c in pool.map(groups_of, points)]
    cost = pool.map(misfit, [(p, own) for p in points])
    chosen, best = [], [float("inf")] * len(tiles)
    while len(chosen) < min(most, len(tiles)):      # those that help most, one after the other
        n = min((p for p in range(len(own)) if p not in chosen),
                key=lambda p: sum(min(b, c[p]) if b < float("inf") else c[p] for b, c in zip(best, cost)))
        chosen.append(n)
        best = [min(b, c[n]) for b, c in zip(best, cost)]
    palettes = [own[n] for n in chosen]
    last = None
    for _ in range(12):
        cost = pool.map(misfit, [(p, palettes) for p in points])
        which = [c.index(min(c)) for c in cost]
        if which == last:
            break
        last = which
        unions = []
        for n in range(len(palettes)):
            count = {}
            for w, p in zip(which, points):
                if w == n:
                    for c, k, t in p:
                        count[t] = c, count.get(t, (c, 0))[1] + k
            unions.append([(c, k, t) for t, (c, k) in count.items()] or points[n])
        groups = pool.map(groups_of, unions)
        palettes = [c for _, c in groups]
    lines = []
    for g, _ in groups:
        rows = []
        for row in range(64):
            line = [falcon([sum(colours[table[row * 256 + t]][k] * n for _, n, t in q) / sum(n for _, n, _ in q)
                            for k in range(3)]) for q in g]
            rows.append(line + [0] * (16 - len(line)))
        lines.append(rows)
    texels = []
    for w, tile in zip(which, tiles):
        number = {t: min(range(len(palettes[w])), key=lambda i: far(colours[table[32 * 256 + t]], palettes[w][i])) for t in set(tile)}
        texels.append(bytes(number[t] for t in tile))
    off = [(c[w] / 10 / 1024) ** .5 for c, w in zip(cost, which)]
    return which, texels, lines, off


def falcon(c):
    return min(31, int(c[0] * 31 / 255 + .5)) << 11 | min(63, int(c[1] * 63 / 255 + .5)) << 5 | min(31, int(c[2] * 31 / 255 + .5))


def fraction(v):
    return max(-0x800000, min(0x7fffff, v)) & 0xffffff


def quadrant(level, q):
    """What land.s has to know of a quadrant (Q_FIRST ...)."""
    _, _, tile_x, tile_y, thing_x, thing_y = level.quadrants[q][:6]
    _, _, _, _, first, column, row, tile = land.block(level, dict(level.start, x=0, y=0, yaw=q * 512))
    corner = [(0, 0), column, (column[0] - row[0], column[1] - row[1]), (-row[0], -row[1])].index(tile)
    along = 0 if column[0] else 1
    steps = [(a & 255) << 16 | b & 255 for a, b in (column, (-40 * column[0] - row[0], -40 * column[1] - row[1]))]
    return struct.pack(">2i4I2i4b2h2i", first[0] + 20 * row[0], first[1] + 20 * row[1], *steps, corner, along,
                       column[along] * 128, -row[1 - along] * 128, tile_x + thing_x, tile_y + thing_y, thing_x, thing_y,
                       column[along], -row[1 - along], 0, 0)


def picture(level, eye):
    q, rest, side, ahead, first, column, row, tile = land.block(level, eye)
    sn, cs = level.sine[rest], level.sine[rest + 512]
    ahead += 20 * 256
    first = first[0] + 20 * row[0], first[1] + 20 * row[1]
    corner = [(0, 0), column, (column[0] - row[0], column[1] - row[1]), (-row[0], -row[1])].index(tile)
    roll = eye["roll"] & 0x7ff
    left = next(i for i in range(1, 40) if side + 256 * i >= 0) - 1
    numbers = [cs * 4, sn * 4, sn * 4, -cs * 4, (cs * side - sn * ahead) >> 6, (sn * side + cs * ahead) >> 6, eye["z"] << 10,
               fraction(level.sine[roll + 512] << 7), fraction(level.sine[roll] << 7), 8 * q, corner, sum(first) & 1, left,
               (W // 2 * 512 + 8) - (eye.get("pitch", 0) * level.sine[roll] >> 7),              # the middle: the pitch
               (H // 2 * 512 + 8) - (eye.get("pitch", 0) * level.sine[roll + 512] >> 7)]        # moves it before the roll
    turn = eye["turn"] << 6

    def wave(cell):
        return fraction(level.sine[turn + ((cell & 255) << 7) & 0x7ff] << 7)
    along = 0 if column[0] else 1
    waves = [wave(first[along] + column[along] * i) for i in range(40)]
    waves += [wave(first[1 - along] - row[1 - along] * j) for j in range(21)]
    ends = [(first[1] & 255) << 8 | first[0] & 255] + [(a & 255) << 16 | b & 255 for a, b in
                                                      (column, (-40 * column[0] - row[0], -40 * column[1] - row[1]))]
    return struct.pack(">79I", *[n & 0xffffff for n in numbers + waves], *ends)


def seen(level, out, count):
    """Places that the original has drawn pictures from in a recorded flight (../tools/record_flight.py), if there is one."""
    path = os.path.join(out, "..", "flight", "level%s.flight" % "".join(filter(str.isdigit, os.path.basename(os.path.abspath(out)))))
    if not os.path.exists(path):
        return []
    with open(path, "rb") as f:
        head = json.loads(f.readline())
        shots = f.read()[-head["parts"]["snapshots"]:]
    eyes, size = [], head["stride"]
    for i in range(0, len(shots), size):
        if struct.unpack_from("<I", shots, i + head["fields"]["kind"])[0] == 1:
            x, y, z, yaw, pitch, roll = struct.unpack_from("<2Hh3h", shots, i + head["fields"]["view"])
            turn, aside, along = struct.unpack_from("<I2i", shots, i + head["fields"]["turn"])
            eyes.append(dict(x=x + aside & 0xffff, y=y + along & 0xffff, z=min(8190, z + 128), yaw=yaw & 0x7ff, pitch=pitch,
                             roll=roll & 0x7ff, turn=turn, w=W, h=H))
    return eyes[::max(1, len(eyes) // count)][:count]


def small(t, colours):
    """Pictures of the trees that a level has many of, ready in all the sizes that far ones are drawn in: things.s,
    thing_small.  For things.s, K_SMALL: kind -> where its table is; and the tables, a place for each size (T, height
    of the thing) and for its shadow, first as it is, then for the fog, with the pictures.  A row: its first column and
    columns - 1, words, then a colour for each, 0 = clear, for the fog 2 * its number; or -1.  They are the pixels
    that the original draws when the view does not lean."""
    many = t.many()
    out = bytearray(SMALL_TABLE * len(many))

    def rows(film, w, h, columns, count, turned, words):
        across, down = (w << 16) // columns, (h << 16) // count
        for r in range(count):
            y = ((count - 1 - r if turned else r) * down >> 16) * w
            line = [film[y + (c * across >> 16)] for c in range(columns)]
            on = [c for c, v in enumerate(line) if v]
            if not on:
                out.extend(b"\xff\xff")
                continue
            line = line[on[0]:on[-1] + 1]
            out.extend(struct.pack(">%dH" % (2 + len(line)), on[0], len(line) - 1, *(v and words[v] for v in line)))
    for n, k in enumerate(many):
        w, h, films = t.picture(t.kinds[k][0])
        assert len(films) == 1 and 4 * w <= 5 * h and all(colours[v] for v in set(films[0]) - {0})
        for high in range(SMALLEST, things.SMALL + 1):
            wide = w * high // h
            where = SMALL_TABLE * n + 8 * high
            struct.pack_into(">I", out, where + 4, SMALL_TABLE + len(out))
            struct.pack_into(">I", out, where + 4 + SMALL_TABLE // 2, SMALL_TABLE + len(out))
            rows(films[0], w, h, wide, high >> 2, True, [1] * 256)
            for fog in (False, True)[:1 + (high <= FOGGED)]:
                struct.pack_into(">I", out, where + SMALL_TABLE // 2 * fog, SMALL_TABLE + len(out))
                out.extend(struct.pack(">H", wide + 1))
                rows(films[0], w, h, wide + 1, high + 1, False, [2 * c for c in range(256)] if fog else colours)
    return {k: SMALL_TABLE * (n + 1) for n, k in enumerate(many)}, bytes(out)


def standing(level):
    """The things of the level and what is needed to draw them, for LAND.DAT."""
    t = things.Things(level, GAME)
    t.start()
    here = [x for x in t.list if x[0] & 4 and not x[0] & things.HIDDEN]
    kinds = 1 + max(x[6] for x in here)
    pictures = set()
    for x in here:
        first, how = t.kinds[x[6]][0], t.kinds[x[6]][6]
        assert not t.mixed(x), "a kind that mixes with the ground"
        assert t.kinds[x[6]][3] * 162 < 65 * 250 * t.picture(first)[1], "columns to a pixel of the picture: 8 bits in things.s"
        pictures |= set(range(first, first + {0x11: 8, 0x12: 16, 0x13: 5, 0x14: 3}.get(how, 1))) if how in (0, 1, 0x11, 0x12, 0x13, 0x14, 0x15) else {first + x[8]}
    colours = palette(GAME)
    sets, ready = small(t, [falcon(c) for c in colours])
    where, stock = [0] * 529, bytearray()
    for n in sorted(pictures):
        w, h, film = t.picture(n)
        rows = [[x for x in range(w) if film[0][y * w + x]] for y in range(h)]
        where[n] = 529 * 4 + len(stock)
        stock += struct.pack(">2H", w, h)
        users = {x[6] for x in here if t.kinds[x[6]][0] == n}
        assert not users & set(sets) or users <= set(sets), "a picture for things with and without small ones"
        for y, r in enumerate(rows):
            line = film[0][y * w:y * w + w]
            stock += bytes((r[0], r[-1] + 1) if r else (0, 0)) + (
                struct.pack(">%dH" % w, *(v and falcon(colours[v]) for v in line)) if users & set(sets) else line)
        stock += bytes(-len(stock) % 4)
    light = [falcon(colours[level.table[row * 256 + c]]) for row in range(32) for c in range(256)] + [falcon(c) for c in colours]
    return dict(things=b"".join(struct.pack(">3H2h3H", x[1], x[3], x[4], x[5], x[6], x[7], x[8], x[0] & 0x7fff | (
                    x[6] in sets and t.ground(x[3], x[4]) == x[5]) << 15) for x in t.list),
                first=b"".join(struct.pack(">2H", *f) for f in sorted(t.first.items())), number=len(t.first),
                kinds=b"".join(struct.pack(">2H2BH", k[0], k[3], k[6], k[4], sets.get(n, 0)) for n, k in enumerate(t.kinds[:kinds])), small=ready,
                pictures=struct.pack(">529I", *where) + bytes(stock), light=struct.pack(">%dH" % len(light), *light),
                ways=bytes(t.bare) + bytes(t.ways5) + bytes(t.ways3))


def build(out):
    level = land.Level(os.path.join(out, "level.mem"))
    colours = palette(GAME)
    if len(level.used) > len(PLACES):
        raise SystemExit("%d tiles, there is room for %d" % (len(level.used), len(PLACES)))
    assert min(level.shade) >= 28 and max(level.shade) <= 59
    with multiprocessing.Pool() as pool:
        which, made, palettes, off = share(pool, [level.tiles[t] for t in level.used], level.table, colours, PALETTES)
    # the DSP's memory: colours, columns, entries, 1 / n, texture corners (17 fractional bits, just inside), tiles
    loads = [(1, 0, [c << 12 for c in range(16)]), (2, 0, [c << 8 for c in range(16)]),
             (2, 0xa0, [0] + [(6 * (16 - n // 2) + n % 2 * 108) << 8 for n in range(1, 33)]),       # draw_pairs
             (2, 0x800, [0, 0x7fffff] + [(1 << 23) // n for n in range(2, 256)]),
             (2, 0x40, [1 << 23 >> 4 * (c % 6) for c in range(63)] + [1 << 23]),
             (2, 0xc48, [max(0x800, min(0x3ff800, v * 2)) for s in level.corners for v in s])]
    for (at, space), texels in zip(PLACES, made):
        words = []
        for column in range(6):
            for y in range(32):
                w = 0
                for k in range(6):
                    c = texels[y * 32 + min(31, column * 6 + k)]
                    w |= (-c & 15 if k == 0 else c) << 4 * k
                words.append(w)
        loads.append((1 + space, at, words))
    loads.append((1, 0x240, [w for (at, space), p in zip(PLACES, which) for w in (at - 64, space, p << 14)]))
    number = {t: n for n, t in enumerate(level.used)}
    corners = [level.type[k] << 24 | (level.angle[k] & 8) << 20 | number[level.type[k]] << 16 | level.height[k] << 8
               | (level.angle[k] >> 4 & 7) << 5 | level.shade[k] - 28 for k in range(65536)]
    eyes = land.flight(level, PICTURES, W, H)
    eyes += seen(level, out, SEEN)
    sky = falcon(colours[level.table[0]])

    stand, blob = standing(level), bytearray(92)

    def put(slot, data, align=4):
        while len(blob) % align:
            blob.append(0)
        struct.pack_into(">I", blob, slot, len(blob))
        blob.extend(data)
    put(4, b"".join(struct.pack(">3I%dI" % len(w), c, a, len(w), *w) for c, a, w in loads if w) + bytes(4))
    put(8, b"".join(struct.pack(">16H", *line) for rows in palettes for line in rows))
    put(20, struct.pack(">65536I", *corners))
    put(24, b"".join(picture(level, e) for e in eyes))
    put(36, b"".join(struct.pack(">6Ii", *(e[k] for k in ("x", "y", "z", "yaw", "roll", "turn")), e.get("pitch", 0)) for e in eyes))
    put(40, struct.pack(">2560i", *level.sine))
    put(44, b"".join(quadrant(level, q) for q in range(4)))
    put(48, struct.pack(">257H", *(int(math.atan(i / 256) * 1024 / math.pi) for i in range(257))))      # MC94_1:793ec
    put(52, struct.pack(">3HH", *level.place))
    for slot, what in ((60, "things"), (64, "first"), (72, "kinds"), (76, "pictures"), (80, "light"), (84, "ways"), (88, "small")):
        put(slot, stand[what])
    struct.pack_into(">I", blob, 68, stand["number"])
    blob[:4] = b"MCL4"
    struct.pack_into(">I", blob, 56, len(eyes))
    struct.pack_into(">I", blob, 12, len(palettes))
    struct.pack_into(">2I", blob, 28, PICTURES, sky << 16 | sky)
    with open(os.path.join(out, "LAND.DAT"), "wb") as f:
        f.write(blob)
    with open(os.path.join(out, "reference.pickle"), "wb") as f:
        pickle.dump(dict(eyes=eyes, sky=sky, tiles={t: (made[n], palettes[which[n]]) for t, n in number.items()}), f)
    print("%d things in %d cells, their pictures %d KB" % (len(stand["things"]) // 16, stand["number"], len(stand["pictures"]) >> 10))
    print("%d tiles with %d palettes of 16 colours (off by %.1f of 255 in the mean, %.1f in the worst), LAND.DAT %d KB"
          % (len(made), len(palettes), sum(off) / len(off), max(off), len(blob) >> 10))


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
    if not 0x200 <= top < 0x900:
        raise SystemExit("the DSP program ends at P:$%x, it has to stay below $900" % top)
    with open(os.path.join(out, "land_dsp.bin"), "wb") as f:
        f.write(b"".join(mem.get(i, 0).to_bytes(3, "big") for i in range(0x200)))
        f.write(b"".join(struct.pack(">I", mem.get(i, 0)) for i in range(0x200, top + 1)))
    with open(os.path.join(out, "land_dsp.i"), "w") as f:
        f.write("; Written by data.py\nDSP_REST\tequ\t%d\n" % (top - 0x1ff))
    print("DSP program: P:$%x of $1ff on the chip, P:$%x of $8ff" % (max(a for a in mem if a < 0x200), top))


if __name__ == "__main__":
    if sys.argv[1] == "record":
        os.makedirs(sys.argv[5], exist_ok=True)
        land.record(*sys.argv[2:6], int(sys.argv[6]))
    else:
        {"unpack": unpack, "build": build, "dsp": dsp}[sys.argv[1]](*sys.argv[2:])
