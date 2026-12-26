"""Compare a test's pictures with rays through the level, and its way with the walls.  build.py calls it:
  check.py DIR LEVEL path|keys
The rays share only level.py's reading of the tiles with the program: not how it finds, cuts or orders surfaces.
A pixel is right if its colour is that of a texel at most one away from where a ray hits that passes within a pixel
of it: the program puts corners on whole rows, and far away a row covers several texels.
Target artefact: no DOS counterpart."""
import os, sys
for n in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS"): os.environ.setdefault(n, "1")
import math, re, struct
from multiprocessing import Pool
from pathlib import Path
import numpy as np
from level import AROUND, BACK, CEILING, CORNERS, ENDS, EYE, FAR, HFOV, OPEN, STEP, UNIT, WORK, Level

D, NUMBER, KIND = Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3]          # keys: and the steps a picture
STEPS = int(sys.argv[4]) if len(sys.argv) > 4 else 4
EQU = {k: int(v) for k, v in re.findall(r"(?m)^(WIDTH|HEIGHT|ASPECT)\s+equ\s+(\d+)", (D / "scene.i").read_text())}
W, H = EQU["WIDTH"], EQU["HEIGHT"]
FX = W / 2 / math.tan(math.radians(HFOV / 2)); FY = FX / EQU["ASPECT"] * 1000
LEVEL = Level(NUMBER)


def surfaces():
    """Per surface: tile, texture, four corners in tiles, two axes of its texture (origin, u, v)"""
    out = []
    for y, x in np.argwhere(LEVEL.kind > 0):
        x, y, kind = int(x), int(y), int(LEVEL.kind[y, x])
        z = lambda c: LEVEL.height(x, y, c) / 4
        spot = lambda c, h: (x + c[0], y + c[1], h)
        out.append((x, y, int(LEVEL.floor_tex[y, x]), [spot(c, z(c)) for c in CORNERS], "floor"))
        out.append((x, y, CEILING, [spot(c, 4) for c in (CORNERS[0], CORNERS[3], CORNERS[2], CORNERS[1])], "ceiling"))
        for s in OPEN[kind]:
            l, r = ENDS[s]; dx, dy = STEP[s]
            if BACK[s] not in OPEN[int(LEVEL.kind[y + dy, x + dx])]: tops, tex = (4, 4), int(LEVEL.wall_tex[y, x])
            else:
                tops = [LEVEL.height(x + dx, y + dy, (c[0] - dx, c[1] - dy)) / 4 for c in (l, r)]
                tex = int(LEVEL.wall_tex[y + dy, x + dx])
            if tops[0] > z(l) or tops[1] > z(r):
                out.append((x, y, tex, [spot(l, z(l)), spot(r, z(r)), spot(r, max(z(r), tops[1])), spot(l, max(z(l), tops[0]))], "wall"))
        if 2 <= kind <= 5:
            l, r = {2: ((0, 0), (1, 1)), 3: ((0, 1), (1, 0)), 4: ((1, 0), (0, 1)), 5: ((1, 1), (0, 0))}[kind]
            out.append((x, y, int(LEVEL.wall_tex[y, x]), [spot(l, z(l)), spot(r, z(r)), spot(r, 4), spot(l, 4)], "wall"))
    return out


ALL = surfaces()
TILE = np.array([s[:2] for s in ALL]); POINTS = np.array([s[3] for s in ALL], float)
LOG = [struct.unpack(">iiHHHH", b) for b in struct.iter_unpack("16s", (D / "run/WALK.LOG").read_bytes()) for b in b]


def colours():
    data = (WORK / "extracted/D2/DATA/T64.TR").read_bytes()
    tex = np.stack([np.frombuffer(data, np.uint8, 4096, struct.unpack_from("<I", data, 4 + 4 * t)[0]).reshape(64, 64) for t in LEVEL.textures])
    files = WORK / "extracted/D3/DATA"
    pal = np.frombuffer((files / "PALS.DAT").read_bytes()[:768], np.uint8).reshape(256, 3) * 255. / 63
    dark = np.frombuffer((files / "LIGHT.DAT").read_bytes(), np.uint8)[:4096].reshape(16, 256)
    c = np.rint(pal[dark] * np.array([31, 63, 31]) / 255).astype(int)
    return tex, c[..., 0] << 11 | c[..., 1] << 5 | c[..., 2]


TEX, WORDS = colours()


def level_of(depth):
    return np.clip(((np.floor(depth * UNIT / 256) + .5) * 256 / UNIT - 1) * 15 / (FAR - 1), 0, 15).astype(int)


def rays(n, spots=None, among=None):
    """Of the whole picture, or of spots (columns, rows) among some surfaces.
    Texture, U, V and two candidates for the light per pixel; texture -1: beyond the reach, -2: nothing at all"""
    x, y, eye, heading, *_ = LOG[n]
    e = np.array([x / 256 / UNIT, y / 256 / UNIT, eye / UNIT])
    a = (heading >> 4) / 4096 * 2 * math.pi
    look, right = np.array([math.sin(a), math.cos(a), 0]), np.array([math.cos(a), -math.sin(a), 0])
    p = POINTS - e
    depth, aside = p @ look, p @ right
    near = np.flatnonzero((depth.max(1) > .01) & ((aside - .64 * depth).min(1) < 0) & ((aside + .64 * depth).max(1) > 0) & (np.abs(p[:, :, :2]).max((1, 2)) < 24))
    if among is not None: near = np.intersect1d(near, among)
    normal = np.cross(p[near, 1] - p[near, 0], p[near, 2] - p[near, 0])
    flat = np.linalg.norm(normal, axis=1) < 1e-9     # a wall that begins with nothing on its right
    normal[flat] = np.cross(p[near[flat], 2] - p[near[flat], 0], p[near[flat], 3] - p[near[flat], 0])
    offset = (normal * p[near, 0]).sum(1)
    front = offset < -1e-9                          # corners go round against the clock as seen from inside
    near, normal, offset = near[front], normal[front], offset[front]
    cols, rows = spots if spots else np.meshgrid(np.arange(W), np.arange(H))
    sx, sy = (cols + .5 - W / 2) / FX, (rows + .5 - H / 2) / FY
    ray = look + sx[..., None] * right - sy[..., None] * np.array([0, 0, 1])
    ray = ray.reshape(-1, 3)
    every = np.arange(len(ray))
    best, own = np.full(len(ray), 1e9), np.full(len(ray), -1)
    for k, m, o in zip(near, normal, offset):
        q = p[k]; d = depth[k]
        at = every
        if d.min() > .02:                           # only the rows and columns it can be in
            c0, c1 = (aside[k] / d).min() * FX + W / 2 - 1, (aside[k] / d).max() * FX + W / 2 + 1
            r0, r1 = (-q[:, 2] / d).min() * FY + H / 2 - 1, (-q[:, 2] / d).max() * FY + H / 2 + 1
            if c1 < 0 or c0 > W or r1 < 0 or r0 > H: continue
            if spots: at = np.flatnonzero((rows.ravel() >= r0) & (rows.ravel() <= r1) & (cols.ravel() >= c0) & (cols.ravel() <= c1))
            else: at = (np.arange(max(0, int(r0)), min(H, int(r1) + 1))[:, None] * W + np.arange(max(0, int(c0)), min(W, int(c1) + 1))).reshape(-1)
        v = ray[at]; along = v @ m
        t = np.where(along < -1e-9, o / np.where(along < -1e-9, along, 1), -1)
        ok = (t > 0) & (t < best[at])
        inward = np.cross(m, np.roll(q, -1, 0) - q)
        ok &= ((v * t[:, None]) @ inward.T - (inward * q).sum(1) > -1e-7).all(1)
        best[at[ok]], own[at[ok]] = t[ok], k
    tex, u, v, light = np.full(len(ray), -2), np.zeros(len(ray)), np.zeros(len(ray)), np.zeros((len(ray), 2), int)
    tile = e[:2].astype(int)
    for k in np.unique(own[own >= 0]):
        px = own == k; h = ray[px] * best[px, None] + e
        tx, ty, name, corners, kind = ALL[k]
        dx, dy = tx - tile[0], ty - tile[1]
        if max(abs(dx), abs(dy)) >= AROUND - 1 or dx * dx + dy * dy > (FAR + .5) ** 2: tex[px] = -1; continue
        tex[px] = name
        if kind == "floor": u[px], v[px] = h[:, 0] - tx, 1 - (h[:, 1] - ty)
        elif kind == "ceiling": u[px], v[px] = h[:, 1] - ty, 1 - (h[:, 0] - tx)
        else:
            l, r = np.array(corners[0][:2]), np.array(corners[1][:2])
            u[px] = (h[:, :2] - l) @ (r - l) / ((r - l) @ (r - l)); v[px] = (4 - h[:, 2]) % 1
        c = np.array(corners); middle = (c[0] + c[2])[:2] / 2 - e[:2]
        d = middle @ look[:2]
        light[px] = level_of(np.array([d - .003, d + .003]))
    shape = lambda a: a.reshape(*cols.shape, *a.shape[1:])
    return shape(tex), shape(u * 64), shape(v * 64), shape(light), np.unique(own[own >= 0])


def picture(n):
    with open(D / "run/FRAMES.BIN", "rb") as f:
        f.seek(n * W * H * 2)
        return np.frombuffer(f.read(W * H * 2), ">u2").reshape(H, W).astype(int)


def right(got, tex, u, v, light):
    ok = (tex < 0) & (got == 0)
    for du in (-1, 0, 1):
        for dv in (-1, 0, 1):
            texel = TEX[np.maximum(tex, 0), np.clip(np.floor(v) + dv, 0, 63).astype(int), np.clip(np.floor(u) + du, 0, 63).astype(int)]
            for c in range(2): ok = ok | (tex >= 0) & (WORDS[light[..., c], texel] == got)
    return ok


def job(n):
    got = picture(n); tex, u, v, light, seen = rays(n)
    ok = right(got, tex, u, v, light)
    y, x = np.nonzero(~ok)
    if len(y):
        off = np.arange(-3, 4) / 3
        cols, rows = (a.reshape(len(y), -1) for a in np.broadcast_arrays(x[:, None, None] + off, y[:, None, None] + off[:, None]))
        ok[y, x] = right(got[y, x, None], *rays(n, (cols, rows), seen)[:4]).any(1)
    there = tex >= 0
    want = np.where(there, WORDS[light[..., 0], TEX[np.maximum(tex, 0), np.clip(v, 0, 63).astype(int), np.clip(u, 0, 63).astype(int)]], 0)
    return n, int((~ok).sum()), int((~there).sum()), int((~there & (got != 0)).sum()), got, want, ~ok


def rgb(w):
    return np.stack([(w >> 11) * 255 // 31, (w >> 5 & 63) * 255 // 63, (w & 31) * 255 // 31], -1).astype(np.uint8)


def way():
    """Did the walker ever stand where its four corners have no room, or climb more than a step?"""
    faults, tiles, last = [], set(), None
    for n, (x, y, *_ ) in enumerate(LOG):
        x, y = x / 256 / UNIT, y / 256 / UNIT
        tiles.add((int(x), int(y)))
        for sx in (-.29, .29):
            for sy in (-.29, .29):
                px, py = x + sx, y + sy; fx, fy = px % 1, py % 1
                k = int(LEVEL.kind[int(py), int(px)])
                if k == 0 or k == 2 and fy > fx + .01 or k == 3 and fx + fy > 1.01 or k == 4 and fx + fy < .99 or k == 5 and fy < fx - .01:
                    faults.append((n, "in a wall"))
        if KIND == "keys" and last and math.hypot(x - last[0], y - last[1]) > .05 * STEPS: faults.append((n, "a jump"))
        last = x, y
    return faults, tiles


if __name__ == "__main__":
    n = min(len(LOG), (D / "run/FRAMES.BIN").stat().st_size // (W * H * 2))
    with Pool(8) as pool: done = pool.map(job, range(n), 2)
    bad = np.array([r[1] for r in done]); size = W * H
    counts = np.array(LOG)[:n, 4:]
    print("%d pictures: %.2f %% of the pixels wrong, most %.1f %% (picture %d); too far to be drawn %.1f %%, %d of them not black" % (
        n, 100 * bad.mean() / size, 100 * bad.max() / size, bad.argmax(), 100 * np.mean([r[2] for r in done]) / size, sum(r[3] for r in done)))
    print("corners %.0f (most %d), triangles %.0f (most %d) a picture" % (counts[:, 0].mean(), counts[:, 0].max(), counts[:, 1].mean(), counts[:, 1].max()))
    faults, tiles = way()
    print("way: %d tiles, %d faults %s" % (len(tiles), len(faults), faults[:5]))
    from PIL import Image
    show = sorted(set(np.argsort(-bad)[:4].tolist()) | set(np.linspace(0, n - 1, 8).astype(int).tolist()))[:12]
    rows = [np.concatenate([rgb(done[k][4]), rgb(done[k][5]), np.repeat((done[k][6] * 255).astype(np.uint8)[..., None], 3, 2)], 1) for k in show]
    half = (len(rows) + 1) // 2; rows += [np.zeros_like(rows[0])] * (2 * half - len(rows))
    Image.fromarray(np.concatenate([np.concatenate(rows[:half]), np.concatenate(rows[half:])], 1)).save(D / "check.png")
    print("check.png: the program's, the rays', what differs; pictures", show)
