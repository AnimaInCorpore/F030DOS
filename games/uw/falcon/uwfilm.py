"""A walk through a level of Ultima Underworld as a film for F030TREX's player.
  uwfilm.py OUT_DIR     with env W, H, LEVEL, PICS, LIGHTS (16: lit texels, 0: colour tables), FAR, START,
                        SETLEN, REACH, BEND (99: tiles stay whole), PYTHONPATH with F030TREX's tools
Target artefact: a test scene, no DOS counterpart.  Reads the local game files; what it writes holds game data
and stays in build/.  build.py calls it."""
import collections, math, os, pickle, struct, sys
from multiprocessing import Pool
from pathlib import Path
for n in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS"): os.environ.setdefault(n, "1")
import numpy as np
from make_scene_demo import Scene, in_view, rgb565
import make_keep_film as K
E = os.environ.get
W, H, LEVEL, PICS, LIGHTS, FAR = (int(E(k, d)) for k, d in (("W", 176), ("H", 112), ("LEVEL", 1), ("PICS", 200), ("LIGHTS", 16), ("FAR", 12)))
SETLEN = int(E("SETLEN", 8)); ASPECT = float(E("ASPECT", 1.2)); HFOV = float(E("HFOV", 64))
S = 2.56                                    # "metres" a tile: 2048 units, the near plane at 0.25 tile
DATA = str(Path(__file__).resolve().parent.parent / "work/expanded/DATA") + "/"
FX = W / 2 / math.tan(math.radians(HFOV / 2)); FY = FX / ASPECT
MID = (W - 256) / 2                         # the DSP's middle is column 128
K.WIDTH, K.HEIGHT, K.FX, K.FY, K.LIT, K.BRIGHT = W, H, FX, FY, True, {}
K.RIGHT, K.LEFT = 279 - MID, 535 + MID
K.BEND = float(E("BEND", 3.5))
K.factor = lambda part, area, home, count: 1.
EYE = .68 * S

b = open(DATA + "LEV.ARK", "rb").read()
off = struct.unpack_from("<135I", b, 2)
RAW = np.array(struct.unpack_from("<4096I", b, off[LEVEL - 1])).reshape(64, 64)      # [y][x]
TYPE, FLOOR, FTEX, WTEX = RAW & 15, RAW >> 4 & 15, RAW >> 10 & 15, RAW >> 16 & 63
MAP = struct.unpack_from("<48H10H", b, off[LEVEL - 1 + 18])
OPEN = {0: "", 1: "nsew", 2: "se", 3: "sw", 4: "ne", 5: "nw", 6: "nsew", 7: "nsew", 8: "nsew", 9: "nsew"}
STEP = {"n": (0, 1), "s": (0, -1), "e": (1, 0), "w": (-1, 0)}
BACK = dict(zip("nsew", "snwe"))
CORNERS = {"n": ((0, 1), (1, 1)), "s": ((1, 0), (0, 0)), "e": ((1, 1), (1, 0)), "w": ((0, 0), (0, 1))}   # left, right as seen from inside
Q = S / 4                                   # a unit of height


def at(x, y, cx, cy):
    """Floor height at a corner of a tile"""
    t = TYPE[y, x]
    up = {6: cy, 7: 1 - cy, 8: cx, 9: 1 - cx}.get(int(t), 0)
    return (FLOOR[y, x] + up) * Q


K.METRES = collections.defaultdict(lambda: (S, S))
CHUNK = 4


def castle():
    areas = []
    for by in range(0, 64, CHUNK):
        for bx in range(0, 64, CHUNK):
            a = K.Area(bx * S, (bx + CHUNK) * S, by * S, (by + CHUNK) * S, 4 * S, 1.)
            out = a.parts["shell"]
            for y in range(by, by + CHUNK):
                for x in range(bx, bx + CHUNK):
                    t = int(TYPE[y, x])
                    if not t or t > 9:
                        continue
                    p = lambda cx, cy, z: ((x + cx) * S, (y + cy) * S, z)
                    f = "f%d" % min(FTEX[y, x], 9)
                    c = [(0, 0), (1, 0), (1, 1), (0, 1)]
                    out.append(K.Face(0, 0, 0, f, quad=[p(*k, at(x, y, *k)) for k in c], size=(S, S)))
                    out.append(K.Face(0, 0, 0, "f9", quad=[p(*k, 4 * S) for k in ((0, 0), (0, 1), (1, 1), (1, 0))], size=(S, S)))

                    def wall(l, r, zl, zr, tl, tr, tex):
                        low, top = min(zl, zr), max(tl, tr)
                        if top - low > .01:
                            out.append(K.Face(0, 0, 0, "w%d" % min(tex, 47), (0, 4 * S - top), quad=[p(*l, zl), p(*r, zr), p(*r, tr), p(*l, tl)], size=(S, top - low)))
                    for s in OPEN[t]:
                        nx, ny = x + STEP[s][0], y + STEP[s][1]
                        l, r = CORNERS[s]
                        zl, zr = at(x, y, *l), at(x, y, *r)
                        if not (0 <= nx < 64 and 0 <= ny < 64) or BACK[s] not in OPEN.get(int(TYPE[ny, nx]), ""):
                            wall(l, r, zl, zr, 4 * S, 4 * S, WTEX[y, x])
                        else:
                            d = STEP[s]
                            nl, nr = at(nx, ny, l[0] - d[0], l[1] - d[1]), at(nx, ny, r[0] - d[0], r[1] - d[1])
                            if nl > zl + .01 or nr > zr + .01:
                                wall(l, r, zl, zr, max(nl, zl), max(nr, zr), WTEX[ny, nx])
                    if 2 <= t <= 5:
                        l, r = {2: ((0, 0), (1, 1)), 3: ((0, 1), (1, 0)), 4: ((1, 0), (0, 1)), 5: ((1, 1), (0, 0))}[t]
                        z = FLOOR[y, x] * Q
                        wall(l, r, z, z, 4 * S, 4 * S, WTEX[y, x])
            areas.append(a)
    return areas


def walk():
    """The longest shortest way on foot from the entrance"""
    start = {1: (32, 2)}.get(LEVEL) or tuple(int(v) for v in E("START", "32,32").split(","))
    came, todo = {start: None}, collections.deque([start])
    while todo:
        x, y = here = todo.popleft()
        for s in OPEN[int(TYPE[y, x])]:
            nx, ny = x + STEP[s][0], y + STEP[s][1]
            if not (0 < nx < 63 and 0 < ny < 63) or (nx, ny) in came or BACK[s] not in OPEN.get(int(TYPE[ny, nx]), ""):
                continue
            l = CORNERS[s][0]
            if abs(at(nx, ny, l[0] - STEP[s][0], l[1] - STEP[s][1]) - at(x, y, *l)) > 1.01 * Q or 2 <= TYPE[ny, nx] <= 5:
                continue
            came[nx, ny] = here
            todo.append((nx, ny))
    way = [here]
    while came[way[-1]]:
        way.append(came[way[-1]])
    return way[::-1]


class Route:
    def __init__(self):
        w = walk()
        p = np.array([(x + .5, y + .5, FLOOR[y, x] / 4 + (.125 if TYPE[y, x] > 5 else 0)) for x, y in w]) * S
        n = 20
        i = np.arange((len(p) - 1) * n + 1) / n
        line = np.stack([np.interp(i, range(len(p)), p[:, k]) for k in range(3)], -1)
        for _ in range(3):
            k = np.ones(15) / 15
            line = np.stack([np.convolve(np.pad(line[:, c], 7, mode="edge"), k, "valid") for c in range(3)], -1)
        self.line, self.tiles = line, w
        self.far = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1))))
        self.long = self.far[-1]

    def at(self, s):
        return np.stack([np.interp(s, self.far, self.line[:, k]) for k in range(3)], -1)

    def camera(self, s):
        here = self.at(s)
        d = self.at(min(s + 1.6 * S, self.long)) - self.at(max(0, min(s, self.long - .5)))
        look = K.unit([d[0], d[1], 0])
        right = K.unit(np.cross(look, K.UP))
        return here + [0, 0, EYE], np.stack([right, np.cross(look, right), look])


K.castle, K.Route = castle, Route
_seen = K.seen_by


def job(arg):
    """As K.section, but only chunks within FAR tiles, and its counts per picture"""
    number, places = arg
    areas, route = castle(), Route()
    cams = [route.camera(s) for s in places]
    tiles = []
    for n, a in enumerate(areas):
        c = np.array([(a.box[0] + a.box[1]) / 2, (a.box[2] + a.box[3]) / 2])
        if min(np.linalg.norm(c - e[:2]) for e, _ in cams) < (FAR + CHUNK * .7) * S:
            tiles += [t for f in a.parts["shell"] for t in K.cut_up(f, n, "shell")]
    mid = np.mean([e for e, _ in cams], 0)
    tiles = [t for t in tiles if np.abs(t.corners - mid).max() < float(E("REACH", 13.6)) * S]     # 16 bits and the depth buckets
    raw = len(tiles)
    near = lambda q: (np.linalg.norm(q.mean(1), axis=-1) < FAR * S)
    def show(q, *a):
        q = q.copy(); q[~near(q)] = [0, 0, -9]       # beyond the light
        return K.draw(q, *a)[0]
    used = set()
    for e, turn in cams:
        own = show(_seen(tiles, e, turn, 0, 1)); used |= {tiles[k // 2].area for k in np.unique(own[own >= 0])}
    tiles = [t for t in tiles if t.area in used]
    before = None
    for r in range(8):
        split = {}
        some = np.zeros(len(tiles), int)
        for e, turn in cams:
            q = _seen(tiles, e, turn, 0, 1)
            own = show(q)
            px = np.bincount(own[own >= 0] // 2, minlength=len(tiles)); some += px
            good = K.taken(q)
            for k in np.flatnonzero(px):
                t, z = tiles[k], np.maximum(q[k, :, 2], .3)
                lost, bent = not good[k].all(), 0
                for i, across in ((0, True), (2, True), (1, False), (3, False)):
                    j = (i + 1) % 4
                    ratio = math.sqrt(z[i] / z[j])
                    long = math.hypot(q[k, i, 0] / z[i] * FX - q[k, j, 0] / z[j] * FX, q[k, i, 1] / z[i] * FY - q[k, j, 1] / z[j] * FY)
                    v = abs(ratio - 1) / (ratio + 1) * min(long, W)
                    if v > bent: bent, which = v, across
                if lost and px[k] > 1: split[k] = t.wide >= t.high
                elif bent > K.BEND and px[k] > 40 and k not in split: split[k] = which
        split = {k: a for k, a in split.items() if max(tiles[k].wide, tiles[k].high) > float(E("MINCUT", .33)) * S / 2.56}
        if before is None: before = len(tiles)
        if not split: break
        tiles = [h for k, t in enumerate(tiles) for h in (t.halves(split[k]) if k in split else [t])]
    # keep what lies in chunks that show; drop single tiles never seen only if the DSP's tables overflow
    seen = np.zeros(len(tiles), bool)
    stats, gaps, wrong = [], [], []
    for e, turn in cams:
        q = _seen(tiles, e, turn, 0, 1)
        right, own = show(q), show(q, True)
        seen[np.unique(np.concatenate((own[own >= 0], right[right >= 0])) // 2)] = True
        spans, tris = in_view(own)
        quads = len(np.unique(right[right >= 0] // 2))
        stats.append((spans, tris, quads, int((own >= 0).sum())))
        gaps.append(int(((own < 0) & (right >= 0)).sum())); wrong.append(int(((own >= 0) & (own // 2 != right // 2)).sum()))
    total = len(tiles)
    if 2 * total > 1500: tiles = [t for t, s in zip(tiles, seen) if s]
    return number, tiles, stats, gaps, wrong, (raw, before, total, len(tiles))


def textures(scene):
    d = open(DATA + "W64.TR", "rb").read(); w = [np.frombuffer(d, np.uint8, 4096, struct.unpack_from("<I", d, 4 + 4 * k)[0]).reshape(64, 64) for k in MAP[:48]]
    d = open(DATA + "F32.TR", "rb").read(); f = [np.frombuffer(d, np.uint8, 1024, struct.unpack_from("<I", d, 4 + 4 * k)[0]).reshape(32, 32) for k in MAP[48:]]
    pal = np.frombuffer(open(DATA + "PALS.DAT", "rb").read()[:768], np.uint8).reshape(256, 3) * 255. / 63
    light = np.frombuffer(open(DATA + "LIGHT.DAT", "rb").read(), np.uint8).reshape(16, 256)
    first = 0; place = {}
    for p in range(4):
        sheet = np.zeros((256, 256), np.uint8)
        if p < 3:
            for k in range(16):
                u, v = k % 4 * 64, k // 4 * 64; sheet[v:v + 64, u:u + 64] = w[p * 16 + k]; place["w%d" % (p * 16 + k)] = p, u, v, 64
        else:
            for k in range(10):
                u, v = k % 8 * 32, k // 8 * 32; sheet[v:v + 32, u:u + 32] = f[k]; place["f%d" % k] = p, u, v, 32
        scene.add_page(sheet)
        for l in range(16):                 # a page's own tables, dark ones last
            c = scene.add_clut(rgb565(pal[light[l]]))
            if l == 0: place["clut", p] = c
    return place


def main(out):
    route = Route(); n = PICS
    places = np.linspace(.3 * S, route.long - 1.7 * S, n)
    print("way: %d tiles, %.0f tiles long; %dx%d, lens %.0f x %.0f" % (len(route.tiles), route.long / S, W, H, FX, FY), flush=True)
    jobs = [(k, places[k * SETLEN:(k + 1) * SETLEN]) for k in range((n + SETLEN - 1) // SETLEN)]
    with Pool(min(24, len(jobs))) as pool: ready = pool.map(job, jobs, 1)
    st = np.array([s for r in ready for s in r[2]]); gaps = np.array([g for r in ready for g in r[3]]); wrong = np.array([g for r in ready for g in r[4]])
    np.save(out + "/stats.npy", st)
    print("per picture: spans %.0f (%d..%d), triangles that show %.0f (%d..%d), surfaces %.0f, pixels %.0f; missing %.0f (most %d), other order %.0f (most %d)" % (
        st[:, 0].mean(), st[:, 0].min(), st[:, 0].max(), st[:, 1].mean(), st[:, 1].min(), st[:, 1].max(), st[:, 2].mean(), st[:, 3].mean(), gaps.mean(), gaps.max(), wrong.mean(), wrong.max()))
    print("quads a set (in reach, in chunks that show, after halving, sent):", [r[5] for r in ready])
    scene = Scene(W, H, 10, black=True); scene.dsp_x = 400; scene.lights = LIGHTS
    place = textures(scene)
    for number, tiles, *_ in ready:
        if number: scene.new_set()
        eye = np.mean([route.camera(s)[0] for s in jobs[number][1]], 0)
        # four objects around the way, as the DSP takes corners up to 16383 units from an object's origin
        corners = np.array([t.corners for t in tiles]); mids = corners.mean(1)[:, :2] - eye[:2]
        quarter = (mids[:, 0] > 0) * 1 + (mids[:, 1] > 0) * 2
        order = np.argsort(quarter, kind="stable"); tiles = [tiles[k] for k in order]; corners, quarter = corners[order], quarter[order]
        origins, index = [], np.zeros((len(tiles), 4), int)
        for part in range(4):
            origin = eye + np.array([(part & 1) * 2 - 1, (part >> 1) * 2 - 1, 0]) * 7 * S; origins.append(origin)
            own = quarter == part
            words = np.rint((corners[own] - origin) * K.UNITS).astype(int)
            if not own.any(): words = np.zeros((1, 4, 3), int)
            assert np.abs(words).max() <= 16383, np.abs(words).max()
            points, i = np.unique(words.reshape(-1, 3), axis=0, return_inverse=True)
            first = scene.add_object(points)
            if own.any(): index[own] = first + i.reshape(-1, 4)
        middles = []
        for t, c in zip(tiles, index):
            p, u0, v0, size = place[t.face.tex]
            uv = t.uv - np.floor(t.uv.min(0) + 1e-6)
            uv = np.clip(np.rint(uv * size - .5), 0, size - 1).astype(int) + [u0, v0]
            for f in K.TRIANGLES:
                f = list(f)
                if len(set(c[f].tolist())) == 3:
                    scene.add_triangle(c[f][::-1], uv[f][::-1], place["clut", p], p); middles.append(t.corners[f].mean(0))
        middles = np.array(middles)
        for s in jobs[number][1]:
            e, turn = route.camera(s)
            shift = np.eye(3); shift[0, 0], shift[1, 1], shift[0, 2] = FX / 400, 1, MID / 400
            m = shift @ turn
            far = np.linalg.norm(middles - e, axis=1) / S
            level = np.clip((far - 1) * 15 / (FAR - 1), 0, 15).astype(np.uint8)
            scene.add_frame([scene.matrix(m, m @ (o - e) * K.UNITS, 400, FY) for o in origins], level=level)
    print("%d sets, at most %d triangles" % (len(scene.sets), max(len(s["tri"]) for s in scene.sets)), flush=True)
    scene.write(out)
    pickle.dump(scene, open(out + "/scene.pkl", "wb"))


if __name__ == "__main__":
    os.makedirs(sys.argv[1], exist_ok=True)
    main(sys.argv[1])
