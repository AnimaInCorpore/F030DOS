"""Make the benchmark's data from the game files: level for the DSP, textures,
shade table and the camera's way through the level.

usage: python3 convert.py DESCENT.HOG DESCENT.PIG outdir [--frames N]
       python3 convert.py DESCENT.HOG DESCENT.PIG outdir --camera CAMERA.TXT FIRST COUNT
           the player's way in a game played by ../logic instead (see light.py)
       --level NAME   another level than level01, for ../flight: most are too large
           for the benchmark's DSP program, which takes a level as a whole

LEVEL.DSP  big-endian longs: blocks of (space 0=X 1=Y, address, count, words),
           ended by space -1
TEX.BIN    per texture 64 rows of 256 texels (the 64 texels four times)
SHADE.BIN  34 light rows of 256 screen words (RGB 5-6-5)
PATH.BIN   per picture 13 longs: eye (3), matrix rows (9, Q23), segment
"""
import math
import os
import struct
import sys

from scene import SIDE_VERTS, hog, sub, dot, cross, norm, mean

UNIT = 1024                  # DSP units per level unit
X_SEGTAB = 0x0100            # per segment: record address | count << 16
Y_VERTS = 0x1000             # three words a vertex
TEX_BIAS = 64                # texels added to u and v, keeps them positive
ROWS = 34                    # light rows of the fade table


def read_level(d):
    """Geometry, textures, walls and special segments of an RDL file."""
    mine, game = struct.unpack_from("<II", d, 8)
    p = mine + 1
    nv, ns = struct.unpack_from("<HH", d, p)
    p += 4
    verts = [tuple(c / 65536 for c in struct.unpack_from("<iii", d, p + 12 * i)) for i in range(nv)]
    p += 12 * nv
    segs = []
    for _ in range(ns):
        mask = d[p]
        p += 1
        kids = []
        for b in range(6):
            if mask & (1 << b):
                kids.append(struct.unpack_from("<h", d, p)[0])
                p += 2
            else:
                kids.append(-1)
        sv = struct.unpack_from("<8h", d, p)
        p += 16
        special = 0
        if mask & 64:
            special = d[p]
            p += 4
        p += 2
        wm = d[p]
        p += 1
        walls = [-1] * 6
        for s in range(6):
            if wm & (1 << s):
                walls[s] = -1 if d[p] == 255 else d[p]
                p += 1
        sides = [None] * 6
        for s in range(6):
            if kids[s] == -1 or walls[s] != -1:
                t = struct.unpack_from("<H", d, p)[0]
                p += 2
                t2 = 0
                if t & 0x8000:
                    t2 = struct.unpack_from("<H", d, p)[0]
                    p += 2
                uvl = []
                for _ in range(4):
                    u, v, l = struct.unpack_from("<hhH", d, p)
                    p += 6
                    uvl.append((u / 2048, v / 2048, l / 32768))
                sides[s] = (t & 0x7fff, t2, uvl)
        segs.append({"kids": kids, "verts": sv, "walls": walls, "sides": sides, "special": special})
    return verts, segs


class Pig:
    def __init__(self, path):
        self.d = open(path, "rb").read()
        self.start = struct.unpack_from("<i", self.d, 0)[0]
        self.textures = struct.unpack_from("<800H", self.d, 8)
        nb, ns = struct.unpack_from("<ii", self.d, self.start)
        self.headers = self.start + 8
        self.data = self.headers + 17 * nb + 20 * ns

    def bitmap(self, texture):
        """The 64 x 64 palette indices of a level texture number."""
        i = self.textures[texture] - 1      # 0 is the engine's own "bogus" one
        name, dflags, w, h, flags, avg, off = struct.unpack_from("<8sBBBBBi", self.d, self.headers + 17 * i)
        assert (w, h, dflags & 0x80) == (64, 64, 0), name        # 0x40: a frame of an animation
        p = self.data + off
        if not flags & 8:
            return self.d[p:p + 4096]
        size = struct.unpack_from("<i", self.d, p)[0]
        q = p + 4 + h
        out = bytearray()
        for y in range(h):
            row = bytearray()
            end = q + self.d[p + 4 + y]
            while q < end:
                c = self.d[q]
                q += 1
                if c & 0xe0 == 0xe0:
                    n = c & 31
                    if not n:
                        break
                    row += bytes([self.d[q]]) * n
                    q += 1
                else:
                    row.append(c)
            q = end
            assert len(row) == w, (name, y, len(row))
            out += row
        assert q - p == size, name
        return bytes(out)


def merged(pig, t1, t2):
    base = pig.bitmap(t1)
    if not t2:
        return base
    top = pig.bitmap(t2 & 0x3fff)
    turn = t2 >> 14
    out = bytearray(4096)
    for y in range(64):
        for x in range(64):
            sy, sx = ((y, x), (x, 63 - y), (63 - y, 63 - x), (63 - x, y))[turn]
            c = top[64 * sy + sx]
            out[64 * y + x] = base[64 * y + x] if c == 255 else (255 if c == 254 else c)
    return bytes(out)


def side_quad(seg, s):
    return [seg["verts"][i] for i in SIDE_VERTS[s]]


def centre(verts, seg):
    return mean([verts[v] for v in seg["verts"]])


def depth(verts, seg, p):
    """How far p is inside the segment's nearest side plane; negative: outside."""
    c = centre(verts, seg)
    least = 1e9
    for s in range(6):
        q = [verts[v] for v in side_quad(seg, s)]
        m = mean(q)
        n = norm(cross(sub(q[2], q[0]), sub(q[3], q[1])))
        if dot(sub(c, m), n) < 0:
            n = tuple(-a for a in n)
        least = min(least, dot(sub(p, m), n))
    return least


def inside(verts, seg, p):
    return depth(verts, seg, p) >= 0


def route(segs, a, b):
    prev = {a: None}
    todo = [a]
    for s in todo:
        for k in segs[s]["kids"]:
            if k >= 0 and k not in prev:
                prev[k] = s
                todo.append(k)
    way = [b]
    while prev[way[-1]] is not None:
        way.append(prev[way[-1]])
    return way[::-1]


def spline(points, step):
    """Catmull-Rom through the points, sampled every `step` units."""
    pts = [points[0]] + points + [points[-1]]
    dense = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1:i + 3]
        for k in range(32):
            t = k / 32
            dense.append(tuple(0.5 * (2 * p1[j] + (p2[j] - p0[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                      + (3 * p1[j] - p0[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(3)))
    dense.append(points[-1])
    out, left = [dense[0]], step
    for a, b in zip(dense, dense[1:]):
        d = math.dist(a, b)
        while d >= left:
            t = left / d
            a = tuple(a[j] + t * (b[j] - a[j]) for j in range(3))
            out.append(a)
            d -= left
            left = step
        left -= d
    return out


def camera_path(verts, segs, way, frames):
    points = []
    for i, s in enumerate(way):
        points.append(centre(verts, segs[s]))
        if i + 1 < len(way):
            side = segs[s]["kids"].index(way[i + 1])
            points.append(mean([verts[v] for v in side_quad(segs[s], side)]))
    length = sum(math.dist(a, b) for a, b in zip(points, points[1:]))
    look = 25.0
    samples = spline(points, length / (frames + 8))
    ahead = max(1, int(look / (length / (frames + 8))))
    up = (0.0, 1.0, 0.0)
    at = way[0]
    out, escaped = [], 0
    for f in range(frames):
        eye = samples[min(f, len(samples) - 1)]
        aim = samples[min(f + ahead, len(samples) - 1)]
        fwd = norm(sub(aim, eye))
        # Look about: the walls should be seen at a slant, too.
        yaw = math.radians(28) * math.sin(f * 2 * math.pi / 75)
        pitch = math.radians(12) * math.sin(f * 2 * math.pi / 110)
        right = norm(cross(up, fwd))
        upv = cross(fwd, right)
        up = upv
        f2 = norm(tuple(fwd[j] * math.cos(yaw) + right[j] * math.sin(yaw) for j in range(3)))
        f3 = norm(tuple(f2[j] * math.cos(pitch) + upv[j] * math.sin(pitch) for j in range(3)))
        right = norm(cross(upv, f3))
        upv = cross(f3, right)
        # not on a side's plane: a portal seen edge on would lead nowhere
        for _ in range(20):
            if max(depth(verts, segs[k], eye) for k in way) >= 0.25:
                break
            eye = tuple(eye[j] + 0.1 * fwd[j] for j in range(3))
        if not inside(verts, segs[at], eye):
            near = [k for k in segs[at]["kids"] if k >= 0]
            near += [k for n in near for k in segs[n]["kids"] if k >= 0]
            found = [k for k in near + list(range(len(segs))) if inside(verts, segs[k], eye)]
            if found:
                at = found[0]
            else:
                escaped += 1
        out.append((eye, right, upv, f3, at))
    print(f"way {len(way)} segments, {length:.0f} units, {frames} pictures, "
          f"{length / (frames + 8):.1f} units a picture, {escaped} eyes outside every segment")
    return out


def played(name, first, count):
    """The camera of COUNT steps of a game, as camera_path gives it."""
    out = []
    for line in open(name).read().splitlines()[first:first + count]:
        v = [int(x) for x in line.split()]
        pos, right, up, fwd = ([a / 65536 for a in v[2 + 3 * i:5 + 3 * i]] for i in range(4))
        out.append((pos, right, up, fwd, v[0]))
    return out


def q23(x):
    return max(-0x800000, min(0x7fffff, int(round(x * 8388608)))) & 0xffffff


def main():
    hog_path, pig_path, out = sys.argv[1:4]
    frames = int(sys.argv[sys.argv.index("--frames") + 1]) if "--frames" in sys.argv else 300
    os.makedirs(out, exist_ok=True)
    h = hog(hog_path)
    pig = Pig(pig_path)
    level = sys.argv[sys.argv.index("--level") + 1] if "--level" in sys.argv else "level01"
    verts, segs = read_level(h[level + ".rdl"])
    # three times a corner's number, two in a word: 12 bits each, or 16 for refrender alone
    bits = 12 if 3 * len(verts) <= 4096 else 16

    camera = None
    if "--camera" in sys.argv:
        name, first, count = sys.argv[sys.argv.index("--camera") + 1:][:3]
        camera = played(name, int(first), int(count))
        way = []
        for *_, at in camera:       # a step may lead through more than one cell
            way += [at] if not way else route(segs, way[-1], at)[1:]
    else:
        reactor = next(i for i, s in enumerate(segs) if s["special"] == 3)      # the reactor
        way = route(segs, 0, reactor)
    opened = set()
    for a, b in zip(way, way[1:]):
        for x, y in ((a, b), (b, a)):
            s = segs[x]["kids"].index(y)
            if segs[x]["walls"][s] != -1:
                opened.add((x, s))

    textures, records, segtab = {}, [], []
    split = faces = portals = flipped = 0
    for si, seg in enumerate(segs):
        start = len(records)
        count = 0
        c = centre(verts, seg)
        for s in range(6):
            quad = side_quad(seg, s)
            q = [verts[v] for v in quad]
            n = cross(sub(q[2], q[0]), sub(q[3], q[1]))
            if dot(sub(c, mean(q)), n) < 0:
                flipped += 1
            kid = seg["kids"][s]
            wall = seg["walls"][s] != -1 and (si, s) not in opened
            if kid >= 0 and not wall:
                records += [2 | 4 << 4 | kid << 8,
                            3 * quad[0] | 3 * quad[1] << bits, 3 * quad[2] | 3 * quad[3] << bits]
                portals += 1
                count += 1
                continue
            if seg["sides"][s] is None or (si, s) in opened:
                continue
            t1, t2, uvl = seg["sides"][s]
            tex = textures.setdefault((t1, t2), len(textures))
            off_u = TEX_BIAS - 64 * math.floor(min(u for u, _, _ in uvl))
            off_v = TEX_BIAS - 64 * math.floor(min(v for _, v, _ in uvl))
            # a texture repeated often fits the 12 bits without them
            off_u -= 64 * (max(u for u, _, _ in uvl) * 64 + off_u >= 511.9)
            off_v -= 64 * (max(v for _, v, _ in uvl) * 64 + off_v >= 511.9)
            uv = [(int(round((u * 64 + off_u) * 8)), int(round((v * 64 + off_v) * 8))) for u, v, _ in uvl]
            assert all(0 <= a < 4096 and 0 <= b < 4096 for a, b in uv), uv
            light = [min(33 * 64 - 1, int(round(l * 32 * 64))) for _, _, l in uvl]
            nrm = norm(cross(sub(q[1], q[0]), sub(q[2], q[0])))
            flat = abs(dot(sub(q[3], q[0]), nrm)) <= 0.5
            polys = [(0, 1, 2, 3)] if flat else [(0, 1, 2), (0, 2, 3)]
            split += not flat
            for poly in polys:
                idx = list(poly) + [poly[-1]] * (4 - len(poly))
                records += [1 | len(poly) << 4 | tex << 8,
                            3 * quad[idx[0]] | 3 * quad[idx[1]] << bits,
                            3 * quad[idx[2]] | 3 * quad[idx[3]] << bits]
                records += [uv[i][0] | uv[i][1] << 12 for i in idx]
                records += [light[idx[0]] | light[idx[1]] << 12, light[idx[2]] | light[idx[3]] << 12]
                faces += 1
                count += 1
        segtab.append((start, count))
    assert flipped == 0, f"{flipped} sides wound the other way"

    x_records = X_SEGTAB + len(segs)
    x_words = [(x_records + st) | n << 16 for st, n in segtab] + records
    assert X_SEGTAB + len(x_words) <= (0x3e00 if level == "level01" else 0x10000), hex(X_SEGTAB + len(x_words))
    y_words = [int(round(c * UNIT)) & 0xffffff for v in verts for c in v]
    with open(os.path.join(out, "LEVEL.DSP"), "wb") as f:
        for space, addr, words in ((0, X_SEGTAB, x_words), (1, Y_VERTS, y_words)):
            f.write(struct.pack(">iii", space, addr, len(words)))
            f.write(struct.pack(f">{len(words)}I", *words))
        f.write(struct.pack(">i", -1))

    with open(os.path.join(out, "TEX.BIN"), "wb") as f:
        for (t1, t2), i in sorted(textures.items(), key=lambda e: e[1]):
            t = merged(pig, t1, t2)
            for y in range(64):
                f.write(t[64 * y:64 * y + 64] * 4)

    pal = h["palette.256"]
    rgb = [tuple(pal[3 * i:3 * i + 3]) for i in range(256)]
    fade = pal[768:768 + ROWS * 256]
    with open(os.path.join(out, "SHADE.BIN"), "wb") as f:
        for row in range(ROWS):
            for i in range(256):
                r, g, b = rgb[fade[256 * row + i]]          # 6 bits each
                f.write(struct.pack(">H", (r >> 1) << 11 | g << 5 | b >> 1))

    with open(os.path.join(out, "PATH.BIN"), "wb") as f:
        for eye, right, up, fwd, at in camera or camera_path(verts, segs, way, frames):
            m = [a * 0.75 for a in right] + list(up) + [a * 0.75 for a in fwd]
            f.write(struct.pack(">13I", *[int(round(c * UNIT)) & 0xffffff for c in eye], *[q23(a) for a in m], at))

    print(f"segments {len(segs)}, vertices {len(verts)}, faces {faces} ({split} sides split), "
          f"portals {portals}, textures {len(textures)}, doors opened {len(opened)}, "
          f"DSP X words {len(x_words)}, Y words {len(y_words)}")


if __name__ == "__main__":
    main()
