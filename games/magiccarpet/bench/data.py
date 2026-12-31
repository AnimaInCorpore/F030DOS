#!/usr/bin/env python3
"""LAND.DAT for the landscape test, and the DSP's program.

  data.py unpack DISC FOLDER            the game's files, from the player's CD image
  data.py record DOSBOX DISC GAME OUT N  level N of the original, running: OUT/level.mem
  data.py build OUT                     OUT/LAND.DAT and OUT/reference.pickle
  data.py dsp DSP.LOD OUT               OUT/land_dsp.bin and OUT/land_dsp.i

LAND.DAT, big endian: "MCL1", then 32-bit places of: the DSP's memory (command, address, count,
words; 0 ends), the palettes (4 KB a tile: 64 light rows of 14 colours, each twice), the tiles
(DSP address, X or Y) and their number, the map (a corner a long, see dsp.asm), the pictures and
their number, the sky's colour twice.
"""
import multiprocessing
import os
import pickle
import random
import struct
import sys

import land

W, H, PICTURES = 256, 200, 300
GAME = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "cd1994")
WORDS = 192                             # a tile: 6 columns of 32 words
ROOM = (0, 0x400, 0x800), (0, 0x1000, 0x3ea9), (1, 0xd48, 0x4000)      # X or Y memory for tiles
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


def fourteen(job):
    """A tile's texels as numbers of 14 groups (k-means over their colours at the middle light),
    and the groups' mean colours at all 64 light rows."""
    texels, table, colours = job
    count = {}
    for t in texels:
        count[t] = count.get(t, 0) + 1
    points = [(colours[table[32 * 256 + t]], n, t) for t, n in count.items()]

    def far(a, b):
        return 3 * (a[0] - b[0]) ** 2 + 6 * (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2
    best = None
    for seed in range(4):
        dice = random.Random(seed)
        centres = [max(points, key=lambda p: p[1])[0]]
        while len(centres) < min(14, len({p[0] for p in points})):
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
            best = error, groups
    error, groups = best
    groups = [g for g in groups if g]
    which = {p[2]: i for i, g in enumerate(groups) for p in g}
    lines = []
    for row in range(64):
        line = []
        for g in groups:
            n = sum(p[1] for p in g)
            line.append(falcon([sum(colours[table[row * 256 + p[2]]][k] * p[1] for p in g) / n for k in range(3)]))
        lines.append(line + [0] * (14 - len(line)))
    return bytes(which[t] for t in texels), lines, (error / 10 / len(texels)) ** .5


def falcon(c):
    return min(31, int(c[0] * 31 / 255 + .5)) << 11 | min(63, int(c[1] * 63 / 255 + .5)) << 5 | min(31, int(c[2] * 31 / 255 + .5))


def fraction(v):
    return max(-0x800000, min(0x7fffff, v)) & 0xffffff


def picture(level, eye):
    q, rest, side, ahead, first, column, row, tile = land.block(level, eye)
    sn, cs = level.sine[rest], level.sine[rest + 512]
    ahead += 20 * 256
    first = first[0] + 20 * row[0], first[1] + 20 * row[1]
    corner = [(0, 0), column, (column[0] - row[0], column[1] - row[1]), (-row[0], -row[1])].index(tile)
    roll = eye["roll"] & 0x7ff
    left = next(i for i in range(1, 40) if side + 256 * i >= 0) - 1
    numbers = [cs * 4, sn * 4, sn * 4, -cs * 4, (cs * side - sn * ahead) >> 6, (sn * side + cs * ahead) >> 6, eye["z"] << 10,
               fraction(level.sine[roll + 512] << 7), fraction(level.sine[roll] << 7), 0, 8 * q, corner, sum(first) & 1, left]
    turn = eye["turn"] << 6

    def wave(cell):
        return fraction(level.sine[turn + ((cell & 255) << 7) & 0x7ff] << 7)
    along = 0 if column[0] else 1
    waves = [wave(first[along] + column[along] * i) for i in range(40)]
    waves += [wave(first[1 - along] - row[1 - along] * j) for j in range(21)]
    # below this row even the farthest ground, at height 0, covers the sky
    tilt = abs(level.sine[roll] * (W // 2)) // level.sine[roll + 512]
    sky = min(H, max(0, H // 2 + eye["z"] * land.scale(eye) // (18 * 256) + tilt + 4))
    ends = [(first[1] & 255) << 8 | first[0] & 255] + [(a & 255) << 16 | b & 255 for a, b in
                                                      (column, (-40 * column[0] - row[0], -40 * column[1] - row[1]))]
    return struct.pack(">79I", *[n & 0xffffff for n in numbers + waves], *ends, sky)


def build(out):
    level = land.Level(os.path.join(out, "level.mem"))
    colours = palette(GAME)
    if len(level.used) > len(PLACES):
        raise SystemExit("%d tiles, there is room for %d" % (len(level.used), len(PLACES)))
    assert min(level.shade) >= 28 and max(level.shade) <= 59
    with multiprocessing.Pool() as pool:
        made = pool.map(fourteen, [(level.tiles[t], level.table, colours) for t in level.used])
    # the DSP's memory: units, columns, texture corners (17 fractional bits, just inside), tiles
    loads = [(1, 0, [(0x2cc0 | c) << 8 for c in range(14)]), (2, 0, [(0x3cc0 | c) << 8 for c in range(14)]),
             (2, 0x40, [1 << 23 >> 4 * (c % 6) for c in range(63)] + [1 << 23]),
             (2, 0xc48, [max(0x800, min(0x3ff800, v * 2)) for s in level.corners for v in s])]
    for (at, space), (texels, _, _) in zip(PLACES, made):
        words = []
        for column in range(6):
            for y in range(32):
                w = 0
                for k in range(6):
                    c = texels[y * 32 + min(31, column * 6 + k)]
                    w |= (-c & 15 if k == 0 else c) << 4 * k
                words.append(w)
        loads.append((1 + space, at, words))
    number = {t: n for n, t in enumerate(level.used)}
    corners = [(level.angle[k] & 8) << 20 | number[level.type[k]] << 16 | level.height[k] << 8
               | (level.angle[k] >> 4 & 7) << 5 | level.shade[k] - 28 for k in range(65536)]
    eyes = land.flight(level, PICTURES, W, H)
    sky = falcon(colours[level.table[0]])

    blob = bytearray(36)

    def put(slot, data, align=4):
        while len(blob) % align:
            blob.append(0)
        struct.pack_into(">I", blob, slot, len(blob))
        blob.extend(data)
    put(4, b"".join(struct.pack(">3I%dI" % len(w), c, a, len(w), *w) for c, a, w in loads if w) + bytes(4))
    put(8, b"".join(struct.pack(">32H", *[c for c in line for _ in (0, 1)], 0, 0, 0, 0) for _, lines, _ in made for line in lines), 4096)
    put(12, b"".join(struct.pack(">2I", at - 64, space) for (at, space), _ in zip(PLACES, made)))
    put(20, struct.pack(">65536I", *corners))
    put(24, b"".join(picture(level, e) for e in eyes))
    blob[:4] = b"MCL1"
    struct.pack_into(">I", blob, 16, len(made))
    struct.pack_into(">2I", blob, 28, len(eyes), sky << 16 | sky)
    with open(os.path.join(out, "LAND.DAT"), "wb") as f:
        f.write(blob)
    with open(os.path.join(out, "reference.pickle"), "wb") as f:
        pickle.dump(dict(eyes=eyes, sky=sky, tiles={t: made[n][:2] for t, n in number.items()}), f)
    print("%d tiles of 14 colours (off by %.1f of 255 in the mean, %.1f in the worst), LAND.DAT %d KB"
          % (len(made), sum(m[2] for m in made) / len(made), max(m[2] for m in made), len(blob) >> 10))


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
