"""A level of Ultima Underworld II as walk.s wants it.  Target artefact: no DOS counterpart; the output holds
game data and stays in build/.  Reads the local game files that work/ark.py knows (analysis/data-formats.md)."""
import collections, math, struct, sys
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
WORK = HERE.parent / "work"
sys.path.insert(0, str(WORK))
from ark import Ark  # noqa: E402
sys.path.insert(0, str(HERE))
from things import HOLE, Scene, light_sheet  # noqa: E402

UNIT, STEPS = 2048, 512                     # a tile, a step of height
MIXES = 0xF9                                # texels from here on change the colour behind them; as in draw_persp.s
EYE = round(.68 * UNIT)                     # placeholders: eye, lens, reach, light, ceiling's texture
HFOV, FAR, CEILING = 64, 12, 15
AROUND = 14
SIDES = "nsew"
OPEN = {0: "", 1: "nsew", 2: "se", 3: "sw", 4: "ne", 5: "nw", 6: "nsew", 7: "nsew", 8: "nsew", 9: "nsew"}
STEP = {"n": (0, 1), "s": (0, -1), "e": (1, 0), "w": (-1, 0)}
BACK = dict(zip("nsew", "snwe"))
ENDS = {"n": ((0, 1), (1, 1)), "s": ((1, 0), (0, 0)), "e": ((1, 1), (1, 0)), "w": ((0, 0), (0, 1))}  # left, right from inside
CORNERS = ((0, 0), (1, 0), (1, 1), (0, 1))


class Level:
    def __init__(self, number):
        ark = Ark(WORK / "extracted/D3/DATA/LEV.ARK")
        raw = np.frombuffer(ark.record(number)[0][:16384], "<u4").astype(np.int64).reshape(64, 64)
        self.kind, self.floor, self.floor_tex, self.wall_tex = raw & 15, raw >> 4 & 15, raw >> 10 & 15, raw >> 16 & 63
        self.textures = struct.unpack_from("<64H", ark.record(number + 80)[0])
        edge = np.ones((64, 64), bool)
        edge[1:-1, 1:-1] = False
        if self.kind.max() > 9 or self.kind[edge].any():
            sys.exit("level %d has tiles that walk.s does not know, or an open border" % number)
        files = WORK / "extracted/D3/DATA"
        self.pal = np.frombuffer((files / "PALS.DAT").read_bytes()[:768], np.uint8).reshape(256, 3) * 255. / 63
        self.dark = np.frombuffer((files / "LIGHT.DAT").read_bytes(), np.uint8)[:4096].reshape(16, 256)
        self.tiles64 = (WORK / "extracted/D2/DATA/T64.TR").read_bytes()

    def picture(self, k):
        """Texture k of the level's 64"""
        at = struct.unpack_from("<I", self.tiles64, 4 + 4 * self.textures[k])[0]
        return np.frombuffer(self.tiles64, np.uint8, 4096, at).reshape(64, 64)

    def average(self, k):
        """The colour nearest to a texture's mean"""
        return int(np.abs(self.pal - self.pal[self.picture(k)].mean((0, 1))).sum(1).argmin())

    def height(self, x, y, corner):
        cx, cy = corner
        return int(self.floor[y, x]) + {6: cy, 7: 1 - cy, 8: cx, 9: 1 - cx}.get(int(self.kind[y, x]), 0)

    def cells(self, things):
        """things: per tile where its tree is, the top of a bridge there in eighths of a step, and its door's number"""
        out = bytearray()
        for y in range(64):
            for x in range(64):
                kind = int(self.kind[y, x])
                h = [self.height(x, y, c) for c in CORNERS]
                sides = walls = steps = 0
                tex, top = [0] * 4, [0] * 8
                for n, s in enumerate(SIDES):
                    if s not in OPEN[kind]:
                        continue
                    sides |= 1 << n
                    dx, dy = STEP[s]
                    nx, ny = x + dx, y + dy
                    if BACK[s] not in OPEN[int(self.kind[ny, nx])]:
                        walls |= 1 << n
                        continue
                    own = [self.height(x, y, c) for c in ENDS[s]]
                    other = [self.height(nx, ny, (c[0] - dx, c[1] - dy)) for c in ENDS[s]]
                    if any(o > e for o, e in zip(other, own)):
                        steps |= 1 << n
                        tex[n] = int(self.wall_tex[ny, nx])
                        top[2 * n:2 * n + 2] = [max(o, e) for o, e in zip(other, own)]
                out += bytes([sides, walls, steps, kind, *h, int(self.floor_tex[y, x]), int(self.wall_tex[y, x]), max(h), min(h), *tex, *top]) + struct.pack(">IBB2x", *things[y * 64 + x])
        assert len(out) == 4096 * 32
        return bytes(out)

    def used(self):
        there = self.kind > 0
        return sorted(set(self.floor_tex[there].tolist()) | set(self.wall_tex[there].tolist()) | {CEILING})

    # ---- A way through the level, the same that the films take (games/uw/falcon/uwfilm.py)
    def sweep(self, start):
        came, todo = {start: None}, collections.deque([start])
        while todo:
            x, y = here = todo.popleft()
            for s in OPEN[int(self.kind[y, x])]:
                dx, dy = STEP[s]
                nx, ny = x + dx, y + dy
                if not (0 < nx < 63 and 0 < ny < 63) or (nx, ny) in came or BACK[s] not in OPEN[int(self.kind[ny, nx])]:
                    continue
                l = ENDS[s][0]
                if abs(self.height(nx, ny, (l[0] - dx, l[1] - dy)) - self.height(x, y, l)) > 1 or 2 <= self.kind[ny, nx] <= 5:
                    continue
                came[nx, ny] = here
                todo.append((nx, ny))
        return came, here

    def way(self):
        best = None
        for y, x in np.argwhere(self.kind > 0)[::7]:
            came, end = self.sweep((int(x), int(y)))
            if best is None or len(came) > best[0]:
                best = len(came), end
        came, here = self.sweep(best[1])
        way = [here]
        while came[way[-1]]:
            way.append(came[way[-1]])
        return way[::-1]

    def path(self, pictures, bridges):
        """Per picture x, y, floor in tiles, and the heading"""
        floor = lambda x, y: self.floor[y, x] / 4 + (.125 if self.kind[y, x] > 5 else 0)
        p = np.array([(x + .5, y + .5, max(floor(x, y), min(bridges.get((x, y), 0), floor(x, y) + 1.5))) for x, y in self.way()])
        i = np.arange((len(p) - 1) * 20 + 1) / 20
        line = np.stack([np.interp(i, range(len(p)), p[:, k]) for k in range(3)], -1)
        for _ in range(3):
            line = np.stack([np.convolve(np.pad(line[:, c], 7, mode="edge"), np.ones(15) / 15, "valid") for c in range(3)], -1)
        far = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1))))
        at = lambda s: np.stack([np.interp(s, far, line[:, k]) for k in range(3)], -1)
        out = []
        for s in np.linspace(.3, far[-1] - 1.7, pictures):
            d = at(min(s + 1.6, far[-1])) - at(max(0, min(s, far[-1] - .2)))
            out.append((*at(s), math.atan2(d[0], d[1])))
        return out


    def before_door(self, things, number):
        """A tile's length from the closed door with that number or the next one that has room: x, y, floor, heading to it"""
        doors = [t for t in things if t["kind"] == "door" and t["state"] < 4 and t["turn"] % 2 == 0]
        for t in (doors[(number + k) % len(doors)] for k in range(len(doors))):
            for a in (t["turn"] * math.pi / 4, t["turn"] * math.pi / 4 + math.pi):
                x, y = t["at"][0] - math.sin(a), t["at"][1] - math.cos(a); tile = int(x), int(y)
                if self.kind[tile[1], tile[0]] == 1 and self.floor[tile[1], tile[0]] == self.floor[t["home"][1], t["home"][0]]:
                    return x, y, self.floor[tile[1], tile[0]] / 4, a % (2 * math.pi)
        raise SystemExit("this level has no closed door with room before it")

    def before_solid(self, solids, number):
        """Half a tile before what is solid and has that number, or the next that has room, and the heading to it"""
        solids = list(solids)
        for t, mid, size, low, _ in (solids[(number + k) % len(solids)] for k in range(len(solids))):
            for s in range(8):
                a = (s + number) * math.pi / 2; far = abs(size[0] * math.sin(a)) + abs(size[1] * math.cos(a)) + .5
                x, y = mid[0] - math.sin(a) * far, mid[1] - math.cos(a) * far
                near = [(int(x + dx), int(y + dy)) for dx in (-.31, .31) for dy in (-.31, .31)] + [t["home"]]
                if all(self.kind[q, p] == 1 and self.floor[q, p] / 4 == self.floor[int(y), int(x)] / 4 for p, q in near) and self.floor[int(y), int(x)] / 4 < 3.2 and \
                   not any((np.abs(np.array([x, y]) - m) < e).all() for _, m, e, _, _ in solids): return x, y, self.floor[int(y), int(x)] / 4, a % (2 * math.pi)
        raise SystemExit("nothing solid with room before it")

    def views(self, pictures, things, solids, seed):
        """The same, each looking at one of the things from somewhere near where the walker can stand"""
        rng, out, solids = np.random.default_rng(seed), [], list(solids)
        clear = lambda x, y: not any((np.abs(np.array([x, y]) - mid) < size).all() for _, mid, size, _, _ in solids)
        free = lambda x, y, z: self.kind[int(y), int(x)] == 1 and abs(self.floor[int(y), int(x)] / 4 - z) < .3 and self.floor[int(y), int(x)] / 4 < 4 - 1500 / UNIT
        for t in (things[k] for _ in range(20) for k in rng.permutation(len(things))):
            x, y = t["at"][:2]; z = self.floor[t["home"][1], t["home"][0]] / 4
            for a in rng.permutation(32) * math.pi / 16 + .05:
                far = rng.choice([1 if t["kind"] == "door" else .6, 1, 1.5, 2.5, 4])
                if clear(x + math.sin(a) * far, y + math.cos(a) * far) and all(free(x + math.sin(a) * far * k / 16 + dx, y + math.cos(a) * far * k / 16 + dy, z) for k in range(3 if t["kind"] == "door" else 0, 17) for w in [.3 if k == 16 else .1] for dx in (-w, w) for dy in (-w, w)):
                    out.append((x + math.sin(a) * far, y + math.cos(a) * far, z, a + math.pi + rng.uniform(-.3, .3))); break
            if len(out) == pictures: return out


def keys(steps, seed, look=False, door=False, at=False):
    """A list of (step, scan code, pressed): somebody who wanders about, and into walls"""
    rng, out, now, held = np.random.default_rng(seed), [], 0, set()
    if door:                                # first against the closed door, then through it, and out of its way
        out, now = [(0, 0x48, 255), (150, 0x48, 0), (160, 0x39, 255), (170, 0x39, 0), (230, 0x48, 255), (430, 0x48, 0)], 440
    while now < steps:
        want = set()
        if rng.random() < .85: want.add(0x48 if rng.random() < .9 else 0x50)
        if rng.random() < .55: want.add(int(rng.choice([0x4B, 0x4D])))
        if rng.random() < .15: want.add(int(rng.choice([0x1E, 0x20])))
        if rng.random() < .3: want.add(0x2A)
        if rng.random() < .6: want.add(0x39)
        out += [(now, k, 0) for k in sorted(held - want)] + [(now, k, 255) for k in sorted(want - held)]
        held, now = want, now + int(rng.integers(20, 130))
    if at: out = [(0, 0x48, 255), (140, 0x48, 0)] + [e for e in out if e[0] > 150]
    if look:                                # and moves the mouse: 128 to the right, 129 down
        rng, right, down = np.random.default_rng(seed + 1000), 0, 0
        for t in range(0, steps, 2):
            if t % 24 == 0: right, down = (int(rng.integers(-n, n + 1)) for n in (12, 16))
            out += [(t, 128, right & 0xFFFF), (t, 129, down & 0xFFFF)]
        out.sort(key=lambda e: e[0])
    return out + [(65535, 0, 0)]


def mixes(level):
    """XFER.DAT: what texel MIXES + n makes of each colour behind it, as the program does at 0x49ED.  The two entries
    after its five tables would read code there; one texel of a creature has such a number.  Here they are colours"""
    tables = np.frombuffer((WORK / "extracted/D3/DATA/XFER.DAT").read_bytes(), np.uint8).reshape(5, 256)
    assert (level.dark[0] == np.arange(256)).all()
    return np.concatenate([tables, np.repeat(np.array([[254], [255]], np.uint8), 256, 1)])


def write(out, number, width, height, aspect, direct, pictures, around, doors, steps, seed, look, mouse, door, at, Blob, coverage, rgb565, limits):
    """scene.bin, scene.i and model.inc for the player.  around: the pictures look at things.  door: the number of
    the one that the keys start at; at: the same for something solid.  Returns the path."""
    level, o = Level(number), Blob()
    scene = Scene(number, level)
    vertices, triangles = limits
    wide = width / 2 / math.tan(math.radians(HFOV / 2)); high = wide / aspect
    # The DSP takes columns from -409 to 409 and rows from -1024 to 1023.  What is nearer than WHOLE could reach
    # beyond although some of it shows, as a tile is at most 2896 deep and a piece of a wall 2048 high.
    # WHOLE is a table by how far the horizon is from the middle.
    side8 = min(15, int((409 - width / 2 - 8) / wide * 8))
    most = int(.45 * height)
    steep = [(1024 - height / 2 - 8 - n) / high for n in range(most + 1)]
    whole = [max(520, math.ceil(((height / 2 + n) / high * 2896 + 2048) / (s - (height / 2 + n) / high))) for n, s in enumerate(steep)]
    assert side8 / 8 > width / 2 / wide + .2 and steep[-1] >= 3
    o.add("PD_INV", "L", [15] + [min(0x7FFFFF, round((1 << 23) / n)) for n in range(1, 256)])
    for name, words in zip(("PD_COVERX", "PD_COVERY"), coverage()): o.add(name, "L", words)
    o.add("PD_CELLS", "B", level.cells(scene.cells))
    leads = []
    for k in range(32 * 34):                # a bit per side that leads away from the eye; 0: too far
        dx, dy = k % 32 - AROUND, k // 32 - AROUND
        near = max(abs(dx), abs(dy)) < AROUND - 1 and dx * dx + dy * dy <= (FAR + .5) ** 2
        leads.append(near * (128 | (dy >= 0) | (dy <= 0) * 2 | (dx >= 0) * 4 | (dx <= 0) * 8))
    o.add("PD_AROUND", "B", leads)
    o.add("PD_WHOLE", "H", whole)
    o.add("PD_SINE", "H", [round(16384 * math.sin(2 * math.pi * k / 4096)) for k in range(4096 + 1024)])
    o.add("PD_PLACE", "L", [scene.solid.at.get(("tile", k), 0) for k in range(64)])
    page = light_sheet(scene.solid_page, scene.ramps, scene.solid.at["ramps"], level.dark)
    light_bytes = page.size * 2
    levels = [min(15, max(0, int(((z + .5) * 256 / UNIT - 1) * 15 / (FAR - 1)))) for z in range(-128, 128)]
    o.add("PD_LIGHT", "L", [n * (light_bytes if direct else 512) for n in levels])
    o.add("PD_SHADE", "H", [n * 512 for n in levels])
    o.add("PD_TEXELS", "B", page.tobytes())
    o.add("PD_SPRITES", "B", scene.sprite_page.tobytes())
    o.add("PD_CLUTS", "H", rgb565(level.pal[level.dark]).reshape(-1).tolist())
    o.add("PD_MIXES", "H", rgb565(level.pal[mixes(level)]).reshape(-1).tolist())
    o.add("PD_TREES", "H", scene.words)
    o.add("PD_POINTS", "H", [v & 0xFFFF for p in scene.points or [(0, 0, 0)] for v in (*p, 0)])
    pictures_of = [(scene.hole(n) | HOLE * bool((scene.sprites.want[n] >= MIXES).any()), *more) for n, *more in scene.pictures]
    o.add("PD_PICTURES", "H", [w & 0xFFFF for at, *more in pictures_of or [(0,) * 8] for w in (at >> 16, at, *more)])
    o.add("PD_DOORS", "H", [v & 0xFFFF for v in scene.doors(doors) or [0] * 8])
    o.add("PD_SOLIDS", "H", [w & 0xFFFF for w in scene.solid_words()])
    o.add("PD_ANGLES", "B", list(scene.things.files.angles))
    path = level.views(pictures, scene.things.list, scene.solids(), seed) if around else level.path(pictures, scene.things.bridges)
    if door is not None: path[0] = level.before_door(scene.things.list, door)
    if at is not None: path[0] = level.before_solid(scene.solids(), at)
    words = [(round(x * UNIT * 256), round(y * UNIT * 256), round(a / 2 / math.pi * 65536) & 0xFFFF, round(z * UNIT)) for x, y, z, a in path]
    o.add("PD_PATH", "L", [w for k, (x, y, a, z) in enumerate(words)
                            for w in (x, y, a << 16 | z, (round(most * 256 * math.sin(k * 2 * math.pi / 37)) & 0xFFFF) << 16 if look else 0)])
    o.add("PD_START", "L", [words[0][0], words[0][1], words[0][2] << 16])
    o.add("PD_KEYS", "H", [w for k in keys(steps, seed, look, door is not None, at is not None) for w in k])
    cols, ring = (width + 23) // 24, 2048
    xuv = 0x0800 + ring + triangles + 2
    xproj = xuv + 2 * triangles
    ytri = 0x07AA + max(240, 270 * (cols < 9)) * cols
    assert xproj + 4 * vertices <= 0x3EA9 and ytri + 3 * triangles <= 0x4000 and height % 8 == 0
    o.write(out / "scene.bin", out / "scene.i", [
        ("WIDTH", width), ("HEIGHT", height), ("OBJECTS", 1), ("SETS", 2), ("VERTICES", vertices), ("TRIANGLES", triangles), ("SAMPLES", pictures),
        ("STEP_TIME", 2 * 256), ("DSP_XUV", xuv), ("DSP_XPROJ", xproj), ("DSP_YTRI", ytri), ("BLACK", 1), ("POINTS", 0), ("LIVE", 0),
        ("DIRECT", int(direct)), ("SMALL", 0), ("STREAM_KB", 128 if width * height < 30000 else 256), ("SHAPES", 0), ("SHADOWS", 0), ("LEVELS", 0), ("FILLED", 0),
        ("ASPECT", round(aspect * 1000)), ("SIDE8", side8), ("STEEP", min(4, int(steep[-1]))), ("LOOK_MOST", most),
        ("MOUSE_TURN", round(mouse * 65536 / 360)), ("MOUSE_LOOK", round(math.radians(mouse) * high * 256)),
        ("CELL_LONGS", 1), ("CELL_ROWS", height // 4), ("LIGHT_BYTES", light_bytes), ("THING_POINTS", max(1, len(scene.points))), ("DOORS", scene.things.doors), ("CEILING", CEILING), ("EYE", EYE),
        ("LENS", round(wide)), ("LENS_X", round(wide / 400 * 32768)), ("LENS_MID", round((width - 256) / 2 / 400 * 32768)), ("LENS_Y", round(high / 1000 * 32768)),
        ("HIGH256", int(high * 256)),
        ("HOLE_FIRST", (first := int(height / 2 - 4.2 * high / (FAR - 2.5)))), ("HOLE_ROWS", height - 2 * first)])
    (out / "model.inc").write_text("".join("%s\t\tequ\t%d\n" % e for e in (
        ("SCENE", 1), ("N_OBJ", 1), ("N_VERT", vertices), ("N_TRI", triangles), ("SCREEN_W", width), ("SCREEN_H", height), ("CENTRE_Y", height // 2),
        ("LIVE", 0), ("DIRECT", int(direct)), ("RING", ring), ("DEPTH", 1), ("SMALL", 0))))
    print("things: %s; %d faces in %d nodes, %d corners, %d pictures, textures %d rows, sprites %d KB, trees %d KB" % (
        ", ".join("%d %ss" % (n, k) for k, n in sorted(collections.Counter(t["kind"] for t in scene.things.list).items())), scene.faces, scene.nodes,
        len(scene.points), len(scene.pictures), len(page), scene.sprite_page.size >> 10, len(scene.words) >> 9))
    return level, path
