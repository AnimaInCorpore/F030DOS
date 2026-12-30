"""Compare a test's pictures with rays through the level, and its way with the walls.  build.py calls it:
  check.py DIR LEVEL path|keys
The rays share only level.py's and objects.py's reading of the game's files with the program, and which tiles a thing
reaches: not how it finds, cuts or orders surfaces.  A thing is seen in front of its own tile's surfaces, else the
nearest counts.  Pictures of creatures and items with texels that change the colour behind them are laid over the
rest, the farthest first.
A pixel is right if its colour is that of a texel at most one away from where a ray hits that passes within a pixel
of it: the program puts corners on whole rows, and far away a row covers several texels.
Target artefact: no DOS counterpart."""
import os, sys
for n in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS"): os.environ.setdefault(n, "1")
import math, re, struct
from multiprocessing import Pool
from pathlib import Path
import numpy as np
from level import AROUND, BACK, CEILING, CORNERS, ENDS, EYE, FAR, HFOV, MIXES, OPEN, STEP, UNIT, WORK, Level, mixes
from objects import CREATURE_PIXEL, ITEM_PIXEL, flatten
from things import PLATE, Scene

D, NUMBER, KIND = Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3]          # keys: and the steps a picture
STEPS = int(sys.argv[4]) if len(sys.argv) > 4 else 4
EQU = {k: int(v) for k, v in re.findall(r"(?m)^(WIDTH|HEIGHT|ASPECT)\s+equ\s+(\d+)", (D / "scene.i").read_text())}
W, H = EQU["WIDTH"], EQU["HEIGHT"]
FX = W / 2 / math.tan(math.radians(HFOV / 2)); FY = FX / EQU["ASPECT"] * 1000
LEVEL = Level(NUMBER)
SCENE = Scene(NUMBER, LEVEL) if "empty" not in sys.argv else None
NEAR = 260 / UNIT                               # a picture nearer than that is not drawn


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
RECORDS = [b[0] for b in struct.iter_unpack("52s", (D / "run/WALK.LOG").read_bytes())]
LOG = [struct.unpack(">iiHHHHh", b[:18]) for b in RECORDS]
ANIM, DOORS = [struct.unpack(">H", b[18:20])[0] for b in RECORDS], [b[20:] for b in RECORDS]


def colours():
    c = np.rint(LEVEL.pal[LEVEL.dark] * np.array([31, 63, 31]) / 255).astype(int)
    return [LEVEL.picture(k) for k in range(64)], c[..., 0] << 11 | c[..., 1] << 5 | c[..., 2]


TEX, WORDS = colours()


def changes():
    """What the texels from MIXES on make of a screen word; of colours with the same word the first counts"""
    out = np.zeros((7, 65536), int); own = WORDS[0]
    for k in range(255, -1, -1): out[:, own[k]] = own[mixes(LEVEL)[:, k]]
    return out


CHANGES = changes()


def solids():
    """Per thing that is no picture, per position of a door: triangles (corners, U and V in texels), textures' numbers
    in TEX, and their order"""
    out = {}
    for t in SCENE.things.list if SCENE else []:
        if "trees" not in t: continue
        out[id(t)] = []
        for tree in t["trees"]:
            p, uv, tex, order = [], [], [], []
            for n, (_, points, u, normal, name) in enumerate(flatten(tree)):
                for k in range(1, len(points) - 1):
                    p.append(points[[0, k, k + 1]]); uv.append(u[[0, k, k + 1]] + ((0, .5) if name[0] == "ramp" else 0)); tex.append(number_of(name)); order.append(n)
            out[id(t)].append((np.array(p), np.array(uv, float), np.array(tex), np.array(order)))
    return out


NUMBERS = {}


def number_of(name):
    if name[0] == "tile": return name[1]
    if name not in NUMBERS:
        NUMBERS[name] = len(TEX); TEX.append(LEVEL.dark[:, name[1]][:, None] if name[0] == "ramp" else SCENE.things.texture(name))
    return NUMBERS[name]


def picture_of(t, n, heading):
    """A creature's or an item's: number in TEX, texels to the left of its place and above it, size of one"""
    if t["kind"] == "item":
        name = t["pictures"][0]
        if name not in NUMBERS: NUMBERS[name] = len(TEX); TEX.append(SCENE.things.files.picture(*name))
        h, w = TEX[NUMBERS[name]].shape
        return NUMBERS[name], w / 2, h, ITEM_PIXEL
    view = t["views"][SCENE.things.files.angles[(t["turn"] * 4 - (heading >> 11)) % 32]]
    k = view[(t["first"] + ANIM[n]) % len(view)]; name = t["slot"], k; f = SCENE.things.creatures[t["slot"]][k]
    if name not in NUMBERS: NUMBERS[name] = len(TEX); TEX.append(f[4])
    return NUMBERS[name], f[2], f[3], CREATURE_PIXEL


SOLIDS = solids()
REACH = {}
for tile, held in (SCENE.tiles.items() if SCENE else []):
    for t, _ in held: REACH.setdefault(id(t), set()).add(tile)


def see_things(n, e, look, right, ray, rows_of, tiles_own, depth_own, spots, only):
    """Things in front of the surfaces: tex, u, v, light, for the rays that hit one; and which things"""
    heading = LOG[n][3]
    m = len(ray); best = np.full(m, 1e9); rank = np.full(m, -10 ** 9)
    tex, u, v, light, seen, whose = np.full(m, -1), np.zeros(m), np.zeros(m), np.zeros((m, 2), int), set(), np.zeros(m, np.int64)
    over = []
    sx, sz = ray @ right, ray[:, 2]
    here = e[:2].astype(int)

    def put(at, t, uu, vv, number, order, lights):
        """lights: per ray, or None: by the tile that the point is in.  order: who is seen of faces in one place, of two
        things the later one"""
        p = ray[at] * t[:, None] + e; tile = np.floor(p[:, :2] + 0).astype(int)
        inside = np.array([tuple(q) in reach for q in tile]) if len(at) else np.zeros(0, bool)
        tile[~inside] = home
        off = tile - here
        ok = (np.abs(off).max(1) < AROUND - 1) & ((off ** 2).sum(1) <= (FAR + .5) ** 2)
        ok &= (tile == tiles_own[at]).all(1) | (t < depth_own[at])
        ok &= (t < best[at] - 2e-3) | (t < best[at] + 2e-3) & (order + ("trees" in thing) > rank[at]) | (whose[at] == id(thing.get("on")))
        a = TEX[number]; iu, iv = np.clip(np.floor(uu), 0, a.shape[1] - 1).astype(int), np.clip(np.floor(vv), 0, a.shape[0] - 1).astype(int)
        ok &= a[iv, iu] != 0 if number >= 64 else True
        if not ok.any(): return
        at, tile = at[ok], tile[ok]
        if "trees" not in thing and (a >= MIXES).any():
            over.append((at, t[ok], np.full(len(at), number), uu[ok], vv[ok], np.repeat(level_of(np.array([[lights - .003, lights + .003]])), len(at), 0))); seen.add(id(thing)); return
        best[at], rank[at], tex[at], u[at], v[at], whose[at] = t[ok], order, number, uu[ok], vv[ok], id(thing)
        d = (tile + .5 - e[:2]) @ look[:2] if lights is None else np.full(len(at), lights)
        light[at] = level_of(np.stack([d - .003, d + .003], -1)); seen.add(id(thing))

    for thing in sorted(only if only is not None else SCENE.things.list, key=lambda t: "trees" not in t):
        c = (thing["box"][0] + thing["box"][1]) / 2 - e; far = np.linalg.norm(thing["box"][1] - thing["box"][0]) / 2 + 1e-3
        if np.linalg.norm(c[:2]) > FAR + 2 or c @ look < -far or abs(c @ right) > .64 * (c @ look) + far * 1.4: continue
        home, reach = thing["home"], REACH[id(thing)]
        if "trees" not in thing:
            a = thing["at"] - e; d, aside = a @ look, a @ right
            if d < NEAR: continue
            number, left, up, size = picture_of(thing, n, heading)
            uu, vv = (sx * d - aside) / size[0] + left, up - (sz * d - a[2]) / size[1]
            h, w = TEX[number].shape
            at = np.flatnonzero((uu >= 0) & (uu < w) & (vv >= 0) & (vv < h))
            put(at, np.full(len(at), d), uu[at], vv[at], number, -10 ** 8, d); continue
        P, UV, T, O = SOLIDS[id(thing)][DOORS[n][thing["number"]] if thing["kind"] == "door" else 0]
        q = P - e; m_ = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]); o = (m_ * q[:, 0]).sum(1)
        for k in np.flatnonzero(o < -1e-10):
            d = q[k] @ look
            if d.max() < .02: continue
            if d.min() > .02:
                x = q[k] @ right / d; z = q[k][:, 2] / d
                at = np.flatnonzero((sx >= x.min() - .001) & (sx <= x.max() + .001) & (sz >= z.min() - .001) & (sz <= z.max() + .001))
            else: at = np.arange(m)
            r = ray[at]; along = r @ m_[k]; t = np.where(along < -1e-12, o[k] / np.where(along < -1e-12, along, 1), -1)
            h = r * t[:, None]; size = m_[k] @ m_[k]
            w = np.stack([np.cross(q[k, 2] - q[k, 1], h - q[k, 1]) @ m_[k], np.cross(q[k, 0] - q[k, 2], h - q[k, 2]) @ m_[k]], -1) / size
            w = np.concatenate([w, 1 - w.sum(1, keepdims=True)], 1)
            ok = (t > 0) & (w > -1e-6).all(1); at, t, w = at[ok], t[ok], w[ok]
            if len(at): f = w @ UV[k]; put(at, t, f[:, 0], f[:, 1], int(T[k]), O[k] - 500 * (thing.get("number") == PLATE and thing["kind"] == "model") - 1000 * int(np.abs(np.array(home) - here).sum()), None)
    layers = []                                     # what is laid over a ray's surface, the farthest first
    if over:
        at, t, *more = (np.concatenate(c) for c in zip(*over)); behind = np.where(tex >= 0, best, 1e9)
        ok = t < behind[at] - 2e-3; at, t, more = at[ok], t[ok], [c[ok] for c in more]
        order = np.lexsort((-t, at)); at, more = at[order], [c[order] for c in more]
        turn = np.arange(len(at)) - np.searchsorted(at, at)
        layers = [(at[turn == k], *(c[turn == k] for c in more)) for k in range(turn.max() + 1 if len(turn) else 0)]
    return tex, u, v, light, seen, layers


def level_of(depth):
    return np.clip(((np.floor(depth * UNIT / 256) + .5) * 256 / UNIT - 1) * 15 / (FAR - 1), 0, 15).astype(int)


def rays(n, spots=None, among=None, only=None):
    """Of the whole picture, or of spots (columns, rows) among some surfaces.
    Texture, U, V and two candidates for the light per pixel; texture -1: beyond the reach, -2: nothing at all"""
    x, y, eye, heading, _, _, horizon = LOG[n]
    middle_row = H / 2 + horizon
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
    sx, sy = (cols + .5 - W / 2) / FX, (rows + .5 - middle_row) / FY
    ray = look + sx[..., None] * right - sy[..., None] * np.array([0, 0, 1])
    ray = ray.reshape(-1, 3)
    every = np.arange(len(ray))
    best, own = np.full(len(ray), 1e9), np.full(len(ray), -1)
    for k, m, o in zip(near, normal, offset):
        q = p[k]; d = depth[k]
        at = every
        if d.min() > .02:                           # only the rows and columns it can be in
            c0, c1 = (aside[k] / d).min() * FX + W / 2 - 1, (aside[k] / d).max() * FX + W / 2 + 1
            r0, r1 = (-q[:, 2] / d).min() * FY + middle_row - 1, (-q[:, 2] / d).max() * FY + middle_row + 1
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
    u, v, seen, layers = u * 64, v * 64, None, []
    if SCENE:
        tiles = np.concatenate([TILE, [[-9, -9]]])[own]
        a, b, c, d, seen, layers = see_things(n, e, look, right, ray, None, tiles, best, spots, only)
        px = a >= 0; tex[px], u[px], v[px], light[px] = a[px], b[px], c[px], d[px]
    shape = lambda a: a.reshape(*cols.shape, *a.shape[1:])
    return shape(tex), shape(u), shape(v), shape(light), layers, np.unique(own[own >= 0]), seen


def picture(n):
    with open(D / "run/FRAMES.BIN", "rb") as f:
        f.seek(n * W * H * 2)
        return np.frombuffer(f.read(W * H * 2), ">u2").reshape(H, W).astype(int)


def texels(tex, u, v, du=0, dv=0):
    out = np.zeros(tex.shape, int)
    for k in np.unique(tex[tex >= 0]):
        px = tex == k; a = TEX[k]
        out[px] = a[np.clip(np.floor(v[px]) + dv, 0, a.shape[0] - 1).astype(int), np.clip(np.floor(u[px]) + du, 0, a.shape[1] - 1).astype(int)]
    return out


def lay(word, layers, c, du=0, dv=0):
    """The layers over the screen words of all rays, for candidate c of the light and texels a little aside"""
    word = word.copy()
    for at, tex, u, v, light in layers:
        texel = texels(tex, u, v, du, dv); mix = texel >= MIXES
        word[at] = np.where(mix, CHANGES[np.where(mix, texel - MIXES, 0), word[at]], np.where(texel > 0, WORDS[light[:, c], texel], word[at]))
    return word


NEXT = [(du, dv) for du in (-1, 0, 1) for dv in (-1, 0, 1)]


def right(got, tex, u, v, light, layers):
    got = np.broadcast_to(got, tex.shape); ok, there = np.zeros(tex.size, bool), tex >= 0
    some = np.unique(np.concatenate([l[0] for l in layers])) if layers else np.zeros(0, int)
    for du, dv in NEXT:
        texel = texels(tex, u, v, du, dv)
        for c in range(2):
            word = np.where(there, WORDS[light[..., c], texel], 0).reshape(-1)
            for more in NEXT if len(some) else [None]:
                hit = (lay(word, layers, c, *more) if more else word) == got.reshape(-1)
                if more and more != NEXT[0]: ok[some] |= hit[some]
                else: ok |= hit
    return ok.reshape(tex.shape)


def job(n):
    got = picture(n); tex, u, v, light, layers, seen, things = rays(n)
    ok = right(got, tex, u, v, light, layers)
    y, x = np.nonzero(~ok)
    if len(y):
        off = np.arange(-3, 4) / 3
        cols, rows = (a.reshape(len(y), -1) for a in np.broadcast_arrays(x[:, None, None] + off, y[:, None, None] + off[:, None]))
        ok[y, x] = right(got[y, x, None], *rays(n, (cols, rows), seen, SCENE and [t for t in SCENE.things.list if id(t) in things])[:5]).any(1)
    there = tex >= 0
    want = lay(np.where(there, WORDS[light[..., 0], texels(tex, u, v)], 0).reshape(-1), layers, 0).reshape(tex.shape)
    thing, mixed = tex >= 64, np.zeros(tex.size, bool)
    for at, number, a, b, _ in layers: thing.reshape(-1)[at] = True; mixed[at] |= texels(number, a, b) >= MIXES
    mixed = mixed.reshape(tex.shape); there |= thing
    return n, int((~ok).sum()), int((~there).sum()), int((~there & (got != 0)).sum()), got, want, ~ok, int((~ok & thing).sum()), int(thing.sum()), int((~ok & mixed).sum()), int(mixed.sum())


def rgb(w):
    return np.stack([(w >> 11) * 255 // 31, (w >> 5 & 63) * 255 // 63, (w & 31) * 255 // 31], -1).astype(np.uint8)


def way():
    """Did the walker ever stand where its four corners have no room, or climb more than a step?"""
    faults, tiles, last, through, opened, met = [], set(), None, 0, 0, set()
    solid = list(SCENE.solids()) if SCENE and KIND == "keys" else []
    gates = [t for t in SCENE.things.list if t["kind"] == "door"] if SCENE else []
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
        for t, mid, size, low, top in solid if last else []:       # further into something solid than before
            side = lambda x, y: np.abs(np.array([x, y]) - mid) - size
            if (side(x, y) < .01).all() and low < LOG[n][2] / UNIT and top > LOG[n][2] / UNIT - .5: met.add(id(t))
            if (side(x, y) < -.01).all() and not (side(*last) < -.01).all() and low < LOG[n][2] / UNIT and top > LOG[n][2] / UNIT - .5: faults.append((n, "in a %s %x" % (t["kind"], t["id"])))
        for t in gates if last and KIND == "keys" else []:     # through the plane of a door, between its posts
            a = t["turn"] * math.pi / 4; ahead, aside = (lambda p: (p[0] - t["at"][0]) * math.sin(a) + (p[1] - t["at"][1]) * math.cos(a)), (lambda p: abs((p[0] - t["at"][0]) * math.cos(a) - (p[1] - t["at"][1]) * math.sin(a)))
            was, now = (DOORS[k][t["number"]] for k in (n - 1, n))
            opened += was < 4 <= now
            if ahead(last) * ahead((x, y)) < 0 and max(aside(last), aside((x, y))) < .5:
                through += 1
                if was < 4 and now < 4: faults.append((n, "through a closed door"))
        last = x, y
    if KIND == "keys" and SCENE: print("doors: %d opened, %d times through one; %d solid things touched" % (opened, through, len(met)))
    return faults, tiles


if __name__ == "__main__":
    n = min(len(LOG), (D / "run/FRAMES.BIN").stat().st_size // (W * H * 2))
    with Pool(8) as pool: done = pool.map(job, range(n), 2)
    bad = np.array([r[1] for r in done]); size = W * H
    counts = np.array(LOG)[:n, 4:6]; horizon = np.array(LOG)[:n, 6]
    print("%d pictures: %.2f %% of the pixels wrong, most %.1f %% (picture %d); too far to be drawn %.1f %%, %d of them not black" % (
        n, 100 * bad.mean() / size, 100 * bad.max() / size, bad.argmax(), 100 * np.mean([r[2] for r in done]) / size, sum(r[3] for r in done)))
    print("corners %.0f (most %d), triangles %.0f (most %d) a picture" % (counts[:, 0].mean(), counts[:, 0].max(), counts[:, 1].mean(), counts[:, 1].max()))
    if horizon.any(): print("horizon %d to %d rows from the middle" % (horizon.min(), horizon.max()))
    if SCENE: print("things: %.1f %% of the pixels, %.2f %% of those wrong" % (100 * np.mean([r[8] for r in done]) / size, 100 * sum(r[7] for r in done) / max(1, sum(r[8] for r in done))))
    if SCENE: print("changed colours: %.2f %% of the pixels, %.2f %% of those wrong" % (100 * np.mean([r[10] for r in done]) / size, 100 * sum(r[9] for r in done) / max(1, sum(r[10] for r in done))))
    faults, tiles = way()
    print("way: %d tiles, %d faults %s" % (len(tiles), len(faults), faults[:5]))
    from PIL import Image
    show = sorted(set(np.argsort(-bad)[:4].tolist()) | set(np.linspace(0, n - 1, 8).astype(int).tolist()))[:12]
    rows = [np.concatenate([rgb(done[k][4]), rgb(done[k][5]), np.repeat((done[k][6] * 255).astype(np.uint8)[..., None], 3, 2)], 1) for k in show]
    half = (len(rows) + 1) // 2; rows += [np.zeros_like(rows[0])] * (2 * half - len(rows))
    Image.fromarray(np.concatenate([np.concatenate(rows[:half]), np.concatenate(rows[half:])], 1)).save(D / "check.png")
    print("check.png: the program's, the rays', what differs; pictures", show)
