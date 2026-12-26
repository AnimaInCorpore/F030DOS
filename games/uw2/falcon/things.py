"""The objects of a level (objects.py) as walk.s draws them.  Target artefact: no DOS counterpart; the output holds
game data and stays in build/.
Whatever a tile holds is one tree: a node is the plane of some faces and what lies on either side of it, a leaf holds
pictures that face the eye.  What reaches over an open side of its tile is cut there, so the tiles' order holds."""
import math
import numpy as np
from objects import DOOR_STATES, PORTCULLIS, Files, Things, flatten

UNIT = 2048
SIDES = {"n": (0, 1), "s": (0, -1), "e": (1, 0), "w": (-1, 0)}
BACK = dict(zip("nsew", "snwe"))
MOST_CORNERS, MOST_IN_LEAF, EPS = 8, 40, 1 / 1024
PLATE = 22                                                      # a wall's texture upright: signs and levers hang on it
TABLES = 3, 24, 25, 26, 27, 31                                  # models with something flat on top
HOLE = 1 << 31


class Sheet:
    """Pictures in pages of 256 columns, in shelves"""
    def __init__(self, border):
        self.border, self.want, self.at = border, {}, {}

    def add(self, name, pixels):
        self.want.setdefault(name, pixels)

    def pack(self):
        x = y = high = 0
        for name, p in sorted(self.want.items(), key=lambda e: (-e[1].shape[0], -e[1].shape[1], str(e[0]))):
            h, w = p.shape[0] + 2 * self.border, p.shape[1] + 2 * self.border
            if x + w > 256: x, y, high = 0, y + high, 0
            self.at[name] = (y + self.border) * 256 + x + self.border; x += w; high = max(high, h)
        out = np.zeros((y + high, 256), np.uint8)
        for name, p in self.want.items():
            r, c = divmod(self.at[name], 256); out[r:r + p.shape[0], c:c + p.shape[1]] = p
        return out


def clip(points, uv, axis, limit, sign):
    """The part of a polygon where sign * (coordinate - limit) <= 0"""
    out, tex = [], []
    d = sign * (points[:, axis] - limit)
    for k in range(len(points)):
        n = (k + 1) % len(points)
        if d[k] <= 0: out.append(points[k]); tex.append(uv[k])
        if d[k] * d[n] < 0:
            t = d[k] / (d[k] - d[n]); out.append(points[k] + t * (points[n] - points[k])); tex.append(uv[k] + t * (uv[n] - uv[k]))
    return np.array(out).reshape(-1, 3), np.array(tex).reshape(-1, 2)


def sorts(tree):
    """The planes by which a model sorts its faces"""
    for f in tree:
        if f[0] == "sort": yield f[1], f[2]; yield from sorts(f[3]); yield from sorts(f[4])


def split(points, uv, normal, dist):
    d = points @ normal - dist
    parts = []
    for sign in (-1, 1):
        out, tex = [], []
        for k in range(len(points)):
            n = (k + 1) % len(points)
            if sign * d[k] >= -EPS: out.append(points[k]); tex.append(uv[k])
            if (d[k] > EPS and d[n] < -EPS) or (d[k] < -EPS and d[n] > EPS):
                t = d[k] / (d[k] - d[n]); out.append(points[k] + t * (points[n] - points[k])); tex.append(uv[k] + t * (uv[n] - uv[k]))
        parts.append((np.array(out), np.array(tex)))
    return parts                                                # behind, in front


class Scene:
    def __init__(self, number, level):
        self.level, self.things = level, Things(number, level)
        self.solid, self.sprites = Sheet(0), Sheet(1)
        self.points, self.point_of, self.words = [], {}, []
        self.pictures, self.picture_of, self.views = [], {}, {}
        self.cells = [(0, 0, 0)] * 4096                         # tree, bridge, door
        self.nodes = self.faces = self.most_leaf = 0
        for t in level.used(): self.solid.add(("tile", t), level.picture(t))
        self.tiles = {}
        flat = [t for t in self.things.list if t["kind"] == "model" and t["number"] in TABLES]
        for t in self.things.list:                              # what is on a table may lie a little below its top
            if t["kind"] != "item": continue
            for m in flat:
                low, high = m["box"]
                if (low[:2] <= t["at"][:2]).all() and (t["at"][:2] <= high[:2]).all() and low[2] * .55 + high[2] * .45 <= t["at"][2] <= high[2] + .1: t["on"] = m
        for t in self.things.list: self.spread(t)
        for t in self.things.list:                              # every texture must have its place before faces name it
            for tree in t.get("trees", []):
                for f in flatten(tree): self.texture(f[4])
        self.ramp_sheet()
        self.solid_page, self.sprite_page = self.solid.pack(), None
        for t in self.things.list: self.picture_numbers(t)
        self.sprite_page = self.sprites.pack()
        self.word(0, 0)                                         # so no tree is at 0
        for tile, held in sorted(self.tiles.items()): self.tile(tile, held)

    # ---- Which tiles a thing reaches, and the sides of each at which it is cut
    def open_to(self, x, y, side, low):
        from level import OPEN
        dx, dy = SIDES[side]; nx, ny = x + dx, y + dy; k = self.level.kind
        if side not in OPEN[int(k[y, x])] or BACK[side] not in OPEN[int(k[ny, nx])]: return False
        return max(self.level.height(nx, ny, c) for c in ((0, 0), (1, 0), (1, 1), (0, 1))) / 4 <= low + .13

    def spread(self, t):
        (x, y), (low, high) = t["home"], t["box"]
        reach = {}
        if t["kind"] == "door": low, high = low * 0 + (x, y, 0), high * 0 + (x + 1, y + 1, 4)
        for s, over in (("w", low[0] < x - EPS), ("e", high[0] > x + 1 + EPS), ("s", low[1] < y - EPS), ("n", high[1] > y + 1 + EPS)):
            if over and self.open_to(x, y, s, t["box"][0][2]): reach[SIDES[s]] = 1
        for ex in (-1, 1):
            for ey in (-1, 1):
                a, b = (ex, 0), (0, ey)
                sx, sy = "e" if ex > 0 else "w", "n" if ey > 0 else "s"
                over = (high[0] > x + 1 if ex > 0 else low[0] < x) and (high[1] > y + 1 if ey > 0 else low[1] < y)
                if over and (a in reach and self.open_to(x + ex, y, sy, t["box"][0][2]) or b in reach and self.open_to(x, y + ey, sx, t["box"][0][2])): reach[ex, ey] = 1
        reach[0, 0] = 1
        for ex, ey in reach:
            cut = set()
            for s, (dx, dy) in SIDES.items():
                if (ex + dx, ey + dy) in reach or (dx and dx == -ex) or (dy and dy == -ey): cut.add(s)
            self.tiles.setdefault((x + ex, y + ey), []).append((t, cut))

    # ---- Textures and pictures
    def is_hole(self, texture):
        if texture[0] in ("tile", "ramp"): return False
        p = self.things.texture(texture)
        return bool((p[12:] == 0).any() if texture[0] == "door" else (p == 0).any())

    def texture(self, texture):
        if texture[0] == "ramp": return
        if self.is_hole(texture): self.sprites.add(texture, self.things.texture(texture))
        elif texture[0] == "tile": self.solid.add(texture, self.level.picture(texture[1]))
        else: self.solid.add(texture, np.pad(self.things.texture(texture), 1, "edge"))     # a span may read one too far

    def ramp_sheet(self):
        """One colour in four columns of a texture, darker by a level of light from row to row"""
        used = sorted({f[4][1] for t in self.things.list for tree in t.get("trees", []) for f in flatten(tree) if f[4][0] == "ramp"})
        self.ramps = {c: k for k, c in enumerate(used)}
        self.solid.add("ramps", np.zeros((16 * max(1, (len(used) + 15) // 16), 64), np.uint8))

    def place(self, texture):
        if texture[0] == "ramp":
            k = self.ramps[texture[1]]; return self.solid.at["ramps"] + k // 16 * 16 * 256 + k % 16 * 4
        if texture in self.sprites.at: return self.hole(texture) | HOLE
        return self.solid.at[texture] + (0 if texture[0] == "tile" else 257)

    def hole(self, name):
        """A see-through picture starts at texel (1, 1), for rounding may lead to the one before the first"""
        return self.sprites.at[name] - 257

    def picture(self, name, pixels, left, up, size):
        """Its number.  left, up: texels from its corner to the thing's place; size: of a texel, in tiles"""
        if name not in self.picture_of:
            rows, cols = np.flatnonzero(pixels.any(1)), np.flatnonzero(pixels.any(0))
            if not len(rows): rows = cols = np.array([0])
            r, c = rows[0], cols[0]; p = pixels[r:rows[-1] + 1, c:cols[-1] + 1]
            self.sprites.add(name, p)
            self.picture_of[name] = len(self.pictures)
            u = lambda n, s: round(n * s * UNIT)
            self.pictures.append((name, u(left - c, size[0]), u(c + p.shape[1] - left, size[0]), u(up - r, size[1]), u(r + p.shape[0] - up, size[1]),
                                  2 * p.shape[1], 2 * p.shape[0] + 2, u(1, size[0])))
        return self.picture_of[name]

    def picture_numbers(self, t):
        from objects import CREATURE_PIXEL, ITEM_PIXEL
        if t["kind"] == "item":
            name = t["pictures"][0]; p = self.things.files.picture(*name)
            t["picture"] = self.picture(name, p, p.shape[1] / 2, p.shape[0], ITEM_PIXEL)
        elif t["kind"] == "creature":
            frames = self.things.creatures[t["slot"]]
            t["numbers"] = [[self.picture((t["slot"], k), frames[k][4], frames[k][2], frames[k][3], CREATURE_PIXEL) for k in v] for v in t["views"]]

    # ---- The tables
    def word(self, *v):
        at = len(self.words) * 2; self.words.extend(int(w) & 0xFFFF for w in v); return at

    def long(self, *v):
        at = len(self.words) * 2
        for w in v: self.words.extend((int(w) >> 16 & 0xFFFF, int(w) & 0xFFFF))
        return at

    def tile(self, tile, held):
        self.now = tile
        doors = [t for t, _ in held if t["kind"] == "door" and t["home"] == tile]
        top = min(255, round(self.things.bridges.get(tile, 0) * 32))
        if doors:
            roots = [self.tree(tile, held, s) for s in range(DOOR_STATES)]
            at = self.word(doors[0]["number"], 0); self.long(*roots)
            self.cells[tile[1] * 64 + tile[0]] = at | HOLE, top, doors[0]["number"] + 1
        else: self.cells[tile[1] * 64 + tile[0]] = self.tree(tile, held, None), top, 0

    def tree(self, tile, held, state):
        faces, spots, planes, corner = [], [], [], np.array([*tile, 0.])
        for t, cut in held:
            if "trees" in t:
                which = t["trees"][(t["state"] if state is None else state) if len(t["trees"]) > 1 else 0]
                planes += [(n, (o - corner) @ n) for n, o in sorts(which)]
                for f in flatten(which):
                    p, uv = f[1] - corner, f[2]
                    for s in cut:
                        axis = 0 if s in "ew" else 1
                        if len(p): p, uv = clip(p, uv, axis, 1 if s in "ne" else 0, 1 if s in "ne" else -1)
                    if len(p) < 3 or max(np.linalg.norm(np.cross(p[k] - p[0], p[k + 1] - p[0])) for k in range(1, len(p) - 1)) < 1e-6: continue
                    n = sum(np.cross(p[k], p[(k + 1) % len(p)]) for k in range(len(p))); n = n / np.linalg.norm(n)
                    faces.append((p, uv, n, p.mean(0) @ n, f[4], len(faces) - (10000 if t.get("number") == PLATE and t["kind"] == "model" else 0)))
            else:
                at = t["at"] - corner
                z = max(at[2], t["on"]["box"][1][2]) if "on" in t else at[2]
                spots.append((t, at, cut, np.clip((at[0], at[1], z + .03), (0, 0, 0), (1, 1, 4))))
        return self.node(faces, spots, planes)

    def node(self, faces, spots, planes):
        if not faces: return self.leaf(spots) if spots else 0
        best = None                                             # the planes that the model came with cut the least
        for k, (n, d) in [(k, f[2:4]) for k, f in enumerate(faces)] + [(-1, p) for p in planes]:
            cuts = front = back = 0
            for g in faces:
                e = g[0] @ n - d; up, down = e.max() > EPS, e.min() < -EPS
                cuts += up and down; front += up and not down; back += down and not up
            if k < 0 and not (front and back): continue
            score = cuts * 20 + abs(front - back)
            if best is None or score < best[0]: best = score, n, d, k
        _, n, d, own = best
        same, other, front, back = [], [], [], []
        for k, g in enumerate(faces):
            e = g[0] @ n - d; up, down = e.max() > EPS and k != own, e.min() < -EPS and k != own
            if up and down:
                behind, before = split(g[0], g[1], n, d)
                if len(before[0]) > 2: front.append((*before, *g[2:]))
                if len(behind[0]) > 2: back.append((*behind, *g[2:]))
            elif up: front.append(g)
            elif down: back.append(g)
            else: (same if g[2] @ n > 0 else other).append(g)
        ahead = [s for s in spots if s[3] @ n - d >= 0]; rest = [s for s in spots if s[3] @ n - d < 0]
        a, b = self.node(front, ahead, planes), self.node(back, rest, planes)
        fa, fb = self.face_list(same), self.face_list(other)
        self.nodes += 1
        at = self.word(1, *np.rint(n * 16384)); self.long(round(d * UNIT * 16384), a, b, fa, fb)
        return at

    def leaf(self, spots):
        if len(spots) > MOST_IN_LEAF: raise SystemExit("%d pictures in one leaf" % len(spots))
        self.most_leaf = max(self.most_leaf, len(spots))
        views = [self.creature(t) if t["kind"] == "creature" else t["picture"] for t, *_ in spots]
        at = self.word(0, len(spots))
        for (t, p, cut, _), v in zip(spots, views):
            self.word(*np.rint(p * UNIT), sum(1 << "nsew".index(s) for s in cut)); self.long(v)
        return at

    def creature(self, t):
        numbers = tuple(map(tuple, t["numbers"]))
        if numbers not in self.views: self.views[numbers] = self.word(*[w for v in numbers for w in (len(v), *(v + (0,) * 7)[:7])])
        key = numbers, t["turn"], t["first"]
        if key not in self.views: self.views[key] = self.word(t["turn"] * 4 + 32, t["first"]); self.long(self.views[numbers])
        return self.views[key] | HOLE

    def face_list(self, faces):
        """Where the count of them is and the faces; what was painted last comes first"""
        if not faces: return 0
        out = []
        for p, uv, n, d, texture, order in sorted(faces, key=lambda f: -f[5]):
            hole, ramp = texture in self.sprites.at, texture[0] == "ramp"
            spots = np.rint(p * UNIT).astype(int)
            keep = [k for k in range(len(p)) if (spots[k] != spots[k - 1]).any()]
            if len(keep) < 3: continue
            if ramp: bytes_ = [(8, min(15, max(0, round(v))) * 4 + 2) for _, v in uv]
            else: bytes_ = [tuple(min(255, max(0, round(c * 2 + 2 if hole else c * 4))) for c in e) for e in uv]
            ids = [self.point(spots[k]) for k in keep]
            edge = [(p[k - 1], p[k] - p[k - 1]) for k in range(len(p)) if np.linalg.norm(p[k] - p[k - 1]) > EPS]
            thin = min(max(np.linalg.norm(np.cross(e, q - a)) for q in p) / np.linalg.norm(e) for a, e in edge)
            for k in range(1, len(keep) - 1, MOST_CORNERS - 2):
                out.append((round(thin * UNIT), self.place(texture), [(ids[j], bytes_[keep[j]]) for j in (0, *range(k, min(len(keep), k + MOST_CORNERS - 1)))]))
        if not out: return 0
        at = self.word(len(out)); self.faces += len(out)
        for thin, place, corners in out:
            self.word(len(corners), thin); self.long(place)
            for i, (u, v) in corners: self.word(i, u << 8 | v)
        return at

    def point(self, spot):
        """Of the picture's corners each is sent once: those of one tile's trees that are in the same place"""
        key = self.now, *map(int, spot)
        if key not in self.point_of: self.point_of[key] = len(self.points); self.points.append(key[1:])
        return self.point_of[key]

    def solids(self):
        """What stands in the walker's way: middle, half its size with room for the walker, bottom and top, in tiles.
        Which things, their height and least size are the game's (COMOBJ.DAT); the room is a placeholder, and that
        creatures are narrow: they do not step aside yet, and would close corridors"""
        for t in self.things.list:
            high, wide = self.things.files.common[2 + t["id"] * 11:][:2]
            if not high or t["kind"] == "door" or t.get("number") == 2 and t["kind"] == "model": continue
            low, up = (b[:2] for b in t["box"]); half, wide = (up - low) / 2, (wide & 7) / 8
            if t["kind"] == "creature": size = np.full(2, .19)
            elif t["kind"] == "item": size = np.full(2, wide + .1)
            else: size = np.maximum((0 if t["number"] == PLATE else wide) + .1, half + (.15 if high > 22 else .1))
            yield t, (low + up) / 2, size, t["at"][2], t["at"][2] + high / 32

    def solid_words(self):
        """Per tile where its list is, 0: none; a list: how many and then for each x, y in the tile, sizes, bottom, top"""
        tiles, out = [[] for _ in range(4096)], [0] * 4097
        for _, mid, size, low, top in self.solids():
            a, b = np.floor(mid - size).astype(int), np.floor(mid + size).astype(int)
            for y in range(max(0, a[1]), min(63, b[1]) + 1):
                for x in range(max(0, a[0]), min(63, b[0]) + 1):
                    tiles[y * 64 + x].append([round(v * UNIT) for v in (mid[0] - x, mid[1] - y, *size, low, top)])
        for k, l in enumerate(tiles):
            if l: out[k] = len(out); out += [len(l)] + [w for e in l for w in e]
        return out

    def doors(self, states=None):
        """states: for each, instead of the level's"""
        out = []
        for t in self.things.list:
            if t["kind"] != "door": continue
            a = t["turn"] * math.pi / 4; n = math.sin(a), math.cos(a)      # the way through it
            x, y = t["home"]
            out += [y * 64 + x, t["state"] if states is None else states[t["number"] % len(states)], *(round((t["at"][k] - t["home"][k] + n[k] / 64) * UNIT) for k in (0, 1)), *(round(v * 16384) for v in n), x, y]
        return out


def light_sheet(page, ramps, at, dark):
    """The page as palette indices for the tables; and with the ramps' colours in every light level"""
    out = page.copy(); r0, c0 = divmod(at, 256)
    for c, k in ramps.items():
        for d in range(16): out[r0 + k // 16 * 16 + d, c0 + k % 16 * 4:c0 + k % 16 * 4 + 4] = dark[d, c]
    return out
