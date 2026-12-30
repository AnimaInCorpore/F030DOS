"""Measure what Descent 1 levels ask of a renderer: portal walk, faces, pixels, spans."""
import math
import struct
import sys

SIDE_VERTS = [(7, 6, 2, 3), (0, 4, 7, 3), (0, 1, 5, 4),
              (2, 6, 5, 1), (4, 5, 6, 7), (3, 2, 1, 0)]


def hog(path):
    d = open(path, "rb").read()
    i, out = 3, {}
    while i < len(d):
        name = d[i:i + 13].split(b"\0")[0].decode("latin1").lower()
        n = struct.unpack_from("<I", d, i + 13)[0]
        out[name] = d[i + 17:i + 17 + n]
        i += 17 + n
    return out


def level(d):
    assert d[:4] == b"LVLP"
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
        if mask & 64:
            p += 4
        p += 2  # static light
        wm = d[p]
        p += 1
        walls = [-1] * 6
        for s in range(6):
            if wm & (1 << s):
                walls[s] = -1 if d[p] == 255 else d[p]
                p += 1
        tex = [None] * 6
        for s in range(6):
            if kids[s] == -1 or walls[s] != -1:
                t = struct.unpack_from("<H", d, p)[0]
                p += 2
                t2 = 0
                if t & 0x8000:
                    t2 = struct.unpack_from("<H", d, p)[0]
                    p += 2
                tex[s] = (t & 0x7fff, t2)
                p += 24
        segs.append((kids, sv, walls, tex))
    nobj = None
    if struct.unpack_from("<H", d, game)[0] == 0x6705:
        nobj = struct.unpack_from("<i", d, game + 27 + 12)[0]
    return verts, segs, nobj, p - mine, game - mine


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a):
    l = math.sqrt(dot(a, a)) or 1.0
    return (a[0] / l, a[1] / l, a[2] / l)


def mean(ps):
    n = len(ps)
    return tuple(sum(p[i] for p in ps) / n for i in range(3))


def clip_near(poly, near=0.1):
    out = []
    for i, a in enumerate(poly):
        b = poly[(i + 1) % len(poly)]
        ai, bi = a[2] >= near, b[2] >= near
        if ai:
            out.append(a)
        if ai != bi:
            t = (near - a[2]) / (b[2] - a[2])
            out.append(tuple(a[k] + t * (b[k] - a[k]) for k in range(3)))
    return out


def clip_rect(poly, r):
    for axis, lim, sign in ((0, r[0], 1), (0, r[2], -1), (1, r[1], 1), (1, r[3], -1)):
        out = []
        for i, a in enumerate(poly):
            b = poly[(i + 1) % len(poly)]
            ai = sign * (a[axis] - lim) >= 0
            bi = sign * (b[axis] - lim) >= 0
            if ai:
                out.append(a)
            if ai != bi:
                t = (lim - a[axis]) / (b[axis] - a[axis])
                out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
        poly = out
        if not poly:
            break
    return poly


def area(poly):
    return abs(sum(a[0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * a[1]
                   for i, a in enumerate(poly))) / 2


def prep(verts, segs):
    """Per side: plane (point, inward normal); per segment: centre."""
    planes, centres = [], []
    for kids, sv, walls, tex in segs:
        c = mean([verts[v] for v in sv])
        centres.append(c)
        pl = []
        for s in range(6):
            q = [verts[sv[i]] for i in SIDE_VERTS[s]]
            m = mean(q)
            n = norm(cross(sub(q[2], q[0]), sub(q[3], q[1])))
            if dot(sub(c, m), n) < 0:
                n = (-n[0], -n[1], -n[2])
            pl.append((m, n))
        planes.append(pl)
    return planes, centres


def view(verts, segs, planes, start, eye, fwd, doors_open, max_depth=40):
    up = (0, 1, 0) if abs(fwd[1]) < 0.9 else (1, 0, 0)
    right = norm(cross(up, fwd))
    up = cross(fwd, right)
    cam = {}

    def tr(v):
        if v not in cam:
            d = sub(verts[v], eye)
            cam[v] = (dot(d, right), dot(d, up), dot(d, fwd))
        return cam[v]

    def proj(vs):
        poly = clip_near([tr(v) for v in vs])
        # 90 degrees across, 4:3 picture; screen is [-1,1] x [-1,1]
        return [(p[0] / p[2], p[1] / p[2] / 0.75) for p in poly]

    full = (-1.0, -1.0, 1.0, 1.0)
    windows = {start: full}
    frontier = [start]
    depth_of = {start: 0}
    for depth in range(max_depth):
        nxt = []
        for sn in frontier:
            kids, sv, walls, tex = segs[sn]
            for s in range(6):
                k = kids[s]
                if k < 0 or (walls[s] != -1 and not doors_open):
                    continue
                m, n = planes[sn][s]
                if dot(sub(eye, m), n) < -1e-6:
                    continue
                if k in depth_of and depth_of[k] <= depth:
                    continue
                pp = proj([sv[i] for i in SIDE_VERTS[s]])
                if len(pp) < 3:
                    continue
                w = windows[sn]
                c = clip_rect(pp, w)
                if not c or area(c) < 1e-5:
                    continue
                xs, ys = [p[0] for p in c], [p[1] for p in c]
                r = (min(xs), min(ys), max(xs), max(ys))
                if k in windows:
                    o = windows[k]
                    r = (min(r[0], o[0]), min(r[1], o[1]), max(r[2], o[2]), max(r[3], o[3]))
                windows[k] = r
                if k not in depth_of:
                    depth_of[k] = depth + 1
                    nxt.append(k)
        frontier = nxt
        if not frontier:
            break
    faces = pixels = rows = 0.0
    used = set()
    textures = set()
    for sn, w in windows.items():
        kids, sv, walls, tex = segs[sn]
        for s in range(6):
            used.update(sv[i] for i in SIDE_VERTS[s])
            if tex[s] is None or (walls[s] != -1 and doors_open):
                continue
            m, n = planes[sn][s]
            if dot(sub(eye, m), n) <= 0:
                continue
            pp = proj([sv[i] for i in SIDE_VERTS[s]])
            if len(pp) < 3:
                continue
            c = clip_rect(pp, w)
            if not c or area(c) < 1e-5:
                continue
            faces += 1
            pixels += area(c) / 4.0
            ys = [p[1] for p in c]
            rows += (max(ys) - min(ys)) / 2.0
            textures.add(tex[s])
    return len(windows), faces, len(used), pixels, rows, len(textures), set(windows)


def pct(xs, q):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def main():
    h = hog(sys.argv[1])
    names = sorted(n for n in h if n.endswith(".rdl"))
    allres = {False: [], True: []}
    print("level      segs verts objs  uniq_tex tex_pairs")
    tot_tex, maxima = set(), [0, 0, 0]
    for nm in names:
        verts, segs, nobj, used_bytes, mine_len = level(h[nm])
        assert used_bytes == mine_len, (nm, used_bytes, mine_len)
        pairs = {t for s in segs for t in s[3] if t is not None}
        ids = {t[0] for t in pairs} | {t[1] & 0x3fff for t in pairs if t[1]}
        tot_tex |= ids
        print(f"{nm:<10} {len(segs):>4} {len(verts):>5} {nobj!s:>4}  {len(ids):>8} {len(pairs):>9}")
        maxima = [max(maxima[0], len(segs)), max(maxima[1], len(ids)), max(maxima[2], len(pairs))]
        planes, centres = prep(verts, segs)
        step = max(1, len(segs) // 60)
        for sn in range(0, len(segs), step):
            kids = segs[sn][0]
            for s in range(6):
                if kids[s] < 0:
                    continue
                fwd = norm(sub(planes[sn][s][0], centres[sn]))
                for opened in (False, True):
                    allres[opened].append(view(verts, segs, planes, sn, centres[sn], fwd, opened)[:6])
    print(f"max segs {maxima[0]}, max textures/level {maxima[1]}, max pairs/level {maxima[2]}, "
          f"all textures used {len(tot_tex)}")
    for opened, res in allres.items():
        print(f"\n{'doors/walls seen through' if opened else 'doors closed'}: {len(res)} views")
        for i, label in enumerate(("segments visited", "textured faces", "vertices transformed",
                                   "screenfuls drawn", "face-rows / screen height", "textures on screen")):
            xs = [r[i] for r in res]
            print(f"  {label:<26} median {pct(xs, .5):8.2f}  p90 {pct(xs, .9):8.2f}  "
                  f"p99 {pct(xs, .99):8.2f}  max {max(xs):8.2f}")


if __name__ == "__main__":
    main()
